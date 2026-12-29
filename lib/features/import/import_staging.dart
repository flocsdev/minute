/// The import queue, as directories.
///
/// A job exists because a directory exists, and is finished when the directory
/// is gone — deleted only after the recording row it became has been written.
/// That makes the queue survive anything: the app killed mid-read, frozen in
/// the background, or swiped away with three files still waiting. Nothing in
/// memory is the record of what is owed (`docs/eng/10-import-export.md` §2).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/logging.dart';
import 'audio_files.dart';

/// One file waiting to become a recording.
class StagedImport {
  const StagedImport({
    required this.id,
    required this.source,
    required this.name,
    required this.addedAt,
    this.modifiedAt,
  });

  /// The staging directory's name, and the recording's uuid once there is one.
  final String id;
  final File source;
  final String name;
  final DateTime addedAt;
  final DateTime? modifiedAt;
}

class ImportStaging {
  ImportStaging(this.root);

  /// `<support>/imports`. Application support rather than temporary: the OS
  /// may clear a temporary directory under storage pressure, and a queue it can
  /// clear is a queue that loses files.
  final Directory root;

  static const _metaFile = 'meta.json';

  /// Fingerprint → the job id it was first admitted under. Kept beside the
  /// job directories rather than in the database because it is staging's own
  /// memory, and it outlives the directories it describes: that is the point.
  static const _ledgerFile = 'ledger.json';
  static const _ledgerLimit = 500;

  /// Records what the platform copied in, so a recovered job keeps its date.
  Future<StagedImport> admit(IncomingAudio incoming) async {
    final source = File(incoming.path);
    final dir = source.parent;
    final now = DateTime.now();
    await File(p.join(dir.path, _metaFile)).writeAsString(
      jsonEncode({
        'name': incoming.name,
        'addedAtMs': now.millisecondsSinceEpoch,
        'modifiedAtMs': incoming.modifiedAt?.millisecondsSinceEpoch,
      }),
    );
    return StagedImport(
      id: p.basename(dir.path),
      source: source,
      name: incoming.name,
      addedAt: now,
      modifiedAt: incoming.modifiedAt,
    );
  }

  /// Every job still owed, oldest first. For recovery at launch, before
  /// anything can be mid-copy — see [find].
  ///
  /// A directory with no finished copy is an interrupted copy and is deleted.
  /// A missing or unreadable `meta.json` is not fatal: the file's own name is
  /// enough to import it under, and losing the date is better than losing the
  /// file.
  Future<List<StagedImport>> pending() async {
    if (!root.existsSync()) return const [];
    final jobs = <StagedImport>[];
    await for (final entry in root.list()) {
      if (entry is! Directory) continue;
      final job = await _read(entry);
      if (job == null) {
        logWarning('import', 'discarding incomplete copy ${entry.path}');
        await _delete(entry);
      } else {
        jobs.add(job);
      }
    }
    jobs.sort((a, b) => a.addedAt.compareTo(b.addedAt));
    return jobs;
  }

  /// One job's staged file, or null when it has none.
  ///
  /// Reads only [id]'s directory and deletes nothing. A running job must not
  /// use [pending] to find itself: that sweeps every directory without a
  /// finished copy, and the platform may be copying the next file the user
  /// picked into one of them at that very moment.
  Future<StagedImport?> find(String id) async {
    final dir = Directory(p.join(root.path, id));
    if (!dir.existsSync()) return null;
    return _read(dir);
  }

  /// The job [staged] was first admitted under, when the same file has been
  /// seen before.
  ///
  /// The same file arrives more than once without anyone sharing it twice.
  /// Android relaunches an app after a crash with the intent that created its
  /// task — for a shared file, the share — and nothing on the intent marks it
  /// as a replay. Measured on the S23: one voice note imported four times in
  /// a minute. Name, size and modification time identify a file well enough
  /// to catch that without hashing hundreds of megabytes on every share.
  Future<String?> firstSeenAs(StagedImport staged) async =>
      (await _readLedger())[_fingerprint(staged)];

  /// Records [staged] as the first sighting of its file.
  Future<void> remember(StagedImport staged) async {
    final ledger = await _readLedger();
    ledger[_fingerprint(staged)] = staged.id;
    // Oldest first, as inserted; drop from the front.
    while (ledger.length > _ledgerLimit) {
      ledger.remove(ledger.keys.first);
    }
    await root.create(recursive: true);
    await File(p.join(root.path, _ledgerFile)).writeAsString(jsonEncode(ledger));
  }

  String _fingerprint(StagedImport staged) {
    final size = staged.source.existsSync() ? staged.source.lengthSync() : -1;
    return '${staged.name}|$size|${staged.modifiedAt?.millisecondsSinceEpoch}';
  }

  Future<Map<String, String>> _readLedger() async {
    final file = File(p.join(root.path, _ledgerFile));
    if (!file.existsSync()) return {};
    try {
      final decoded = jsonDecode(await file.readAsString()) as Map<String, Object?>;
      return {
        for (final MapEntry(:key, :value) in decoded.entries)
          if (value is String) key: value,
      };
    } on Object catch (error) {
      // A lost ledger costs at most one duplicate import; a crash here would
      // cost the import.
      logWarning('import', 'import ledger unreadable; starting a new one', error);
      return {};
    }
  }

  /// Drops a finished or cancelled job.
  Future<void> remove(String id) => _delete(Directory(p.join(root.path, id)));

  Future<StagedImport?> _read(Directory dir) async {
    File? source;
    await for (final entry in dir.list()) {
      if (entry is! File) continue;
      final name = p.basename(entry.path);
      if (name == _metaFile || name.endsWith('.part')) continue;
      source = entry;
    }
    if (source == null) return null;

    var name = p.basename(source.path);
    var addedAt = source.statSync().modified;
    DateTime? modifiedAt;
    final meta = File(p.join(dir.path, _metaFile));
    if (meta.existsSync()) {
      try {
        final json =
            jsonDecode(await meta.readAsString()) as Map<String, Object?>;
        name = json['name'] as String? ?? name;
        final added = json['addedAtMs'] as int?;
        if (added != null) addedAt = DateTime.fromMillisecondsSinceEpoch(added);
        final modified = json['modifiedAtMs'] as int?;
        if (modified != null) {
          modifiedAt = DateTime.fromMillisecondsSinceEpoch(modified);
        }
      } on Object catch (error) {
        logWarning('import', 'staging metadata unreadable', error);
      }
    }

    return StagedImport(
      id: p.basename(dir.path),
      source: source,
      name: name,
      addedAt: addedAt,
      modifiedAt: modifiedAt,
    );
  }

  Future<void> _delete(Directory dir) async {
    try {
      if (dir.existsSync()) await dir.delete(recursive: true);
    } on FileSystemException catch (error) {
      logWarning('import', 'could not delete ${dir.path}', error);
    }
  }
}

/// The title an imported recording starts with: the file's name, without its
/// extension and without the separators recorders put in place of spaces.
///
/// `Interview_with_Dana.m4a` → `Interview with Dana`. A name that is nothing
/// but an extension falls back to the whole name rather than to nothing.
String titleFromFileName(String name) {
  final stem = p.basenameWithoutExtension(name).trim();
  final spaced = stem.replaceAll(RegExp(r'[_]+'), ' ').trim();
  return spaced.isEmpty ? name : spaced;
}
