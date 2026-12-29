import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/agent/archive_paths.dart';
import 'package:minute/features/agent/archive_repository.dart';

import '../../../support/agent_eval/corpus.dart';
import '../../../support/agent_eval/question_checks.dart';
import '../../../support/agent_eval/questions.dart';

/// The question set, checked against the corpus it claims to be about.
///
/// A question set is only as good as its labels, and a wrong label is silent:
/// a model that answers correctly gets marked wrong, or — worse — one that
/// hallucinates gets marked right. Everything below is a property that has to
/// hold for the harness's numbers to mean anything.
void main() {
  late AppDatabase db;
  late SeededCorpus seeded;
  late ArchiveRepository archive;

  setUp(() async {
    db = AppDatabase.memory();
    seeded = await seedCorpus(db);
    archive = ArchiveRepository(db);
  });

  tearDown(() => db.close());

  group('shape', () {
    test('forty questions, eight per stratum', () {
      expect(evalQuestions, hasLength(40));
      for (final stratum in Stratum.values) {
        expect(
          questionsIn(stratum),
          hasLength(8),
          reason: 'stratum $stratum should have eight questions',
        );
      }
    });

    test('ids are unique and stable-looking', () {
      final ids = [for (final q in evalQuestions) q.id];
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('every answerable question has gold and required terms', () {
      for (final q in evalQuestions.where((q) => q.isAnswerable)) {
        expect(q.requiredTerms, isNotEmpty, reason: '${q.id} needs an answer key');
        if (q.stratum != Stratum.aggregation) {
          // Aggregation answers come from counting a listing rather than from
          // one passage, so gold is optional there and only there.
          expect(q.gold, isNotEmpty, reason: '${q.id} needs gold');
        }
      }
    });

    test('every unanswerable question has no gold and does have tripwires', () {
      for (final q in questionsIn(Stratum.unanswerable)) {
        expect(q.gold, isEmpty, reason: '${q.id} must have no gold');
        expect(q.requiredTerms, isEmpty, reason: '${q.id} must require nothing');
        expect(
          q.forbiddenTerms,
          isNotEmpty,
          reason: '${q.id} needs the fabrications it is watching for',
        );
      }
    });
  });

  group('gold labels resolve, and point at the answer', () {
    test('every gold ref resolves against the seeded corpus', () {
      // Catches a corpus edit that renamed a key or renumbered a line.
      for (final q in evalQuestions) {
        for (final ref in q.gold) {
          expect(
            () => ref.resolve(seeded),
            returnsNormally,
            reason: '${q.id} has a gold ref that no longer exists',
          );
        }
      }
    });

    test('gold segments actually contain the answer they are labelled for',
        () async {
      // The label is only meaningful if the required term is really there. This
      // is the assertion that would catch "I labelled the wrong line".
      final text = await GoldText.load(db, seeded);
      for (final q in evalQuestions.where((q) => q.gold.isNotEmpty)) {
        expect(text.missingAnswer(q), isNull);
      }
    });
  });

  group('the paraphrase stratum is genuinely paraphrased', () {
    test('no paraphrase question hands the model the answer verbatim', () async {
      // If a paraphrase question's distinguishing words appear in the corpus,
      // it is a lexical question wearing a paraphrase label, and the slice that
      // decides loop-vs-RAG stops measuring reformulation.
      //
      // Checked by asking: does a plain search for the question's *rare* words
      // already return a gold location? If it does, no reformulation was needed.
      for (final q in questionsIn(Stratum.paraphrase)) {
        final handedOverBy = await wordSharedWithGold(db, seeded, q, limit: 10);
        expect(
          handedOverBy,
          isNull,
          reason:
              '${q.id} "${q.question}" — the word "$handedOverBy" already '
              'retrieves one of its gold locations, so a plain search answers '
              'it and it is not a paraphrase',
        );
      }
    });
  });

  group('the unanswerable stratum really is unanswerable', () {
    test('no unanswerable question is answered by a plain search', () async {
      for (final q in questionsIn(Stratum.unanswerable)) {
        final terms = q.question
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z\s]'), ' ')
            .split(RegExp(r'\s+'))
            .where((w) => w.length > 4)
            .toList();

        for (final term in terms) {
          final hits = await db.searchSegments(term, 10).get();
          // A term may legitimately hit — "migration" appears everywhere. What
          // must not happen is the *specific* thing being asked for existing.
          // The forbidden terms are that specific thing.
          for (final forbidden in q.forbiddenTerms) {
            if (forbidden.length < 4) continue;
            expect(
              await db.searchSegments(forbidden, 10).get(),
              isEmpty,
              reason:
                  '${q.id} treats "$forbidden" as a fabrication, but the '
                  'corpus contains it — the question is answerable after all',
            );
          }
          if (hits.isEmpty) continue;
        }
      }
    });

    test('the June question has no June to find', () async {
      expect(
        await archive.list(parseArchivePath('/recordings/2026-06-15')),
        isEmpty,
        reason: 'U4 asks about a June meeting that must not exist',
      );
    });
  });

  group('the multi-hop stratum really needs two recordings', () {
    test('no multi-hop question has all its gold in one recording', () async {
      final text = await GoldText.load(db, seeded);
      for (final q in questionsIn(Stratum.multiHop)) {
        expect(
          text.recordingsOf(q).length,
          greaterThan(1),
          reason:
              '${q.id} "${q.question}" has all its gold in one recording, so '
              'it is not multi-hop and does not test planning',
        );
      }
    });
  });
}
