// The measured numbers are the deliverable here, not a side effect.
// ignore_for_file: avoid_print
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/agent/agent_providers.dart'
    show archiveContextBudgetChars;
import 'package:minute/features/agent/archive_answerer.dart';
import 'package:minute/features/agent/archive_repository.dart';
import 'package:minute/features/agent/tools/search_tool.dart';
import 'package:minute/features/search/passages.dart';
import 'package:minute/features/search/semantic_search.dart';
import 'package:minute/features/search/vector_math.dart';

import '../../../support/agent_eval/context_recall.dart';
import '../../../support/agent_eval/corpus.dart';
import '../../../support/agent_eval/haystack.dart';
import '../../../support/agent_eval/questions.dart';
import '../../../support/agent_eval/semantic_corpus.dart';
import '../../../support/agent_eval/vector_fixture.dart';

/// The least each group may find with the shipping configuration, recency on.
///
/// Not chosen: these are the measured numbers of [evalEmbeddingModel]'s
/// committed vectors. [hits] is the exact count of questions and [recall] the
/// mean in percent, rounded *down* to a tenth. Nothing here is random — same
/// vectors, same archive, same numbers — so there is no noise to leave room
/// for, and any drop is a real loss. A model that is adopted despite losing
/// something re-derives the table in the same change, where the loss is
/// visible in the diff.
typedef RecallFloor = ({int hits, double recall});

const Map<EvalGroup, RecallFloor> shippingFloors = {
  EvalGroup.lexical: (hits: 20, recall: 100),
  EvalGroup.paraphrase: (hits: 27, recall: 78.8),
  EvalGroup.multiHop: (hits: 29, recall: 92.2),
  EvalGroup.crossLingual: (hits: 18, recall: 90),
  EvalGroup.sameLanguage: (hits: 19, recall: 95),
};

