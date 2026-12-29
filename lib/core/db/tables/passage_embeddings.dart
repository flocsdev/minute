import 'package:drift/drift.dart';

import 'notes.dart';
import 'recordings.dart';

/// One embedded passage of a recording: what search by meaning searches.
///
/// A passage is a run of transcript, or one note (`passages.dart`). Its text
/// is **not** stored — a hit is shown by re-rendering its segments, so there is
/// one copy of every word in the database, and no column can be called `text`
/// (CLAUDE.md).
///
/// Every vector carries the model and the width it was made at (decision D3).
/// Two models, or two widths of one model, are two vector spaces, and a dot
/// product across them still returns a number — a meaningless one. Search
/// filters on both; a change of active model deletes the old rows and queues
/// the archive again (`docs/eng/11-semantic-search-plan.md` §2, step 2).
///
/// Cascades from the recording and from the note. A soft-deleted recording
/// keeps its rows until it is purged; search skips it meanwhile, as text
/// search does.
@DataClassName('PassageEmbeddingRow')
@TableIndex(name: 'passage_embeddings_recording', columns: {#recordingId})
@TableIndex(name: 'passage_embeddings_model', columns: {#modelId, #dim})
class PassageEmbeddings extends Table {
  IntColumn get id => integer().autoIncrement()();

  IntColumn get recordingId =>
      integer().references(Recordings, #id, onDelete: KeyAction.cascade)();

  /// Set when the passage is a note rather than transcript.
  IntColumn get noteId => integer().nullable().references(
    Notes,
    #id,
    onDelete: KeyAction.cascade,
  )();

  /// The first and last segment of the passage, inclusive. Null for a note.
  ///
  /// Ids, not `idx`: a hit is resolved to document lines by segment id, which
  /// is what the rendered document's anchors carry. Plain integers rather than
  /// foreign keys — a re-transcription replaces segments and re-queues the
  /// recording, and its passages are replaced in the same transaction.
  IntColumn get segmentFrom => integer().nullable()();
  IntColumn get segmentTo => integer().nullable()();

  IntColumn get startMs => integer().withDefault(const Constant(0))();
  IntColumn get endMs => integer().withDefault(const Constant(0))();

  /// Float32, little-endian, already truncated and re-normalised
  /// (`toStoredVector`), so a dot product is a cosine.
  BlobColumn get vector => blob()();

  IntColumn get dim => integer()();

  /// The vector space that made [vector]: the catalog id and the revision of
  /// what was embedded (`ModelSpec.embeddingSpace`), e.g.
  /// `embeddinggemma-300m-q8-0~r1`.
  TextColumn get modelId => text()();

  IntColumn get createdAt => integer()();
}
