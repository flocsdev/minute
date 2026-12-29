/// Which voices wait, and when one has waited long enough.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/speakers/provisional_voices.dart';
import 'package:minute/features/speakers/speaker_resolver.dart';

Float32List vectorAt(double angle) => Float32List.fromList([
  math.cos(angle),
  math.sin(angle),
  0,
]);

const _floor = Duration(seconds: 8);

void main() {
  late ProvisionalVoices<String> voices;

  setUp(() {
    voices = ProvisionalVoices(
      const SpeakerTuning(
        matchDistanceThreshold: 0.35,
        minimumEnrollEvidence: _floor,
      ),
    );
  });

  VoiceDecision<String> hear(
    String piece,
    double angle, {
    int ms = 3000,
    double? halvesApart,
    List<KnownSpeaker> known = const [],
  }) => voices.hear(
    piece: piece,
    embedding: vectorAt(angle),
    length: Duration(milliseconds: ms),
    halvesApart: halvesApart,
    known: known,
  );

  KnownSpeaker stored(int id, double angle) =>
      KnownSpeaker(id: id, embedding: vectorAt(angle), updateCount: 5);

  test('pieces that agree add up to a voice, in the order heard', () {
    expect(hear('a', 0), isA<WaitingVoice<String>>());
    expect(hear('b', 0.1), isA<WaitingVoice<String>>());

    final decision = hear('c', 0.2);

    final voice = (decision as ConfirmedVoice<String>).voice;
    expect(voice.pieces, ['a', 'b', 'c']);
    expect(voice.heard, const Duration(seconds: 9));
    // The average of the three, as if they had matched one after another.
    expect(cosineDistance(voice.centroid, vectorAt(0.1)), lessThan(1e-6));
  });

  test('exactly the floor is enough', () {
    expect(hear('a', 0, ms: 4000), isA<WaitingVoice<String>>());
    expect(hear('b', 0, ms: 4000), isA<ConfirmedVoice<String>>());
  });

  test('one piece as long as the floor is enough by itself', () {
    expect(hear('a', 0, ms: 8000), isA<ConfirmedVoice<String>>());
  });

  test('two people wait apart', () {
    hear('a', 0);
    hear('b', math.pi / 2);
    hear('a', 0);
    expect(hear('b', math.pi / 2), isA<WaitingVoice<String>>());

    final first = hear('a', 0) as ConfirmedVoice<String>;
    voices.settle(first.voice);
    final second = hear('b', math.pi / 2) as ConfirmedVoice<String>;

    expect(first.voice.pieces, ['a', 'a', 'a']);
    expect(second.voice.pieces, ['b', 'b', 'b']);
  });

  test('a stored voice within the distance is found while others wait', () {
    hear('a', math.pi / 2);
    final decision = hear('b', 0.05, known: [stored(7, 0)]);
    expect((decision as ArchiveVoice<String>).match.id, 7);
  });

  test('the nearest wins, whether it is stored or waiting', () {
    // 0.8 rad is a distance of 0.30 and 0.1 rad one of 0.005, so the second
    // piece is within the threshold of both.
    final known = [stored(7, 0)];
    expect(hear('a', 0.9, known: known), isA<WaitingVoice<String>>());
    expect(hear('b', 0.8, known: known), isA<WaitingVoice<String>>());

    final confirmed = hear('c', 0.85, known: known) as ConfirmedVoice<String>;
    expect(confirmed.voice.pieces, ['a', 'b', 'c']);
  });

  test('a short piece joins a waiting voice but never starts one', () {
    expect(hear('mm', 0, ms: 1500), isA<NoVoice<String>>());
    hear('a', 0, ms: 6500);

    final confirmed = hear('yes', 0, ms: 1500) as ConfirmedVoice<String>;
    expect(confirmed.voice.pieces, ['a', 'yes']);
  });

  test('a voice not settled is still waiting, and is confirmed again', () {
    hear('a', 0, ms: 9000);
    final again = hear('b', 0) as ConfirmedVoice<String>;
    expect(again.voice.pieces, ['a', 'b']);

    voices.settle(again.voice);
    expect(hear('c', 0), isA<WaitingVoice<String>>());
  });

  test('clear forgets the speech as well as the voice', () {
    hear('a', 0, ms: 6000);
    voices.clear();
    expect(hear('b', 0, ms: 6000), isA<WaitingVoice<String>>());
  });

  group('when a new voice has to be a share of what was said', () {
    setUp(() {
      voices = ProvisionalVoices(
        const SpeakerTuning(
          matchDistanceThreshold: 0.35,
          minimumEnrollEvidence: _floor,
          minimumEnrollShare: 0.1,
        ),
      );
    });

    /// Somebody the archive knows, talking for [seconds].
    void known(int seconds) => expect(
      hear('known', 0, ms: seconds * 1000, known: [stored(7, 0)]),
      isA<ArchiveVoice<String>>(),
    );

    VoiceDecision<String> stranger(int ms) =>
        hear('new', math.pi / 2, ms: ms, known: [stored(7, 0)]);

    test('the floor holds until the share is more', () {
      known(72);
      // 8 s of 80: the floor and the share are the same.
      expect(stranger(8000), isA<ConfirmedVoice<String>>());
    });

    test('after that it takes the share, of all speech including its own', () {
      known(171);
      expect(stranger(9000), isA<WaitingVoice<String>>());
      // 18 s of 189, then 21 s of 192.
      expect(stranger(9000), isA<WaitingVoice<String>>());
      expect(stranger(3000), isA<ConfirmedVoice<String>>());
    });

    test('speech too short to compare is not counted', () {
      known(72);
      for (var i = 0; i < 20; i++) {
        expect(hear('mm', 0, ms: 900), isA<NoVoice<String>>());
      }
      expect(stranger(8000), isA<ConfirmedVoice<String>>());
    });

    test('speech that gets no name is counted', () {
      known(72);
      // Long enough to compare, too short to start a voice.
      expect(hear('mm', math.pi, ms: 1500), isA<NoVoice<String>>());
      expect(stranger(8000), isA<WaitingVoice<String>>());
    });

    test('the next recording starts from nothing', () {
      known(500);
      voices.clear();
      expect(stranger(8000), isA<ConfirmedVoice<String>>());
    });
  });

  group('a piece with two people in it', () {
    setUp(() {
      voices = ProvisionalVoices(
        const SpeakerTuning(
          matchDistanceThreshold: 0.35,
          minimumEnrollEvidence: _floor,
          ignoresMixedPieces: true,
        ),
      );
    });

    test('never starts a voice, however long it is', () {
      expect(hear('ab', 0, ms: 16000, halvesApart: 0.36), isA<NoVoice<String>>());
      // Nobody is waiting for it to be added to.
      expect(hear('a', 0, ms: 6000), isA<WaitingVoice<String>>());
    });

    test('joins a waiting one without counting, and gets its name', () {
      hear('a', 0, ms: 6000);
      expect(
        hear('ab', 0.5, ms: 10000, halvesApart: 0.36),
        isA<WaitingVoice<String>>(),
      );

      final voice = (hear('a', 0, ms: 2000) as ConfirmedVoice<String>).voice;
      expect(voice.pieces, ['a', 'a']);
      expect(voice.followers, ['ab']);
      expect(voice.heard, _floor);
      // Nor does it pull the voice towards itself.
      expect(cosineDistance(voice.centroid, vectorAt(0)), lessThan(1e-6));
    });

    test('is no more than anybody else who is too far from a waiting one', () {
      hear('a', 0, ms: 6000);
      expect(
        hear('bc', math.pi / 2, ms: 6000, halvesApart: 0.36),
        isA<NoVoice<String>>(),
      );
      final voice = (hear('a', 0, ms: 2000) as ConfirmedVoice<String>).voice;
      expect(voice.followers, isEmpty);
    });

    test('is still somebody the archive knows, before anyone waiting', () {
      hear('b', 0.5, ms: 6000);
      final decision = hear(
        'ab',
        0.4,
        ms: 6000,
        halvesApart: 0.36,
        known: [stored(7, 0)],
      );
      expect((decision as ArchiveVoice<String>).match.id, 7);
    });

    test('halves exactly at the distance are one person', () {
      expect(
        hear('a', 0, ms: 8000, halvesApart: 0.35),
        isA<ConfirmedVoice<String>>(),
      );
    });

    test('counts as speech heard', () {
      voices = ProvisionalVoices(
        const SpeakerTuning(
          matchDistanceThreshold: 0.35,
          minimumEnrollEvidence: _floor,
          minimumEnrollShare: 0.5,
          ignoresMixedPieces: true,
        ),
      );
      hear('ab', math.pi, ms: 9000, halvesApart: 1);
      expect(hear('a', 0, ms: 8000), isA<WaitingVoice<String>>());
      expect(hear('a', 0, ms: 1000), isA<ConfirmedVoice<String>>());
    });
  });

  test('a model it was not measured for takes a mixed piece like any other',
      () {
    expect(
      hear('ab', 0, ms: 8000, halvesApart: 1),
      isA<ConfirmedVoice<String>>(),
    );
  });

  test('a share means nothing to a model without a floor', () {
    voices = ProvisionalVoices(
      const SpeakerTuning(matchDistanceThreshold: 0.35, minimumEnrollShare: 1),
    );
    hear('a', 0, ms: 60000, known: [stored(7, 0)]);
    expect(hear('b', math.pi / 2, ms: 2000), isA<ConfirmedVoice<String>>());
  });

  test('without a floor, one piece long enough to enrol is a voice', () {
    voices = ProvisionalVoices(
      const SpeakerTuning(matchDistanceThreshold: 0.35),
    );
    expect(hear('mm', 0, ms: 1900), isA<NoVoice<String>>());
    expect(hear('a', 0, ms: 2000), isA<ConfirmedVoice<String>>());
  });
}
