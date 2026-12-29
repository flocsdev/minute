import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import 'connection.dart';
import 'schema_versions.dart';
import 'tables/ask_threads.dart';
import 'tables/corrections.dart';
import 'tables/done_to_dos.dart';
import 'tables/models.dart';
import 'tables/notes.dart';
import 'tables/passage_embeddings.dart';
import 'tables/recordings.dart';
import 'tables/settings.dart';
import 'tables/speaker_samples.dart';
import 'tables/speakers.dart';
import 'tables/transcript_segments.dart';
import 'tables/wiki_aliases.dart';
import 'tables/wiki_entries.dart';
import 'tables/wiki_links.dart';
import 'tables/wiki_suggestions.dart';

export 'tables/ask_threads.dart';
export 'tables/corrections.dart';
export 'tables/done_to_dos.dart';
export 'tables/models.dart';
export 'tables/notes.dart';
export 'tables/passage_embeddings.dart';
export 'tables/recordings.dart';
export 'tables/settings.dart';
export 'tables/speaker_samples.dart';
export 'tables/speakers.dart';
export 'tables/transcript_segments.dart';
export 'tables/wiki_aliases.dart';
export 'tables/wiki_entries.dart';
export 'tables/wiki_links.dart';
export 'tables/wiki_suggestions.dart';

part 'database.g.dart';

