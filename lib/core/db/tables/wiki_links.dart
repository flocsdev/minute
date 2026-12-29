import 'package:drift/drift.dart';

import 'notes.dart';
import 'recordings.dart';
import 'transcript_segments.dart';
import 'wiki_entries.dart';

/// One backlink: a place in the archive where an entry was mentioned.
///
/// This is what turns an index entry from a generated paragraph into a record
/// you can check. Every claim on an entry page is reachable from a link, and a
/// link opens the transcript at the moment.
///
/// **Do not add `UNIQUE(entryId, recordingId, segmentId, noteId)`.** SQLite
/// treats NULLs as distinct in a unique index, so a recording-level link
/// (`segmentId IS NULL`) would insert a fresh duplicate on every indexing run
/// while the constraint sat there looking like it prevented exactly that.
/// Dedupe is procedural instead — `IndexRepository.replaceLinksFor` deletes and
/// re-inserts one recording's links in a transaction.
@DataClassName('WikiLinkRow')
@TableIndex(name: 'wiki_links_entry_time', columns: {#entryId, #occurredAt})
@TableIndex(name: 'wiki_links_recording', columns: {#recordingId})
class WikiLinks extends Table {
  IntColumn get id => integer().autoIncrement()();

  IntColumn get entryId =>
      integer().references(WikiEntries, #id, onDelete: KeyAction.cascade)();

  IntColumn get recordingId => integer()
      .nullable()
      .references(Recordings, #id, onDelete: KeyAction.cascade)();

  /// The utterance the mention was found in, when it was found in one.
  IntColumn get segmentId => integer()
      .nullable()
      .references(TranscriptSegments, #id, onDelete: KeyAction.cascade)();

  /// Set instead of [segmentId] when the mention came from a summary or action
  /// item rather than from speech.
  IntColumn get noteId =>
      integer().nullable().references(Notes, #id, onDelete: KeyAction.cascade)();

  /// How central the entry is to this recording. Drives ordering within a day,
  /// not across the archive — [occurredAt] does that.
  RealColumn get relevance => real().withDefault(const Constant(0))();

  /// The quote, captured when the link was written.
  ///
  /// Stored rather than read back through [segmentId] at display time so the
  /// entry page renders from one indexed query, and so a mention survives its
  /// segment being re-cleaned underneath it.
  TextColumn get excerpt => text().withDefault(const Constant(''))();

  /// `recordings.startedAt + segment.startMs`, denormalized on purpose.
  ///
  /// The Index screen caps a busy entry at the 50 most recent mentions and
  /// shows the date of the first. Both are one indexed sort on this column.
  /// Deriving it would make every entry open a three-way join sorted on a
  /// joined column, which `docs/eng/05-data-layer.md` §6 rules out for a screen.
  IntColumn get occurredAt => integer()();

  IntColumn get createdAt => integer()();
}
