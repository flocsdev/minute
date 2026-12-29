import 'package:drift/drift.dart';

import 'recordings.dart';

/// A to-do somebody ticked off (decision D17).
///
/// The to-dos themselves are not here. They are the lines of a recording's
/// `actionItems` note, and stay in that one place; a row says only that one of
/// them is done. An open to-do has no row.
///
/// A line has no id, because a summary is replaced whole, so [lineKey] is made
/// of its words (`toDoLineKey`). When a summary is written again, a tick
/// applies to a new line only if it says the same. One that matches nothing any
/// more is left where it is, and goes with the recording.
///
/// Cascades from the recording. A deleted recording keeps its ticks until it is
/// purged, so *Undo* brings them back.
@DataClassName('DoneToDoRow')
class DoneToDos extends Table {
  IntColumn get recordingId =>
      integer().references(Recordings, #id, onDelete: KeyAction.cascade)();

  /// `toDoLineKey` of the line. Never the line as written.
  TextColumn get lineKey => text()();

  IntColumn get doneAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {recordingId, lineKey};
}
