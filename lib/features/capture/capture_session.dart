/// One recording, from tap to transcript.
///
/// Plain Dart with constructor-injected collaborators: no Riverpod reads, no
/// `BuildContext`, no widgets. The notifier above it is wiring, and this is
/// where the logic lives (`docs/eng/02-architecture.md` §1).
///
/// The pipeline:
///
///   pcm16 bytes → float32 → resample to 16 kHz → ASR isolate
///     → Silero VAD cuts utterances → SenseVoice decodes → segments → drift
///     ↘ 30 s chunk WAVs on disk, for retention
///
/// Everything before the isolate boundary is cheap per-buffer work on whatever
/// isolate the caller lives on. Everything expensive is on the far side.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/inference/inference_scheduler.dart';
import '../../core/logging.dart';
import '../../core/memory_probe.dart';
import '../../core/result.dart';
import '../cleanup/cleanup_service.dart';
import '../cleanup/rule_cleanup.dart';
import '../library/recording.dart';
import '../library/recording_repository.dart';
import '../speakers/speaker_attributor.dart';
import 'asr/asr_engine.dart';
import 'asr/deferred_transcriber.dart';
import 'audio/audio_source.dart';
import 'audio/input_level_monitor.dart';
import 'audio/pcm.dart';
import 'audio/resampler.dart';
import 'background/recording_keep_alive.dart';

/// Whether the recogniser runs during the recording or after it.
enum CaptureMode {
  /// Transcribe as the user speaks. The transcript exists the moment the
  /// recording ends, and the recogniser spends the whole meeting racing a
  /// microphone on a device that is also encoding WAVs and driving a UI.
  live,

  /// Record to disk now, transcribe afterwards.
  ///
  /// Nothing is loaded and nothing is decoded while the microphone is open, so
  /// capture costs almost nothing and cannot thermally throttle itself. The
  /// transcript arrives minutes later instead of instantly, and the audio has
  /// to be retained for long enough to produce it — which is why this mode
  /// keeps chunks regardless of the retention preference until it is done.
  deferred,
}

/// Where a capture is.
///
/// The state matrix in `docs/design/00-system.md` is drawn from this, so
/// every value here has a designed appearance and none is a fallback.
enum CaptureStatus {
  idle,

  /// Between the tap and the first audio buffer. The UI is already the
  /// recording UI — never a spinner.
  starting,

  /// The microphone is live.
  recording,

  /// The user pressed Pause. Their decision, reversible by them.
  paused,

  /// Something took the microphone. **Not** the same as [paused]: the user did
  /// not choose it and has to be told why.
  interrupted,

  /// Audio has stopped; the tail of the transcript is still committing.
  finishing,

  /// Audio has stopped and nothing is being kept: the user threw the
  /// recording away. Not [finishing], which every screen reports as saving.
  discarding,

  /// Everything is committed.
  done,

  failed,
}

/// A recording was under way and ended before the user ended it. What was
/// captured is kept.
///
/// A type and not a [FailureKind]: the kind says what the user can do about it,
/// and the same kind also stops recordings that never began.
class RecordingEnded extends AppFailure {
  const RecordingEnded(super.kind, super.message, {super.cause});
}

/// What the UI needs to know, and nothing more.
///
/// The level trace is deliberately **not** here. It updates eight times a
/// second, and pushing that through a provider would rebuild the widget tree
/// eight times a second for no reason (`docs/design/00-system.md`). It rides
/// on a `ValueNotifier` instead.
@immutable
class CaptureState {
  const CaptureState({
    this.status = CaptureStatus.idle,
    this.mode = CaptureMode.live,
    this.recordingId,
    this.elapsed = Duration.zero,
    this.effectiveSampleRate = 16000,
    this.resamplerEngaged = false,
    this.segmentCount = 0,
    this.speechDecoded = Duration.zero,
    this.computeSpent = Duration.zero,
    this.chunkBytesOnDisk = 0,
    this.modelLoadTime,
    this.wavHeaderCheck,
    this.heardAnything = false,
    this.inputLevel = InputLevel.fine,
    this.inputRoute,
    this.interruptionReason,
    this.failure,
    this.deferredForMemory = false,
  });

  final CaptureStatus status;

  /// Live or deferred. Carried in the state rather than read from a preference
  /// by the UI, because the mode is fixed at the tap: a preference changed
  /// mid-recording must not change what this screen claims is happening.
  final CaptureMode mode;

  /// True when this recording will be transcribed after it ends rather than
  /// during it — so nothing will appear in the transcript pane, and the screen
  /// has to say that instead of promising words as people speak.
  bool get isDeferred => mode == CaptureMode.deferred;

  /// True when this recording was meant to be live and is deferred because the
  /// phone had no room for the speech model at the tap. The screen says so:
  /// "written after you stop" with no reason reads as a setting the user does
  /// not remember changing.
  final bool deferredForMemory;

  final int? recordingId;

  /// How much audio has been captured, counted in samples. Time paused or
  /// interrupted is not in it.
  final Duration elapsed;

  /// What the platform actually delivered.
  final int effectiveSampleRate;

  /// True when the resampler is doing real work. If the effective rate is not
  /// 16000 and this is false, sherpa is being fed the wrong rate and will
  /// transcribe nonsense without reporting an error.
  final bool resamplerEngaged;

  final int segmentCount;

  /// Speech that reached the recognizer — not elapsed time. The VAD does not
  /// decode silence, which is most of a meeting.
  final Duration speechDecoded;

