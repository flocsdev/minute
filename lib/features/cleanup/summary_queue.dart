/// The summaries this phone still owes, and the loop that writes them.
///
/// A summary used to be fired from Stop and forgotten: an in-memory job with
/// no record that it was owed. If the process died before it finished — the
/// user swiped the app away, the OS reclaimed it, Android froze it after they
/// switched apps — the recording simply never got one, and the screen that
/// should have said so had nothing to say.
///
/// Now owing a summary is a row (`recordings.summaryPendingSince`), written
/// before any of the work starts, and this drains those rows: after a
/// recording, at launch, and whenever the app comes back to the front. A
/// summary that was interrupted is written the next time the app is open.
///
/// Plain Dart over injected collaborators, like the services it drives.
library;

import 'dart:async';

import '../../core/logging.dart';
import '../capture/background/recording_keep_alive.dart';
import '../library/recording.dart' show RecordingLifecycle;
import '../library/recording_repository.dart';

class SummaryQueue {
  SummaryQueue({
    required this.repository,
    required this.summarize,
    required this.keepAlive,
    required this.canRun,
  });

  final RecordingRepository repository;

  /// Writes one summary. `SummaryController.summarize` in the app, which owns
  /// the readiness check and the progress state the detail screen shows.
  final Future<void> Function(int recordingId) summarize;

  /// Held while draining, so the work survives the user leaving the app.
  final ProcessingKeepAlive keepAlive;

  /// Whether LLM work may *start* now.
  ///
  /// False while summaries are unavailable (no model, still probing), and on
  /// iOS while the app is in the background: iOS gives a backgrounded app
  /// seconds and no GPU at all, so a summary started there fails partway and
  /// spends one of its attempts doing it. Checked before each summary, so a
  /// drain that is under way stops at the next boundary.
  final bool Function() canRun;

  Future<void>? _draining;

  /// Records that [recordingId] is owed a summary.
  ///
  /// Call this *before* the work that precedes the summary — cleanup, deferred
  /// transcription — so a process that dies during that work still leaves the
  /// debt on disk.
  Future<void> owe(int recordingId) =>
      repository.markSummaryPending(recordingId);

  /// Writes every owed summary, oldest first. Joins a drain already running.
  Future<void> drain() =>
      _draining ??= _drain().whenComplete(() => _draining = null);

  /// As [drain], for when what writes summaries has changed. A drain already
  /// running may have tried some with what was there before, so this one starts
  /// after it.
  Future<void> drainAgain() async {
    await _draining;
    await drain();
  }

  Future<void> _drain() async {
    // Each recording is tried at most once per drain. Running out of memory
    // leaves a summary owed without counting an attempt, and without this a
    // busy phone would retry the same one in a tight loop.
    final tried = <int>{};
    var holding = false;

    try {
      while (true) {
        if (!canRun()) return;
        final owed = await repository.pendingSummaries();
        final next = owed.where((id) => !tried.contains(id)).firstOrNull;
        if (next == null) return;

        if (!holding) {
          await keepAlive.acquire();
          holding = true;
        }

        tried.add(next);
        try {
          await summarize(next);
        } on Object catch (error, stack) {
          // One recording failing must not strand the rest of the queue.
          logError('summary', 'queued summary for $next failed', error, stack);
        }
      }
    } finally {
      if (holding) await keepAlive.release();
    }
  }

  /// Finishes what a dead process left in `cleaning`.
  ///
  /// The transcript is complete in that state — cleanup only ever adds a
  /// cleaned version beside the raw text, and the screen falls back to the raw
  /// text for every segment it did not reach. So the recording is marked ready
  /// rather than re-cleaned unasked, and owed its summary. *Clean up transcript* is
  /// one tap away if the user wants the rest.
  ///
  /// Call once, at launch, before the first [drain] — the only moment when
  /// nothing can legitimately be cleaning.
  Future<void> recoverInterrupted() async {
    try {
      final stuck = await repository.recordingsInState(
        RecordingLifecycle.cleaning,
      );
      for (final id in stuck) {
        logWarning('summary', 'recording $id was left cleaning; marking ready');
        await repository.setState(id, RecordingLifecycle.ready);
        await repository.markSummaryPending(id);
      }
    } on Object catch (error) {
      logWarning('summary', 'could not recover interrupted cleanup', error);
    }
  }
}
