import 'package:drift/drift.dart';

/// A line of questions on the Ask screen, kept so it can be read again and
/// continued.
///
/// [title] starts as the first question and can be renamed. [updatedAt] is the
/// time of the newest turn, which is what the list is ordered by — a thread
/// someone came back to yesterday belongs above one they started yesterday and
/// never touched again.
///
/// Deliberately **not** in the archive the agent searches. An answer is the
/// model's reading of the recordings, not a record; if the model could find its
/// own earlier answers, a wrong one would come back as a source.
@DataClassName('AskThreadRow')
@TableIndex(name: 'ask_threads_updated_at', columns: {#updatedAt})
class AskThreads extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get title => text()();

  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
}

/// One question and the answer it got, exactly as the screen showed it.
///
/// [provenance] is the tag the answer carried (`ANSWER · WRITTEN BY
/// ANTHROPIC`, `ANSWER · WRITTEN BY qwen3-30b ON 192.168.1.20:1234`), stored
/// rather than re-derived: the route that wrote an answer can change in Settings
/// afterwards, and history must not relabel it.
/// [offDevice] is the same fact in a form the list can query — a thread with
/// anything written off the phone says so on its row.
///
/// The column is `answer`, not `text`: see CLAUDE.md on why a column must never
/// be named `text`.
@DataClassName('AskTurnRow')
@TableIndex(
  name: 'ask_turns_thread_position',
  columns: {#threadId, #position},
  unique: true,
)
class AskTurns extends Table {
  IntColumn get id => integer().autoIncrement()();

  IntColumn get threadId =>
      integer().references(AskThreads, #id, onDelete: KeyAction.cascade)();

  /// 0 for the question that started the thread.
  IntColumn get position => integer()();

  TextColumn get question => text()();
  TextColumn get answer => text()();

  TextColumn get provenance => text()();
  BoolColumn get offDevice => boolean()();

  /// "Stopped", "Stopped after 15 steps" — shown beside the answer.
  TextColumn get notice => text().nullable()();

  /// The steps it took, as `[{summary, output, isError}]`. Kept because an
  /// answer without its working is one the user can no longer audit.
  TextColumn get trailJson => text()();

  IntColumn get createdAt => integer()();
}
