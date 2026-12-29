/// The detail screen's state matrix, decided without a widget tree.
///
/// The rule under test: a working state is claimed only from a job that is
/// active, and a written summary is never hidden behind one
/// (`docs/design/02-minute-detail-status.md`).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart' show LlmReadiness;
import 'package:minute/core/result.dart';
import 'package:minute/features/cleanup/cleanup_service.dart';
import 'package:minute/features/cleanup/summary_service.dart';
import 'package:minute/features/library/minute_status.dart';
import 'package:minute/features/library/retranscribe_job.dart';
import 'package:minute/features/library/recording.dart';

Recording _recording({
  RecordingLifecycle state = RecordingLifecycle.ready,
  String? llmModelId,
  bool summaryPending = false,
}) => Recording(
  id: 1,
  uuid: 'r1',
  title: 'Platform sync',
  startedAt: DateTime(2026, 7, 21, 14, 30),
  endedAt: DateTime(2026, 7, 21, 15, 12),
  duration: const Duration(minutes: 42),
  kind: RecordingKind.meeting,
  audioPath: null,
  audioRetained: false,
  asrModelId: 'sensevoice-small-int8-2025-09-09',
  effectiveSampleRate: 16000,
  state: state,
  errorMessage: null,
  llmModelId: llmModelId,
  summaryPending: summaryPending,
);

final _summary = Note(
  id: 1,
  uuid: 'n1',
  recordingId: 1,
  title: 'Summary',
  body: 'The audit closes on the 23rd.',
  kind: NoteKind.summary,
  generatedBy: 'qwen3-1.7b-q4-k-m',
  generatedAt: DateTime(2026, 7, 21, 15, 13),
  updatedAt: DateTime(2026, 7, 21, 15, 13),
);

SummaryState _job(SummaryStatus status, {int? part, int? parts}) =>
    SummaryState(recordingId: 1, status: status, part: part, parts: parts);

SummarySlot _slot({
  Recording? recording,
  Note? summary,
  SummaryState? job,
  LlmReadiness readiness = LlmReadiness.ready,
  TranscriptStatus transcript = const TranscriptAsTranscribed(),
  bool hasTranscript = true,
  bool beingRecorded = false,
}) => summarySlotFor(
  recording: recording ?? _recording(),
  summary: summary,
  points: null,
  actions: null,
  job: job,
  readiness: readiness,
  transcript: transcript,
  hasTranscript: hasTranscript,
  beingRecorded: beingRecorded,
);

