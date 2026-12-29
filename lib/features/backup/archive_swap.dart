/// Putting a restored archive in the place of the one on this phone.
///
/// Both are complete on disk before anything moves, all moves are renames on
/// one file system, and the old archive is deleted last. What is left to do is
/// read from which files exist, so a process killed at any point is finished at
/// the next launch, before anything has opened the database.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../../core/logging.dart';
import 'backup_format.dart';

/// Where a restore keeps its files: `<support>/restore`.
///
/// A directory of its own and never files lying directly in Application
/// Support, where the language engine's package deletes files it takes for its
/// own.
class RestoreArea {
  const RestoreArea(this.support);

  final Directory support;

  Directory get root => Directory(p.join(support.path, 'restore'));

  /// The picker's copy of the backup file.
  Directory get incoming => Directory(p.join(root.path, 'incoming'));

  /// The archive from the backup, decrypted, and laid out like [support].
  Directory get staged => Directory(p.join(root.path, 'staged'));

  /// The archive that was on this phone, on its way out.
  Directory get replaced => Directory(p.join(root.path, 'replaced'));

  /// Exists from the moment [staged] is complete and the swap may begin. Holds
  /// the backup's manifest, which is what the user is told afterwards, by this
  /// launch or by the next one.
  File get ready => File(p.join(root.path, 'ready'));

  /// What [ready] is renamed to when everything has moved in: from then on the
  /// rest of the area is only to be deleted.
  File get done => File(p.join(root.path, 'done'));

  /// The same, when everything has been put back.
  File get undone => File(p.join(root.path, 'undone'));
}

/// The two operations the swap is made of. Injected because a test has to stop
/// between any two of them.
class SwapFiles {
  const SwapFiles();

  void rename(FileSystemEntity from, String to) => from.renameSync(to);

  void delete(FileSystemEntity entity) => entity.deleteSync(recursive: true);
}

/// What a swap came to.
sealed class SwapOutcome {
  const SwapOutcome();
}

/// No restore had got as far as the swap.
final class NothingToSwap extends SwapOutcome {
  const NothingToSwap();
}

/// The archive on this phone is the one from the backup.
final class ArchiveRestored extends SwapOutcome {
  const ArchiveRestored(this.manifest);

  /// Null when it could not be read any more, which changes nothing about the
  /// archive.
  final BackupManifest? manifest;
}

/// A move failed, and the archive that was here is back in place.
final class ArchivePutBack extends SwapOutcome {
  const ArchivePutBack();
}

class ArchiveSwap {
  const ArchiveSwap(this.area, {this.files = const SwapFiles()});

  final RestoreArea area;
  final SwapFiles files;

  /// The database last: once it has moved in, the rest is only deleting.
  static const _recordings = [BackupEntry.recordings];

  /// The write-ahead log belongs to the database it was written for. Beside
  /// another one it would be replayed into it.
  static const _database = [
    BackupEntry.database,
    '${BackupEntry.database}-wal',
    '${BackupEntry.database}-shm',
  ];

  /// Says that what is staged is complete, then moves it in.
  ///
  /// The database must be closed.
  SwapOutcome run(BackupManifest manifest) {
    // Under another name until it is whole: what it says is read again by a
    // launch that has nothing else to go by.
    final part = File('${area.ready.path}.part')
      ..writeAsStringSync(jsonEncode(manifest.toJson()), flush: true);
    files.rename(part, area.ready.path);
    return settle();
  }

