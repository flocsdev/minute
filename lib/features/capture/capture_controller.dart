/// The record button's state machine.
///
/// Wiring only: it owns no logic beyond sequencing model readiness in front of
/// [CaptureSession], which is where the pipeline lives.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/logging.dart';
import '../../core/result.dart';
import '../calendar/calendar_namer.dart';
import '../library/recording.dart';
import '../playback/playback_guard.dart';
import 'asr/asr_engine.dart';
import 'background/recording_keep_alive.dart';
import 'capture_session.dart';
import 'transcript_follow_up.dart';

/// What the record control is doing. A Dart 3 sealed class rather than a
/// freezed union — see decision T2.
sealed class RecordUiState {
  const RecordUiState();

  /// What pressing Record does now, wherever it is pressed.
  RecordPress get onPress => switch (this) {
    RecordIdle() || RecordFailed() => RecordPress.start,
    RecordDownloadingModel() || RecordPreparing() => RecordPress.none,
    RecordCapturing(:final capture) when capture.isActive => RecordPress.open,
    RecordCapturing(:final capture) => switch (capture.status) {
      CaptureStatus.finishing || CaptureStatus.discarding => RecordPress.none,
      _ => RecordPress.start,
    },
  };

  /// Whether [recording] is the one being made right now.
  ///
  /// Its row does not say: [RecordingLifecycle.recording] is also what the app
  /// leaves behind when it is killed in the middle of one. And for a moment
  /// there is a row and not yet a capture that names it, so until one does,
  /// any unfinished row may be it.
  bool isMaking(Recording recording) =>
      recording.state == RecordingLifecycle.recording &&
      switch (this) {
        RecordIdle() || RecordDownloadingModel() || RecordFailed() => false,
        RecordPreparing() => true,
        RecordCapturing(:final capture) =>
          capture.recordingId == null || capture.recordingId == recording.id,
      };
}

enum RecordPress {
  /// Starts a recording.
  start,

  /// Opens the screen of the one there is.
  open,

  /// One is on its way, or being put away.
  none,
}

final class RecordIdle extends RecordUiState {
  const RecordIdle();
}

/// First run, or after the model was deleted. 226 MiB is not instant and
/// pretending otherwise reads as a hang.
final class RecordDownloadingModel extends RecordUiState {
  const RecordDownloadingModel({
    required this.modelName,
    required this.receivedBytes,
    required this.totalBytes,
  });

  final String modelName;
  final int receivedBytes;
  final int totalBytes;

  double get fraction => totalBytes == 0 ? 0 : receivedBytes / totalBytes;
}

/// Loading the model into the ASR isolate.
final class RecordPreparing extends RecordUiState {
  const RecordPreparing();
}

final class RecordCapturing extends RecordUiState {
  const RecordCapturing(this.capture);
  final CaptureState capture;
}

/// The last press of Record did not end in a recording that finished on its
/// own terms. Stays until it is dismissed or Record is tapped again.
final class RecordFailed extends RecordUiState {
  const RecordFailed(this.failure);

  /// Its kind decides what the failure band offers to do about it.
  final AppFailure failure;

  /// True when there was a recording and it ended early, false when there never
  /// was one.
  bool get recordingEnded => failure is RecordingEnded;

  String get message => failure.message;
}

/// What a speech model that could not be fetched means to someone who just
/// tapped Record.
///
/// `ModelTransfers` describes the download, which is the right thing under a
/// download's own row in Settings. Here nobody asked for a download, so the
/// message names the model and says what to do. All of them are
/// [FailureKind.modelMissing], because that is where the user stands: there is
/// no speech model, and Models is where to get one.
@visibleForTesting
AppFailure speechModelFailure(AppFailure download) => AppFailure(
  FailureKind.modelMissing,
  switch (download.kind) {
    FailureKind.cancelled =>
      'Recording needs the speech model, and its download was cancelled. Tap '
          'Record to download it again.',
    FailureKind.networkUnavailable =>
      "The speech model couldn't be downloaded. Check your connection, then "
          'tap Record to try again.',
    FailureKind.modelCorrupt =>
      'The speech model arrived damaged and was removed. Tap Record to '
          'download it again.',
    FailureKind.io || FailureKind.storageFull =>
      "The speech model couldn't be saved on this phone. Free up some space, "
          'then tap Record to try again.',
    FailureKind.notFound =>
      "The speech model can't be downloaded any more. Choose another one in "
          'Models.',
    _ =>
      "The speech model isn't ready. Check it in Models, then tap Record "
          'again.',
  },
  cause: download,
);

/// Sequences model download → model load → capture.
class CaptureController extends Notifier<RecordUiState> {
  CaptureSession? _session;

