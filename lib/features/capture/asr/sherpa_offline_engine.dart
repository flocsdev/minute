/// The sherpa_onnx VAD + offline recognizer.
///
/// **This class must only ever be constructed inside a spawned isolate.**
/// `sherpa_onnx` is synchronous blocking FFI over a per-isolate static binding
/// table: `initBindings()` installs bindings for the isolate that calls it, and
/// every call decodes on the calling thread. Running it on the root isolate
/// stops the UI for the duration of a decode
/// (`docs/eng/03-ml-stack.md` §1.6, `docs/eng/02-architecture.md` §4 rule 1).
///
/// It owns three jobs that all want the same audio, which is why they live
/// together rather than being split across the port:
///
/// 1. **Segmentation** — `speech_finder.dart` cuts utterances at natural
///    boundaries, and `turn_splitter.dart` cuts them again where the voice
///    changes.
/// 2. **Recognition** — the selected recogniser decodes each piece, and the
///    speaker model describes its voice (`span_transcriber.dart`).
/// 3. **Retention** — 30-second chunk WAVs for the audio a user may keep.
///
/// Nothing here imports Flutter, Riverpod or drift — see `asr_engine.dart`.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../../../core/logging.dart';
import '../../../core/models/model_catalog.dart'
    show AsrArchitecture, AsrAssetRole;
import 'asr_engine.dart';
import 'chunk_pipeline.dart';
import 'ort_session_profile.dart';
import 'span_transcriber.dart';
import 'speech_finder.dart';
import 'turn_splitter.dart';
import 'vad_segmenter.dart';

