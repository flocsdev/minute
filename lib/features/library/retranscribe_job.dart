/// Where a *Transcribe again* run stands, as the screen needs it.
///
/// Pure, so `minute_status.dart` can decide the transcript heading from it
/// without depending on the controller that runs the job.
library;

/// One recording's run, while there is something to say about it.
sealed class RetranscribeJob {
  const RetranscribeJob();
}

final class RetranscribeRunning extends RetranscribeJob {
  const RetranscribeRunning({this.done = 0, this.total = 0, this.language});

  /// Chunks replayed, of [total]. Both zero until the first is done.
  final int done;
  final int total;

  /// The code the recogniser was told, or null for detected. Said in the
  /// snackbar when it finishes.
  final String? language;

  RetranscribeRunning progressed(int done, int total) =>
      RetranscribeRunning(done: done, total: total, language: language);
}

/// It stopped, and the old transcript is still the transcript.
final class RetranscribeFailed extends RetranscribeJob {
  const RetranscribeFailed(this.message, {required this.stoppedForRecording});

  final String message;

  /// Record took the recogniser. Not a fault, so it is not drawn as one.
  final bool stoppedForRecording;
}
