/// What the capture pipeline asks of a recognizer, and what it gets back.
///
/// Deliberately free of Flutter, Riverpod and drift: everything here crosses an
/// isolate boundary, and isolate-facing code is location-agnostic
/// (`docs/eng/02-architecture.md` §4 rule 7). That is also what makes a fake
/// engine a one-file affair in tests.
///
/// **The shape changed in Phase 2.** Phase 1 handed the engine a 30-second
/// chunk and waited for its transcript. That put every segment boundary on a
/// fixed grid, which truncates whatever word straddles one — visible in the
/// Phase 1 gate run, where a chunk opened `HEFIN CALLED` having lost the front
/// of `CHIEFTAIN`. Now audio is *fed* continuously and segments come back when
/// the VAD says an utterance ended, so boundaries land in silence.
library;

import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../../core/logging.dart' show LogSafeError;
import '../../../core/models/model_catalog.dart'
    show AsrArchitecture, AsrAssetRole;

/// A catalog entry that cannot describe a loadable recogniser.
///
/// A programming error, not a user-facing one — but it surfaces as a stated
/// failure rather than a crash, because the isolate already turns a throw into
/// a `RecordFailed` with the message intact.
class AsrConfigException implements Exception, LogSafeError {
  const AsrConfigException(this.message);

  final String message;

  /// Only ever names models and the files they need.
  @override
  String get logText => toString();

  @override
  String toString() => 'AsrConfigException: $message';
}

/// Where a model's files are on disk, and how they fit together.
///
/// Carries the architecture rather than assuming one. A recogniser is not a
/// model path and a tokens path — that was true while the catalog held exactly
/// one entry, and it stopped being true the moment a four-file transducer
/// joined it.
///
/// Only enums and strings cross the port, so this stays sendable and this file
/// stays free of Flutter, Riverpod and drift.
class AsrModelPaths {
  const AsrModelPaths({
    required this.modelId,
    required this.architecture,
    required this.assetPaths,
    required this.vadModelPath,
    this.speakerModelPath,
    this.segmentationModelPath,
    this.turnSplitThreshold,
    this.comparesHalves = false,
    this.libraryDirectory,
    this.useInverseTextNormalization = false,
    this.forcedLanguage,
    this.providerConfigPath,
    this.residentEstimateBytes,
  });

  /// The two-file shape every caller used before there was more than one.
  ///
  /// Kept so the device gates and `capture_session_test` did not all have to
  /// change to prove that nothing about SenseVoice changed.
  AsrModelPaths.senseVoice({
    required String modelId,
    required String modelPath,
    required String tokensPath,
    required String vadModelPath,
    String? speakerModelPath,
    String? libraryDirectory,
  }) : this(
         modelId: modelId,
         architecture: AsrArchitecture.senseVoice,
         assetPaths: {
           AsrAssetRole.model: modelPath,
           AsrAssetRole.tokens: tokensPath,
         },
         vadModelPath: vadModelPath,
         speakerModelPath: speakerModelPath,
         libraryDirectory: libraryDirectory,
         useInverseTextNormalization: true,
       );

  final String modelId;
  final AsrArchitecture architecture;

  /// Every file this recogniser needs, by what it is rather than by position.
  final Map<AsrAssetRole, String> assetPaths;

  /// SenseVoice writes numerals and punctuation for free when this is on.
  final bool useInverseTextNormalization;

  /// The language the recogniser is told to expect, or null to let it detect.
  ///
  /// Whisper and SenseVoice only — the two whose sherpa config takes one.
  /// Decided by `languagePinFor`, which is also what tells the user when their
  /// pick cannot reach the model they have.
  final String? forcedLanguage;

  /// What identifies a loaded recogniser: the model, the language it was
  /// built for, and the voice models loaded beside it.
  ///
  /// All of them are fixed when the recogniser is constructed. Compared on the
  /// model id alone, a language changed in Settings would be skipped as
  /// "already loaded" and silently not apply — and a changed speaker model
  /// would go on describing voices in the old model's space under the new
  /// one's name.
  ///
  /// Starts with the model id, and nothing after it is before an `@`
  /// (`removeModel` reads the id back).
  String get loadKey => [
    modelId,
    ?forcedLanguage,
    if (speakerModelPath case final speaker?)
      'voices:${p.basename(speaker)}${splitsTurns ? '+turns' : ''}',
  ].join('@');

