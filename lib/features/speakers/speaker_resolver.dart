/// Matching a voice against the ones already known.
///
/// Ported from `GhostPepper/SpeakerIdentity/SpeakerIdentityResolver.swift` and
/// specified in `docs/eng/06-ported-logic.md` §5.
///
/// Pure Dart: no drift, no sherpa, no Flutter. The embedding arrives from the
/// ASR isolate and the known speakers arrive from the repository, and this
/// decides what to do with them — which is what makes the whole identity
/// question testable without a model file or a database.
///
/// **The product rule this exists under: auto-attribution is a suggestion,
/// never truth.** The user can always rename, split and merge, and
/// `speaker_samples` keeps every embedding so the archive can be re-clustered
/// when the threshold changes. The threshold is measured per speaker model and
/// comes from that model's catalog entry ([SpeakerTuning]).
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// A speaker as the resolver needs to see one.
///
/// Deliberately not the drift row: the resolver compares vectors and knows
/// nothing about storage.
class KnownSpeaker {
  const KnownSpeaker({
    required this.id,
    required this.embedding,
    required this.updateCount,
    this.displayName,
  });

  final int id;
  final Float32List embedding;

  /// How many segments have been folded into [embedding]. Weights the running
  /// average, so an established voice is not dragged around by one noisy
  /// sample.
  final int updateCount;

  final String? displayName;
}

/// What the resolver decided.
sealed class SpeakerMatch {
  const SpeakerMatch();
}

/// This voice is one already known. [merged] is the updated profile to store.
final class MatchedSpeaker extends SpeakerMatch {
  const MatchedSpeaker({
    required this.id,
    required this.merged,
    required this.distance,
  });

  final int id;
  final Float32List merged;

  /// Cosine distance to the stored profile before merging. Kept for the log —
  /// when attribution is wrong, this is the number that says how close it was.
  final double distance;
}

/// A voice not heard before, in a piece long enough to describe it.
///
/// Not yet a reason to enrol one: that takes [SpeakerTuning.isEnoughToEnroll].
final class EnrollSpeaker extends SpeakerMatch {
  const EnrollSpeaker({required this.embedding});

  /// The candidate, unit length.
  final Float32List embedding;
}

/// Not attributed, and deliberately so.
final class NoSpeaker extends SpeakerMatch {
  const NoSpeaker(this.reason);

  final String reason;

  @override
  String toString() => 'NoSpeaker($reason)';
}

/// The knobs, per `docs/eng/06-ported-logic.md` §5.
class SpeakerTuning {
  const SpeakerTuning({
    required this.matchDistanceThreshold,
    this.minimumMatchDuration = const Duration(seconds: 1),
    this.minimumEnrollDuration = const Duration(seconds: 2),
    this.minimumEnrollEvidence,
    this.minimumEnrollShare,
    this.ignoresMixedPieces = false,
  });

  /// Cosine distance at or below which two embeddings are the same person.
  ///
  /// Comes from the model's catalog entry, not from here: it is a property of
  /// the embedding space, and a value carried across a model swap is worse
  /// than no value at all.
  final double matchDistanceThreshold;

  /// Below this, do not embed at all. A second of audio does not describe a
  /// voice.
  final Duration minimumMatchDuration;

  /// Below this, match but never enrol.
  ///
  /// Creating a speaker from one second of noisy phone audio produces a false
  /// identity — and a false identity is worse than none, because every later
  /// segment that matches it inherits the mistake.
  final Duration minimumEnrollDuration;

  /// How much speech has to agree on a new voice before it is enrolled, in one
  /// piece or several.
  ///
  /// From the model's catalog entry, like [matchDistanceThreshold]: how often a
  /// short piece misses its own speaker is a property of the model. Null means
  /// the model has no floor, and one piece of [minimumEnrollDuration] enrols.
  final Duration? minimumEnrollEvidence;

  /// How large a part of the speech heard so far a new voice has to be, once
  /// that is more than [minimumEnrollEvidence].
  ///
  /// From the model's catalog entry too. The longer a recording runs, the more
  /// pieces miss their own speaker, and the likelier it is that enough of them
  /// agree by accident. Null keeps the floor where it is however long the
  /// recording, and it means nothing without [minimumEnrollEvidence].
  ///
  /// Re-detect speakers holds every voice it leaves to it, unless it was told
  /// how many people there were (`redetectedVoices`).
  final double? minimumEnrollShare;

  /// Whether a piece with two people in it is kept from founding a voice
  /// ([isMixed]). From the model's catalog entry, where it was measured.
  final bool ignoresMixedPieces;

  /// Whether a piece whose halves are [halvesApart] is to be treated as two
  /// people: they are further apart than one person may be from themselves.
  ///
  /// No threshold of its own. Null is a piece too short to ask.
  bool isMixed(double? halvesApart) =>
      ignoresMixedPieces &&
      halvesApart != null &&
      halvesApart > matchDistanceThreshold;

  /// Whether [heard] is enough speech to enrol a new voice on.
  ///
  /// [speechSoFar] is how much the recording has given to attribute up to now.
  /// Left out by a pass that hears the whole recording before it names anybody
  /// (Re-detect speakers): the floor then does not grow, and the share is asked
  /// about at the end ([isEnoughOf]).
  bool isEnoughToEnroll(
    Duration heard, {
    Duration speechSoFar = Duration.zero,
  }) {
    final floor = minimumEnrollEvidence;
    if (floor == null) return true;
    return heard >= floor && isEnoughOf(speechSoFar, heard: heard);
  }