  /// True while [stop] or [discard] is taking the session apart, so a failure
  /// that arrives in the middle of it does not take it apart a second time.
  bool _stopping = false;

  @override
  RecordUiState build() {
    ref.onDispose(() {
      _session?.dispose();
      _idleLevel.dispose();
    });
    return const RecordIdle();
  }

  /// The level trace's source, at ~8 Hz.
  ///
  /// Exposed as a plain listenable rather than as provider state: a provider
  /// invalidation per audio buffer would rebuild the widget tree eight times a
  /// second for no reason (`docs/design/00-system.md`). A placeholder stands
  /// in between recordings so the widget never has to handle null.
  ValueListenable<double> get level => _session?.level ?? _idleLevel;

  final ValueNotifier<double> _idleLevel = ValueNotifier<double>(0);

  bool get isRecording => _session?.state.status == CaptureStatus.recording;

  /// Starts if idle, stops if recording.
  Future<void> toggle() async {
    if (isRecording) {
      await stop();
    } else {
      await start();
    }
  }

  Future<void> start() async {
    if (_session != null) return;
    dismissFailure();

    // Recording always wins. A long agent run holds the scheduler's LLM queue
    // for minutes, and on a 6 GB device ASR cannot get its slot until it
    // yields — so the request goes out before any model work begins. Advisory:
    // the loop finishes its current iteration and synthesizes, which takes
    // seconds, rather than being killed and losing what it already found. A
    // killed process loses the recording; an interrupted answer loses nothing
    // that cannot be asked again.
    ref.read(inferenceSchedulerProvider).requestPreempt();

    // The same rule against a replay: an import or a deferred recording being
    // transcribed shares the ASR isolate with the live path. It stops at its
    // next chunk and resumes after Stop; the recording does not wait for more
    // than that chunk. Held until the session ends, so nothing queued behind it
    // can start in between.
    try {
      final replay = await ref.read(deferredTranscriberProvider.future);
      await replay?.hold();
      await _start();
    } on Object catch (error, stack) {
      logError('capture', 'recording could not start', error, stack);
      state = RecordFailed(
        AppFailure(
          FailureKind.engineFailed,
          "The recording couldn't start. Tap Record to try again. If it "
          'keeps happening, close Minute and open it again.',
          cause: error,
        ),
      );
      final abandoned = _session;
      _session = null;
      await abandoned?.dispose();
    } finally {
      // Every way out of `_start` that leaves no session is a recording that
      // never began, and must not keep imports waiting for it.
      if (_session == null) await _releaseReplay();
    }
  }

  /// Clears a failure the user has read.
  void dismissFailure() {
    if (state is RecordFailed) state = const RecordIdle();
  }

  /// Lets replays run again after a recording. Never throws: it is called on
  /// the ways out, and an import that waits is the lesser problem.
  Future<void> _releaseReplay() async {
    try {
      (await ref.read(deferredTranscriberProvider.future))?.release();
    } on Object catch (error, stack) {
      logError('capture', 'could not release the replays', error, stack);
    }
  }

  /// Lets go of a session that failed on its own while recording, so the next
  /// tap on Record starts a new one. [CaptureSession] has already closed the
  /// microphone and kept the audio.
  Future<void> _letGo(CaptureSession session) async {
    if (_stopping || _session != session) return;
    _session = null;
    try {
      await session.dispose();
    } on Object catch (error, stack) {
      logError('capture', 'could not dispose a failed session', error, stack);
    }
    await _releaseReplay();
  }