  /// Whether everything is here to cut an utterance where the voice changes.
  bool get splitsTurns =>
      speakerModelPath != null &&
      segmentationModelPath != null &&
      turnSplitThreshold != null;

  /// The same recogniser, told [language] instead — null to detect. For a
  /// one-off choice that must not touch the Spoken language setting
  /// (*Transcribe again*).
  AsrModelPaths withForcedLanguage(String? language) => AsrModelPaths(
    modelId: modelId,
    architecture: architecture,
    assetPaths: assetPaths,
    vadModelPath: vadModelPath,
    speakerModelPath: speakerModelPath,
    segmentationModelPath: segmentationModelPath,
    turnSplitThreshold: turnSplitThreshold,
    comparesHalves: comparesHalves,
    libraryDirectory: libraryDirectory,
    useInverseTextNormalization: useInverseTextNormalization,
    forcedLanguage: language,
    providerConfigPath: providerConfigPath,
    residentEstimateBytes: residentEstimateBytes,
  );

  String? pathFor(AsrAssetRole role) => assetPaths[role];

  /// Throws [AsrConfigException] rather than returning null: a missing role is
  /// a malformed catalog entry, and failing here with the role's name beats
  /// failing inside native code with nothing to say.
  String requirePath(AsrAssetRole role) {
    final path = assetPaths[role];
    if (path == null) {
      throw AsrConfigException(
        '${architecture.name} needs a ${role.name} file, and $modelId '
        'declares none',
      );
    }
    return path;
  }

  /// CAM++, for speaker embeddings. Null skips them entirely.
  ///
  /// Optional because attribution is an enhancement layered over the record:
  /// a recording without the speaker model is a recording with an unattributed
  /// transcript, never a recording that fails.
  final String? speakerModelPath;

  /// Pyannote segmentation, for cutting an utterance where the voice changes.
  /// Null keeps utterances whole, as does a null [speakerModelPath].
  final String? segmentationModelPath;

  /// `ModelSpec.turnSplitThreshold` of the model at [speakerModelPath]. Null
  /// keeps utterances whole.
  final double? turnSplitThreshold;

  /// `ModelSpec.ignoresMixedPieces` of the model at [speakerModelPath]: whether
  /// anybody will ask for [AsrSegment.halvesApart], which costs a pass of it.
  final bool comparesHalves;

  /// Silero VAD. Required: it is what cuts segments, and without it the
  /// recognizer is back on a fixed grid (`docs/eng/03-ml-stack.md` §1.2).
  final String vadModelPath;

  /// The onnxruntime settings file for the recogniser's sessions, or null for
  /// sherpa's defaults (`ort_session_profile.dart`).
  ///
  /// A path, not a profile: the file is written on the root isolate, and the
  /// ASR isolate only checks that it is still there before handing it to
  /// sherpa — which ends the process if it is not.
  final String? providerConfigPath;

  /// What the recogniser is expected to hold once loaded and working, in
  /// bytes, for `InferenceScheduler.reserve`. Null skips the check, which is
  /// what every caller did before ASR loads were checked at all.
  final int? residentEstimateBytes;

  /// Where the sherpa native library lives, for hosts that cannot find it by
  /// name.
  ///
  /// Null on iOS and Android: the platform package puts the library inside the
  /// app and `initBindings()` opens it by its default filename. A desktop test
  /// process is not an app bundle and has to be told.
  final String? libraryDirectory;
}

/// One recognized span, positioned on the recording's timeline.
class AsrSegment {
  const AsrSegment({
    required this.startMs,
    required this.endMs,
    required this.text,
    this.isGap = false,
    this.embedding,
    this.halvesApart,
  });

  /// Absolute offsets from the start of the recording.
  final int startMs;
  final int endMs;
  final String text;

  /// The speaker embedding for this utterance, or null.
  ///
  /// Computed in the isolate — that is where the audio and the FFI are — but
  /// **not resolved** there: matching it against known speakers needs the
  /// database, and isolate-facing code stays location-agnostic
  /// (`docs/eng/02-architecture.md` §4 rule 7). 192 floats is 768 bytes, which
  /// is nothing beside the audio already crossing this port.
  ///
  /// Null when the speaker model was not loaded, or the utterance was too
  /// short to describe a voice.
  final Float32List? embedding;