  final Duration computeSpent;
  final int chunkBytesOnDisk;

  /// Reported once per app launch. A second value means the isolate died.
  final Duration? modelLoadTime;

  /// The `readWave` round-trip result for this recording's first chunk.
  final String? wavHeaderCheck;

  /// False until the first segment lands.
  final bool heardAnything;

  /// What the microphone is being given.
  ///
  /// Surfaced because a level problem is otherwise invisible: the recognisers
  /// do not report one, and a phone too far from the table produces a
  /// transcript rather than an error. `InputLevelMonitor.adviceFor` turns this
  /// into the sentence the recording screen shows.
  final InputLevel inputLevel;

  /// Which microphone this is coming from, or null until the platform has
  /// said. Shown under the meter: a recording that sounds thin may simply be
  /// coming from somewhere other than the phone
  /// (`docs/eng/13-capture-quality-plan.md` §2).
  final InputRoute? inputRoute;

  /// Why the microphone went away. Present only while [CaptureStatus.interrupted].
  final String? interruptionReason;

  /// Why this recording ended, or never began. Typed, because what the user
  /// can do next depends on the kind and not on the wording.
  final AppFailure? failure;

  bool get isLive => status == CaptureStatus.recording;

  bool get isActive => switch (status) {
    CaptureStatus.starting ||
    CaptureStatus.recording ||
    CaptureStatus.paused ||
    CaptureStatus.interrupted => true,
    _ => false,
  };

  /// Compute over elapsed recording time — what the user waits through.
  double get realTimeFactor => elapsed.inMicroseconds == 0
      ? 0
      : computeSpent.inMicroseconds / elapsed.inMicroseconds;

  /// Compute over speech alone — the recognizer's own throughput.
  double get decodeRealTimeFactor => speechDecoded.inMicroseconds == 0
      ? 0
      : computeSpent.inMicroseconds / speechDecoded.inMicroseconds;

  CaptureState copyWith({
    CaptureStatus? status,
    CaptureMode? mode,
    int? recordingId,
    Duration? elapsed,
    int? effectiveSampleRate,
    bool? resamplerEngaged,
    int? segmentCount,
    Duration? speechDecoded,
    Duration? computeSpent,
    int? chunkBytesOnDisk,
    Duration? modelLoadTime,
    String? wavHeaderCheck,
    bool? heardAnything,
    InputLevel? inputLevel,
    InputRoute? inputRoute,
    String? interruptionReason,
    bool clearInterruption = false,
    AppFailure? failure,
    bool? deferredForMemory,
  }) => CaptureState(
    status: status ?? this.status,
    mode: mode ?? this.mode,
    recordingId: recordingId ?? this.recordingId,
    elapsed: elapsed ?? this.elapsed,
    effectiveSampleRate: effectiveSampleRate ?? this.effectiveSampleRate,
    resamplerEngaged: resamplerEngaged ?? this.resamplerEngaged,
    segmentCount: segmentCount ?? this.segmentCount,
    speechDecoded: speechDecoded ?? this.speechDecoded,
    computeSpent: computeSpent ?? this.computeSpent,
    chunkBytesOnDisk: chunkBytesOnDisk ?? this.chunkBytesOnDisk,
    modelLoadTime: modelLoadTime ?? this.modelLoadTime,
    wavHeaderCheck: wavHeaderCheck ?? this.wavHeaderCheck,
    heardAnything: heardAnything ?? this.heardAnything,
    inputLevel: inputLevel ?? this.inputLevel,
    inputRoute: inputRoute ?? this.inputRoute,
    interruptionReason: clearInterruption
        ? null
        : interruptionReason ?? this.interruptionReason,
    failure: failure ?? this.failure,
    deferredForMemory: deferredForMemory ?? this.deferredForMemory,
  );
}

/// Drives a single recording.
class CaptureSession {
  CaptureSession({
    required this.source,
    required this.engine,
    required this.repository,
    required this.modelPaths,
    required this.chunkDirectory,
    this.cleanup,
    this.ruleCleanup,
    this.attributor,
    this.keepAlive = const NoopKeepAlive(),
    this.requestedSampleRate = 16000,
    this.retainChunks = false,
    this.mode = CaptureMode.live,
    this.clock = DateTime.now,
    this.scheduler,
  });

  final AudioSource source;

  /// Outlives the session: its models are expensive and must persist across
  /// recordings.
  final AsrEngine engine;

  final RecordingRepository repository;
  final AsrModelPaths modelPaths;

  /// Parent of the per-recording chunk directories.
  final Directory chunkDirectory;

  /// Cleans segments as they land. Null on devices with no local LLM, and on
  /// any path that must work without one — nothing here may block a recording
  /// because the cleanup model would not load.
  final CleanupService? cleanup;

  /// The model-free cleanup, written as each segment lands. Runs whether or
  /// not [cleanup] does — it costs nothing and needs no model.
  final RuleCleanup? ruleCleanup;

  /// Names the voices as segments land. Null when the speaker model has not
  /// been downloaded — an unattributed transcript, never a failed recording.
  final SpeakerAttributor? attributor;

  /// Keeps the process alive and the microphone exemption granted while the
  /// screen is off.
  final RecordingKeepAlive keepAlive;

  final int requestedSampleRate;

  /// Phase 2 still discards chunk WAVs at finalization. Per-recording audio
  /// retention is a product decision with its own UI.
  final bool retainChunks;