/// Fills exactly one of `OfflineModelConfig`'s family sub-configs.
///
/// A top-level function rather than a method, and pure: it touches no native
/// code, so `flutter test` can assert that a transducer gets a joiner and a
/// Whisper does not, without a device and without a 650 MB download. That
/// matters more than it looks — this file and the isolate beside it are 885
/// lines of the app's most important integration, and until now none of it was
/// reachable from a unit test.
///
/// Every sub-config left at its `const` default is deliberate: sherpa reads the
/// one whose paths are non-empty, so filling two would be ambiguous and filling
/// the wrong one fails deep inside native code with nothing useful to say.
///
/// [provider] goes to every family alike. It is `cpu`, or `cpu:<file>` when an
/// onnxruntime settings file is in use — resolved by `resolveAsrProvider`,
/// which is the only thing that may produce the second form, because sherpa
/// exits the process on a file it cannot open.
sherpa.OfflineModelConfig buildOfflineModelConfig(
  AsrModelPaths paths, {
  required int numThreads,
  String provider = 'cpu',
}) {
  // Resolved per family, not up front: Qwen3-ASR has no `tokens.txt`, and
  // demanding one would reject a correctly declared model.
  String tokens() => paths.requirePath(AsrAssetRole.tokens);

  return switch (paths.architecture) {
    AsrArchitecture.senseVoice => sherpa.OfflineModelConfig(
      senseVoice: sherpa.OfflineSenseVoiceModelConfig(
        model: paths.requirePath(AsrAssetRole.model),
        // Empty is sherpa's "auto". A code outside zh/en/ja/ko/yue is refused
        // by sherpa at load, which `languagePinFor` never produces.
        language: paths.forcedLanguage ?? '',
        // "Twenty twenty six" → "2026", and punctuation. A switch only this
        // family has: Parakeet and Whisper write digits and punctuation on
        // their own (docs/eng/03-ml-stack.md §1.4).
        useInverseTextNormalization: paths.useInverseTextNormalization,
      ),
      tokens: tokens(),
      numThreads: numThreads,
      provider: provider,
      debug: false,
    ),
    AsrArchitecture.transducer => sherpa.OfflineModelConfig(
      transducer: sherpa.OfflineTransducerModelConfig(
        encoder: paths.requirePath(AsrAssetRole.encoder),
        decoder: paths.requirePath(AsrAssetRole.decoder),
        joiner: paths.requirePath(AsrAssetRole.joiner),
      ),
      modelType: 'nemo_transducer',
      tokens: tokens(),
      numThreads: numThreads,
      provider: provider,
      debug: false,
    ),
    AsrArchitecture.whisper => sherpa.OfflineModelConfig(
      whisper: sherpa.OfflineWhisperModelConfig(
        encoder: paths.requirePath(AsrAssetRole.encoder),
        decoder: paths.requirePath(AsrAssetRole.decoder),
        // Empty means detect, per segment — which is what the Spoken language
        // setting exists to stop when the user knows the answer
        // (docs/eng/13-capture-quality-plan.md §3).
        language: paths.forcedLanguage ?? '',
      ),
      tokens: tokens(),
      numThreads: numThreads,
      provider: provider,
      debug: false,
    ),
    AsrArchitecture.moonshine => sherpa.OfflineModelConfig(
      moonshine: sherpa.OfflineMoonshineModelConfig(
        preprocessor: paths.requirePath(AsrAssetRole.preprocessor),
        encoder: paths.requirePath(AsrAssetRole.encoder),
        uncachedDecoder: paths.requirePath(AsrAssetRole.uncachedDecoder),
        cachedDecoder: paths.requirePath(AsrAssetRole.cachedDecoder),
      ),
      tokens: tokens(),
      numThreads: numThreads,
      provider: provider,
      debug: false,
    ),
    AsrArchitecture.nemoCtc => sherpa.OfflineModelConfig(
      nemoCtc: sherpa.OfflineNemoEncDecCtcModelConfig(
        model: paths.requirePath(AsrAssetRole.model),
      ),
      tokens: tokens(),
      numThreads: numThreads,
      provider: provider,
      debug: false,
    ),
    AsrArchitecture.paraformer => sherpa.OfflineModelConfig(
      paraformer: sherpa.OfflineParaformerModelConfig(
        model: paths.requirePath(AsrAssetRole.model),
      ),
      tokens: tokens(),
      numThreads: numThreads,
      provider: provider,
      debug: false,
    ),
    AsrArchitecture.dolphin => sherpa.OfflineModelConfig(
      dolphin: sherpa.OfflineDolphinModelConfig(
        model: paths.requirePath(AsrAssetRole.model),
      ),
      tokens: tokens(),
      numThreads: numThreads,
      provider: provider,
      debug: false,
    ),
    AsrArchitecture.moonshineV2 => sherpa.OfflineModelConfig(
      moonshine: sherpa.OfflineMoonshineModelConfig(
        // Two graphs. sherpa tells v1 from v2 by which fields are filled, so
        // the v1 ones must stay empty.
        encoder: paths.requirePath(AsrAssetRole.encoder),
        mergedDecoder: paths.requirePath(AsrAssetRole.mergedDecoder),
      ),
      tokens: tokens(),
      numThreads: numThreads,
      provider: provider,
      debug: false,
    ),
    AsrArchitecture.qwen3Asr => sherpa.OfflineModelConfig(
      qwen3Asr: sherpa.OfflineQwen3AsrModelConfig(
        convFrontend: paths.requirePath(AsrAssetRole.convFrontend),
        encoder: paths.requirePath(AsrAssetRole.encoder),
        decoder: paths.requirePath(AsrAssetRole.decoder),
        // A directory, not a file. The three tokenizer files are saved side
        // by side, so the vocab's directory is the tokenizer directory.
        tokenizer: p.dirname(paths.requirePath(AsrAssetRole.tokenizerVocab)),
        // The token limits stay at sherpa's defaults (512 total, 128 new).
        // 128 is not always enough: on long Polish and Hungarian spans sherpa
        // logs "Result is truncated. max_new_tokens 128 is too small". Raising
        // it to 512 was measured and did not change the word error rate, which
        // is high there for other reasons (docs/eng/07-testing.md §8).
      ),
      tokens: '',
      numThreads: numThreads,
      provider: provider,
      debug: false,
    ),
    // The streaming tier is a different recognizer entirely —
    // `OnlineRecognizer`, not this one. Reaching here means a streaming spec
    // was routed to the offline engine, which is a wiring bug.
    AsrArchitecture.streamingZipformerTransducer ||
    AsrArchitecture.streamingZipformerCtc => throw AsrConfigException(
      '${paths.architecture.name} is a streaming recogniser and cannot be '
      'loaded by the offline engine',
    ),
  };
}