  /// Finishes a swap that was begun, or clears away a restore that never got
  /// that far. Called at every launch, before the database is opened.
  ///
  /// Throws only when a move failed and could not be undone either. Everything
  /// is still on disk then, and the next call starts from there.
  SwapOutcome settle() {
    if (!area.root.existsSync()) return const NothingToSwap();
    // Killed while tidying up, so nobody has been told yet.
    if (area.done.existsSync()) return _tidyAfter(area.done);
    if (area.undone.existsSync()) return _tidyAfter(area.undone);
    if (!area.ready.existsSync()) {
      _tidy();
      return const NothingToSwap();
    }
    try {
      _moveIn(_recordings);
      _moveIn(_database);
    } on FileSystemException catch (error, stack) {
      logError('restore', 'the archive could not be moved in', error, stack);
      _putBack(_database);
      _putBack(_recordings);
      // Not caught. With the marker still there the next launch would begin
      // again, over whatever had been recorded since.
      files.rename(area.ready, area.undone.path);
      return _tidyAfter(area.undone);
    }
    logInfo('restore', 'the archive was replaced');
    try {
      files.rename(area.ready, area.done.path);
    } on FileSystemException catch (error) {
      // Nothing is staged any more, so the next launch finds nothing to move
      // and gets to this point again.
      logWarning('restore', 'leftovers were not deleted', error);
      return ArchiveRestored(_manifestIn(area.ready));
    }
    return _tidyAfter(area.done);
  }

  /// [names] is one part of the archive: the file or directory that is staged,
  /// and what lies beside the live one.
  ///
  /// While the first of them is still staged, whatever is live is the old
  /// archive. Once it is not, the live one is the new.
  void _moveIn(List<String> names) {
    final staged = _find(area.staged, names.first);
    if (staged == null) return;
    area.replaced.createSync(recursive: true);
    for (final name in names) {
      final live = _find(area.support, name);
      if (live != null) files.rename(live, _pathIn(area.replaced, name));
    }
    files.rename(staged, _pathIn(area.support, names.first));
  }

  void _putBack(List<String> names) {
    if (_find(area.staged, names.first) == null) {
      final live = _find(area.support, names.first);
      if (live != null) files.rename(live, _pathIn(area.staged, names.first));
    }
    for (final name in names) {
      final old = _find(area.replaced, name);
      if (old != null) files.rename(old, _pathIn(area.support, name));
    }
  }

  /// Deletes what a swap left and says how it ended.
  ///
  /// [flag] goes last. The old archive can be thousands of files, and a process
  /// killed among them still has to tell the user what it did.
  SwapOutcome _tidyAfter(File flag) {
    final outcome = flag.path == area.done.path
        ? ArchiveRestored(_manifestIn(flag))
        : const ArchivePutBack();
    _tidy(flag: flag);
    return outcome;
  }

  /// Failing to delete costs room and nothing else, and the next launch tries
  /// again. It is not told twice: the flag goes whatever else would not.
  void _tidy({File? flag}) {
    void delete(FileSystemEntity entity) {
      try {
        if (entity.existsSync()) files.delete(entity);
      } on FileSystemException catch (error) {
        logWarning('restore', 'leftovers were not deleted', error);
      }
    }

    [area.incoming, area.staged, area.replaced].forEach(delete);
    if (flag != null) delete(flag);
    delete(area.root);
  }

  static BackupManifest? _manifestIn(File flag) {
    try {
      return BackupManifest.fromJson(
        jsonDecode(flag.readAsStringSync()) as Map<String, Object?>,
      );
    } on Object catch (error) {
      logWarning('restore', 'what was restored could not be read', error);
      return null;
    }
  }

  static String _pathIn(Directory parent, String name) =>
      p.join(parent.path, name);

  static FileSystemEntity? _find(Directory parent, String name) {
    final path = _pathIn(parent, name);
    return switch (FileSystemEntity.typeSync(path)) {
      FileSystemEntityType.file => File(path),
      FileSystemEntityType.directory => Directory(path),
      _ => null,
    };
  }
}

/// [ArchiveSwap.run] off the root isolate. The moves are instant, and deleting
/// a few thousand audio files is not.
Future<SwapOutcome> replaceArchive(
  Directory support,
  BackupManifest manifest,
) => Isolate.run(() => ArchiveSwap(RestoreArea(support)).run(manifest));

/// [ArchiveSwap.settle] at launch. An ordinary one pays for a single look at
/// the disk.
Future<SwapOutcome> settleArchive(Directory support) async {
  final area = RestoreArea(support);
  if (!area.root.existsSync()) return const NothingToSwap();
  return Isolate.run(() => ArchiveSwap(area).settle());
}
