/// Mapping diarized turns onto transcript segments.
///
/// The rule under test is the one that keeps risk 7 in check: a segment
/// straddling a hand-off gets no attribution at all, because an unattributed
/// line reads as "we don't know" and a wrongly attributed one puts words in
/// someone's mouth.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/speakers/turn_assignment.dart';

AssignableSegment segment(int id, int startMs, int endMs) => AssignableSegment(
  id: id,
  start: Duration(milliseconds: startMs),
  end: Duration(milliseconds: endMs),
);

SpeakerSpan span(int startMs, int endMs, int speaker) => SpeakerSpan(
  start: Duration(milliseconds: startMs),
  end: Duration(milliseconds: endMs),
  speaker: speaker,
);

void main() {
  test('a segment inside one turn takes that voice', () {
    final assignments = assignTurns(
      segments: [segment(1, 1000, 3000)],
      spans: [span(0, 5000, 0)],
    );
    expect(assignments, {1: 0});
  });

  test('a segment takes the voice covering most of it', () {
    // 1200 ms of voice 0 against 800 ms of voice 1 — 60%, exactly the floor.
    final assignments = assignTurns(
      segments: [segment(1, 0, 2000)],
      spans: [span(0, 1200, 0), span(1200, 2000, 1)],
    );
    expect(assignments, {1: 0});
  });

  test('a segment straddling a hand-off is left alone', () {
    // An even split is precisely the case where guessing is worst: the
    // transcript would assert one of two people said something both partly
    // did.
    final assignments = assignTurns(
      segments: [segment(1, 0, 2000)],
      spans: [span(0, 1000, 0), span(1000, 2000, 1)],
    );
    expect(assignments, isEmpty);
  });

  test('a segment mostly silence is not attributed on the strength of a word',
      () {
    // 400 ms of speech in a 2 s segment. The speech is unambiguous; the
    // segment is not.
    final assignments = assignTurns(
      segments: [segment(1, 0, 2000)],
      spans: [span(0, 400, 0)],
    );
    expect(assignments, isEmpty);
  });

  test('non-contiguous turns by the same voice add up', () {
    // Someone interrupted and resumed. Both halves are theirs.
    final assignments = assignTurns(
      segments: [segment(1, 0, 2000)],
      spans: [
        span(0, 900, 0),
        span(900, 1100, 1),
        span(1100, 2000, 0),
      ],
    );
    expect(assignments, {1: 0});
  });

  test('a segment no turn covers gets no voice', () {
    final assignments = assignTurns(
      segments: [segment(1, 10000, 12000)],
      spans: [span(0, 5000, 0)],
    );
    expect(assignments, isEmpty);
  });

  test('no turns at all attributes nothing', () {
    expect(
      assignTurns(segments: [segment(1, 0, 2000)], spans: []),
      isEmpty,
    );
  });

  test('a zero-length segment is skipped rather than divided by', () {
    final assignments = assignTurns(
      segments: [segment(1, 1000, 1000), segment(2, 0, 2000)],
      spans: [span(0, 5000, 0)],
    );
    expect(assignments, {2: 0});
  });

  test('the confidence floor is adjustable and actually binds', () {
    final segments = [segment(1, 0, 2000)];
    final spans = [span(0, 1000, 0), span(1000, 2000, 1)];

    expect(assignTurns(segments: segments, spans: spans), isEmpty);
    expect(
      assignTurns(segments: segments, spans: spans, minimumConfidence: 0.5),
      {1: 0},
    );
  });

  test('several segments are assigned independently', () {
    final assignments = assignTurns(
      segments: [
        segment(1, 0, 1000),
        segment(2, 1000, 2000),
        segment(3, 2000, 3000),
      ],
      spans: [span(0, 1000, 0), span(1000, 3000, 1)],
    );
    expect(assignments, {1: 0, 2: 1, 3: 1});
  });

  group('distinctSpeakers', () {
    test('counts voices that were actually used', () {
      expect(distinctSpeakers({1: 0, 2: 1, 3: 1}), 2);
    });

    test('a cluster whose segments all fell below the floor counts for none', () {
      // Diarization may have found three voices; the archive only knows the
      // ones it could attribute, and reporting more would overstate it.
      final assignments = assignTurns(
        segments: [segment(1, 0, 2000)],
        spans: [span(0, 1900, 0), span(1900, 2000, 1)],
      );
      expect(distinctSpeakers(assignments), 1);
    });

    test('nothing assigned is no speakers', () {
      expect(distinctSpeakers(const {}), 0);
    });
  });
}