/// VAD-segmented offline recognition.
class SherpaOfflineEngine implements AsrEngine {
  SherpaOfflineEngine({this.numThreads = 2, this.tuning = const VadTuning()});

  /// Decoding threads.
  ///
  /// Two rather than "all cores": on a mid-range phone the extra threads
  /// contend with the audio callback and with each other, and they heat the
  /// device into thermal throttling on a long meeting — which is exactly when
  /// the real-time factor has to hold.
  final int numThreads;

  final VadTuning tuning;

  sherpa.OfflineRecognizer? _recognizer;
  SpeechFinder? _finder;
  sherpa.SpeakerEmbeddingExtractor? _speaker;
  TurnSplitter? _splitter;
  bool _comparesHalves = false;
  AsrModelPaths? _loaded;

  /// Utterances shorter than this are not embedded.
  ///
  /// Mirrors `SpeakerTuning.minimumMatchDuration`. A second of audio does not
  /// describe a voice, and the resolver would discard the result anyway — this
  /// just avoids paying for it first.
  static const int _minimumEmbedMs = 1000;

  final _results = StreamController<AsrOutput>.broadcast();
  final _decoding = StreamController<bool>.broadcast();
  final ChunkPipeline _chunks = ChunkPipeline();
  final VadTimeline _timeline = VadTimeline();

  String? _wavDirectory;

  /// False while capturing for deferred transcription: chunks reach disk and
  /// nothing is decoded.
  bool _transcribe = true;

  /// Interruptions noted during a deferred capture, for the replay to
  /// re-insert. Stays empty on the live path.
  final List<RecordedGap> _recordedGaps = [];

  bool _verifiedHeaders = false;
  String? _pendingHeaderCheck;

  Duration _speechDecoded = Duration.zero;
  Duration _computeTime = Duration.zero;
  Duration _splittingTime = Duration.zero;
  int _segmentCount = 0;
  int _chunksWritten = 0;

  @override
  Stream<AsrOutput> get results => _results.stream;

  @override
  Stream<bool> get decoding => _decoding.stream;

  /// True once the models are resident. Load is expensive and must survive
  /// across recordings.
  bool get isLoaded => _recognizer != null && _finder != null;

  @override
  String? get loadedKey => _loaded?.loadKey;

  @override
  int? get loadedResidentBytes => _loaded?.residentEstimateBytes;

