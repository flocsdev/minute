/// No piece of speech handed on is longer than the cap, whatever the voice
/// detector does.
///
/// A recogniser's memory grows with the longest piece it is given, and on a
/// phone one that was too long stopped the replay. Nothing would raise an error
/// here: the transcript of a good phone would look the same.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/capture/asr/vad_segmenter.dart';

const _second = 16000;
const _tuning = VadTuning();
final _random = math.Random(1);

/// [seconds] of noise as loud as speech, quiet in the 300 ms around each of
/// [pauses].
SpeechSpan _talk(
  double seconds, {
  List<double> pauses = const [],
  int start = 0,
}) {
  final samples = Float32List((seconds * _second).round());
  for (var i = 0; i < samples.length; i++) {
    final paused = pauses.any((at) => (i / _second - at).abs() < 0.15);
    samples[i] = (_random.nextDouble() - 0.5) * (paused ? 0.002 : 0.2);
  }
  return SpeechSpan(start: start, samples: samples, startMs: start ~/ 16);
}

void main() {
  /// Every rule that holds whatever the audio is.
  List<SpeechSpan> cap(SpeechSpan span) {
    final pieces = cappedSpans(span, _tuning);
    expect(pieces.first.start, span.start);
    expect(pieces.first.startMs, span.startMs);
    expect(pieces.last.end, span.end);
    for (final (i, piece) in pieces.indexed) {
      expect(piece.samples.length, lessThanOrEqualTo(_tuning.maxSpanSamples));
      expect(
        piece.samples.length,
        greaterThanOrEqualTo(_tuning.minDecodeSamples),
      );
      if (i > 0) expect(piece.start, pieces[i - 1].end);
      expect(piece.startMs, span.startMs + (piece.start - span.start) ~/ 16);
    }
    expect([for (final piece in pieces) ...piece.samples], span.samples);
    return pieces;
  }

  test('a span at the cap is handed on untouched', () {
    final span = _talk(_tuning.maxSpanDuration, pauses: [12]);
    expect(cappedSpans(span, _tuning).single, same(span));
  });

  test('a longer one is cut in the quietest moment before the cap', () {
    // The pauses at 9 and 17 s are outside the last six seconds before it.
    final span = _talk(24, pauses: [9, 13, 17], start: 40000);
    final pieces = cap(span);
    expect(pieces, hasLength(2));
    expect(
      pieces.last.start - span.start,
      closeTo(13 * _second, 0.06 * _second),
    );
  });

  test('and again, until every piece fits', () {
    final pieces = cap(_talk(60, pauses: [15, 27, 40]));
    expect([
      for (final piece in pieces.skip(1)) (piece.start / _second).round(),
    ], containsAllInOrder([15, 27, 40]));
  });

  test('a real meeting without a pause for 131 s is cut too', () {
    expect(cap(_talk(131)).length, greaterThanOrEqualTo(9));
  });

  test('what is left over is never too short to decode', () {
    // The quietest moment would leave 0.7 s behind it.
    final span = _talk(16.5, pauses: [12, 15.8]);
    final pieces = cap(span);
    expect(pieces.last.start, closeTo(12 * _second, 0.06 * _second));
    for (
      var samples = _tuning.maxSpanSamples + 1;
      samples < _tuning.maxSpanSamples + 2 * _second;
      samples += 1777
    ) {
      cap(_talk(samples / _second));
    }
  });

  test('silence is cut as late as it can be', () {
    final span = SpeechSpan(
      start: 0,
      samples: Float32List(20 * _second),
      startMs: 0,
    );
    expect(cap(span).first.samples.length, closeTo(15.9 * _second, 1));
  });

  test('a join never makes a piece that would be cut apart again', () {
    for (final tuning in const [_tuning, VadTuning(maxSpeechDuration: 20)]) {
      expect(tuning.maxJoinedSamples, lessThanOrEqualTo(tuning.maxSpanSamples));
    }
  });
}
