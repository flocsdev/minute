/// Everything of a restore that happens before this phone's archive is touched.
///
/// The backup is decrypted, checked to its last byte and fitted to this phone in
/// a directory of its own. Until `ArchiveSwap.run` a restore can fail, be
/// cancelled or be killed, and the phone is as it was.
library;

import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../core/db/database.dart';
import '../../core/logging.dart';
import '../../core/models/backup_exclusion.dart';
import '../../core/result.dart';
import '../../core/settings/preferences.dart';
import '../../core/settings/preferences_store.dart';
import '../../core/storage_probe.dart';
import '../../shared/formatters.dart';
import '../library/recording_repository.dart';
import 'archive_swap.dart';
import 'backup_file_port.dart';
import 'backup_format.dart';
import 'backup_job.dart';
import 'detached_database.dart';

class RestoreService {
  const RestoreService({
    required this.database,
    required this.support,
    required this.files,
    required this.storage,
    this.exclusion = const BackupExclusion(),
  });

  /// The one this phone is using. Only ever read here.
  final AppDatabase database;

  /// Application Support.
  final Future<Directory> Function() support;
  final BackupFilePort files;
  final StorageProbe storage;
  final BackupExclusion exclusion;

  Future<RestoreArea> _area() async => RestoreArea(await support());

  /// Lets the user choose a file and copies it in. Null when they chose none.
  Future<Result<File?>> pick() async {
    try {
      final area = await _area();
      await abandon();
      await area.root.create(recursive: true);
      // On iOS, Application Support goes to iCloud, and this must not.
      await exclusion.exclude([area.root.path]);
      final picked = await files.pickBackup(area.incoming);
      switch (picked) {
        case null:
          await abandon();
          return const Ok(null);
        case BackupNotCopied():
          await abandon();
          return const Err(
            AppFailure(
              FailureKind.io,
              "Couldn't copy that file. Check that this phone has room for it "
              'and that it can be opened, then try again.',
            ),
          );
        case BackupPicked(:final file):
          // Before anyone is asked for a passphrase that could not help.
          final start = await file
              .openRead(0, BackupHeader.length)
              .fold(<int>[], (all, part) => all..addAll(part));
          BackupHeader.decode(Uint8List.fromList(start));
          return Ok(file);
      }
    } on BackupException catch (error, stack) {
      await abandon();
      return Err(_failureOf(error, stack));
    } on Object catch (error, stack) {
      logError('restore', 'no file could be picked', error, stack);
      await abandon();
      return Err(
        AppFailure(
          FailureKind.io,
          "Couldn't open the file picker. Try again.",
          cause: error,
        ),
      );
    }
  }

  /// What the backup says it holds.
  Future<Result<BackupManifest>> open(File file, String passphrase) async {
    try {
      final manifest = await inspectBackup(
        path: file.path,
        passphrase: passphrase,
      );
      if (manifest.schemaVersion > database.schemaVersion) {
        return const Err(_newer);
      }
      return Ok(manifest);
    } on Object catch (error, stack) {
      return Err(_failureOf(error, stack));
    }
  }

  /// Decrypts and prepares the whole archive, ready for the swap. A failure
  /// deletes all of it, the picked file included.
  Future<Result<void>> stage(
    File file,
    String passphrase,
    BackupManifest manifest, {
    void Function(int done, int total)? onProgress,
    CancelSignal? cancel,
  }) async {
    try {
      final free = await storage.freeBytes();
      if (free != null && free < manifest.totalBytes) {
        await abandon();
        return Err(
          AppFailure(
            FailureKind.storageFull,
            'Restoring needs ${formatBytes(manifest.totalBytes)} of free space, '
            'and this phone has ${formatBytes(free)}. Nothing was changed.',
          ),
        );
      }
      final area = await _area();
      if (area.staged.existsSync()) {
        await area.staged.delete(recursive: true);
      }
      await unpackBackup(
        path: file.path,
        passphrase: passphrase,
        stagePath: area.staged.path,
        onProgress: (done) => onProgress?.call(done, manifest.totalBytes),
        cancel: cancel,
      );
      await _fitToThisPhone(area.staged, manifest);
      // As large as what came out of it, and of no more use.
      await area.incoming.delete(recursive: true);
      if (cancel?.isRequested ?? false) {
        throw const BackupException(BackupProblem.cancelled);
      }
      return const Ok(null);
    } on Object catch (error, stack) {
      await abandon();
      return Err(_failureOf(error, stack));
    }
  }

