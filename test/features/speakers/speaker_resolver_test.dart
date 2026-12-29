/// Speaker identity resolution, per `docs/eng/06-ported-logic.md` §5.
///
/// The property this file exists to defend is not accuracy — accuracy depends
/// on a threshold nobody has tuned yet. It is the *direction of the error*:
/// when the resolver is wrong it must produce two entries for one person
/// rather than one entry for two people. Over-splitting is visible in the
/// transcript and one tap to fix; a false merge puts words in the wrong
/// person's mouth and nothing on screen says so.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/features/speakers/speaker_resolver.dart';

/// A deterministic unit vector, [angle] radians from the first axis in the
/// first two dimensions. Two of these are exactly `1 - cos(Δangle)` apart,
/// which makes distance assertions arithmetic rather than guesswork.
Float32List vectorAt(double angle, {int dim = 192}) {
  final v = Float32List(dim);
  v[0] = math.cos(angle);
  v[1] = math.sin(angle);
  return v;
}

/// The distance between two [vectorAt] vectors separated by [delta].
double distanceFor(double delta) => 1 - math.cos(delta);

const tuning = SpeakerTuning(matchDistanceThreshold: 0.25);

KnownSpeaker speaker(
  int id,
  Float32List embedding, {
  int updateCount = 1,
  String? name,
}) => KnownSpeaker(
  id: id,
  embedding: embedding,
  updateCount: updateCount,
  displayName: name,
);

