/// *Learn voices again*: wiring between the Settings row and the job.
///
/// The work is `VoiceLearningService.learn`. This owns what surrounds it: one
/// run at a time, giving way to Record, and the state the row reads.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/logging.dart';
import '../../core/result.dart';
import '../capture/capture_controller.dart';
import 'voice_learning_service.dart';

final voiceLearningProvider =
    NotifierProvider<VoiceLearningController, VoiceLearningState>(
      VoiceLearningController.new,
    );

sealed class VoiceLearningState {
  const VoiceLearningState();
}

final class VoiceLearningIdle extends VoiceLearningState {
  const VoiceLearningIdle();
}

final class VoiceLearningRunning extends VoiceLearningState {
  const VoiceLearningRunning({this.done = 0, this.total = 0});

  /// Recordings read so far, of [total]. Zero of zero while it is still
  /// working out which recordings to read.
  final int done;
  final int total;
}

final class VoiceLearningFinished extends VoiceLearningState {
  const VoiceLearningFinished(this.outcome);
  final VoiceLearningOutcome outcome;
}

final class VoiceLearningFailed extends VoiceLearningState {
  const VoiceLearningFailed(this.message);
  final String message;
}

class VoiceLearningController extends Notifier<VoiceLearningState> {
  @override
  VoiceLearningState build() => const VoiceLearningIdle();

  /// Runs the job. Never throws; the outcome is in [state].
  Future<void> start() async {
    if (state is VoiceLearningRunning) return;
    state = const VoiceLearningRunning();
    try {
      final service = await ref.read(voiceLearningServiceProvider.future);
      if (service == null) {
        state = const VoiceLearningFailed(
          'The speaker model is not on this phone.',
        );
        return;
      }
      final result = await service.learn(
        onProgress: (p) =>
            state = VoiceLearningRunning(done: p.done, total: p.total),
        // Record always wins. The job stops at its next recording and says
        // so; running it again picks up the voices still unknown.
        shouldYield: () =>
            ref.read(captureControllerProvider.notifier).isRecording,
      );
      state = switch (result) {
        Ok(:final value) => VoiceLearningFinished(value),
        Err(:final failure) => VoiceLearningFailed(failure.message),
      };
    } on Object catch (error, stack) {
      logError('voices', 'learning voices failed', error, stack);
      state = const VoiceLearningFailed("Couldn't learn the voices this time.");
    }
  }

  /// Clears a finished or failed run from the row.
  void dismiss() {
    if (state is! VoiceLearningRunning) state = const VoiceLearningIdle();
  }
}
