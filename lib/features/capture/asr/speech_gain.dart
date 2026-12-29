/// The two gains quiet speech needs, and what is known about how quiet it was.
///
/// A phone on a table hears people at about −45 dBFS, and the voice detector
/// then misses much of what they say (decision M30). Two different gains
/// answer that, and they must not be mixed up:
///
/// - [DetectorGain] follows the level from moment to moment. Only the voice
///   detector ever hears it. Heard by a speaker model, a moving gain is part of
///   the voice it describes.
/// - [spanGain] is one number for a whole stretch of speech, for the
///   recogniser and the speaker models. It moves the level and nothing else.
///
/// Pure: no models, no logging.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'vad_segmenter.dart';

/// Raises the copy of the audio the voice detector listens to.
///
/// Works in the detector's own windows, so what it hears does not depend on
/// the size of the buffers the microphone or a replay delivers. Causal: a
/// window's gain depends on that window and the ones before it, which is what
/// lets a live recording and a replay of it be cut in the same places.
class DetectorGain {
  DetectorGain(this.tuning)
    : _peaks = Float64List(tuning.gainMemory * _rate ~/ tuning.windowSize),
      _pending = Float32List(tuning.windowSize);

  static const int _rate = 16000;

  final VadTuning tuning;

  /// The largest peak of each of the last [VadTuning.gainMemory] seconds'
  /// windows, as a ring.
  final Float64List _peaks;
  int _windows = 0;

  final Float32List _pending;
  int _pendingLength = 0;

  double _highest = 1;

  /// The largest gain given since the last [reset].
  double get highest => _highest;

  /// [samples] with the gain applied, in whole windows. What does not fill one
  /// waits for the next call.
  List<Float32List> add(Float32List samples) {
    final out = <Float32List>[];
    var at = 0;
    while (at < samples.length) {
      final take = math.min(
        _pending.length - _pendingLength,
        samples.length - at,
      );
      _pending.setRange(_pendingLength, _pendingLength + take, samples, at);
      _pendingLength += take;
      at += take;
      if (_pendingLength < _pending.length) break;
      out.add(_raise(_pending));
      _pendingLength = 0;
    }
    return out;
  }

  /// Forgets what it heard, for audio that does not follow on from it.
  void restart() {
    _peaks.fillRange(0, _peaks.length, 0);
    _windows = 0;
    _pendingLength = 0;
  }

  /// [restart], for a new recording.
  void reset() {
    restart();
    _highest = 1;
  }

  Float32List _raise(Float32List window) {
    _peaks[_windows % _peaks.length] = peakOf(window);
    _windows++;

    final gain = _gainTo(
      tuning.levelledPeak,
      _peaks.reduce(math.max),
      tuning.maxDetectorGain,
    ).clamp(1.0, tuning.maxDetectorGain);
    if (gain > _highest) _highest = gain;

    final out = Float32List(window.length);
    for (var i = 0; i < window.length; i++) {
      out[i] = (window[i] * gain).clamp(-1.0, 1.0);
    }
    return out;
  }
}

/// The one gain that brings the peak of [samples] to
/// [VadTuning.levelledPeak], or 1 for silence.
double spanGain(Float32List samples, VadTuning tuning) {
  final peak = peakOf(samples);
  if (peak == 0) return 1;
  return _gainTo(tuning.levelledPeak, peak, tuning.maxSpanGain);
}

/// [span] at one constant [spanGain].
SpeechSpan levelled(SpeechSpan span, VadTuning tuning) {
  final gain = spanGain(span.samples, tuning);
  final out = Float32List(span.samples.length);
  for (var i = 0; i < out.length; i++) {
    out[i] = span.samples[i] * gain;
  }
  return SpeechSpan(start: span.start, samples: out, startMs: span.startMs);
}

double _gainTo(double target, double peak, double most) =>
    peak * most <= target ? most : target / peak;

double peakOf(Float32List samples) {
  var peak = 0.0;
  for (final sample in samples) {
    final amplitude = sample.abs();
    if (amplitude > peak) peak = amplitude;
  }
  return peak;
}

/// How loud the speech of a recording was as captured, before any gain.
class SpeechLevel {
  double _squares = 0;
  int _samples = 0;
  double _peak = 0;

  void add(Float32List captured) {
    for (final sample in captured) {
      _squares += sample * sample;
    }
    _samples += captured.length;
    _peak = math.max(_peak, peakOf(captured));
  }

  void reset() {
    _squares = 0;
    _samples = 0;
    _peak = 0;
  }

  /// `speech level −45 dBFS rms, peak −25, gain up to +30 dB`. Numbers only,
  /// so it can go in the device log.
  String describe({required double highestGain}) {
    final gain = 'gain up to +${_db(highestGain)} dB';
    if (_peak == 0) return 'no speech found, $gain';
    final rms = _db(math.sqrt(_squares / _samples));
    return 'speech level $rms dBFS rms, peak ${_db(_peak)}, $gain';
  }

  static String _db(double amplitude) => (20 * math.log(amplitude) / math.ln10)
      .round()
      .toString()
      .replaceFirst('-', '−');
}