/// The store. There is no server and no file-based archive — this is all of it.
///
/// The sixteen tables of `docs/eng/05-data-layer.md` §2. Another one arrives
/// with the feature that needs it, as a numbered migration step with a
/// committed schema dump.
///
/// `search.drift` carries the FTS5 layer — four virtual tables, the views that
/// feed three of them, twelve triggers, and the typed queries the agent's tools
/// run. It is a `.drift` file rather than Dart because `bm25()` and `snippet()`
/// have no Dart query-builder equivalent, and because `build.yaml`'s `fts5`
/// module is what type-checks them at generation time instead of at runtime on
/// a user's phone.
@DriftDatabase(
  tables: [
    Recordings,
    TranscriptSegments,
    Notes,
    Corrections,
    Models,
    Settings,
    Speakers,
    SpeakerSamples,
    WikiEntries,
    WikiAliases,
    WikiLinks,
    WikiSuggestions,
    AskThreads,
    AskTurns,
    PassageEmbeddings,
    DoneToDos,
  ],
  include: {'search.drift', 'embeddings.drift'},
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// Opens a throwaway in-memory database. Tests only.
  AppDatabase.memory() : super(NativeDatabase.memory(setup: applyPragmas));

  @override
  int get schemaVersion => 14;

  /// Closing twice is closing once, and both callers wait for the same end.
  ///
  /// The provider that owns the database closes it when it is disposed and
  /// waits for nothing. A restore has to know that it is over before it moves
  /// the file (`lib/app/minute_root.dart`).
  @override
  Future<void> close() => _closed;

  late final Future<void> _closed = super.close();

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    // Generated from the committed dumps in `drift_schemas/`. Regenerate with
    //
    //   dart run drift_dev schema dump lib/core/db/database.dart drift_schemas/
    //   dart run drift_dev schema steps drift_schemas/ lib/core/db/schema_versions.dart
    //   dart run drift_dev schema generate --data-classes --companions \
    //       drift_schemas/ test/db/generated_migrations/
    //
    // Both flags on the third command are required and neither is the default.
    // Without them the generator emits table definitions only, and every
    // migration test that writes rows through an old schema — which is all the
    // ones that would catch data loss — stops compiling.
    //
    // The steps command needs `from<N-1>To<N>` to already exist in this file's
    // `stepByStep` call, and this file needs the step the command generates.
    // Break the cycle by commenting the new step out, running all three, then
    // restoring it.
    //
    // and commit all three outputs. There is no rollback for a binary in the
    // field, so the migration tests are what stands between a schema change and
    // destroyed user data (decision D4).
    onUpgrade: stepByStep(
      // Phase 3a. Three new tables, one index, and one column rename.
      //
      // The rename is not cosmetic: `transcript_segments.text` generated a
      // Dart member that collided with drift's own `Table.text()` builder in
      // `schema steps` output, which made the generated migration file fail to
      // compile — see the note on `TranscriptSegments.rawText`. It is an
      // `ALTER TABLE RENAME COLUMN`, so the data moves with the column and no
      // transcript is rewritten.
      from1To2: (m, schema) async {
        await m.renameColumn(
          schema.transcriptSegments,
          'text',
          schema.transcriptSegments.rawText,
        );
        await m.createTable(schema.notes);
        await m.createTable(schema.corrections);
        await m.createTable(schema.models);
        await m.createIndex(schema.notesRecordingKind);
      },
      // Phase 3b. Two new tables, one nullable FK column on an existing one,
      // three indexes. The column is added with `SET NULL` rather than
      // `CASCADE`: deleting a speaker must never delete what they said.
      from2To3: (m, schema) async {
        await m.createTable(schema.speakers);
        await m.createTable(schema.speakerSamples);
        await m.addColumn(
          schema.transcriptSegments,
          schema.transcriptSegments.speakerId,
        );
        await m.createIndex(schema.segmentsSpeaker);
        await m.createIndex(schema.speakerSamplesSpeaker);
        await m.createIndex(schema.speakerSamplesRecording);
      },
      // Phase 4. The search layer: one table, one view, three FTS5 virtual
      // tables, nine triggers, and — the part that is easy to leave out and
      // impossible to notice — a backfill.
      //
      // A fresh install indexes as it writes, because the triggers are in place
      // before the first segment lands. An upgraded install has an archive that
      // predates the triggers entirely, and creating an empty index over it
      // leaves every existing recording unfindable while every new one works.
      // That failure passes every test written against a fresh database, which
      // is exactly the shape of bug that reaches a user.
      //
      // `rebuild` is the FTS5 command for it: it re-reads the content source
      // and repopulates from scratch. For `segment_search` the source is the
      // view, so the coalesce is applied and already-cleaned segments index
      // their cleaned text rather than the recognizer's raw output.
      from3To4: (m, schema) async {
        await m.create(schema.wikiEntries);
        await m.create(schema.wikiEntriesKindSlug);
        await m.create(schema.wikiEntriesSpeaker);

        await m.create(schema.segmentContent);
        await m.create(schema.noteContent);
        await m.create(schema.wikiContent);
        await m.create(schema.segmentSearch);
        await m.create(schema.noteSearch);
        await m.create(schema.wikiSearch);

        await m.create(schema.segmentsAi);
        await m.create(schema.segmentsAd);
        await m.create(schema.segmentsAu);
        await m.create(schema.notesAi);
        await m.create(schema.notesAd);
        await m.create(schema.notesAu);
        await m.create(schema.wikiAi);
        await m.create(schema.wikiAd);
        await m.create(schema.wikiAu);

        // wiki_entries is new and therefore empty; it is rebuilt anyway so the
        // three tables cannot drift apart the day one of them stops being new.
        for (final table in const [
          'segment_search',
          'note_search',
          'wiki_search',
        ]) {
          await m.database.customStatement(
            "INSERT INTO $table($table) VALUES('rebuild')",
          );
        }
      },
      // Phase 5. What turns `wiki_entries` from a table nothing writes into an
      // index: the other names an entry answers to, the places it was
      // mentioned, and the questions the resolver was not confident enough to
      // answer by itself.
      //
      // `recordings.indexedAt` is the indexer's work queue. It is added
      // nullable with no backfill, and that is correct rather than lazy: NULL
      // means "never indexed", which is true of every recording that existed
      // before this migration ran.
      from4To5: (m, schema) async {
        await m.createTable(schema.wikiAliases);
        await m.createTable(schema.wikiLinks);
        await m.createTable(schema.wikiSuggestions);
        await m.createIndex(schema.wikiAliasesEntry);
        await m.createIndex(schema.wikiLinksEntryTime);
        await m.createIndex(schema.wikiLinksRecording);
        await m.createIndex(schema.wikiSuggestionsStatus);
        await m.createIndex(schema.wikiSuggestionsPair);

        await m.addColumn(schema.recordings, schema.recordings.indexedAt);

        await m.create(schema.aliasSearch);
        await m.create(schema.aliasesAi);
        await m.create(schema.aliasesAd);
        await m.create(schema.aliasesAu);

        // Empty on every path that reaches here — `wiki_aliases` was created
        // three statements ago. Rebuilt anyway, for the reason from3To4 gives
        // about wiki_search: the day this table stops being new, the person
        // adding the migration that populates it should not also have to
        // remember to add the backfill.
        await m.database.customStatement(
          "INSERT INTO alias_search(alias_search) VALUES('rebuild')",
        );
      },
      // Model choice. One new table and one new column, and the column is the
      // half that needs care.
      //
      // `settings` is created empty and stays empty until a user picks
      // something — every preference reads as Automatic from an absent row, so
      // there is nothing to backfill and nothing changes behaviour on upgrade.
      //
      // `speaker_samples.embedding_model_id` is different. It is added nullable
      // because the rows already exist, but leaving it NULL would be a lie:
      // every one of those embeddings *was* produced by a known extractor, the
      // one recorded on its speaker. NULL would read as "unknown space", and
      // the re-cluster this table exists for would skip exactly the rows that
      // predate the column — the oldest ones, which is to say the ones with the
      // most attribution mistakes to correct.
      from5To6: (m, schema) async {
        await m.createTable(schema.settings);
        await m.addColumn(
          schema.speakerSamples,
          schema.speakerSamples.embeddingModelId,
        );
        await m.database.customStatement(
          'UPDATE speaker_samples SET embedding_model_id = ('
          'SELECT s.embedding_model_id FROM speakers s '
          'WHERE s.id = speaker_samples.speaker_id)',
        );
      },
      // The summary work queue. Both columns arrive empty on purpose: a
      // recording made before this version either has its summary already or
      // was made when none could be written, and queueing every one of them
      // would spend the first launch after the update summarizing the whole
      // archive in the background without being asked.
      from6To7: (m, schema) async {
        await m.addColumn(schema.recordings, schema.recordings.summaryPendingSince);
        await m.addColumn(schema.recordings, schema.recordings.summaryAttempts);
      },
      // Ask keeps its threads. Two new tables and nothing else touched: there
      // was no history before this version, so there is nothing to backfill.
      from7To8: (m, schema) async {
        await m.createTable(schema.askThreads);
        await m.createIndex(schema.askThreadsUpdatedAt);
        await m.createTable(schema.askTurns);
        await m.createIndex(schema.askTurnsThreadPosition);
      },
      // Audio import. One nullable column: every recording made before this
      // version was recorded in the app, which is exactly what null says.
      from8To9: (m, schema) async {
        await m.addColumn(schema.recordings, schema.recordings.importedFrom);
      },
      // Search by meaning. One table, one column, seven triggers — and no
      // backfill, on purpose. `embedded_at` NULL means "owed", which is true
      // of every recording that exists: owing the whole archive is the point,
      // since the old recordings are what a search is for. Nothing is spent
      // until the model is downloaded, so an install that never opts in pays
      // only for an empty table (`docs/eng/11-semantic-search-plan.md` §2).
      from9To10: (m, schema) async {
        await m.createTable(schema.passageEmbeddings);
        await m.createIndex(schema.passageEmbeddingsRecording);
        await m.createIndex(schema.passageEmbeddingsModel);
        await m.addColumn(schema.recordings, schema.recordings.embeddedAt);
        await m.create(schema.embedSegmentsAi);
        await m.create(schema.embedSegmentsAd);
        await m.create(schema.embedSegmentsAu);
        await m.create(schema.embedNotesAi);
        await m.create(schema.embedNotesAd);
        await m.create(schema.embedNotesAu);
        await m.create(schema.embedRecordingsTitle);
      },
      // Transcribe again (docs/eng/14-retranscribe-plan.md). One nullable
      // column: what language the recogniser was told, null for detected —
      // which is what every earlier row was.
      from10To11: (m, schema) async {
        await m.addColumn(schema.recordings, schema.recordings.asrLanguage);
      },
      // Summary shapes, and titles from the summary. Two columns, and one of
      // them needs a backfill.
      //
      // `summary_shape` arrives null: every earlier summary was written as if
      // the recording were a meeting, which says nothing about what it was.
      //
      // `title_is_auto` arrives false, the safe answer — a title a person chose
      // must never be replaced. The rows it is false *about* are the ones still
      // called by their timestamp, and those are recognisable: nobody types
      // `2026-07-21 14:05` as a name. Imports are left alone whatever they are
      // called, because the name came with the file.
      from11To12: (m, schema) async {
        await m.addColumn(schema.recordings, schema.recordings.titleIsAuto);
        await m.addColumn(schema.recordings, schema.recordings.summaryShape);
        await m.database.customStatement(
          'UPDATE recordings SET title_is_auto = 1 '
          'WHERE imported_from IS NULL AND title GLOB '
          "'[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] "
          "[0-9][0-9]:[0-9][0-9]'",
        );
      },
      // Summaries written online (M37). One nullable column: where the model
      // that wrote a note ran, null for this phone. True of every earlier row,
      // because nothing online wrote one before this column existed.
      from12To13: (m, schema) async {
        await m.addColumn(schema.notes, schema.notes.generatedOn);
      },
      // To-dos that can be ticked off (D17). One table, and no backfill:
      // nobody could say one was done before this version, so every to-do in
      // the archive arrives open. *Mark all as done* is for that backlog, and
      // is a person's to press.
      from13To14: (m, schema) async {
        await m.createTable(schema.doneToDos);
      },
    ),
    beforeOpen: (details) async {
      // Per-connection, so `setup` in connection.dart is not sufficient.
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
