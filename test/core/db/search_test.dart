import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';

/// The FTS5 layer, tested for *behaviour* rather than presence.
///
/// Presence is already covered: `migrateAndValidate` in migration_test.dart
/// compares the live database against the generated v4 snapshot, and that
/// snapshot carries the view, all three virtual tables and all nine triggers as
/// first-class entities — deleting one `m.create(...)` line from the migration
/// fails that test immediately. Measured, not assumed.
///
/// What it cannot see is whether the index holds the *right words*. An index
/// that exists and is empty, or one that keeps postings for text that has since
/// been deleted, is structurally identical to a correct one. Everything below
/// is aimed at that gap.
void main() {
  late AppDatabase db;
  late RecordingRepository repo;

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
  });

  tearDown(() => db.close());

  Future<Recording> newRecording({
    String uuid = 'r1',
    String title = 'Platform sync',
  }) => repo.startRecording(
    uuid: uuid,
    title: title,
    startedAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
    asrModelId: 'sensevoice-small-int8-2025-09-09',
    effectiveSampleRate: 16000,
  );

  Future<void> addSegments(int recordingId, List<String> lines) =>
      repo.appendSegments(recordingId, [
        for (final (i, line) in lines.indexed)
          NewSegment(
            idx: i,
            start: Duration(seconds: i * 5),
            end: Duration(seconds: i * 5 + 4),
            text: line,
          ),
      ]);

  Future<List<int>> matchingSegmentIds(String query) async {
    final rows = await db.searchSegments(query, 50).get();
    return [for (final row in rows) row.id];
  }

  group('segment_search', () {
    test('finds a segment by a word inside it', () async {
      final rec = await newRecording();
      await addSegments(rec.id, [
        'We cannot ship before the audit closes on the twenty third.',
        'Devrim is confirming with the compliance team this week.',
      ]);

      final rows = await db.searchSegments('audit', 50).get();
      expect(rows, hasLength(1));
      expect(rows.single.title, 'Platform sync');
      expect(rows.single.idx, 0);
    });

    test('the snippet brackets the match so the model can judge it', () async {
      final rec = await newRecording();
      await addSegments(rec.id, [
        'We cannot ship before the audit closes on the twenty third.',
      ]);

      final row = await db.searchSegments('audit', 50).getSingle();
      // The delimiters are the ones `search.drift` passes to snippet(). They
      // are part of what the model reads, so they are worth pinning.
      expect(row.snip, contains('«audit»'));
    });

    test('a corrected line is found by its new word, not its old', () async {
      final rec = await newRecording();
      await addSegments(rec.id, ['Ask shaheen about the audit.']);
      final line = (await repo.segmentsOf(rec.id)).single;

      await repo.correctSegment(
        recordingId: rec.id,
        segmentId: line.id,
        text: 'Ask Sahin about the audit.',
      );

      expect(await matchingSegmentIds('sahin'), [line.id]);
      expect(await matchingSegmentIds('shaheen'), isEmpty);
    });

    test('a soft-deleted recording drops out of results', () async {
      final rec = await newRecording();
      await addSegments(rec.id, ['The migration is blocked on the audit.']);
      expect(await matchingSegmentIds('audit'), hasLength(1));

      await repo.softDelete(rec.id);

      // The postings are still in the index — soft delete does not touch the
      // segments. The query is what excludes them, and it has to, or the agent
      // will cite a recording the user believes they deleted.
      expect(await matchingSegmentIds('audit'), isEmpty);
    });

    test('the porter stemmer matches an inflected form', () async {
      final rec = await newRecording();
      await addSegments(rec.id, ['Maya is confirming the migration schedule.']);

      expect(await matchingSegmentIds('confirm'), hasLength(1));
    });

    test('remove_diacritics 2 folds a name in both directions', () async {
      // The reason this option is set at all. The people in these recordings
      // are called what they are called, and someone typing on a phone
      // keyboard is not going to produce the cedilla.
      final rec = await newRecording();
      await addSegments(rec.id, ['Şahin walked through the rollout plan.']);

      expect(await matchingSegmentIds('Sahin'), hasLength(1));
      expect(await matchingSegmentIds('Şahin'), hasLength(1));
    });

    test('a gap segment indexes harmlessly rather than being filtered', () async {
      // The triggers deliberately carry no WHEN clause. A filter there would
      // not be mirrored by `rebuild`, which reads the view, and the index would
      // then disagree with itself depending on how it was populated.
      final rec = await newRecording();
      await repo.appendSegments(rec.id, [
        const NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 90),
          text: '',
          isGap: true,
        ),
      ]);

      expect(await matchingSegmentIds('anything'), isEmpty);
    });
  });

  group('the index tracks writes', () {
    test('cleaned text replaces raw text once cleanup runs', () async {
      final rec = await newRecording();
      await addSegments(rec.id, ['um we we cannot ship before the ordit']);

      expect(await matchingSegmentIds('ordit'), hasLength(1));
      expect(await matchingSegmentIds('audit'), isEmpty);

      await repo.setCleanedText(rec.id, 0, 'We cannot ship before the audit.');

      // Both halves matter. Finding the new word proves the update trigger
      // inserted; *not* finding the old one proves it deleted the previous
      // posting first. A trigger that only inserts leaves the misheard word
      // findable forever, and nothing else in the suite would notice.
      expect(await matchingSegmentIds('audit'), hasLength(1));
      expect(await matchingSegmentIds('ordit'), isEmpty);
    });

    test('purging a recording removes its postings', () async {
      final rec = await newRecording();
      await addSegments(rec.id, ['The compliance review lands on Thursday.']);
      expect(await matchingSegmentIds('compliance'), hasLength(1));

      // Hard delete, which cascades to segments and fires the delete trigger.
      await db.customStatement('DELETE FROM recordings WHERE id = ?', [rec.id]);

      final rows = await db
          .customSelect(
            'SELECT count(*) AS n FROM segment_search '
            "WHERE segment_search MATCH 'compliance'",
          )
          .getSingle();
      expect(rows.read<int>('n'), 0);
    });

    test('rebuild reproduces exactly what the triggers built', () async {
      // The invariant that keeps the migration backfill honest: the trigger
      // path and the rebuild path must agree, or an upgraded install and a
      // fresh one hold different indexes over the same archive.
      final rec = await newRecording();
      await addSegments(rec.id, [
        'We cannot ship before the audit closes.',
        'Şahin is confirming with compliance.',
      ]);
      await repo.setCleanedText(rec.id, 0, 'We cannot ship before the audit.');

      final beforeIds = await matchingSegmentIds('audit OR compliance');

      await db.customStatement(
        "INSERT INTO segment_search(segment_search) VALUES('rebuild')",
      );

      expect(await matchingSegmentIds('audit OR compliance'), beforeIds);
    });
  });

  group('titles are indexed, not just prose', () {
    // Found by calibrating the eval corpus rather than by reading the spec,
    // which said `body` alone: an index entry for a person could not be found
    // by that person's name, which is the single most likely thing anyone
    // searches an index of people for. The same argument covers a note titled
    // after the meeting it summarizes.
    test('a note is findable by its title', () async {
      final rec = await newRecording(title: 'Q3 audit readiness');
      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.summary,
        title: 'Q3 audit readiness',
        body: 'Two evidence items outstanding.',
      );

      expect(await db.searchNotes('readiness', 50).get(), hasLength(1));
    });

    test('a wiki entry is findable by name and by summary', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.wikiEntries)
          .insert(
            WikiEntriesCompanion.insert(
              uuid: 'wiki-person',
              kind: WikiKind.person,
              canonicalName: 'Devrim Şahin',
              slug: 'devrim-sahin',
              summary: const Value('Owns vendor relationships.'),
              body: const Value('Chasing the attestation.'),
              createdAt: now,
              updatedAt: now,
            ),
          );

      expect(await db.searchWiki('Sahin', 50).get(), hasLength(1));
      expect(await db.searchWiki('vendor', 50).get(), hasLength(1));
      expect(await db.searchWiki('attestation', 50).get(), hasLength(1));
    });

    test('a null summary does not swallow the rest of the entry', () async {
      // The view coalesces summary to '' — without that, SQL string
      // concatenation with NULL yields NULL and the whole entry vanishes from
      // the index, name and body included.
      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.wikiEntries)
          .insert(
            WikiEntriesCompanion.insert(
              uuid: 'wiki-nosummary',
              kind: WikiKind.project,
              canonicalName: 'Platform migration',
              slug: 'platform-migration',
              body: const Value('Blocked on the review.'),
              createdAt: now,
              updatedAt: now,
            ),
          );

      expect(await db.searchWiki('migration', 50).get(), hasLength(1));
      expect(await db.searchWiki('blocked', 50).get(), hasLength(1));
    });

    test('rebuild agrees with the triggers for notes and wiki too', () async {
      // The invariant that keeps the migration backfill honest, extended to
      // the two tables whose triggers now concatenate. The trigger expressions
      // and the view definitions have to match character for character; if they
      // drift, an upgraded install and a fresh one hold different indexes and
      // nothing else would notice.
      final rec = await newRecording(title: 'Platform sync');
      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.summary,
        title: 'Platform sync',
        body: 'The audit closes Thursday.',
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.wikiEntries)
          .insert(
            WikiEntriesCompanion.insert(
              uuid: 'wiki-1',
              kind: WikiKind.project,
              canonicalName: 'Platform migration',
              slug: 'platform-migration',
              summary: const Value('The Q3 work.'),
              body: const Value('Blocked on the audit.'),
              createdAt: now,
              updatedAt: now,
            ),
          );

      Future<List<int>> noteHits() async =>
          [for (final r in await db.searchNotes('platform audit', 50).get()) r.id];
      Future<List<int>> wikiHits() async =>
          [for (final r in await db.searchWiki('platform audit', 50).get()) r.id];

      final notesBefore = await noteHits();
      final wikiBefore = await wikiHits();
      expect(notesBefore, isNotEmpty);
      expect(wikiBefore, isNotEmpty);

      for (final table in const ['note_search', 'wiki_search']) {
        await db.customStatement(
          "INSERT INTO $table($table) VALUES('rebuild')",
        );
      }

      expect(await noteHits(), notesBefore);
      expect(await wikiHits(), wikiBefore);
    });
  });

  group('note_search', () {
    test('a generated summary is findable and reports its author', () async {
      final rec = await newRecording();
      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.summary,
        title: 'Platform sync',
        body: 'The audit closes Thursday. Devrim owns the compliance sign-off.',
        generatedBy: 'qwen3-4b-instruct-2507-q4-k-m',
      );

      final rows = await db.searchNotes('compliance', 50).get();
      expect(rows, hasLength(1));
      expect(rows.single.generatedBy, 'qwen3-4b-instruct-2507-q4-k-m');
      expect(rows.single.snip, contains('«compliance»'));
    });

    test('rewriting a summary drops the old wording from the index', () async {
      final rec = await newRecording();
      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.summary,
        title: 'Platform sync',
        body: 'Blocked on the quarterly audit.',
      );
      expect(await db.searchNotes('quarterly', 50).get(), hasLength(1));

      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.summary,
        title: 'Platform sync',
        body: 'Unblocked; the review shipped.',
      );

      expect(await db.searchNotes('quarterly', 50).get(), isEmpty);
      expect(await db.searchNotes('shipped', 50).get(), hasLength(1));
    });

    test('a note on a soft-deleted recording drops out', () async {
      final rec = await newRecording();
      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.summary,
        title: 'Platform sync',
        body: 'The audit closes Thursday.',
      );
      await repo.softDelete(rec.id);

      expect(await db.searchNotes('audit', 50).get(), isEmpty);
    });
  });

  group('grep backing queries', () {
    test('grepCandidates returns hits in reading order, not rank order', () async {
      final rec = await newRecording();
      await addSegments(rec.id, [
        'The audit is the blocker.',
        'Unrelated chatter about lunch.',
        'Audit again, and the audit after that.',
      ]);

      final rows = await db.grepCandidates('audit', 500).get();
      // Segment 2 mentions it three times and would rank first under bm25.
      // grep assembles context and needs positional order instead.
      expect([for (final r in rows) r.idx], [0, 2]);
    });

    test('grepScanAll is the fallback for a pattern with no literal', () async {
      final rec = await newRecording();
      await addSegments(rec.id, ['Room 4021 at 09:30.', 'No numbers here.']);

      // A regex like \d{4} yields no MATCH term at all. Without this query the
      // tool would hand back a confident "no matches" for a pattern that hits.
      final rows = await db.grepScanAll(500).get();
      expect(rows, hasLength(2));
      expect(rows.first.rawText, contains('4021'));
    });

    test('grepContext returns the neighbours a hit needs', () async {
      final rec = await newRecording();
      await addSegments(rec.id, [
        'Line zero.',
        'Line one.',
        'The audit closes Thursday.',
        'Line three.',
        'Line four.',
      ]);

      final rows = await db.grepContext(rec.id, 0, 4).get();
      expect([for (final r in rows) r.idx], [0, 1, 2, 3, 4]);
    });

    test('grepScanAll excludes soft-deleted recordings', () async {
      final kept = await newRecording(uuid: 'r1');
      final dropped = await newRecording(uuid: 'r2', title: 'Q3 audit review');
      await addSegments(kept.id, ['Kept line.']);
      await addSegments(dropped.id, ['Dropped line.']);
      await repo.softDelete(dropped.id);

      final rows = await db.grepScanAll(500).get();
      expect(rows, hasLength(1));
      expect(rows.single.rawText, 'Kept line.');
    });
  });
}
