/// A new transcript of the same audio keeps who said what.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/speakers/carry_speakers.dart';

TranscriptSegment old(int idx, int fromMs, int toMs, {int? speaker}) =>
    TranscriptSegment(
      id: idx + 100,
      recordingId: 1,
      idx: idx,
      start: Duration(milliseconds: fromMs),
      end: Duration(milliseconds: toMs),
      text: 'OLD $idx',
      cleanedText: null,
      confidence: null,
      isGap: false,
      source: SegmentSource.offline,
      speakerId: speaker,
    );

NewSegment fresh(int idx, int fromMs, int toMs, {bool gap = false}) =>
    NewSegment(
      idx: idx,
      start: Duration(milliseconds: fromMs),
      end: Duration(milliseconds: toMs),
      text: gap ? '' : 'NEW $idx',
      isGap: gap,
    );

void main() {
  test('the same boundaries keep the same speakers', () {
    expect(
      carrySpeakers(
        from: [old(0, 0, 2000, speaker: 7), old(1, 2500, 5000, speaker: 9)],
        to: [fresh(0, 0, 2000), fresh(1, 2500, 5000)],
      ),
      {0: 7, 1: 9},
    );
  });

  test('a joined segment goes to whoever spoke longer inside it', () {
    // Two short turns of 7 (1.2 s together) against one of 9 (2 s).
    expect(
      carrySpeakers(
        from: [
          old(0, 0, 600, speaker: 7),
          old(1, 800, 1400, speaker: 7),
          old(2, 1600, 3600, speaker: 9),
        ],
        to: [fresh(0, 0, 3600)],
      ),
      {0: 9},
    );
  });

  test('a tie goes to the speaker heard first', () {
    expect(
      carrySpeakers(
        from: [old(0, 0, 1000, speaker: 7), old(1, 1000, 2000, speaker: 9)],
        to: [fresh(0, 0, 2000)],
      ),
      {0: 7},
    );
  });

  test('a segment that overlaps nothing attributed stays unattributed', () {
    expect(
      carrySpeakers(
        from: [old(0, 0, 1000, speaker: 7), old(1, 3000, 4000)],
        to: [fresh(0, 1500, 2500), fresh(1, 3000, 4000)],
      ),
      isEmpty,
    );
  });

  test('a sliver of the line before gives no speaker', () {
    // The new cut landed a moment earlier than the old one, and the old
    // transcript had nobody for the words after it.
    expect(
      carrySpeakers(
        from: [old(0, 0, 4000, speaker: 7), old(1, 4000, 8000)],
        to: [fresh(0, 0, 3850), fresh(1, 3850, 8000)],
      ),
      {0: 7},
    );
  });

  test('a short line inside a long one takes its speaker, either way round',
      () {
    expect(
      carrySpeakers(
        from: [old(0, 0, 10000, speaker: 7)],
        to: [fresh(0, 2000, 3000)],
      ),
      {0: 7},
    );
    expect(
      carrySpeakers(
        from: [old(0, 2000, 3000, speaker: 7)],
        to: [fresh(0, 0, 10000)],
      ),
      {0: 7},
    );
  });

  test('half of either line is enough, and less is not', () {
    Map<int, int> carried({required int oldMs, required int newMs}) =>
        carrySpeakers(
          from: [old(0, 0, oldMs, speaker: 7)],
          to: [fresh(0, 3000, 3000 + newMs)],
        );
    // One second is shared: half of the new line, then half of the old one.
    expect(carried(oldMs: 4000, newMs: 2000), {0: 7});
    expect(carried(oldMs: 4000, newMs: 2002), isEmpty);
    expect(
      carrySpeakers(
        from: [old(0, 0, 2000, speaker: 7)],
        to: [fresh(0, 1000, 9000)],
      ),
      {0: 7},
    );
    expect(
      carrySpeakers(
        from: [old(0, 0, 2000, speaker: 7)],
        to: [fresh(0, 1001, 9000)],
      ),
      isEmpty,
    );
  });

  test('a line across two of one person is theirs', () {
    // The new cut landed in the middle of both: just under half of it is in
    // each, and just under half of each is in it.
    expect(
      carrySpeakers(
        from: [
          old(0, 0, 4000, speaker: 7),
          old(1, 4080, 8080, speaker: 7),
        ],
        to: [fresh(0, 2040, 6040)],
      ),
      {0: 7},
    );
  });

  test('of two people it goes to the one with more of it altogether', () {
    // 0.9 s at each end of 7, around one second of 9.
    expect(
      carrySpeakers(
        from: [
          old(0, 0, 5900, speaker: 7),
          old(1, 6000, 7000, speaker: 9),
          old(2, 7100, 13000, speaker: 7),
        ],
        to: [fresh(0, 5000, 8000)],
      ),
      {0: 7},
    );
  });

  test('a sliver at each end is still too little', () {
    expect(
      carrySpeakers(
        from: [
          old(0, 0, 4000, speaker: 7),
          old(1, 4000, 8000),
          old(2, 8000, 12000, speaker: 7),
        ],
        to: [fresh(0, 3850, 8150)],
      ),
      isEmpty,
    );
  });

  test('nobody has a line that somebody else has more of', () {
    // 9 said all of a second in it. 7 has 1.4 s of it, which is not enough to
    // be given it, and reason enough not to give it to 9.
    expect(
      carrySpeakers(
        from: [
          old(0, 0, 6400, speaker: 7),
          old(1, 6500, 7500, speaker: 9),
        ],
        to: [fresh(0, 5000, 8500)],
      ),
      isEmpty,
    );
  });

  test('gaps neither give nor take a speaker', () {
    expect(
      carrySpeakers(
        from: [old(0, 0, 10000, speaker: 7)],
        to: [fresh(0, 0, 3000), fresh(1, 3000, 5000, gap: true)],
      ),
      {0: 7},
    );
  });

  test('nothing attributed before, nothing carried', () {
    expect(
      carrySpeakers(from: [old(0, 0, 2000)], to: [fresh(0, 0, 2000)]),
      isEmpty,
    );
  });

  test('a long transcript stays aligned all the way through', () {
    // The forward-only scan must not lose its place: every new segment sits
    // exactly over an old one of alternating speakers.
    final from = [
      for (var i = 0; i < 500; i++)
        old(i, i * 3000, i * 3000 + 2500, speaker: i.isEven ? 1 : 2),
    ];
    final to = [
      for (var i = 0; i < 500; i++) fresh(i, i * 3000, i * 3000 + 2500),
    ];
    final carried = carrySpeakers(from: from, to: to);
    expect(carried, hasLength(500));
    expect(carried[499], 2);
    expect(carried[498], 1);
  });
}
