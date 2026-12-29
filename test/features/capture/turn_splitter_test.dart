/// Where an utterance is cut when the voice changes, and that every piece
/// keeps its place on the recording.
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/capture/asr/turn_splitter.dart';
import 'package:minute/features/capture/asr/vad_segmenter.dart';

const _second = 16000;

/// A turn in seconds.
VoiceTurn turn(double from, double to, int voice) => VoiceTurn(
  start: (from * _second).round(),
  end: (to * _second).round(),
  voice: voice,
);

/// The cuts in seconds, for a span of [length] seconds.
List<double> cuts(List<VoiceTurn> turns, {double length = 20}) => [
  for (final cut in voiceChangeCuts(
    turns,
    length: (length * _second).round(),
    minPiece: const VadTuning().minDecodeSamples,
  ))
    cut / _second,
];

class _FakeDetector implements TurnDetector {
  _FakeDetector(this.turns);

  final List<VoiceTurn> turns;
  int asked = 0;
  bool freed = false;

  @override
  List<VoiceTurn> detect(Float32List samples) {
    asked++;
    return turns;
  }

  @override
  void free() => freed = true;
}

/// Sample `i` holds `i`, so where a piece came from is readable in it.
SpeechSpan _span(double seconds, {int start = 0, int startMs = 0}) {
  final samples = Float32List((seconds * _second).round());
  for (var i = 0; i < samples.length; i++) {
    samples[i] = i.toDouble();
  }
  return SpeechSpan(start: start, samples: samples, startMs: startMs);
}

void main() {
  group('voiceChangeCuts', () {
    test('one voice, or nobody heard, is not cut', () {
      expect(cuts([]), isEmpty);
      expect(cuts([turn(0, 20, 0)]), isEmpty);
      expect(cuts([turn(0, 5, 3), turn(6, 12, 3), turn(12, 20, 3)]), isEmpty);
    });

    test('the middle of the pause between two voices', () {
      expect(cuts([turn(0, 5, 0), turn(6, 20, 1)]), [5.5]);
    });

    test('the boundary itself when two voices touch', () {
      expect(cuts([turn(0, 5, 0), turn(5, 20, 1)]), [5]);
    });

    test('the middle of the overlap when they talk over each other', () {
      expect(cuts([turn(0, 8, 0), turn(6, 20, 1)]), [7]);
    });

    test('every change in a back and forth, whatever order they come in', () {
      expect(
        cuts([turn(10, 15, 0), turn(0, 5, 0), turn(15, 20, 1), turn(5, 10, 1)]),
        [5, 10, 15],
      );
    });

    test('a short reply in between folds, and what it divided is one turn', () {
      expect(
        cuts([turn(0, 8, 0), turn(8.2, 9.2, 1), turn(9.4, 20, 0)]),
        isEmpty,
      );
    });

    test(
      'a short turn between two voices goes to the one it is closest to',
      () {
        // 0.1 s after the first voice, 0.9 s before the second.
        expect(cuts([turn(0, 8, 0), turn(8.1, 9.1, 2), turn(10, 20, 1)]), [
          9.55,
        ]);
        // And the other way round.
        expect(cuts([turn(0, 8, 0), turn(8.9, 9.9, 2), turn(10, 20, 1)]), [
          8.45,
        ]);
      },
    );

    test('a short turn at either end folds into its only neighbour', () {
      expect(cuts([turn(0, 1, 1), turn(1, 20, 0)]), isEmpty);
      expect(cuts([turn(0, 19, 0), turn(19, 20, 1)]), isEmpty);
    });

    test('a long enough turn is kept, a hair under is not', () {
      expect(cuts([turn(0, 1.5, 1), turn(1.5, 20, 0)]), [1.5]);
      expect(cuts([turn(0, 1.4, 1), turn(1.4, 20, 0)]), isEmpty);
    });

    test('the shortest goes first, so two halves of a reply can add up', () {
      // Folded left to right, voice 1 would vanish into voice 0 before the
      // noise between its halves was gone.
      expect(
        cuts([
          turn(0, 10, 0),
          turn(10, 11, 1),
          turn(11, 11.4, 2),
          turn(11.4, 12.4, 1),
          turn(12.4, 20, 0),
        ]),
        [10, 12.4],
      );
    });

    test('a voice inside another cannot be cut out', () {
      expect(cuts([turn(0, 20, 0), turn(8, 11, 1)]), isEmpty);
    });

    test('turns past the end of the span are held to it', () {
      expect(cuts([turn(0, 5, 0), turn(5, 10.4, 1)], length: 10), [5]);
      expect(cuts([turn(0, 5, 0), turn(11, 12, 1)], length: 10), isEmpty);
    });
  });

  group('TurnSplitter', () {
    const tuning = VadTuning();

    test('each piece knows where it is, and none of the audio is lost', () {
      final splitter = TurnSplitter.fromTuning(
        tuning,
        _FakeDetector([turn(0, 3, 0), turn(3, 7, 1), turn(7, 10, 0)]),
      );
      // Ten minutes in, after an interruption: ring and timeline disagree.
      final pieces = splitter.split(_span(10, start: 4000, startMs: 600000));

      expect([for (final p in pieces) p.startMs], [600000, 603000, 607000]);
      expect(
        [for (final p in pieces) p.start],
        [4000, 4000 + 3 * _second, 4000 + 7 * _second],
      );
      expect([for (final p in pieces) ...p.samples], _span(10).samples);
    });

    test('one voice hands back the very same span', () {
      final span = _span(10);
      final splitter = TurnSplitter.fromTuning(
        tuning,
        _FakeDetector([turn(0, 10, 0)]),
      );
      expect(splitter.split(span).single, same(span));
    });

    test('a span under the minimum is not even listened to', () {
      final detector = _FakeDetector([turn(0, 1.9, 0), turn(1.9, 3.8, 1)]);
      final splitter = TurnSplitter.fromTuning(tuning, detector);
      final span = _span(tuning.minSplitDuration - 0.01);

      expect(splitter.split(span).single, same(span));
      expect(detector.asked, 0);

      expect(splitter.split(_span(tuning.minSplitDuration)), hasLength(2));
      expect(detector.asked, 1);
    });

    test('frees its detector', () {
      final detector = _FakeDetector([]);
      TurnSplitter.fromTuning(tuning, detector).free();
      expect(detector.freed, isTrue);
    });
  });

  // sherpa ends the process over a voice that lies past the end of the audio,
  // in the silence it fills its last window with. So nothing may be left to
  // fill: 10 s windows, 1 s apart.
  group('fillLastWindow', () {
    test('ends where a window ends, with silence', () {
      final spoken = Float32List(160001)..fillRange(0, 160001, 0.5);

      final filled = fillLastWindow(spoken);

      expect(filled, hasLength(176000));
      expect(filled[160000], 0.5);
      expect(filled.skip(160001), everyElement(0));
    });

    test('leaves nothing for sherpa to fill, whatever the length', () {
      for (var length = 160001; length < 700000; length += 7919) {
        final filled = fillLastWindow(Float32List(length)).length;
        expect((filled - 160000) % 16000, 0, reason: '$length samples');
        expect(filled - length, inInclusiveRange(0, 15999));
      }
    });

    test('audio that already fits is handed over as it is', () {
      for (final length in [0, 159999, 160000, 176000]) {
        final samples = Float32List(length);
        expect(fillLastWindow(samples), same(samples));
      }
    });
  });
}
