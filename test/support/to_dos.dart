import 'dart:async';

import 'package:minute/features/library/recording.dart';
import 'package:minute/features/todo/to_do.dart';
import 'package:minute/features/todo/to_do_repository.dart';

/// The to-dos in memory, answering as the database does: a write is seen by
/// whoever is watching.
class FakeToDos implements ToDoRepository {
  FakeToDos({this.notes = const [], Map<ToDoId, DateTime> done = const {}})
    : done = {...done};

  final List<ToDoNote> notes;
  final Map<ToDoId, DateTime> done;

  /// Set to make every write fail.
  Object? writeError;

  /// Set to make every read fail.
  Object? readError;

  /// How many writes were asked for, [markDone] being one of all it is given.
  int writes = 0;

  final _changes = StreamController<void>.broadcast();

  @override
  Stream<List<ToDoNote>> watchNotes() async* {
    if (readError case final error?) throw error;
    yield notes;
  }

  @override
  Stream<Map<ToDoId, DateTime>> watchDone() async* {
    yield {...done};
    yield* _changes.stream.map((_) => {...done});
  }

  @override
  Future<void> setDone(ToDoId id, {required bool done}) =>
      _write(() => done ? _tick(id) : this.done.remove(id));

  @override
  Future<void> markDone(Iterable<ToDoId> ids) =>
      _write(() => ids.forEach(_tick));

  void _tick(ToDoId id) => done.putIfAbsent(id, () => DateTime(2026, 7, 22));

  Future<void> _write(void Function() change) async {
    writes++;
    if (writeError case final error?) throw error;
    change();
    _changes.add(null);
  }
}

/// A recording and its to-dos, a line each.
ToDoNote toDoNote(
  int recordingId,
  String lines, {
  String title = 'Kitchen',
  bool titleIsAuto = false,
  SummaryShape? shape = SummaryShape.meeting,
  DateTime? at,
}) {
  final startedAt = at ?? DateTime(2026, 7, 21, 14);
  return (
    recording: Recording(
      id: recordingId,
      uuid: 'r$recordingId',
      title: title,
      titleIsAuto: titleIsAuto,
      startedAt: startedAt,
      endedAt: startedAt.add(const Duration(minutes: 9)),
      duration: const Duration(minutes: 9),
      kind: RecordingKind.meeting,
      audioPath: null,
      audioRetained: false,
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
      state: RecordingLifecycle.ready,
      errorMessage: null,
      summaryShape: shape,
    ),
    note: Note(
      id: recordingId,
      uuid: 'n$recordingId',
      recordingId: recordingId,
      title: 'To do',
      body: lines,
      kind: NoteKind.actionItems,
      generatedBy: 'q',
      generatedAt: startedAt,
      updatedAt: startedAt,
    ),
  );
}
