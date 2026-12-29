/// Every model download in the app, in one place.
///
/// Settings and the record button both need models, and they used to fetch
/// them separately: two callers could write the same partial file at once, and
/// each owned its own progress, its own cancel token and its own idea of
/// whether a download was running. This is the one owner. A second request for
/// a model already on its way joins the job in flight instead of starting
/// another.
///
/// **What it costs the phone.** The bytes never pass through Dart — the OS
/// moves them ([TransferEngine]). Progress is coalesced to [progressInterval]
/// before anyone hears about it, so a fast connection costs a few rebuilds a
/// second of one row, not a full settings reload per network chunk. The
/// SHA-256 pass runs once, after the last byte, on a background isolate
/// ([ModelVerifier]); a model the `models` table already records as verified
/// is never hashed again — not on the next launch, not on the next recording.
///
/// **What survives.** Transfers outlive the app: the OS keeps going with the
/// screen locked, and a transfer that finishes while the app is dead is picked
/// up by [start] at the next launch and verified then. A transfer the OS lost
/// with the process is enqueued again — from [start] at launch, or from
/// [reconcile] when the app comes back to the front.
library;

import 'dart:async';

import '../db/database.dart' show ModelState;
import '../logging.dart';
import '../result.dart';
import 'model_catalog.dart';
import 'model_downloader.dart';
import 'model_registry.dart';
import 'model_verifier.dart';
import 'transfer_engine.dart';

/// Where a model's download stands.
enum DownloadPhase {
  /// Bytes are arriving.
  downloading,

  /// The connection dropped and the OS will resume on its own.
  waiting,

  /// Every byte is here; the SHA-256 pass is running.
  verifying,

  /// It stopped and will not continue without the user.
  failed,
}

/// One model's download, as the UI should describe it.
class ModelDownload {
  const ModelDownload({
    required this.spec,
    required this.phase,
    this.receivedBytes = 0,
    this.message,
  });

  final ModelSpec spec;
  final DownloadPhase phase;

  /// Across every asset of the model, so a three-file model is one bar.
  final int receivedBytes;

  /// For [DownloadPhase.failed]. A sentence for the user.
  final String? message;

  int get totalBytes => spec.totalBytes;

  /// In the shape the record bar and the settings row already render.
  DownloadProgress get progress => DownloadProgress(
    modelName: spec.displayName,
    fileName: spec.primary.fileName,
    receivedBytes: receivedBytes,
    totalBytes: totalBytes,
  );

  @override
  bool operator ==(Object other) =>
      other is ModelDownload &&
      other.spec.id == spec.id &&
      other.phase == phase &&
      other.receivedBytes == receivedBytes &&
      other.message == message;

  @override
  int get hashCode => Object.hash(spec.id, phase, receivedBytes, message);

  @override
  String toString() =>
      'ModelDownload(${spec.id}, ${phase.name}, $receivedBytes/$totalBytes)';
}

class ModelTransfers {
  ModelTransfers({
    required this._engine,
    required this._registry,
    List<ModelSpec> catalog = modelCatalog,
    this.progressInterval = const Duration(milliseconds: 250),
    this.stallGrace = const Duration(seconds: 30),
    this._sweepLegacyPartials = ModelDownloader.sweepLegacyPartials,
  }) : _catalog = {for (final spec in catalog) spec.id: spec};

  final TransferEngine _engine;
  final ModelRegistry _registry;
  final Map<String, ModelSpec> _catalog;

  /// Housekeeping at [start]. Injected so tests need no platform paths.
  final Future<void> Function() _sweepLegacyPartials;

  /// The most often anyone hears about byte counts. Phase changes are
  /// immediate; only progress waits.
  final Duration progressInterval;

  /// How long a transfer may be silent before [reconcile] asks the OS whether
  /// it still has it. Short of this it is just between progress updates.
  final Duration stallGrace;

  final Map<String, _Job> _jobs = {};
  final Map<String, _Job> _byTask = {};

  /// Downloads that stopped. Kept until retried, removed, or dismissed, so a
  /// failure that happened while the user was elsewhere is still there to read.
  final Map<String, ModelDownload> _failures = {};