  @override
  Future<Duration> load(AsrModelPaths paths) async {
    if (loadedKey == paths.loadKey && isLoaded) return Duration.zero;

    final stopwatch = Stopwatch()..start();

    // Per-isolate static state. Calling it again in the same isolate is
    // harmless; not calling it in a new isolate is a null-pointer crash.
    sherpa.initBindings(paths.libraryDirectory);

    // Forgotten before anything is freed. If building the replacement throws,
    // the engine must not go on claiming the old model: `isLoaded` would stay
    // true over freed objects, the next load of that id would be skipped as
    // already done, and every recording after it would fail with no reason
    // given.
    _loaded = null;
    _recognizer?.free();
    _recognizer = null;
    _finder?.free();
    _finder = null;
    // Checked here, in the isolate, immediately before the native call — not
    // when the path was assembled. sherpa answers a settings file it cannot
    // open with exit(-1), so a file deleted in between must cost the setting
    // and nothing more.
    final provider = resolveAsrProvider(paths.providerConfigPath);
    if (paths.providerConfigPath != null && provider == 'cpu') {
      logWarning(
        'asr',
        'onnxruntime settings file unusable or missing '
            '(${paths.providerConfigPath}); loading with defaults',
      );
    }
    _recognizer = sherpa.OfflineRecognizer(
      sherpa.OfflineRecognizerConfig(
        model: buildOfflineModelConfig(
          paths,
          numThreads: numThreads,
          provider: provider,
        ),
      ),
    );

    _finder = SpeechFinder(
      detector: SherpaSpeechDetector(
        modelPath: paths.vadModelPath,
        tuning: tuning,
      ),
      tuning: tuning,
      timelineMsOf: _timeline.timelineMsOf,
    );

    // Optional third model. A missing speaker model is an unattributed
    // transcript, never a recording that fails to start, so a failure here is
    // logged and stepped over rather than thrown.
    _speaker?.free();
    _speaker = null;
    final speakerModelPath = paths.speakerModelPath;
    if (speakerModelPath != null) {
      try {
        _speaker = sherpa.SpeakerEmbeddingExtractor(
          config: sherpa.SpeakerEmbeddingExtractorConfig(
            model: speakerModelPath,
            // One thread. The extractor runs once per utterance against a few
            // seconds of audio; the recognizer is the expensive one and should
            // keep the cores.
            numThreads: 1,
            debug: false,
          ),
        );
      } on Object catch (error) {
        logWarning('asr', 'speaker model unavailable; not attributing', error);
      }
    }
    _comparesHalves = paths.comparesHalves;
    _splitter?.free();
    _splitter = _speaker == null || speakerModelPath == null
        ? null
        : _loadSplitter(paths, speakerModelPath);

    _loaded = paths;
    stopwatch.stop();
    return stopwatch.elapsed;
  }

  /// What cuts an utterance where the voice changes, or null to keep every
  /// utterance whole.
  ///
  /// As optional as the speaker model it uses, and for the same reason: a
  /// failure here costs the cuts, never the recording. Says which it is,
  /// because from the transcript alone the two look the same.
  TurnSplitter? _loadSplitter(AsrModelPaths paths, String speakerModelPath) {
    final segmentation = paths.segmentationModelPath;
    final threshold = paths.turnSplitThreshold;
    if (threshold == null) {
      logInfo('asr', 'turn splitting off: not measured for this speaker model');
      return null;
    }
    // Checked here for the same reason as the settings file above: it may have
    // been deleted since the path was assembled.
    if (segmentation == null || !File(segmentation).existsSync()) {
      logInfo('asr', 'turn splitting off: no segmentation model');
      return null;
    }
    try {
      final splitter = TurnSplitter.fromTuning(
        tuning,
        SherpaTurnDetector(
          segmentationModelPath: segmentation,
          speakerModelPath: speakerModelPath,
          threshold: threshold,
          numThreads: numThreads,
        ),
      );
      logInfo('asr', 'turn splitting on (threshold $threshold)');
      return splitter;
    } on Object catch (error) {
      logWarning('asr', 'turn splitting off: could not load', NoUserText(error));
      return null;
    }
  }

  /// The words in [samples], or an empty string.
  String _decode(sherpa.OfflineRecognizer recognizer, Float32List samples) {
    final stream = recognizer.createStream();
    try {
      stream.acceptWaveform(samples: samples, sampleRate: _timeline.sampleRate);
      recognizer.decode(stream);
      return recognizer.getResult(stream).text.trim();
    } finally {
      stream.free();
    }
  }

  /// The embedding for one utterance, or null.
  ///
  /// Below [SpeakerTuning.minimumMatchDuration] there is not enough voice to
  /// describe, and computing anyway would spend the time to produce something
  /// the resolver is going to discard.
  Float32List? _embed(Float32List samples, int durationMs) {
    final extractor = _speaker;
    if (extractor == null) return null;
    if (durationMs < _minimumEmbedMs) return null;

    final stream = extractor.createStream();
    try {
      stream.acceptWaveform(samples: samples, sampleRate: _timeline.sampleRate);
      stream.inputFinished();
      if (!extractor.isReady(stream)) return null;
      final embedding = extractor.compute(stream);
      return embedding.isEmpty ? null : embedding;
    } on Object catch (error) {
      // One unembeddable utterance must not stop the transcript.
      logWarning('asr', 'embedding failed for one segment', error);
      return null;
    } finally {
      stream.free();
    }
  }