  /// Live or deferred transcription.
  ///
  /// In [CaptureMode.deferred] this session produces no transcript at all — it
  /// captures audio and marks the recording `transcribing`. `DeferredTranscriber`
  /// is what finishes the job, and the audio is kept until it has.
  final CaptureMode mode;

  /// Asked for room before a live recording loads the recogniser. Null skips
  /// the check.
  final InferenceScheduler? scheduler;

  /// Set at [start] when a live recording found no room for the recogniser
  /// and became a deferred one. Never set back: what is loaded cannot change
  /// once the microphone is open.
  bool _deferredForMemory = false;

  bool get _isDeferred => mode == CaptureMode.deferred || _deferredForMemory;

  /// Whether this recording is transcribed after it ends — chosen, or because
  /// there was no room at the tap. What Stop has to know.
  bool get isDeferred => _isDeferred;

  /// Wall clock, injectable so the capture-rate measurement and the length of
  /// an interruption are testable.
  ///
  /// Real elapsed time is the whole mechanism — a test that fed two seconds of
  /// samples in a microsecond would otherwise measure a rate of several
  /// million hertz, which is exactly what the snapping guard rejects.
  final DateTime Function() clock;

  final _states = StreamController<CaptureState>.broadcast();

  /// The level trace's data source. Updated per audio buffer and read by a
  /// `CustomPainter` inside a `RepaintBoundary` — never through Riverpod.
  final ValueNotifier<double> level = ValueNotifier<double>(0);

  final InputLevelMonitor _inputLevel = InputLevelMonitor();

  late Resampler _resampler;
  StreamSubscription<Uint8List>? _pcm;
  StreamSubscription<AsrOutput>? _asrOutputs;
  StreamSubscription<CaptureInterruption>? _interruptions;
  Completer<void>? _pcmDone;
  final _saved = Completer<void>();

  Directory? _sessionDir;
  DateTime? _interruptedAt;

  /// The interruptions written into the timeline so far.
  Duration _gaps = Duration.zero;
  int _samplesCaptured = 0;
  int _nextSegmentIndex = 0;

  /// How long to count samples before trusting the measured capture rate.
  static const Duration _rateWindow = Duration(seconds: 2);

  DateTime? _rateWindowStart;
  int _rateWindowSamples = 0;
  bool _rateSettled = false;
  Future<void> _writes = Future<void>.value();

  CaptureState _state = const CaptureState();

  CaptureState get state => _state;

  /// The recording's length on its own timeline: what was captured, plus the
  /// interruptions written into it.
  ///
  /// Not the clock. A user's Pause stops the microphone and writes no gap, so
  /// neither the transcript nor the audio has that time in it.
  Duration get _timelineLength => _state.elapsed + _gaps;

  Stream<CaptureState> get states => _states.stream;

  /// Whether the recogniser can be loaded for a live recording.
  ///
  /// Never waits for the LLM: a summary or an answer in progress could hold it
  /// for minutes, and the user has just pressed Record. A refusal costs this
  /// recording its live transcript, not its audio.
  Future<bool> _roomForRecogniser() async {
    final arbiter = scheduler;
    final estimate = modelPaths.residentEstimateBytes;
    if (arbiter == null || estimate == null) return true;
    if (engine.loadedKey == modelPaths.loadKey) return true;
    final room = await arbiter.reserve(
      ModelSlot.asr,
      ModelMemoryEstimate.resident(estimate),
      mayWaitForLlm: false,
    );
    return room.isOk;
  }

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  /// Records until [stop].
  ///
  /// Returns the recording's id, or null if it could not start. Failures come
  /// back as a [CaptureStatus.failed] state rather than an exception, because
  /// nothing about a failure may discard what was already captured.
  Future<int?> start({required String uuid, required String title}) async {
    if (_state.isActive) return _state.recordingId;

    if (!await source.ensurePermission()) {
      _emit(
        _state.copyWith(
          status: CaptureStatus.failed,
          failure: const AppFailure(
            FailureKind.permissionDenied,
            "Minute isn't allowed to use the microphone. Allow it in "
            'Settings, then tap Record again. The audio stays on this phone.',
          ),
        ),
      );
      return null;
    }

    _emit(CaptureState(status: CaptureStatus.starting, mode: mode));

    try {
      return await _open(uuid: uuid, title: title);
    } on Object catch (error, stack) {
      logError('capture', 'could not start', NoUserText(error), stack);
      await _closeMicrophone();
      await _letGoOfPhone();
      await _discardUnstarted();
      _emit(
        CaptureState(
          status: CaptureStatus.failed,
          mode: mode,
          failure: AppFailure(
            FailureKind.engineFailed,
            "The recording couldn't start. Tap Record to try again. If it "
            'keeps happening, close Minute and open it again.',
            cause: error,
          ),
        ),
      );
      return null;
    }
  }

