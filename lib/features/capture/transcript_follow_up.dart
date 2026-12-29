/// What a recording is owed once its transcript exists: the summary, then
/// search by meaning, then names for older recordings, then its people and
/// topics.
///
/// One function for every way a transcript arrives on its own: Stop,
/// *Transcribe now* and *Transcribe again*. An import does its follow-up once
/// for a whole batch instead (`importQueueProvider`), and shares the part
/// nobody waits for ([catchUpArchive]).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/logging.dart';
import '../import/import_providers.dart';
import 'background/recording_keep_alive.dart';
import 'capture_controller.dart';

/// Writes every owed summary, then embeds [recordingId], then runs
/// [catchUpArchive], then releases [claim].
///
/// Never throws, because callers do not await it: whatever is not done here is
/// still owed on disk, and the next drain picks it up.
///
/// [claim] is the caller's own, already acquired, and handed over: the summary
/// queue holds one of its own, and releasing the caller's before that would
/// stop and restart the service in the gap between the two.
Future<void> runTranscriptFollowUp(
  Ref ref,
  int recordingId, {
  required ProcessingKeepAlive claim,
}) async {
  try {
    await ref.read(summaryQueueProvider).drain();
    // After the summary: that is what the user is waiting for, and it is
    // itself embedded as a passage. Only this recording: the backfill keeps
    // its own manners (`EmbeddingQueue`).
    final embeddings = await ref.read(embeddingQueueProvider.future);
    await embeddings?.drain(only: {recordingId});
  } on Object catch (error) {
    logWarning(
      'followup',
      'recording $recordingId: summary or search is still owed',
      error,
    );
  }
  try {
    await catchUpArchive(ref, recordingId);
  } finally {
    await claim.release();
  }
}

/// Names a few older recordings that are still called by their timestamp, then
/// reads [recordingId] and a few older ones into the index. Never throws.
///
/// The recordings that are left after that are read too, while the app is open
/// (`IndexService.catchUp`). This does not wait for them: they can be hours, and
/// the claim of whoever called is not theirs.
///
/// Last, because nobody is waiting for it. Both use the summary model, which the
/// summary left in memory and the search model never puts out, so neither order
/// loads it twice. Names go first, because a title is part of what the index
/// reads, and because they take seconds where it can take minutes.
///
/// A new name puts its recording back in the queue for search by meaning. The
/// backfill embeds it the next time the app is opened, and until then search
/// answers from the vectors it has.
Future<void> catchUpArchive(Ref ref, [int? recordingId]) async {
  try {
    final summaries = await ref.read(summaryServiceProvider.future);
    await summaries?.nameOwed(mayStart: () => mayUseModelUnasked(ref));
  } on Object catch (error) {
    logWarning('followup', 'older recordings are still not named', error);
  }
  try {
    final index = await ref.read(indexServiceProvider.future);
    if (index == null) return;
    await index.readOwed(recordingId);
    unawaited(index.catchUp());
  } on Object catch (error) {
    logWarning('followup', 'people and topics are still owed', error);
  }
}

/// [mayWorkUnasked], for work that needs the summary model.
bool mayUseModelUnasked(Ref ref) =>
    ref.read(llmReadinessProvider) == LlmReadiness.ready && mayWorkUnasked(ref);

/// Whether older recordings may go on being read into the index, asked between
/// one excerpt and the next: the app is in front, and nothing else wants the
/// phone.
///
/// Stricter than [mayWorkUnasked], which lets a little work follow a recording
/// with the app closed on Android. This is all that is owed, and with the app
/// closed it would be a warm pocket that nobody can account for.
///
/// `inactive` is still in front: a permission dialog, the notification shade.
bool mayCatchUpNow(Ref ref) {
  final inFront = switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.resumed || AppLifecycleState.inactive => true,
    _ => false,
  };
  return inFront &&
      _isFree(ref) &&
      !ref.read(summaryControllerProvider).values.any((job) => job.isActive);
}

/// Nothing is being recorded, imported or transcribed.
bool _isFree(Ref ref) {
  final capture = ref.read(captureControllerProvider);
  if (capture is! RecordIdle && capture is! RecordFailed) return false;
  return !transcriptsAreBeingMade(ref);
}

/// Whether a replay is running or waiting (`DeferredTranscriber.isBusy`), or a
/// file is on its way to one (`ImportQueue.isBusy`).
///
/// No language model may start then. Both drain what is owed when they are
/// done, so nothing that asks this has to ask again by itself.
bool transcriptsAreBeingMade(Ref ref) =>
    isImporting(ref) ||
    (ref.read(deferredTranscriberProvider).value?.isBusy ?? false);

/// Whether model work that nobody asked for may start now.
///
/// Asked before each recording by whatever goes through several. Record
/// starting stops one that is under way (`InferenceScheduler.requestPreempt`);
/// this is what keeps the next from starting beside it.
bool mayWorkUnasked(Ref ref) {
  if (!_isFree(ref)) return false;
  // iOS gives a backgrounded app seconds and no GPU. What was half done there
  // is only done again, but there is no point starting it.
  if (!Platform.isIOS) return true;
  return WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
}
