/// What the detail screen says about a recording's summary and transcript.
///
/// Plain Dart over the facts the providers already hold, so the whole state
/// matrix is decided in one place and tested without a widget tree
/// (`docs/design/02-minute-detail-status.md` §2.3). Every input that could
/// make the screen claim work is happening is a fact about a job that is
/// actually running, never a cached event.
library;

import '../../app/bootstrap.dart' show LlmReadiness;
import '../cleanup/cleanup_service.dart';
import '../cleanup/summary_service.dart';
import 'recording.dart';
import 'retranscribe_job.dart';

// ── Which view ──────────────────────────────────────────────────────────────

/// The two halves of the detail screen.
enum DetailView { summary, transcript }

/// Which half a recording opens on, or null while that is not known yet.
///
/// The summary, because what came out of a conversation is what most people
/// open one for. The transcript when a summary cannot exist here, while the
/// transcript is being written, which is the part there is to read, and when it
/// has stopped: that is the state someone came to see, and its way out is over
/// there.
DetailView? defaultDetailView({
  required SummarySlot slot,
  required TranscriptStatus transcript,
}) => switch ((slot, transcript)) {
  (
    _,
    TranscriptTranscribing() ||
        TranscriptRetranscribing() ||
        TranscriptFailed() ||
        TranscriptStalled(),
  ) =>
    DetailView.transcript,
  (SummaryChecking(), _) => null,
  (SummaryUnavailable(), _) ||
  (SummaryBlocked(reason: SummaryBlock.nothingToSummarize), _) =>
    DetailView.transcript,
  (
    SummaryWritten() || SummaryWorking() || SummaryAbsent() || SummaryBlocked(),
    _,
  ) =>
    DetailView.summary,
};

// ── Summary ─────────────────────────────────────────────────────────────────

/// The one state the SUMMARY section is in.
sealed class SummarySlot {
  const SummarySlot();
}

/// A summary exists. [job] is set while it is being rewritten, and the old
/// text stays readable until the new one replaces it.
final class SummaryWritten extends SummarySlot {
  const SummaryWritten({
    required this.summary,
    this.points,
    this.actions,
    this.job,
    this.failure,
  });

  final Note summary;

  /// The shape's own list, under its own title.
  final Note? points;
  final Note? actions;
  final SummaryState? job;

  /// Why the last rewrite did not replace it.
  final String? failure;
}

/// A job is active and there is no summary yet.
final class SummaryWorking extends SummarySlot {
  const SummaryWorking(this.job);

  final SummaryState job;
}

/// No summary, and the user can write one now.
final class SummaryAbsent extends SummarySlot {
  const SummaryAbsent({
    this.queued = false,
    this.failure,
    this.place = SummaryPlace.automatic,
  });

  /// The summary queue owes this one; it will run on its own at the next
  /// launch or resume.
  final bool queued;

  /// The last attempt's reason, when it failed.
  final String? failure;

  /// Where that attempt was asked for, so the next one is too.
  final SummaryPlace place;
}

/// No summary, and one cannot be written until something else finishes.
final class SummaryBlocked extends SummarySlot {
  const SummaryBlocked(this.reason);

  final SummaryBlock reason;
}

enum SummaryBlock { transcript, cleanup, nothingToSummarize }

/// No summary, and this device cannot write one as things stand.
final class SummaryUnavailable extends SummarySlot {
  const SummaryUnavailable(this.readiness);

  /// Never `ready` or `checking`.
  final LlmReadiness readiness;
}

/// The device has not said what it can do yet. The section shows its label
/// and nothing else for that frame, rather than something that may be false.
final class SummaryChecking extends SummarySlot {
  const SummaryChecking();
}