  /// Everything between the permission and the first buffer.
  Future<int> _open({required String uuid, required String title}) async {
    // Load before the microphone opens: a 226 MiB model taking a second to
    // load while audio already streams would drop the opening of the meeting.
    //
    // Deferred capture loads nothing. It still has to initialize the bindings,
    // because chunks are written with sherpa's own WAV writer — but no
    // recogniser, no VAD and no speaker model are resident while the
    // microphone is open, which is the entire point of the mode.
    // A recording is never refused for want of memory for the recogniser.
    // Deferred capture already exists for "audio now, transcript later", and
    // it loads nothing — so that is where a live recording goes when the
    // model will not fit, rather than to an error with the meeting still
    // happening.
    // Held for the whole recording, deferred or live: no LLM work starts
    // while the microphone is open. Taken before the reservation so nothing
    // can unload the recogniser between its load and the first chunk.
    _releaseRecogniser = scheduler?.claimRecogniser();
    if (!_isDeferred && !await _roomForRecogniser()) {
      _deferredForMemory = true;
      _emit(
        _state.copyWith(mode: CaptureMode.deferred, deferredForMemory: true),
      );
      logWarning(
        'asr',
        'no room for ${modelPaths.modelId}; recording to transcribe after',
      );
    }

    final Duration loadTime;
    if (_isDeferred) {
      await engine.prepareRetention(modelPaths);
      loadTime = Duration.zero;
      logInfo('asr', 'deferred capture: no models loaded');
    } else {
      loadTime = await engine.load(modelPaths);
      logInfo(
        'asr',
        'models ready in ${loadTime.inMilliseconds} ms (${modelPaths.modelId})',
      );
    }

    final recording = await repository.startRecording(
      uuid: uuid,
      title: title,
      startedAt: clock(),
      asrModelId: modelPaths.modelId,
      // Deferred capture is told again when its replay finishes — that is
      // when the recogniser actually hears the audio.
      asrLanguage: modelPaths.forcedLanguage,
      effectiveSampleRate: requestedSampleRate,
    );
    _unstarted = recording.id;

    _sessionDir = Directory('${chunkDirectory.path}/$uuid');
    await _sessionDir!.create(recursive: true);

    _resampler = Resampler(inputRate: requestedSampleRate);
    _samplesCaptured = 0;
    _gaps = Duration.zero;
    _nextSegmentIndex = 0;
    // Re-measured every recording: a headset connected between two sessions
    // changes the rate, and the platform will not say so.
    _rateWindowStart = null;
    _rateWindowSamples = 0;
    _rateSettled = false;
    _inputLevel.reset();

    await engine.beginRecording(
      wavDirectory: _sessionDir!.path,
      transcribe: !_isDeferred,
    );

    // Warms the cleanup prefix while the user is still speaking, where the tier
    // allows it. Deliberately not awaited for its result: a cleanup model that
    // will not load is a recording without cleanup, never a recording that
    // fails to start.
    // Skipped entirely in deferred capture: there is no transcript to clean
    // yet, and `DeferredTranscriber` runs cleanup itself once there is one.
    final cleanupService = cleanup;
    if (cleanupService != null && !_isDeferred) {
      final ready = await cleanupService.beginRecording(recording.id);
      final failure = ready.failureOrNull;
      if (failure != null) {
        logInfo('cleanup', 'not running: ${failure.message}');
      }
    }

    // Known voices are read once here, not per utterance: the resolver
    // compares each segment against all of them, and a query per segment would
    // put a database round trip inside the capture path. Deferred capture
    // attributes at replay instead, where the embeddings are produced.
    if (!_isDeferred) await attributor?.begin();

    _asrOutputs = engine.results.listen(
      _onAsrOutput,
      onError: (Object error, StackTrace stack) {
        logError('asr', 'engine failed', error, stack);
        unawaited(
          _failWith(
            recording.id,
            RecordingEnded(
              FailureKind.engineFailed,
              'The speech model stopped working, so the recording ended. The '
              'audio up to then is saved. Tap Record to start a new one.',
              cause: error,
            ),
          ),
        );
      },
    );

    // Started in the same user gesture as the tap, before the stream opens:
    // Android 14 rejects a `microphone` foreground service started from the
    // background (`docs/eng/04-audio-capture.md` §3).
    await keepAlive.start(title: title);

    _emit(
      CaptureState(
        status: CaptureStatus.starting,
        // The effective mode: a live recording that fell back for memory is
        // deferred, and the screen must keep saying so.
        mode: _isDeferred ? CaptureMode.deferred : mode,
        deferredForMemory: _deferredForMemory,
        recordingId: recording.id,
        effectiveSampleRate: requestedSampleRate,
        modelLoadTime: loadTime > Duration.zero ? loadTime : null,
      ),
    );

    _interruptions = source.interruptions.listen(_onInterruption);

    final stream = await source.start(
      sampleRate: requestedSampleRate,
      onEffectiveSampleRate: (int rate) =>
          _onEffectiveSampleRate(recording.id, rate),
    );
    _pcmDone = Completer<void>();
    _pcm = stream.listen(
      _onPcm,
      onError: (Object error, StackTrace stack) {
        // Another app taking the input terminates the stream. Treat it exactly
        // like an interruption rather than as a crash.
        logWarning('capture', 'audio stream error', NoUserText(error));
        _onInterruption(CaptureInterruption.began);
      },
      onDone: () {
        if (_pcmDone?.isCompleted == false) _pcmDone!.complete();
      },
      cancelOnError: false,
    );
    unawaited(_readInputRoute());

    _unstarted = null;
    return recording.id;
  }

  /// The row of a recording that has no microphone yet.
  int? _unstarted;

  /// Takes back the row and the folder of a recording that never began. It
  /// holds nothing, and left alone it would sit in the archive as a recording
  /// that is still running.
  Future<void> _discardUnstarted() async {
    final id = _unstarted;
    if (id == null) return;
    _unstarted = null;
    try {
      await repository.softDelete(id);
      await _deleteChunks();
    } on Object catch (error, stack) {
      logError('capture', 'could not discard an unstarted recording', error, stack);
    }
  }

