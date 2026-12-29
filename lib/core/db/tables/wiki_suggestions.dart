import 'package:drift/drift.dart';

import 'recordings.dart';
import 'speakers.dart';
import 'wiki_entries.dart';

/// What the resolver is unsure about.
enum WikiSuggestionKind {
  /// Two entries may be the same subject. "Is 'M.O.' the same person as Maya
  /// Okonkwo?"
  entryMerge,

  /// A person entry may be the voice behind a speaker profile.
  speakerBinding,
}

enum WikiSuggestionStatus { pending, accepted, rejected }

/// A question the index wants to ask, and the answer once it has one.
///
/// The product rule this table exists to enforce: **an automatic merge is a
/// suggestion the user confirms, never a silent fact** (`docs/design/00-system.md`
/// §5, and risk 7 in `docs/eng/09-risks.md` — a wrong merge poisons a running
/// average and compounds).
///
/// The unique index over `(kind, targetEntryId, normalizedCandidate)` is what
/// makes a **rejection durable**. A rejected row is not deleted; it stays, and
/// the next indexing run's `INSERT … ON CONFLICT DO NOTHING` quietly declines
/// to raise it again. Without that, every regeneration would re-ask a question
/// the user already answered — which is the fastest way to make a feature that
/// asks questions unbearable.
@DataClassName('WikiSuggestionRow')
@TableIndex(name: 'wiki_suggestions_status', columns: {#status})
@TableIndex(
  name: 'wiki_suggestions_pair',
  columns: {#kind, #targetEntryId, #normalizedCandidate},
  unique: true,
)
class WikiSuggestions extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get kind => textEnum<WikiSuggestionKind>()();

  /// The entry that would survive the merge.
  ///
  /// Two columns here point at `wiki_entries`, so both need an explicit
  /// [ReferenceName] — without them drift derives the same accessor name twice
  /// and silently drops the generated filters for both.
  @ReferenceName('suggestionsTargeting')
  IntColumn get targetEntryId =>
      integer().references(WikiEntries, #id, onDelete: KeyAction.cascade)();

  /// The entry that would be absorbed. Null for a [WikiSuggestionKind.speakerBinding].
  @ReferenceName('suggestionsAbsorbing')
  IntColumn get sourceEntryId => integer()
      .nullable()
      .references(WikiEntries, #id, onDelete: KeyAction.cascade)();

  /// The surface form that raised the question: `M.O.`
  TextColumn get candidateName => text()();

  TextColumn get normalizedCandidate => text()();

  /// How close the resolver thought they were. Shown to nobody; kept so a
  /// threshold change can be evaluated against questions already asked.
  RealColumn get score => real()();

  IntColumn get speakerId => integer()
      .nullable()
      .references(Speakers, #id, onDelete: KeyAction.cascade)();

  /// Where the user can go to judge for themselves.
  ///
  /// `SET NULL` rather than cascade, because an answer outlives the recording
  /// that prompted it: purging one withdraws a question still open and keeps a
  /// *Different* without its quote (`RecordingEraser`).
  IntColumn get evidenceRecordingId => integer()
      .nullable()
      .references(Recordings, #id, onDelete: KeyAction.setNull)();

  TextColumn get excerpt => text().nullable()();

  /// Required rather than defaulted. A hard-coded `Constant('pending')` would
  /// survive a rename of [WikiSuggestionStatus.pending] and start writing a
  /// value nothing reads.
  TextColumn get status => textEnum<WikiSuggestionStatus>()();

  IntColumn get createdAt => integer()();

  IntColumn get resolvedAt => integer().nullable()();
}
