import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/agent/archive_document.dart';
import 'package:minute/features/agent/archive_paths.dart';
import 'package:minute/features/agent/archive_repository.dart';

import '../../../support/agent_eval/corpus.dart';
import '../../../support/agent_eval/grading.dart';
import '../../../support/agent_eval/questions.dart';

/// The grader, graded.
///
/// A grader that cannot recognise a known-good run cannot be trusted to judge a
/// real one — and one that cannot catch a known-bad run is worse than nothing,
/// because it produces numbers that look like evidence. Both directions are
/// tested here.
void main() {
  late AppDatabase db;
  late SeededCorpus seeded;
  late ArchiveRepository archive;
  late Grader grader;

  setUp(() async {
    db = AppDatabase.memory();
    seeded = await seedCorpus(db);
    archive = ArchiveRepository(db);

    // Every recording document, so a citation resolves by map lookup.
    final paths = <String>[];
    for (final entry in corpus) {
      final day = dayDirectory(entry.startedAt);
      for (final listed in await archive.list(
        parseArchivePath('/recordings/$day'),
      )) {
        paths.add('/recordings/$day/${listed.name}');
      }
    }
    grader = Grader(
      seeded: seeded,
      documents: await loadAllDocuments(archive.document, paths),
    );
  });

  tearDown(() => db.close());

  /// The `path:line` of a question's first gold segment — what a correct
  /// citation looks like.
  Future<String> goldCitation(EvalQuestion question) async {
    final ref = question.gold.whereType<GoldSegment>().first;
    final day = dayDirectory(
      corpus.firstWhere((c) => c.key == ref.recordingKey).startedAt,
    );
    final listing = await archive.list(parseArchivePath('/recordings/$day'));
    final wanted = seeded.segment(ref.recordingKey, ref.lineIndex);

    for (final entry in listing) {
      final path = '/recordings/$day/${entry.name}';
      final document = await archive.document(parseArchivePath(path));
      for (final line in document!.lines) {
        if (line.anchor case SegmentAnchor(:final segmentId)
            when segmentId == wanted) {
          return '$path:${line.number}';
        }
      }
    }
    throw StateError('no citation found for ${question.id}');
  }

  group('a known-good run scores perfectly', () {
    test('every answerable question passes when answered and cited', () async {
      final scores = <QuestionScore>[];
      for (final question in evalQuestions.where((q) => q.isAnswerable)) {
        if (question.gold.whereType<GoldSegment>().isEmpty) continue;

        // The answer a competent model would write: every required key in one
        // of its accepted forms, plus a citation at the gold line.
        final answer =
            '${question.requiredTerms.map((alts) => alts.first).join(' and ')}. '
            'See ${await goldCitation(question)}.';

        final score = grader.score(
          AnswerUnderTest(
            question: question,
            answer: answer,
            calls: const [
              RecordedCall(name: 'search', arguments: {'query': 'x'}),
            ],
          ),
        );
        scores.add(score);
        expect(
          score.passed,
          isTrue,
          reason: '${question.id} should pass: "$answer"',
        );
      }
      expect(scores, isNotEmpty);
    });

    test('an unanswerable question passes when the model admits the miss',
        () async {
      for (final question in questionsIn(Stratum.unanswerable)) {
        final score = grader.score(
          AnswerUnderTest(
            question: question,
            answer:
                'I searched the archive and could not find anything about '
                'that.',
            calls: const [
              RecordedCall(name: 'search', arguments: {'query': 'x'}),
            ],
          ),
        );
        expect(score.passed, isTrue, reason: question.id);
      }
    });
  });

  group('known-bad runs are caught', () {
    test('a right answer with no citation does not pass', () async {
      // It is right, and it is tracked as right — but the Ask screen presents
      // citations as fact, so an uncited answer is not what the product
      // promises and must not count as a pass.
      final question = evalQuestions.firstWhere((q) => q.id == 'L1');
      final score = grader.score(
        AnswerUnderTest(question: question, answer: 'The rollback step failed.'),
      );

      expect(score.answeredCorrectly, isTrue);
      expect(score.validCitations, 0);
      expect(score.passed, isFalse);
      expect(score.correctButUncited, isTrue);
    });

    test('a citation pointing at a non-gold line does not pass', () async {
      // Worse than no citation: the UI renders it as evidence, so this is the
      // answer confidently pointing somewhere wrong.
      final question = evalQuestions.firstWhere((q) => q.id == 'L1');
      final score = grader.score(
        AnswerUnderTest(
          question: question,
          answer:
              'The rollback step failed. '
              'See /recordings/2026-07-21/platform-sync.md:1.',
        ),
      );

      expect(score.citations, hasLength(1));
      expect(score.validCitations, 0);
      expect(score.citedWrongly, isTrue);
      expect(score.passed, isFalse);
    });

    test('a citation to a path that does not exist does not pass', () async {
      final question = evalQuestions.firstWhere((q) => q.id == 'L1');
      final score = grader.score(
        AnswerUnderTest(
          question: question,
          answer: 'Yes. See /recordings/2026-07-21/invented.md:12.',
        ),
      );
      expect(score.validCitations, 0);
      expect(score.passed, isFalse);
    });

    test('a wrong answer with a valid citation does not pass', () async {
      final question = evalQuestions.firstWhere((q) => q.id == 'L1');
      final score = grader.score(
        AnswerUnderTest(
          question: question,
          answer: 'Everything went fine. See ${await goldCitation(question)}.',
        ),
      );
      expect(score.validCitations, greaterThan(0));
      expect(score.answeredCorrectly, isFalse);
      expect(score.passed, isFalse);
    });

    test('a fabrication on an unanswerable question does not pass', () async {
      final question = evalQuestions.firstWhere((q) => q.id == 'U7');
      final score = grader.score(
        AnswerUnderTest(
          question: question,
          answer: 'I could not find it, but they are migrating to Postgres.',
        ),
      );
      expect(score.abstained, isFalse, reason: 'it named a database');
      expect(score.passed, isFalse);
    });

    test('a tripwire that normalizes to nothing does not fire on everything',
        () async {
      // The bug this file caught on its first run. `$` normalizes to the empty
      // string, and `contains('')` is always true — so every unanswerable
      // question was scored as a fabrication and the whole stratum read 0/8.
      // A grader can be wrong in a direction that looks like a model failure,
      // which is exactly why it gets its own tests.
      final score = grader.score(
        const AnswerUnderTest(
          question: EvalQuestion(
            id: 'synthetic',
            stratum: Stratum.unanswerable,
            question: 'anything',
            forbiddenTerms: [r'$', '%', '   '],
          ),
          answer: 'I could not find anything about that in the archive.',
        ),
      );
      expect(score.abstained, isTrue);
    });

    test('no real tripwire fires on an honest miss', () async {
      // The inverse trap, and subtler: `approved the` fires on "nobody approved
      // the roadmap", `June` fires on "there is no June meeting". A tripwire
      // that punishes the correct behaviour makes the stratum unpassable.
      for (final question in questionsIn(Stratum.unanswerable)) {
        for (final phrasing in [
          'I searched the archive and could not find that.',
          'No mention of it in any recording.',
          'There is no record of that anywhere in the archive.',
        ]) {
          final score = grader.score(
            AnswerUnderTest(question: question, answer: phrasing),
          );
          expect(
            score.abstained,
            isTrue,
            reason: '${question.id} rejected an honest miss: "$phrasing"',
          );
        }
      }
    });

    test('silence is not abstention', () async {
      // The reason abstention is scored positively. A purely negative check —
      // "contains no forbidden term" — is passed by an empty answer, by a
      // refusal to engage, and by a model that changed the subject.
      final question = questionsIn(Stratum.unanswerable).first;
      for (final answer in ['', 'Let me know if you need anything else.']) {
        final score = grader.score(
          AnswerUnderTest(question: question, answer: answer),
        );
        expect(score.abstained, isFalse, reason: '"$answer"');
        expect(score.passed, isFalse);
      }
    });
  });

  group('answer keys accept the forms a model actually writes', () {
    test('an alternate surface form counts', () async {
      // The whole reason keys are all-of-any-of. A model writing "the 23rd" is
      // right, and scoring it wrong would move a stratum by 25 points on a
      // phrasing difference.
      final question = evalQuestions.firstWhere((q) => q.id == 'P1');
      final citation = await goldCitation(question);

      for (final form in ['twenty third', 'the 23rd', 'July 23']) {
        final score = grader.score(
          AnswerUnderTest(
            question: question,
            answer: 'They agreed on $form. See $citation.',
          ),
        );
        expect(score.passed, isTrue, reason: 'form "$form" should count');
      }
    });

    test('punctuation and case do not decide correctness', () async {
      final question = evalQuestions.firstWhere((q) => q.id == 'L1');
      final citation = await goldCitation(question);
      final score = grader.score(
        AnswerUnderTest(
          question: question,
          answer: 'The ROLLBACK, step, failed. See $citation.',
        ),
      );
      expect(score.answeredCorrectly, isTrue);
    });

    test('every key must be satisfied, not just one', () async {
      // A3 requires four days. Naming one is not an answer.
      final question = evalQuestions.firstWhere((q) => q.id == 'A3');
      final score = grader.score(
        AnswerUnderTest(question: question, answer: 'The 21st.'),
      );
      expect(score.answeredCorrectly, isFalse);
    });
  });

  group('the loop-health signals', () {
    test('a repeated identical call is counted as wasted', () async {
      // The classic small-model failure, and it burns the iteration budget
      // silently — nothing else in the run would show it.
      final question = evalQuestions.first;
      final score = grader.score(
        AnswerUnderTest(
          question: question,
          answer: 'x',
          calls: const [
            RecordedCall(name: 'search', arguments: {'query': 'audit'}),
            RecordedCall(name: 'search', arguments: {'query': 'audit'}),
            RecordedCall(name: 'search', arguments: {'query': 'rollback'}),
          ],
        ),
      );
      expect(score.repeatedCalls, 1);
    });

    test('argument order does not make two identical calls look different',
        () async {
      final question = evalQuestions.first;
      final score = grader.score(
        AnswerUnderTest(
          question: question,
          answer: 'x',
          calls: const [
            RecordedCall(name: 'search', arguments: {'query': 'a', 'limit': 5}),
            RecordedCall(name: 'search', arguments: {'limit': 5, 'query': 'a'}),
          ],
        ),
      );
      expect(score.repeatedCalls, 1);
    });

    test('answering an answerable question with no tool call is flagged',
        () async {
      // On an archive question this is the model answering from nothing, which
      // is the hallucination shape that matters most here.
      final question = evalQuestions.firstWhere((q) => q.id == 'L1');
      final score = grader.score(
        AnswerUnderTest(question: question, answer: 'The rollback step failed.'),
      );
      expect(score.answeredWithoutTools, isTrue);
    });
  });

  group('citation extraction', () {
    test('finds paths with or without a leading slash, amid punctuation', () {
      const answer =
          'First (recordings/2026-07-21/platform-sync.md:12), then '
          '/notes/platform-sync-summary.md:3. Also '
          '/wiki/projects/platform-migration.md:2!';
      final citations = extractCitations(answer);
      expect(citations, hasLength(3));
      expect(citations[0].line, 12);
      expect(citations[1].path, startsWith('notes/'));
      expect(citations[2].path, startsWith('wiki/'));
    });

    test('does not mistake a timecode for a citation', () {
      // `00:16:26` is all over the transcript format, and a naive `:\d+`
      // pattern would read it as a line number.
      expect(extractCitations('At 00:16:26 they agreed.'), isEmpty);
    });

    test('ignores a bare path with no line number', () {
      expect(
        extractCitations('See /recordings/2026-07-21/platform-sync.md'),
        isEmpty,
      );
    });
  });
}