SummarySlot summarySlotFor({
  required Recording recording,
  required Note? summary,
  required Note? points,
  required Note? actions,
  required SummaryState? job,
  required LlmReadiness readiness,
  required TranscriptStatus transcript,
  required bool hasTranscript,
  required bool beingRecorded,
}) {
  final active = job != null && job.isActive ? job : null;
  final failure = job?.status == SummaryStatus.failed
      ? job?.failure?.message
      : null;

  // A written summary is shown whatever else is true — including while it is
  // being rewritten. Hiding a finished summary behind a working band was half
  // of the bug this file exists to fix.
  if (summary != null) {
    return SummaryWritten(
      summary: summary,
      points: points,
      actions: actions,
      job: active,
      failure: failure,
    );
  }
  if (active != null) return SummaryWorking(active);

  // Asked of the recorder: the row says the same after the app was killed in
  // the middle of a recording, and then there is no more transcript to wait for.
  // And only where a summary will come of it.
  if (beingRecorded && readiness == LlmReadiness.ready) {
    return const SummaryBlocked(SummaryBlock.transcript);
  }

  switch (transcript) {
    case TranscriptTranscribing() || TranscriptStalled() || TranscriptFailed():
      return const SummaryBlocked(SummaryBlock.transcript);
    case TranscriptCleaning() when recording.summaryPending:
      // Owed, and the queue runs it after cleanup — summarizing the cleaned
      // text is cheaper and better. Offering a button here would start a
      // second job against half-cleaned text.
      return const SummaryBlocked(SummaryBlock.cleanup);
    default:
      break;
  }

  if (!hasTranscript) {
    return const SummaryBlocked(SummaryBlock.nothingToSummarize);
  }

  if (failure != null && job?.place == SummaryPlace.online) {
    // Whatever this device can do itself: the online model was asked for this
    // one, and why it did not write it is what there is to say.
    return SummaryAbsent(
      queued: recording.summaryPending,
      failure: failure,
      place: SummaryPlace.online,
    );
  }

  switch (readiness) {
    case LlmReadiness.checking:
      return const SummaryChecking();
    case LlmReadiness.notDownloaded ||
        LlmReadiness.unsupportedDevice ||
        LlmReadiness.unsupportedModel:
      return SummaryUnavailable(readiness);
    case LlmReadiness.ready:
      break;
  }

  return SummaryAbsent(
    queued: recording.summaryPending,
    failure: failure,
    // Only where a failure is what there is to try again.
    place: failure == null
        ? SummaryPlace.automatic
        : job?.place ?? SummaryPlace.automatic,
  );
}

/// The working state word for an active job.
String summaryJobWord(SummaryState job, {bool rewriting = false}) =>
    switch (job.status) {
      SummaryStatus.waiting => 'WAITING FOR THE MODEL',
      SummaryStatus.loading => 'LOADING THE MODEL',
      SummaryStatus.running => [
        rewriting ? 'REWRITING' : 'WRITING',
        if (job.part != null && job.parts != null)
          'PART ${job.part} OF ${job.parts}',
      ].join(' '),
      // Not reachable for an active job; named so the switch stays total.
      SummaryStatus.idle ||
      SummaryStatus.done ||
      SummaryStatus.failed => 'WRITING',
    };

/// How far through an active job is, or null when there is no total.
///
/// Counted in finished passes: part 2 of 5 is 20% done, not 40% — the second
/// pass has only just started.
double? summaryJobFraction(SummaryState job) {
  final part = job.part;
  final parts = job.parts;
  if (job.status != SummaryStatus.running || part == null || parts == null) {
    return null;
  }
  if (parts <= 0) return null;
  return (part - 1) / parts;
}

// ── Transcript ──────────────────────────────────────────────────────────────

/// The one state the TRANSCRIPT heading is in.
sealed class TranscriptStatus {
  const TranscriptStatus();
}

/// A deferred replay is running; the transcript fills in below.
final class TranscriptTranscribing extends TranscriptStatus {
  const TranscriptTranscribing(this.segments);

  final int segments;
}

