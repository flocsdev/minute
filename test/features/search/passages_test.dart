import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/search/passages.dart';

/// Where passages are cut. The eval measures whether they are *good*; this
/// pins down that they are *well formed*: in order, overlapping by one
/// utterance, never across an interruption, never a copy of the one before.
void main() {
  var nextId = 100;

  TranscriptSegment seg(
    int idx,
    String text, {
    int seconds = 5,
    int? startSecond,
    bool gap = false,
    String? cleaned,
  }) {
    final start = Duration(seconds: startSecond ?? idx * seconds);
    return TranscriptSegment(
      id: nextId++,
      recordingId: 1,
      idx: idx,
      start: start,
      end: start + Duration(seconds: seconds),
      text: text,
      cleanedText: cleaned,
      confidence: null,
      isGap: gap,
      source: SegmentSource.offline,
    );
  }

  String words(int n) => List.filled(n, 'word').join(' ');

  const tuning = PassageTuning(
    targetChars: 100,
    maxChars: 160,
    maxDuration: Duration(seconds: 60),
    minTailChars: 30,
  );

  setUp(() => nextId = 100);

  test('a short recording is one passage', () {
    final passages = transcriptPassages(1, [
      seg(0, 'so we settled on the twenty third'),
      seg(1, 'for the compliance review'),
    ], tuning);

    expect(passages, hasLength(1));
    expect(
      passages.single.body,
      'so we settled on the twenty third for the compliance review',
    );
    expect(passages.single.fromSegmentId, 100);
    expect(passages.single.toSegmentId, 101);
  });

  test('consecutive passages overlap by exactly one utterance', () {
    final segments = [for (var i = 0; i < 12; i++) seg(i, words(8))];
    final passages = transcriptPassages(1, segments, tuning);

    expect(passages.length, greaterThan(2));
    for (var i = 1; i < passages.length; i++) {
      expect(
        passages[i].fromSegmentId,
        passages[i - 1].toSegmentId,
        reason: 'passage $i starts on the last utterance of ${i - 1}',
      );
    }
    expect(passages.last.toSegmentId, segments.last.id);
  });

  test('no passage is only the utterance it shares with the one before', () {
    // An utterance long enough that it and the overlap break the cap: the
    // window must start on it rather than on the overlap alone.
    final passages = transcriptPassages(1, [
      seg(0, words(12)),
      seg(1, words(12)),
      seg(2, words(30)),
      seg(3, words(12)),
    ], tuning);

    for (final p in passages) {
      final repeats = passages.where(
        (q) =>
            q.fromSegmentId == p.fromSegmentId &&
            q.toSegmentId == p.toSegmentId,
      );
      expect(repeats, hasLength(1));
    }
    expect(
      passages.any((p) => p.fromSegmentId == 102 && p.toSegmentId == 102),
      isTrue,
      reason: 'the long utterance stands alone rather than being split',
    );
  });

  test('an interruption is a hard boundary', () {
    final passages = transcriptPassages(1, [
      seg(0, 'before the phone call we were on the agenda'),
      seg(1, '', gap: true),
      seg(2, 'after it we came back to something else entirely'),
    ], tuning);

    expect(passages, hasLength(2));
    expect(passages.first.body, contains('before'));
    expect(passages.first.body, isNot(contains('after')));
    expect(passages.last.fromSegmentId, 102);
  });

  test('a short goodbye joins the passage before it', () {
    final passages = transcriptPassages(1, [
      for (var i = 0; i < 4; i++) seg(i, words(10)),
      seg(4, 'ok thanks bye'),
    ], tuning);

    expect(passages.last.toSegmentId, 104);
    expect(passages.last.body, endsWith('ok thanks bye'));
    expect(
      passages.where((p) => p.body == 'ok thanks bye'),
      isEmpty,
      reason: 'filler alone embeds close to everything and finds nothing',
    );
  });

  test('a slow speaker still gets cut by time', () {
    final passages = transcriptPassages(1, [
      for (var i = 0; i < 6; i++) seg(i, 'um', seconds: 20),
    ], tuning);

    for (final p in passages) {
      expect(p.end - p.start, lessThanOrEqualTo(const Duration(seconds: 60)));
    }
  });

  test('cleaned text is what is embedded, and blank segments are skipped', () {
    final passages = transcriptPassages(1, [
      seg(
        0,
        'um we cant ship before the ordit',
        cleaned: 'We cannot ship before the audit.',
      ),
      seg(1, '   '),
    ], tuning);

    expect(passages.single.body, 'We cannot ship before the audit.');
  });

  test('summaries are passages; cleanup notes are not', () {
    Note note(int id, NoteKind kind, String body) => Note(
      id: id,
      uuid: 'n$id',
      recordingId: 1,
      title: 'Platform sync',
      body: body,
      kind: kind,
      generatedBy: null,
      generatedAt: null,
      updatedAt: DateTime(2026),
    );

    final passages = passagesFor(
      recordingId: 1,
      segments: [seg(0, 'hello')],
      notes: [
        note(1, NoteKind.summary, 'The review closed on time.'),
        note(2, NoteKind.cleanup, 'Hello.'),
        note(3, NoteKind.actionItems, '  '),
      ],
    );

    expect([for (final p in passages) p.noteId], [null, 1]);
  });

  test('an empty transcript has no passages', () {
    expect(transcriptPassages(1, const [], tuning), isEmpty);
  });
}