  /// Deletes the copy of the file and everything made from it.
  Future<void> abandon() async {
    try {
      final area = await _area();
      if (area.root.existsSync()) await area.root.delete(recursive: true);
    } on FileSystemException catch (error) {
      // Nothing reads it, and the next launch clears it.
      logWarning('restore', 'leftovers were not deleted', error);
    }
  }

  /// Opens the staged database, which also migrates an older one, and changes
  /// what is only true on the phone the backup was made on.
  Future<void> _fitToThisPhone(
    Directory staged,
    BackupManifest manifest,
  ) async {
    // Which model files are here, and which were verified. The backup's rows
    // describe the files of the phone it was made on.
    final modelsHere = await database.select(database.models).get();

    await withDetachedDatabase(
      File(p.join(staged.path, BackupEntry.database)),
      (restored) async {
        await restored.transaction(() async {
          await restored.delete(restored.models).go();
          await restored.batch(
            (batch) => batch.insertAll(restored.models, modelsHere),
          );
        });
        await _forgetMissingAudio(restored, staged);
        await DriftPreferencesStore(restored).put(
          PreferenceKey.lastBackupAt,
          '${manifest.createdAt.millisecondsSinceEpoch}',
        );
      },
    );
  }

  /// Leaves every recording whose audio is not in the backup the way *Delete
  /// audio, keep transcripts* leaves it.
  Future<void> _forgetMissingAudio(
    AppDatabase restored,
    Directory staged,
  ) async {
    final repository = DriftRecordingRepository(restored);
    for (final row in await restored.select(restored.recordings).get()) {
      final path = row.audioPath;
      if (path == null && !row.audioRetained) continue;
      final inBackup = p.join(
        staged.path,
        BackupEntry.recordings,
        path == null ? row.uuid : p.basename(path),
      );
      // Its path is stale on another phone, and `AudioHome` repairs that at
      // launch for every row whose directory is there.
      if (Directory(inBackup).existsSync()) continue;
      // Discarding deletes the directory the row names. On the phone the backup
      // was made on, that is the live recording's audio.
      await (restored.update(restored.recordings)
            ..where((r) => r.id.equals(row.id)))
          .write(RecordingsCompanion(audioPath: Value(inBackup)));
      await repository.discardAudio(row.id);
    }
  }

  static const _newer = AppFailure(
    FailureKind.io,
    'This backup was made by a newer Minute. Update the app, then restore.',
  );

  static AppFailure _failureOf(Object error, StackTrace stack) {
    final problem = switch (error) {
      BackupException(:final problem) => problem,
      FileSystemException(:final osError) when osError?.errorCode == 28 =>
        BackupProblem.storageFull,
      _ => BackupProblem.io,
    };
    if (problem != BackupProblem.cancelled &&
        problem != BackupProblem.wrongPassphrase) {
      logError('restore', 'the backup could not be read', error, stack);
    }
    return switch (problem) {
      BackupProblem.wrongPassphrase => const AppFailure(
        FailureKind.io,
        'That passphrase does not open this backup. If you are sure it is the '
        'right one, the file is damaged.',
      ),
      BackupProblem.newerFormat => _newer,
      BackupProblem.notABackup => const AppFailure(
        FailureKind.io,
        'That file is not a Minute backup. A backup ends in $backupExtension.',
      ),
      BackupProblem.damaged => AppFailure(
        FailureKind.io,
        'This backup is damaged or incomplete, so it cannot be restored. '
        'Nothing was changed. If you have another copy of the file, try that '
        'one.',
        cause: error,
      ),
      BackupProblem.storageFull => AppFailure(
        FailureKind.storageFull,
        'This phone ran out of space. Nothing was changed. Free some up and '
        'try again.',
        cause: error,
      ),
      BackupProblem.cancelled => const AppFailure(
        FailureKind.cancelled,
        'Stopped. Nothing was changed.',
      ),
      // The first three are a backup's, and cannot happen here.
      BackupProblem.sourceChanged ||
      BackupProblem.placeFull ||
      BackupProblem.notKept ||
      BackupProblem.io => AppFailure(
        FailureKind.io,
        "Couldn't restore the backup. Nothing was changed. Try again.",
        cause: error,
      ),
    };
  }
}
