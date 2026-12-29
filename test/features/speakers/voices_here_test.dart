/// The voices of one recording, and which of two is left when they are one.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/speakers/voices_here.dart';

Speaker _speaker(int id, {String? name, bool isSelf = false}) => Speaker(
  id: id,
  uuid: 'speaker-$id',
  displayName: name ?? 'Recognized Voice $id',
  isSelf: isSelf,
  updateCount: 1,
  embeddingModelId: 'cam++',
);

TranscriptSegment _line(
  int idx,
  int? speaker,
  int seconds, {
  bool gap = false,
}) => TranscriptSegment(
  id: idx,
  recordingId: 1,
  idx: idx,
  start: Duration(minutes: idx),
  end: Duration(minutes: idx, seconds: seconds),
  text: '',
  cleanedText: null,
  confidence: null,
  isGap: gap,
  source: SegmentSource.offline,
  speakerId: speaker,
);

VoiceHere _voice(Speaker speaker, int seconds) => VoiceHere(
  speaker: speaker,
  colour: 0,
  said: Duration(seconds: seconds),
);

void main() {
  group('voicesHere', () {
    test('adds up what each says, in the order they first spoke', () {
      final voices = voicesHere(
        [
          _line(0, null, 9),
          _line(1, 5, 10),
          _line(2, 3, 20),
          _line(3, null, 50, gap: true),
          _line(4, 5, 4),
        ],
        [_speaker(3), _speaker(5)],
      );
      expect(
        [for (final v in voices) (v.speaker.id, v.colour, v.said.inSeconds)],
        [(5, 0, 14), (3, 1, 20)],
      );
    });

    test('one that has not been read yet is left out, and moves no colour', () {
      final voices = voicesHere(
        [_line(0, 5, 10), _line(1, 3, 20)],
        [_speaker(3)],
      );
      expect([for (final v in voices) (v.speaker.id, v.colour)], [(3, 1)]);
    });
  });

  group('mergeOf keeps', () {
    int keptOf(VoiceHere voice, VoiceHere other) =>
        mergeOf(voice, other).kept.id;

    test('the one with a name, whichever was picked', () {
      final maya = _voice(_speaker(1, name: 'Maya'), 2);
      final stranger = _voice(_speaker(2), 60);
      expect(keptOf(maya, stranger), 1);
      expect(keptOf(stranger, maya), 1);
      expect(mergeOf(maya, stranger).gone.id, 2);
    });

    test("the owner's own like one with a name", () {
      final owner = _voice(_speaker(1, isSelf: true), 2);
      final stranger = _voice(_speaker(2), 60);
      expect(keptOf(owner, stranger), 1);
      expect(keptOf(stranger, owner), 1);
    });

    test('of two without a name the one that says more', () {
      final little = _voice(_speaker(1), 2);
      final lot = _voice(_speaker(2), 60);
      expect(keptOf(little, lot), 2);
      expect(keptOf(lot, little), 2);
    });

    test('the one that was picked, where nothing else decides', () {
      final a = _voice(_speaker(1), 5);
      final b = _voice(_speaker(2), 5);
      expect(keptOf(a, b), 2);
      expect(keptOf(b, a), 1);

      final maya = _voice(_speaker(3, name: 'Maya'), 60);
      final may = _voice(_speaker(4, name: 'May'), 5);
      expect(keptOf(maya, may), 4);
    });
  });
}