  final StreamController<Map<String, ModelDownload>> _changes =
      StreamController.broadcast();
  Timer? _pending;
  Future<void>? _started;
  bool _disposed = false;

  /// Every model that is downloading, verifying, waiting, or failed.
  Map<String, ModelDownload> get current => {
    ..._failures,
    for (final job in _jobs.values) job.spec.id: job.snapshot,
  };

  /// [current], whenever it changes, at most every [progressInterval] for
  /// byte counts alone.
  Stream<Map<String, ModelDownload>> get changes => _changes.stream;

  /// [current] now, then [changes] — subscribed before the first value, so
  /// nothing emitted in between is lost.
  Stream<Map<String, ModelDownload>> watch() {
    StreamSubscription<Map<String, ModelDownload>>? subscription;
    late final StreamController<Map<String, ModelDownload>> controller;
    controller = StreamController(
      onListen: () {
        subscription = changes.listen(controller.add, onDone: controller.close);
        controller.add(current);
      },
      onCancel: () => subscription?.cancel(),
    );
    return controller.stream;
  }

  /// Attaches to the OS and resumes whatever it was doing for us.
  ///
  /// Idempotent; every other entry point waits for it.
  Future<void> start() => _started ??= _start();

  Future<void> _start() async {
    try {
      await _engine.start(_onEvent);
      await _reattach();
    } on Object catch (e, stack) {
      // Downloads are unavailable, not the app. Everything already on disk
      // still loads; a download attempt will report its own failure.
      logError(
        'models',
        'transfer service failed to start',
        NoUserText(e),
        stack,
      );
    }
    try {
      await _sweepLegacyPartials();
    } on Object catch (e) {
      logWarning(
        'models',
        'could not sweep legacy partial files',
        NoUserText(e),
      );
    }
  }

  /// Picks up transfers from a previous run of the app.
  Future<void> _reattach() async {
    final tracked = await _engine.tracked();
    if (tracked.isEmpty) return;

    final byModel = <String, List<TrackedTransfer>>{};
    for (final transfer in tracked) {
      (byModel[transfer.modelId] ??= []).add(transfer);
    }

    for (final MapEntry(key: modelId, value: transfers) in byModel.entries) {
      final spec = _catalog[modelId];
      if (spec == null) {
        // A model this build no longer lists. Nothing to attach it to.
        await _engine.forget(transfers.map((t) => t.taskId));
        continue;
      }

      final unfinished = transfers.any((t) => !t.finished);
      if (unfinished && spec.isRetired) {
        // Started before an update retired the model. Nothing here can use it.
        logInfo('models', 'dropping the download of retired ${spec.id}');
        final ids = [for (final transfer in transfers) transfer.taskId];
        await _engine.cancel(ids);
        await _engine.forget(ids);
        continue;
      }
      if (unfinished || await _ModelFiles.allPresent(spec)) {
        // Still going, or it finished while the app was gone and only the
        // verification remains. Either way the job takes it from here.
        logInfo('models', 'resuming ${spec.id} from a previous launch');
        unawaited(download(spec));
        continue;
      }

      // It ended while the app was not running and the file is not there.
      // Said rather than silently retried: an endless retry of a missing file
      // is a battery drain the user never asked for.
      await _engine.forget(transfers.map((t) => t.taskId));
      _failures[spec.id] = ModelDownload(
        spec: spec,
        phase: DownloadPhase.failed,
        message: "The download stopped while Minute was closed.",
      );
      _emitNow();
    }
  }

  /// Downloads [spec] if it is not already here, then verifies it.
  ///
  /// Returns at once for a model already verified. Joins the job in flight if
  /// there is one. Never throws: every failure is an [Err], and is also kept
  /// in [current] for whoever is looking at the screen.
  Future<Result<void>> download(ModelSpec spec) async {
    final running = _jobs[spec.id];
    if (running != null) return running.done.future;

    await start();
    if (await _isVerified(spec)) {
      if (_failures.remove(spec.id) != null) _emitNow();
      return const Ok(null);
    }

    // Checked again: the awaits above are where a second caller gets in.
    final joined = _jobs[spec.id];
    if (joined != null) return joined.done.future;

    _failures.remove(spec.id);
    final job = _Job(spec, onProgress: _markDirty, onPhase: _emitNow);
    _jobs[spec.id] = job;
    _emitNow();
    unawaited(_run(job));
    return job.done.future;
  }