  /// Asks the platform which microphone is in use, and shows it.
  ///
  /// After `start`, because that is when `record` has set up the route; and
  /// again on every route change. Never fails a recording: an input that
  /// cannot be named is a missing label, not a problem with the audio.
  Future<void> _readInputRoute() async {
    try {
      final route = await source.currentInput();
      if (route == null || !_state.isActive || route == _state.inputRoute) {
        return;
      }
      // Not its name: people name their headphones after themselves.
      logInfo(
        'capture',
        'input: ${route.label}${androidAudioSourceNote(androidAudioSource)}',
      );
      _emit(_state.copyWith(inputRoute: route));
    } on Object catch (error) {
      logWarning('capture', 'could not read the input route', error);
    }
  }

  /// The user pressed Pause.
  Future<void> pause() async {
    if (_state.status != CaptureStatus.recording) return;
    await source.pause();
    level.value = 0;
    _emit(_state.copyWith(status: CaptureStatus.paused));
    await keepAlive.update(title: 'Paused', body: _clock(_state.elapsed));
  }

  /// The user pressed Resume.
  ///
  /// The **only** path back to recording, from either [CaptureStatus.paused] or
  /// [CaptureStatus.interrupted]. A recorder that silently restarts after a
  /// phone call is a privacy incident regardless of what the OS permits
  /// (`docs/eng/04-audio-capture.md` §4 rule 2).
  Future<void> resume() async {
    final status = _state.status;
    if (status != CaptureStatus.paused && status != CaptureStatus.interrupted) {
      return;
    }

    // An interruption is a hole in the record. Write it explicitly — a
    // transcript that quietly joins two sides of a two-minute gap is worse
    // than no transcript, because it reads as continuous.
    final interruptedAt = _interruptedAt;
    if (interruptedAt != null) {
      final gap = clock().difference(interruptedAt);
      engine.insertGap(gap);
      _gaps += gap;
      _interruptedAt = null;
      logInfo('capture', 'gap of ${gap.inSeconds} s written into the timeline');
    }

    // The clock ran while no audio came. An unfinished rate measurement starts
    // over, or it reads the missing audio as a lower rate.
    _rateWindowStart = null;
    _rateWindowSamples = 0;

    try {
      await source.resume();
    } on Object catch (error, stack) {
      // The user took a twenty-minute call and the session is gone. Finalize
      // what exists rather than pretending it can continue.
      logError('capture', 'resume failed', NoUserText(error), stack);
      _emit(
        _state.copyWith(
          failure: const RecordingEnded(
            FailureKind.audioRouteLost,
            "The recording couldn't resume, so it ended there. What was "
            'captured is saved. Tap Record to start a new one.',
          ),
        ),
      );
      await stop();
      return;
    }

    _emit(
      _state.copyWith(status: CaptureStatus.recording, clearInterruption: true),
    );
    await keepAlive.update(title: 'Recording', body: _clock(_state.elapsed));
  }

  /// Completes once [stop] has the whole recording in the archive. That is
  /// before [stop] ends when the model still has its words to clean up, which
  /// takes minutes. Never completes for a recording that failed or was thrown
  /// away.
  Future<void> get saved => _saved.future;

  /// Stops the microphone and waits for the transcript to finish committing.
  Future<void> stop() async {
    if (!_state.isActive) return;
    final recordingId = _state.recordingId;

    _emit(_state.copyWith(status: CaptureStatus.finishing));
    level.value = 0;

    // Stop the source first, then wait for the stream to close. Cancelling the
    // subscription up front would discard buffers the platform had already
    // handed over — the last second of a meeting, every time.
    await source.stop();
    await _pcmDone?.future.timeout(
      const Duration(seconds: 2),
      onTimeout: () => logWarning(
        'capture',
        'audio stream did not close within 2 s; finishing anyway',
      ),
    );
    await _pcm?.cancel();
    _pcm = null;
    _pcmDone = null;
    await _interruptions?.cancel();
    _interruptions = null;

    final summary = await engine.endRecording();
    // Before cleanup below, which needs the LLM.
    _releaseRecogniserClaim();
    await _writes;
    await _asrOutputs?.cancel();
    _asrOutputs = null;
    await keepAlive.stop();

    // Audio survives a failed transcription whatever the retention setting
    // says. Two screens promise exactly this — "Transcription failed — audio
    // kept" on the list, "Your audio is safe" on the detail — and until now
    // both were false: the delete below sat *outside* the failure guard, so the
    // one case where the audio is the only remaining record was the one case it
    // was thrown away. A recording that failed keeps everything it already had
    // (`docs/eng/02-architecture.md` §5).
    // Deferred capture keeps its audio unconditionally: the audio *is* the
    // recording until it has been transcribed, and honouring a "don't retain"
    // preference here would delete the only copy before anything had read it.
    // `DeferredTranscriber` is what releases it, against the preference, once
    // the transcript exists.
    final keepChunks =
        retainChunks || _isDeferred || _state.status == CaptureStatus.failed;
    final sessionDir = _sessionDir;

    // Where the interruptions were, beside the audio they belong to. Written
    // before the state flips to `transcribing`, so a replay can never start
    // against a directory whose gaps have not landed yet.
    if (_isDeferred && sessionDir != null) {
      await writeGapSidecar(sessionDir, summary.gaps);
    }

    if (recordingId != null) {
      await repository.finishRecording(
        recordingId: recordingId,
        endedAt: clock(),
        duration: _timelineLength,
        audioPath: keepChunks ? sessionDir?.path : null,
        audioBytes: keepChunks ? _chunkBytesOnDisk() : null,
        audioRetained: keepChunks && sessionDir != null,
      );

      final cleanupService = cleanup;
      if (_isDeferred && _state.status != CaptureStatus.failed) {
        // The audio is captured and nothing has read it yet. The recording is
        // honestly incomplete until `DeferredTranscriber` runs, and saying so
        // is what lets the library screen offer to finish the job — and what
        // makes an app killed at this moment recoverable rather than a
        // recording that looks ready and has no words in it.
        await repository.setState(recordingId, RecordingLifecycle.transcribing);
      } else if (_state.status != CaptureStatus.failed) {
        if (cleanupService != null && cleanupService.isActiveFor(recordingId)) {
          // The recording is complete; the text is still being finished. The
          // detail screen is readable throughout — `displayText` falls back to
          // the raw transcript for every segment cleanup has not reached.
          await repository.setState(recordingId, RecordingLifecycle.cleaning);
          _saved.complete();
          await cleanupService.finish(recordingId);
        }
        await repository.setState(recordingId, RecordingLifecycle.ready);
      } else if (cleanupService != null) {
        await cleanupService.finish(recordingId);
      }
    }

    if (!keepChunks) await _deleteChunks();

    if (_state.status != CaptureStatus.failed) {
      _emit(_state.copyWith(status: CaptureStatus.done));
    }

    logInfo(
      'capture',
      'finished: ${summary.segmentCount} segments, '
          '${summary.chunksWritten} chunks, '
          'speech ${(summary.speechFraction * 100).toStringAsFixed(0)}% of '
          '${summary.audioIn.inSeconds} s, '
          'rtf ${summary.realTimeFactor.toStringAsFixed(3)} '
          '(decode ${summary.decodeRealTimeFactor.toStringAsFixed(3)})',
    );
  }