  /// How far apart the voices in its two halves are, or null when the
  /// utterance was too short to ask or the speaker model has no use for it
  /// ([AsrModelPaths.comparesHalves]). Measured beside [embedding], and like it
  /// not judged here.
  final double? halvesApart;

  /// A hole in the recording — the microphone was taken away. Carries no text.
  final bool isGap;

  Duration get start => Duration(milliseconds: startMs);
  Duration get end => Duration(milliseconds: endMs);

  @override
  String toString() =>
      'AsrSegment($startMs-$endMs${isGap ? " GAP" : ""}: $text)';
}

/// Segments that became available, with what they cost.
class AsrOutput {
  const AsrOutput({
    required this.segments,
    required this.speechDecoded,
    required this.computeTime,
    this.wavBytesWritten = 0,
    this.headerCheck,
  });

  final List<AsrSegment> segments;

  /// How much *speech* went through the recognizer. Not the same as elapsed
  /// recording time — the VAD does not decode silence, which is most of a
  /// meeting.
  final Duration speechDecoded;

  /// Wall-clock time inside the recognizer.
  final Duration computeTime;

  /// Bytes of chunk WAV committed to disk since the last output.
  final int wavBytesWritten;

  /// Result of reading a chunk back with sherpa's own `readWave`, when that
  /// check ran. Null means it was not attempted.
  final String? headerCheck;
}

/// A hole in a deferred recording, positioned by chunk rather than by sample.
///
/// Deferred capture writes audio to disk and recognises it later, so the
/// interruption is not *in* the audio — the recording simply stops and starts
/// again. Replaying the chunks without re-inserting it would produce a
/// transcript that joins both sides of the hole and reads as continuous, which
/// is the failure `docs/eng/04-audio-capture.md` §4 exists to forbid.
///
/// Positioned by chunk index because the pipeline cuts a short chunk at the
/// interruption, so a gap never straddles a file. The alternative — a sample
/// offset into a chunk — is arithmetic that is wrong in silence.
class RecordedGap {
  const RecordedGap({required this.afterChunkIndex, required this.durationMs});

  /// The gap follows the chunk with this index.
  final int afterChunkIndex;
  final int durationMs;

  Duration get duration => Duration(milliseconds: durationMs);

  Map<String, Object?> toJson() => {
    'afterChunkIndex': afterChunkIndex,
    'durationMs': durationMs,
  };

  static RecordedGap fromJson(Map<String, Object?> json) => RecordedGap(
    afterChunkIndex: json['afterChunkIndex']! as int,
    durationMs: json['durationMs']! as int,
  );
}

/// Totals for one recording.
class AsrSummary {
  const AsrSummary({
    required this.audioIn,
    required this.speechDecoded,
    required this.computeTime,
    required this.segmentCount,
    required this.chunksWritten,
    this.gaps = const [],
  });

  /// Everything fed to the engine, silence included.
  final Duration audioIn;

  final Duration speechDecoded;
  final Duration computeTime;
  final int segmentCount;
  final int chunksWritten;

  /// Interruptions recorded during a deferred capture, for the replay to
  /// re-insert. Always empty for a live recording, where the gap already went
  /// into the transcript as it happened.
  final List<RecordedGap> gaps;

  /// The Phase 1 gate figure: compute over the *recording's* duration, which is
  /// what the user waits through. VAD improves this for free by never decoding
  /// silence.
  double get realTimeFactor => audioIn.inMicroseconds == 0
      ? 0
      : computeTime.inMicroseconds / audioIn.inMicroseconds;

  /// Compute over speech alone — the recognizer's own throughput, independent
  /// of how talkative the room was. This is the number comparable to
  /// `docs/eng/03-ml-stack.md` §1.1.
  double get decodeRealTimeFactor => speechDecoded.inMicroseconds == 0
      ? 0
      : computeTime.inMicroseconds / speechDecoded.inMicroseconds;

  /// What fraction of the recording was speech.
  double get speechFraction => audioIn.inMicroseconds == 0
      ? 0
      : speechDecoded.inMicroseconds / audioIn.inMicroseconds;
}

/// A speech recognizer.
///
/// Implementations are free to be slow and blocking; the contract is that they
/// are driven from somewhere that can afford it.
abstract interface class AsrEngine {
  /// Segments as they complete.
  Stream<AsrOutput> get results;