  /// [download] for each of [specs], smallest first.
  ///
  /// Order matters to the user, not to the code: the 1.7 MiB VAD arriving
  /// first means the progress bar starts moving immediately instead of sitting
  /// at zero for the first minute of a 639 MiB fetch.
  Future<Result<void>> ensureAll(
    List<ModelSpec> specs, {
    void Function(ModelDownload)? onProgress,
  }) async {
    final ordered = [...specs]
      ..sort((a, b) => a.totalBytes.compareTo(b.totalBytes));

    for (final spec in ordered) {
      final listening = onProgress == null
          ? null
          : changes.listen((all) {
              final mine = all[spec.id];
              if (mine != null) onProgress(mine);
            });
      final result = await download(spec);
      await listening?.cancel();
      if (result case Err(:final failure)) return Err(failure);
    }
    return const Ok(null);
  }

  /// Stops [spec]'s download. Bytes the OS had for it are discarded; whole
  /// files already in place are kept.
  Future<void> cancel(ModelSpec spec) async {
    final job = _jobs[spec.id];
    if (job == null) {
      dismiss(spec);
      return;
    }
    // Verification cannot be interrupted, and is seconds from done.
    if (job.phase == DownloadPhase.verifying) return;
    job.settle(
      const AppFailure(FailureKind.cancelled, 'The download was cancelled.'),
    );
    await _engine.cancel(job.inFlight);
  }

  /// Forgets a failure, so the row goes back to offering a download.
  void dismiss(ModelSpec spec) {
    if (_failures.remove(spec.id) != null) _emitNow();
  }

  /// Re-enqueues transfers the OS has lost track of.
  ///
  /// Call when the app returns to the foreground. Normally finds nothing —
  /// the OS kept going while the app was away — but a process killed under
  /// memory pressure takes the in-process half of a transfer with it, and the
  /// alternative is a bar that never moves again until the app is restarted.
  Future<void> reconcile() async {
    await start();
    final stalled = [
      for (final job in _jobs.values)
        if (job.phase != DownloadPhase.verifying)
          for (final id in job.silentFor(stallGrace)) (job, id),
    ];
    if (stalled.isEmpty) return;

    final live = await _engine.live();
    for (final (job, id) in stalled) {
      if (live.contains(id) || !job.inFlight.contains(id)) continue;
      logWarning('models', '$id was lost by the OS; enqueueing it again');
      await _enqueue(job, id);
    }
  }

  void dispose() {
    _disposed = true;
    _pending?.cancel();
    unawaited(_changes.close());
  }

  // ── Running a job ─────────────────────────────────────────────────────────

  Future<void> _run(_Job job) async {
    Result<void> result;
    try {
      result = await _drive(job);
    } on Object catch (e, stack) {
      logError(
        'models',
        'download of ${job.spec.id} failed',
        NoUserText(e),
        stack,
      );
      result = Err(
        AppFailure(
          FailureKind.io,
          "The download couldn't be saved on this device.",
          cause: e,
        ),
      );
    }

    _jobs.remove(job.spec.id);
    job.taskIds.forEach(_byTask.remove);
    try {
      await _engine.forget(job.taskIds);
    } on Object catch (e) {
      logWarning(
        'models',
        'could not clear transfer records',
        NoUserText(e),
      );
    }

    if (result case Err(
      :final failure,
    ) when failure.kind != FailureKind.cancelled) {
      logWarning('models', '${job.spec.id}: ${failure.message}');
      _failures[job.spec.id] = ModelDownload(
        spec: job.spec,
        phase: DownloadPhase.failed,
        message: failure.message,
      );
    }
    _emitNow();
    job.done.complete(result);
  }

