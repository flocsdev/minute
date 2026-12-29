/// Making a backup, and putting it where the user wants it.
///
/// Like an export (`export_service.dart`), the file is written to the temporary
/// directory, handed over, and deleted. Where it goes is asked before anything
/// is made, wherever the platform can be asked that (`backup_outlet.dart`).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/db/database.dart';
import '../../core/logging.dart';
import '../../core/result.dart';
import '../../core/settings/preferences.dart';
import '../../core/settings/preferences_store.dart';
import '../../core/storage_probe.dart';
import '../../shared/formatters.dart';
import '../library/recording_eraser.dart';
import 'backup_format.dart';
import 'backup_job.dart';
import 'backup_outlet.dart';
import 'detached_database.dart';

/// What a backup made now would hold.
class ArchiveSize {
  const ArchiveSize({
    required this.recordings,
    required this.databaseBytes,
    required this.audioBytes,
  });

  final int recordings;

  /// Everything but the audio.
  final int databaseBytes;
  final int audioBytes;

  int bytes({required bool withAudio}) =>
      databaseBytes + (withAudio ? audioBytes : 0);
}

/// What a backup is doing while it is being made, in this order.
enum BackupStep {
  /// The system is asking where to keep it.
  choosing,

  /// The database is being copied. How much there is to do is not known yet.
  copying,
  encrypting,

  /// The finished file is on its way to the place that was chosen, or the share
  /// sheet has it.
  handingOver,
}

/// Told as a backup goes along. The bytes are of [step]'s own total, and both
/// are 0 while there is nothing to count.
typedef BackupStepProgress =
    void Function(BackupStep step, int done, int total);

/// A backup that was made and kept.
class MadeBackup {
  const MadeBackup({required this.at, required this.saved});

  final DateTime at;
  final SavedBackup saved;
}

class BackupService {
  BackupService({
    required this.database,
    required this.audioHome,
    required this.storage,
    required this.outlet,
    Future<Directory> Function()? directory,
    DateTime Function()? clock,
    this.derivation = KeyDerivation.standard,
  }) : _directory = directory ?? getTemporaryDirectory,
       _clock = clock ?? DateTime.now;

  final AppDatabase database;

  /// `<support>/recordings`, as `AudioHome` opened it.
  final Future<Directory> Function() audioHome;
  final StorageProbe storage;
  final BackupOutlet outlet;
  final KeyDerivation derivation;

  final Future<Directory> Function() _directory;
  final DateTime Function() _clock;

  /// How much there is to back up. Null when it could not be read.
  Future<ArchiveSize?> measure() async {
    try {
      final rows = await _recordings();
      final audio = await _audioOf(rows);
      return ArchiveSize(
        recordings: rows.length,
        databaseBytes: await _databaseBytes(),
        audioBytes: _sizeOf(audio),
      );
    } on Object catch (error, stack) {
      logError('backup', 'the archive could not be measured', error, stack);
      return null;
    }
  }