  @override
  Future<void> prepareRetention(AsrModelPaths paths) async {
    // Per-isolate static state, and `writeWave` needs it as much as a
    // recogniser does. Nothing else here — the point of deferred capture is
    // that no model is resident while the microphone is open.
    sherpa.initBindings(paths.libraryDirectory);
  }

  @override
  Future<void> beginRecording({
    String? wavDirectory,
    bool transcribe = true,
  }) async {
    _finder?.reset();
    _chunks.finish();
    _timeline.reset();

    _transcribe = transcribe;
    _recordedGaps.clear();
    _wavDirectory = wavDirectory;
    _verifiedHeaders = false;
    _pendingHeaderCheck = null;
    _speechDecoded = Duration.zero;
    _computeTime = Duration.zero;
    _splittingTime = Duration.zero;
    _segmentCount = 0;
    _chunksWritten = 0;
  }

  @override
  void feed(Float32List samples) {
    if (samples.isEmpty) return;

    _timeline.onSamples(samples.length);

    // Retention first: audio that reaches disk survives a crash mid-decode.
    // Unconditional, and no longer behind a loaded VAD — in deferred capture
    // there is no VAD to load, and reaching disk is the *entire* job.
    var wavBytes = 0;
    for (final chunk in _chunks.add(samples)) {
      wavBytes += _writeChunk(chunk);
    }

    final finder = _finder;
    if (!_transcribe || finder == null) {
      // Still report the bytes: the capture screen's storage figure is fed from
      // these, and in deferred mode it is the only progress there is to show.
      if (wavBytes > 0 || _pendingHeaderCheck != null) {
        _publish(const [], Duration.zero, Duration.zero, wavBytes);
      }
      return;
    }

    _transcribeSpans(finder.add(samples), extraWavBytes: wavBytes);
  }

  /// How much audio one [feed] call may carry during a replay.
  ///
  /// **This must stay close to a real capture buffer.** `record` delivers about
  /// 2,048 samples at a time and the live path asks the detector what it found
  /// after every one of them. Handing `feed` a whole 30-second chunk instead is
  /// not the same operation wearing a different shape: [PreRollBuffer] holds
  /// `maxSpeechDuration + preRoll + 2` seconds, about 14, until speech is
  /// reported. Thirty seconds written in a single `add` wraps the ring and
  /// overwrites its own start, and every utterance in the lost part is cut out
  /// of audio from the wrong place or of nothing at all.
  ///
  /// The failure is silent and looks like a recogniser that heard almost
  /// nothing — which is exactly what it produces.
  static const int _replayFeedSamples = 2048;

  @override
  Future<void> feedFile(String path) async {
    // sherpa's own reader, matching the writer that produced the file. The
    // whole chunk lands in memory at once, which is bounded by design — 30
    // seconds at 16 kHz float32 is under 2 MB.
    final wave = sherpa.readWave(path);
    // The models are 16 kHz only and report nothing when given anything else —
    // they transcribe it, confidently and wrongly. Every writer of these files
    // resamples first, so a different rate here is a bug upstream, and a loud
    // one is the only kind anybody would find.
    if (wave.sampleRate != 16000) {
      throw FormatException(
        'chunk is ${wave.sampleRate} Hz, the recogniser needs 16000',
        path,
      );
    }
    for (final slice in replaySlices(wave.samples, _replayFeedSamples)) {
      feed(slice);
    }
  }