  Future<Result<void>> _drive(_Job job) async {
    final spec = job.spec;

    // Every asset is claimed before the OS is asked anything, so an event
    // that lands between the question and the enqueue still finds its job.
    final missing = <String>[];
    for (final asset in spec.assets) {
      final id = TransferRequest.idFor(spec.id, asset.fileName);
      if (await _ModelFiles.present(spec, asset)) {
        job.arrived(asset);
        continue;
      }
      job.expect(id, asset);
      _byTask[id] = job;
      missing.add(id);
    }

    if (missing.isNotEmpty) {
      final live = await _engine.live();
      for (final id in missing) {
        if (job.isSettled) break;
        // Already with the OS from a previous launch: attach, do not restart.
        if (live.contains(id) || !job.inFlight.contains(id)) continue;
        final refused = await _enqueue(job, id);
        if (refused != null) {
          job.settle(refused);
          break;
        }
      }
      job.settleIfComplete();

      final failure = await job.transfersSettled;
      if (failure != null) {
        await _engine.cancel(job.inFlight);
        return Err(failure);
      }
    }

    job.phase = DownloadPhase.verifying;
    await _registry.markDownloaded(spec);
    final verdict = await _registry.verify(spec);
    if (verdict != ModelState.verified) {
      return const Err(
        AppFailure(
          FailureKind.modelCorrupt,
          "This file didn't match its checksum and was removed.",
        ),
      );
    }
    logInfo('models', '${spec.id} downloaded and verified');
    return const Ok(null);
  }

  /// Null on success, or why the OS refused.
  Future<AppFailure?> _enqueue(_Job job, String id) async {
    final asset = job.assetFor(id);
    if (asset == null) return null;
    final accepted = await _engine.enqueue(
      TransferRequest(
        taskId: id,
        modelId: job.spec.id,
        url: asset.url,
        directory: ModelDownloader.relativeDirectoryFor(job.spec),
        fileName: asset.fileName,
        displayName: job.spec.displayName,
      ),
    );
    job.touch(id);
    return accepted
        ? null
        : const AppFailure(
            FailureKind.networkUnavailable,
            "The download couldn't be started. Try again in a moment.",
          );
  }

  void _onEvent(TransferEvent event) {
    final job = _byTask[event.taskId];
    // Not ours to act on yet: a replay from before [_reattach], whose effect
    // [_drive] reads back from the disk and from [TransferEngine.live].
    if (job == null) return;

    switch (event) {
      case TransferProgressed(:final taskId, :final fraction):
        job.progressed(taskId, fraction);
      case TransferChanged(:final taskId, :final outcome, :final message):
        switch (outcome) {
          case TransferOutcome.complete:
            job.completed(taskId);
          case TransferOutcome.running:
            job.resumed(taskId);
          case TransferOutcome.waiting:
            job.waiting(taskId);
          case TransferOutcome.canceled:
            job.settle(
              const AppFailure(
                FailureKind.cancelled,
                'The download was cancelled.',
              ),
            );
          case TransferOutcome.notFound:
            job.settle(
              const AppFailure(
                FailureKind.notFound,
                'The model host no longer has this file.',
              ),
            );
          case TransferOutcome.failed:
            logWarning('models', '$taskId failed: ${message ?? 'no reason'}');
            job.settle(
              const AppFailure(
                FailureKind.networkUnavailable,
                "The download stopped and couldn't resume. "
                'Check your connection and try again.',
              ),
            );
        }
    }
  }

  Future<bool> _isVerified(ModelSpec spec) async {
    final status = await _registry.statusOf(spec);
    return status.isUsable;
  }

  // ── Telling people ────────────────────────────────────────────────────────

  void _markDirty() {
    if (_pending != null || _disposed) return;
    _pending = Timer(progressInterval, () {
      _pending = null;
      _emit();
    });
  }

  void _emitNow() {
    _pending?.cancel();
    _pending = null;
    _emit();
  }

  void _emit() {
    if (_disposed) return;
    _changes.add(current);
  }
}

