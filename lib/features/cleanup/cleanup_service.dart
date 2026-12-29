/// Cleans a recording's transcript with the language model, segment by segment.
///
/// Segments are queued as they arrive and nothing is cleaned until [finish]:
/// the recogniser and the model contend for the same cores, and recording
/// always wins. Each cleaned segment is written the moment it is done, so a
/// run that stops halfway keeps what it had.
///
/// Plain Dart with constructor-injected collaborators: no Riverpod reads, no
/// `BuildContext` (`docs/eng/02-architecture.md` §1).
library;

import 'dart:async';
import 'dart:collection';

import '../../core/inference/inference_scheduler.dart';
import '../../core/llm/local/local_llm_runtime.dart';
import '../../core/logging.dart';
import '../../core/result.dart';
import '../library/recording_repository.dart';
import 'cleanup_prompt.dart';

/// Cleans one line in a [session] opened with `cleanupInstructions`, or returns
/// null when the model wrote nothing usable.
///
/// The line is the whole turn, with no framing around it, and the reply has the
/// engine's own cap. On its own so that `cleanup_eval_device_test.dart` measures
/// a prompt with what the app sends, and not with a copy of it.
Future<String?> cleanLine(LlmSessionHandle session, String line) async =>
    sanitizeCleanup(await session.complete(line).join());

/// One segment waiting to be cleaned.
class _PendingSegment {
  const _PendingSegment(this.idx, this.text);
  final int idx;
  final String text;
}

/// Where a recording's cleanup stands, for the detail screen's band.
class CleanupProgress {
  const CleanupProgress({
    required this.recordingId,
    required this.done,
    required this.total,
    this.failure,
  });

  final int recordingId;
  final int done;
  final int total;

  /// Set when cleanup stopped for a reason worth telling the user about. The
  /// transcript is always intact regardless.
  final AppFailure? failure;

  bool get isComplete => failure == null && done >= total;

  double get fraction => total == 0 ? 0 : done / total;
}

/// Cleans segments in one session, instructions once.
class CleanupService {
  CleanupService({
    required this.repository,
    required this.runtime,
    required this.scheduler,
    required this.modelConfig,
    this.userRequested = false,
  });

  final RecordingRepository repository;
  final LocalLlmRuntime runtime;
  final InferenceScheduler scheduler;
  final LlmModelConfig modelConfig;

  /// True when the user named this model rather than inheriting the default.
  ///
  /// Forwarded to `InferenceScheduler.reserve`, where it clears the *policy*
  /// tier gate and nothing else. The live `fits()` probe still refuses a load
  /// that will not fit — a deliberate choice buys an honest attempt, not a
  /// suspension of physics.
  final bool userRequested;

  final _progress = StreamController<CleanupProgress>.broadcast();

  final Queue<_PendingSegment> _queue = Queue<_PendingSegment>();
  LlmSessionHandle? _session;
  int? _recordingId;
  int _queued = 0;
  int _cleaned = 0;
  AppFailure? _failure;

  /// How the last completed run ended, surviving the `_reset` that clears
  /// [_failure]. Read by [recleanRecording], which is awaited by a menu action
  /// that has to report back.
  AppFailure? _lastRunFailure;

  Future<void>? _drainTask;

  /// Progress for whichever recording is being cleaned.
  Stream<CleanupProgress> get progress => _progress.stream;

  /// True when cleanup is running or queued for [recordingId].
  bool isActiveFor(int recordingId) => _recordingId == recordingId;

  bool get isEnabled => scheduler.llmAvailable;

  /// Prepares to collect a recording's segments. Loads nothing.
  ///
  /// Returns a failure only when cleanup cannot happen at all on this device.
  /// Everything else is reported through [progress].
  Future<Result<void>> beginRecording(int recordingId) async {
    await _reset();
    _recordingId = recordingId;

    if (!scheduler.llmAvailable) {
      return const Err(
        AppFailure(
          FailureKind.outOfMemory,
          'Cleanup and summaries need more memory than this device has. '
          'Transcripts still work.',
        ),
      );
    }

    return const Ok(null);
  }

  /// Queues a segment. Cheap and synchronous — this is called from the capture
  /// pipeline's result handler and must not push back on it.
  void enqueue(int recordingId, {required int idx, required String text}) {
    if (_recordingId != recordingId || !scheduler.llmAvailable) return;
    if (text.trim().isEmpty) return;

    _queue.add(_PendingSegment(idx, text));
    _queued++;
    _emit();
  }

  /// Drains everything still queued and finalizes the recording.
  ///
  /// This is where all the work happens: the recognizer has stopped, the
  /// scheduler frees it where the tier requires that, and the queue runs
  /// against a model that finally has the machine to itself.
  Future<void> finish(int recordingId) async {
    if (_recordingId != recordingId) return;
    _lastRunFailure = null;

    if (!scheduler.llmAvailable) {
      await _reset();
      return;
    }

    if (await _openSession() case Err(:final failure)) {
      _failure = failure;
      _lastRunFailure = failure;
      _emit();
      await _reset();
      return;
    }

    await _drain();
    // Captured before `_reset` clears it, so a caller that awaited this run
    // can still be told how it went.
    _lastRunFailure = _failure;

    if (_cleaned > 0 && _failure == null) {
      await repository.setLlmModelId(recordingId, modelConfig.modelId);
    }

    logInfo(
      'cleanup',
      'recording $recordingId: cleaned $_cleaned of $_queued segments'
          '${_failure == null ? '' : ' (${_failure!.message})'}',
    );

    await _reset();
  }

