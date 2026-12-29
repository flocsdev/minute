/// Where the to-dos are read from, and the only place one is ticked off.
library;

import 'package:drift/drift.dart';

import '../../core/db/database.dart';
import '../library/recording.dart';
import 'to_do.dart';

class ToDoRepository {
  ToDoRepository(this._db);

  final AppDatabase _db;

  /// Every recording's to-dos, the newest recording first. A deleted recording
  /// has none, and has them again after *Undo*.
  Stream<List<ToDoNote>> watchNotes() {
    final query =
        _db.select(_db.notes).join([
            innerJoin(
              _db.recordings,
              _db.recordings.id.equalsExp(_db.notes.recordingId),
            ),
          ])
          ..where(
            _db.notes.kind.equalsValue(NoteKind.actionItems) &
                _db.recordings.deletedAt.isNull(),
          )
          ..orderBy([
            OrderingTerm.desc(_db.recordings.startedAt),
            OrderingTerm.desc(_db.recordings.id),
            OrderingTerm.asc(_db.notes.id),
          ]);
    return query.watch().map(
      (rows) => [
        for (final row in rows)
          (
            recording: Recording.fromRow(row.readTable(_db.recordings)),
            note: Note.fromRow(row.readTable(_db.notes)),
          ),
      ],
    );
  }

  /// What was ticked off, and when. It may hold ticks for lines no summary has
  /// any more.
  Stream<Map<ToDoId, DateTime>> watchDone() => _db
      .select(_db.doneToDos)
      .watch()
      .map(
        (rows) => {
          for (final row in rows)
            (recordingId: row.recordingId, lineKey: row.lineKey):
                DateTime.fromMillisecondsSinceEpoch(row.doneAt),
        },
      );

  Future<void> setDone(ToDoId id, {required bool done}) =>
      done ? markDone([id]) : _reopen(id);

  /// Ticks off all of [ids] or none. One that already is keeps its time.
  Future<void> markDone(Iterable<ToDoId> ids) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return _db.batch(
      (batch) => batch.insertAll(_db.doneToDos, [
        for (final (:recordingId, :lineKey) in ids)
          DoneToDosCompanion.insert(
            recordingId: recordingId,
            lineKey: lineKey,
            doneAt: now,
          ),
      ], mode: InsertMode.insertOrIgnore),
    );
  }

  Future<void> _reopen(ToDoId id) =>
      (_db.delete(_db.doneToDos)..where(
            (row) =>
                row.recordingId.equals(id.recordingId) &
                row.lineKey.equals(id.lineKey),
          ))
          .go();
}