  Future<void> _start() async {
    // Through the same jobs Settings uses: a model already on its way is
    // joined rather than fetched twice into the same file, and one the
    // `models` table records as verified costs a stat, not a SHA-256 pass —
    // this used to hash every required model on every press of Record.
    final ready = await ref
        .read(modelTransfersProvider)
        .ensureAll(
          await ref.read(requiredModelsProvider.future),
          onProgress: (download) {
            final progress = download.progress;
            state = RecordDownloadingModel(
              modelName: progress.modelName,
              receivedBytes: progress.receivedBytes,
              totalBytes: progress.totalBytes,
            );
          },
        );

    switch (ready) {
      case Err<Object?>(:final failure):
        logWarning('capture', 'model unavailable: ${failure.message}');
        state = RecordFailed(speechModelFailure(failure));
        return;
      case Ok<Object?>():
        break;
    }

    state = const RecordPreparing();

    // Asked before the service starts, not after. Without POST_NOTIFICATIONS
    // the foreground service fails *silently* on Android 13+, which means
    // recording appears to work right up until the screen locks.
    final canRunInBackground = await PlatformKeepAlive.ensurePermissions();
    if (!canRunInBackground) {
      logWarning('capture', 'recording will stop when the app is backgrounded');
    }

    final chunkDir = await ref.read(chunkDirectoryProvider.future);

    // Assembled from the assets' declared roles, in one place shared with
    // re-transcription — a transducer has no file called `model.int8.onnx`,
    // and two copies of that mapping is two chances to disagree.
    final modelPaths = await ref.read(asrModelPathsProvider.future);
    if (modelPaths == null) {
      state = const RecordFailed(
        AppFailure(
          FailureKind.modelMissing,
          "The speech model isn't on this phone. Download it in Models, then "
          'tap Record again.',
        ),
      );
      return;
    }

    // Brings the scheduler up before the first model load, so residency is
    // decided by a real memory reading rather than by whatever loads first.
    await ref.read(inferenceReadyProvider.future);

    // Read once, at the tap. A preference changed mid-recording must not
    // change what this session is doing — deferred and live differ in what is
    // loaded before the microphone opens, so switching halfway is not a thing
    // that can be honoured.
    final prefs = ref.read(preferencesProvider).value;
    final deferred = prefs?.deferredTranscription ?? false;

    // The model pass, only when the user asked for it after every recording.
    // Off, Stop goes straight to the summary instead of first re-generating
    // the whole transcript a token at a time. Null too on a device that cannot
    // run the model, or before the model has been downloaded — cleanup is an
    // enhancement layered over the record, never a precondition for it.
    final cleanup = (prefs?.llmCleanupAfterRecording ?? false)
        ? await ref.read(cleanupServiceProvider.future)
        : null;

    // Null until the speaker model has been downloaded. An unattributed
    // transcript is a perfectly good transcript.
    final attributor = await ref.read(speakerAttributorProvider.future);

    final session = CaptureSession(
      source: ref.read(audioSourceProvider),
      engine: ref.read(asrEngineProvider),
      repository: ref.read(recordingRepositoryProvider),
      cleanup: cleanup,
      ruleCleanup: ref.read(ruleCleanupProvider),
      attributor: attributor,
      modelPaths: modelPaths,
      chunkDirectory: chunkDir,
      // Deferred capture keeps its audio regardless — the session enforces
      // that, because the audio is the only record until it has been read.
      retainChunks: prefs?.retainAudio ?? false,
      mode: deferred ? CaptureMode.deferred : CaptureMode.live,
      keepAlive: canRunInBackground
          ? ref.read(keepAliveProvider)
          : const NoopKeepAlive(),
      scheduler: ref.read(inferenceSchedulerProvider),
    );
    _session = session;

    final subscription = session.states.listen((capture) {
      final failure = capture.failure;
      if (capture.status != CaptureStatus.failed || failure == null) {
        state = RecordCapturing(capture);
        return;
      }
      state = RecordFailed(failure);
      // One that never began is taken apart below, where it was built.
      if (capture.recordingId != null) unawaited(_letGo(session));
    });
    ref.onDispose(subscription.cancel);

    // Immediately before the microphone opens, so a player started at any
    // point before this — during a model download, say — is caught too. A
    // player still holding Android's audio focus loses it to `record`, and
    // that loss arrives as an interruption that would pause this recording
    // before its first word (`JustAudioPlaybackEngine`).
    await ref.read(playbackGuardProvider).releaseForRecording();

    final id = await session.start(
      uuid: newRecordingId(),
      title: timestampTitle(DateTime.now()),
    );
    if (id == null) {
      // start() already emitted the failure state.
      await session.dispose();
      _session = null;
      return;
    }

    // Beside the recording, with the microphone already open: a calendar that
    // is slow or broken costs the recording its name and nothing else.
    if (prefs?.namesFromCalendar ?? false) {
      unawaited(ref.read(calendarNamerProvider).name(id));
    }
  }

  /// The user pressed Pause. Their decision, and reversible only by them.
  Future<void> pause() async => _session?.pause();

  /// The user pressed Resume — the only path back to recording from either a
  /// pause or an interruption. Never called automatically.
  Future<void> resume() async {
    final session = _session;
    if (session == null) return;
    await session.resume();
    // The microphone could not be had back, and the session finished itself
    // with what it had. It still needs everything Stop does after that: the
    // transcript, the summary, and room for the next recording.
    if (session.state.status == CaptureStatus.done) await stop();
  }

  /// Ends the recording, and hands it back once it is in the archive.
  ///
  /// Null when there is nothing to go to: nothing was running, or what was
  /// running failed, and then [state] says so. Cleaning up, transcribing and
  /// summarising go on after this has returned, and the recording's own row
  /// reports them.
  Future<Recording?> stop() async {
    final session = _session;
    if (session == null || _stopping) return null;
    final recordingId = session.state.recordingId;

    final saved = await Future.any([
      session.saved.then((_) => true),
      _finish(session),
    ]);
    if (!saved || recordingId == null) return null;
    try {
      return await ref.read(recordingRepositoryProvider).byId(recordingId);
    } on Object catch (error, stack) {
      // It is in the archive all the same, and that is where this leaves them.
      logError('capture', 'could not read a saved recording', error, stack);
      return null;
    }
  }