  /// Drops whatever is queued for [recordingId], which nobody is keeping.
  Future<void> abandon(int recordingId) async {
    if (_recordingId == recordingId) await _reset();
  }

  /// Cleans a recording that is already finished.
  ///
  /// The answer to *"cleanup failed, now what"*, and the only route for
  /// recordings made before a model was downloaded. Reuses the whole queue —
  /// this is the same drain as a live recording, just seeded from the database
  /// instead of from the VAD.
  ///
  /// Segments already cleaned are re-cleaned rather than skipped: a re-run is
  /// something the user asked for, usually because they changed the correction
  /// hints or the model, and quietly doing less than asked is worse than the
  /// cost of doing it again.
  Future<Result<void>> recleanRecording(int recordingId) async {
    if (!scheduler.llmAvailable) {
      return const Err(
        AppFailure(
          FailureKind.outOfMemory,
          'Cleanup needs more memory than this device has.',
        ),
      );
    }

    final segments = await repository.segmentsOf(recordingId);
    final spoken = segments.where((s) => !s.isGap && s.text.trim().isNotEmpty);
    if (spoken.isEmpty) {
      return const Err(
        AppFailure(
          FailureKind.engineFailed,
          'There is no transcript to clean up yet.',
        ),
      );
    }

    await _reset();
    _recordingId = recordingId;

    for (final segment in spoken) {
      _queue.add(_PendingSegment(segment.idx, segment.text));
      _queued++;
    }
    _emit();

    await finish(recordingId);
    final failure = _lastRunFailure;
    return failure == null ? const Ok(null) : Err(failure);
  }

  /// Loads the model and opens a session bound to the current hint set.
  ///
  /// In the LLM's queue, like the lines that follow: an import or a replay that
  /// needs the model gone waits there for the load to end.
  Future<Result<void>> _openSession() => scheduler.withLlm(() async {
    final loaded = await scheduler.loadInto(
      ModelSlot.llm,
      modelConfig.memoryEstimate(),
      () => runtime.load(modelConfig),
      userRequested: userRequested,
      loaded: runtime.holds(modelConfig),
    );
    switch (loaded) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: final host):
        // Read once per recording, not per segment: the hints are part of the
        // instructions, which are fixed for the session's life.
        final hints = await repository.corrections();
        _session = await host.createSession(system: cleanupInstructions(hints));
        return const Ok(null);
    }
  });

  /// Drains the queue, joining a drain already in flight.
  ///
  /// Joining rather than returning at once is what lets [_reset] and a second
  /// [finish] wait: tearing the session down mid-generation would lose the
  /// cleanup for the rest of the recording.
  Future<void> _drain() {
    final running = _drainTask;
    if (running != null) return running;

    final task = _runDrain().whenComplete(() => _drainTask = null);
    _drainTask = task;
    return task;
  }

  Future<void> _runDrain() async {
    while (_queue.isNotEmpty && _failure == null) {
      final pending = _queue.removeFirst();
      await _cleanOne(pending);
    }
  }

  Future<void> _cleanOne(_PendingSegment pending) async {
    final session = _session;
    final recordingId = _recordingId;
    if (session == null || recordingId == null) return;

    try {
      final cleaned = await scheduler.withLlm(
        () => cleanLine(session, pending.text),
      );

      if (cleaned == null) {
        // The single most important rule in this path: cleanup is an
        // enhancement layered over the record and must never be able to lose
        // it. Nothing is written, `displayText` keeps returning the raw text.
        logWarning(
          'cleanup',
          'segment ${pending.idx} produced no usable text; keeping the raw '
              'transcript',
        );
      } else {
        await repository.setCleanedText(recordingId, pending.idx, cleaned);
      }

      _cleaned++;
      _emit();
    } on Object catch (error, stack) {
      logError('cleanup', 'segment ${pending.idx} failed', error, stack);
      _failure = AppFailure(
        FailureKind.engineFailed,
        "Couldn't clean up this recording. The transcript is unchanged.",
        cause: error,
      );
      _emit();
    }
  }

  void _emit() {
    final recordingId = _recordingId;
    if (recordingId == null || _progress.isClosed) return;
    _progress.add(
      CleanupProgress(
        recordingId: recordingId,
        done: _cleaned,
        total: _queued,
        failure: _failure,
      ),
    );
  }

  Future<void> _reset() async {
    // Cleared first so a drain still in flight sees an empty queue and stops
    // at its next iteration; then awaited, so the session is never disposed
    // out from under a generation that is running.
    _queue.clear();
    await _drainTask;

    _queued = 0;
    _cleaned = 0;
    _failure = null;
    _recordingId = null;

    final session = _session;
    _session = null;
    await session?.dispose();
  }

  Future<void> dispose() async {
    await _reset();
    if (!_progress.isClosed) await _progress.close();
  }
}