  @override
  void insertGap(Duration duration) {
    if (!_transcribe) {
      // Deferred capture. The hole is not in the audio — the recording stopped
      // and started again — so it is noted against a chunk boundary and
      // re-inserted at replay. Cutting a short chunk here is what makes
      // "after chunk n" exact.
      final partial = _chunks.flush();
      final bytes = partial == null ? 0 : _writeChunk(partial);
      _recordedGaps.add(
        RecordedGap(
          // `_chunksWritten` counts what has reached disk, so the last index
          // written is one less. A gap before any audio at all attaches to -1,
          // which the replay reads as "before the first chunk".
          afterChunkIndex: _chunksWritten - 1,
          durationMs: duration.inMilliseconds,
        ),
      );
      _timeline.onGap(duration);
      if (bytes > 0) _publish(const [], Duration.zero, Duration.zero, bytes);
      return;
    }

    final finder = _finder;
    if (finder == null) return;

    // Close whatever was mid-utterance before the microphone went away, so the
    // words either side of the hole never land in the same segment — a short
    // segment held for joining included.
    _transcribeSpans(finder.flush());
    finder.startAfterGap();

    final (startMs, endMs) = _timeline.onGap(duration);
    _segmentCount++;
    _emit(
      AsrOutput(
        segments: [
          AsrSegment(startMs: startMs, endMs: endMs, text: '', isGap: true),
        ],
        speechDecoded: Duration.zero,
        computeTime: Duration.zero,
      ),
    );
  }

  @override
  Future<AsrSummary> endRecording() async {
    final finder = _finder;
    if (_transcribe && finder != null) {
      _transcribeSpans(finder.flush());
      if (_timeline.audioFed > Duration.zero) {
        logInfo('asr', finder.describeLevel());
      }
    }

    // The trailing partial chunk still deserves to reach disk.
    final tail = _chunks.finish();
    if (tail != null) {
      final bytes = _writeChunk(tail);
      if (bytes > 0 || _pendingHeaderCheck != null) {
        _emit(
          AsrOutput(
            segments: const [],
            speechDecoded: Duration.zero,
            computeTime: Duration.zero,
            wavBytesWritten: bytes,
            headerCheck: _takeHeaderCheck(),
          ),
        );
      }
    }

    if (_splitter != null && _speechDecoded > Duration.zero) {
      logInfo(
        'asr',
        'turn splitting took ${_splittingTime.inMilliseconds} ms over '
            '${_speechDecoded.inMilliseconds} ms of speech',
      );
    }

    return AsrSummary(
      audioIn: _timeline.elapsed,
      speechDecoded: _speechDecoded,
      computeTime: _computeTime,
      segmentCount: _segmentCount,
      chunksWritten: _chunksWritten,
      gaps: List.unmodifiable(_recordedGaps),
    );
  }

  /// Decodes [ready], the utterances just completed, and publishes them.
  void _transcribeSpans(List<SpeechSpan> ready, {int extraWavBytes = 0}) {
    final recognizer = _recognizer;
    if (recognizer == null) return;

    // Nothing to decode, so no reason to make anyone waiting on `decoding`
    // observe a busy window that lasts no time.
    if (ready.isEmpty) {
      if (extraWavBytes > 0) {
        _publish(const [], Duration.zero, Duration.zero, extraWavBytes);
      }
      return;
    }

    // The decode below is synchronous and blocking. The `true` reaches the root
    // isolate while this one is still inside it, which is what makes the signal
    // useful at all.
    _setDecoding(true);
    final TranscribedSpans done;
    try {
      done = SpanTranscriber(
        decode: (samples) => _decode(recognizer, samples),
        embed: _embed,
        splitter: _splitter,
        comparesHalves: _comparesHalves,
        sampleRate: _timeline.sampleRate,
      ).transcribe(ready);
    } finally {
      // Even a throwing decode has to release the gate, or cleanup waits
      // forever on a recognizer that is no longer working.
      _setDecoding(false);
    }

    _splittingTime += done.splitting;
    _publish(done.segments, done.speech, done.compute, extraWavBytes);
  }