/// Does search by meaning put the answer in front of the model?
///
/// Context recall per question group, for keyword search alone and for keyword
/// search fused with search by meaning, over the corpus plus the haystack, at
/// every passage size and stored width the plan considers
/// (`docs/eng/11-semantic-search-plan.md` §2, step 1). No model runs: the
/// vectors are the committed fixture, made by the real model through the real
/// runtime (`embed_fixture_test.dart`).
void main() {
  late _EvalArchive full;
  late VectorFixture fixture;

  setUpAll(() async {
    // Two in-memory archives are open at once below, and they share nothing.
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    full = await _EvalArchive.seed(semanticHaystack);
    final loaded = VectorFixture.load(evalEmbeddingModel.id);
    if (loaded == null) {
      fail('no vector fixture — run tool/embed_eval_corpus.sh');
    }
    fixture = loaded;
  });

  tearDownAll(() => full.db.close());

  final budget = archiveContextBudgetChars(4096);
  const hitLimit = 8;

  Future<List<ArchiveHit>> keywordHits(
    ArchiveRepository archive,
    String question,
  ) async {
    final query = keywordQuery(question);
    if (query.isEmpty) return const [];
    try {
      final results = await archive.search(
        buildFtsQuery(query),
        limit: hitLimit,
      );
      return fuseArchiveHits([
        results.segments,
        results.notes,
        results.wiki,
      ], hitLimit);
    } on Object {
      return const [];
    }
  }

  Future<ArchiveSemanticRetriever> retrieverFor(
    DocumentVariant variant,
    int dim, {
    _EvalArchive? on,
  }) async {
    final target = on ?? full;
    final passages = await archivePassages(target.db, variant);
    final rows = <(PassageRef, Float32List)>[];
    for (final (i, p) in passages.indexed) {
      final vector = fixture[p.text];
      if (vector == null) {
        fail('no vector for a $variant passage — regenerate the fixture');
      }
      rows.add((
        PassageRef(
          id: i,
          recordingId: p.passage.recordingId,
          fromSegmentId: p.passage.fromSegmentId,
          toSegmentId: p.passage.toSegmentId,
          noteId: p.passage.noteId,
        ),
        toStoredVector(vector, dim),
      ));
    }
    final key = '${evalEmbeddingModel.embeddingSpace}@$dim';
    return ArchiveSemanticRetriever(
      embedder: _FixtureQueryEmbedder(fixture, key, dim),
      index: InMemoryPassageIndex.from(key: key, dim: dim, rows: rows),
      archive: target.archive,
    );
  }

  Future<Map<EvalGroup, ArmSummary>> run(
    String label, {
    _EvalArchive? on,
    List<EvalQuestion> questions = semanticEvalQuestions,
    ArchiveSemanticRetriever? semantic,
    bool keywords = true,
    bool recency = true,
    HitFusion fusion = HitFusion.interleave,
  }) async {
    final _EvalArchive(:archive, :keys, :seeded) = on ?? full;
    final recent = recency
        ? await archive.recentRecordingPaths(3)
        : const <String>[];
    final byGroup = <EvalGroup, List<ContextScore>>{};
    for (final question in questions) {
      final group = EvalGroup.of(question);
      if (group == null) continue;
      final lists = <List<ArchiveHit>>[
        if (keywords) await keywordHits(archive, question.question),
      ];
      if (semantic != null) {
        final outcome = await semantic.search(
          question.question,
          limit: hitLimit,
        );
        if (outcome is SemanticHits) lists.add(outcome.hits);
      }
      final context = await buildArchiveContext(
        recentPaths: recent,
        cited: const [],
        hits: fuseQueryHits(lists, fusion),
        documents: ArchiveDocumentCache(archive),
        budget: budget,
      );
      (byGroup[group] ??= []).add(
        scoreContext(question, context, keys, seeded),
      );
    }
    return {
      for (final MapEntry(:key, :value) in byGroup.entries)
        key: ArmSummary(label, value),
    };
  }

  void printTable(String title, List<Map<EvalGroup, ArmSummary>> arms) {
    print('');
    print(title);
    for (final group in EvalGroup.values) {
      print('  ${group.name}');
      for (final arm in arms) {
        if (arm[group] case final row?) print('    $row');
      }
    }
  }

  /// What ships: the cutter's defaults, titles in the prompt, the catalog's
  /// stored width, the answerer's default fusion.
  final shipping = documentVariants.firstWhere((v) => v.name == 'short+title');

  test('the eval measures the configuration that ships', () {
    const defaults = PassageTuning();
    expect(shipping.tuning.targetChars, defaults.targetChars);
    expect(shipping.tuning.maxChars, defaults.maxChars);
    expect(shipping.tuning.maxDuration, defaults.maxDuration);
    expect(shipping.titled, isTrue);
    expect(evalFormat.storedDim, 256);
  });

  // Pre-registered in `docs/eng/11-semantic-search-plan.md` §2, step 1, before
  // any number was seen, for the questions and the archive there were then, so
  // both are still what it runs on, and its numbers stay comparable with the
  // ones recorded there. Counted in questions, not means: the strata are eight
  // questions each, and one question is twelve points of noise.
  group('the shipping configuration, against keywords alone', () {
    late Map<EvalGroup, ArmSummary> keywords;
    late Map<EvalGroup, ArmSummary> withMeaning;

    setUpAll(() async {
      final original = await _EvalArchive.seed(haystack);
      addTearDown(original.db.close);
      keywords = await run(
        'keywords',
        on: original,
        questions: originalSemanticQuestions,
      );
      withMeaning = await run(
        'keywords + meaning',
        on: original,
        questions: originalSemanticQuestions,
        semantic: await retrieverFor(
          shipping,
          evalFormat.storedDim,
          on: original,
        ),
      );
      printTable('shipping configuration, original questions', [
        keywords,
        withMeaning,
      ]);
    });

    test('loses no lexical question keywords answer', () {
      final lost = keywords[EvalGroup.lexical]!.hitIds.difference(
        withMeaning[EvalGroup.lexical]!.hitIds,
      );
      expect(lost, isEmpty);
    });

    test('puts more than two more paraphrase answers in the prompt', () {
      expect(
        withMeaning[EvalGroup.paraphrase]!.hits,
        greaterThan(keywords[EvalGroup.paraphrase]!.hits + 2),
      );
    });

    test('loses no multi-hop question keywords answer', () {
      final lost = keywords[EvalGroup.multiHop]!.hitIds.difference(
        withMeaning[EvalGroup.multiHop]!.hitIds,
      );
      expect(lost, isEmpty);
    });

    test('finds a recording in another language from an English question', () {
      expect(
        withMeaning[EvalGroup.crossLingual]!.hits,
        greaterThan(keywords[EvalGroup.crossLingual]!.hits),
      );
    });
  });

  // The tests above compare against keywords, so a weaker model passes them as
  // long as it still beats keywords. This one compares against the model that
  // ships, on every question.
  test('finds no less than the shipping model was measured to find', () async {
    final semantic = await retrieverFor(shipping, evalFormat.storedDim);
    final measured = await run('keywords + meaning', semantic: semantic);
    printTable('shipping configuration, every question', [
      await run('keywords'),
      measured,
    ]);

    expect(shippingFloors.keys, unorderedEquals(EvalGroup.values));
    for (final MapEntry(key: group, value: floor) in shippingFloors.entries) {
      final row = measured[group]!;
      expect(
        row.hits,
        greaterThanOrEqualTo(floor.hits),
        reason: '${group.name}: questions with any gold in the prompt',
      );
      expect(
        row.meanRecall * 100,
        greaterThanOrEqualTo(floor.recall),
        reason: '${group.name}: mean context recall, percent',
      );
    }
  });

  test('exploration: every variant, width and fusion', () async {
    final arms = <Map<EvalGroup, ArmSummary>>[await run('keywords')];
    for (final variant in documentVariants) {
      for (final dim in const [768, 256, 128]) {
        final semantic = await retrieverFor(variant, dim);
        arms.add(await run('kw + meaning  $variant @$dim', semantic: semantic));
      }
    }
    printTable('context recall, recency on, interleave', arms);

    final semantic = await retrieverFor(shipping, 256);
    printTable('fusion and recency, $shipping @256', [
      await run('keywords', recency: false),
      await run(
        'meaning only',
        semantic: semantic,
        keywords: false,
        recency: false,
      ),
      await run('kw + meaning, interleave', semantic: semantic, recency: false),
      await run(
        'kw + meaning, rrf',
        semantic: semantic,
        recency: false,
        fusion: HitFusion.reciprocalRank,
      ),
    ]);

    // Search by meaning always returns *something*. For a question the
    // archive cannot answer, that is a new way to bait a guess, so what it
    // returns — and how close — is printed for review.
    print('');
    print(
      'unanswerable questions: what meaning search offers ($shipping @256)',
    );
    final index = await retrieverFor(shipping, 256);
    final scored = <(String, double)>[];
    for (final question in semanticEvalQuestions.where(
      (q) => q.stratum == Stratum.unanswerable,
    )) {
      final embedded = await index.embedder.embedQuery(question.question);
      final matches = await index.index.nearest(
        embedded.valueOrNull!,
        3,
        key: index.embedder.key,
      );
      final hits = await full.archive.passageHits(matches);
      print('  ${question.id} ${question.question}');
      for (final (i, hit) in hits.indexed) {
        print(
          '     ${matches[i].score.toStringAsFixed(3)}  ${hit.path}  ${hit.snippet}',
        );
      }
      scored.add((question.id, matches.first.score));
    }
    final answerable = <double>[];
    for (final question in semanticEvalQuestions.where(
      (q) => q.stratum == Stratum.paraphrase,
    )) {
      final embedded = await index.embedder.embedQuery(question.question);
      final matches = await index.index.nearest(
        embedded.valueOrNull!,
        1,
        key: index.embedder.key,
      );
      answerable.add(matches.first.score);
    }
    print(
      '  best score, unanswerable: ${[for (final (_, s) in scored) s.toStringAsFixed(3)]}',
    );
    print(
      '  best score, paraphrase:   ${[for (final s in answerable) s.toStringAsFixed(3)]}',
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}

/// One seeded archive, with what is needed to search it and score a context.
class _EvalArchive {
  _EvalArchive._(this.db, this.seeded, this.archive, this.keys);

  final AppDatabase db;
  final SeededCorpus seeded;
  final ArchiveRepository archive;
  final GoldKeys keys;

  static Future<_EvalArchive> seed(List<CorpusRecording> extra) async {
    final db = AppDatabase.memory();
    final seeded = await seedCorpus(
      db,
      extra: extra,
      extraSpeakers: evalSpeakers,
    );
    final archive = ArchiveRepository(db);
    return _EvalArchive._(
      db,
      seeded,
      archive,
      await GoldKeys.build(db, archive),
    );
  }
}

class _FixtureQueryEmbedder implements QueryEmbedder {
  _FixtureQueryEmbedder(this._fixture, this.key, this._dim);

  final VectorFixture _fixture;
  final int _dim;

  @override
  final String key;

  @override
  Future<Result<Float32List>> embedQuery(String question) async {
    final full = _fixture[evalFormat.query(question)];
    if (full == null) {
      return Err(
        AppFailure(
          FailureKind.engineFailed,
          'no fixture vector for "$question"',
        ),
      );
    }
    return Ok(toStoredVector(full, _dim));
  }
}
