/// The arithmetic of search by meaning. Pure, and small on purpose.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// The only way a vector is made fit to store or to search with.
///
/// The runtime returns the model's full width, already L2-normalised. Keeping
/// a Matryoshka prefix of it leaves a vector whose length is *below* one, and
/// a dot product of two such vectors is no longer their cosine — it is the
/// cosine scaled by how much of each vector's energy the prefix happened to
/// hold, which differs per passage and silently reorders every result. So:
/// truncate, then normalise again (`docs/eng/11-semantic-search-plan.md` §0.3).
///
/// Throws on a vector narrower than [dim] or one with no length at all: both
/// mean the model is not the one the caller thinks it is.
Float32List toStoredVector(Float32List full, int dim) {
  if (dim <= 0 || full.length < dim) {
    throw ArgumentError(
      'cannot keep $dim dimensions of a ${full.length}-wide vector',
    );
  }
  var sumSquares = 0.0;
  for (var i = 0; i < dim; i++) {
    sumSquares += full[i] * full[i];
  }
  if (sumSquares == 0 || sumSquares.isNaN) {
    throw ArgumentError('the vector has no length');
  }
  final scale = 1 / math.sqrt(sumSquares);
  final out = Float32List(dim);
  for (var i = 0; i < dim; i++) {
    out[i] = full[i] * scale;
  }
  return out;
}

/// The dot product, which for two stored vectors is their cosine.
double dot(Float32List a, Float32List b) {
  assert(a.length == b.length, 'vectors of ${a.length} and ${b.length}');
  var sum = 0.0;
  for (var i = 0; i < a.length; i++) {
    sum += a[i] * b[i];
  }
  return sum;
}

/// One scored row of a [topK] search.
typedef ScoredRow = ({int row, double score});

/// The [k] rows of [matrix] most similar to [query], best first.
///
/// [matrix] is row-major, `rows × query.length`. Brute force over every row:
/// sixty thousand passages at 256 dimensions is fifteen million multiply-adds,
/// which is milliseconds. An index waits for a measurement that asks for one.
///
/// [accept] filters rows before they are scored — soft-deleted recordings, a
/// recording the caller already has.
List<ScoredRow> topK(
  Float32List matrix,
  Float32List query,
  int k, {
  bool Function(int row)? accept,
}) {
  final dim = query.length;
  if (dim == 0 || k <= 0) return const [];
  final rows = matrix.length ~/ dim;

  // A small sorted buffer beats a heap at the k this app asks for (≤ 20).
  final best = <ScoredRow>[];
  for (var r = 0; r < rows; r++) {
    if (accept != null && !accept(r)) continue;
    final base = r * dim;
    var score = 0.0;
    for (var i = 0; i < dim; i++) {
      score += matrix[base + i] * query[i];
    }
    if (best.length == k && score <= best.last.score) continue;
    var at = best.length;
    while (at > 0 && best[at - 1].score < score) {
      at--;
    }
    best.insert(at, (row: r, score: score));
    if (best.length > k) best.removeLast();
  }
  return best;
}