/// Left in `transcribing` with nothing behind it — the app was killed or the
/// replay stopped. The audio decides what can be offered.
final class TranscriptStalled extends TranscriptStatus {
  const TranscriptStalled();
}

/// *Transcribe again* is running. The transcript below is still the old one,
/// and stays readable until the new one replaces it.
final class TranscriptRetranscribing extends TranscriptStatus {
  const TranscriptRetranscribing({required this.done, required this.total});

  /// Chunks replayed. [total] is zero until the first is done.
  final int done;
  final int total;
}

/// *Transcribe again* stopped. Nothing was replaced.
final class TranscriptNotReplaced extends TranscriptStatus {
  const TranscriptNotReplaced(
    this.message, {
    required this.stoppedForRecording,
  });

  final String message;

  /// Record took the recogniser — said plainly, not drawn as a fault.
  final bool stoppedForRecording;
}

/// Capture itself failed. Whatever was transcribed is still shown.
final class TranscriptFailed extends TranscriptStatus {
  const TranscriptFailed(this.message);

  final String? message;
}

/// The model pass is running, after a recording or on request.
final class TranscriptCleaning extends TranscriptStatus {
  const TranscriptCleaning({this.done, this.total});

  /// Null until the queue size is known.
  final int? done;
  final int? total;
}

/// The model pass stopped. The transcript is intact — cleaned where it got
/// to, raw where it did not.
final class TranscriptCleanupFailed extends TranscriptStatus {
  const TranscriptCleanupFailed(this.message);

  final String message;
}

/// The model pass has run over this transcript.
final class TranscriptCleaned extends TranscriptStatus {
  const TranscriptCleaned();
}

/// Only the rule pass has touched it.
final class TranscriptAsTranscribed extends TranscriptStatus {
  const TranscriptAsTranscribed();
}

/// Whether there is a transcript to summarize, clean or correct: false while
/// it is owed, or being replaced.
///
/// Decided from less than [transcriptStatusFor] needs, because a row in a list
/// asks it too.
bool isTranscriptSettled(Recording recording, {required bool retranscribing}) =>
    switch (recording.state) {
      RecordingLifecycle.transcribing => false,
      RecordingLifecycle.failed => true,
      RecordingLifecycle.recording ||
      RecordingLifecycle.cleaning ||
      RecordingLifecycle.ready => !retranscribing,
    };

TranscriptStatus transcriptStatusFor({
  required Recording recording,
  required int segmentCount,
  required bool transcriptionRunning,
  required bool recleaning,
  required CleanupProgress? cleanup,
  RetranscribeJob? again,
}) {
  switch (recording.state) {
    case RecordingLifecycle.failed:
      return TranscriptFailed(recording.errorMessage);
    case RecordingLifecycle.transcribing:
      return transcriptionRunning
          ? TranscriptTranscribing(segmentCount)
          : const TranscriptStalled();
    case RecordingLifecycle.recording ||
        RecordingLifecycle.cleaning ||
        RecordingLifecycle.ready:
      break;
  }

  // A re-run is only ever started on a `ready` recording, and the replay
  // leaves the row `ready` throughout — so it is the job, not the row, that
  // says it is happening.
  if (again case RetranscribeRunning(:final done, :final total)) {
    return TranscriptRetranscribing(done: done, total: total);
  }

  if (recording.state == RecordingLifecycle.cleaning || recleaning) {
    final known = cleanup != null && cleanup.total > 0;
    return TranscriptCleaning(
      done: known ? cleanup.done : null,
      total: known ? cleanup.total : null,
    );
  }

  if (again case RetranscribeFailed(
    :final message,
    :final stoppedForRecording,
  )) {
    return TranscriptNotReplaced(
      message,
      stoppedForRecording: stoppedForRecording,
    );
  }

  if (cleanup?.failure case final failure?) {
    return TranscriptCleanupFailed(failure.message);
  }

  return recording.isModelCleaned
      ? const TranscriptCleaned()
      : const TranscriptAsTranscribed();
}