void main() {
  group('l2Normalize', () {
    test('scales to unit length', () {
      final out = l2Normalize(Float32List.fromList([3, 4, 0]));
      expect(out[0], closeTo(0.6, 1e-6));
      expect(out[1], closeTo(0.8, 1e-6));
    });

    test('leaves a zero vector alone rather than dividing by nothing', () {
      final zero = Float32List(4);
      expect(l2Normalize(zero), zero);
    });

    test('leaves an empty vector alone', () {
      final empty = Float32List(0);
      expect(l2Normalize(empty), empty);
    });
  });

  group('cosineDistance', () {
    test('is zero for the same direction and two for the opposite', () {
      final a = vectorAt(0);
      expect(cosineDistance(a, a), closeTo(0, 1e-6));
      expect(cosineDistance(a, vectorAt(math.pi)), closeTo(2, 1e-6));
    });

    test('is one for orthogonal vectors', () {
      expect(
        cosineDistance(vectorAt(0), vectorAt(math.pi / 2)),
        closeTo(1, 1e-6),
      );
    });

    test('does not assume its inputs are normalized', () {
      // A stored profile from an older build might not be. A silently wrong
      // distance is the hardest kind of attribution bug to see.
      final a = Float32List.fromList([3, 0, 0]);
      final b = Float32List.fromList([9, 0, 0]);
      expect(cosineDistance(a, b), closeTo(0, 1e-6));
    });

    test('treats mismatched or empty vectors as maximally distant', () {
      expect(cosineDistance(Float32List(0), vectorAt(0)), 2);
      expect(cosineDistance(Float32List(4), Float32List(8)), 2);
      expect(cosineDistance(Float32List(4), Float32List(4)), 2);
    });
  });

  group('mergeEmbedding', () {
    test('a profile folded in carries its own weight', () {
      final merged = mergeEmbedding(
        vectorAt(0),
        1,
        vectorAt(math.pi / 2),
        incomingUpdateCount: 9,
      );
      expect(cosineDistance(merged, vectorAt(math.atan(9))), lessThan(1e-6));
    });

    test('a new profile moves halfway toward the second sample', () {
      final merged = mergeEmbedding(vectorAt(0), 1, vectorAt(math.pi / 2));
      // Equal weights, so the result bisects the two directions.
      expect(cosineDistance(merged, vectorAt(math.pi / 4)), closeTo(0, 1e-6));
    });

    test('an established profile barely moves', () {
      // Weighting by updateCount is what stops one noisy sample dragging a
      // voice that has been heard fifty times.
      final established = mergeEmbedding(vectorAt(0), 50, vectorAt(math.pi / 2));
      expect(cosineDistance(established, vectorAt(0)), lessThan(0.001));
    });

    test('the result stays unit length', () {
      // Without renormalizing after the average the profile creeps toward the
      // origin and every distance to it grows.
      final merged = mergeEmbedding(vectorAt(0), 3, vectorAt(math.pi / 3));
      var sum = 0.0;
      for (final x in merged) {
        sum += x * x;
      }
      expect(math.sqrt(sum), closeTo(1, 1e-5));
    });

    test('converges rather than oscillating', () {
      var profile = vectorAt(0);
      for (var i = 1; i <= 30; i++) {
        // Samples alternate either side of the true voice.
        final sample = vectorAt(i.isEven ? 0.3 : -0.3);
        profile = mergeEmbedding(profile, i, sample);
      }
      expect(cosineDistance(profile, vectorAt(0)), lessThan(0.05));
    });

    test('survives an empty side', () {
      expect(mergeEmbedding(Float32List(0), 1, vectorAt(0)).length, 192);
      expect(mergeEmbedding(vectorAt(0), 1, Float32List(0)).length, 192);
    });
  });

  group('isUsableEmbedding', () {
    test('rejects empty, zero, and non-finite vectors', () {
      // A zero vector has no direction, so it would fail to match anything and
      // silently enrol a new speaker on every single segment.
      expect(isUsableEmbedding(Float32List(0)), isFalse);
      expect(isUsableEmbedding(Float32List(192)), isFalse);
      expect(
        isUsableEmbedding(Float32List.fromList([1, double.nan, 0])),
        isFalse,
      );
      expect(
        isUsableEmbedding(Float32List.fromList([1, double.infinity, 0])),
        isFalse,
      );
    });

    test('accepts an ordinary vector', () {
      expect(isUsableEmbedding(vectorAt(0)), isTrue);
    });
  });

  group('resolveSpeaker', () {
    SpeakerMatch resolve(
      Float32List candidate, {
      List<KnownSpeaker> known = const [],
      Duration duration = const Duration(seconds: 5),
      SpeakerTuning t = tuning,
    }) => resolveSpeaker(
      candidate: candidate,
      known: known,
      audioDuration: duration,
      tuning: t,
    );

    test('a short segment is not embedded at all', () {
      final match = resolve(
        vectorAt(0),
        duration: const Duration(milliseconds: 800),
      );
      expect(match, isA<NoSpeaker>());
    });

    test('an unusable embedding is left unattributed', () {
      expect(resolve(Float32List(192)), isA<NoSpeaker>());
      expect(resolve(Float32List(0)), isA<NoSpeaker>());
    });

    test('the first voice in an empty archive is a new one', () {
      final match = resolve(Float32List.fromList([3, 4]));
      expect(match, isA<EnrollSpeaker>());
      // Unit length, whatever the model returned.
      expect((match as EnrollSpeaker).embedding[0], closeTo(0.6, 1e-6));
    });

    test('a near-identical voice matches and folds in', () {
      final match = resolve(
        vectorAt(0.05),
        known: [speaker(7, vectorAt(0), updateCount: 4)],
      );

      expect(match, isA<MatchedSpeaker>());
      final matched = match as MatchedSpeaker;
      expect(matched.id, 7);
      expect(matched.distance, lessThan(tuning.matchDistanceThreshold));
      // The merged profile sits between the two, nearer the established side.
      expect(cosineDistance(matched.merged, vectorAt(0)), lessThan(0.001));
    });

    test('the nearest of several is chosen', () {
      final match = resolve(
        vectorAt(1.0),
        known: [
          speaker(1, vectorAt(0)),
          speaker(2, vectorAt(1.02)),
          speaker(3, vectorAt(2.0)),
        ],
      );
      expect((match as MatchedSpeaker).id, 2);
    });

    test('enrols rather than reaching for a distant speaker', () {
      final match = resolve(
        vectorAt(math.pi / 2),
        known: [speaker(1, vectorAt(0))],
      );
      expect(match, isA<EnrollSpeaker>());
    });

    test('a speaker with a broken stored profile is skipped, not matched', () {
      final match = resolve(
        vectorAt(0),
        known: [speaker(1, Float32List(192)), speaker(2, vectorAt(0.05))],
      );
      expect((match as MatchedSpeaker).id, 2);
    });

    group('the enrol floor', () {
      test('between the two floors, matches but never enrols', () {
        const short = Duration(milliseconds: 1500);

        // Close to a known voice: still allowed to match.
        expect(
          resolve(
            vectorAt(0.05),
            known: [speaker(1, vectorAt(0))],
            duration: short,
          ),
          isA<MatchedSpeaker>(),
        );

        // Not close to anything: left unattributed rather than inventing a
        // person from a second and a half of room noise.
        expect(
          resolve(
            vectorAt(math.pi / 2),
            known: [speaker(1, vectorAt(0))],
            duration: short,
          ),
          isA<NoSpeaker>(),
        );
      });
    });
  });

  group('the threshold is biased against merging', () {
    // The decision recorded in the plan: when this is wrong it must over-split.
    // These tests are the bias, expressed as arithmetic.
    test('every offered speaker model has a measured threshold', () {
      // Thresholds are per embedding space and measured by
      // tool/speaker_eval.dart; a borrowed one looks calibrated and is not.
      for (final spec in speakerCatalog) {
        if (spec.isRetired) continue;
        expect(spec.matchDistanceThreshold, isNotNull, reason: spec.id);
        expect(spec.matchDistanceThreshold!, inExclusiveRange(0, 1));
      }
    });

    test('the default model has a measured floor for a new voice', () {
      // tool/voice_evidence_eval.dart, and its rule. Null is allowed for a
      // model the rule finds no floor for: it enrols on one piece.
      expect(defaultSpeakerModel.minimumEnrollEvidence, isNotNull);
      for (final spec in speakerCatalog) {
        final floor = spec.minimumEnrollEvidence;
        if (floor == null) continue;
        expect(spec.isRetired, isFalse, reason: spec.id);
        expect(floor.inSeconds, isIn([4, 6, 8, 10, 12]), reason: spec.id);
      }
    });

    test('a share of the speech is only measured beside a floor', () {
      expect(defaultSpeakerModel.minimumEnrollShare, isNotNull);
      for (final spec in speakerCatalog) {
        final share = spec.minimumEnrollShare;
        if (share == null) continue;
        expect(spec.minimumEnrollEvidence, isNotNull, reason: spec.id);
        expect(share, inExclusiveRange(0, 0.1), reason: spec.id);
      }
    });

    test('mixed pieces are only ignored beside a floor', () {
      // Without one nobody waits, and a mixed piece never gets a name.
      expect(defaultSpeakerModel.ignoresMixedPieces, isTrue);
      for (final spec in speakerCatalog) {
        if (!spec.ignoresMixedPieces) continue;
        expect(spec.minimumEnrollEvidence, isNotNull, reason: spec.id);
      }
    });

    test('a pair just past the shipped threshold stays separate', () {
      // Separated by a little more than the default model's threshold — the
      // band where a looser value would have called two people one.
      final shipped = defaultSpeakerModel.matchDistanceThreshold!;
      final delta = math.acos(1 - (shipped + 0.05));
      expect(distanceFor(delta), greaterThan(shipped));

      final match = resolveSpeaker(
        candidate: vectorAt(delta),
        known: [speaker(1, vectorAt(0))],
        audioDuration: const Duration(seconds: 5),
        tuning: SpeakerTuning(matchDistanceThreshold: shipped),
      );

      expect(
        match,
        isA<EnrollSpeaker>(),
        reason: 'two people, not one — the user can merge them in a tap',
      );
    });
  });
}