/// One model's download: its assets, their bytes, and how it ends.
class _Job {
  _Job(this.spec, {required this.onProgress, required this.onPhase});

  final ModelSpec spec;
  final void Function() onProgress;
  final void Function() onPhase;

  final Completer<Result<void>> done = Completer();
  final Completer<AppFailure?> _settled = Completer();

  final Map<String, ModelAsset> _expected = {};
  final Map<String, int> _received = {};
  final Map<String, DateTime> _lastHeard = {};
  final Set<String> _waiting = {};

  /// Reported complete by the OS, which means the file is in place. A
  /// progress of 1.0 is not the same thing: the OS moves the file after it.
  final Set<String> _complete = {};
  int _arrivedBytes = 0;

  DownloadPhase _phase = DownloadPhase.downloading;

  DownloadPhase get phase => _phase;

  set phase(DownloadPhase value) {
    if (value == _phase) return;
    _phase = value;
    onPhase();
  }

  ModelDownload get snapshot => ModelDownload(
    spec: spec,
    phase: _phase,
    receivedBytes: _phase == DownloadPhase.verifying
        ? spec.totalBytes
        : _arrivedBytes + _received.values.fold(0, (a, b) => a + b),
  );

  /// Every task id this job has asked the OS for.
  Iterable<String> get taskIds => _expected.keys;

  /// Asked for and not yet arrived.
  List<String> get inFlight => [
    for (final id in _expected.keys)
      if (!_complete.contains(id)) id,
  ];

  bool get isSettled => _settled.isCompleted;

  /// Null once every transfer has arrived, or why one did not.
  Future<AppFailure?> get transfersSettled => _settled.future;

  ModelAsset? assetFor(String id) => _expected[id];

  void expect(String id, ModelAsset asset) {
    _expected[id] = asset;
    _received[id] = 0;
    touch(id);
  }

  /// An asset that was already on disk.
  void arrived(ModelAsset asset) => _arrivedBytes += asset.expectedBytes;

  void touch(String id) => _lastHeard[id] = DateTime.now();

  Iterable<String> silentFor(Duration grace) {
    final now = DateTime.now();
    return [
      for (final id in inFlight)
        if (now.difference(_lastHeard[id] ?? now) >= grace) id,
    ];
  }

  void progressed(String id, double fraction) {
    final asset = _expected[id];
    if (asset == null) return;
    touch(id);
    // Never backwards: a retry that restarts the file would otherwise make
    // the bar jump down and then climb past where it was.
    final bytes = (asset.expectedBytes * fraction.clamp(0.0, 1.0)).round();
    if (bytes > (_received[id] ?? 0)) _received[id] = bytes;
    resumed(id);
    onProgress();
  }

  void completed(String id) {
    final asset = _expected[id];
    if (asset == null) return;
    touch(id);
    _received[id] = asset.expectedBytes;
    _complete.add(id);
    _waiting.remove(id);
    onProgress();
    settleIfComplete();
  }

  void waiting(String id) {
    touch(id);
    _waiting.add(id);
    phase = DownloadPhase.waiting;
  }

  void resumed(String id) {
    touch(id);
    if (_waiting.remove(id) && _waiting.isEmpty) {
      phase = DownloadPhase.downloading;
    }
  }

  void settleIfComplete() {
    if (inFlight.isEmpty && !_settled.isCompleted) _settled.complete(null);
  }

  void settle(AppFailure failure) {
    if (!_settled.isCompleted) _settled.complete(failure);
  }
}

/// The byte-count check, for files the OS put in place.
abstract final class _ModelFiles {
  static const _verifier = ModelVerifier();

  static Future<bool> present(ModelSpec spec, ModelAsset asset) async {
    final file = await ModelDownloader.fileFor(spec, asset);
    return _verifier.checkSize(file, asset) == VerificationResult.sizeMatches;
  }

  static Future<bool> allPresent(ModelSpec spec) async {
    for (final asset in spec.assets) {
      if (!await present(spec, asset)) return false;
    }
    return true;
  }
}
