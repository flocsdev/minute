/// Every migration, against real SQLite.
///
/// This is decision D4 in force. Retrofitting migrations onto shipped installs
/// is the one mobile mistake that cannot be undone — there is no rollback for a
/// binary in the field — so each of these has to be the kind of test that would
/// actually catch a mistake: not "does the new version open", but "does a
/// database with real rows in it, written through the *old* schema classes,
/// survive the upgrade with those rows intact".
///
/// The populated tests migrate to the **current** version, not to the version
/// whose change they are about. They read rows back through today's table
/// classes, and those expect today's columns — stopping at v3 worked until v7
/// added two columns to `recordings`, at which point every test that read a
/// recording failed on a null check rather than on anything it was testing.
library;

// `isNull` is both a drift expression builder and a matcher; the matcher is
// the one this file wants.
import 'package:drift/drift.dart' hide isNull;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/settings/preferences.dart';
import 'package:minute/core/settings/preferences_store.dart';
import 'package:minute/features/agent/ask_threads.dart';
import 'package:minute/features/library/recording_repository.dart';

import '../../db/generated_migrations/schema.dart';
import '../../db/generated_migrations/schema_v1.dart' as v1;
import '../../db/generated_migrations/schema_v2.dart' as v2;
import '../../db/generated_migrations/schema_v3.dart' as v3;
import '../../db/generated_migrations/schema_v4.dart' as v4;
import '../../db/generated_migrations/schema_v5.dart' as v5;
import '../../db/generated_migrations/schema_v6.dart' as v6;
import '../../db/generated_migrations/schema_v7.dart' as v7;
import '../../db/generated_migrations/schema_v8.dart' as v8;
import '../../db/generated_migrations/schema_v9.dart' as v9;
import '../../db/generated_migrations/schema_v10.dart' as v10;
import '../../db/generated_migrations/schema_v11.dart' as v11;
import '../../db/generated_migrations/schema_v12.dart' as v12;
import '../../db/generated_migrations/schema_v13.dart' as v13;

