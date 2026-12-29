import 'package:drift/drift.dart';

import 'recordings.dart';
import 'speakers.dart';

/// Every embedding that was ever attributed, kept.
///
/// This is an audit trail, and it exists for one specific future: the match
/// threshold shipped today is a considered guess against an embedding space
/// nobody has measured. When a real number arrives, the whole archive can be
/// re-clustered from these rows — without them, the only record of what a
/// segment sounded like is a running average that has already absorbed the
/// mistakes (`docs/eng/06-ported-logic.md` §5).
///
/// It is also what makes *"auto-attribution is a suggestion"* true rather than
/// a slogan: a user who splits a speaker apart has something to split.
///
/// Cascades from both sides. A deleted recording takes its samples; a deleted
/// speaker takes the evidence for it.
@DataClassName('SpeakerSampleRow')
@TableIndex(name: 'speaker_samples_speaker', columns: {#speakerId})
@TableIndex(name: 'speaker_samples_recording', columns: {#recordingId})
class SpeakerSamples extends Table {
  IntColumn get id => integer().autoIncrement()();

  IntColumn get speakerId =>
      integer().references(Speakers, #id, onDelete: KeyAction.cascade)();

  IntColumn get recordingId =>
      integer().references(Recordings, #id, onDelete: KeyAction.cascade)();

  /// Where in the recording this voice was heard. Enough to play it back when
  /// the user asks *"why did you think that was Maya?"*.
  IntColumn get startMs => integer()();
  IntColumn get endMs => integer()();

  /// The embedding as it was computed, before any averaging.
  BlobColumn get embedding => blob()();

  /// Which embedding space this vector lives in.
  ///
  /// Denormalized from `speakers.embeddingModelId` rather than joined, and that
  /// is the point: the re-cluster this table exists for runs *across* speakers,
  /// including speakers that have since been merged into one another. Reaching
  /// the model id through the parent means the rows whose parent was merged
  /// away answer the wrong question, or no question at all.
  ///
  /// Nullable only because rows written before schema v6 predate the column;
  /// the migration backfills every one of them from its speaker, because NULL
  /// would mean "unknown space", which is false and would silently exclude
  /// those rows from the very re-cluster they were kept for.
  TextColumn get embeddingModelId => text().nullable()();

  IntColumn get createdAt => integer()();
}
