/// The OS's file-transfer service, behind an interface small enough to fake.
///
/// Model files used to come down through Dio on the UI isolate, and every one
/// of the three ways that failed traced back to the process doing the work:
///
/// - **Heat.** Each network chunk ran through Dart on the main isolate, and
///   each one triggered a rebuild — hundreds per second on a fast connection.
/// - **Screen lock.** iOS suspends the process within seconds of the screen
///   locking. The socket dies with it, and a Dart stream with no idle timeout
///   waits on that dead socket forever. A Dart isolate would not have helped:
///   it is suspended along with everything else in the process.
/// - **Restart to recover.** The hung stream kept its cancel token registered,
///   so every retry returned early.
///
/// The OS already has a service built for exactly this — background
/// `URLSession` on iOS, WorkManager (user-initiated data transfer on Android
/// 14+) on Android. It runs out of process, keeps going with the screen locked
/// or the app suspended, resumes after a dropped connection, and never routes a
/// byte through Dart. `background_downloader` wraps both.
///
/// What crosses this interface is deliberately small: enqueue, cancel, a
/// callback per state change, and the records the OS kept while the app was
/// gone. [ModelTransfers] owns every decision; this only moves bytes.
library;

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'model_downloader.dart';

/// One file to fetch.
class TransferRequest {
  const TransferRequest({
    required this.taskId,
    required this.modelId,
    required this.url,
    required this.directory,
    required this.fileName,
    required this.displayName,
  });

  /// Stable across launches — `modelId/fileName` — so a transfer the OS
  /// finished while the app was dead can be matched back to its model.
  final String taskId;

  final String modelId;
  final String url;

  /// Relative to Application Support, where `ModelDownloader` looks.
  final String directory;

  final String fileName;

  /// The model's display name, for the Android notification.
  final String displayName;

  /// The id every transfer for [modelId]'s [fileName] is known by.
  static String idFor(String modelId, String fileName) => '$modelId/$fileName';
}

/// How a transfer ended, or that it is waiting to continue.
enum TransferOutcome {
  /// The file is at its destination.
  complete,

  /// Gave up after its retries. The message says why.
  failed,

  /// Cancelled — by the user, or by [ModelTransfers] tidying up a sibling.
  canceled,

  /// The server says the file is not there. Retrying will not help.
  notFound,

  /// Dropped, and the OS will pick it up again on its own: a lost connection
  /// waiting for a retry, or Android's nine-minute job boundary.
  waiting,

  /// Moving again after [waiting].
  running,
}

/// Something the OS said about a transfer.
sealed class TransferEvent {
  const TransferEvent(this.taskId);

  final String taskId;
}

/// Bytes arrived. Already throttled by the OS side to a few per second.
final class TransferProgressed extends TransferEvent {
  const TransferProgressed(super.taskId, this.fraction);

  /// 0.0–1.0 of the file.
  final double fraction;
}

final class TransferChanged extends TransferEvent {
  const TransferChanged(super.taskId, this.outcome, {this.message});

  final TransferOutcome outcome;

  /// For [TransferOutcome.failed]. Plugin wording; logged, not shown.
  final String? message;
}

/// A transfer the OS still knows about — enqueued, running, or finished while
/// the app was not there to hear it.
class TrackedTransfer {
  const TrackedTransfer({
    required this.taskId,
    required this.modelId,
    required this.finished,
  });

  final String taskId;
  final String modelId;

  /// The OS reached an end state for it — complete, failed or cancelled.
  final bool finished;
}

/// Moves bytes. Implemented by the OS in production and by a fake in tests.
abstract interface class TransferEngine {
  /// Attaches [onEvent] and replays whatever happened while the app was
  /// suspended or dead. Called once.
  Future<void> start(void Function(TransferEvent) onEvent);

  /// Every transfer this app has asked for that has not been [forget]-ten.
  Future<List<TrackedTransfer>> tracked();

  /// Task ids the OS is holding right now — queued, running, or waiting to
  /// retry. A tracked transfer missing from here was lost with the process.
  Future<Set<String>> live();

  /// False when the OS refused it.
  Future<bool> enqueue(TransferRequest request);

  Future<void> cancel(Iterable<String> taskIds);

  /// Drops the OS's records for these ids once the outcome has been handled.
  Future<void> forget(Iterable<String> taskIds);
}

/// The production engine.
///
/// Scoped to its own namespace: the language engine's package drives the same
/// plugin's root instance, and its tasks and callbacks must never reach this
/// one, nor ours reach it.
///
/// The namespace does not cover files. Five seconds after that package
/// initialises on Android it deletes every partial download lying directly in
/// Application Support that is not its own, and a paused one of ours looks
/// abandoned to it. So ours are kept one directory down
/// ([ModelDownloader.partialsRoot]), where it does not look.
class BackgroundTransferEngine implements TransferEngine {
  BackgroundTransferEngine() : _downloader = FileDownloader.scoped(_namespace);

