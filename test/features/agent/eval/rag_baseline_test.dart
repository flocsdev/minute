import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/agent/archive_repository.dart';

import '../../../support/agent_eval/corpus.dart';
import '../../../support/agent_eval/fake_provider.dart';
import '../../../support/agent_eval/grading.dart';
import '../../../support/agent_eval/questions.dart';
import '../../../support/agent_eval/rag_baseline.dart';

/// The baselines, checked for the properties that make the comparison fair.
///
/// A rigged baseline produces a result that says the loop is worth its
/// complexity when it is not — the single most expensive mistake this harness
/// could make, because the whole phase is built on that answer.
void main() {
  late AppDatabase db;
  late SeededCorpus seeded;
  late ArchiveRepository archive;
  late FakeLlmProvider provider;
  late RagBaseline rag;

  setUp(() async {
    db = AppDatabase.memory();
    seeded = await seedCorpus(db);
    archive = ArchiveRepository(db);
    provider = FakeLlmProvider();
    rag = RagBaseline(
      provider: provider,
      archive: archive,
      db: db,
      seeded: seeded,
    );
  });

  tearDown(() => db.close());

  group('the context is citable', () {
    test('excerpts carry path:line, so an answer can cite them', () async {
      // The fairness property that decides the comparison from the other
      // direction. Grading requires a citation; a context of bare prose would
      // make every RAG answer uncited and lose by construction.
      provider.script([const ScriptedTurn(text: 'ok')]);
      await rag.answer(
        evalQuestions.firstWhere((q) => q.id == 'L1'),
        variant: RagVariant.naive,
      );

      final userTurn = provider.calls.single.messages.single.text;
      expect(
        userTurn,
        matches(RegExp(r'recordings/\d{4}-\d{2}-\d{2}/\S+\.md:\d+: ')),
      );
    });

    test('a model that cites what it was given scores as cited', () async {
      // End to end: the context format and the grader's citation parser have to
      // agree, or every RAG answer is scored uncited for a formatting reason.
      final question = evalQuestions.firstWhere((q) => q.id == 'L1');
      provider.script([const ScriptedTurn(text: 'placeholder')]);
      await rag.answer(question, variant: RagVariant.naive);

      final context = provider.calls.single.messages.single.text;
      final citation = RegExp(r'(recordings/\S+\.md:\d+)')
          .firstMatch(context)!
          .group(1)!;

      expect(
        extractCitations('The rollback step failed. See $citation.'),
        hasLength(1),
      );
    });

    test('excerpts carry two lines of context either side, as grep does',
        () async {
      // Equal context is part of comparing retrieval strategies rather than
      // context budgets.
      provider.script([const ScriptedTurn(text: 'ok')]);
      await rag.answer(
        evalQuestions.firstWhere((q) => q.id == 'L1'),
        variant: RagVariant.naive,
      );

      final userTurn = provider.calls.single.messages.single.text;
      expect(userTurn, contains('--'));
    });

    test('an unanswerable question still gets plausible-looking excerpts',
        () async {
      // Not a bug, and worth pinning: "What is the budget for the platform
      // migration?" retrieves everything mentioning the migration. The model is
      // handed relevant-looking context that does not contain the answer, and
      // must still say it could not find it. This is precisely why abstention
      // is scored positively rather than by absence of a fabrication — the
      // temptation to answer is real, not hypothetical.
      provider.script([const ScriptedTurn(text: 'ok')]);
      await rag.answer(
        evalQuestions.firstWhere((q) => q.id == 'U1'),
        variant: RagVariant.naive,
      );

      // Only the excerpt block — the question is appended after it, and it
      // obviously contains the word "budget".
      final excerpts =
          provider.calls.single.messages.single.text.split('Question:').first;
      expect(excerpts, contains('migration'));
      expect(
        excerpts,
        isNot(contains('budget')),
        reason: 'the retrieved excerpts look relevant but hold no answer',
      );
    });

    test('a query matching nothing says so rather than sending an empty block',
        () async {
      provider.script([const ScriptedTurn(text: 'ok')]);
      await rag.answer(
        const EvalQuestion(
          id: 'synthetic',
          stratum: Stratum.lexical,
          question: 'zeppelin xylophone quokka',
          requiredTerms: [
            ['nothing'],
          ],
        ),
        variant: RagVariant.naive,
      );

      expect(
        provider.calls.single.messages.single.text,
        contains('(no matches)'),
      );
    });
  });

  group('both variants share the answer prompt', () {
    test('so what is compared is retrieval, not two different prompts',
        () async {
      final question = evalQuestions.firstWhere((q) => q.id == 'P4');

      provider.script([const ScriptedTurn(text: 'a')]);
      await rag.answer(question, variant: RagVariant.naive);
      final naiveSystem = provider.calls.last.system;

      provider
        ..calls.clear()
        ..script([
          const ScriptedTurn(text: 'rehearsal'),
          const ScriptedTurn(text: 'b'),
        ]);
      await rag.answer(question, variant: RagVariant.rewrite);
      final answerSystem = provider.calls.last.system;

      expect(answerSystem, naiveSystem);
      expect(answerSystem, ragAnswerPrompt);
      // And the rewrite call used a different prompt, as it must.
      expect(provider.calls.first.system, ragRewritePrompt);
    });

    test('neither variant is offered tools', () async {
      // A baseline with tools is not a baseline; it is a worse agent loop.
      provider.script([const ScriptedTurn(text: 'a')]);
      await rag.answer(evalQuestions.first, variant: RagVariant.naive);
      expect(provider.calls.single.tools, isEmpty);
    });
  });

  group('the rewrite variant', () {
    test('searches for what the model wrote, not the question', () async {
      final question = evalQuestions.firstWhere((q) => q.id == 'P4');

      provider.script([
        const ScriptedTurn(text: 'rehearsal rollback failed'),
        const ScriptedTurn(text: 'The rollback step failed twice.'),
      ]);
      final result = await rag.answer(question, variant: RagVariant.rewrite);

      expect(result.queries.single, 'rehearsal rollback failed');
    });

    test('recovers a paraphrase question the naive query misses', () async {
      // The whole reason this variant exists. P4 asks about a "practice run";
      // the corpus says "rehearsal". Naive retrieval finds nothing; a rewrite
      // that guesses the spoken word finds the answer — with no loop, no tool
      // calls, and one extra inference.
      final question = evalQuestions.firstWhere((q) => q.id == 'P4');

      provider.script([const ScriptedTurn(text: 'x')]);
      final naive = await rag.answer(question, variant: RagVariant.naive);
      expect(naive.retrieval.foundAny, isFalse);

      provider
        ..calls.clear()
        ..script([
          const ScriptedTurn(text: 'rehearsal rollback'),
          const ScriptedTurn(text: 'x'),
        ]);
      final rewritten = await rag.answer(question, variant: RagVariant.rewrite);

      expect(
        rewritten.retrieval.foundAny,
        isTrue,
        reason: 'the rewrite is the cheap fix for lexical mismatch, and if it '
            'works the loop has to beat it rather than beat the naive query',
      );
    });

    test('an empty rewrite falls back rather than searching for nothing',
        () async {
      // Otherwise a rewrite failure would be scored as a retrieval failure, and
      // the arm would look worse than the thing it is measuring.
      final question = evalQuestions.firstWhere((q) => q.id == 'L1');
      provider.script([
        const ScriptedTurn(),
        const ScriptedTurn(text: 'x'),
      ]);
      final result = await rag.answer(question, variant: RagVariant.rewrite);

      expect(result.queries.single, isNotEmpty);
      expect(result.retrieval.foundAny, isTrue);
    });
  });

  group('results carry what the comparison needs', () {
    test('retrieval is recorded alongside the answer', () async {
      // So a wrong answer is attributable: did retrieval miss, or did the model
      // fail to use what it was given? Those have opposite fixes.
      provider.script([const ScriptedTurn(text: 'The rollback step failed.')]);
      final result = await rag.answer(
        evalQuestions.firstWhere((q) => q.id == 'L1'),
        variant: RagVariant.naive,
      );

      expect(result.retrieval.foundAny, isTrue);
      expect(result.answer, 'The rollback step failed.');
      expect(result.timeToFirstToken, isNotNull);
    });

    test('deltas reassemble to exactly what was scripted', () async {
      // A consumer that drops or doubles a separator shows up here rather than
      // as a mangled answer in a device run.
      const answer = 'The rollback step failed twice on the schema swap.';
      provider.script([const ScriptedTurn(text: answer)]);
      final result = await rag.answer(
        evalQuestions.first,
        variant: RagVariant.naive,
      );
      expect(result.answer, answer);
    });
  });
}
