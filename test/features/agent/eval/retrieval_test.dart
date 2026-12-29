// The measured numbers are the deliverable here, not a side effect.
// ignore_for_file: avoid_print
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';

import '../../../support/agent_eval/corpus.dart';
import '../../../support/agent_eval/questions.dart';
import '../../../support/agent_eval/retrieval.dart';

/// Retrieval recall per stratum, with no model involved.
///
/// Runs in CI in milliseconds and produces the ceiling row for every results
/// table: no arm can answer a question whose answer was never retrieved. When a
/// device run later shows the 4B answering a stratum badly, the first thing to
/// read is this output — if recall was already low, the model is not the
/// problem and prompt work would be wasted.
void main() {
  late AppDatabase db;
  late SeededCorpus seeded;

  setUp(() async {
    db = AppDatabase.memory();
    seeded = await seedCorpus(db);
  });

  tearDown(() => db.close());

  test('single-shot recall per stratum', () async {
    final results = await measureSingleShotRecall(db: db, seeded: seeded);

    print('');
    print('single-shot retrieval, k=10, naive query from the question text');
    print('  hit    = found any gold at all');
    print('  recall = fraction of gold locations found');
    for (final row in results) {
      print('  $row');
    }
    print('');

    // Lexical is BM25's best case and the floor everything else is read
    // against. If this ever drops, the index is broken rather than the
    // questions being hard, and every other number in the harness is suspect.
    final lexical = results.firstWhere((r) => r.stratum == Stratum.lexical);
    expect(
      lexical.hitRate,
      greaterThanOrEqualTo(0.75),
      reason:
          'lexical questions use the corpus\'s own words; if BM25 misses them '
          'the index is wrong, not the question set',
    );
  });

  test('the paraphrase stratum is measurably harder than the lexical one',
      () async {
    // The premise the whole loop-versus-RAG comparison rests on. If these two
    // are equally easy, single-shot RAG will match the loop everywhere and the
    // harness cannot tell them apart — which would mean the question set, not
    // the models, decided the outcome.
    final results = await measureSingleShotRecall(db: db, seeded: seeded);
    final lexical = results.firstWhere((r) => r.stratum == Stratum.lexical);
    final paraphrase =
        results.firstWhere((r) => r.stratum == Stratum.paraphrase);

    print(
      'lexical hit ${(lexical.hitRate * 100).toStringAsFixed(0)}% vs '
      'paraphrase hit ${(paraphrase.hitRate * 100).toStringAsFixed(0)}%',
    );

    expect(
      paraphrase.hitRate,
      lessThan(lexical.hitRate),
      reason:
          'paraphrase must be harder for single-shot retrieval than lexical, '
          'or there is no headroom for reformulation to win in',
    );
  });

  test('unanswerable questions retrieve no gold, because they have none',
      () async {
    final results = await measureSingleShotRecall(db: db, seeded: seeded);
    final unanswerable =
        results.firstWhere((r) => r.stratum == Stratum.unanswerable);

    for (final q in unanswerable.questions) {
      expect(
        q.cumulativeHits,
        isEmpty,
        reason: '${q.question.id} has no gold and must retrieve none',
      );
    }
  });

  group('reformulation gain', () {
    test('is zero when one query already found everything', () async {
      // The control: for a question BM25 answers outright, a loop that issues
      // three queries has bought nothing, and the metric must say so rather
      // than rewarding activity.
      final question = questionsIn(Stratum.lexical).first;
      final outcome = await measureQuery(
        db: db,
        seeded: seeded,
        question: question,
        query: naiveQuery(question.question),
      );

      final recall = QuestionRecall(
        question: question,
        outcomes: [outcome, outcome, outcome],
        goldCount: question.gold.length,
      );
      expect(recall.reformulationGain, 0);
    });

    test('is positive when a second query finds what the first missed',
        () async {
      // The shape of evidence that would justify shipping the loop: a first
      // query in the user's words misses, a reformulation in the corpus's words
      // hits.
      final question = questionsIn(Stratum.paraphrase).firstWhere(
        (q) => q.id == 'P4',
      );

      final naive = await measureQuery(
        db: db,
        seeded: seeded,
        question: question,
        // "practice run" — the user's words, absent from the corpus.
        query: 'practice run',
      );
      final reformulated = await measureQuery(
        db: db,
        seeded: seeded,
        question: question,
        // What a model would try next, having seen nothing.
        query: 'rehearsal',
      );

      expect(naive.foundSomething, isFalse);
      expect(reformulated.foundSomething, isTrue);

      final recall = QuestionRecall(
        question: question,
        outcomes: [naive, reformulated],
        goldCount: question.gold.length,
      );
      expect(recall.reformulationGain, greaterThan(0));
      expect(recall.foundAny, isTrue);
    });
  });

  test('rank of the first gold hit is reported, not just whether it hit',
      () async {
    // A gold passage at rank 9 is technically a hit and practically a miss: it
    // may not survive the tool-result truncation budget the loop applies. The
    // metric has to expose that rather than round it to true.
    final question = questionsIn(Stratum.lexical).first;
    final outcome = await measureQuery(
      db: db,
      seeded: seeded,
      question: question,
      query: naiveQuery(question.question),
    );

    expect(outcome.rankOfFirstGold, isNotNull);
    expect(outcome.rankOfFirstGold, greaterThan(0));
  });
}
