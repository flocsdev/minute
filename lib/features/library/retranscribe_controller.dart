/// *Transcribe again* and *Transcribe now*: wiring between the detail screen
/// and the replay.
///
/// *Transcribe now* is for a recording that was never transcribed
/// ([RetranscribeController.transcribeOwed]). The rest is *Transcribe again*:
/// the work is `DeferredTranscriber.transcribe(replace: true)`, which keeps
/// the old transcript until the new one is complete
/// (`docs/eng/14-retranscribe-plan.md`). This owns what surrounds it: the
/// language for this run only, the processing keep-alive, the per-recording
/// job the transcript heading reads, and owing the summary again afterwards.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/logging.dart';
import '../../core/models/spoken_language.dart';
import '../../core/result.dart';
import '../capture/asr/deferred_transcriber.dart';
import '../capture/transcript_follow_up.dart';
import 'retranscribe_job.dart';

export 'retranscribe_job.dart';

final retranscribeProvider =
    NotifierProvider<RetranscribeController, Map<int, RetranscribeJob>>(
      RetranscribeController.new,
    );

class RetranscribeController extends Notifier<Map<int, RetranscribeJob>> {
  @override
  Map<int, RetranscribeJob> build() => const {};

  /// Transcribes [recordingId] again with the selected recogniser, told
  /// [language] (a code, or null to detect) where it can be told one.
  ///
  /// Never throws; the outcome is in [state] — gone on success, a
  /// [RetranscribeFailed] otherwise.
  Future<void> start(int recordingId, {required String? language}) async {
    if (state[recordingId] is RetranscribeRunning) return;

    final transcriber = await ref.read(deferredTranscriberProvider.future);
    final spec = await ref.read(asrModelSpecProvider.future);
    final paths = await ref.read(asrModelPathsProvider.future);
    if (transcriber == null || paths == null) {
      _set(
        recordingId,
        const RetranscribeFailed(
          'The transcription model is not on this device. '
          '${DeferredTranscriber.unchanged}',
          stoppedForRecording: false,
        ),
      );
      return;
    }

    // This run only. The Settings value is what the next recording gets; a
    // language chosen here for one old meeting must not change that.
    final told = languagePinFor(spec, language).forcedLanguage;
    final runPaths = paths.withForcedLanguage(told);
    _set(recordingId, RetranscribeRunning(language: told));

    final progress = transcriber.progress
        .where((p) => p.recordingId == recordingId && p.chunksTotal > 0)
        .listen((p) {
          final job = state[recordingId];
          if (job is RetranscribeRunning) {
            _set(recordingId, job.progressed(p.chunksDone, p.chunksTotal));
          }
        });

    // Android freezes a cached app ten seconds after the user leaves it. A
    // replay is minutes; the claim is what keeps it running.
    final processing = ref.read(processingKeepAliveProvider);
    await processing.acquire();
    var handedOff = false;
    try {
      final result = await transcriber.transcribe(
        recordingId,
        runPaths,
        replace: true,
      );
      await progress.cancel();

      switch (result) {
        case Err(:final failure):
          _set(
            recordingId,
            RetranscribeFailed(
              failure.message,
              stoppedForRecording: failure.kind == FailureKind.cancelled,
            ),
          );
          return;
        case Ok():
          _clear(recordingId);
      }

      // The summary was written from the transcript that is now gone.
      if (ref.read(summaryReadinessProvider) == LlmReadiness.ready) {
        try {
          await ref.read(summaryQueueProvider).owe(recordingId);
        } on Object catch (error) {
          logWarning('again', 'could not owe the summary', error);
        }
      }
      handedOff = true;
      unawaited(runTranscriptFollowUp(ref, recordingId, claim: processing));
    } on Object catch (error, stack) {
      await progress.cancel();
      logError('again', 'recording $recordingId failed', error, stack);
      _set(
        recordingId,
        const RetranscribeFailed(
          "Couldn't transcribe this recording again. "
          '${DeferredTranscriber.unchanged}',
          stoppedForRecording: false,
        ),
      );
    } finally {
      if (!handedOff) await processing.release();
    }
  }

  /// Transcribes a recording whose transcription is still owed, then hands it
  /// to the summary queue and search.
  ///
  /// Never throws, and leaves [state] alone: there is no transcript to keep, so
  /// the row's own `transcribing` state says what is happening. Returns once
  /// the transcript exists or the replay has stopped; the follow-up runs on.
  Future<Result<void>> transcribeOwed(int recordingId) async {
    // Taken on the tap, for the reason `CaptureController.stop` gives.
    final processing = ref.read(processingKeepAliveProvider);
    await processing.acquire();
    var handedOff = false;
    try {
      final transcriber = await ref.read(deferredTranscriberProvider.future);
      final paths = await ref.read(asrModelPathsProvider.future);
      if (transcriber == null || paths == null) {
        return const Err(
          AppFailure(
            FailureKind.modelMissing,
            'The transcription model is not on this device.',
          ),
        );
      }

      final result = await transcriber.transcribe(recordingId, paths);
      if (result.isOk) {
        handedOff = true;
        unawaited(runTranscriptFollowUp(ref, recordingId, claim: processing));
      }
      return result;
    } on Object catch (error, stack) {
      logError('transcribe', 'recording $recordingId failed', error, stack);
      return Err(
        AppFailure(
          FailureKind.engineFailed,
          "Couldn't transcribe this recording. The audio is unchanged.",
          cause: error,
        ),
      );
    } finally {
      if (!handedOff) await processing.release();
    }
  }

  /// The user has read the failure.
  void dismiss(int recordingId) => _clear(recordingId);

  void _set(int recordingId, RetranscribeJob job) {
    if (!ref.mounted) return;
    state = {...state, recordingId: job};
  }

  void _clear(int recordingId) {
    if (!ref.mounted || !state.containsKey(recordingId)) return;
    state = {...state}..remove(recordingId);
  }
}
