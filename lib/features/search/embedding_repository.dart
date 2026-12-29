/// Search by meaning's storage: the work queue and the vectors.
///
/// Returns domain values, never drift rows (`docs/eng/02-architecture.md` §1).
library;

import 'dart:typed_data';

import 'package:drift/drift.dart';

import '../../core/db/database.dart';
import '../../core/db/embeddings.dart';
import '../library/recording.dart';
import 'passages.dart';
import 'semantic_search.dart';

/// What the queue needs to embed one recording.
class RecordingContent {
  const RecordingContent({
    required this.title,
    required this.segments,
    required this.notes,
  });

  final String title;
  final List<TranscriptSegment> segments;
  final List<Note> notes;
}

/// How much of the archive is searchable by meaning.
class EmbeddingCoverage {
  const EmbeddingCoverage({required this.indexed, required this.total});

  final int indexed;
  final int total;

  bool get complete => indexed >= total;

  @override
  bool operator ==(Object other) =>
      other is EmbeddingCoverage &&
      other.indexed == indexed &&
      other.total == total;

  @override
  int get hashCode => Object.hash(indexed, total);
}

/// A stored passage and its vector, as the index loads them.
typedef StoredPassage = (PassageRef, Float32List);

class EmbeddingRepository {
  EmbeddingRepository(this._db);

  final AppDatabase _db;

  /// `embedded_at` while a recording is being embedded.
  ///
  /// Not NULL, so the triggers in `embeddings.drift` — which only clear a
  /// value that is set — can still say "this changed while you were working":
  /// they turn 0 back into NULL, and [replacePassages] then refuses to stamp
  /// a recording whose text moved under it. A process killed mid-recording
  /// leaves 0, which [nextOwed] treats as owed.
  static const int _inProgress = 0;

  Expression<bool> _owed($RecordingsTable r) =>
      r.embeddedAt.isNull() | r.embeddedAt.equals(_inProgress);

  Expression<bool> _eligible($RecordingsTable r) =>
      r.deletedAt.isNull() & r.state.equalsValue(RecordingLifecycle.ready);

  /// The newest finished recording still owed passages, or null.
  ///
  /// Newest first, so a backfill improves the recordings people ask about
  /// most before the ones they rarely do. [only] narrows it to particular
  /// recordings; [skip] excludes ones this drain already tried.
  Future<int?> nextOwed({Set<int>? only, Set<int> skip = const {}}) async {
    final query = _db.selectOnly(_db.recordings)
      ..addColumns([_db.recordings.id])
      ..where(
        _eligible(_db.recordings) &
            _owed(_db.recordings) &
            (only == null
                ? const Constant(true)
                : _db.recordings.id.isIn(only)) &
            (skip.isEmpty
                ? const Constant(true)
                : _db.recordings.id.isNotIn(skip)),
      )
      ..orderBy([OrderingTerm.desc(_db.recordings.startedAt)])
      ..limit(1);
    final row = await query.getSingleOrNull();
    return row?.read(_db.recordings.id);
  }

  Future<void> markInProgress(int recordingId) =>
      (_db.update(_db.recordings)..where((r) => r.id.equals(recordingId)))
          .write(const RecordingsCompanion(embeddedAt: Value(_inProgress)));

  Future<RecordingContent?> contentOf(int recordingId) async {
    final row = await (_db.select(
      _db.recordings,
    )..where((r) => r.id.equals(recordingId))).getSingleOrNull();
    if (row == null) return null;
    final segments =
        await (_db.select(_db.transcriptSegments)
              ..where((s) => s.recordingId.equals(recordingId))
              ..orderBy([(s) => OrderingTerm.asc(s.idx)]))
            .get();
    final notes =
        await (_db.select(_db.notes)
              ..where((n) => n.recordingId.equals(recordingId))
              ..orderBy([(n) => OrderingTerm.asc(n.id)]))
            .get();
    return RecordingContent(
      title: row.title,
      segments: [for (final s in segments) TranscriptSegment.fromRow(s)],
      notes: [for (final n in notes) Note.fromRow(n)],
    );
  }