  /// Ends the recording and keeps nothing of it: no transcript, no audio, and
  /// nothing a voice learned from it. There is no Undo, so it goes for good now
  /// and does not wait for the next launch.
  ///
  /// Lets go of everything [stop] does. Throws when the archive would not give
  /// the recording up; the microphone is closed and the phone free by then.
  /// One that is given up and cannot be removed yet is out of the archive, and
  /// the launch purge removes it.
  Future<void> discard() async {
    if (!_state.isActive) return;
    final recordingId = _state.recordingId;

    _emit(_state.copyWith(status: CaptureStatus.discarding));
    // First, so that nothing decoded from here on is written down, and an
    // engine that breaks on the way out has nobody left to tell.
    await _asrOutputs?.cancel();
    _asrOutputs = null;
    await _closeMicrophone();

    final bool flushed;
    try {
      // Before the slow part: a process that dies during it leaves a deleted
      // row, and the launch purge finds the audio by it.
      if (recordingId != null) await repository.softDelete(recordingId);
    } finally {
      // The engine writes the last chunk from its own isolate. It has to be
      // done with the folder before the folder goes.
      flushed = await _flushTail();
      await _letGoOfPhone();
      if (recordingId != null) await cleanup?.abandon(recordingId);
    }

    try {
      // An engine that never said it was done may still write a chunk. The row
      // is what would find it, so then the row waits for the next launch.
      if (recordingId == null || !flushed) {
        await _deleteChunks();
      } else if (!await repository.purge(
        recordingId,
        audioHome: chunkDirectory,
      )) {
        logWarning('capture', 'a discarded recording is left for the purge');
      }
    } on Object catch (error, stack) {
      logError(
        'capture',
        'a discarded recording is left for the purge',
        error,
        stack,
      );
    }
    logInfo('capture', 'discarded');
  }

  // ── Audio ─────────────────────────────────────────────────────────────────

  void _onPcm(Uint8List bytes) {
    if (_state.status == CaptureStatus.starting) {
      _emit(_state.copyWith(status: CaptureStatus.recording));
    }
    if (_state.status != CaptureStatus.recording) return;

    final captured = pcm16ToFloat32(bytes);
    _samplesCaptured += captured.length;

    final recordingId = _state.recordingId;
    if (recordingId != null) _measureSampleRate(recordingId, captured.length);

    // Straight to the notifier, not through the state stream.
    level.value = rmsLevel(captured);

    // Emits only when the verdict changes, so a steady signal costs one
    // comparison per buffer and no state churn.
    final levelChanged = _inputLevel.add(captured);

    engine.feed(_resampler.process(captured));

    _emit(
      _state.copyWith(
        elapsed: Duration(
          milliseconds: _samplesCaptured * 1000 ~/ _resampler.inputRate,
        ),
        inputLevel: levelChanged ? _inputLevel.level : null,
      ),
    );
  }

