import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/agent/answer_sources.dart';
import 'package:minute/features/agent/archive_paths.dart';
import 'package:minute/features/agent/archive_repository.dart';
import 'package:minute/features/agent/cited_answer.dart';
import 'package:minute/features/library/recording_repository.dart';

/// Where a citation leads, over the archive the model was shown and through the
/// document it was shown it in.
void main() {
  late AppDatabase db;
  late RecordingRepository library;
  late ArchiveRepository archive;

  setUp(() {
    db = AppDatabase.memory();
    library = DriftRecordingRepository(db);
    archive = ArchiveRepository(db);
  });

  tearDown(() => db.close());

  /// A recording with a summary, a to-do and three things said.
  /// 1 title, 2 facts, 3-4 summary, 5-6 to-dos, 7 transcript, 8-10 the talk.
  Future<int> record(String title, {int day = 21, bool summary = true}) async {
    final recording = await library.startRecording(
      uuid: '$title-$day',
      title: title,
      startedAt: DateTime(2026, 7, day, 14, 5),
      asrModelId: 'm',
      effectiveSampleRate: 16000,
    );
    for (final (index, said) in ['Oak.', 'Two weeks.', 'Done.'].indexed) {
      await db
          .into(db.transcriptSegments)
          .insert(
            TranscriptSegmentsCompanion.insert(
              recordingId: recording.id,
              idx: index,
              startMs: index * 60000 + 400,
              endMs: index * 60000 + 9000,
              rawText: said,
              source: SegmentSource.offline,
            ),
          );
    }
    if (summary) {
      await library.upsertNote(
        recordingId: recording.id,
        kind: NoteKind.summary,
        title: 'Summary',
        body: 'The wall comes out.',
        generatedBy: 'model',
      );
      await library.upsertNote(
        recordingId: recording.id,
        kind: NoteKind.actionItems,
        title: 'To do',
        body: 'Book the plumber',
        generatedBy: 'model',
      );
    }
    return recording.id;
  }

  var rendered = <int>[];
  setUp(() => rendered = []);

  Future<AnswerSources> sourcesOf(String answer, {DateTime? askedAt}) async =>
      resolveSources(
        CitedAnswer.of(answer).citations,
        askedAt: askedAt ?? DateTime.now().add(const Duration(seconds: 1)),
        names: await ArchiveNames.read(db),
        documentOf: (id) async {
          rendered.add(id);
          final path = await archive.recordingPath(id);
          return path == null ? null : archive.document(parseArchivePath(path));
        },
      );

  Future<AnswerSource> sourceOf(String path, {DateTime? askedAt}) async =>
      (await sourcesOf('Yes ($path).', askedAt: askedAt)).sources.single;

  const kitchen = '/recordings/2026-07-21/kitchen-renovation.md';

  test('a line that was said leads to that moment', () async {
    final id = await record('Kitchen renovation');
    final source = await sourceOf('$kitchen:9') as RecordingSource;
    expect(source.recording.id, id);
    expect(source.recording.title, 'Kitchen renovation');
    expect(source.said?.startMs, 60400);
    expect(source.note, isNull);
  });

  test('a line of the summary leads to the summary', () async {
    await record('Kitchen renovation');
    expect(
      (await sourceOf('$kitchen:4') as RecordingSource).note,
      NoteKind.summary,
    );
    expect(
      (await sourceOf('$kitchen:6') as RecordingSource).note,
      NoteKind.actionItems,
    );
  });

  test('so does the file the summary has of its own', () async {
    final id = await record('Kitchen renovation');
    final source =
        await sourceOf('/notes/summary-summary.md:3') as RecordingSource;
    expect(source.recording.id, id);
    expect(source.note, NoteKind.summary);
    expect(rendered, isEmpty, reason: 'nothing to look up in it');
  });

  test('a moment leads to what was being said then', () async {
    await record('Kitchen renovation');
    final source = await sourceOf('$kitchen:00:01:00') as RecordingSource;
    expect(source.said?.startMs, 60400);
  });

  test('a file alone leads to the recording', () async {
    await record('Kitchen renovation');
    final source = await sourceOf(kitchen) as RecordingSource;
    expect(source.said, isNull);
    expect(source.note, isNull);
    expect(rendered, isEmpty);
  });

  test('a rename since does not lose it', () async {
    final id = await record('Kitchen renovation');
    await library.rename(id, 'Talk with the builder');
    final source = await sourceOf('$kitchen:9') as RecordingSource;
    expect(source.recording.title, 'Talk with the builder');
    expect(source.said?.startMs, 60400);
  });

  test('no moment is claimed once the lines may have moved', () async {
    final id = await record('Kitchen renovation', summary: false);
    final askedAt = DateTime.now();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await library.writeUserNote(id, 'He was in a hurry.');
    final source =
        await sourceOf('$kitchen:5', askedAt: askedAt) as RecordingSource;
    expect(source.recording.id, id);
    expect(source.said, isNull);
    // A moment is not counted in lines.
    final moment =
        await sourceOf('$kitchen:00:01:00', askedAt: askedAt)
            as RecordingSource;
    expect(moment.said?.startMs, 60400);
  });

  test('a deleted recording leads nowhere, until it is brought back', () async {
    final id = await record('Kitchen renovation');
    await library.softDelete(id);
    final gone = await sourceOf('$kitchen:9');
    expect(gone, isA<MissingSource>());
    expect((gone as MissingSource).directory, 'recordings');
    expect(await sourceOf('/notes/summary-summary.md'), isA<MissingSource>());

    await library.restore(id);
    expect(await sourceOf('$kitchen:9'), isA<RecordingSource>());
  });

  test('a file that never was leads nowhere', () async {
    await record('Kitchen renovation');
    expect(
      await sourceOf('/recordings/2026-07-22/other.md:3'),
      isA<MissingSource>(),
    );
    expect(await sourceOf('/recordings/kitchen.md:3'), isA<MissingSource>());
    expect(await sourceOf('/wiki/people/nobody.md'), isA<MissingSource>());
  });

  test('a person leads to their page', () async {
    final id = await db
        .into(db.wikiEntries)
        .insert(
          WikiEntriesCompanion.insert(
            uuid: 'maya',
            kind: WikiKind.person,
            canonicalName: 'Maya Okonkwo',
            slug: 'maya-okonkwo',
            generatedBy: const Value('model'),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    final source =
        await sourceOf('/wiki/people/maya-okonkwo.md:3') as EntrySource;
    expect(source.id, id);
    expect(source.name, 'Maya Okonkwo');
    expect(source.kind, WikiKind.person);
  });

  test('places that turn out to be one are one source', () async {
    await record('Kitchen renovation');
    final found = await sourcesOf(
      'Out ($kitchen:3). Really ($kitchen:4). Oak ($kitchen:8). '
      'Still oak ($kitchen:7).',
    );
    expect(found.sources, hasLength(2));
    expect([for (var i = 0; i < 4; i++) found.indexOf(i)], [0, 0, 1, 1]);
    expect(rendered, hasLength(1), reason: 'one document, rendered once');
  });

  test('an answer on screen finds its sources in the database', () async {
    await record('Kitchen renovation');
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        recordingsProvider.overrideWith((ref) => Stream.value(const [])),
      ],
    );
    addTearDown(container.dispose);

    final answer = answerSourcesProvider((
      text: 'Out ($kitchen:4). Two weeks ($kitchen:9).',
      at: DateTime.now().add(const Duration(seconds: 1)),
    ));
    final watching = container.listen(answer, (_, _) {});
    addTearDown(watching.close);
    // Longer than an unwatched provider lives.
    final found = await container.read(answer.future);
    await container.pump();
    expect(watching.read().value, same(found));
    expect([
      for (final source in found.sources) sourceFacts(source).last,
    ], ['summary', '1:00']);
  });

  test('two marks that lead to one place are one mark', () async {
    await record('Kitchen renovation');
    final answer = CitedAnswer.of('Out ($kitchen:3, $kitchen:4). Oak ($kitchen:8).');
    final found = await resolveSources(
      answer.citations,
      askedAt: DateTime.now().add(const Duration(seconds: 1)),
      names: await ArchiveNames.read(db),
      documentOf: (id) async => archive.document(parseArchivePath(kitchen)),
    );
    expect(
      found.number(answer.spans).map(
        (span) => switch (span) {
          WordsSpan(:final text) => text,
          MarkSpan(:final citation) => '[${citation + 1}]',
        },
      ).join(),
      'Out [1]. Oak [2].',
    );
  });
}
