/// The voice detector says where speech is, and nothing it hears goes further.
///
/// Its copy of the audio has a gain that moves. If those samples reached a
/// speaker model, the voice it describes would have the gain in it, and
/// nothing would raise an error: names would just stop matching.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/capture/asr/span_transcriber.dart';
import 'package:minute/features/capture/asr/speech_finder.dart';
import 'package:minute/features/capture/asr/speech_gain.dart';
import 'package:minute/features/capture/asr/turn_splitter.dart';
import 'package:minute/features/capture/asr/vad_segmenter.dart';

const _second = 16000;
const _tuning = VadTuning();

/// Silero's part, played by a level: loud enough is speech, and half a second
/// of quiet ends it.
class _LevelDetector implements SpeechDetector {
  static const _loud = 0.2;
  static const _quietWindows = 16;

  int _position = 0;
  int? _start;
  int _quiet = 0;
  final _found = <({int start, int length})>[];

  @override
  void accept(Float32List window) {
    expect(window, hasLength(_tuning.windowSize));
    if (peakOf(window) >= _loud) {
      _start ??= _position;
      _quiet = 0;
    } else if (_start != null && ++_quiet == _quietWindows) {
      _close(_position - (_quietWindows - 1) * window.length);
    }
    _position += window.length;
  }

  void _close(int end) {
    if (_start case final start?) {
      _found.add((start: start, length: end - start));
    }
    _start = null;
    _quiet = 0;
  }

  @override
  ({int start, int length})? take() =>
      _found.isEmpty ? null : _found.removeAt(0);

  @override
  bool get isDetected => _start != null;

  @override
  void flush() => _close(_position);

  @override
  void reset() {
    _found.clear();
    _position = 0;
    _start = null;
    _quiet = 0;
  }

  @override
  void free() {}
}

final _random = math.Random(1);

/// Room noise at about −59 dBFS.
Float32List _noise(double seconds) => Float32List.fromList([
  for (var i = 0; i < seconds * _second; i++)
    (_random.nextDouble() - 0.5) * 0.004,
]);

/// Syllables at about −45 dBFS over the same noise, four a second, getting
/// louder by [growth] over their length.
Float32List _speech(double seconds, {double growth = 1}) {
  final out = _noise(seconds);
  for (var i = 0; i < out.length; i++) {
    final syllable = math.sin(i * math.pi / (_second / 4)).abs();
    final level = 0.014 * (1 + (growth - 1) * i / out.length);
    out[i] += level * syllable * math.sin(i * 2 * math.pi * 180 / _second);
  }
  return out;
}

Float32List _all(List<Float32List> parts) =>
    Float32List.fromList([for (final part in parts) ...part]);

