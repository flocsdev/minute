/// Search by meaning: a question in, ranked archive hits out.
///
/// Three collaborators, each replaceable on its own, because each has a
/// different reason to be faked: [QueryEmbedder] needs a model, [PassageIndex]
/// holds the archive's vectors (in an isolate, in the app), and the archive
/// repository turns passage ids into paths the answer can cite. The retrieval
/// eval swaps the first two for committed vectors and keeps the third, so it
/// measures the hits the app would build.
library;

import 'dart:typed_data';

import '../../core/result.dart';
import '../agent/archive_repository.dart';
import 'vector_math.dart';

/// One stored passage, as the index knows it.
class PassageRef {
  const PassageRef({
    required this.id,
    required this.recordingId,
    this.fromSegmentId,
    this.toSegmentId,
    this.noteId,
  });

  /// `passage_embeddings.id`.
  final int id;
  final int recordingId;
  final int? fromSegmentId;
  final int? toSegmentId;
  final int? noteId;
}

/// A passage the index found, with its cosine to the question.
class PassageMatch {
  const PassageMatch(this.passage, this.score);

  final PassageRef passage;
  final double score;
}

/// Embeds a question, ready to search with: query prompt applied, truncated
/// and re-normalised to the stored width.
abstract interface class QueryEmbedder {
  /// The active vector space — `modelId@dim`. Search only compares against
  /// passages stored under the same key.
  String get key;

  Future<Result<Float32List>> embedQuery(String question);
}

/// The archive's vectors, searchable.
abstract interface class PassageIndex {
  /// The [limit] passages nearest [query], best first, among those stored
  /// under [key]. [excludeRecordings] are skipped — soft-deleted recordings,
  /// whose text search would not show either.
  Future<List<PassageMatch>> nearest(
    Float32List query,
    int limit, {
    required String key,
    Set<int> excludeRecordings = const {},
  });
}

/// A [PassageIndex] over vectors already in memory.
///
/// What the app's index isolate runs inside, and what the eval runs directly.
class InMemoryPassageIndex implements PassageIndex {
  InMemoryPassageIndex({
    required this.key,
    required this.dim,
    required List<PassageRef> passages,
    required Float32List matrix,
  }) : _passages = passages,
       _matrix = matrix {
    if (matrix.length != passages.length * dim) {
      throw ArgumentError(
        '${passages.length} passages need ${passages.length * dim} floats, '
        'got ${matrix.length}',
      );
    }
  }

  /// Builds the matrix from one vector per passage.
  factory InMemoryPassageIndex.from({
    required String key,
    required int dim,
    required List<(PassageRef, Float32List)> rows,
  }) {
    final matrix = Float32List(rows.length * dim);
    for (final (i, (_, vector)) in rows.indexed) {
      matrix.setRange(i * dim, (i + 1) * dim, vector);
    }
    return InMemoryPassageIndex(
      key: key,
      dim: dim,
      passages: [for (final (ref, _) in rows) ref],
      matrix: matrix,
    );
  }

  final String key;
  final int dim;
  final List<PassageRef> _passages;
  final Float32List _matrix;

  int get length => _passages.length;

  @override
  Future<List<PassageMatch>> nearest(
    Float32List query,
    int limit, {
    required String key,
    Set<int> excludeRecordings = const {},
  }) async =>
      nearestNow(query, limit, key: key, excludeRecordings: excludeRecordings);

  /// [nearest], synchronously — for the isolate that owns this index.
  List<PassageMatch> nearestNow(
    Float32List query,
    int limit, {
    required String key,
    Set<int> excludeRecordings = const {},
  }) {
    // A question embedded in one space and an index stored in another would
    // still produce scores. They would just mean nothing.
    if (key != this.key || query.length != dim) return const [];
    return [
      for (final (:row, :score) in topK(
        _matrix,
        query,
        limit,
        accept: excludeRecordings.isEmpty
            ? null
            : (row) => !excludeRecordings.contains(_passages[row].recordingId),
      ))
        PassageMatch(_passages[row], score),
    ];
  }
}

/// What search by meaning gave back.
sealed class SemanticOutcome {
  const SemanticOutcome();
}

final class SemanticHits extends SemanticOutcome {
  const SemanticHits(this.hits);

  final List<ArchiveHit> hits;
}

/// Search by meaning could not run for this question. Not a failed answer:
/// keyword search and recency still carry it.
final class SemanticUnavailable extends SemanticOutcome {
  const SemanticUnavailable(this.reason);

  final String reason;
}

/// What `ArchiveAnswerer` asks.
abstract interface class SemanticRetriever {
  Future<SemanticOutcome> search(String question, {required int limit});
}

/// [SemanticRetriever] over an embedder, an index and the archive.
class ArchiveSemanticRetriever implements SemanticRetriever {
  ArchiveSemanticRetriever({
    required this.embedder,
    required this.index,
    required this.archive,
  });

  final QueryEmbedder embedder;
  final PassageIndex index;
  final ArchiveRepository archive;

  @override
  Future<SemanticOutcome> search(String question, {required int limit}) async {
    final embedded = await embedder.embedQuery(question);
    final vector = switch (embedded) {
      Ok(:final value) => value,
      Err() => null,
    };
    if (vector == null) {
      return SemanticUnavailable(
        embedded.failureOrNull?.message ?? 'the model did not answer',
      );
    }
    final matches = await index.nearest(
      vector,
      limit,
      key: embedder.key,
      excludeRecordings: await archive.deletedRecordingIds(),
    );
    return SemanticHits(await archive.passageHits(matches));
  }
}
