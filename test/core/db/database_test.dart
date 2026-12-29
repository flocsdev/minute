import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/db/embeddings.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';

void main() {
  late AppDatabase db;
  late RecordingRepository repo;

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
  });

  tearDown(() => db.close());

  Future<Recording> newRecording({String uuid = 'r1', int rate = 16000}) =>
      repo.startRecording(
        uuid: uuid,
        title: 'Platform sync',
        startedAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
        asrModelId: 'sensevoice-small-int8-2025-09-09',
        effectiveSampleRate: rate,
      );

  group('sqlite build', () {
    test('FTS5 is compiled in', () async {
      // Everything the agent does in Phase 4 rests on this. If it is not 1,
      // build.yaml or the package:sqlite3 build hook is misconfigured and it
      // is much cheaper to know now.
      final rows = await db
          .customSelect("SELECT sqlite_compileoption_used('ENABLE_FTS5') AS ok")
          .get();
      expect(rows.single.read<int>('ok'), 1);
    });

    test('the sqlite that runs is no older than the one drift_dev checks against',
        () async {
      // build.yaml declares 3.53, the newest version drift_dev knows. An older
      // SQLite at run time is how you ship a query that type-checks and then
      // fails on device; a newer one still runs everything 3.53 accepts.
      final row =
          await db.customSelect('SELECT sqlite_version() AS v').getSingle();
      final parts = row.read<String>('v').split('.').map(int.parse).toList();
      expect(parts[0], 3);
      expect(parts[1], greaterThanOrEqualTo(53));
    });

    test('foreign keys are enforced on the connection', () async {
      final rows = await db.customSelect('PRAGMA foreign_keys').get();
      expect(rows.single.read<int>('foreign_keys'), 1);
    });
  });

  test('a recording counts until it is purged, deleted or not', () async {
    expect(await repo.countIncludingDeleted(), 0);
    final recording = await newRecording();
    await newRecording(uuid: 'r2');
    await repo.softDelete(recording.id);
    expect(await repo.countIncludingDeleted(), 2);
    expect(await repo.watchAll().first, hasLength(1));
  });

  group('schema', () {
    // The version itself, and the fact that it migrates cleanly from every
    // earlier one, are covered in migration_test.dart.
    test('is at version 14', () {
      expect(db.schemaVersion, 14);
    });

    test('the partial index on recordings exists', () async {
      final rows = await db
          .customSelect(
            "SELECT sql FROM sqlite_master WHERE type = 'index' "
            "AND name = 'recordings_started_at'",
          )
          .get();
      expect(rows, hasLength(1));
      expect(rows.single.read<String>('sql'), contains('WHERE deleted_at IS NULL'));
    });

    test('both segment indexes exist', () async {
      final rows = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' "
            "AND tbl_name = 'transcript_segments'",
          )
          .get();
      final names = rows.map((r) => r.read<String>('name')).toSet();
      expect(names, containsAll(['segments_recording_idx', 'segments_recording_start']));
    });

    test('the segment text column is named "raw_text" in SQL', () async {
      // Renamed from `text` in schema v2. A SQL column called `text` makes
      // `drift_dev schema generate` emit a Dart field that collides with
      // `Table.text()`, which breaks the generated migration snapshots — see
      // test/db/generated_migrations/README.md. The FTS5 tables in
      // docs/eng/05-data-layer.md §3 should name this column, not `text`.
      final rows = await db
          .customSelect(
            "SELECT name FROM pragma_table_info('transcript_segments')",
          )
          .get();
      final names = rows.map((r) => r.read<String>('name')).toSet();
      expect(names, contains('raw_text'));
      expect(names, isNot(contains('text')));
    });
  });

  group('recordings', () {
    test('a new recording starts in the recording state', () async {
      final rec = await newRecording();
      expect(rec.state, RecordingLifecycle.recording);
      expect(rec.kind, RecordingKind.meeting);
      expect(rec.duration, Duration.zero);
      expect(rec.audioRetained, isFalse);
    });

    test('uuid is unique', () async {
      await newRecording();
      await expectLater(newRecording(), throwsA(isA<Exception>()));
    });

    test('timestamps keep millisecond precision', () async {
      final started = DateTime.fromMillisecondsSinceEpoch(1764000000123);
      final rec = await repo.startRecording(
        uuid: 'ms',
        title: 'x',
        startedAt: started,
        asrModelId: 'm',
        effectiveSampleRate: 16000,
      );
      final read = await repo.byId(rec.id);
      expect(read?.startedAt.millisecondsSinceEpoch, 1764000000123);
    });

    test('wasResampled reflects the effective rate, not the requested one',
        () async {
      expect((await newRecording(uuid: 'a')).wasResampled, isFalse);
      expect((await newRecording(uuid: 'b', rate: 48000)).wasResampled, isTrue);
    });

    test('the effective sample rate can be corrected after the fact', () async {
      final rec = await newRecording();
      await repo.updateEffectiveSampleRate(rec.id, 48000);
      expect((await repo.byId(rec.id))?.effectiveSampleRate, 48000);
    });

    test('finishing writes the duration and leaves segments alone', () async {
      final rec = await newRecording();
      await repo.appendSegments(rec.id, [
        const NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 2),
          text: 'hello',
        ),
      ]);
      await repo.finishRecording(
        recordingId: rec.id,
        endedAt: DateTime.fromMillisecondsSinceEpoch(1764000060000),
        duration: const Duration(seconds: 60),
      );

      final read = await repo.byId(rec.id);
      expect(read?.duration, const Duration(seconds: 60));
      expect(await repo.segmentsOf(rec.id), hasLength(1));
    });

    test('a failed recording keeps its transcript', () async {
      final rec = await newRecording();
      await repo.appendSegments(rec.id, [
        const NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 1),
          text: 'partial',
        ),
      ]);
      await repo.markFailed(rec.id, 'The model could not be loaded.');

      final read = await repo.byId(rec.id);
      expect(read?.state, RecordingLifecycle.failed);
      expect(read?.errorMessage, 'The model could not be loaded.');
      expect(await repo.segmentsOf(rec.id), hasLength(1));
    });
  });

  group('segments', () {
    test('are returned in index order regardless of insert order', () async {
      final rec = await newRecording();
      await repo.appendSegments(rec.id, [
        const NewSegment(
          idx: 2,
          start: Duration(seconds: 4),
          end: Duration(seconds: 6),
          text: 'third',
        ),
        const NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 2),
          text: 'first',
        ),
        const NewSegment(
          idx: 1,
          start: Duration(seconds: 2),
          end: Duration(seconds: 4),
          text: 'second',
        ),
      ]);

      final segments = await repo.segmentsOf(rec.id);
      expect(segments.map((s) => s.text), ['first', 'second', 'third']);
      expect(segments.first.start, Duration.zero);
      expect(segments.last.end, const Duration(seconds: 6));
    });

    test('displayText prefers cleaned text when present', () async {
      final rec = await newRecording();
      await repo.appendSegments(rec.id, [
        const NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 1),
          text: 'um so the audit',
        ),
      ]);
      final raw = (await repo.segmentsOf(rec.id)).single;
      expect(raw.displayText, 'um so the audit');

      await (db.update(db.transcriptSegments)
            ..where((t) => t.id.equals(raw.id)))
          .write(const TranscriptSegmentsCompanion(
            cleanedText: Value('So, the audit.'),
          ));

      expect((await repo.segmentsOf(rec.id)).single.displayText,
          'So, the audit.');
    });

    test('lastSegmentIndex is -1 before anything is written', () async {
      final rec = await newRecording();
      expect(await repo.lastSegmentIndex(rec.id), -1);
    });

    test('lastSegmentIndex tracks the highest index written', () async {
      final rec = await newRecording();
      await repo.appendSegments(rec.id, [
        const NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 1),
          text: 'a',
        ),
        const NewSegment(
          idx: 1,
          start: Duration(seconds: 1),
          end: Duration(seconds: 2),
          text: 'b',
        ),
      ]);
      expect(await repo.lastSegmentIndex(rec.id), 1);
    });

    test('appending an empty list is a no-op', () async {
      final rec = await newRecording();
      await repo.appendSegments(rec.id, []);
      expect(await repo.segmentsOf(rec.id), isEmpty);
    });

    test('a gap segment records the hole without pretending to be speech',
        () async {
      final rec = await newRecording();
      await repo.appendSegments(rec.id, [
        const NewSegment(
          idx: 0,
          start: Duration(seconds: 10),
          end: Duration(seconds: 134),
          text: '',
          isGap: true,
        ),
      ]);
      final gap = (await repo.segmentsOf(rec.id)).single;
      expect(gap.isGap, isTrue);
      expect(gap.length, const Duration(seconds: 124));
    });

    test('deleting a recording cascades to its segments', () async {
      final rec = await newRecording();
      await repo.appendSegments(rec.id, [
        const NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 1),
          text: 'x',
        ),
      ]);
      await (db.delete(db.recordings)..where((r) => r.id.equals(rec.id))).go();

      final remaining = await db.select(db.transcriptSegments).get();
      expect(remaining, isEmpty);
    });

    test('a segment cannot reference a recording that does not exist',
        () async {
      await expectLater(
        repo.appendSegments(999, [
          const NewSegment(
            idx: 0,
            start: Duration.zero,
            end: Duration(seconds: 1),
            text: 'orphan',
          ),
        ]),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('watchAll', () {
    test('emits newest first with segment counts', () async {
      final older = await repo.startRecording(
        uuid: 'older',
        title: 'Older',
        startedAt: DateTime.fromMillisecondsSinceEpoch(1000),
        asrModelId: 'm',
        effectiveSampleRate: 16000,
      );
      await repo.startRecording(
        uuid: 'newer',
        title: 'Newer',
        startedAt: DateTime.fromMillisecondsSinceEpoch(2000),
        asrModelId: 'm',
        effectiveSampleRate: 16000,
      );
      await repo.appendSegments(older.id, [
        const NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 1),
          text: 'a',
        ),
        const NewSegment(
          idx: 1,
          start: Duration(seconds: 1),
          end: Duration(seconds: 2),
          text: 'b',
        ),
      ]);

      final summaries = await repo.watchAll().first;
      expect(summaries.map((s) => s.recording.title), ['Newer', 'Older']);
      expect(summaries.map((s) => s.segmentCount), [0, 2]);
    });

    test('carries the first sentence of the summary, and counts turns as '
        'before', () async {
      final rec = await newRecording();
      await repo.appendSegments(rec.id, [
        for (var i = 0; i < 3; i++)
          NewSegment(
            idx: i,
            start: Duration(seconds: i),
            end: Duration(seconds: i + 1),
            text: 'a',
          ),
      ]);
      final gists = <String?>[];
      final sub = repo.watchAll().listen((s) => gists.add(s.single.gist));
      addTearDown(sub.cancel);
      await pumpEventQueue();

      for (final kind in [NoteKind.userNote, NoteKind.actionItems]) {
        await repo.upsertNote(
          recordingId: rec.id,
          kind: kind,
          title: kind.name,
          body: 'Not this. Nor this.',
        );
      }
      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.summary,
        title: 'Summary',
        body: 'The wall comes out first. ${'And so on. ' * 100}',
      );
      await pumpEventQueue();

      expect(gists.first, isNull);
      expect(gists.last, 'The wall comes out first.');
      expect((await repo.watchAll().first).single.segmentCount, 3);
    });

    test('counts the people in it, each once, and whoever is told apart '
        'later', () async {
      final rec = await newRecording();
      final people = [
        for (final name in ['Maya', 'Devrim'])
          await repo.enrollSpeaker(
            name: name,
            embedding: Float32List(4),
            embeddingModelId: 'm',
          ),
      ];
      await repo.appendSegments(rec.id, [
        for (var i = 0; i < 5; i++)
          NewSegment(
            idx: i,
            start: Duration(seconds: i),
            end: Duration(seconds: i + 1),
            text: 'a',
          ),
      ]);
      final counts = <int>[];
      final sub = repo
          .watchAll()
          .listen((s) => counts.add(s.single.speakerCount));
      addTearDown(sub.cancel);
      await pumpEventQueue();
      expect(counts.last, 0, reason: 'nobody was identified');

      Future<void> heard(int idx, int speakerId) => repo.attributeSegment(
        recordingId: rec.id,
        idx: idx,
        speakerId: speakerId,
      );
      await heard(0, people.first);
      await heard(1, people.first);
      await pumpEventQueue();
      expect(counts.last, 1);
      await heard(2, people.last);
      await pumpEventQueue();
      expect(counts.last, 2);
      expect((await repo.watchAll().first).single.segmentCount, 5);
    });

    test('excludes soft-deleted recordings', () async {
      final rec = await newRecording();
      expect(await repo.watchAll().first, hasLength(1));

      await repo.softDelete(rec.id);
      expect(await repo.watchAll().first, isEmpty);
    });

    test('re-emits when a segment is appended', () async {
      final rec = await newRecording();
      final emissions = <int>[];
      final sub = repo
          .watchAll()
          .listen((s) => emissions.add(s.single.segmentCount));

      await pumpEventQueue();
      await repo.appendSegments(rec.id, [
        const NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 1),
          text: 'live',
        ),
      ]);
      await pumpEventQueue();
      await sub.cancel();

      expect(emissions, containsAllInOrder([0, 1]));
    });
  });

  group('deleting', () {
    late Directory home;

    setUp(() => home = Directory.systemTemp.createTempSync('minute_audio'));
    tearDown(() {
      if (home.existsSync()) home.deleteSync(recursive: true);
    });

    /// The cutoff of the launch after everything these tests delete.
    DateTime nextLaunch() => DateTime.now().add(const Duration(seconds: 1));

    /// A recording with something in every table that hangs off it.
    Future<Recording> fullRecording(String uuid) async {
      final rec = await newRecording(uuid: uuid);
      await repo.appendSegments(rec.id, [
        NewSegment(
          idx: 0,
          start: Duration.zero,
          end: const Duration(seconds: 1),
          text: 'the $uuid audit closes thursday',
        ),
      ]);
      final segment = (await repo.segmentsOf(rec.id)).single;
      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.summary,
        title: 'Summary',
        body: 'The audit closes on Thursday.',
        generatedBy: 'gemma',
      );
      final voice = Float32List.fromList([1, 0, 0]);
      final speaker = await repo.enrollSpeaker(
        name: 'Maya',
        embedding: voice,
        embeddingModelId: 'campplus',
      );
      await repo.recordSpeakerSample(
        speakerId: speaker,
        recordingId: rec.id,
        start: Duration.zero,
        end: const Duration(seconds: 1),
        embedding: voice,
        embeddingModelId: 'campplus',
      );
      await db
          .into(db.passageEmbeddings)
          .insert(
            PassageEmbeddingsCompanion.insert(
              recordingId: rec.id,
              segmentFrom: Value(segment.id),
              segmentTo: Value(segment.id),
              vector: encodeEmbedding(voice),
              dim: 3,
              modelId: 'embedder',
              createdAt: 0,
            ),
          );
      final entry = await db
          .into(db.wikiEntries)
          .insert(
            WikiEntriesCompanion.insert(
              uuid: 'wiki-$uuid',
              kind: WikiKind.topic,
              canonicalName: 'Audit $uuid',
              slug: 'audit-$uuid',
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      await db
          .into(db.wikiLinks)
          .insert(
            WikiLinksCompanion.insert(
              entryId: entry,
              recordingId: Value(rec.id),
              segmentId: Value(segment.id),
              occurredAt: 0,
              createdAt: 0,
            ),
          );

      final audio = Directory('${home.path}/$uuid')..createSync();
      File('${audio.path}/chunk-0000.wav').writeAsBytesSync([1, 2, 3]);
      await repo.finishRecording(
        recordingId: rec.id,
        endedAt: DateTime.fromMillisecondsSinceEpoch(1764000001000),
        duration: const Duration(seconds: 1),
        audioPath: audio.path,
        audioBytes: 3,
        audioRetained: true,
      );
      return rec;
    }

    /// Rows per table that still belong to [id].
    Future<Map<String, int>> rowsOf(int id) async => {
      for (final table in [
        'transcript_segments',
        'notes',
        'speaker_samples',
        'passage_embeddings',
        'wiki_links',
      ])
        table:
            (await db
                    .customSelect(
                      'SELECT COUNT(*) AS n FROM $table '
                      'WHERE recording_id = ?',
                      variables: [Variable.withInt(id)],
                    )
                    .getSingle())
                .read<int>('n'),
    };

    test('restore brings the recording back whole', () async {
      final rec = await fullRecording('a');
      await repo.setState(rec.id, RecordingLifecycle.ready);
      await repo.markSummaryPending(rec.id);
      final before = await rowsOf(rec.id);
      await repo.softDelete(rec.id);
      expect(await repo.watchAll().first, isEmpty);
      expect(await repo.pendingSummaries(), isEmpty);

      await repo.restore(rec.id);

      final back = (await repo.watchAll().first).single;
      expect(back.recording.id, rec.id);
      expect(back.recording.audioBytes, 3);
      expect(await rowsOf(rec.id), before);
      expect(Directory('${home.path}/a').existsSync(), isTrue);
      expect(
        await repo.pendingSummaries(),
        hasLength(1),
        reason: 'the summary it was owed is still owed',
      );
    });

    test('a purge removes the row, all it holds, and the audio', () async {
      final kept = await fullRecording('kept');
      final gone = await fullRecording('gone');
      expect((await rowsOf(gone.id)).values, everyElement(1));
      await repo.softDelete(gone.id);

      await repo.purgeDeleted(deletedBefore: nextLaunch(), audioHome: home);

      expect(await repo.byId(gone.id), isNull);
      expect((await rowsOf(gone.id)).values, everyElement(0));
      expect(Directory('${home.path}/gone').existsSync(), isFalse);

      expect((await repo.watchAll().first).single.recording.id, kept.id);
      expect((await rowsOf(kept.id)).values, everyElement(1));
      expect(
        File('${home.path}/kept/chunk-0000.wav').existsSync(),
        isTrue,
      );
      expect(home.existsSync(), isTrue);
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
    });

    test('what was deleted since the launch is left for its Undo', () async {
      final launchedAt = DateTime.now().subtract(const Duration(minutes: 1));
      final rec = await fullRecording('a');
      await repo.softDelete(rec.id);

      await repo.purgeDeleted(deletedBefore: launchedAt, audioHome: home);

      expect(await repo.byId(rec.id), isNotNull);
      expect(Directory('${home.path}/a').existsSync(), isTrue);
    });

    test('finds the audio of a recording the app died in', () async {
      // No path on the row: it is written when a recording ends.
      final rec = await newRecording(uuid: 'cut-off');
      Directory('${home.path}/cut-off').createSync();
      await repo.softDelete(rec.id);

      await repo.purgeDeleted(deletedBefore: nextLaunch(), audioHome: home);

      expect(await repo.byId(rec.id), isNull);
      expect(Directory('${home.path}/cut-off').existsSync(), isFalse);
    });

    test('audio that will not go keeps its row for the next launch', () async {
      final rec = await fullRecording('stuck');
      await repo.softDelete(rec.id);
      // A directory nothing may be removed from.
      await Process.run('chmod', ['500', '${home.path}/stuck']);
      addTearDown(
        () => Process.run('chmod', ['700', '${home.path}/stuck']),
      );

      await repo.purgeDeleted(deletedBefore: nextLaunch(), audioHome: home);
      expect(await repo.byId(rec.id), isNotNull);

      await Process.run('chmod', ['700', '${home.path}/stuck']);
      await repo.purgeDeleted(deletedBefore: nextLaunch(), audioHome: home);
      expect(await repo.byId(rec.id), isNull);
      expect(Directory('${home.path}/stuck').existsSync(), isFalse);
    });
  });
}