  /// Whether [heard] is [minimumEnrollShare] of [speech] or more.
  bool isEnoughOf(Duration speech, {required Duration heard}) =>
      heard >= speech * (minimumEnrollShare ?? 0);
}

/// Decides who spoke.
///
/// [known] is the full set of speakers in the archive, read once per recording
/// — the candidate is compared against every one of them, and doing that as a
/// query per utterance would put a database round trip inside the capture path.
SpeakerMatch resolveSpeaker({
  required Float32List candidate,
  required List<KnownSpeaker> known,
  required Duration audioDuration,
  required SpeakerTuning tuning,
}) {
  if (audioDuration < tuning.minimumMatchDuration) {
    return const NoSpeaker('segment shorter than the match floor');
  }
  if (!isUsableEmbedding(candidate)) {
    return const NoSpeaker('embedding empty, zero, or not finite');
  }

  final normalized = l2Normalize(candidate);

  KnownSpeaker? nearest;
  var nearestDistance = double.infinity;
  for (final speaker in known) {
    if (!isUsableEmbedding(speaker.embedding)) continue;
    final distance = cosineDistance(normalized, l2Normalize(speaker.embedding));
    if (distance < nearestDistance) {
      nearestDistance = distance;
      nearest = speaker;
    }
  }

  if (nearest != null && nearestDistance <= tuning.matchDistanceThreshold) {
    return MatchedSpeaker(
      id: nearest.id,
      merged: mergeEmbedding(
        nearest.embedding,
        nearest.updateCount,
        normalized,
      ),
      distance: nearestDistance,
    );
  }

  if (audioDuration < tuning.minimumEnrollDuration) {
    // Long enough to compare against a profile, too short to become one.
    // Leaving it unattributed is the honest outcome.
    return const NoSpeaker('segment shorter than the enrol floor');
  }

  return EnrollSpeaker(embedding: normalized);
}

/// True when a vector describes something.
///
/// A zero vector has no direction, so its cosine distance to everything is 1
/// and it would silently become "no match, enrol a new speaker" for every
/// segment.
bool isUsableEmbedding(Float32List v) {
  if (v.isEmpty) return false;
  var sum = 0.0;
  for (final x in v) {
    if (!x.isFinite) return false;
    sum += x * x;
  }
  return sum > 0;
}

/// Scales [v] to unit length. Returns it unchanged when there is nothing to
/// scale — an empty or zero vector has no direction to preserve.
Float32List l2Normalize(Float32List v) {
  if (v.isEmpty) return v;
  var sum = 0.0;
  for (final x in v) {
    sum += x * x;
  }
  if (sum <= 0) return v;

  final scale = 1 / math.sqrt(sum);
  final out = Float32List(v.length);
  for (var i = 0; i < v.length; i++) {
    out[i] = v[i] * scale;
  }
  return out;
}

/// `1 - cos(a, b)`, in `[0, 2]`.
///
/// Computes the full form rather than assuming unit vectors: the callers here
/// do normalize, but a stored profile from an older build might not, and a
/// silently wrong distance is the hardest kind of bug to see in attribution.
double cosineDistance(Float32List a, Float32List b) {
  if (a.isEmpty || b.isEmpty || a.length != b.length) return 2;

  var dot = 0.0;
  var normA = 0.0;
  var normB = 0.0;
  for (var i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    normA += a[i] * a[i];
    normB += b[i] * b[i];
  }
  if (normA <= 0 || normB <= 0) return 2;

  return 1 - (dot / (math.sqrt(normA) * math.sqrt(normB)));
}

/// Folds [incoming] into [current], each weighted by how established it is.
///
/// One new sample is an [incoming] of weight 1; a whole profile carries the
/// number of samples folded into it.
///
/// Both sides are normalized before averaging and the result is renormalized
/// after — without the second step the profile drifts toward the origin as it
/// accumulates, and every distance to it grows.
Float32List mergeEmbedding(
  Float32List current,
  int currentUpdateCount,
  Float32List incoming, {
  int incomingUpdateCount = 1,
}) {
  final a = l2Normalize(current);
  final b = l2Normalize(incoming);
  if (a.isEmpty) return b;
  if (b.isEmpty || a.length != b.length) return a;

  final wa = math.max(currentUpdateCount, 1).toDouble();
  final wb = math.max(incomingUpdateCount, 1).toDouble();
  final total = wa + wb;

  final merged = Float32List(a.length);
  for (var i = 0; i < a.length; i++) {
    merged[i] = ((a[i] * wa) + (b[i] * wb)) / total;
  }
  return l2Normalize(merged);
}

/// The normalized mean of [embeddings] — a profile built from samples.
///
/// Every vector is normalized before it is added and the sum after, for the
/// reason [mergeEmbedding] gives. Vectors of a different width from the first
/// are skipped rather than averaged into nonsense.
Float32List meanEmbedding(List<Float32List> embeddings) {
  if (embeddings.isEmpty) return Float32List(0);
  final dim = embeddings.first.length;
  final sum = Float32List(dim);
  for (final embedding in embeddings) {
    if (embedding.length != dim) continue;
    final unit = l2Normalize(embedding);
    for (var i = 0; i < dim; i++) {
      sum[i] += unit[i];
    }
  }
  return l2Normalize(sum);
}
