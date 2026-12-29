/// *Re-detect speakers*: wiring between the recording's menu and the job.
///
/// The work is `DiarizationService.redetect`. This owns the one thing about it
/// that something else has to know: that it is running.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/logging.dart';
import '../../core/result.dart';
import 'diarization_service.dart';
import 'voice_tidy_controller.dart';

/// How many recordings are having their speakers found again.
final redetectProvider = NotifierProvider<RedetectController, int>(
  RedetectController.new,
);

class RedetectController extends Notifier<int> {
  @override
  int build() => 0;

  /// Never throws. Null when the models it needs are not on the phone.
  Future<Result<DiarizationOutcome>?> redetect(
    int recordingId, {
    int? expectedSpeakers,
  }) async {
    // Counted to the last write, not only while the models listen: the job
    // compares against voices it read once and then puts them on lines.
    state++;
    try {
      final service = await ref.read(diarizationServiceProvider.future);
      return await service?.redetect(
        recordingId,
        expectedSpeakers: expectedSpeakers,
        voicesHeld: () => ref.read(voicesReadElsewhereProvider),
      );
    } on Object catch (error, stack) {
      logError('diarization', 'recording $recordingId failed', error, stack);
      return Err(
        AppFailure(
          FailureKind.engineFailed,
          "Couldn't separate the speakers. The transcript is unchanged.",
          cause: error,
        ),
      );
    } finally {
      if (ref.mounted) state--;
    }
  }
}
