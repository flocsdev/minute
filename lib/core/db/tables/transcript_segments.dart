import 'package:drift/drift.dart';

import 'recordings.dart';
import 'speakers.dart';

/// Which tier produced a segment.
///
/// [streaming] output is provisional and never persisted today
/// (`docs/eng/03-ml-stack.md` §1.3); the value exists so the live-preview tier
/// arriving in Phase 2 does not need a schema change to record its own
/// provenance.
enum SegmentSource { streaming, offline, manual }

/// One span of transcribed speech.
///
/// A gap row ([isGap]) carries no text; it records that the microphone was
/// taken away between [startMs] and [endMs]. A transcript that quietly joins
/// two sides of a two-minute hole is worse than no transcript, because it reads
/// as continuous (`docs/eng/04-audio-capture.md` §4).
@DataClassName('TranscriptSegmentRow')
@TableIndex(name: 'segments_recording_idx', columns: {#recordingId, #idx})
@TableIndex(name: 'segments_recording_start', columns: {#recordingId, #startMs})
@TableIndex(name: 'segments_speaker', columns: {#speakerId})
class TranscriptSegments extends Table {
  IntColumn get id => integer().autoIncrement()();

  IntColumn get recordingId =>
      integer().references(Recordings, #id, onDelete: KeyAction.cascade)();

  /// Position within the recording. Contiguous from zero.
  IntColumn get idx => integer()();

  /// Offsets from the start of the recording, in milliseconds.
  IntColumn get startMs => integer()();
  IntColumn get endMs => integer()();

  /// The recognizer's output, verbatim.
  ///
  /// The SQL column is `raw_text`, renamed from `text` in schema v2. It had to
  /// move: `drift_dev schema steps` derives its Dart member names from the SQL
  /// column name and ignores the `getter_name` its own dump records, so a SQL
  /// column called `text` generates a `text` member that collides with drift's
  /// `Table.text()` builder — and the generated file does not compile. That
  /// makes *every* migration impossible, not just this one, so the name we
  /// control gives way to the one we do not.
  ///
  /// The FTS5 tables in `docs/eng/05-data-layer.md` §3 name the content column;
  /// they are not yet written, and `raw_text` is what they should say.
  TextColumn get rawText => text()();

  /// Populated by the cleanup pass in Phase 3. Search prefers it when present.
  TextColumn get cleanedText => text().nullable()();

  /// Who the resolver thinks said this, or null.
  ///
  /// `SET NULL` rather than `CASCADE`: deleting a speaker must not delete what
  /// they said. The words were transcribed from audio and are the record; the
  /// attribution is a suggestion layered over them.
  IntColumn get speakerId => integer()
      .nullable()
      .references(Speakers, #id, onDelete: KeyAction.setNull)();

  RealColumn get confidence => real().nullable()();

  BoolColumn get isGap => boolean().withDefault(const Constant(false))();

  TextColumn get source => textEnum<SegmentSource>()();
}