  /// True while the recognizer is inside a decode, false when it is idle.
  ///
  /// Exists for `InferenceScheduler`. On a device that holds the recognizer and
  /// the LLM at the same time, starting a multi-second cleanup generation
  /// exactly as an utterance closes takes cores away from the decode that has
  /// to keep up with the microphone. This is a **start gate**, not preemption:
  /// a decode already under way is synchronous and cannot be interrupted, and a
  /// generation already under way is not worth throwing away for a burst that
  /// lasts a few tens of milliseconds.
  ///
  /// Emits only on change, and emits `false` at the end of every recording so a
  /// waiter cannot be left hanging on a recognizer that stopped.
  Stream<bool> get decoding;

  /// Loads the models. Returns how long that took — it should happen once per
  /// app launch, and the log line is how you find out when it doesn't.
  Future<Duration> load(AsrModelPaths paths);

  /// The [AsrModelPaths.loadKey] [load] last finished loading, or null when
  /// nothing is loaded.
  ///
  /// Read before asking `InferenceScheduler` for room: a recogniser that is
  /// already resident needs none, and probing again would charge its memory
  /// twice — once as already used, once as about to be.
  String? get loadedKey;

  /// [AsrModelPaths.residentEstimateBytes] of what [load] last finished
  /// loading: what `InferenceScheduler` counts for it beside another model.
  /// Null when nothing is loaded, or when it was loaded without an estimate.
  int? get loadedResidentBytes;

  /// Frees the recogniser, the VAD and the speaker model, keeping the engine
  /// itself — its isolate and its streams — alive for the next [load].
  ///
  /// Not [dispose]: a disposed engine has closed the streams every capture
  /// session listens to. This is for a replay stopped because memory ran low,
  /// where keeping two gigabytes of recogniser resident would leave the phone
  /// exactly as short as it was.
  Future<void> unload();

  /// Readies only what *writing* audio needs, loading no recogniser.
  ///
  /// For deferred transcription, where the recording is captured to disk and
  /// recognised afterwards. Chunk WAVs are written with sherpa's own writer —
  /// hand-rolled RIFF headers being a known source of subtle bugs
  /// (`docs/eng/04-audio-capture.md` §5) — so the bindings have to be
  /// initialized even though no model is loaded. That is the whole of this
  /// call, and it is why deferred capture holds no ASR memory at all while the
  /// microphone is open.
  Future<void> prepareRetention(AsrModelPaths paths);

  /// Resets segmentation state for a new recording.
  ///
  /// [wavDirectory] is where 30-second chunk WAVs are written for retention;
  /// null skips writing them.
  ///
  /// [transcribe] false records without recognising: chunks reach disk and
  /// nothing is decoded. The audio is transcribed later by replaying those
  /// chunks through [feedFile]. Passing false with a null [wavDirectory] would
  /// capture nothing at all, so callers must not.
  Future<void> beginRecording({String? wavDirectory, bool transcribe = true});

  /// Feeds 16 kHz mono float32 audio.
  ///
  /// Fire-and-forget by design: the audio callback must return immediately, and
  /// decode latency must never push back on capture.
  void feed(Float32List samples);

  /// Feeds one previously written chunk WAV, read from disk.
  ///
  /// Awaitable, unlike [feed], and that is the point: replaying a two-hour
  /// recording through the fire-and-forget port would queue the whole thing as
  /// messages faster than the recogniser drains them. Awaiting each chunk makes
  /// the reply the backpressure signal.
  ///
  /// The read happens on the far side, so the audio never crosses the port at
  /// all — the path already has sherpa's reader, and it is the only thing
  /// guaranteed to agree with sherpa's writer.
  Future<void> feedFile(String path);

  /// Records a hole in the timeline without feeding audio through it.
  ///
  /// An interruption is not silence: the VAD must not join the two sides of it
  /// into one utterance, and everything after has to stay aligned to
  /// wall-clock (`docs/eng/04-audio-capture.md` §4).
  void insertGap(Duration duration);

  /// Flushes the VAD tail, waits for every pending decode, and reports totals.
  Future<AsrSummary> endRecording();

  /// Releases the models and shuts down.
  Future<void> dispose();
}