  /// Asks where to keep it, writes the backup and puts it there.
  ///
  /// Null when it was made and kept nowhere: the share sheet was closed, and the
  /// file is gone. Backing out of the question before is
  /// [FailureKind.cancelled], like stopping it later.
  Future<Result<MadeBackup?>> make({
    required String passphrase,
    required bool includeAudio,
    BackupStepProgress? onProgress,
    CancelSignal? cancel,
  }) async {
    Directory? workspace;
    BackupPlace? place;
    try {
      final made = _clock();
      final name = backupFileName(made);
      onProgress?.call(BackupStep.choosing, 0, 0);
      place = await outlet.choose(name);
      if (place == null) return const Err(_stopped);
      onProgress?.call(BackupStep.copying, 0, 0);

      final base = await _directory();
      workspace = _workspaceIn(base);
      // First, so that what an interrupted backup left is not in the way of
      // this one.
      if (workspace.existsSync()) workspace.deleteSync(recursive: true);

      final rows = await _recordings();
      final audio = includeAudio ? await _audioOf(rows) : const <BackupEntry>[];
      final databaseBytes = await _databaseBytes();
      final content = databaseBytes + _sizeOf(audio);
      final free = await storage.freeBytes();
      final needed = _roomFor(place, content, databaseBytes);
      if (free != null && free < needed) {
        final remedies = [
          'Free some space',
          if (audio.isNotEmpty) 'leave the audio out',
          // Only when that would have been enough.
          if (place.onThisPhone && free >= content + databaseBytes + _margin)
            'save it somewhere other than this phone',
        ];
        return Err(
          await _afterDiscarding(
            place,
            AppFailure(
              FailureKind.storageFull,
              'Making this backup needs ${formatBytes(needed)} of free space '
              'while it runs, and this phone has ${formatBytes(free)}. '
              '${remedies.join(', or ')}, and try again.',
            ),
          ),
        );
      }

      workspace.createSync(recursive: true);
      final snapshot = File(p.join(workspace.path, BackupEntry.database));
      await _copyDatabase(snapshot);

      final entries = [
        BackupEntry(
          name: BackupEntry.database,
          path: snapshot.path,
          bytes: snapshot.lengthSync(),
        ),
        ...audio,
      ];
      final total = _sizeOf(entries);
      final file = File(p.join(workspace.path, name));
      onProgress?.call(BackupStep.encrypting, 0, total);
      await packBackup(
        manifest: BackupManifest(
          schemaVersion: database.schemaVersion,
          createdAt: made,
          includesAudio: includeAudio,
          recordings: rows.length,
          totalBytes: total,
        ),
        entries: entries,
        passphrase: passphrase,
        outPath: file.path,
        derivation: derivation,
        onProgress: (done) =>
            onProgress?.call(BackupStep.encrypting, done, total),
        cancel: cancel,
      );
      snapshot.deleteSync();

      final size = file.lengthSync();
      onProgress?.call(BackupStep.handingOver, 0, size);
      final saved = await place.keep(
        file,
        onProgress: (done) =>
            onProgress?.call(BackupStep.handingOver, done, size),
        cancel: cancel,
      );
      if (saved == null) return const Ok(null);
      await _noteMade(made);
      logInfo('backup', 'made, ${rows.length} recordings, $size bytes');
      return Ok(MadeBackup(at: made, saved: saved));
    } on Object catch (error, stack) {
      final failure = _failureOf(error);
      if (failure.kind != FailureKind.cancelled) {
        logError('backup', 'could not be made', error, stack);
      }
      return Err(
        place == null ? failure : await _afterDiscarding(place, failure),
      );
    } finally {
      _delete(workspace);
    }
  }

  /// For *Last backup* in Settings. The backup is safe by now, whatever comes of
  /// this.
  Future<void> _noteMade(DateTime at) async {
    try {
      await DriftPreferencesStore(
        database,
      ).put(PreferenceKey.lastBackupAt, '${at.millisecondsSinceEpoch}');
    } on Object catch (error, stack) {
      logError('backup', 'its date was not kept', error, stack);
    }
  }

  /// What has to be free on this phone at the worst moment.
  ///
  /// The copy of the database is deleted before the file is handed over. What
  /// comes beside the finished file after that is the user's own copy of it,
  /// when they keep it on this phone.
  static int _roomFor(BackupPlace place, int content, int databaseBytes) =>
      content + (place.onThisPhone ? content : databaseBytes) + _margin;

  /// [failure], once nothing of the backup is left at [place]. When something
  /// is, that is said even to someone who stopped it: it has a backup's name
  /// and is none.
  static Future<AppFailure> _afterDiscarding(
    BackupPlace place,
    AppFailure failure,
  ) async {
    var gone = false;
    try {
      gone = await place.discard();
    } on Object catch (error, stack) {
      logError('backup', 'an unfinished file was not deleted', error, stack);
    }
    if (gone) return failure;
    return AppFailure(
      failure.kind == FailureKind.cancelled ? FailureKind.io : failure.kind,
      '${failure.message} An unfinished file is still where you chose to keep '
      'it. Delete it: it cannot be restored.',
      cause: failure.cause,
    );
  }

  Future<List<RecordingRow>> _recordings() => (database.select(
    database.recordings,
  )..where((r) => r.deletedAt.isNull())).get();