  /// Works out the real capture rate from the audio itself.
  ///
  /// `record`'s `onConfigChanged` was implemented by no platform package when
  /// this was written, and `record_android` now calls it only for changes the
  /// plugin makes itself. So the callback cannot be what the unconditional
  /// resampler depends on: a platform that quietly hands back 48 kHz gets fed to
  /// sherpa labelled as 16 kHz. Models are 16 kHz only and produce
  /// plausible-looking garbage rather than an error, so nothing downstream
  /// notices either (`docs/eng/04-audio-capture.md` §2).
  ///
  /// Counting samples against the clock needs no plugin support and cannot be
  /// silently removed by a dependency bump. Two seconds is enough to tell 16
  /// from 48 kHz and short enough that only the opening words are affected.
  void _measureSampleRate(int recordingId, int newSamples) {
    if (_rateSettled) return;

    final now = clock();
    // The window opens at the first buffer, not at `start()` or `resume()`:
    // stream setup latency would otherwise be counted as missing audio and drag
    // the estimate down. That first buffer's samples are deliberately *not*
    // counted — they are audio captured before the window opened, and including
    // them measures a span of audio against a shorter span of clock.
    if (_rateWindowStart == null) {
      _rateWindowStart = now;
      return;
    }
    _rateWindowSamples += newSamples;

    final elapsed = now.difference(_rateWindowStart!);
    if (elapsed < _rateWindow) return;
    _rateSettled = true;

    final observed = _rateWindowSamples * 1000 / elapsed.inMilliseconds;
    final detected = _snapToStandardRate(observed);
    if (detected == null) {
      logWarning(
        'capture',
        'capture rate measured at ${observed.round()} Hz, which is not a '
            'standard rate — leaving the resampler at ${_resampler.inputRate}',
      );
      return;
    }
    if (detected == _resampler.inputRate) {
      logInfo('capture', 'capture rate confirmed at $detected Hz');
      return;
    }

    logWarning(
      'capture',
      'the platform never reported its configuration; measured $detected Hz, '
          'not ${_resampler.inputRate} — engaging the resampler',
    );
    _onEffectiveSampleRate(recordingId, detected);
  }

  /// The nearest rate a phone actually captures at, or null if nothing is
  /// close.
  ///
  /// Snapping rather than using the raw figure: the measurement carries buffer
  /// jitter, and handing the resampler 47,981 Hz would resample forever by a
  /// fraction of a percent for no reason.
  static int? _snapToStandardRate(double observed) {
    const rates = [8000, 16000, 22050, 24000, 32000, 44100, 48000];
    for (final rate in rates) {
      // 8% covers scheduler jitter over a two-second window without letting
      // 44.1 and 48 kHz overlap.
      if ((observed - rate).abs() / rate < 0.08) return rate;
    }
    return null;
  }

  /// The platform can change its mind after audio is flowing.
  void _onEffectiveSampleRate(int recordingId, int rate) {
    _resampler.setInputRate(rate);
    unawaited(repository.updateEffectiveSampleRate(recordingId, rate));
    logWarning(
      'capture',
      'effective sample rate is $rate Hz, not $requestedSampleRate — '
          'resampler ${_resampler.isActive ? "engaged" : "NOT engaged"}',
    );
    _emit(
      _state.copyWith(
        effectiveSampleRate: rate,
        resamplerEngaged: _resampler.isActive,
      ),
    );
  }

  void _onInterruption(CaptureInterruption event) {
    switch (event) {
      case CaptureInterruption.began:
        if (_state.status != CaptureStatus.recording &&
            _state.status != CaptureStatus.starting) {
          return;
        }
        _interruptedAt = clock();
        level.value = 0;
        _emit(
          _state.copyWith(
            status: CaptureStatus.interrupted,
            interruptionReason: 'Something else took the microphone.',
          ),
        );
        unawaited(
          keepAlive.update(title: 'Paused', body: 'Tap to resume in Minute'),
        );

      case CaptureInterruption.ended:
        // Deliberately does nothing but note it. Resuming is the user's call.
        logInfo('capture', 'interruption ended; waiting for the user');

      case CaptureInterruption.routeChanged:
        // Recording continues on the new route. Logged, because the sample
        // rate may have just changed underneath us (§2).
        logWarning('capture', 'audio route changed mid-recording');
        unawaited(_readInputRoute());
    }
  }

  // ── Transcript ────────────────────────────────────────────────────────────

  void _onAsrOutput(AsrOutput output) {
    final recordingId = _state.recordingId;
    if (recordingId == null) return;

    if (output.headerCheck != null) {
      logInfo('asr', 'wav round-trip: ${output.headerCheck}');
    }

    if (output.segments.isNotEmpty) {
      final rows = [
        for (final segment in output.segments)
          NewSegment(
            idx: _nextSegmentIndex++,
            start: segment.start,
            end: segment.end,
            text: segment.text,
            isGap: segment.isGap,
          ),
      ];
      // Chained rather than awaited: this runs on the result stream and must
      // not reorder writes.
      _writes = _writes.then(
        (_) => repository.appendSegments(recordingId, rows),
      );
      // After the insert, for the same reason as attribution below: it updates
      // rows by `idx`.
      if (ruleCleanup case final rules?) {
        _writes = _writes.then((_) => rules.apply(recordingId, rows));
      }

      // Attribution is chained onto the same queue, after the segments exist —
      // it updates rows by `idx`, so it cannot run before the insert.
      final speakers = attributor;
      if (speakers != null) {
        for (var i = 0; i < rows.length; i++) {
          final segment = output.segments[i];
          final embedding = segment.embedding;
          if (embedding == null || rows[i].isGap) continue;
          final row = rows[i];
          _writes = _writes.then(
            (_) => speakers.attribute(
              recordingId: recordingId,
              segmentIdx: row.idx,
              embedding: embedding,
              halvesApart: segment.halvesApart,
              start: row.start,
              end: row.end,
            ),
          );
        }
      }

      // Queued as the VAD closes each utterance, not in a pass at the end.
      // A gap has no words in it to clean.
      final cleanupService = cleanup;
      if (cleanupService != null) {
        for (final row in rows) {
          if (row.isGap) continue;
          cleanupService.enqueue(recordingId, idx: row.idx, text: row.text);
        }
      }
    }

    final spoken = output.segments.where((s) => !s.isGap).length;
    _emit(
      _state.copyWith(
        segmentCount: _state.segmentCount + output.segments.length,
        speechDecoded: _state.speechDecoded + output.speechDecoded,
        computeSpent: _state.computeSpent + output.computeTime,
        chunkBytesOnDisk: _state.chunkBytesOnDisk + output.wavBytesWritten,
        wavHeaderCheck: output.headerCheck ?? _state.wavHeaderCheck,
        heardAnything: _state.heardAnything || spoken > 0,
      ),
    );
  }

