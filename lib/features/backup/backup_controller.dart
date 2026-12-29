/// One backup or one restore at a time, and what the screen says about it.
///
/// The work is in `BackupService` and `RestoreService`. This is where it meets
/// the rest of the app: what has to be idle first, what is held while it runs,
/// and the hand-over to `MinuteRoot`, after which nothing here exists.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../app/bootstrap.dart';
import '../../app/minute_root.dart';
import '../../core/inference/inference_scheduler.dart';
import '../../core/logging.dart';
import '../../core/models/model_transfers.dart';
import '../../core/result.dart';
import '../../core/storage_probe.dart';
import '../capture/background/foreground_service_host.dart';
import '../capture/capture_controller.dart';
import '../import/import_providers.dart';
import '../speakers/voice_tidy_controller.dart';
import 'backup_file_port.dart';
import 'backup_format.dart';
import 'backup_job.dart';
import 'backup_outlet.dart';
import 'backup_service.dart';
import 'restore_service.dart';

final storageProbeProvider = Provider<StorageProbe>(
  (ref) => const PlatformStorageProbe(),
);

final backupServiceProvider = Provider<BackupService>(
  (ref) => BackupService(
    database: ref.watch(appDatabaseProvider),
    audioHome: () => ref.read(chunkDirectoryProvider.future),
    storage: ref.watch(storageProbeProvider),
    outlet: Platform.isAndroid
        ? const DocumentOutlet()
        : const ShareSheetOutlet(),
  ),
);

final restoreServiceProvider = Provider<RestoreService>(
  (ref) => RestoreService(
    database: ref.watch(appDatabaseProvider),
    support: getApplicationSupportDirectory,
    files: const PlatformBackupFilePort(),
    storage: ref.watch(storageProbeProvider),
  ),
);

/// What a backup made now would hold, measured again when the recordings change.
final archiveSizeProvider = FutureProvider.autoDispose<ArchiveSize?>((ref) {
  ref.watch(recordingsProvider);
  return ref.watch(backupServiceProvider).measure();
});

/// Why no backup can be made right now, or null.
///
/// Only a recording. Everything else writes finished rows, and the copy is
/// taken between two of them.
final backupBlockerProvider = Provider.autoDispose<String?>((ref) {
  final free = ref.watch(
    captureControllerProvider.select(
      (state) => state is RecordIdle || state is RecordFailed,
    ),
  );
  return free ? null : 'A recording is in progress. Stop it first.';
});

/// Why nothing can be restored right now, or null.
///
/// Each of these would lose its work, or finish it into an archive that has
/// just been replaced.
final restoreBlockerProvider = Provider.autoDispose<String?>((ref) {
  switch (ref.watch(indexWaitProvider)) {
    case IndexWait.recording:
      return 'A recording is in progress. Stop it first.';
    case IndexWait.transcription:
      return 'A recording is being transcribed. Restore when it is done.';
    case IndexWait.summary:
      return 'A summary is being written. Restore when it is done.';
    // An import is asked about below, whatever else is going on.
    case IndexWait.importing || IndexWait.reading || null:
      break;
  }
  if (ref.watch(importingProvider)) {
    return 'A file is being imported. Restore when it is done.';
  }
  if (ref.watch(voicesInUseProvider)) {
    return 'Minute is learning voices. Restore when it is done.';
  }
  // A download outlives the app and reports to whoever started it, which would
  // be gone. The model would be here with nothing that says so.
  final downloads = ref.watch(modelDownloadsProvider).value ?? const {};
  if (downloads.values.any((d) => d.phase != DownloadPhase.failed)) {
    return 'A model is being downloaded. Restore when it is done, or cancel '
        'the download.';
  }
  return null;
});

// ── What is going on ────────────────────────────────────────────────────────

sealed class BackupState {
  const BackupState();
}

/// Nothing is running. [notice] is how the last thing ended.
final class BackupIdle extends BackupState {
  const BackupIdle([this.notice]);
  final BackupNotice? notice;
}

final class BackupMaking extends BackupState {
  const BackupMaking([
    this.step = BackupStep.choosing,
    this.done = 0,
    this.total = 0,
  ]);

  final BackupStep step;

  /// Bytes of [step], and 0 of 0 where it has none to count.
  final int done;
  final int total;
}

/// The picker is open, or the file that was chosen is being copied.
final class RestorePicking extends BackupState {
  const RestorePicking();
}

/// A file is here and its passphrase is not.
final class RestoreLocked extends BackupState {
  const RestoreLocked(this.file, {this.checking = false, this.error});

  final File file;
  final bool checking;

  /// Why the last one did not open it.
  final String? error;
}