  Future<int> _databaseBytes() async {
    Future<int> pragma(String name) async =>
        (await database.customSelect('PRAGMA $name').getSingle())
                .data
                .values
                .single!
            as int;
    return await pragma('page_count') * await pragma('page_size');
  }

  /// A consistent copy, made while the app goes on using the original, and
  /// without the recordings that were deleted: they are only still there so
  /// that a deletion can be undone.
  Future<void> _copyDatabase(File copy) async {
    await database.customStatement('VACUUM INTO ?', [copy.path]);
    await withDetachedDatabase(copy, (database) async {
      final deleted = await (database.select(
        database.recordings,
      )..where((r) => r.deletedAt.isNotNull())).get();
      if (deleted.isEmpty) return;
      // Or their text stays in the pages it was deleted from.
      await database.customStatement('PRAGMA secure_delete = ON');
      final eraser = RecordingEraser(database);
      for (final row in deleted) {
        await eraser.erase(row.id);
      }
    });
  }

  /// Every audio file of [rows], under the name it has in a backup.
  Future<List<BackupEntry>> _audioOf(List<RecordingRow> rows) async {
    final home = await audioHome();
    final entries = <BackupEntry>[];
    for (final row in rows) {
      // No path is no audio, unless it was still being recorded or failed.
      // `AudioHome` keeps those directories too, for the same reason.
      if (row.audioPath == null &&
          row.endedAt != null &&
          row.state != RecordingLifecycle.failed) {
        continue;
      }
      final directory = Directory(row.audioPath ?? p.join(home.path, row.uuid));
      if (!directory.existsSync()) continue;
      await for (final file in directory.list()) {
        if (file is! File) continue;
        entries.add(
          BackupEntry(
            name: p.posix.join(
              BackupEntry.recordings,
              p.basename(directory.path),
              p.basename(file.path),
            ),
            path: file.path,
            bytes: await file.length(),
          ),
        );
      }
    }
    return entries;
  }

  static int _sizeOf(List<BackupEntry> entries) =>
      entries.fold(0, (sum, entry) => sum + entry.bytes);

  static AppFailure _failureOf(Object error) {
    final problem = switch (error) {
      BackupException(:final problem) => problem,
      FileSystemException(:final osError) when osError?.errorCode == 28 =>
        BackupProblem.storageFull,
      _ => BackupProblem.io,
    };
    return switch (problem) {
      BackupProblem.cancelled => _stopped,
      BackupProblem.placeFull => AppFailure(
        FailureKind.storageFull,
        'There is no room for the backup where you chose to keep it. No backup '
        'was made. Free some space there or choose another place.',
        cause: error,
      ),
      BackupProblem.notKept => AppFailure(
        FailureKind.io,
        "The backup didn't arrive complete where you chose to keep it. No "
        'backup was made. Try again or choose another place.',
        cause: error,
      ),
      BackupProblem.storageFull => AppFailure(
        FailureKind.storageFull,
        'This phone ran out of space, so no backup was made. Free some up and '
        'try again.',
        cause: error,
      ),
      BackupProblem.sourceChanged => AppFailure(
        FailureKind.io,
        'The audio of a recording was deleted while the backup was being made. '
        'No backup was made. Try again.',
        cause: error,
      ),
      _ => AppFailure(
        FailureKind.io,
        "Couldn't make the backup. Your recordings are unchanged. Try again.",
        cause: error,
      ),
    };
  }

  static const _stopped = AppFailure(
    FailureKind.cancelled,
    'Stopped. No backup was made.',
  );

  /// Room for the file system and for what the app writes meanwhile.
  static const int _margin = 32 * 1024 * 1024;

  static Directory _workspaceIn(Directory temporary) =>
      Directory(p.join(temporary.path, 'minute-backup'));

  static void _delete(Directory? workspace) {
    try {
      if (workspace != null && workspace.existsSync()) {
        workspace.deleteSync(recursive: true);
      }
    } on FileSystemException catch (error) {
      logWarning('backup', 'the temporary files were not deleted', error);
    }
  }

  /// Deletes what an earlier run left in [temporary]. A process killed while
  /// packing leaves a readable copy of the database.
  static void sweep(Directory temporary) => _delete(_workspaceIn(temporary));
}