  void _publish(
    List<AsrSegment> segments,
    Duration speech,
    Duration compute,
    int extraWavBytes,
  ) {
    _speechDecoded += speech;
    _computeTime += compute;
    _segmentCount += segments.length;

    final headerCheck = _takeHeaderCheck();
    if (segments.isEmpty && extraWavBytes == 0 && headerCheck == null) return;

    _emit(
      AsrOutput(
        segments: segments,
        speechDecoded: speech,
        computeTime: compute,
        wavBytesWritten: extraWavBytes,
        headerCheck: headerCheck,
      ),
    );
  }

  bool _isDecoding = false;

  /// Emits only on change — the gate is edge-triggered and a stream of
  /// identical values would wake every waiter for nothing.
  void _setDecoding(bool value) {
    if (_isDecoding == value) return;
    _isDecoding = value;
    if (!_decoding.isClosed) _decoding.add(value);
  }

  String? _takeHeaderCheck() {
    final check = _pendingHeaderCheck;
    _pendingHeaderCheck = null;
    return check;
  }

  /// Writes one chunk WAV. Returns the bytes committed.
  int _writeChunk(AudioChunk chunk) {
    final dir = _wavDirectory;
    if (dir == null) return 0;

    final path = p.join(dir, chunk.fileName);
    // sherpa's own writer, so the headers match what its reader expects.
    // Hand-rolled RIFF headers are a needless source of subtle bugs
    // (docs/eng/04-audio-capture.md §5).
    final ok = sherpa.writeWave(
      filename: path,
      samples: chunk.samples,
      sampleRate: chunk.sampleRate,
    );
    if (!ok) throw FileSystemException('writeWave failed', path);

    _chunksWritten++;
    if (!_verifiedHeaders) {
      _verifiedHeaders = true;
      _pendingHeaderCheck = _readBackCheck(path, chunk);
    }
    return File(path).lengthSync();
  }

  /// Reads a chunk back through sherpa's own reader and reports what it saw.
  ///
  /// The check that the writer and reader agree — if they ever disagree, every
  /// transcript is quietly wrong and nothing else would say so. Run once per
  /// recording; it costs a full file read.
  String _readBackCheck(String path, AudioChunk chunk) {
    final wave = sherpa.readWave(path);
    if (wave.sampleRate != chunk.sampleRate) {
      return 'MISMATCH rate=${wave.sampleRate} expected=${chunk.sampleRate}';
    }
    if (wave.samples.length != chunk.samples.length) {
      return 'MISMATCH samples=${wave.samples.length} '
          'expected=${chunk.samples.length}';
    }
    var maxDelta = 0.0;
    for (var i = 0; i < wave.samples.length; i++) {
      final d = (wave.samples[i] - chunk.samples[i]).abs();
      if (d > maxDelta) maxDelta = d;
    }
    // 16-bit PCM quantization is 1/32768; anything larger means the data was
    // reinterpreted, not just rounded.
    const quantum = 1 / 32768;
    return maxDelta <= quantum * 2
        ? 'OK rate=${wave.sampleRate} samples=${wave.samples.length} '
              'maxDelta=${maxDelta.toStringAsExponential(2)}'
        : 'MISMATCH maxDelta=${maxDelta.toStringAsExponential(2)} '
              'quantum=${quantum.toStringAsExponential(2)}';
  }

  void _emit(AsrOutput output) {
    if (!_results.isClosed) _results.add(output);
  }

  @override
  Future<void> unload() async {
    _loaded = null;
    _recognizer?.free();
    _recognizer = null;
    _finder?.free();
    _finder = null;
    _speaker?.free();
    _speaker = null;
    _splitter?.free();
    _splitter = null;
    // Nothing can be decoding with no recogniser, and a waiter must not be
    // left on a gate this engine can no longer close.
    _setDecoding(false);
  }

  @override
  Future<void> dispose() async {
    _recognizer?.free();
    _recognizer = null;
    _finder?.free();
    _finder = null;
    _speaker?.free();
    _speaker = null;
    _splitter?.free();
    _splitter = null;
    _loaded = null;
    // Released before the stream closes, so nobody is left waiting on a gate
    // held by a recognizer that no longer exists.
    _setDecoding(false);
    await _results.close();
    await _decoding.close();
  }
}