void main() {
  late SpeechFinder finder;

  setUp(() {
    finder = SpeechFinder(
      detector: _LevelDetector(),
      tuning: _tuning,
      timelineMsOf: (position) => position ~/ 16,
    )..reset();
  });

  List<SpeechSpan> feed(Float32List samples, {int buffer = 2048}) => [
    for (var at = 0; at < samples.length; at += buffer)
      ...finder.add(
        Float32List.sublistView(
          samples,
          at,
          math.min(at + buffer, samples.length),
        ),
      ),
  ];

  /// [samples] are the audio of [recording] from [start], times one constant.
  void expectOneGain(Float32List samples, Float32List recording, int start) {
    final captured = Float32List.sublistView(
      recording,
      start,
      start + samples.length,
    );
    final gain = peakOf(samples) / peakOf(captured);
    for (var i = 0; i < samples.length; i++) {
      if ((samples[i] - captured[i] * gain).abs() > 1e-6) {
        fail('sample $i is not the captured one times $gain');
      }
    }
  }

  test('speech too quiet for the detector is found, and heard as captured but '
      'for one gain', () {
    // Four times louder at its end: the detector's gain moves on the way.
    final recording = _all([
      _noise(1),
      _speech(4, growth: 4),
      _noise(1.5),
      _speech(3, growth: 2),
      _noise(1.5),
    ]);
    expect(peakOf(recording), lessThan(_LevelDetector._loud));

    final spans = [...feed(recording), ...finder.flush()];

    expect(spans, hasLength(2));
    for (final span in spans) {
      expect(peakOf(span.samples), closeTo(0.708, 1e-6));
      expectOneGain(span.samples, recording, span.start);
      expect(span.startMs, span.start ~/ 16);
    }
    // Widened by the pre-roll, into the audio before it.
    expect(spans.first.start, inInclusiveRange(11000, _second));
    expect(spans.first.end, inInclusiveRange(4.7 * _second, 5.1 * _second));
  });

  test('both voices of a span that is cut are decoded and embedded at the '
      "span's one gain", () {
    final recording = _all([_noise(1), _speech(6, growth: 3), _noise(1)]);
    final spans = [...feed(recording), ...finder.flush()];

    final decoded = <Float32List>[];
    final embedded = <Float32List>[];
    SpanTranscriber(
      decode: (samples) {
        decoded.add(samples);
        return 'words';
      },
      embed: (samples, _) {
        embedded.add(samples);
        return null;
      },
      splitter: TurnSplitter.fromTuning(_tuning, _CutAt(3 * _second)),
    ).transcribe(spans);

    expect(decoded, hasLength(2));
    expect(embedded, decoded);
    expectOneGain(_all(decoded), recording, spans.single.start);
  });

  test('short segments joined into one share one gain', () {
    final recording = _all([
      _noise(1),
      _speech(0.6),
      _noise(0.7),
      _speech(3, growth: 4),
      _noise(1),
    ]);
    final span = [...feed(recording), ...finder.flush()].single;
    expect(span.samples.length, greaterThan(4 * _second));
    expectOneGain(span.samples, recording, span.start);
  });

  test('the size of the buffers changes nothing', () {
    final recording = _all([_noise(1), _speech(4, growth: 4), _noise(1.5)]);
    final large = feed(recording).single;
    finder.reset();
    final small = feed(recording, buffer: 333).single;
    expect((small.start, small.end), (large.start, large.end));
    expect(small.samples, large.samples);
  });

  test('an utterance longer than the ring keeps its beginning, and is handed '
      'on in pieces', () {
    // The voice detector does hand these over: up to 131 s in real meetings.
    final recording = _all([_noise(1), _speech(70, growth: 3), _noise(1)]);
    expect(70, greaterThan(_tuning.retentionSeconds));

    final spans = [...feed(recording), ...finder.flush()];
    expect(spans.first.start, lessThan(1.1 * _second));
    expect(spans.last.end, greaterThan(70.5 * _second));
    for (final (i, span) in spans.indexed) {
      expect(span.samples.length, lessThanOrEqualTo(16 * _second));
      expect(span.startMs, span.start ~/ 16);
      if (i > 0) expect(span.start, spans[i - 1].end);
      // Its own gain, not one from the louder end of the utterance.
      expect(peakOf(span.samples), closeTo(0.708, 1e-6));
      expectOneGain(span.samples, recording, span.start);
    }
  });

  test('after an interruption, positions still name the right audio', () {
    final before = _all([_noise(1), _speech(3)]);
    // Not a whole number of windows: what is left over must not shift the rest.
    final cut = Float32List.sublistView(before, 0, before.length - 77);
    final after = _all([_speech(3), _noise(1)]);

    final first = [...feed(cut), ...finder.flush()].single;
    finder.startAfterGap();
    final second = [...feed(after), ...finder.flush()].single;

    expectOneGain(first.samples, cut, first.start);
    // Speech from the first moment, and still nothing from before the gap.
    expect(second.start, cut.length);
    expectOneGain(second.samples, after, second.start - cut.length);
    expect(second.startMs, 0, reason: 'counted from the gap');
  });

  test('says how loud the speech was before it raised it', () {
    feed(_all([_noise(1), _speech(4), _noise(1)]));
    expect(
      finder.describeLevel(),
      matches(r'^speech level −4\d dBFS rms, peak −3\d, gain up to \+30 dB$'),
    );
    finder.reset();
    expect(finder.describeLevel(), 'no speech found, gain up to +0 dB');
  });
}

class _CutAt implements TurnDetector {
  _CutAt(this.at);

  final int at;

  @override
  List<VoiceTurn> detect(Float32List samples) => [
    VoiceTurn(start: 0, end: at, voice: 0),
    VoiceTurn(start: at, end: samples.length, voice: 1),
  ];

  @override
  void free() {}
}
