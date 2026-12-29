import 'package:drift/drift.dart';

import '../../summary_shape.dart';

export '../../summary_shape.dart';

/// What was captured. Only [meeting] was ever written, so this says nothing
/// about a recording: what kind of conversation it was is
/// `recordings.summary_shape`. The column stays because dropping one rewrites
/// the table.
enum RecordingKind { meeting, voiceNote }

/// Where a recording is in its lifecycle.
///
/// The layers degrade independently: a recording that fails to transcribe stays
/// [failed] with its audio intact rather than being discarded
/// (`docs/eng/02-architecture.md` §5).
enum RecordingLifecycle { recording, transcribing, cleaning, ready, failed }

/// One capture session.
///
/// Timestamps are epoch **milliseconds** in plain integer columns rather than
/// drift `DateTime` columns, which serialize to epoch *seconds* and would
/// silently truncate the millisecond precision that segment start/end times are
/// measured in. Conversion to `DateTime` happens at the repository boundary.
///
/// Deletion is soft (`deletedAt`) so an accidental swipe is recoverable;
/// everything below cascades hard when the row is finally purged.
@DataClassName('RecordingRow')
@TableIndex.sql(
  'CREATE INDEX recordings_started_at ON recordings (started_at DESC) '
  'WHERE deleted_at IS NULL',
)
class Recordings extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Stable across export and any future sync; the integer id is not.
  TextColumn get uuid => text().unique()();

  TextColumn get title => text()();

  /// Whether [title] is still the timestamp a new recording starts with, and so
  /// may be replaced by the one its next summary comes with (schema v12).
  ///
  /// False for good once the recording has a name: from a summary, from the
  /// meeting in the calendar, from a rename, or from the file an import came
  /// as. Not even a rewrite changes a name a summary gave, because archive paths
  /// are built from the title and the citations in saved answers point at those
  /// paths.
  BoolColumn get titleIsAuto =>
      boolean().withDefault(const Constant(false))();

  IntColumn get startedAt => integer()();
  IntColumn get endedAt => integer().nullable()();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();

  TextColumn get kind => textEnum<RecordingKind>()();

  /// Set only when the user chose to keep the audio at finalization.
  TextColumn get audioPath => text().nullable()();
  IntColumn get audioBytes => integer().nullable()();
  BoolColumn get audioRetained =>
      boolean().withDefault(const Constant(false))();

  TextColumn get asrModelId => text()();

  /// The language the recogniser was told, or null when it detected the
  /// language itself (schema v11).
  ///
  /// Recorded because the two read differently: a transcript the recogniser
  /// guessed the language of can wander between languages on short phrases,
  /// and one it was told cannot (`docs/eng/13-capture-quality-plan.md` §3).
  /// Every row before v11 is null, which is the truth — nothing could be told
  /// a language until then.
  TextColumn get asrLanguage => text().nullable()();

  TextColumn get llmModelId => text().nullable()();

  /// What the platform actually gave us, not what was requested. When a field
  /// report says the transcript is gibberish, this is the first thing to read
  /// — see `docs/eng/04-audio-capture.md` §2.
  IntColumn get effectiveSampleRate => integer()();

  TextColumn get state => textEnum<RecordingLifecycle>()();
  TextColumn get errorMessage => text().nullable()();

  /// When the Phase 5 indexer last read this recording for entities.
  ///
  /// Null means never. This is the indexer's work queue, and it is a per-row
  /// column rather than a global cursor for two reasons: a high-water mark
  /// over `wiki_entries.sourceWatermark` would rescan forever any recording
  /// that produced no entities at all, and re-indexing exactly one recording
  /// should be an `UPDATE`, not a special case.
  IntColumn get indexedAt => integer().nullable()();

  /// When this recording's summary became owed, or null when nothing is owed.
  ///
  /// The summary work queue, for the same reasons [indexedAt] is the indexer's:
  /// a per-row column survives the process. Summaries used to be an
  /// in-memory job fired after Stop, so a phone that killed the app mid-summary
  /// — or froze it, which Android does to a cached app ten seconds after the
  /// user leaves — simply never had one, and nothing said so. Set when a
  /// recording stops, cleared when the summary is written or given up on.
  IntColumn get summaryPendingSince => integer().nullable()();

  /// Failed attempts since the summary became owed. Bounded, so a recording the
  /// model cannot summarize is not retried on every launch forever.
  IntColumn get summaryAttempts =>
      integer().withDefault(const Constant(0))();

  /// What this recording is summarized as, or null until that is decided
  /// (schema v12).
  ///
  /// Written when the user picks one, and with every summary: a rewrite then
  /// keeps the shape, and the screen can name what it is showing. Null on a
  /// recording from before v12 even when it has a summary — nothing recorded
  /// what kind of conversation that was.
  TextColumn get summaryShape => textEnum<SummaryShape>().nullable()();

  /// The file this recording was imported from, as the user knew it
  /// (`Interview with Dana.m4a`). Null for everything recorded in the app.
  ///
  /// A name rather than a path: the original is the user's and stays where it
  /// was, and Minute only ever held a copy, which is deleted once the audio is
  /// in the recording's own chunk directory. Where a recording came from is a
  /// fact about it, and the archive says so (`docs/eng/10-import-export.md`).
  TextColumn get importedFrom => text().nullable()();

  /// When this recording's passages were last embedded for search by meaning,
  /// or null when they are owed.
  ///
  /// The embedding queue, the same shape as [indexedAt] and
  /// [summaryPendingSince]: a per-row column survives the process, and
  /// re-embedding one recording is an `UPDATE`. Nothing in Dart has to
  /// remember to clear it — triggers in `embeddings.drift` set it back to
  /// null whenever a transcript, a note or the title changes.
  IntColumn get embeddedAt => integer().nullable()();

  IntColumn get deletedAt => integer().nullable()();
}
