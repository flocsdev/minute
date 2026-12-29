import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/agent/archive_answerer.dart';
import 'package:minute/features/agent/tools/search_tool.dart';

import '../../../support/agent_eval/context_recall.dart';
import '../../../support/agent_eval/corpus.dart';
import '../../../support/agent_eval/haystack.dart';
import '../../../support/agent_eval/question_checks.dart';
import '../../../support/agent_eval/questions.dart';
import '../../../support/agent_eval/retrieval_questions.dart';
import '../../../support/agent_eval/semantic_corpus.dart';

/// The semantic eval's question set, checked against the archive it is about,
/// under the same rules `questions_test.dart` applies to the original forty.
void main() {
  late AppDatabase db;
  late SeededCorpus seeded;
  late GoldText text;

  setUpAll(() async {
    db = AppDatabase.memory();
    seeded = await seedCorpus(
      db,
      extra: semanticHaystack,
      extraSpeakers: evalSpeakers,
    );
    text = await GoldText.load(db, seeded);
  });

  tearDownAll(() => db.close());

  List<EvalQuestion> added(EvalGroup group) => [
    for (final q in moreRetrievalQuestions)
      if (EvalGroup.of(q) == group) q,
  ];

  test('has enough questions per group to tell two models apart', () {
    final counts = <EvalGroup, int>{};
    for (final q in semanticEvalQuestions) {
      if (EvalGroup.of(q) case final group?) {
        counts[group] = (counts[group] ?? 0) + 1;
      }
    }
    expect(counts, {
      EvalGroup.lexical: 20,
      EvalGroup.paraphrase: 30,
      EvalGroup.multiHop: 30,
      EvalGroup.crossLingual: 20,
      EvalGroup.sameLanguage: 20,
    });
  });

  test('asks every question once, under its own id', () {
    expect({
      for (final q in semanticEvalQuestions) q.id,
    }, hasLength(semanticEvalQuestions.length));
    expect({
      for (final q in semanticEvalQuestions) q.question,
    }, hasLength(semanticEvalQuestions.length));
  });

  test('labels gold that contains the answer', () {
    for (final q in [...multilingualQuestions, ...moreRetrievalQuestions]) {
      expect(q.gold, isNotEmpty, reason: '${q.id} needs gold');
      expect(q.requiredTerms, isNotEmpty, reason: '${q.id} needs an answer');
      expect(text.missingAnswer(q), isNull);
    }
  });

  test('a lexical question is found by its own words', () async {
    for (final q in added(EvalGroup.lexical)) {
      final hits = await db
          .searchSegments(buildFtsQuery(keywordQuery(q.question)), 8)
          .get();
      final gold = {for (final ref in q.gold) ref.resolve(seeded).id};
      expect(
        hits.any((h) => gold.contains(h.id)),
        isTrue,
        reason: '${q.id} "${q.question}" does not use the corpus\'s words',
      );
    }
  });

  test('every other single-fact question is worded differently from its '
      'gold', () async {
    // Deeper than the archive: the word must not be in the gold at all.
    const everything = 100000;

    // The check has to be able to fail, or passing it says nothing.
    for (final q in added(EvalGroup.lexical)) {
      expect(
        await wordSharedWithGold(db, seeded, q, limit: everything),
        isNotNull,
        reason: '${q.id} is lexical, so the check should find a shared word',
      );
    }

    for (final group in const [
      EvalGroup.paraphrase,
      EvalGroup.crossLingual,
      EvalGroup.sameLanguage,
    ]) {
      for (final q in added(group)) {
        expect(
          await wordSharedWithGold(
            db,
            seeded,
            q,
            limit: everything,
            ignore: {...functionWords, ..._foreignFunctionWords},
          ),
          isNull,
          reason: '${q.id} "${q.question}" shares this word with its gold',
        );
      }
    }
  });

  test('a multi-hop question has two or three gold passages in different '
      'recordings', () {
    for (final q in added(EvalGroup.multiHop)) {
      expect(q.gold.length, inInclusiveRange(2, 3), reason: q.id);
      expect(text.recordingsOf(q).length, greaterThan(1), reason: q.id);
    }
  });

  test('adds no recording the original questions would notice', () {
    // The three most recent recordings are in every prompt, and U4 says there
    // is nothing in June.
    for (final recording in moreMultilingual) {
      expect(recording.startedAt.isBefore(DateTime(2026, 6)), isTrue);
    }
  });
}

/// Spanish function words the check would otherwise take for content: "this"
/// and the "going to" of a plain future.
const Set<String> _foreignFunctionWords = {'esta', 'vamos'};
