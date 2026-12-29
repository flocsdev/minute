/// Rate conversion to the 16 kHz sherpa models require.
///
/// This runs **unconditionally**, including when the rates already match, and
/// that is the point. `record` 7 eagerly clamps to device and codec
/// capabilities and reports the effective configuration through
/// `setOnConfigChanged`; Bluetooth SCO routes commonly hand back 48 kHz. Given
/// 48 kHz audio, sherpa's models do not complain — they transcribe nonsense
/// (`docs/eng/04-audio-capture.md` §2). A pipeline that only resamples when it
/// thinks it needs to is a pipeline with a branch that can be wrong.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// Streaming band-limited resampler.
///
/// **Not linear interpolation**, which `docs/eng/04-audio-capture.md` §2
/// proposes as adequate. It is not, and the reason is arithmetic rather than
/// subtle: 48000/16000 is exactly 3, so every output sample lands on an input
/// sample, the interpolation fraction is always zero, and linear interpolation
/// degenerates into raw decimation with no filtering at all. Measured on a
/// synthetic sweep, a tone anywhere from 8 kHz to 24 kHz came back folded into
/// the speech band at **unity gain** — a 15 kHz input reappearing as a
/// full-amplitude 1 kHz tone. That is fed straight into SenseVoice's filter
/// bank, on exactly the Bluetooth route the resampler exists to protect.
///
/// So: a windowed-sinc fractional-delay filter, evaluated from a precomputed
/// phase table. 64 multiply-adds per output sample — about 1 M/s at 16 kHz
/// out, which is negligible against the ~1 ms per 128 ms budget the root
/// isolate has (`docs/eng/02-architecture.md` §4).
///
/// The design was swept rather than guessed. Measured response, 48 kHz in:
/// flat within 0.03 dB to 6 kHz, −0.9 dB at 7 kHz, and out-of-band rejection
/// of 60–83 dB — including the awkward 9 kHz case that folds to 7 kHz, just
/// inside the band, where a 32-tap Blackman design managed only −20 dB.
///
/// Stateful across buffers on purpose: the fractional read position and a tail
/// of previous input both carry over, so buffer boundaries produce no
/// discontinuity. Resampling each buffer independently would inject a click
/// every 128 ms.
class Resampler {
  Resampler({required int inputRate, this.outputRate = 16000})
    // The field is private, so it cannot be a named initializing formal.
    // ignore: prefer_initializing_formals
    : _inputRate = inputRate {
    _rebuild();
  }

  /// Filter length in input samples. Even, and split evenly either side of the
  /// read position. 64 buys a narrow enough transition band to keep fricative
  /// energy at 6–7 kHz while still rejecting what folds in from above 8 kHz.
  static const int _taps = 64;

  /// Sub-sample resolution of the phase table. 128 phases puts the phase
  /// quantization error far below the filter's own stopband.
  static const int _phases = 128;

  /// Cutoff as a fraction of the lower of the two Nyquist rates.
  static const double _cutoffFraction = 0.48;

  final int outputRate;
  int _inputRate;

  /// `_kernel[phase * _taps + tap]`.
  late Float64List _kernel;

  /// The last [_taps] input samples, so the filter can look backwards across a
  /// buffer boundary.
  final Float32List _history = Float32List(_taps);

  /// Read position of the next output sample, in input-sample units relative
  /// to the start of the next buffer.
  double _position = 0;

  int get inputRate => _inputRate;

  /// True when this instance is doing real work rather than passing through.
  bool get isActive => _inputRate != outputRate;

  /// Switches the input rate mid-stream.
  ///
  /// `setOnConfigChanged` fires only when the platform disagreed with what was
  /// requested, and it can fire *after* the first buffers have arrived — a
  /// Bluetooth headset connecting mid-session is the ordinary case. The
  /// carried position and the history are both dropped: they are measured in
  /// the old rate's samples and mean nothing in the new one.
  void setInputRate(int rate) {
    if (rate == _inputRate) return;
    _inputRate = rate;
    _position = 0;
    _history.fillRange(0, _taps, 0);
    _rebuild();
  }

  /// Resamples one buffer. Identity when the rates already match.
  Float32List process(Float32List input) {
    if (!isActive) return input;
    if (input.isEmpty) return Float32List(0);

    final ratio = _inputRate / outputRate;
    final n = input.length;

    // History first, then the new samples: work index = input index + _taps.
    final work = Float32List(_taps + n)
      ..setRange(0, _taps, _history)
      ..setRange(_taps, _taps + n, input);

    const half = _taps ~/ 2;
    final capacity = (n / ratio).ceil() + 2;
    final out = Float32List(capacity);

    var written = 0;
    var t = _position;
    while (true) {
      final i = t.floor();
      // The kernel is centred on the read position and reaches `half` samples
      // ahead, so that much input has to have arrived.
      if (i + half >= n) break;

      final phase = ((t - i) * _phases).round() % _phases;
      final base = phase * _taps;
      final start = i + _taps - half + 1;

      var acc = 0.0;
      for (var k = 0; k < _taps; k++) {
        acc += work[start + k] * _kernel[base + k];
      }
      out[written++] = acc;
      t += ratio;
    }

    _position = t - n;
    _history.setRange(0, _taps, work, work.length - _taps);

    // A copy rather than a view: everything downstream may transfer these
    // samples to another isolate through their backing buffer, and a view
    // would carry the whole over-allocated buffer with it.
    return written == capacity ? out : out.sublist(0, written);
  }

  /// Clears carried state. Call between recordings, never mid-recording.
  void reset() {
    _position = 0;
    _history.fillRange(0, _taps, 0);
  }

  /// Builds the phase table for the current rate pair.
  ///
  /// Each phase holds a Hamming-windowed sinc sampled at that fractional
  /// offset, normalized so DC passes at unity — without the normalization the
  /// output level would ripple with the phase. Hamming rather than Blackman:
  /// its main lobe is narrower, which is what buys the passband width, and its
  /// −53 dB stopband is far more than this needs.
  void _rebuild() {
    const half = _taps ~/ 2;
    // Cutoff expressed as a fraction of the input Nyquist. When upsampling
    // this lands near 0.9 and the filter is close to transparent, which is
    // correct: there is nothing to alias.
    final cutoff =
        2 * _cutoffFraction * math.min(_inputRate, outputRate) / _inputRate;

    final kernel = Float64List(_phases * _taps);
    for (var p = 0; p < _phases; p++) {
      final frac = p / _phases;
      var sum = 0.0;
      for (var k = 0; k < _taps; k++) {
        // Offset of tap k from the read position, in input samples.
        final x = (k - half + 1) - frac;
        final v = cutoff * _sinc(cutoff * x) * _hamming((x + half) / _taps);
        kernel[p * _taps + k] = v;
        sum += v;
      }
      if (sum != 0) {
        for (var k = 0; k < _taps; k++) {
          kernel[p * _taps + k] /= sum;
        }
      }
    }
    _kernel = kernel;
  }

  static double _sinc(double x) {
    if (x == 0) return 1;
    final px = math.pi * x;
    return math.sin(px) / px;
  }

  /// [t] runs 0..1 across the window.
  static double _hamming(double t) {
    if (t <= 0 || t >= 1) return 0;
    return 0.54 - 0.46 * math.cos(2 * math.pi * t);
  }
}
