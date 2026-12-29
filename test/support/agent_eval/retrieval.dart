/// Retrieval measured on its own, with no model anywhere near it.
///
/// This is the first of the harness's three metric families and the one that
/// runs in milliseconds in CI. It is also the **ceiling on everything
/// downstream**: if recall@10 is 0.6, no agent loop can exceed 0.6 answer
/// accuracy, and any effort spent on prompts before fixing that is wasted.
/// Retrieval first, assembled prompt second, generation last — in that order,
/// because most "the model hallucinated" reports are the model answering
/// faithfully from context that never contained the answer.
///
/// Two numbers matter, and the **gap between them is the point**:
///
/// * `recall@k` for the *first* query — single-shot RAG's ceiling, since RAG
///   issues one query and lives with it.
/// * cumulative recall across every query an agent actually issued — what the
///   loop realized by reformulating.
///
/// That gap is the value the loop adds at the retrieval layer, isolated from
/// its answer writing, and it is the sharpest evidence available for the
/// loop-versus-RAG decision.
library;

import 'package:minute/core/db/database.dart';
import 'package:minute/features/agent/archive_answerer.dart';
import 'package:minute/features/agent/tools/search_tool.dart';

import 'corpus.dart';
import 'questions.dart';

/// What one query retrieved, in gold terms.
class RetrievalOutcome {
  const RetrievalOutcome({
    required this.query,
    required this.retrieved,
    required this.hitGold,
    required this.rankOfFirstGold,
  });

  final String query;

  /// Every `(kind, id)` the query returned, in rank order.
  final List<({GoldKind kind, int id})> retrieved;

  /// The gold locations this query actually found.
  final Set<int> hitGold;

  /// 1-based rank of the first gold hit, or null when it found none. Reported
  /// because a gold passage at rank 9 is technically a hit and practically a
  /// miss — it may not survive the tool-result truncation budget.
  final int? rankOfFirstGold;

  bool get foundSomething => hitGold.isNotEmpty;
}

/// Runs one query the way the `search` tool would, and scores it against gold.
///
/// Uses the same three typed queries the tool uses rather than a
/// reimplementation, so this measures the retrieval that actually ships.
Future<RetrievalOutcome> measureQuery({
  required AppDatabase db,
  required SeededCorpus seeded,
  required EvalQuestion question,
  required String query,
  int k = 10,
}) async {
  final goldIds = <int>{
    for (final ref in question.gold) ref.resolve(seeded).id,
  };

  // Through the same builder the `search` tool uses, so this measures the
  // retrieval that ships rather than a reimplementation of it. In particular it
  // inherits the OR-joining — FTS5's implicit operator is AND, and measuring
  // against AND semantics is what surfaced that in the first place.
  final match = buildFtsQuery(query);

  final retrieved = <({GoldKind kind, int id})>[];
  for (final row in await db.searchSegments(match, k).get()) {
    retrieved.add((kind: GoldKind.segment, id: row.id));
  }
  for (final row in await db.searchNotes(match, k).get()) {
    retrieved.add((kind: GoldKind.note, id: row.id));
  }
  for (final row in await db.searchWiki(match, k).get()) {
    retrieved.add((kind: GoldKind.wiki, id: row.id));
  }

  final hits = <int>{};
  int? firstRank;
  for (final (index, item) in retrieved.indexed) {
    if (!goldIds.contains(item.id)) continue;
    hits.add(item.id);
    firstRank ??= index + 1;
  }

  return RetrievalOutcome(
    query: query,
    retrieved: retrieved,
    hitGold: hits,
    rankOfFirstGold: firstRank,
  );
}

/// Recall for one question across a sequence of queries.
///
/// [queries] is one entry for single-shot RAG and every `search`/`grep` the
/// agent issued for the loop — which is exactly what makes the two comparable.
class QuestionRecall {
  const QuestionRecall({
    required this.question,
    required this.outcomes,
    required this.goldCount,
  });

  final EvalQuestion question;
  final List<RetrievalOutcome> outcomes;
  final int goldCount;

  /// Every gold location any query found.
  Set<int> get cumulativeHits => {
    for (final outcome in outcomes) ...outcome.hitGold,
  };

