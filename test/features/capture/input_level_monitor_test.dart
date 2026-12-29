/// The thresholds, argued about here rather than on a device.
///
/// This class exists because a level problem is otherwise silent: sherpa
/// returns a transcript for audio peaking at −40 dBFS, just a worse one. So the
/// failure mode a test has to rule out is not "wrong verdict" but "warns about
/// nothing" — a monitor that cries quiet during a pause, or during a room with
/// nobody in it, is one a user learns to ignore, and then it is not there for
/// the recording where it mattered.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/capture/audio/input_level_monitor.dart';

/// A buffer of [samples] at a constant amplitude, alternating sign so it reads
/// as signal rather than DC.
Float32List tone(int samples, double amplitude) {
  final out = Float32List(samples);
  for (var i = 0; i < samples; i++) {
    out[i] = i.isEven ? amplitude : -amplitude;
  }
  return out;
}

void main() {
  /// One full window, fed in realistic buffer-sized pieces.
  InputLevel verdictFor(Float32List window, {int bufferSize = 2048}) {
    final monitor = InputLevelMonitor(windowSamples: window.length);
    for (var i = 0; i < window.length; i += bufferSize) {
      final end = math.min(i + bufferSize, window.length);
      monitor.add(Float32List.sublistView(window, i, end));
    }
    return monitor.level;
  }

  group('too quiet', () {
    test('speech well below the floor is reported', () {
      // ~ -34 dBFS. Audible, transcribable-ish, and measurably worse.
      // Deliberately not 0.01: that is the `speechPeak` floor exactly, and
      // float32 rounds it *below* itself, so the boundary decides the test
      // rather than the behaviour.
      expect(verdictFor(tone(16000, 0.02)), InputLevel.tooQuiet);
    });

    test('ordinary conversational level is not', () {
      expect(verdictFor(tone(16000, 0.3)), InputLevel.fine);
    });

    test('silence is not a complaint', () {
      // The distinction the `speechPeak` floor exists for. An empty room is
      // quiet because nobody is talking, and saying "move closer" to someone
      // who has not started yet is how a warning stops being read.
      expect(verdictFor(tone(16000, 0.001)), InputLevel.fine);
      expect(verdictFor(Float32List(16000)), InputLevel.fine);
    });
  });

  group('clipping', () {
    test('sustained full-scale audio is reported', () {
      expect(verdictFor(tone(16000, 1.0)), InputLevel.clipping);
    });

    test('a handful of clipped samples is a door slam, not a verdict', () {
      final window = tone(16000, 0.3);
      // Ten samples in sixteen thousand — far under the half-percent bar.
      for (var i = 0; i < 10; i++) {
        window[i * 100] = 1.0;
      }
      expect(verdictFor(window), InputLevel.fine);
    });

    test('clipping outranks quiet when both could be argued', () {
      // A window that is mostly near-silence with a clipped burst is a level
      // problem at the top, not at the bottom.
      final window = tone(16000, 0.001);
      for (var i = 0; i < 400; i++) {
        window[i] = 1.0;
      }
      expect(verdictFor(window), InputLevel.clipping);
    });
  });

  group('windowing', () {
    test('no verdict before a full window has been seen', () {
      final monitor = InputLevelMonitor(windowSamples: 16000);
      // Half a window of unmistakably quiet speech, and still no complaint —
      // a verdict drawn from a pause between sentences would be noise.
      expect(monitor.add(tone(8000, 0.02)), isFalse);
      expect(monitor.level, InputLevel.fine);
    });

    test('reports only when the verdict changes', () {
      final monitor = InputLevelMonitor(windowSamples: 16000);

      expect(monitor.add(tone(16000, 0.02)), isTrue);
      expect(monitor.level, InputLevel.tooQuiet);

      // Still quiet. Nothing changed, so nothing is emitted — this is what
      // keeps a steady bad signal from churning capture state every window.
      expect(monitor.add(tone(16000, 0.02)), isFalse);

      // Fixed. The user moved the phone, and gets told they fixed it.
      expect(monitor.add(tone(16000, 0.3)), isTrue);
      expect(monitor.level, InputLevel.fine);
    });

    test('reset clears the verdict for the next recording', () {
      final monitor = InputLevelMonitor(windowSamples: 16000)
        ..add(tone(16000, 0.02));
      expect(monitor.level, InputLevel.tooQuiet);

      monitor.reset();
      expect(monitor.level, InputLevel.fine);
    });
  });

  group('adviceFor', () {
    test('says nothing when there is nothing to say', () {
      expect(InputLevelMonitor.adviceFor(InputLevel.fine), isNull);
    });

    test('names the remedy, not the fault', () {
      // The recording is still running and still being kept. Copy that reads
      // like an error makes people stop a recording that is working.
      expect(
        InputLevelMonitor.adviceFor(InputLevel.tooQuiet),
        contains('closer'),
      );
      expect(
        InputLevelMonitor.adviceFor(InputLevel.clipping),
        contains('further away'),
      );
    });
  });
}
