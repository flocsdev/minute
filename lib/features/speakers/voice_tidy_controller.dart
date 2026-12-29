/// *Tidy voices*: wiring between the Settings row and the removal.
///
/// The work is `VoiceTidier`, and which voices go is `stray_voices.dart`. This
/// owns when it may be offered.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/logging.dart';
import '../../core/models/model_catalog.dart';
import '../../core/result.dart';
import '../library/voice_tidier.dart';
import 'redetect_controller.dart';
import 'stray_voices.dart';
import 'voice_learning_controller.dart';

final voiceTidierProvider = Provider<VoiceTidier>(
  (ref) => VoiceTidier(
    ref.watch(appDatabaseProvider),
    floors: {
      for (final spec in speakerCatalog) spec.id: ?spec.minimumEnrollEvidence,
    },
  ),
);

/// Whether a job is holding voices it has read.
///
/// Recording, transcribing, Re-detect and *Learn voices again* each read the
/// archive's voices once and write to them later, by id. A voice removed in
/// between would be matched and written to after it is gone.
final voicesInUseProvider = Provider.autoDispose<bool>(
  (ref) =>
      ref.watch(voicesReadElsewhereProvider) || ref.watch(redetectProvider) > 0,
);

/// The same without Re-detect, for Re-detect itself: it removes voices too,
/// and has to know whether anybody else holds them.
final voicesReadElsewhereProvider = Provider.autoDispose<bool>((ref) {
  final wait = ref.watch(indexWaitProvider);
  return wait == IndexWait.recording ||
      wait == IndexWait.transcription ||
      ref.watch(voiceLearningProvider) is VoiceLearningRunning;
});

final strayVoicesProvider = StreamProvider.autoDispose<StrayVoices>(
  (ref) => ref.watch(voiceTidierProvider).watch(),
);

/// What there is to tidy, or null when there is nothing or it has to wait.
final tidyOfferProvider = Provider.autoDispose<StrayVoices?>((ref) {
  if (ref.watch(voicesInUseProvider)) return null;
  final strays = ref.watch(strayVoicesProvider).value;
  return strays == null || strays.count == 0 ? null : strays;
});

final voiceTidyProvider = Provider<VoiceTidyController>(
  VoiceTidyController.new,
);

class VoiceTidyController {
  VoiceTidyController(this._ref);

  final Ref _ref;

  /// Removes the stray voices. Never throws, and a failure has changed nothing.
  Future<Result<TidiedVoices>> tidy() async {
    // Asked again: a queued import can start while the question is on screen.
    if (_ref.read(voicesInUseProvider)) {
      return const Err(
        AppFailure(
          FailureKind.cancelled,
          'Minute is working on a recording. No voices were removed. Try '
          'again when it has finished.',
        ),
      );
    }
    try {
      return Ok(await _ref.read(voiceTidierProvider).tidy());
    } on Object catch (error, stack) {
      logError('voices', 'could not tidy the voices', error, stack);
      return Err(
        AppFailure(
          FailureKind.io,
          "Couldn't remove the voices. Nothing was changed.",
          cause: error,
        ),
      );
    }
  }

  /// Puts them back. Throws when it could not, for the Undo bar to say so.
  Future<void> undo(TidiedVoices tidied) =>
      _ref.read(voiceTidierProvider).undo(tidied);
}
