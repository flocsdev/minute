/// The recordings search by meaning has not read yet, and the loop that reads
/// them.
///
/// The `SummaryQueue` pattern: owing is a row (`recordings.embedded_at` null),
/// so it survives the process; this drains those rows; and nothing in Dart has
/// to remember to owe — triggers re-queue a recording whenever its words
/// change (`embeddings.drift`).
///
/// Two kinds of drain, because they deserve different manners:
///
/// - **The recording that just finished** ([drain] with `only`), straight after
///   its summary under the keep-alive Stop already holds. One recording, and
///   the one the next question is most likely about.
/// - **The backfill** — everything older. Possibly hundreds of hours, which is
///   minutes of CPU nobody asked for at that moment, so it follows the user's
///   *Older recordings* setting and the battery ([backfillAllowed]), runs only
///   while the app is open, and stops at the next batch when Record starts.
///
/// Plain Dart over injected collaborators, like the services it drives.
library;

import 'dart:async';
import 'dart:typed_data';

import '../../core/logging.dart';
import '../../core/result.dart';
import 'embedding_repository.dart';
import 'embedding_service.dart';
import 'passages.dart';

class EmbeddingQueue {
  EmbeddingQueue({
    required this.repository,
    required this.embedder,
    required this.canRun,
    required this.backfillAllowed,
    this.onPreemptRequested,
    this.tuning = const PassageTuning(),
    this.batchTexts = 32,
  });

  final EmbeddingRepository repository;
  final DocumentEmbedder embedder;

  /// Whether embedding may *start* now — the model is here, no replay is
  /// running. Checked before every recording.
  final bool Function() canRun;

  /// Whether the backfill may take another older recording: the user's
  /// setting and the battery. Never consulted for `only` recordings.
  final Future<bool> Function() backfillAllowed;

  /// `InferenceScheduler.onPreemptRequested`. Record starting stops a drain at
  /// the next batch boundary rather than at the end of a recording.
  final void Function() Function(void Function())? onPreemptRequested;

  final PassageTuning tuning;

  /// Texts handed to the model per call, so preemption is checked often.
  final int batchTexts;

  Future<void>? _draining;
  int _generation = 0;

  /// Embeds what is owed: [only] those recordings when given, otherwise the
  /// backfill. Joins a drain already running.
  ///
  /// A drain for [only] that arrives while a backfill runs waits for it and
  /// then runs — it is never swallowed by a drain that might stop for the
  /// battery before reaching it.
  Future<void> drain({Set<int>? only}) {
    final running = _draining;
    if (running != null) {
      if (only == null) return running;
      return running.then((_) => drain(only: only));
    }
    final future = _drain(only).whenComplete(() => _draining = null);
    _draining = future;
    return future;
  }

  Future<void> _drain(Set<int>? only) async {
    final generation = ++_generation;
    var preempted = false;
    final unsubscribe = onPreemptRequested?.call(() => preempted = true);

    try {
      // A model or width change since the last drain: the old vectors are in
      // another space and cannot be searched with the new ones (D3).
      final dropped = await repository.purgeOtherSpaces(
        embedder.modelId,
        embedder.format.storedDim,
      );
      if (dropped > 0) {
        logInfo('embed', 'dropped $dropped vectors from another model');
      }

      final tried = <int>{};
      while (!preempted && canRun() && generation == _generation) {
        final next = await repository.nextOwed(only: only, skip: tried);
        if (next == null) return;
        if (only == null && !await backfillAllowed()) {
          logInfo('embed', 'backfill paused by the power setting');
          return;
        }
        tried.add(next);

        final outcome = await _embedOne(next, isPreempted: () => preempted);
        if (outcome == _Outcome.stop) return;
      }
    } finally {
      unsubscribe?.call();
    }
  }

  Future<_Outcome> _embedOne(
    int recordingId, {
    required bool Function() isPreempted,
  }) async {
    final started = DateTime.now();
    await repository.markInProgress(recordingId);
    final content = await repository.contentOf(recordingId);
    if (content == null) return _Outcome.next;

    final passages = passagesFor(
      recordingId: recordingId,
      segments: content.segments,
      notes: content.notes,
      tuning: tuning,
    );
    final texts = [
      for (final p in passages)
        embedder.format.document(p.body, title: content.title),
    ];

    final vectors = <Float32List>[];
    for (var at = 0; at < texts.length; at += batchTexts) {
      if (isPreempted()) {
        await repository.releaseInProgress(recordingId);
        return _Outcome.stop;
      }
      final end = (at + batchTexts).clamp(0, texts.length);
      final result = await embedder.embedDocuments(texts.sublist(at, end));
      switch (result) {
        case Ok(:final value):
          vectors.addAll(value);
        case Err(:final failure):
          await repository.releaseInProgress(recordingId);
          logWarning(
            'embed',
            'recording $recordingId not embedded: ${failure.message}',
          );
          // No memory is "not now" for every recording, not just this one.
          return failure.kind == FailureKind.outOfMemory
              ? _Outcome.stop
              : _Outcome.next;
      }
    }

    final stored = await repository.replacePassages(
      recordingId: recordingId,
      passages: passages,
      vectors: vectors,
      modelId: embedder.modelId,
      dim: embedder.format.storedDim,
    );
    logInfo(
      'embed',
      stored
          ? 'recording $recordingId: ${passages.length} passages in '
                '${DateTime.now().difference(started).inMilliseconds} ms'
          : 'recording $recordingId changed while it was embedded; still owed',
    );
    return _Outcome.next;
  }

  /// Stops a running drain at its next recording. For a model being deleted.
  void cancel() => _generation++;
}

enum _Outcome { next, stop }