  /// Whether *any* query found *any* gold. The binary that matters most: a
  /// question whose answer was never retrieved cannot be answered correctly
  /// except by luck or by prior knowledge, and both are worse than a miss.
  bool get foundAny => cumulativeHits.isNotEmpty;

  /// Fraction of gold locations found across all queries.
  double get recall => goldCount == 0 ? 1 : cumulativeHits.length / goldCount;

  /// Recall from the *first* query — single-shot RAG's ceiling.
  ///
  /// The first, deliberately, not the best. A single-shot retriever issues one
  /// query and lives with it; scoring it on the best query in hindsight would
  /// credit RAG with a reformulation it never got to make, and would report
  /// zero gain in exactly the case the loop exists for — a naive first query
  /// that misses and a second that lands.
  double get singleShotRecall {
    if (goldCount == 0) return 1;
    if (outcomes.isEmpty) return 0;
    return outcomes.first.hitGold.length / goldCount;
  }

  /// What persisting past the first query bought. Zero when the first was
  /// already enough, which is the honest answer for a lexical question.
  double get reformulationGain => recall - singleShotRecall;
}

/// Recall aggregated over a stratum.
class StratumRecall {
  const StratumRecall({required this.stratum, required this.questions});

  final Stratum stratum;
  final List<QuestionRecall> questions;

  int get answerable =>
      questions.where((q) => q.question.isAnswerable).length;

  /// Fraction of answerable questions where retrieval found any gold at all.
  double get hitRate {
    if (answerable == 0) return 1;
    final found = questions
        .where((q) => q.question.isAnswerable && q.foundAny)
        .length;
    return found / answerable;
  }

  double get meanRecall {
    final scored = questions.where((q) => q.question.isAnswerable).toList();
    if (scored.isEmpty) return 1;
    return scored.map((q) => q.recall).reduce((a, b) => a + b) / scored.length;
  }

  double get meanReformulationGain {
    final scored = questions.where((q) => q.question.isAnswerable).toList();
    if (scored.isEmpty) return 0;
    return scored.map((q) => q.reformulationGain).reduce((a, b) => a + b) /
        scored.length;
  }

  @override
  String toString() {
    // The unanswerable stratum has nothing to retrieve, so a recall figure for
    // it is vacuous rather than perfect. Printing "hit 100%" there would be a
    // table that reads well and means nothing — the exact failure this whole
    // harness exists to avoid.
    if (answerable == 0) {
      return '${stratum.name.padRight(13)} '
          'no gold by design — scored by abstention, not recall';
    }
    return '${stratum.name.padRight(13)} '
        'hit ${_pct(hitRate)}  recall ${_pct(meanRecall)}  '
        'gain ${_pct(meanReformulationGain)}  (n=$answerable)';
  }
}

/// The naive query a single-shot retriever would build from a question.
///
/// Deliberately dumb — strip punctuation and grammatical function words, keep
/// the rest. Anything cleverer would be a query rewriter, which is a *model*,
/// and this measurement exists precisely to establish what retrieval does
/// without one.
String naiveQuery(String question) => keywordQuery(question);

/// Measures single-shot retrieval across the whole question set.
///
/// This is the ceiling row of every results table: no arm can answer a question
/// whose answer was never retrieved.
Future<List<StratumRecall>> measureSingleShotRecall({
  required AppDatabase db,
  required SeededCorpus seeded,
  int k = 10,
}) async {
  final byStratum = <Stratum, List<QuestionRecall>>{
    for (final stratum in Stratum.values) stratum: [],
  };

  for (final question in evalQuestions) {
    final outcome = await measureQuery(
      db: db,
      seeded: seeded,
      question: question,
      query: naiveQuery(question.question),
      k: k,
    );
    byStratum[question.stratum]!.add(
      QuestionRecall(
        question: question,
        outcomes: [outcome],
        goldCount: question.gold.length,
      ),
    );
  }

  return [
    for (final stratum in Stratum.values)
      StratumRecall(stratum: stratum, questions: byStratum[stratum]!),
  ];
}

String _pct(double value) => '${(value * 100).toStringAsFixed(0)}%'.padLeft(4);
