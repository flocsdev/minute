import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/search/embedding_queue.dart';
import 'package:minute/features/search/embedding_repository.dart';
import 'package:minute/features/search/embedding_service.dart';
import 'package:minute/features/search/vector_index.dart';
import 'package:minute/features/search/vector_math.dart';

/// The queue over a real database: what gets embedded, in what order, what is
/// stored, and what is left owed when something goes wrong.
void main() {
  late AppDatabase db;
  late DriftRecordingRepository library;
  late EmbeddingRepository repository;
  late _FakeEmbedder embedder;

  setUp(() {
    db = AppDatabase.memory();
    library = DriftRecordingRepository(db);
    repository = EmbeddingRepository(db);
    embedder = _FakeEmbedder();
  });

  tearDown(() => db.close());

  Future<int> record(
    String title, {
    required DateTime at,
    List<String> lines = const ['first line', 'second line'],
    String? summary,
    RecordingLifecycle state = RecordingLifecycle.ready,
  }) async {
    final recording = await library.startRecording(
      uuid: 'rec-$title-${at.millisecondsSinceEpoch}',
      title: title,
      startedAt: at,
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    await library.appendSegments(recording.id, [
      for (final (i, line) in lines.indexed)
        NewSegment(
          idx: i,
          start: Duration(seconds: i * 5),
          end: Duration(seconds: i * 5 + 4),
          text: line,
        ),
    ]);
    if (summary != null) {
      await library.upsertNote(
        recordingId: recording.id,
        kind: NoteKind.summary,
        title: title,
        body: summary,
      );
    }
    await library.finishRecording(
      recordingId: recording.id,
      endedAt: at.add(const Duration(minutes: 10)),
      duration: const Duration(minutes: 10),
    );
    await library.setState(recording.id, state);
    return recording.id;
  }

  EmbeddingQueue queue({
    bool canRun = true,
    bool backfill = true,
    void Function() Function(void Function())? preempt,
  }) => EmbeddingQueue(
    repository: repository,
    embedder: embedder,
    canRun: () => canRun,
    backfillAllowed: () async => backfill,
    onPreemptRequested: preempt,
  );

  Future<Map<int, int?>> embeddedAt() async => {
    for (final row in await db.select(db.recordings).get())
      row.id: row.embeddedAt,
  };

  test(
    'embeds every finished recording, newest first, with its title',
    () async {
      final older = await record('Kickoff', at: DateTime(2026, 1, 5));
      final newer = await record(
        'Platform sync',
        at: DateTime(2026, 7, 21),
        summary: 'The review closes on the 23rd.',
      );
      final unfinished = await record(
        'Still cleaning',
        at: DateTime(2026, 7, 22),
        state: RecordingLifecycle.cleaning,
      );

      await queue().drain();

      expect(
        embedder.calls.first.first,
        startsWith('title: Platform sync | text:'),
      );
      final stamps = await embeddedAt();
      expect(stamps[older], isNot(anyOf(isNull, 0)));
      expect(stamps[newer], isNot(anyOf(isNull, 0)));
      expect(stamps[unfinished], isNull, reason: 'only ready recordings');

      final rows = await db.select(db.passageEmbeddings).get();
      expect(
        rows.where((r) => r.recordingId == newer && r.noteId != null),
        hasLength(1),
      );
      for (final row in rows) {
        expect(row.modelId, embeddingGemma300mQ8.embeddingSpace);
        expect(row.dim, embedder.format.storedDim);
        expect(row.vector.lengthInBytes, embedder.format.storedDim * 4);
      }
    },
  );

  test(
    'the backfill waits for the power setting; a new recording does not',
    () async {
      final old = await record('Old', at: DateTime(2026, 1, 5));
      final fresh = await record('Just now', at: DateTime(2026, 7, 21));

      await queue(backfill: false).drain();
      expect((await embeddedAt())[fresh], isNull);

      await queue(backfill: false).drain(only: {fresh});
      final stamps = await embeddedAt();
      expect(stamps[fresh], isNot(anyOf(isNull, 0)));
      expect(stamps[old], isNull);
    },
  );

  test('a summary and the title it brings cost one pass, not two', () async {
    // The order `runTranscriptFollowUp` keeps: the summary, then this.
    final id = await record('2026-07-21 14:05', at: DateTime(2026, 7, 21));
    await library.replaceSummary(
      id,
      const NewSummary(
        shape: SummaryShape.meeting,
        title: 'Moving the pipe',
        prose: 'The pipe moves first.',
        list: (title: 'Decided', items: ['Move the pipe', 'Order the window']),
        toDos: ['Maya — measure it'],
        generatedBy: 'test-llm',
      ),
    );

    await queue().drain(only: {id});
    final calls = embedder.calls.length;
    expect(
      embedder.calls.expand((texts) => texts),
      everyElement(startsWith('title: Moving the pipe | text:')),
    );
    expect(
      (await db.select(db.passageEmbeddings).get()).where(
        (row) => row.noteId != null,
      ),
      hasLength(3),
    );

    await queue().drain(only: {id});
    expect(embedder.calls, hasLength(calls));
  });

  test('a name given later costs its own recording one pass, in the backfill',
      () async {
    final named = await record(
      '2026-07-20 14:05',
      at: DateTime(2026, 7, 20),
      summary: 'The pipe moves first.',
    );
    final other = await record('Platform sync', at: DateTime(2026, 7, 21));
    await queue().drain();
    final before = await embeddedAt();
    embedder.calls.clear();

    await library.nameIfUnnamed(named, 'Moving the pipe');
    final after = await embeddedAt();
    expect(after[named], isNull);
    expect(after[other], before[other]);

    await queue().drain();
    final texts = [for (final call in embedder.calls) ...call];
    expect(texts, isNotEmpty);
    expect(texts, everyElement(startsWith('title: Moving the pipe | text:')));
  });

  test('a recording edited while it was embedded stays owed', () async {
    final id = await record('Platform sync', at: DateTime(2026, 7, 21));
    embedder.beforeReturn = () => db.customStatement(
      "UPDATE transcript_segments SET cleaned_text = 'Edited.' "
      'WHERE recording_id = $id AND idx = 0',
    );

    await queue().drain();

    expect((await embeddedAt())[id], isNull);
    expect(await db.select(db.passageEmbeddings).get(), isEmpty);
  });

  test(
    're-embedding replaces a recording\'s passages rather than adding',
    () async {
      final id = await record('Platform sync', at: DateTime(2026, 7, 21));
      await queue().drain();
      final first = (await db.select(db.passageEmbeddings).get()).length;

      await library.setCleanedText(id, 0, 'First line, cleaned.');
      await queue().drain();

      expect((await db.select(db.passageEmbeddings).get()).length, first);
    },
  );

  test('running out of memory leaves the recording owed and stops', () async {
    final a = await record('A', at: DateTime(2026, 7, 21));
    final b = await record('B', at: DateTime(2026, 7, 20));
    embedder.failWith = FailureKind.outOfMemory;

    await queue().drain();

    expect(embedder.calls, hasLength(1), reason: 'stopped after the first');
    expect(await embeddedAt(), {a: null, b: null});
  });

  test('Record starting stops a drain at the next batch', () async {
    await record(
      'Long',
      at: DateTime(2026, 7, 21),
      lines: [
        for (var i = 0; i < 400; i++)
          'line $i of a long meeting about nothing much',
      ],
    );
    void Function()? fire;
    embedder.beforeReturn = () async => fire?.call();

    await queue(
      preempt: (listener) {
        fire = listener;
        return () => fire = null;
      },
    ).drain();

    expect(embedder.calls, hasLength(1));
    expect(await db.select(db.passageEmbeddings).get(), isEmpty);
    expect((await embeddedAt()).values.single, isNull, reason: 'owed again');
  });

  test('a model or width change drops the old vectors and re-queues', () async {
    final id = await record('Platform sync', at: DateTime(2026, 7, 21));
    await db
        .into(db.passageEmbeddings)
        .insert(
          PassageEmbeddingsCompanion.insert(
            recordingId: id,
            vector: Uint8List(16),
            dim: 4,
            modelId: 'some-older-model',
            createdAt: 1,
          ),
        );
    await db.customStatement('UPDATE recordings SET embedded_at = 5');

    await queue().drain();

    final rows = await db.select(db.passageEmbeddings).get();
    expect(rows.map((r) => r.modelId).toSet(), {
      embeddingGemma300mQ8.embeddingSpace,
    });
  });

  test('coverage counts what is searchable against what could be', () async {
    await record('A', at: DateTime(2026, 7, 21));
    await record('B', at: DateTime(2026, 7, 20));
    final coverage = repository.watchCoverage();

    expect(await coverage.first, const EmbeddingCoverage(indexed: 0, total: 2));
    await queue().drain(only: {1});
    expect(await coverage.first, const EmbeddingCoverage(indexed: 1, total: 2));
  });

  group('the index isolate', () {
    test(
      'finds the nearest passage, and sees new rows without a restart',
      () async {
        final a = await record(
          'Budget',
          at: DateTime(2026, 7, 20),
          lines: ['alpha'],
        );
        await queue().drain();
        final index = IsolatePassageIndex(repository);
        addTearDown(index.dispose);
        final key = embeddingGemma300mQ8.embeddingKey!;

        var found = await index.nearest(
          embedder.vectorFor('alpha'),
          1,
          key: key,
        );
        expect(found.single.passage.recordingId, a);

        final b = await record(
          'Other',
          at: DateTime(2026, 7, 21),
          lines: ['beta'],
        );
        await queue().drain();
        found = await index.nearest(embedder.vectorFor('beta'), 1, key: key);
        expect(found.single.passage.recordingId, b);
        expect(found.single.score, closeTo(1, 1e-5));
      },
    );

    test('skips excluded recordings and other vector spaces', () async {
      final a = await record(
        'Budget',
        at: DateTime(2026, 7, 20),
        lines: ['alpha'],
      );
      await queue().drain();
      final index = IsolatePassageIndex(repository);
      addTearDown(index.dispose);
      final key = embeddingGemma300mQ8.embeddingKey!;

      expect(
        await index.nearest(
          embedder.vectorFor('alpha'),
          3,
          key: key,
          excludeRecordings: {a},
        ),
        isEmpty,
      );
      expect(
        await index.nearest(embedder.vectorFor('alpha'), 3, key: 'other@256'),
        isEmpty,
      );
    });

    test('a deleted index reads as empty, not stale', () async {
      await record('Budget', at: DateTime(2026, 7, 20), lines: ['alpha']);
      await queue().drain();
      final index = IsolatePassageIndex(repository);
      addTearDown(index.dispose);
      final key = embeddingGemma300mQ8.embeddingKey!;
      expect(
        await index.nearest(embedder.vectorFor('alpha'), 1, key: key),
        hasLength(1),
      );

      await repository.deleteIndex();
      expect(
        await index.nearest(embedder.vectorFor('alpha'), 1, key: key),
        isEmpty,
      );
    });
  });
}

/// Deterministic vectors: one axis per distinct word, so a text is nearest
/// itself. Records every call.
class _FakeEmbedder implements DocumentEmbedder {
  final List<List<String>> calls = [];
  FailureKind? failWith;
  Future<void> Function()? beforeReturn;

  @override
  String get modelId => embeddingGemma300mQ8.embeddingSpace!;

  @override
  EmbeddingFormat get format => embeddingGemma300mQ8.embeddingFormat!;

  Float32List vectorFor(String text) {
    final full = Float32List(format.storedDim * 2);
    for (final word in text.toLowerCase().split(RegExp(r'\W+'))) {
      if (word.isEmpty || word == 'title' || word == 'text') continue;
      full[word.hashCode % format.storedDim] += 1;
    }
    full[full.length - 1] = 1e-3; // never zero length
    return toStoredVector(full, format.storedDim);
  }

  @override
  Future<Result<List<Float32List>>> embedDocuments(List<String> texts) async {
    calls.add(texts);
    await beforeReturn?.call();
    if (failWith case final kind?) {
      return Err(AppFailure(kind, 'no'));
    }
    return Ok([
      for (final text in texts)
        vectorFor(text.substring(text.indexOf('| text: ') + 8)),
    ]);
  }
}
