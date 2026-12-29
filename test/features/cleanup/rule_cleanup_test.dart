import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/cleanup/rule_cleanup.dart';
import 'package:minute/features/library/line_correction.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';

/// The model-free cleanup. Its whole value is being safe to run on every
/// segment unasked, so most of these pin down what it must *not* touch.
void main() {
  group('hesitations', () {
    test('are deleted, and the sentence keeps its capital', () {
      expect(
        ruleClean('Um, so the audit closes on Thursday.', const []),
        'So the audit closes on Thursday.',
      );
      expect(
        ruleClean('The uh rollback order is wrong', const []),
        'The rollback order is wrong',
      );
      expect(ruleClean('Hmmm. I think so.', const []), 'I think so.');
      expect(ruleClean('we erm decided', const []), 'we decided');
    });

    test('words that carry meaning are left alone', () {
      // "like", "you know", "sort of" sometimes mean something; deleting them
      // is a judgment, and judgments are the model's job.
      expect(ruleClean('I like the plan, you know', const []), isNull);
      // "mhm" and "mm-hmm" are a yes.
      expect(ruleClean('Mhm. Mm-hmm, agreed.', const []), isNull);
      // Words that merely contain the letters.
      expect(ruleClean('Umbrella humming uhuru', const []), isNull);
    });

    test('a segment that was only hesitation keeps its raw text', () {
      // Cleanup must never be able to blank a line of the record.
      expect(ruleClean('Um.', const []), isNull);
      expect(ruleClean('uh, uh', const []), isNull);
    });
  });

  group('doubled words', () {
    test('a stutter collapses', () {
      expect(
        ruleClean('the the vendor is is chasing it', const []),
        'the vendor is is chasing it',
        reason: '"is is" is left — it can be grammatical',
      );
      expect(ruleClean('we we agreed', const []), 'we agreed');
    });

    test('grammatical doubles are kept', () {
      expect(ruleClean('I knew that that was wrong', const []), isNull);
      expect(ruleClean('she had had enough', const []), isNull);
    });
  });

  group('corrections', () {
    test('a misheard form is replaced, whole words only', () {
      const hints = [Correction(wrong: 'dev rim', right: 'Devrim')];
      expect(ruleClean('ask dev rim about it', hints), 'ask Devrim about it');
      expect(ruleClean('the devrimming', hints), isNull);
    });

    test('a preferred spelling is restored in any case', () {
      const hints = [Correction(wrong: '', right: 'SenseVoice')];
      expect(ruleClean('sensevoice is fine', hints), 'SenseVoice is fine');
    });

    test('accented names match as words', () {
      const hints = [Correction(wrong: 'sahin', right: 'Şahin')];
      expect(ruleClean('Devrim Sahin said', hints), 'Devrim Şahin said');
    });
  });

  test('nothing to change is null, so nothing is written', () {
    expect(ruleClean('The audit closes on the 23rd.', const []), isNull);
  });

  group('RuleCleanup', () {
    late AppDatabase db;
    late RecordingRepository repo;

    setUp(() => db = AppDatabase.memory());
    tearDown(() => db.close());

    test('writes the cleaned text beside the raw text', () async {
      repo = DriftRecordingRepository(db);
      final rec = await repo.startRecording(
        uuid: 'r1',
        title: 'Platform sync',
        startedAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
        asrModelId: 'sensevoice-small-int8-2025-09-09',
        effectiveSampleRate: 16000,
      );
      const rows = [
        NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 2),
          text: 'Um, the audit closes Thursday.',
        ),
        NewSegment(
          idx: 1,
          start: Duration(seconds: 2),
          end: Duration(seconds: 4),
          text: 'Agreed.',
        ),
      ];
      await repo.appendSegments(rec.id, rows);

      await RuleCleanup(repo).apply(rec.id, rows);

      final segments = await repo.segmentsOf(rec.id);
      expect(segments[0].text, 'Um, the audit closes Thursday.');
      expect(segments[0].displayText, 'The audit closes Thursday.');
      expect(segments[1].cleanedText, isNull);
    });

    Future<Recording> recordingOf(List<NewSegment> rows) async {
      final rec = await repo.startRecording(
        uuid: 'r1',
        title: 'Platform sync',
        startedAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
        asrModelId: 'sensevoice-small-int8-2025-09-09',
        effectiveSampleRate: 16000,
      );
      await repo.appendSegments(rec.id, rows);
      return rec;
    }

    test('leaves a line a person corrected', () async {
      repo = DriftRecordingRepository(db);
      const rows = [
        NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 2),
          text: 'Um, the audit closes Thursday.',
        ),
      ];
      final rec = await recordingOf(rows);
      await repo.correctSegment(
        recordingId: rec.id,
        segmentId: (await repo.segmentsOf(rec.id)).single.id,
        text: 'Um, the audit closed Thursday.',
      );

      await RuleCleanup(repo).apply(rec.id, rows);

      expect(
        (await repo.segmentsOf(rec.id)).single.displayText,
        'Um, the audit closed Thursday.',
      );
    });

    test('makes a correction taught in one recording in the next', () async {
      repo = DriftRecordingRepository(db);
      final taught = replacedWords(
        'ask Dev Rim today',
        'ask Devrim today',
        heard: 'um ask dev rim today',
      );
      await repo.upsertCorrection(wrong: taught!.wrong, right: taught.right);
      const rows = [
        NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 2),
          text: 'So dev rim is confirming it.',
        ),
      ];
      final rec = await recordingOf(rows);

      await RuleCleanup(repo).apply(rec.id, rows);

      expect(
        (await repo.segmentsOf(rec.id)).single.displayText,
        'So Devrim is confirming it.',
      );
    });
  });
}
