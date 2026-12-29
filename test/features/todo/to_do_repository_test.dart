/// The to-dos against the real tables: which are read, and what a tick does.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/todo/to_do.dart';
import 'package:minute/features/todo/to_do_repository.dart';

void main() {
  late AppDatabase db;
  late RecordingRepository recordings;
  late ToDoRepository repo;

  setUp(() {
    db = AppDatabase.memory();
    recordings = DriftRecordingRepository(db);
    repo = ToDoRepository(db);
  });
  tearDown(() => db.close());

  Future<void> summarize(int recordingId, List<String> toDos) =>
      recordings.replaceSummary(
        recordingId,
        NewSummary(
          shape: SummaryShape.meeting,
          prose: 'Short.',
          generatedBy: 'q',
          toDos: toDos,
        ),
      );

  Future<int> recording(String uuid, DateTime at, List<String> toDos) async {
    final recording = await recordings.startRecording(
      uuid: uuid,
      title: uuid,
      startedAt: at,
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    await summarize(recording.id, toDos);
    return recording.id;
  }

  Future<ToDos> read() async => ToDos.of(
    await repo.watchNotes().first,
    done: await repo.watchDone().first,
  );
  Future<List<String>> open() async => [
    for (final toDo in (await read()).open) toDo.parts.what,
  ];

  test('reads the newest recording first, and only its to-dos', () async {
    await recording('newer', DateTime(2026, 7, 21), ['Paint', 'Sweep']);
    await recording('older', DateTime(2026, 7), ['Pay']);
    await recording('none', DateTime(2026, 7, 22), const []);
    expect(await open(), ['Paint', 'Sweep', 'Pay']);
  });

  test('a tick is taken back', () async {
    final id = await recording('r', DateTime(2026, 7), ['Paint', 'Pay']);
    await repo.setDone(toDoId(id, 'Pay'), done: true);
    expect(await open(), ['Paint']);
    await repo.setDone(toDoId(id, 'Pay'), done: false);
    expect(await open(), ['Paint', 'Pay']);
    // As a second tap may, on a row that has already gone.
    await repo.setDone(toDoId(id, 'Pay'), done: false);
    expect(await open(), ['Paint', 'Pay']);
  });

  test('ticking a second time keeps the first time', () async {
    final id = await recording('r', DateTime(2026, 7), ['Pay']);
    await db
        .into(db.doneToDos)
        .insert(
          DoneToDosCompanion.insert(recordingId: id, lineKey: 'pay', doneAt: 5),
        );
    await repo.setDone(toDoId(id, 'Pay'), done: true);
    expect((await db.select(db.doneToDos).getSingle()).doneAt, 5);
  });

  test('all are ticked off at once', () async {
    final a = await recording('a', DateTime(2026, 7, 2), ['Paint', 'Pay']);
    final b = await recording('b', DateTime(2026, 7), ['Pay']);
    await repo.setDone(toDoId(a, 'Paint'), done: true);
    await repo.markDone([for (final toDo in (await read()).all) toDo.id]);
    expect(await open(), isEmpty);
    expect((await repo.watchDone().first).keys, {
      toDoId(a, 'Paint'),
      toDoId(a, 'Pay'),
      toDoId(b, 'Pay'),
    });
  });

  test('or none of them, when one cannot be', () async {
    final id = await recording('r', DateTime(2026, 7), ['Pay']);
    // No such recording, which the foreign key refuses.
    await expectLater(
      repo.markDone([toDoId(id, 'Pay'), toDoId(id + 1, 'Pay')]),
      throwsA(anything),
    );
    expect(await open(), ['Pay']);
  });

  test('a deleted recording has none, and has its ticks after Undo', () async {
    final id = await recording('r', DateTime(2026, 7), ['Paint', 'Pay']);
    await repo.setDone(toDoId(id, 'Pay'), done: true);
    await recordings.softDelete(id);
    expect((await read()).all, isEmpty);
    await recordings.restore(id);
    expect(await open(), ['Paint']);
  });

  test('a new summary keeps the tick only where it says the same', () async {
    final id = await recording('r', DateTime(2026, 7), ['Paint', 'Pay Ben']);
    await repo.markDone([toDoId(id, 'Paint'), toDoId(id, 'Pay Ben')]);
    await summarize(id, ['paint', 'Pay Ben back']);
    expect(await open(), ['Pay Ben back']);
  });
}
