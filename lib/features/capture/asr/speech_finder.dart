/// From the microphone's samples to the stretches of speech in them.
///
/// The voice detector listens to a copy with a moving gain
/// (`speech_gain.dart`) and is only asked **where** speech is. The samples it
/// hands back are never used: every span is cut out of the audio as captured
/// and raised by one constant, so nothing a recogniser or a speaker model hears
/// has the moving gain in it (decision M30).
///
/// Apart from the engine so that rule is testable without a model, and free of
/// Flutter and logging, so `tool/turn_split_eval.dart` measures this code and
/// not a copy of it. [SherpaSpeechDetector] is bound by the same rules as
/// `sherpa_offline_engine.dart`: spawned isolate only, after `initBindings()`.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'speech_gain.dart';
import 'vad_segmenter.dart';

/// Hears where speech starts and ends.
abstract interface class SpeechDetector {
  /// One window of [VadTuning.windowSize] samples.
  void accept(Float32List window);

  /// The oldest finished stretch of speech not yet taken, or null. In samples
  /// since the last [reset].
  ({int start, int length})? take();

  /// Whether somebody is speaking right now.
  bool get isDetected;

  /// Finishes a stretch that is still open.
  void flush();

  void reset();

  void free();
}

/// Cuts a recording into spans ready for the recogniser: found, widened by the
/// pre-roll, joined when short, cut when too long, and levelled.
class SpeechFinder {
  SpeechFinder({
    required this.detector,
    required this.tuning,
    required this.timelineMsOf,
  });

  final SpeechDetector detector;
  final VadTuning tuning;

  /// Milliseconds on the recording's timeline for a position the [detector]
  /// reported.
  final int Function(int detectorPosition) timelineMsOf;

  late final PreRollBuffer _captured = PreRollBuffer(
    capacity: (tuning.retentionSeconds * 16000).round(),
  );
  late final SegmentJoiner _joiner = SegmentJoiner.fromTuning(tuning);
  late final DetectorGain _gain = DetectorGain(tuning);
  final SpeechLevel _level = SpeechLevel();

  /// Where the detector last started counting from zero, as a [_captured]
  /// position. It does so after every interruption, while the ring keeps
  /// counting.
  int _epochStart = 0;

  /// The oldest sample the speech being heard now may still need, or null
  /// while nobody speaks.
  int? _keepFrom;

  /// Starts a new recording.
  void reset() {
    detector.reset();
    _captured.reset();
    _joiner.reset();
    _gain.reset();
    _level.reset();
    _epochStart = 0;
    _keepFrom = null;
  }

  /// Takes the next buffer and returns the spans it completed.
  List<SpeechSpan> add(Float32List samples) {
    final from = _captured.position;
    _captured.add(samples, keepFrom: _keepFrom);
    _gain.add(samples).forEach(detector.accept);

    final ready = _drain();
    _keepFrom = detector.isDetected
        ? _keepFrom ?? math.max(0, from - tuning.lookBackSamples)
        : null;
    return [
      ...ready,
      ..._joiner.expire(
        position: _captured.position,
        speaking: detector.isDetected,
      ),
    ].expand(_finish).toList();
  }

  /// Finishes and returns everything still open, a short span held for joining
  /// included: at an interruption, and at the end of a recording.
  List<SpeechSpan> flush() {
    detector.flush();
    _keepFrom = null;
    return [..._drain(), ..._joiner.flush()].expand(_finish).toList();
  }

  /// Audio from here on does not follow on from what came before. [flush]
  /// comes first, while positions still mean the old stretch.
  void startAfterGap() {
    detector.reset();
    _gain.restart();
    _epochStart = _captured.position;
  }

  /// What to log about the recording's level.
  String describeLevel() => _level.describe(highestGain: _gain.highest);

  void free() => detector.free();

  List<SpeechSpan> _drain() {
    final ready = <SpeechSpan>[];
    for (var found = detector.take(); found != null; found = detector.take()) {
      // Whoever speaks now started after this.
      _keepFrom = null;

      // Below this it is a cough, a chair, or a door — not something said.
      if (found.length < tuning.minSpeechSamples) continue;

      // Silero reports a start slightly after speech actually starts, so the
      // first phoneme falls outside the segment. Widen it backwards into the
      // audio that preceded it — measured, see VadTuning.preRollDuration.
      // Never across an interruption: that audio is not next to this.
      final end = _epochStart + found.start + found.length;
      final samples = _captured.before(
        end,
        math.min(found.length + tuning.preRollSamples, end - _epochStart),
      );
      final start = end - samples.length;
      ready.addAll(
        _joiner.offer(
          SpeechSpan(
            start: start,
            samples: samples,
            startMs: timelineMsOf(start - _epochStart),
          ),
          between: (from, to) => _captured.before(to, to - from),
        ),
      );
    }
    return ready;
  }

  /// Last, when a span is whole, so that a joined one gets one gain too. Cut
  /// to length before it is raised: each piece is heard on its own, so each is
  /// levelled on its own.
  Iterable<SpeechSpan> _finish(SpeechSpan span) {
    _level.add(span.samples);
    return cappedSpans(span, tuning).map((piece) => levelled(piece, tuning));
  }
}

/// Silero, through sherpa.
class SherpaSpeechDetector implements SpeechDetector {
  SherpaSpeechDetector({required String modelPath, required VadTuning tuning})
    : _vad = sherpa.VoiceActivityDetector(
        config: sherpa.VadModelConfig(
          sileroVad: sherpa.SileroVadModelConfig(
            model: modelPath,
            threshold: tuning.threshold,
            minSilenceDuration: tuning.minSilenceDuration,
            minSpeechDuration: tuning.minSpeechDuration,
            maxSpeechDuration: tuning.maxSpeechDuration,
            windowSize: tuning.windowSize,
          ),
          // One thread. The VAD runs on every buffer and is tiny; more threads
          // only take them from the recognizer, which is the expensive one.
          numThreads: 1,
          debug: false,
        ),
        // One unclosed utterance and headroom. Not a limit: sherpa doubles
        // this buffer when somebody talks longer than it.
        bufferSizeInSeconds: tuning.maxSpeechDuration + 10,
      );

  final sherpa.VoiceActivityDetector _vad;

  @override
  void accept(Float32List window) => _vad.acceptWaveform(window);

  @override
  ({int start, int length})? take() {
    if (_vad.isEmpty()) return null;
    final segment = _vad.front();
    _vad.pop();
    return (start: segment.start, length: segment.samples.length);
  }

  @override
  bool get isDetected => _vad.isDetected();

  @override
  void flush() => _vad.flush();

  @override
  void reset() {
    _vad.reset();
    _vad.clear();
  }

  @override
  void free() => _vad.free();
}