/// It opened. Nothing happens until the user has seen what it holds.
final class RestoreOpened extends BackupState {
  const RestoreOpened(
    this.file,
    this.passphrase,
    this.manifest, {
    required this.recordingsHere,
  });

  final File file;
  final String passphrase;
  final BackupManifest manifest;

  /// What would be lost. Null when it could not be counted.
  final int? recordingsHere;
}

/// Decrypting and checking, then putting it in place.
final class RestoreRunning extends BackupState {
  const RestoreRunning(this.progress);

  /// Null once it can no longer be stopped.
  final ({int done, int total})? progress;
}

/// How something ended, said beside what started it.
sealed class BackupNotice {
  const BackupNotice();
}

final class BackupMade extends BackupNotice {
  const BackupMade(this.saved);
  final SavedBackup saved;
}

/// The share sheet was closed without choosing where to put it.
final class BackupNotSaved extends BackupNotice {
  const BackupNotSaved();
}

final class BackupFailed extends BackupNotice {
  const BackupFailed(this.message);
  final String message;
}

final class RestoreFailed extends BackupNotice {
  const RestoreFailed(this.message);
  final String message;
}

// ── Doing it ────────────────────────────────────────────────────────────────

class BackupController extends Notifier<BackupState> {
  CancelSignal? _cancel;

  @override
  BackupState build() => const BackupIdle();

  /// The shortest passphrase a backup takes.
  static const int minimumPassphrase = 8;

  Future<void> make({
    required String passphrase,
    required bool includeAudio,
  }) async {
    if (state is! BackupIdle) return;
    if (ref.read(backupBlockerProvider) case final reason?) {
      state = BackupIdle(BackupFailed(reason));
      return;
    }
    final cancel = _cancel = CancelSignal();
    state = const BackupMaking();
    final release = await _keepAwake(
      'Making a backup',
      'Encrypting it on this phone',
    );
    try {
      final result = await ref
          .read(backupServiceProvider)
          .make(
            passphrase: passphrase,
            includeAudio: includeAudio,
            onProgress: (step, done, total) {
              if (ref.mounted) state = BackupMaking(step, done, total);
            },
            cancel: cancel,
          );
      if (!ref.mounted) return;
      state = BackupIdle(switch (result) {
        Ok(:final value?) => BackupMade(value.saved),
        Ok() => const BackupNotSaved(),
        // They stopped it. There is nothing to tell them.
        Err(:final failure) when failure.kind == FailureKind.cancelled => null,
        Err(:final failure) => BackupFailed(failure.message),
      });
    } finally {
      await release();
    }
  }

  /// Opens the picker. The state is [RestoreLocked] when a backup was chosen.
  Future<void> pick() async {
    if (state is! BackupIdle) return;
    state = const RestorePicking();
    // Asked here and not only by a screen that shows it: the first run has a
    // way in too, and says why not once it is asked.
    final blocker = await _listenForBlocker();
    if (!ref.mounted) return;
    final reason = blocker.read();
    blocker.close();
    if (reason != null) {
      state = BackupIdle(RestoreFailed(reason));
      return;
    }
    final result = await ref.read(restoreServiceProvider).pick();
    if (!ref.mounted) return;
    state = switch (result) {
      Ok(:final value?) => RestoreLocked(value),
      Ok() => const BackupIdle(),
      Err(:final failure) => BackupIdle(RestoreFailed(failure.message)),
    };
  }

  /// Tries [passphrase]. The state is [RestoreOpened] when it was the one.
  Future<void> unlock(String passphrase) async {
    final locked = state;
    if (locked is! RestoreLocked || locked.checking) return;
    final file = locked.file;
    state = RestoreLocked(file, checking: true);
    final result = await ref
        .read(restoreServiceProvider)
        .open(file, passphrase);
    final here = await ref.read(backupServiceProvider).measure();
    // Given up meanwhile.
    if (!ref.mounted || state is! RestoreLocked) return;
    state = switch (result) {
      Ok(:final value) => RestoreOpened(
        file,
        passphrase,
        value,
        recordingsHere: here?.recordings,
      ),
      Err(:final failure) => RestoreLocked(file, error: failure.message),
    };
  }

  /// Forgets the chosen file. Nothing on the phone has changed.
  Future<void> abandon() async {
    if (state is! RestoreLocked && state is! RestoreOpened) return;
    state = const BackupIdle();
    await ref.read(restoreServiceProvider).abandon();
  }

  /// Stops what is running, where it still can be.
  void cancel() => _cancel?.cancel();