  /// Replaces a recording's passages and marks it current — unless its text
  /// changed since [markInProgress], in which case nothing is written and it
  /// stays owed. Returns whether the passages were stored.
  Future<bool> replacePassages({
    required int recordingId,
    required List<Passage> passages,
    required List<Float32List> vectors,
    required String modelId,
    required int dim,
  }) {
    assert(passages.length == vectors.length, 'one vector per passage');
    return _db.transaction(() async {
      final stamped =
          await (_db.update(_db.recordings)..where(
                (r) =>
                    r.id.equals(recordingId) & r.embeddedAt.equals(_inProgress),
              ))
              .write(
                RecordingsCompanion(
                  embeddedAt: Value(DateTime.now().millisecondsSinceEpoch),
                ),
              );
      if (stamped == 0) return false;

      await (_db.delete(
        _db.passageEmbeddings,
      )..where((p) => p.recordingId.equals(recordingId))).go();
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.batch((b) {
        b.insertAll(_db.passageEmbeddings, [
          for (final (i, passage) in passages.indexed)
            PassageEmbeddingsCompanion.insert(
              recordingId: recordingId,
              noteId: Value(passage.noteId),
              segmentFrom: Value(passage.fromSegmentId),
              segmentTo: Value(passage.toSegmentId),
              startMs: Value(passage.start.inMilliseconds),
              endMs: Value(passage.end.inMilliseconds),
              vector: encodeEmbedding(vectors[i]),
              dim: dim,
              modelId: modelId,
              createdAt: now,
            ),
        ]);
      });
      return true;
    });
  }

  /// Gives a recording back to the queue, e.g. after a failed attempt left it
  /// marked in progress. Only touches the in-progress mark.
  Future<void> releaseInProgress(int recordingId) =>
      (_db.update(_db.recordings)..where(
            (r) => r.id.equals(recordingId) & r.embeddedAt.equals(_inProgress),
          ))
          .write(const RecordingsCompanion(embeddedAt: Value(null)));

  /// Drops every vector not made by [modelId] at [dim], and queues the whole
  /// archive again if any were dropped. Called when the active model or width
  /// changes, so search can never compare across vector spaces (D3).
  Future<int> purgeOtherSpaces(String modelId, int dim) =>
      _db.transaction(() async {
        final dropped =
            await (_db.delete(_db.passageEmbeddings)..where(
                  (p) =>
                      p.modelId.equals(modelId).not() | p.dim.equals(dim).not(),
                ))
                .go();
        if (dropped > 0) await _requeueAll();
        return dropped;
      });

  /// Deletes every vector and queues the archive again. The delete-the-index
  /// half of deleting the search model.
  Future<void> deleteIndex() => _db.transaction(() async {
    await _db.delete(_db.passageEmbeddings).go();
    await _requeueAll();
  });

  Future<void> _requeueAll() => _db
      .update(_db.recordings)
      .write(const RecordingsCompanion(embeddedAt: Value(null)));

  /// Bytes the index occupies, for the delete confirm and Storage.
  Future<int> indexBytes() async {
    final total = _db.passageEmbeddings.vector.length.sum();
    final query = _db.selectOnly(_db.passageEmbeddings)..addColumns([total]);
    return (await query.getSingle()).read(total) ?? 0;
  }

  /// Indexed against eligible recordings, re-emitted on every change.
  Stream<EmbeddingCoverage> watchCoverage() {
    final indexed = countAll(
      filter: _db.recordings.embeddedAt.isBiggerThanValue(_inProgress),
    );
    final total = countAll();
    final query = _db.selectOnly(_db.recordings)
      ..addColumns([indexed, total])
      ..where(_eligible(_db.recordings));
    return query
        .watchSingle()
        .map(
          (row) => EmbeddingCoverage(
            indexed: row.read(indexed) ?? 0,
            total: row.read(total) ?? 0,
          ),
        )
        .distinct();
  }

  /// A cheap fingerprint of one vector space's rows: how many, and the
  /// highest id. The index compares it before every search to decide whether
  /// to load new rows, reload everything, or do nothing.
  Future<({int count, int maxId})> fingerprint(String modelId, int dim) async {
    final count = _db.passageEmbeddings.id.count();
    final maxId = _db.passageEmbeddings.id.max();
    final query = _db.selectOnly(_db.passageEmbeddings)
      ..addColumns([count, maxId])
      ..where(
        _db.passageEmbeddings.modelId.equals(modelId) &
            _db.passageEmbeddings.dim.equals(dim),
      );
    final row = await query.getSingle();
    return (count: row.read(count) ?? 0, maxId: row.read(maxId) ?? 0);
  }

  /// Rows of one vector space with an id above [afterId], in id order.
  Future<List<StoredPassage>> passagesAfter(
    String modelId,
    int dim, {
    int afterId = 0,
  }) async {
    final rows =
        await (_db.select(_db.passageEmbeddings)
              ..where(
                (p) =>
                    p.modelId.equals(modelId) &
                    p.dim.equals(dim) &
                    p.id.isBiggerThanValue(afterId),
              )
              ..orderBy([(p) => OrderingTerm.asc(p.id)]))
            .get();
    return [
      for (final row in rows)
        (
          PassageRef(
            id: row.id,
            recordingId: row.recordingId,
            fromSegmentId: row.segmentFrom,
            toSegmentId: row.segmentTo,
            noteId: row.noteId,
          ),
          decodeEmbedding(row.vector),
        ),
    ];
  }
}