  /// Takes [session] apart and starts what follows it. True when it left a
  /// recording behind. Never throws, because [stop] may no longer be waiting.
  Future<bool> _finish(CaptureSession session) async {
    _stopping = true;
    final recordingId = session.state.recordingId;
    final failed = session.state.status == CaptureStatus.failed;
    // The session's answer, not the mode it was built with: a live recording
    // that found no room for the recogniser at the tap is deferred too.
    final replayWith = session.isDeferred ? session.modelPaths : null;

    // Taken on the tap, because Android will not start a `dataSync` service
    // from the background — and everything after this line may outlive the
    // user's attention. Without it, leaving the app after Stop froze cleanup
    // and the summary ten seconds later.
    final processing = ref.read(processingKeepAliveProvider);

    AppFailure? failure;
    try {
      await processing.acquire();

      // Owed *before* the work that comes first, so a process that dies during
      // cleanup or transcription still leaves the debt on disk for the next
      // launch to pay.
      if (recordingId != null &&
          !failed &&
          ref.read(summaryReadinessProvider) == LlmReadiness.ready) {
        try {
          await ref.read(summaryQueueProvider).owe(recordingId);
        } on Object catch (error) {
          logWarning('capture', 'could not queue the summary', error);
        }
      }

      await session.stop();
      failure = session.state.failure;
    } on Object catch (error, stack) {
      logError('capture', 'could not finish a recording', error, stack);
      failure = RecordingEnded(
        FailureKind.io,
        "The recording ended, but it couldn't be saved completely. What was "
        'kept is in Recordings.',
        cause: error,
      );
    }
    try {
      await session.dispose();
    } on Object catch (error, stack) {
      logError('capture', 'could not dispose a session', error, stack);
    }
    _session = null;
    _stopping = false;
    await _releaseReplay();
    state = failure == null ? const RecordIdle() : RecordFailed(failure);

    // One that ended because the microphone could not be had back is a failure
    // to say, and still a recording to transcribe and summarise.
    final complete = session.state.status == CaptureStatus.done;
    if (complete && recordingId != null) {
      unawaited(_followUp(recordingId, replayWith, claim: processing));
    } else {
      await processing.release();
    }
    return failure == null && complete;
  }

  /// What a saved recording still needs: its transcript when it was deferred,
  /// then everything a transcript is followed by. Releases [claim].
  Future<void> _followUp(
    int recordingId,
    AsrModelPaths? replayWith, {
    required ProcessingKeepAlive claim,
  }) async {
    if (replayWith != null) {
      try {
        // Before the summary, because the summary needs it: attempted against
        // a recording with no transcript it fails and spends an attempt. The
        // queue skips a recording until it is `ready`, which is what this
        // produces.
        await _transcribe(recordingId, replayWith);
      } on Object catch (error, stack) {
        // The audio is there, and the recording offers to do this again.
        logError('capture', 'could not transcribe', error, stack);
        await claim.release();
        return;
      }
    }
    await runTranscriptFollowUp(ref, recordingId, claim: claim);
  }

  /// The user threw the recording away. None of what follows [stop] follows
  /// this: no transcript, no summary, no search.
  Future<void> discard() async {
    final session = _session;
    if (session == null || _stopping) return;

    AppFailure? failure;
    _stopping = true;
    try {
      await session.discard();
    } on Object catch (error, stack) {
      logError('capture', 'could not discard a recording', error, stack);
      failure = RecordingEnded(
        FailureKind.io,
        "The recording ended, but it couldn't be discarded. Delete it from "
        'Recordings.',
        cause: error,
      );
    }
    try {
      await session.dispose();
    } on Object catch (error, stack) {
      logError('capture', 'could not dispose a session', error, stack);
    }
    _session = null;
    _stopping = false;
    await _releaseReplay();
    state = failure == null ? const RecordIdle() : RecordFailed(failure);
  }

  /// Runs a deferred recording's transcription.
  ///
  /// The user is shown the recording and the work reports itself through
  /// `DeferredTranscriber.progress`. A failure here leaves the audio intact and
  /// the recording re-runnable — it is never a lost recording.
  Future<void> _transcribe(int recordingId, AsrModelPaths modelPaths) async {
    final transcriber = await ref.read(deferredTranscriberProvider.future);
    if (transcriber == null) return;
    await transcriber.transcribe(recordingId, modelPaths);
  }
}

final captureControllerProvider =
    NotifierProvider<CaptureController, RecordUiState>(CaptureController.new);
