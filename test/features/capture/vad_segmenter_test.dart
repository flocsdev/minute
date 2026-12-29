import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/capture/asr/vad_segmenter.dart';

void main() {
  group('VadTuning', () {
    test("overrides sherpa's 5 s utterance cap", () {
      // The default chops continuous speech mid-sentence, which is the
      // fixed-grid problem VAD exists to solve.
      const tuning = VadTuning();
      expect(tuning.maxSpeechDuration, 12.0);
      expect(
        tuning.maxSpeechDuration,
        lessThan(tuning.maxSpanDuration - 2),
        reason: 'sherpa needs time to find a pause before the hard cut',
      );
    });

    test('sample counts follow from the durations', () {
      const tuning = VadTuning();
      expect(tuning.minSpeechSamples, 4000);
      expect(tuning.preRollSamples, 4000);
    });

    test('the pre-roll can never reach into the previous utterance', () {
      // It has to be shorter than the silence that closed the last one.
      const tuning = VadTuning();
      expect(tuning.preRollDuration, lessThan(tuning.minSilenceDuration));
    });

    test('retention covers the oldest utterance the detector could hold', () {
      const tuning = VadTuning();
      expect(
        tuning.retentionSeconds,
        greaterThan(tuning.maxSpeechDuration + tuning.preRollDuration),
      );
    });
  });

  group('PreRollBuffer', () {
    Float32List ramp(int n, {int from = 0}) =>
        Float32List.fromList(List<double>.generate(n, (i) => (from + i) * 1.0));

    test('returns the samples immediately before a position', () {
      final buffer = PreRollBuffer(capacity: 1000)..reset();
      buffer.add(ramp(500));

      final lead = buffer.before(300, 50);
      expect(lead.length, 50);
      expect(lead.first, 250.0);
      expect(lead.last, 299.0);
    });

    test('clamps at the start of the recording', () {
      // The first utterance has nothing before it, and asking must not throw.
      final buffer = PreRollBuffer(capacity: 1000)..reset();
      buffer.add(ramp(500));

      final lead = buffer.before(20, 50);
      expect(lead.length, 20);
      expect(lead.first, 0.0);
    });

    test('returns nothing at position zero', () {
      final buffer = PreRollBuffer(capacity: 1000)..reset();
      buffer.add(ramp(500));
      expect(buffer.before(0, 50), isEmpty);
    });

    test('wraps correctly once the ring has turned over', () {
      final buffer = PreRollBuffer(capacity: 100)..reset();
      buffer.add(ramp(250));

      // Positions 150..249 are still live; 0..149 have been overwritten.
      final lead = buffer.before(250, 10);
      expect(lead.length, 10);
      expect(lead.first, 240.0);
      expect(lead.last, 249.0);
    });

    test('gives back only what it still holds', () {
      final buffer = PreRollBuffer(capacity: 100)..reset();
      buffer.add(ramp(250));

      final lead = buffer.before(250, 200);
      expect(
        lead.length,
        100,
        reason: 'capacity is the ceiling, and asking for more is not an error',
      );
      expect(lead.first, 150.0);
    });

    test('survives being fed in small buffers', () {
      final oneShot = PreRollBuffer(capacity: 1000)..reset();
      oneShot.add(ramp(900));

      final piecemeal = PreRollBuffer(capacity: 1000)..reset();
      for (var i = 0; i < 900; i += 128) {
        final n = i + 128 > 900 ? 900 - i : 128;
        piecemeal.add(ramp(n, from: i));
      }

      expect(piecemeal.position, oneShot.position);
      expect(piecemeal.before(800, 64), oneShot.before(800, 64));
    });

    test('grows rather than overwrite audio still needed', () {
      final buffer = PreRollBuffer(capacity: 100)..reset();
      buffer.add(ramp(130));
      // From 60 on it is one utterance, still going.
      for (var from = 130; from < 490; from += 40) {
        buffer.add(ramp(40, from: from), keepFrom: 60);
      }
      expect(buffer.before(490, 430), ramp(430, from: 60));

      // What was gone before it grew stays gone, and is not zeros.
      expect(buffer.before(490, 490).first, greaterThanOrEqualTo(30));
    });

    test('is its own size again for the next recording', () {
      final buffer = PreRollBuffer(capacity: 100)..reset();
      buffer
        ..add(ramp(300), keepFrom: 0)
        ..reset()
        ..add(ramp(300));
      expect(buffer.before(300, 300), hasLength(100));
    });

    test('reset clears the position', () {
      final buffer = PreRollBuffer(capacity: 100)..reset();
      buffer.add(ramp(50));
      expect(buffer.position, 50);

      buffer.reset();
      expect(buffer.position, 0);
      expect(buffer.before(0, 10), isEmpty);
    });
  });

  group('VadTimeline', () {
    test('elapsed follows the audio fed', () {
      final timeline = VadTimeline()..onSamples(16000);
      expect(timeline.elapsed, const Duration(seconds: 1));
      expect(timeline.audioFed, const Duration(seconds: 1));
    });

    test('a gap advances the timeline without audio', () {
      // An interruption is a hole in wall-clock time that no samples passed
      // through. If the two are not reconciled, everything after a phone call
      // is timestamped as if the call never happened.
      final timeline = VadTimeline()..onSamples(16000);
      final (startMs, endMs) = timeline.onGap(const Duration(seconds: 124));

      expect(startMs, 1000);
      expect(endMs, 125000);
      expect(timeline.elapsed, const Duration(milliseconds: 125000));
      expect(timeline.audioFed, const Duration(seconds: 1));
      expect(timeline.totalGap, const Duration(seconds: 124));
    });

    test('VAD positions after a gap map to the right instant', () {
      // The detector is reset across a gap, so its sample counter restarts at
      // zero while the timeline does not.
      final timeline = VadTimeline()..onSamples(16000);
      timeline.onGap(const Duration(seconds: 124));

      expect(timeline.timelineMsOf(0), 125000);
      expect(timeline.timelineMsOf(16000), 126000);
    });

    test('without a gap, VAD positions are timeline positions', () {
      final timeline = VadTimeline()..onSamples(48000);
      expect(timeline.timelineMsOf(32000), 2000);
    });

    test('reset clears everything', () {
      final timeline = VadTimeline()..onSamples(16000);
      timeline.onGap(const Duration(seconds: 10));
      timeline.reset();

      expect(timeline.elapsed, Duration.zero);
      expect(timeline.totalGap, Duration.zero);
      expect(timeline.timelineMsOf(16000), 1000);
    });
  });
}