void main() {
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  test('schemaVersion is 14', () {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    expect(db.schemaVersion, 14);
  });

  test('every declared version migrates to the current schema', () async {
    for (final version in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13]) {
      final connection = await verifier.startAt(version);
      final db = AppDatabase(connection);
      // Closed inside the loop, not via addTearDown: two live AppDatabase
      // instances over different executors is exactly the shape drift warns
      // about, and the warning is noise that would hide a real one.
      try {
        await verifier.migrateAndValidate(db, 14);
      } finally {
        await db.close();
      }
    }
  });

  test('a populated v1 database keeps its recordings and segments', () async {
    // Write through the *v1* schema classes, so this is what a phone that
    // installed the last build actually has on disk.
    final schema = await verifier.schemaAt(1);
    final old = v1.DatabaseAtV1(schema.newConnection());

    await old
        .into(old.recordings)
        .insert(
          v1.RecordingsCompanion.insert(
            uuid: 'rec-1',
            title: 'Platform sync',
            startedAt: 1753000000000,
            kind: 'meeting',
            asrModelId: 'sensevoice-small-int8-2025-09-09',
            effectiveSampleRate: 48000,
            state: 'ready',
          ),
        );
    await old
        .into(old.transcriptSegments)
        .insert(
          v1.TranscriptSegmentsCompanion.insert(
            recordingId: 1,
            idx: 0,
            startMs: 0,
            endMs: 2400,
            text: 'SO UM THE AUDIT CLOSES ON THE TWENTY THIRD',
            source: 'offline',
          ),
        );
    await old.close();

    // Now upgrade the same file.
    final db = AppDatabase(schema.newConnection());
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 14);

    final recordings = await db.select(db.recordings).get();
    expect(recordings, hasLength(1));
    expect(recordings.single.title, 'Platform sync');
    expect(recordings.single.effectiveSampleRate, 48000);

    final segments = await db.select(db.transcriptSegments).get();
    expect(segments, hasLength(1));
    expect(segments.single.rawText, 'SO UM THE AUDIT CLOSES ON THE TWENTY THIRD');

    // The column the cleanup pass writes into has existed since v1 and must
    // still be null — the migration adds tables, it does not invent content.
    expect(segments.single.cleanedText, isNull);
  });

  test('the migration adds the three new tables and they are usable', () async {
    final connection = await verifier.startAt(1);
    final db = AppDatabase(connection);
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 14);

    final now = DateTime.now().millisecondsSinceEpoch;

    await db
        .into(db.corrections)
        .insert(
          CorrectionsCompanion.insert(
            wrong: 'dev rim',
            right: 'Devrim',
            createdAt: now,
          ),
        );
    await db
        .into(db.models)
        .insert(
          ModelsCompanion.insert(
            id: 'qwen3-1.7b-q4-k-m',
            kind: ModelKind.llm,
            displayName: 'Qwen3 1.7B',
            relPath: 'qwen3-1.7b-q4-k-m',
            expectedBytes: 1117000000,
            expectedSha256: 'deadbeef',
            state: ModelState.absent,
          ),
        );

    expect(await db.select(db.corrections).get(), hasLength(1));
    expect((await db.select(db.models).getSingle()).kind, ModelKind.llm);
  });

  test('notes cascade when their recording is purged', () async {
    final connection = await verifier.startAt(1);
    final db = AppDatabase(connection);
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 14);

    // migrateAndValidate opens the database directly, bypassing beforeOpen.
    await db.customStatement('PRAGMA foreign_keys = ON');

    final now = DateTime.now().millisecondsSinceEpoch;
    final recording = await db
        .into(db.recordings)
        .insertReturning(
          RecordingsCompanion.insert(
            uuid: 'rec-cascade',
            title: 'Standup',
            startedAt: now,
            kind: RecordingKind.meeting,
            asrModelId: 'sensevoice-small-int8-2025-09-09',
            effectiveSampleRate: 16000,
            state: RecordingLifecycle.ready,
          ),
        );

    await db
        .into(db.notes)
        .insert(
          NotesCompanion.insert(
            uuid: 'note-1',
            recordingId: Value(recording.id),
            title: 'Summary',
            body: 'The audit closes on the 23rd.',
            kind: NoteKind.summary,
            createdAt: now,
            updatedAt: now,
          ),
        );

    await (db.delete(db.recordings)
          ..where((r) => r.id.equals(recording.id)))
        .go();

    expect(await db.select(db.notes).get(), isEmpty);
  });

  group('v2 → v3, the speaker tables', () {
    test('a populated v2 database keeps its transcript, unattributed',
        () async {
      // What a phone running the last build actually has on disk, including
      // the cleanup work Phase 3a had already done to it.
      final schema = await verifier.schemaAt(2);
      final old = v2.DatabaseAtV2(schema.newConnection());

      await old
          .into(old.recordings)
          .insert(
            v2.RecordingsCompanion.insert(
              uuid: 'rec-1',
              title: 'Platform sync',
              startedAt: 1753000000000,
              kind: 'meeting',
              asrModelId: 'sensevoice-small-int8-2025-09-09',
              effectiveSampleRate: 16000,
              state: 'ready',
            ),
          );
      await old
          .into(old.transcriptSegments)
          .insert(
            v2.TranscriptSegmentsCompanion.insert(
              recordingId: 1,
              idx: 0,
              rawText: 'UM SO THE AUDIT CLOSES',
              cleanedText: const Value('The audit closes.'),
              startMs: 0,
              endMs: 2400,
              source: 'offline',
            ),
          );
      await old.close();

      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);

      final segments = await db.select(db.transcriptSegments).get();
      expect(segments, hasLength(1));
      expect(segments.single.rawText, 'UM SO THE AUDIT CLOSES');
      // The cleanup pass's work survives the upgrade.
      expect(segments.single.cleanedText, 'The audit closes.');
      // And the new column starts empty. The migration adds a place to record
      // attribution; it does not invent any.
      expect(segments.single.speakerId, isNull);
    });

    test('speakers and their samples are usable after the upgrade', () async {
      final connection = await verifier.startAt(2);
      final db = AppDatabase(connection);
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);

      final now = DateTime.now().millisecondsSinceEpoch;
      final speaker = await db
          .into(db.speakers)
          .insertReturning(
            SpeakersCompanion.insert(
              uuid: 'spk-1',
              displayName: const Value('Recognized Voice 1'),
              embedding: Uint8List(768),
              embeddingDim: 192,
              embeddingModelId: 'campplus-sv-en-voxceleb-16k',
              createdAt: now,
              lastSeenAt: now,
            ),
          );

      expect(speaker.updateCount, 1);
      expect(speaker.isSelf, isFalse);
      expect(speaker.embeddingModelId, 'campplus-sv-en-voxceleb-16k');
    });

    test('deleting a speaker unattributes segments rather than deleting them',
        () async {
      // The words were transcribed from audio and are the record. The
      // attribution is a suggestion layered over them, and removing the
      // suggestion must never remove the record.
      final connection = await verifier.startAt(2);
      final db = AppDatabase(connection);
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);
      await db.customStatement('PRAGMA foreign_keys = ON');

      final now = DateTime.now().millisecondsSinceEpoch;
      final recording = await db
          .into(db.recordings)
          .insertReturning(
            RecordingsCompanion.insert(
              uuid: 'rec-spk',
              title: 'Standup',
              startedAt: now,
              kind: RecordingKind.meeting,
              asrModelId: 'sensevoice-small-int8-2025-09-09',
              effectiveSampleRate: 16000,
              state: RecordingLifecycle.ready,
            ),
          );
      final speaker = await db
          .into(db.speakers)
          .insertReturning(
            SpeakersCompanion.insert(
              uuid: 'spk-1',
              embedding: Uint8List(768),
              embeddingDim: 192,
              embeddingModelId: 'campplus-sv-en-voxceleb-16k',
              createdAt: now,
              lastSeenAt: now,
            ),
          );
      await db
          .into(db.transcriptSegments)
          .insert(
            TranscriptSegmentsCompanion.insert(
              recordingId: recording.id,
              idx: 0,
              rawText: 'THE AUDIT CLOSES',
              startMs: 0,
              endMs: 2400,
              source: SegmentSource.offline,
              speakerId: Value(speaker.id),
            ),
          );
      await db
          .into(db.speakerSamples)
          .insert(
            SpeakerSamplesCompanion.insert(
              speakerId: speaker.id,
              recordingId: recording.id,
              startMs: 0,
              endMs: 2400,
              embedding: Uint8List(768),
              createdAt: now,
            ),
          );

      await (db.delete(db.speakers)
            ..where((s) => s.id.equals(speaker.id)))
          .go();

      final segments = await db.select(db.transcriptSegments).get();
      expect(segments, hasLength(1), reason: 'the transcript survives');
      expect(segments.single.speakerId, isNull);
      // The evidence goes with the speaker it was evidence for.
      expect(await db.select(db.speakerSamples).get(), isEmpty);
    });

    test('samples cascade when their recording is purged', () async {
      final connection = await verifier.startAt(2);
      final db = AppDatabase(connection);
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);
      await db.customStatement('PRAGMA foreign_keys = ON');

      final now = DateTime.now().millisecondsSinceEpoch;
      final recording = await db
          .into(db.recordings)
          .insertReturning(
            RecordingsCompanion.insert(
              uuid: 'rec-purge',
              title: 'Standup',
              startedAt: now,
              kind: RecordingKind.meeting,
              asrModelId: 'sensevoice-small-int8-2025-09-09',
              effectiveSampleRate: 16000,
              state: RecordingLifecycle.ready,
            ),
          );
      final speaker = await db
          .into(db.speakers)
          .insertReturning(
            SpeakersCompanion.insert(
              uuid: 'spk-1',
              embedding: Uint8List(768),
              embeddingDim: 192,
              embeddingModelId: 'campplus-sv-en-voxceleb-16k',
              createdAt: now,
              lastSeenAt: now,
            ),
          );
      await db
          .into(db.speakerSamples)
          .insert(
            SpeakerSamplesCompanion.insert(
              speakerId: speaker.id,
              recordingId: recording.id,
              startMs: 0,
              endMs: 2400,
              embedding: Uint8List(768),
              createdAt: now,
            ),
          );

      await (db.delete(db.recordings)
            ..where((r) => r.id.equals(recording.id)))
          .go();

      expect(await db.select(db.speakerSamples).get(), isEmpty);
      // The speaker itself outlives any one recording.
      expect(await db.select(db.speakers).get(), hasLength(1));
    });
  });

  group('v3 → v4, the search layer', () {
    /// A phone running the last build: an archive with transcripts, some of it
    /// already cleaned, and a generated summary. None of it indexed, because
    /// until this migration there was nothing to index it into.
    Future<InitializedSchema> populatedV3() async {
      final schema = await verifier.schemaAt(3);
      final old = v3.DatabaseAtV3(schema.newConnection());

      await old
          .into(old.recordings)
          .insert(
            v3.RecordingsCompanion.insert(
              uuid: 'rec-1',
              title: 'Platform sync',
              startedAt: 1753000000000,
              kind: 'meeting',
              asrModelId: 'sensevoice-small-int8-2025-09-09',
              effectiveSampleRate: 16000,
              state: 'ready',
            ),
          );
      await old.into(old.transcriptSegments).insert(
            v3.TranscriptSegmentsCompanion.insert(
              recordingId: 1,
              idx: 0,
              rawText: 'UM SO WE CANNOT SHIP BEFORE THE ORDIT CLOSES',
              cleanedText: const Value(
                'We cannot ship before the audit closes.',
              ),
              startMs: 0,
              endMs: 2400,
              source: 'offline',
            ),
          );
      await old.into(old.transcriptSegments).insert(
            v3.TranscriptSegmentsCompanion.insert(
              recordingId: 1,
              idx: 1,
              rawText: 'Şahin is confirming with compliance.',
              startMs: 2400,
              endMs: 5000,
              source: 'offline',
            ),
          );
      await old.into(old.notes).insert(
            v3.NotesCompanion.insert(
              uuid: 'note-1',
              recordingId: const Value(1),
              title: 'Platform sync',
              body: 'The audit closes Thursday. Devrim owns the sign-off.',
              kind: 'summary',
              createdAt: 1753000000000,
              updatedAt: 1753000000000,
            ),
          );
      await old.close();
      return schema;
    }

    test('an archive that predates the index becomes searchable', () async {
      // The failure this exists to catch is invisible any other way. Creating
      // the virtual tables without a backfill leaves every recording made
      // before the upgrade unfindable while every new one works — and it
      // passes `migrateAndValidate`, because the schema is correct. It is the
      // index contents that are wrong, and only an upgraded-with-data database
      // can show that.
      final schema = await populatedV3();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);

      expect(await db.searchSegments('audit', 50).get(), hasLength(1));
      expect(await db.searchNotes('Devrim', 50).get(), hasLength(1));
    });

    test('the backfill indexes cleaned text, not the raw recognizer output',
        () async {
      // `rebuild` reads the `segment_content` view, so the coalesce applies.
      // Reading the base table instead would index the misheard "ORDIT" and
      // leave the word the user would actually search for unfindable.
      final schema = await populatedV3();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);

      expect(await db.searchSegments('audit', 50).get(), hasLength(1));
      expect(await db.searchSegments('ordit', 50).get(), isEmpty);
    });

    test('the backfilled index folds diacritics like a fresh one', () async {
      final schema = await populatedV3();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);

      expect(await db.searchSegments('Sahin', 50).get(), hasLength(1));
    });

    test('the triggers take over for writes made after the upgrade', () async {
      // Backfill and triggers are two separate mechanisms, and an upgrade that
      // populates the index once but never wires the triggers would pass the
      // test above and then quietly stop indexing.
      final schema = await populatedV3();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);

      await db.into(db.transcriptSegments).insert(
            TranscriptSegmentsCompanion.insert(
              recordingId: 1,
              idx: 2,
              rawText: 'Maya flagged the rollout risk.',
              startMs: 5000,
              endMs: 7000,
              source: SegmentSource.offline,
            ),
          );

      expect(await db.searchSegments('rollout', 50).get(), hasLength(1));
    });

    test('wiki_entries arrives empty and usable', () async {
      final connection = await verifier.startAt(3);
      final db = AppDatabase(connection);
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);

      expect(await db.select(db.wikiEntries).get(), isEmpty);

      final now = DateTime.now().millisecondsSinceEpoch;
      await db.into(db.wikiEntries).insert(
            WikiEntriesCompanion.insert(
              uuid: 'wiki-1',
              kind: WikiKind.project,
              canonicalName: 'Platform migration',
              slug: 'platform-migration',
              body: const Value('Blocked on the Q3 audit.'),
              createdAt: now,
              updatedAt: now,
            ),
          );

      final hits = await db.searchWiki('audit', 50).get();
      expect(hits, hasLength(1));
      expect(hits.single.slug, 'platform-migration');
    });
  });

  group('v4 → v5, the index tables', () {
    /// A phone running Phase 4: an archive, and a `wiki_entries` row — because
    /// the table has existed since v4 even though nothing wrote to it, and a
    /// hand-written entry is exactly the thing this migration must not touch.
    Future<InitializedSchema> populatedV4() async {
      final schema = await verifier.schemaAt(4);
      final old = v4.DatabaseAtV4(schema.newConnection());

      await old.into(old.recordings).insert(
            v4.RecordingsCompanion.insert(
              uuid: 'rec-1',
              title: 'Platform sync',
              startedAt: 1753000000000,
              kind: 'meeting',
              asrModelId: 'sensevoice-small-int8-2025-09-09',
              effectiveSampleRate: 16000,
              state: 'ready',
            ),
          );
      await old.into(old.wikiEntries).insert(
            v4.WikiEntriesCompanion.insert(
              uuid: 'wiki-1',
              kind: 'person',
              canonicalName: 'Maya Okonkwo',
              slug: 'maya-okonkwo',
              body: const Value('Owns the rollout.'),
              // The v4 snapshot types booleans as their SQLite storage, so
              // this is `false`.
              autoGenerated: const Value(0),
              sourceWatermark: const Value(1),
              createdAt: 1753000000000,
              updatedAt: 1753000000000,
            ),
          );
      await old.close();
      return schema;
    }

    test('a hand-written entry survives, and recordings arrive unindexed',
        () async {
      final schema = await populatedV4();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);

      final entry = await db.select(db.wikiEntries).getSingle();
      expect(entry.canonicalName, 'Maya Okonkwo');
      expect(entry.body, 'Owns the rollout.');
      // The guard the indexer reads before it overwrites anything.
      expect(entry.autoGenerated, isFalse);
      expect(entry.sourceWatermark, 1);

      // NULL rather than backfilled: this recording has genuinely never been
      // read for entities, and claiming otherwise would make the indexer skip
      // the entire pre-upgrade archive.
      final recording = await db.select(db.recordings).getSingle();
      expect(recording.indexedAt, isNull);
    });

    test('aliases and links cascade when their entry is deleted', () async {
      final schema = await populatedV4();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);
      // migrateAndValidate opens the database directly, bypassing beforeOpen.
      await db.customStatement('PRAGMA foreign_keys = ON');

      final now = DateTime.now().millisecondsSinceEpoch;
      await db.into(db.wikiAliases).insert(
            WikiAliasesCompanion.insert(
              entryId: 1,
              alias: 'M.O.',
              normalizedAlias: 'm o',
              createdAt: now,
            ),
          );
      await db.into(db.wikiLinks).insert(
            WikiLinksCompanion.insert(
              entryId: 1,
              recordingId: const Value(1),
              excerpt: const Value('Maya flagged the rollout risk.'),
              occurredAt: 1753000000000,
              createdAt: now,
            ),
          );

      await (db.delete(db.wikiEntries)..where((w) => w.id.equals(1))).go();

      expect(await db.select(db.wikiAliases).get(), isEmpty);
      expect(await db.select(db.wikiLinks).get(), isEmpty);
    });

    test('an alias is findable, and its postings go when the entry does',
        () async {
      // The failure this guards is the one that made `alias_search` a separate
      // table rather than a concatenation inside `wiki_content`: at the parent
      // entry's AFTER DELETE trigger, cascaded aliases are already gone, so a
      // folded index could never compute its own reversal. Here the child's
      // own trigger does it, and this asserts the trigger actually fires on a
      // cascade — which is pragma-sensitive and therefore worth pinning.
      final schema = await populatedV4();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);
      await db.customStatement('PRAGMA foreign_keys = ON');

      await db.into(db.wikiAliases).insert(
            WikiAliasesCompanion.insert(
              entryId: 1,
              alias: 'M.O.',
              normalizedAlias: 'm o',
              createdAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );

      // Quoted, because `.` is punctuation in FTS5's query grammar and a bare
      // `M.O.` is a syntax error rather than a search for "M.O.". Every
      // production caller goes through `matchQueryForNames`, which quotes for
      // exactly this reason — a person's name is data, never syntax.
      final hits = await db.searchWikiAliases('"M.O."', 50).get();
      expect(hits, hasLength(1));
      expect(hits.single.canonicalName, 'Maya Okonkwo');

      await (db.delete(db.wikiEntries)..where((w) => w.id.equals(1))).go();

      // Read the index itself, not the join: a join would return nothing
      // simply because the entry is gone, which is true whether or not the
      // postings were cleaned up.
      await db.customStatement(
        "CREATE VIRTUAL TABLE alias_vocab USING fts5vocab(alias_search, 'row')",
      );
      final rows = await db
          .customSelect('SELECT count(*) AS c FROM alias_vocab')
          .getSingle();
      expect(rows.read<int>('c'), 0);
    });
  });

  group('v5 → v6, model choice', () {
    /// A phone running the last build, with voices it has already learned.
    ///
    /// The speaker rows are the point: their samples predate
    /// `speaker_samples.embedding_model_id`, and whether the migration knows
    /// which embedding space those vectors live in decides whether they can
    /// ever be re-clustered.
    Future<InitializedSchema> populatedV5() async {
      final schema = await verifier.schemaAt(5);
      final old = v5.DatabaseAtV5(schema.newConnection());
      const now = 1753000000000;

      await old
          .into(old.recordings)
          .insert(
            v5.RecordingsCompanion.insert(
              id: const Value(1),
              uuid: 'rec-v5',
              title: 'Platform sync',
              startedAt: now,
              kind: 'meeting',
              asrModelId: 'sensevoice-small-int8-2025-09-09',
              effectiveSampleRate: 16000,
              state: 'ready',
            ),
          );
      await old
          .into(old.speakers)
          .insert(
            v5.SpeakersCompanion.insert(
              id: const Value(1),
              uuid: 'spk-v5',
              embedding: Uint8List(768),
              embeddingDim: 192,
              embeddingModelId: 'campplus-sv-en-voxceleb-16k',
              createdAt: now,
              lastSeenAt: now,
            ),
          );
      await old
          .into(old.speakerSamples)
          .insert(
            v5.SpeakerSamplesCompanion.insert(
              speakerId: 1,
              recordingId: 1,
              startMs: 0,
              endMs: 2400,
              embedding: Uint8List(768),
              createdAt: now,
            ),
          );

      await old.close();
      return schema;
    }

    test('an existing sample learns which embedding space it came from',
        () async {
      // The whole reason the column is not left NULL. A sample with no model id
      // reads as "unknown space" and would be skipped by the re-cluster this
      // table exists for — silently, and only for the oldest rows, which are
      // the ones with the most attribution mistakes to correct.
      final schema = await populatedV5();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);

      final sample = await db.select(db.speakerSamples).getSingle();
      expect(sample.embeddingModelId, 'campplus-sv-en-voxceleb-16k');
      expect(sample.embedding, hasLength(768), reason: 'the vector survives');
    });

    test('settings starts empty, which reads as every default', () async {
      final schema = await populatedV5();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);

      expect(await db.select(db.settings).get(), isEmpty);

      // An upgraded install is indistinguishable from a fresh one here: no row
      // means Automatic, so nobody's transcription model changes under them.
      final store = DriftPreferencesStore(db);
      final prefs = await store.read();
      expect(prefs.choiceFor(PreferenceKey.asrModel), const AutomaticChoice());
      expect(prefs.agentBackend, AgentBackend.automatic);
      expect(prefs.retainAudio, isFalse);
    });

    test('a written preference round-trips and replaces itself', () async {
      final schema = await populatedV5();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);

      final store = DriftPreferencesStore(db);
      await store.put(PreferenceKey.cleanupModel, 'qwen3-1.7b-q4-k-m');
      expect(
        (await store.read()).choiceFor(PreferenceKey.cleanupModel),
        const PinnedChoice('qwen3-1.7b-q4-k-m'),
      );

      // Upsert, not append: the primary key is the key.
      await store.put(PreferenceKey.cleanupModel, 'gemma-3-1b-it-q4-k-m');
      expect(await db.select(db.settings).get(), hasLength(1));
      expect(
        (await store.read()).choiceFor(PreferenceKey.cleanupModel),
        const PinnedChoice('gemma-3-1b-it-q4-k-m'),
      );

      await store.remove(PreferenceKey.cleanupModel);
      expect(
        (await store.read()).choiceFor(PreferenceKey.cleanupModel),
        const AutomaticChoice(),
      );
    });
  });

  group('v6 → v7, the summary queue', () {
    Future<InitializedSchema> populatedV6() async {
      final schema = await verifier.schemaAt(6);
      final old = v6.DatabaseAtV6(schema.newConnection());
      await old
          .into(old.recordings)
          .insert(
            v6.RecordingsCompanion.insert(
              id: const Value(1),
              uuid: 'rec-v6',
              title: 'Platform sync',
              startedAt: 1753000000000,
              kind: 'meeting',
              asrModelId: 'sensevoice-small-int8-2025-09-09',
              effectiveSampleRate: 16000,
              state: 'ready',
            ),
          );
      await old.close();
      return schema;
    }

    test('an existing recording arrives with nothing owed', () async {
      // Deliberately not queued. Every recording before this version either
      // has its summary or was made when none could be written, and queueing
      // them all would summarize the whole archive unasked on the first
      // launch after the update.
      final schema = await populatedV6();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);

      final row = await db.select(db.recordings).getSingle();
      expect(row.title, 'Platform sync');
      expect(row.summaryPendingSince, isNull);
      expect(row.summaryAttempts, 0);
    });
  });

  group('v7 → v8, Ask keeps its threads', () {
    Future<InitializedSchema> populatedV7() async {
      final schema = await verifier.schemaAt(7);
      final old = v7.DatabaseAtV7(schema.newConnection());
      await old
          .into(old.recordings)
          .insert(
            v7.RecordingsCompanion.insert(
              id: const Value(1),
              uuid: 'rec-v7',
              title: 'Budget review',
              startedAt: 1753000000000,
              kind: 'meeting',
              asrModelId: 'sensevoice-small-int8-2025-09-09',
              effectiveSampleRate: 16000,
              state: 'ready',
            ),
          );
      await old.close();
      return schema;
    }

    test('the archive is untouched and the history starts empty', () async {
      // Nothing to backfill: before this version a question was gone when the
      // app was, so there is no history an upgrade could have lost.
      final schema = await populatedV7();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);

      final row = await db.select(db.recordings).getSingle();
      expect(row.title, 'Budget review');
      expect(await db.select(db.askThreads).get(), isEmpty);
    });

    test('a thread kept after the upgrade cascades its turns', () async {
      final schema = await populatedV7();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);

      final threads = DriftAskThreadRepository(db);
      final turn = await threads.record(
        const NewAskTurn(
          question: 'When is the budget due?',
          answer: 'Friday.',
          provenance: 'ANSWER · WRITTEN ON THIS DEVICE',
          offDevice: false,
        ),
      );
      await threads.delete(turn.threadId);
      expect(await db.select(db.askTurns).get(), isEmpty);
    });
  });

  group('v8 → v9, audio import', () {
    Future<InitializedSchema> populatedV8() async {
      final schema = await verifier.schemaAt(8);
      final old = v8.DatabaseAtV8(schema.newConnection());
      await old
          .into(old.recordings)
          .insert(
            v8.RecordingsCompanion.insert(
              id: const Value(1),
              uuid: 'rec-v8',
              title: 'Hiring sync',
              startedAt: 1753000000000,
              kind: 'meeting',
              asrModelId: 'sensevoice-small-int8-2025-09-09',
              effectiveSampleRate: 16000,
              state: 'ready',
            ),
          );
      await old.close();
      return schema;
    }

    test('an existing recording reads as recorded in the app', () async {
      // Null is the truth for every row before this version: nothing could be
      // imported until now.
      final schema = await populatedV8();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);

      final row = await db.select(db.recordings).getSingle();
      expect(row.title, 'Hiring sync');
      expect(row.importedFrom, isNull);
    });

    test('an imported recording keeps the name it came with', () async {
      final schema = await populatedV8();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);

      final repository = DriftRecordingRepository(db);
      final imported = await repository.startRecording(
        uuid: 'rec-imported',
        title: 'Interview with Dana',
        startedAt: DateTime.utc(2026, 9, 3, 14),
        asrModelId: 'sensevoice-small-int8-2025-09-09',
        effectiveSampleRate: 44100,
        importedFrom: 'Interview with Dana.m4a',
      );
      expect(imported.importedFrom, 'Interview with Dana.m4a');
      expect((await repository.byUuid('rec-imported'))?.isImported, isTrue);
      expect((await repository.byUuid('rec-v8'))?.isImported, isFalse);
    });
  });

  group('v9 → v10, search by meaning', () {
    // Two recordings, each with a transcript and a summary, written through
    // the v9 schema: what a phone has on disk the day this ships.
    Future<InitializedSchema> populatedV9() async {
      final schema = await verifier.schemaAt(9);
      final old = v9.DatabaseAtV9(schema.newConnection());
      for (final id in [1, 2]) {
        await old
            .into(old.recordings)
            .insert(
              v9.RecordingsCompanion.insert(
                id: Value(id),
                uuid: 'rec-v9-$id',
                title: id == 1 ? 'Platform sync' : 'Design review',
                startedAt: 1759000000000 + id,
                kind: 'meeting',
                asrModelId: 'sensevoice-small-int8-2025-09-09',
                effectiveSampleRate: 16000,
                state: 'ready',
              ),
            );
        for (final idx in [0, 1]) {
          await old
              .into(old.transcriptSegments)
              .insert(
                v9.TranscriptSegmentsCompanion.insert(
                  id: Value(id * 10 + idx),
                  recordingId: id,
                  idx: idx,
                  startMs: idx * 5000,
                  endMs: idx * 5000 + 4000,
                  rawText: 'line $idx of recording $id',
                  source: 'offline',
                ),
              );
        }
        await old
            .into(old.notes)
            .insert(
              v9.NotesCompanion.insert(
                id: Value(id),
                uuid: 'note-v9-$id',
                recordingId: Value(id),
                title: 'Summary',
                body: 'What recording $id was about.',
                kind: 'summary',
                createdAt: 1759000000000,
                updatedAt: 1759000000000,
              ),
            );
      }
      await old.close();
      return schema;
    }

    Future<AppDatabase> upgraded() async {
      final schema = await populatedV9();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);
      return db;
    }

    Future<Map<int, int?>> embeddedAt(AppDatabase db) async => {
      for (final row in await db.select(db.recordings).get())
        row.id: row.embeddedAt,
    };

    Future<void> markEmbedded(AppDatabase db) =>
        db.customStatement('UPDATE recordings SET embedded_at = 1');

    test('every recording arrives owed, and there are no passages', () async {
      // No backfill, on purpose: NULL means owed, and owing the whole archive
      // is the point — the old recordings are what a search is for.
      final db = await upgraded();
      expect(await embeddedAt(db), {1: null, 2: null});
      expect(await db.select(db.passageEmbeddings).get(), isEmpty);
    });

    test('cleaning a segment re-queues its recording and no other', () async {
      final db = await upgraded();
      await markEmbedded(db);
      await db.customStatement(
        "UPDATE transcript_segments SET cleaned_text = 'Line zero.' WHERE id = 10",
      );
      expect(await embeddedAt(db), {1: null, 2: 1});
    });

    test('a new or deleted segment re-queues its recording', () async {
      final db = await upgraded();
      await markEmbedded(db);
      await db.customStatement('DELETE FROM transcript_segments WHERE id = 21');
      expect(await embeddedAt(db), {1: 1, 2: null});

      await markEmbedded(db);
      await db.customStatement(
        'INSERT INTO transcript_segments '
        '(recording_id, idx, start_ms, end_ms, raw_text, is_gap, source) '
        "VALUES (1, 2, 10000, 14000, 'a late line', 0, 'offline')",
      );
      expect(await embeddedAt(db), {1: null, 2: 1});
    });

    test('a rewritten summary and a rename each re-queue', () async {
      final db = await upgraded();
      await markEmbedded(db);
      await db.customStatement(
        "UPDATE notes SET body = 'A better summary.' WHERE id = 2",
      );
      expect(await embeddedAt(db), {1: 1, 2: null});

      await markEmbedded(db);
      await db.customStatement(
        "UPDATE recordings SET title = 'Weekly platform sync' WHERE id = 1",
      );
      expect(await embeddedAt(db), {1: null, 2: 1});
    });

    test('a speaker change does not re-queue: names are not embedded', () async {
      final db = await upgraded();
      await markEmbedded(db);
      await db.customStatement(
        'UPDATE transcript_segments SET confidence = 0.5 WHERE id = 10',
      );
      expect(await embeddedAt(db), {1: 1, 2: 1});
    });

    test('passages cascade when their recording is purged', () async {
      final db = await upgraded();
      for (final id in [1, 2]) {
        await db
            .into(db.passageEmbeddings)
            .insert(
              PassageEmbeddingsCompanion.insert(
                recordingId: id,
                segmentFrom: Value(id * 10),
                segmentTo: Value(id * 10 + 1),
                vector: Uint8List(16),
                dim: 4,
                modelId: 'embeddinggemma-300m-q8-0',
                createdAt: 1,
              ),
            );
      }
      await db.customStatement('DELETE FROM recordings WHERE id = 1');
      final left = await db.select(db.passageEmbeddings).get();
      expect([for (final row in left) row.recordingId], [2]);
    });
  });

  group('v10 → v11, the language a transcript was made in', () {
    Future<AppDatabase> upgraded() async {
      final schema = await verifier.schemaAt(10);
      final old = v10.DatabaseAtV10(schema.newConnection());
      await old
          .into(old.recordings)
          .insert(
            v10.RecordingsCompanion.insert(
              id: const Value(1),
              uuid: 'rec-v10',
              title: 'Vendor review',
              startedAt: 1760000000000,
              kind: 'meeting',
              asrModelId: 'whisper-small-int8',
              effectiveSampleRate: 16000,
              state: 'ready',
            ),
          );
      await old.close();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);
      return db;
    }

    test('every earlier recording reads as detected', () async {
      // Null is the truth for every row before this version: no recogniser
      // could be told a language until the Spoken language setting.
      final db = await upgraded();
      final row = await db.select(db.recordings).getSingle();
      expect(row.title, 'Vendor review');
      expect(row.asrLanguage, isNull);
    });

    test('a new recording keeps the language it was told', () async {
      final db = await upgraded();
      final repository = DriftRecordingRepository(db);
      final told = await repository.startRecording(
        uuid: 'rec-told',
        title: 'Planungsrunde',
        startedAt: DateTime.utc(2026, 10, 21, 9),
        asrModelId: 'whisper-small-int8',
        asrLanguage: 'de',
        effectiveSampleRate: 16000,
      );
      expect(told.asrLanguage, 'de');
      expect((await repository.byUuid('rec-v10'))?.asrLanguage, isNull);
    });
  });

  group('v11 → v12, summary shapes and titles the machine gave', () {
    // One of each kind of row a phone has: never renamed, renamed, imported,
    // and imported from a file whose own name looks like a timestamp.
    const titles = {
      1: (title: '2026-07-21 14:05', importedFrom: null),
      2: (title: 'Kitchen quote', importedFrom: null),
      3: (title: 'Interview with Dana', importedFrom: 'Interview with Dana.m4a'),
      4: (title: '2026-07-20 09:30', importedFrom: '2026-07-20 09:30.m4a'),
      5: (title: '2026-07-21 14:05 with Marek', importedFrom: null),
      6: (title: 'Walk 2026-07-21 14:05', importedFrom: null),
    };

    Future<AppDatabase> upgraded() async {
      final schema = await verifier.schemaAt(11);
      final old = v11.DatabaseAtV11(schema.newConnection());
      for (final MapEntry(key: id, value: row) in titles.entries) {
        await old
            .into(old.recordings)
            .insert(
              v11.RecordingsCompanion.insert(
                id: Value(id),
                uuid: 'rec-v11-$id',
                title: row.title,
                startedAt: 1760000000000 + id,
                kind: 'meeting',
                asrModelId: 'parakeet-tdt-0.6b-ultra-int8',
                effectiveSampleRate: 16000,
                state: 'ready',
                importedFrom: Value(row.importedFrom),
              ),
            );
      }
      await old
          .into(old.notes)
          .insert(
            v11.NotesCompanion.insert(
              uuid: 'note-v11',
              recordingId: const Value(1),
              title: 'Actions',
              body: 'Maya — measure the window',
              kind: 'actionItems',
              createdAt: 1760000000000,
              updatedAt: 1760000000000,
            ),
          );
      // Last, because each insert above re-queues its recording.
      await old.customStatement(
        'UPDATE recordings SET embedded_at = 1760000000999',
      );
      await old.close();
      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);
      return db;
    }

    test('only a timestamp nobody chose may be replaced', () async {
      final db = await upgraded();
      final rows = await db.select(db.recordings).get();
      expect(
        {for (final row in rows) row.id: row.titleIsAuto},
        {1: true, 2: false, 3: false, 4: false, 5: false, 6: false},
      );
      expect(
        {for (final row in rows) row.id: row.title},
        {for (final row in titles.entries) row.key: row.value.title},
      );
    });

    test('no shape is claimed for an earlier summary, and it is kept', () async {
      final db = await upgraded();
      for (final row in await db.select(db.recordings).get()) {
        expect(row.summaryShape, isNull);
      }
      final note = await db.select(db.notes).getSingle();
      expect(note.kind, NoteKind.actionItems);
      expect(note.body, 'Maya — measure the window');
    });

    test('the backfill does not owe the archive to search again', () async {
      final db = await upgraded();
      for (final row in await db.select(db.recordings).get()) {
        expect(row.embeddedAt, 1760000000999);
      }
    });

    test('a summary after the upgrade names only the first', () async {
      final db = await upgraded();
      final repository = DriftRecordingRepository(db);
      for (final id in titles.keys) {
        await repository.replaceSummary(
          id,
          const NewSummary(
            shape: SummaryShape.meeting,
            title: 'Named by the summary',
            prose: 'x',
            generatedBy: 'test-llm',
          ),
        );
      }
      expect(
        [
          for (final row in await db.select(db.recordings).get())
            if (row.title == 'Named by the summary') row.id,
        ],
        [1],
      );
    });
  });

  group('v12 → v13: where a summary was written', () {
    test('one from before was written on the phone, and is kept', () async {
      final schema = await verifier.schemaAt(12);
      final old = v12.DatabaseAtV12(schema.newConnection());
      await old
          .into(old.recordings)
          .insert(
            v12.RecordingsCompanion.insert(
              id: const Value(1),
              uuid: 'rec-v12',
              title: 'Platform sync',
              startedAt: 1760000000000,
              kind: 'meeting',
              asrModelId: 'parakeet-tdt-0.6b-ultra-int8',
              effectiveSampleRate: 16000,
              state: 'ready',
            ),
          );
      await old
          .into(old.notes)
          .insert(
            v12.NotesCompanion.insert(
              uuid: 'note-v12',
              recordingId: const Value(1),
              title: 'Summary',
              body: 'The audit closes on the 23rd.',
              kind: 'summary',
              generatedBy: const Value('gemma-4-e2b'),
              generatedAt: const Value(1760000000500),
              createdAt: 1760000000000,
              updatedAt: 1760000000500,
            ),
          );
      await old.close();

      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);
      final repository = DriftRecordingRepository(db);

      final kept = (await repository.notesOf(1)).single;
      expect(kept.body, 'The audit closes on the 23rd.');
      expect(kept.generatedBy, 'gemma-4-e2b');
      expect(kept.generatedAt?.millisecondsSinceEpoch, 1760000000500);
      expect(kept.generatedOn, isNull);

      // And the next one says where it is from.
      await repository.replaceSummary(
        1,
        const NewSummary(
          shape: SummaryShape.meeting,
          prose: 'The audit closes.',
          generatedBy: 'gpt-5.1',
          generatedOn: 'OpenAI',
        ),
      );
      expect((await repository.notesOf(1)).single.generatedOn, 'OpenAI');
    });
  });

  group('v13 → v14: to-dos that can be ticked off', () {
    Future<AppDatabase> upgraded() async {
      final schema = await verifier.schemaAt(13);
      final old = v13.DatabaseAtV13(schema.newConnection());
      for (final id in [1, 2]) {
        await old
            .into(old.recordings)
            .insert(
              v13.RecordingsCompanion.insert(
                id: Value(id),
                uuid: 'rec-v13-$id',
                title: 'Kitchen wall $id',
                startedAt: 1760000000000 + id,
                kind: 'meeting',
                asrModelId: 'parakeet-tdt-0.6b-ultra-int8',
                effectiveSampleRate: 16000,
                state: 'ready',
                summaryShape: const Value('meeting'),
              ),
            );
        await old
            .into(old.notes)
            .insert(
              v13.NotesCompanion.insert(
                uuid: 'note-v13-$id',
                recordingId: Value(id),
                title: 'To do',
                body: 'Maya — send the measurements\nBuilder — order the window',
                kind: 'actionItems',
                createdAt: 1760000000000,
                updatedAt: 1760000000000,
              ),
            );
      }
      await old.close();

      final db = AppDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 14);
      // migrateAndValidate opens the database directly, bypassing beforeOpen.
      await db.customStatement('PRAGMA foreign_keys = ON');
      return db;
    }

    test('every to-do from before is there, and open', () async {
      // Open is having no row, so there is nothing to backfill.
      final db = await upgraded();
      expect(await db.select(db.doneToDos).get(), isEmpty);
      final repository = DriftRecordingRepository(db);
      for (final id in [1, 2]) {
        final note = (await repository.notesOf(id)).single;
        expect(note.kind, NoteKind.actionItems);
        expect(note.lines, [
          'Maya — send the measurements',
          'Builder — order the window',
        ]);
      }
    });

    test('a tick goes with its recording, and no other does', () async {
      final db = await upgraded();
      for (final id in [1, 2]) {
        await db
            .into(db.doneToDos)
            .insert(
              DoneToDosCompanion.insert(
                recordingId: id,
                lineKey: 'maya — send the measurements',
                doneAt: 1760000001000,
              ),
            );
      }
      await db.customStatement('DELETE FROM recordings WHERE id = 1');
      final left = await db.select(db.doneToDos).get();
      expect([for (final row in left) row.recordingId], [2]);
    });
  });
}
