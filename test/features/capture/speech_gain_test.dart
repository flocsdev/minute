/// What the voice detector hears, and what a whole stretch of speech is raised
/// by. Wrong numbers here are missed sentences, or voices nobody recognises.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/capture/asr/speech_gain.dart';
import 'package:minute/features/capture/asr/vad_segmenter.dart';

const _tuning = VadTuning();
const _window = 512;

/// [windows] windows that alternate between +[level] and −[level].
Float32List _tone(double level, {int windows = 1}) => Float32List.fromList([
  for (var i = 0; i < windows * _window; i++) i.isEven ? level : -level,
]);

void main() {
  group('DetectorGain', () {
    late DetectorGain gain;
    setUp(() => gain = DetectorGain(_tuning));

    /// The peak of the last window heard after feeding [samples].
    double heard(Float32List samples) => peakOf(gain.add(samples).last);

    test('raises quiet speech to −3 dBFS', () {
      expect(heard(_tone(0.056)), closeTo(0.708, 1e-3));
    });

    test('never lowers a loud one', () {
      expect(heard(_tone(0.9)), closeTo(0.9, 1e-6));
      expect(gain.highest, 1);
    });

    test('raises by 30 dB at most', () {
      expect(heard(_tone(0.001)), closeTo(0.0316, 1e-4));
      expect(gain.highest, closeTo(31.6, 1e-9));
    });

    test('silence stays silence', () {
      expect(heard(Float32List(_window)), 0);
    });

    test('a loud peak turns it down within its own window', () {
      expect(heard(_tone(0.01)), closeTo(0.316, 1e-3));
      final loud = _tone(0.01)..[300] = 0.708;
      expect(heard(loud), closeTo(0.708, 1e-6));
      expect(heard(_tone(0.01)), closeTo(0.01, 1e-6));
    });

    test('and is forgotten after ten seconds, not before', () {
      gain.add(_tone(0.708));
      const memory = 10 * 16000 ~/ _window;
      expect(heard(_tone(0.01, windows: memory - 1)), closeTo(0.01, 1e-6));
      expect(heard(_tone(0.01)), closeTo(0.316, 1e-3));
    });

    test('clips what does not fit instead of overflowing', () {
      const tuning = VadTuning(levelledPeak: 2);
      final out = DetectorGain(tuning).add(_tone(0.5)).single;
      expect(out.reduce(math.max), 1);
      expect(out.reduce(math.min), -1);
    });

    test('hears the same whatever size the buffers arrive in', () {
      final samples = Float32List.fromList([
        for (var i = 0; i < 20 * _window; i++) 0.2 * math.sin(i * i / 9000),
      ]);
      final whole = [...gain.add(samples)];

      final other = DetectorGain(_tuning);
      final pieces = <Float32List>[];
      for (var at = 0; at < samples.length; at += 700) {
        pieces.addAll(
          other.add(
            Float32List.sublistView(
              samples,
              at,
              math.min(at + 700, samples.length),
            ),
          ),
        );
      }
      expect(pieces, whole);
      expect(whole, hasLength(20));
    });

    test('leaves the captured audio alone', () {
      final samples = _tone(0.01);
      gain.add(samples);
      expect(samples, _tone(0.01));
    });

    test('after an interruption it starts over, and keeps its highest', () {
      gain
        ..add(_tone(0.001))
        ..add(_tone(0.708))
        ..add(Float32List(100))
        ..restart();
      // Starts with the new audio: the 100 zeros before the gap are gone too.
      expect(gain.add(_tone(0.056)).single.first, closeTo(0.708, 1e-3));
      expect(gain.highest, closeTo(31.6, 1e-9));
      gain.reset();
      expect(gain.highest, 1);
    });
  });

  group('a span', () {
    SpeechSpan span(Float32List samples) =>
        SpeechSpan(start: 7, samples: samples, startMs: 3);

    test('is brought to −3 dBFS, up or down', () {
      expect(
        peakOf(levelled(span(_tone(0.02)), _tuning).samples),
        closeTo(0.708, 1e-6),
      );
      expect(
        peakOf(levelled(span(_tone(1)), _tuning).samples),
        closeTo(0.708, 1e-6),
      );
    });

    test('is raised by 40 dB at most, and silence not at all', () {
      expect(spanGain(_tone(0.0001), _tuning), 100);
      expect(spanGain(Float32List(100), _tuning), 1);
      expect(spanGain(Float32List(0), _tuning), 1);
    });

    test('stays where it was', () {
      final out = levelled(span(_tone(0.02)), _tuning);
      expect((out.start, out.startMs), (7, 3));
    });
  });

  group('SpeechLevel', () {
    test('says how loud the speech was, in numbers', () {
      final level = SpeechLevel()
        ..add(_tone(0.0056, windows: 100))
        ..add(Float32List.fromList([0.056]));
      expect(
        level.describe(highestGain: 31.6),
        'speech level −45 dBFS rms, peak −25, gain up to +30 dB',
      );
    });

    test('says so when there was none', () {
      final level = SpeechLevel()..add(_tone(0.1));
      level.reset();
      expect(
        level.describe(highestGain: 31.6),
        'no speech found, gain up to +30 dB',
      );
    });
  });
}