void main() {
  group('summarySlotFor', () {
    test('a written summary wins, and carries a rewrite in progress', () {
      final slot = _slot(summary: _summary, job: _job(SummaryStatus.running));
      expect(slot, isA<SummaryWritten>());
      expect((slot as SummaryWritten).job?.status, SummaryStatus.running);
    });

    test('a finished job on a written summary is not a rewrite', () {
      final slot = _slot(summary: _summary, job: _job(SummaryStatus.done));
      expect((slot as SummaryWritten).job, isNull);
    });

    test('a rewrite that failed is said over the summary it left', () {
      final slot = _slot(
        summary: _summary,
        job: const SummaryState(
          recordingId: 1,
          status: SummaryStatus.failed,
          failure: AppFailure(FailureKind.engineFailed, 'Out of patience.'),
        ),
      );
      expect((slot as SummaryWritten).job, isNull);
      expect(slot.failure, 'Out of patience.');
    });

    for (final status in [
      SummaryStatus.waiting,
      SummaryStatus.loading,
      SummaryStatus.running,
    ]) {
      test('an active ${status.name} job with no summary is working', () {
        expect(_slot(job: _job(status)), isA<SummaryWorking>());
      });
    }

    test('done with no note is not working — it is not written', () {
      // A job that ended without writing anything (nothing usable came back
      // and the parser dropped it) must not keep a band up.
      expect(_slot(job: _job(SummaryStatus.done)), isA<SummaryAbsent>());
    });

    test('a failure is carried to the button', () {
      final slot = _slot(
        job: const SummaryState(
          recordingId: 1,
          status: SummaryStatus.failed,
          failure: AppFailure(FailureKind.engineFailed, 'Out of patience.'),
        ),
      );
      expect((slot as SummaryAbsent).failure, 'Out of patience.');
    });

    test('one asked for online says why, on a phone that can write none', () {
      const job = SummaryState(
        recordingId: 1,
        status: SummaryStatus.failed,
        place: SummaryPlace.online,
        failure: AppFailure(FailureKind.networkUnavailable, 'No answer.'),
      );
      for (final readiness in LlmReadiness.values) {
        final slot = _slot(job: job, readiness: readiness);
        expect((slot as SummaryAbsent).failure, 'No answer.');
        expect(slot.place, SummaryPlace.online);
      }
    });

    test('owed by the queue reads as queued', () {
      final slot = _slot(recording: _recording(summaryPending: true));
      expect((slot as SummaryAbsent).queued, isTrue);
    });

    test('waits for an unfinished transcript', () {
      for (final transcript in const [
        TranscriptTranscribing(3),
        TranscriptStalled(),
        TranscriptFailed(null),
      ]) {
        final slot = _slot(transcript: transcript);
        expect((slot as SummaryBlocked).reason, SummaryBlock.transcript);
      }
    });

    test('waits for a recording that is still being made', () {
      for (final heard in [true, false]) {
        final slot = _slot(beingRecorded: true, hasTranscript: heard);
        expect((slot as SummaryBlocked).reason, SummaryBlock.transcript);
      }
      // Not where none will be written when it ends.
      expect(
        _slot(beingRecorded: true, readiness: LlmReadiness.unsupportedDevice),
        isA<SummaryUnavailable>(),
      );
    });

    test('waits for cleanup only when the queue owes it', () {
      final owed = _slot(
        recording: _recording(summaryPending: true),
        transcript: const TranscriptCleaning(),
      );
      expect((owed as SummaryBlocked).reason, SummaryBlock.cleanup);

      // Nobody asked for one: cleaning is no reason to hide the button.
      final notOwed = _slot(transcript: const TranscriptCleaning());
      expect(notOwed, isA<SummaryAbsent>());
    });

    test('nothing to summarize without speech', () {
      final slot = _slot(hasTranscript: false);
      expect((slot as SummaryBlocked).reason, SummaryBlock.nothingToSummarize);
    });

    test('the device decides before the button does', () {
      expect(_slot(readiness: LlmReadiness.checking), isA<SummaryChecking>());
      for (final readiness in [
        LlmReadiness.notDownloaded,
        LlmReadiness.unsupportedDevice,
        LlmReadiness.unsupportedModel,
      ]) {
        final slot = _slot(readiness: readiness);
        expect((slot as SummaryUnavailable).readiness, readiness);
      }
    });
  });

  group('summaryJobWord and fraction', () {
    test('names the step', () {
      expect(
        summaryJobWord(_job(SummaryStatus.waiting)),
        'WAITING FOR THE MODEL',
      );
      expect(summaryJobWord(_job(SummaryStatus.loading)), 'LOADING THE MODEL');
      expect(summaryJobWord(_job(SummaryStatus.running)), 'WRITING');
      expect(
        summaryJobWord(_job(SummaryStatus.running), rewriting: true),
        'REWRITING',
      );
      expect(
        summaryJobWord(_job(SummaryStatus.running, part: 2, parts: 5)),
        'WRITING PART 2 OF 5',
      );
    });

    test('counts finished passes, and has no total for one pass', () {
      expect(
        summaryJobFraction(_job(SummaryStatus.running, part: 2, parts: 5)),
        closeTo(0.2, 1e-9),
      );
      expect(summaryJobFraction(_job(SummaryStatus.running)), isNull);
      expect(summaryJobFraction(_job(SummaryStatus.waiting)), isNull);
    });
  });

  group('transcriptStatusFor', () {
    TranscriptStatus status({
      Recording? recording,
      bool running = false,
      bool recleaning = false,
      CleanupProgress? cleanup,
      RetranscribeJob? again,
    }) => transcriptStatusFor(
      recording: recording ?? _recording(),
      segmentCount: 3,
      transcriptionRunning: running,
      recleaning: recleaning,
      cleanup: cleanup,
      again: again,
    );

    test('transcribing only while a replay is actually running', () {
      final transcribing = _recording(state: RecordingLifecycle.transcribing);
      expect(
        status(recording: transcribing, running: true),
        isA<TranscriptTranscribing>(),
      );
      expect(status(recording: transcribing), isA<TranscriptStalled>());
    });

    test('an on-demand clean-up counts as cleaning', () {
      final s = status(
        recleaning: true,
        cleanup: const CleanupProgress(recordingId: 1, done: 3, total: 14),
      );
      expect((s as TranscriptCleaning).done, 3);
      expect(s.total, 14);
    });

    test('an unknown total is not drawn as zero', () {
      final s = status(
        recleaning: true,
        cleanup: const CleanupProgress(recordingId: 1, done: 0, total: 0),
      );
      expect((s as TranscriptCleaning).total, isNull);
    });

    test('a failure outlives the run that produced it', () {
      final s = status(
        cleanup: const CleanupProgress(
          recordingId: 1,
          done: 2,
          total: 7,
          failure: AppFailure(FailureKind.engineFailed, 'Stopped.'),
        ),
      );
      expect((s as TranscriptCleanupFailed).message, 'Stopped.');
    });

    test('model-cleaned versus rule-cleaned', () {
      expect(
        status(recording: _recording(llmModelId: 'qwen3-1.7b-q4-k-m')),
        isA<TranscriptCleaned>(),
      );
      expect(status(), isA<TranscriptAsTranscribed>());
    });

    test('transcribing again is the job, not the row, which stays ready', () {
      final s = status(
        again: const RetranscribeRunning(done: 3, total: 14, language: 'de'),
      );
      expect((s as TranscriptRetranscribing).done, 3);
      expect(s.total, 14);
    });

    test('a re-run that stopped says nothing was replaced', () {
      final s = status(
        again: const RetranscribeFailed(
          'Stopped for a recording. The transcript is unchanged.',
          stoppedForRecording: true,
        ),
      );
      expect(s, isA<TranscriptNotReplaced>());
      expect((s as TranscriptNotReplaced).stoppedForRecording, isTrue);
    });

    test('a cleanup after a successful re-run shows as cleaning', () {
      // The job is gone once the swap is done; the model pass that follows
      // reports through the row like any other.
      final cleaning = _recording(state: RecordingLifecycle.cleaning);
      expect(status(recording: cleaning), isA<TranscriptCleaning>());
    });
  });

  test('a transcript is settled unless it is owed or being replaced, which '
      'the heading says too', () {
    for (final state in RecordingLifecycle.values) {
      for (final again in [
        null,
        const RetranscribeRunning(done: 1, total: 4),
        const RetranscribeFailed('It stopped.', stoppedForRecording: false),
      ]) {
        for (final running in [true, false]) {
          final recording = _recording(state: state);
          final heading = transcriptStatusFor(
            recording: recording,
            segmentCount: 3,
            transcriptionRunning: running,
            recleaning: false,
            cleanup: null,
            again: again,
          );
          expect(
            isTranscriptSettled(
              recording,
              retranscribing: again is RetranscribeRunning,
            ),
            switch (heading) {
              TranscriptTranscribing() ||
              TranscriptStalled() ||
              TranscriptRetranscribing() => false,
              _ => true,
            },
            reason: '$state, $again, running: $running',
          );
        }
      }
    }
  });

  group('defaultDetailView', () {
    DetailView? view(
      SummarySlot slot, [
      TranscriptStatus transcript = const TranscriptAsTranscribed(),
    ]) => defaultDetailView(slot: slot, transcript: transcript);

    test('the summary, when there is one or can be', () {
      final recording = _recording(summaryPending: true);
      for (final slot in [
        _slot(summary: _summary),
        _slot(),
        _slot(recording: recording),
        _slot(job: _job(SummaryStatus.running)),
        _slot(job: _job(SummaryStatus.failed)),
        _slot(transcript: const TranscriptCleaning()),
      ]) {
        expect(view(slot), DetailView.summary, reason: '$slot');
      }
    });

    test('the transcript, when no summary can exist here', () {
      for (final slot in [
        _slot(readiness: LlmReadiness.unsupportedDevice),
        _slot(readiness: LlmReadiness.notDownloaded),
        _slot(hasTranscript: false),
      ]) {
        expect(view(slot), DetailView.transcript, reason: '$slot');
      }
    });

    test('the transcript, when that is what stopped', () {
      const stalled = TranscriptStalled();
      expect(view(_slot(transcript: stalled), stalled), DetailView.transcript);
      expect(
        view(_slot(summary: _summary), const TranscriptFailed(null)),
        DetailView.transcript,
      );
    });

    test('the transcript, while that is what is being written', () {
      for (final transcript in const [
        TranscriptTranscribing(3),
        TranscriptRetranscribing(done: 1, total: 4),
      ]) {
        expect(
          view(_slot(summary: _summary, transcript: transcript), transcript),
          DetailView.transcript,
          reason: '$transcript',
        );
        // It is known before the model is.
        expect(
          view(_slot(readiness: LlmReadiness.checking), transcript),
          DetailView.transcript,
        );
      }
    });

    test('nothing yet, while the model is being looked for', () {
      expect(view(_slot(readiness: LlmReadiness.checking)), isNull);
    });
  });
}