  /// Replaces everything on this phone with the backup that was opened.
  Future<void> restore() async {
    final opened = state;
    if (opened is! RestoreOpened) return;
    final service = ref.read(restoreServiceProvider);
    // Listened to for as long as this runs: the screen stops asking once the
    // restore covers it, and a provider nobody listens to goes stale.
    final blocker = await _listenForBlocker();
    if (!ref.mounted) return;
    if (blocker.read() case final reason?) {
      blocker.close();
      state = BackupIdle(RestoreFailed(reason));
      await service.abandon();
      return;
    }

    final manifest = opened.manifest;
    final cancel = _cancel = CancelSignal();
    state = RestoreRunning((done: 0, total: manifest.totalBytes));
    final release = await _keepAwake(
      'Restoring a backup',
      'Checking it on this phone',
    );
    try {
      final staged = await service.stage(
        opened.file,
        opened.passphrase,
        manifest,
        onProgress: (done, total) {
          if (ref.mounted) state = RestoreRunning((done: done, total: total));
        },
        cancel: cancel,
      );
      if (!ref.mounted) return;
      if (staged case Err(:final failure)) {
        state = BackupIdle(
          failure.kind == FailureKind.cancelled
              ? null
              : RestoreFailed(failure.message),
        );
        return;
      }
      // Asked again: a shared file or a queued job can have started meanwhile.
      if (blocker.read() case final reason?) {
        state = BackupIdle(RestoreFailed('$reason Nothing was changed.'));
        await service.abandon();
        return;
      }
    } finally {
      blocker.close();
      await release();
    }
    if (!ref.mounted) return;
    state = const RestoreRunning(null);
    await _replace(service, manifest);
  }

  /// [restoreBlockerProvider], once it knows. What is being downloaded arrives
  /// as a stream, and until its first value it looks like nothing.
  Future<ProviderSubscription<String?>> _listenForBlocker() async {
    final blocker = ref.listen(restoreBlockerProvider, (_, _) {});
    // Listened to as well: the blocker looks at the downloads last, and a
    // stream that nobody listens to is paused and never has a first value.
    final downloads = ref.listen(modelDownloadsProvider.future, (_, _) {});
    try {
      await downloads.read();
    } on Object catch (error, stack) {
      logError('restore', 'the downloads could not be read', error, stack);
    } finally {
      downloads.close();
    }
    return blocker;
  }

  /// Quiets the engines and hands over to `MinuteRoot`.
  Future<void> _replace(RestoreService service, BackupManifest manifest) async {
    // Everything is read first: once the scope is gone there is no `ref`.
    final replace = ref.read(archiveReplacerProvider);
    final database = ref.read(appDatabaseProvider);
    final scheduler = ref.read(inferenceSchedulerProvider);
    final transcriber = ref.read(deferredTranscriberProvider).value;
    // No replay and no language model starts from here on. What a queue still
    // wants to do stays owed in the archive that is going away.
    final giveBack = scheduler.claimRecogniser();
    try {
      await transcriber?.hold();
      // An answer being written winds up instead of being waited out.
      scheduler.requestPreempt();
      // Unloaded now and waited for. Left to the scope's disposal, the next
      // scope could load a second model beside the first.
      await scheduler.withLlm(() async {
        await scheduler.unload(ModelSlot.embedding);
        await scheduler.unload(ModelSlot.llm);
      });
      await scheduler.unload(ModelSlot.asr);
    } on Object catch (error, stack) {
      logError('restore', 'the engines did not stop', error, stack);
      transcriber?.release();
      giveBack();
      await service.abandon();
      if (!ref.mounted) return;
      state = const BackupIdle(
        RestoreFailed(
          "Minute could not stop what it was doing, so nothing was changed. "
          'Close the app, open it again and restore.',
        ),
      );
      return;
    }
    await replace(database: database, restored: manifest);
  }

  /// Keeps the process running with the app out of sight, and says why. Without
  /// it the work still runs for as long as the app is in front.
  Future<Future<void> Function()> _keepAwake(String title, String text) async {
    final keepAlive = ref.read(processingKeepAliveProvider);
    final host = ref.read(foregroundServiceHostProvider);
    const claim = KeepAliveClaim.processing;
    try {
      await keepAlive.acquire();
      await host.update(claim, title: title, text: text);
    } on Object catch (error, stack) {
      logError('backup', 'no notification while this runs', error, stack);
    }
    return () async {
      try {
        // For whatever else is still being processed under the same notice.
        final usual = claim.defaultNotice;
        await host.update(claim, title: usual.title, text: usual.text);
        await keepAlive.release();
      } on Object catch (error, stack) {
        logError('backup', 'the notification was not taken down', error, stack);
      }
    };
  }
}

final backupControllerProvider =
    NotifierProvider<BackupController, BackupState>(BackupController.new);