  Future<void> _failWith(int recordingId, AppFailure failure) async {
    // Once: an engine that broke reports an error for everything it is still
    // handed. Not after a failed start either, which has said so itself.
    if (_failing || _state.status == CaptureStatus.failed) return;
    _failing = true;

    // First. Nothing on screen says "recording" after this, so nothing may
    // still be listening.
    if (_state.isActive) {
      await _closeMicrophone();
      await _flushTail();
      await _letGoOfPhone();
    }

    try {
      await _recordFailure(recordingId);
    } on Object catch (error, stack) {
      // The screen must still leave "recording", whatever the database did.
      logError('capture', 'could not save the failure', error, stack);
    }

    _emit(_state.copyWith(status: CaptureStatus.failed, failure: failure));
  }

  bool _failing = false;

  /// What the archive says about a recording that failed. Read later and
  /// elsewhere, so it says what happened and leaves out what to tap now.
  static const String _failedRecordingMessage =
      'The speech model stopped working, so the recording ended there.';

  Future<void> _recordFailure(int recordingId) async {
    await repository.markFailed(recordingId, _failedRecordingMessage);

    // The audio is kept, and it is recorded as kept, here rather than in
    // `stop()` — because `stop()` returns early once the session is no longer
    // active, so a failed recording never reaches finalization at all.
    //
    // That is why the two screens promising "audio kept" and "your audio is
    // safe" were wrong in a way that looked right: nothing deleted the chunk
    // WAVs on this path, so the files really were there, but nothing wrote
    // `audioRetained` either — and every affordance that would let the user
    // reach them is gated on that column. Files nobody can open are not kept.
    final dir = _sessionDir;
    if (dir == null || !dir.existsSync()) return;
    await repository.finishRecording(
      recordingId: recordingId,
      endedAt: clock(),
      duration: _timelineLength,
      audioPath: dir.path,
      audioBytes: _state.chunkBytesOnDisk,
      audioRetained: true,
    );
  }

  /// Stops listening, on the ways out that do not go through [stop]. Never
  /// throws, like the two steps that follow it: a source that will not stop
  /// must not keep the notification up or the language models locked out.
  Future<void> _closeMicrophone() async {
    level.value = 0;
    try {
      await source.stop();
    } on Object catch (error, stack) {
      logError('capture', 'could not stop the microphone', NoUserText(error), stack);
    }
    await _pcm?.cancel();
    _pcm = null;
    _pcmDone = null;
    await _interruptions?.cancel();
    _interruptions = null;
  }

  /// Gets the audio since the last whole chunk onto disk, up to 30 seconds of
  /// it, so "saved" covers what was said right before the failure. After it the
  /// engine writes nothing more for this recording, unless it returns false:
  /// then nobody knows.
  Future<bool> _flushTail() async {
    try {
      await engine.endRecording().timeout(const Duration(seconds: 5));
      await _writes;
      return true;
    } on Object catch (error, stack) {
      logError('capture', 'could not save the last chunk', error, stack);
      return false;
    }
  }

  /// Ends the claim on the recogniser and the background service.
  Future<void> _letGoOfPhone() async {
    _releaseRecogniserClaim();
    try {
      await keepAlive.stop();
    } on Object catch (error, stack) {
      logError('capture', 'could not end the keep-alive', NoUserText(error), stack);
    }
  }

  /// What the kept chunk WAVs occupy, for the storage breakdown.
  ///
  /// Read from the running total rather than by stat-ing the directory: the
  /// engine already counts every byte it commits, and walking the tree here
  /// would be I/O on the path that finalizes a recording.
  int _chunkBytesOnDisk() => _state.chunkBytesOnDisk;

  Future<void> _deleteChunks() async {
    final dir = _sessionDir;
    if (dir == null || !dir.existsSync()) return;
    await dir.delete(recursive: true);
    _sessionDir = null;
  }

  void _emit(CaptureState next) {
    _state = next;
    if (!_states.isClosed) _states.add(next);
  }

  static String _clock(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  bool _disposed = false;

  /// Ends this recording's claim on the recogniser
  /// (`InferenceScheduler.claimRecogniser`). Safe to call more than once.
  void _releaseRecogniserClaim() {
    _releaseRecogniser?.call();
    _releaseRecogniser = null;
  }

  void Function()? _releaseRecogniser;

  /// Releases the microphone and the state stream. The ASR engine outlives
  /// this: its models are expensive and are meant to persist across recordings.
  ///
  /// Idempotent — the controller disposes a session when it finishes, and
  /// again when the provider itself goes away.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    // A session that ended any way but [stop] must not leave the LLM refused
    // for the rest of the process.
    _releaseRecogniserClaim();
    await _pcm?.cancel();
    await _asrOutputs?.cancel();
    await _interruptions?.cancel();
    _pcm = null;
    _asrOutputs = null;
    _interruptions = null;
    level.dispose();
    await _states.close();
  }
}
