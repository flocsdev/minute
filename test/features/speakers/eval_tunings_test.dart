/// The eval tools measure with the numbers the app ships.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/models/model_catalog.dart';

import '../../../tool/eval_support.dart';

void main() {
  test('every offered speaker model is measured at its catalog values', () {
    final offered = {
      for (final spec in speakerCatalog)
        if (!spec.isRetired) spec.assets.single.fileName: spec,
    };
    expect(speakerModelTunings.keys.toSet(), offered.keys.toSet());

    offered.forEach((file, spec) {
      final tuning = speakerModelTunings[file];
      expect(
        tuning?.matchDistanceThreshold,
        spec.matchDistanceThreshold,
        reason: file,
      );
      expect(
        tuning?.minimumEnrollEvidence,
        spec.minimumEnrollEvidence,
        reason: file,
      );
      expect(
        tuning?.minimumEnrollShare,
        spec.minimumEnrollShare,
        reason: file,
      );
      expect(
        tuning?.ignoresMixedPieces,
        spec.ignoresMixedPieces,
        reason: file,
      );
      expect(
        speakerClusterThreshold,
        spec.clusterThreshold,
        reason: file,
      );
      expect(
        speakerTurnSplitThreshold,
        spec.turnSplitThreshold,
        reason: file,
      );
    });
  });
}
