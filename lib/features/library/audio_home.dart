/// Where recordings' audio lives, and getting it there from where it used to.
///
/// The chunks were written under the temporary directory, which was right while
/// all of them were deleted at the end of a recording. On Android that is the
/// app's cache, which the system empties when storage runs low without telling
/// anyone: on a Galaxy S23 one kept recording lost its first four and a half
/// minutes (decision D12).
library;

import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../core/db/database.dart';
import '../../core/logging.dart';
import '../../core/models/backup_exclusion.dart';

/// `<support>/recordings`, with one directory per recording, named by its uuid.
///
/// A directory of its own and never files lying directly in Application
/// Support, where the language engine's package deletes files it takes for its
/// own.
class AudioHome {
  const AudioHome({
    required this.database,
    required this.support,
    required this.temporary,
    this.exclusion = const BackupExclusion(),
    this.rename = _rename,
  });

  final AppDatabase database;

  /// Application Support, which neither platform empties.
  final Directory support;

  /// Where the audio used to be, in `minute_chunks`.
  final Directory temporary;

  final BackupExclusion exclusion;

  /// Fails across file systems, and then the audio is copied. Injected
  /// because a test has only the one.
  final Future<void> Function(Directory from, String to) rename;

  static Future<void> _rename(Directory from, String to) => from.rename(to);

  /// The directory, ready to record into, with everything that belongs in it
  /// brought in. Called at every launch, before anything records.
  ///
  /// A recording that could not be moved keeps its old path, which still
  /// works, and is tried again at the next launch. Nothing here stops the app
  /// from recording.
  Future<Directory> open() async {
    final home = Directory(p.join(support.path, 'recordings'));
    await home.create(recursive: true);
    // Before any audio goes in: Application Support is part of an iCloud
    // backup, and the temporary directory was not.
    await exclusion.exclude([home.path]);
    try {
      final rows = await database.select(database.recordings).get();
      await _bringIn(rows, home);
      await _sweep(rows, home);
    } on Object catch (error, stack) {
      logError('audio', 'could not bring kept audio home', error, stack);
    }
    return home;
  }

  /// Moves each recording's audio in, and points its row at it.
  ///
  /// What decides is which directories exist and not a note that this has run,
  /// so a process killed at any point is picked up where it stopped. A row is
  /// also corrected when only the path is stale, which is what an iOS update
  /// does to every absolute path.
  ///
  /// One transaction around the moves as well as the updates: the database
  /// answers nobody else until it is over, so no screen reads a path whose
  /// directory has just gone.
  Future<void> _bringIn(List<RecordingRow> rows, Directory home) async {
    final old = Directory(p.join(temporary.path, 'minute_chunks'));
    final stale = <({RecordingRow row, Directory from, Directory to})>[];
    for (final row in rows) {
      final path = row.audioPath;
      // A row without audio is only of interest if the app died while it was
      // recording. Other audio left behind was discarded, or never to be kept.
      if (path == null && row.endedAt != null) continue;
      final name = path == null ? row.uuid : p.basename(path);
      final from = Directory(p.join(old.path, name));
      final to = Directory(p.join(home.path, name));
      if (from.existsSync() ||
          (path != null && path != to.path && to.existsSync())) {
        stale.add((row: row, from: from, to: to));
      }
    }
    if (stale.isEmpty) return;

    var moved = 0;
    await database.transaction(() async {
      for (final (:row, :from, :to) in stale) {
        try {
          if (from.existsSync()) await _move(from, to);
        } on FileSystemException catch (error) {
          logWarning('audio', 'recording ${row.id} was not moved', error);
          continue;
        }
        moved++;
        if (row.audioPath == null) continue;
        await (database.update(database.recordings)
              ..where((r) => r.id.equals(row.id)))
            .write(RecordingsCompanion(audioPath: Value(to.path)));
      }
    });
    logInfo('audio', 'brought $moved of ${stale.length} recordings home');
  }

  /// [to] only ever exists whole, because it is renamed into place, and [from]
  /// goes last. So if both exist, only the deleting was left to do.
  Future<void> _move(Directory from, Directory to) async {
    if (!to.existsSync()) {
      try {
        return await rename(from, to.path);
      } on FileSystemException {
        await _copy(from, to);
      }
    } else if (!_holdsAllOf(to, from)) {
      throw FileSystemException('two different recordings', to.path);
    }
    await from.delete(recursive: true);
  }

  Future<void> _copy(Directory from, Directory to) async {
    final partial = Directory('${to.path}.moving');
    if (partial.existsSync()) await partial.delete(recursive: true);
    await partial.create();
    for (final file in from.listSync().whereType<File>()) {
      await file.copy(p.join(partial.path, p.basename(file.path)));
    }
    if (!_holdsAllOf(partial, from)) {
      throw FileSystemException('the copy is not complete', partial.path);
    }
    await partial.rename(to.path);
  }

  static bool _holdsAllOf(Directory copy, Directory original) =>
      original.listSync().every((entry) {
        final twin = File(p.join(copy.path, p.basename(entry.path)));
        return entry is File &&
            twin.existsSync() &&
            twin.lengthSync() == entry.lengthSync();
      });

  /// Deletes audio whose recording says it has none: discarded while a replay
  /// was still reading it, or left by a process killed while deleting. The
  /// temporary directory used to forget these by itself.
  Future<void> _sweep(List<RecordingRow> rows, Directory home) async {
    for (final row in rows) {
      if (row.audioPath != null ||
          row.endedAt == null ||
          row.state == RecordingLifecycle.failed) {
        continue;
      }
      final dir = Directory(p.join(home.path, row.uuid));
      if (dir.existsSync()) await dir.delete(recursive: true);
    }
  }
}
