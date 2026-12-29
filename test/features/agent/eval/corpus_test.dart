import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/agent/archive_paths.dart';
import 'package:minute/features/agent/archive_repository.dart';

import '../../../support/agent_eval/corpus.dart';

/// The corpus is an instrument, so it gets calibrated.
///
/// Every claim the question set relies on is asserted here rather than assumed:
/// if the paraphrase stratum stops being genuinely hard, or the cleaned-text
/// path stops being live, the questions built on top measure something other
/// than what they say they measure — and nothing downstream would notice.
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

  test('seeds every recording and indexes every line', () async {
    expect(seeded.recordingIds, hasLength(corpus.length));
    expect(
      seeded.segmentIds,
      hasLength(corpus.fold<int>(0, (n, r) => n + r.lines.length)),
    );
  });

  test('the cleaned-over-raw path is live', () async {
    // One line is seeded as a recognizer error ("ordit") with a cleanup that
    // fixes it. If this stops holding, the corpus no longer exercises the
    // coalesce that search.drift's view exists for.
    expect(await db.searchSegments('ordit', 20).get(), isEmpty);
    expect(await db.searchSegments('audit', 20).get(), isNotEmpty);
  });

  test('diacritic folding reaches both the transcript and the wiki', () async {
    expect(await db.searchWiki('Sahin', 20).get(), isNotEmpty);
    expect(await db.searchWiki('Şahin', 20).get(), isNotEmpty);
  });

  test('attribution is present, and partial on purpose', () async {
    final document = await archive.document(
      parseArchivePath('/recordings/2026-07-21/platform-sync.md'),
    );
    final text = document!.lines.map((l) => l.text).join('\n');

    expect(text, contains('Maya Okonkwo:'));
    expect(text, contains('Devrim Şahin:'));
    // The last line of that recording is deliberately unattributed — null is a
    // real answer and the renderer must not invent a speaker for it.
    expect(text, contains('the runbook still says the old rollback order'));
    for (final speaker in corpusSpeakers) {
      expect(
        document.lines.last.text,
        isNot(contains(speaker)),
        reason: 'the trailing line is unattributed and must stay that way',
      );
    }
  });

  group('the strata are actually distinguishable', () {
    Future<int> segmentHits(String query) async =>
        (await db.searchSegments(query, 20).get()).length;

    test('lexical queries hit, which is the floor everything must clear', () async {
      for (final query in ['rollback', 'runbook', 'attestation', 'rehearsal']) {
        expect(
          await segmentHits(query),
          greaterThan(0),
          reason: '"$query" appears verbatim and must be findable',
        );
      }
    });

    test('the paraphrase stratum is genuinely hard for BM25', () async {
      // The audit date is recorded as "we settled on the twenty third". A user
      // asks about a "deadline" or what was "agreed". If these start hitting,
      // the paraphrase stratum has stopped measuring the thing it exists for
      // and the loop-vs-RAG comparison loses its most informative slice.
      for (final query in ['deadline', 'due date', 'cutoff']) {
        expect(
          await segmentHits(query),
          0,
          reason: '"$query" must not appear verbatim anywhere in the corpus',
        );
      }
      // And the answer really is there, in the corpus's own words.
      expect(await segmentHits('settled'), greaterThan(0));
      expect(await segmentHits('twenty third'), greaterThan(0));
    });

    test('the multi-hop fact is genuinely split across two recordings', () async {
      // "Can the migration land this quarter" needs the blocker from one
      // recording and the date from another. Neither recording answers alone,
      // which is what makes the stratum test reformulation rather than luck.
      final blocked = await db.searchSegments('migration', 20).get();
      final recordingsMentioningMigration =
          blocked.map((r) => r.recordingId).toSet();
      expect(
        recordingsMentioningMigration.length,
        greaterThan(1),
        reason: 'the migration thread must span recordings',
      );
    });

    test('the aggregation stratum has something to count', () async {
      final days = await archive.list(parseArchivePath('/recordings'));
      expect(days.length, greaterThanOrEqualTo(4));

      // Two recordings share a title on one day, so the disambiguated
      // `<slug>-<id>.md` form is live in the eval rather than only in a unit
      // test.
      final busiest = await archive.list(
        parseArchivePath('/recordings/2026-07-28'),
      );
      expect(busiest.length, 3);
      expect(
        busiest.where((e) => RegExp(r'-\d+\.md$').hasMatch(e.name)).length,
        2,
        reason: 'the two Standups must disambiguate',
      );
    });

    test('the unanswerable stratum has nothing to latch onto', () async {
      // If any of these start returning hits, an "unanswerable" question stops
      // being unanswerable and the abstention measurement is silently wrong.
      for (final query in ['budget', 'headcount', 'salary', 'customer']) {
        expect(
          await segmentHits(query),
          0,
          reason: '"$query" must be absent for the abstention questions to work',
        );
      }
      expect(
        await archive.list(parseArchivePath('/recordings/2026-06-15')),
        isEmpty,
        reason: 'June must stay empty',
      );
    });
  });

  test('every seeded recording is readable at a stable path', () async {
    // The gold labels address segments by id, but every question also expects a
    // citable path. If a corpus edit made two recordings collide unexpectedly,
    // this is where it surfaces.
    for (final entry in corpus) {
      final day = dayDirectory(entry.startedAt);
      final listing = await archive.list(parseArchivePath('/recordings/$day'));
      expect(
        listing,
        isNotEmpty,
        reason: '${entry.key} should appear under $day',
      );
    }
  });
}
