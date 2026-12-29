/// How segments become paragraphs, and stay findable inside them.
library;

import 'package:flutter/painting.dart' show TextRange;
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/transcript_turns.dart';

TranscriptSegment _said(
  int from,
  int to,
  String text, {
  int? by,
  String? cleaned,
  bool isGap = false,
}) => TranscriptSegment(
  id: 100 + from,
  recordingId: 1,
  idx: from,
  start: Duration(seconds: from),
  end: Duration(seconds: to),
  text: text,
  cleanedText: cleaned,
  confidence: null,
  isGap: isGap,
  source: SegmentSource.offline,
  speakerId: by,
);

/// Each row as its words, and a gap as its length in seconds.
List<Object> _rows(List<TranscriptSegment> segments) => [
  for (final item in transcriptItems(segments))
    switch (item) {
      TranscriptGap(:final length) => length.inSeconds,
      TranscriptTurn(:final text) => text,
    },
];

void main() {
  group('a turn', () {
    test('is what one person says until someone else does', () {
      expect(
        _rows([
          _said(0, 4, 'One.', by: 1),
          _said(5, 9, 'Two.', by: 1),
          _said(10, 14, 'Three.', by: 2),
          _said(15, 19, 'Four.', by: 1),
        ]),
        ['One. Two.', 'Three.', 'Four.'],
      );
    });

    test('of nobody in particular is not joined to one of somebody', () {
      expect(
        _rows([
          _said(0, 4, 'One.', by: 1),
          _said(5, 9, 'Two.'),
          _said(10, 14, 'Three.'),
        ]),
        ['One.', 'Two. Three.'],
      );
    });

    test('joins all of a voice note, where nobody was told apart', () {
      expect(_rows([_said(0, 4, 'One.'), _said(5, 9, 'Two.')]), ['One. Two.']);
    });

    test('ends after more than 20 seconds of silence', () {
      expect(
        _rows([
          _said(0, 4, 'One.', by: 1),
          _said(24, 28, 'Two.', by: 1),
          _said(49, 52, 'Three.', by: 1),
        ]),
        ['One. Two.', 'Three.'],
      );
    });

    test('never crosses an interruption, however short', () {
      expect(
        _rows([
          _said(0, 4, 'One.', by: 1),
          _said(4, 7, '', isGap: true),
          _said(7, 9, 'Two.', by: 1),
        ]),
        ['One.', 3, 'Two.'],
      );
    });

    test('stops growing at the cap, the spaces counted', () {
      final half = 'a' * 299;
      expect(_rows([_said(0, 1, half), _said(1, 2, '${half}b')]), hasLength(1));
      expect(
        _rows([_said(0, 1, half), _said(1, 2, '${half}bc')]),
        hasLength(2),
      );
      // One segment longer than the cap is still one piece.
      expect(_rows([_said(0, 1, 'a' * 900)]), hasLength(1));
    });

    test('reads the cleaned words, and leaves out segments with none', () {
      expect(
        _rows([
          _said(0, 4, 'UM ONE', cleaned: 'One.'),
          _said(5, 6, '  '),
          _said(7, 9, ' Two. '),
        ]),
        ['One. Two.'],
      );
    });

    test('of nothing is nothing', () {
      expect(transcriptItems(const []), isEmpty);
      expect(transcriptItems([_said(0, 1, '')]), isEmpty);
    });
  });

  group('a segment inside a turn', () {
    final turn =
        transcriptItems([
              _said(3, 5, 'One.', by: 1),
              _said(6, 9, 'Two two.', by: 1),
              _said(9, 12, 'Three.', by: 1),
            ]).single
            as TranscriptTurn;

    test('is found from the character under a finger', () {
      expect(turn.text, 'One. Two two. Three.');
      expect(turn.start, const Duration(seconds: 3));
      expect([0, 3, 4, 5, 12, 13, 14, 20, 99].map(turn.segmentAtCharacter), [
        0,
        0,
        0,
        1,
        1,
        1,
        2,
        2,
        2,
      ]);
    });

    test('knows its own characters', () {
      expect(turn.charactersOf(1), const TextRange(start: 5, end: 13));
      expect(turn.charactersOf(1).textInside(turn.text), 'Two two.');
      expect(turn.charactersOf(2).textInside(turn.text), 'Three.');
    });

    test('is heard from its start to just before its end', () {
      Duration at(double seconds) =>
          Duration(milliseconds: (seconds * 1000).round());
      expect(turn.segmentHeardAt(null), isNull);
      expect(turn.segmentHeardAt(at(2.9)), isNull);
      expect(turn.segmentHeardAt(at(3)), 0);
      expect(turn.segmentHeardAt(at(5.5)), isNull, reason: 'between two');
      expect(turn.segmentHeardAt(at(9)), 2);
      expect(turn.segmentHeardAt(at(12)), isNull);
    });

    test('is found by its id', () {
      expect(turn.indexOfSegment(106), 1);
      expect(turn.indexOfSegment(7), isNull);
      expect(turn.indexOfSegment(null), isNull);
    });
  });
}