  static const _namespace = 'minute';
  static const _group = 'models';

  final FileDownloader _downloader;

  @override
  Future<void> start(void Function(TransferEvent) onEvent) async {
    _downloader.registerCallbacks(
      group: _group,
      taskStatusCallback: (update) {
        final (outcome, message) = switch (update.status) {
          TaskStatus.complete => (TransferOutcome.complete, null),
          TaskStatus.failed => (
            TransferOutcome.failed,
            update.exception?.description,
          ),
          TaskStatus.canceled => (TransferOutcome.canceled, null),
          TaskStatus.notFound => (TransferOutcome.notFound, null),
          TaskStatus.waitingToRetry ||
          TaskStatus.paused => (TransferOutcome.waiting, null),
          TaskStatus.enqueued ||
          TaskStatus.running => (TransferOutcome.running, null),
        };
        onEvent(TransferChanged(update.task.taskId, outcome, message: message));
      },
      taskProgressCallback: (update) {
        // Negative values are status sentinels (failed, paused, waiting…) that
        // the status callback reports properly. Only real fractions here.
        if (update.progress < 0) return;
        onEvent(TransferProgressed(update.task.taskId, update.progress));
      },
    );

    await _downloader.configure(
      globalConfig: [
        // The OS gives up on a request that sends nothing for this long, and
        // the retry below resumes it. Without it a dead socket is a hang.
        (Config.requestTimeout, const Duration(seconds: 60)),
      ],
      iOSConfig: [
        // Application Support is backed up to iCloud unless told otherwise,
        // and gigabytes of re-downloadable weights have no business there.
        (Config.excludeFromCloudBackup, Config.always),
      ],
      androidConfig: await androidConfig(),
    );

    // Tracked, so a transfer that finishes while the app is dead is still on
    // record at the next launch. Not `start()`: its reschedule pass reads the
    // whole shared database and would re-enqueue another package's tasks
    // into this namespace. [ModelTransfers] does its own, for its own tasks.
    await _downloader.trackTasksInGroup(_group);
    await _downloader.resumeFromBackground();
  }

  /// Where Android keeps a file that is still arriving. Stored by the plugin,
  /// so a transfer that runs without this process uses it too.
  @visibleForTesting
  static Future<List<(String, dynamic)>> androidConfig() async => [
    (Config.tempFilePath, (await ModelDownloader.partialsRoot()).path),
  ];

  @override
  Future<List<TrackedTransfer>> tracked() async {
    final records = await _downloader.database.allRecords(
      group: _downloader.namespacedGroup(_group),
    );
    return [
      for (final record in records)
        TrackedTransfer(
          taskId: record.taskId,
          modelId: record.task.metaData,
          finished: record.status.isFinalState,
        ),
    ];
  }

  @override
  Future<Set<String>> live() async {
    final tasks = await _downloader.allTasks(
      group: _group,
      includeTasksWaitingToRetry: true,
    );
    return {for (final task in tasks) task.taskId};
  }

  @override
  Future<bool> enqueue(TransferRequest request) => _downloader.enqueue(
    DownloadTask(
      taskId: request.taskId,
      url: request.url,
      filename: request.fileName,
      directory: request.directory,
      baseDirectory: BaseDirectory.applicationSupport,
      group: _group,
      metaData: request.modelId,
      displayName: request.displayName,
      updates: Updates.statusAndProgress,
      // Resumes rather than restarts after a dropped connection — the thing
      // the Dio path could do only while the app stayed in front.
      retries: 5,
      // `userInitiated` is Android 14's user-initiated data transfer job,
      // which is not cut off at WorkManager's nine minutes; `largeFile` turns
      // on pause/resume so older Android versions continue across that
      // boundary instead of starting the file again.
      transferHints: {TransferHint.userInitiated, TransferHint.largeFile},
      // Kicks a transfer that is open but moving nothing — the failure mode
      // the old downloader could not see.
      stallTimeout: const Duration(seconds: 45),
      // Android requires a visible notification for a user-initiated
      // transfer. iOS shows none unless the user has granted notifications,
      // and this does not ask.
      notificationConfig: TaskNotificationConfig(
        running: const TaskNotification(
          'Downloading {displayName}',
          '{progress} of the on-device model',
        ),
        error: const TaskNotification(
          "{displayName} didn't finish",
          'Open Minute to try again',
        ),
        progressBar: true,
      ),
    ),
  );

  @override
  Future<void> cancel(Iterable<String> taskIds) async {
    if (taskIds.isEmpty) return;
    await _downloader.cancelTasksWithIds(taskIds);
  }

  @override
  Future<void> forget(Iterable<String> taskIds) async {
    if (taskIds.isEmpty) return;
    await _downloader.database.deleteRecordsWithIds(taskIds);
  }
}
