/// Transcribing a recording after it was made, rather than while it is made.
///
/// The live path has to keep up with a microphone. Everything that follows from
/// that is a compromise: the recogniser gets two threads so it does not starve
/// the audio callback, it runs on a device that is simultaneously encoding WAVs
/// and driving a UI, and on a long meeting it does all of that while the phone
/// heats into thermal throttling — which is exactly when the real-time factor
/// has to hold.
///
/// Deferred capture removes the deadline. During the recording nothing is
/// loaded and nothing is decoded; audio goes to disk and that is all. Afterwards
/// the same engine, the same VAD tuning and the same segmentation run against
/// the same audio with the machine to themselves. The transcript is the one the
/// recogniser would have produced if it had never been in a hurry.
///
/// **What this is not.** It is not a different algorithm and it does not change
/// segment boundaries — those come from the VAD either way, and replaying a
/// contiguous stream through it gives the same cuts. What it buys is compute:
/// the room to run a larger model than the live path could keep up with, and no
/// contention with capture. If the transcript is wrong because the audio was
/// quiet or the model is small, this does not fix that.
///
/// Plain Dart with constructor-injected collaborators, like `CaptureSession`:
/// the engine is an interface, so this is testable without a model.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/inference/inference_scheduler.dart';
import '../../../core/logging.dart';
import '../../../core/memory_probe.dart';
import '../../../core/result.dart';
import '../../cleanup/cleanup_service.dart';
import '../../cleanup/rule_cleanup.dart';
import '../../library/recording.dart';
import '../../library/recording_repository.dart';
import '../../speakers/carry_speakers.dart';
import '../../speakers/speaker_attributor.dart';
import 'asr_engine.dart';
import 'replay_memory_guard.dart';

/// The sidecar that records where the interruptions were.
///
/// Lives beside the chunk WAVs rather than in the database, because it belongs
/// to the audio: it is meaningless without those files, and it should be
/// deleted with them. That also means it survives the app being killed
/// mid-transcription, which a list held in memory would not — and losing it
/// silently would produce a transcript that joins both sides of a hole.
const String gapsFileName = 'gaps.json';

/// Writes the sidecar. No file at all when the recording was never interrupted.
Future<void> writeGapSidecar(Directory dir, List<RecordedGap> gaps) async {
  if (gaps.isEmpty) return;
  final file = File(p.join(dir.path, gapsFileName));
  await file.writeAsString(jsonEncode([for (final gap in gaps) gap.toJson()]));
}

/// Reads the sidecar, or an empty list when there is none.
///
/// A malformed sidecar is treated as absent and logged. The alternative is
/// refusing to transcribe a recording whose audio is intact, which trades a
/// missing gap marker for a missing transcript.
Future<List<RecordedGap>> readGapSidecar(Directory dir) async {
  final file = File(p.join(dir.path, gapsFileName));
  if (!file.existsSync()) return const [];
  try {
    final decoded = jsonDecode(await file.readAsString()) as List<Object?>;
    return [
      for (final entry in decoded)
        RecordedGap.fromJson(entry! as Map<String, Object?>),
    ];
  } on Object catch (error) {
    logWarning('asr', 'gap sidecar unreadable; transcribing without it', error);
    return const [];
  }
}

/// Where a deferred transcription stands.
enum TranscriptionStatus { idle, running, done, failed }

class TranscriptionProgress {
  const TranscriptionProgress({
    required this.recordingId,
    required this.status,
    this.chunksDone = 0,
    this.chunksTotal = 0,
    this.failure,
  });

  final int recordingId;
  final TranscriptionStatus status;
  final int chunksDone;
  final int chunksTotal;
  final AppFailure? failure;

  double get fraction => chunksTotal == 0 ? 0 : chunksDone / chunksTotal;
}

/// Replays a captured recording through the recogniser.
class DeferredTranscriber {
  DeferredTranscriber({
    required this.repository,
    required this.engine,
    this.cleanup,
    this.ruleCleanup,
    this.attributor,
    this.scheduler,
    this.memoryGuard,
  });

  final RecordingRepository repository;
  final AsrEngine engine;

  /// Asked for room before the recogniser loads. Null skips the check — the
  /// tests that are about something else, and nothing more.
  final InferenceScheduler? scheduler;

  /// Watches memory between chunks. A replay that would not survive the next
  /// one unloads the language models, and stops if that is not enough. Null
  /// replays unguarded.
  final ReplayMemoryGuard? memoryGuard;

  /// Runs after the transcript exists, exactly as it does on the live path.
  final CleanupService? cleanup;

  /// The model-free cleanup, exactly as on the live path.
  final RuleCleanup? ruleCleanup;

  final SpeakerAttributor? attributor;

  final _progress = StreamController<TranscriptionProgress>.broadcast();
  final Map<int, Future<Result<void>>> _running = {};

  /// Completed while a recording holds the recogniser; see [hold]. A completer
  /// rather than a flag, so a replay that is waiting can be told.
  Completer<void> _hold = Completer<void>();

  bool get _held => _hold.isCompleted;

  /// One replay at a time. Two would share the one ASR isolate, and each
  /// `beginRecording` resets the engine under the other.
  Future<void> _lane = Future<void>.value();

  Stream<TranscriptionProgress> get progress => _progress.stream;

  /// True while a replay for [recordingId] is running or waiting its turn.
  bool isRunningFor(int recordingId) => _running.containsKey(recordingId);

  /// True while any replay holds or is waiting for the recogniser.
  ///
  /// Read by the summary queue before it starts LLM work: a summary that loads
  /// its model mid-replay puts both runtimes in memory at once, and on the
  /// 6 GB tier the scheduler makes room by unloading the recogniser the replay
  /// is still using.
  bool get isBusy => _running.isNotEmpty;

  /// Hands the recogniser to a recording until [release].
  ///
  /// For Record, which always wins (`CaptureController.start`). The live path
  /// and a replay share one ASR isolate, and beginning a recording resets the
  /// engine underneath a replay that is still feeding it — both transcripts
  /// come out wrong. A running replay stops at its next chunk boundary, and any
  /// that starts while held stops before its first; this returns when they all
  /// have. A chunk is at most thirty seconds of audio, so the wait is a second
  /// or two at replay speed.
  ///
  /// A held replay is cheap to stop and free to resume — it re-runs from its
  /// audio — which is why its row is left `transcribing` rather than failed,
  /// and why the result is [FailureKind.cancelled]: the caller's cue to run it
  /// again after the recording.
  Future<void> hold() async {
    if (!_held) _hold.complete();
    await Future.wait(_running.values);
  }

  /// Ends a [hold]. Replays started after this run normally.
  void release() {
    if (_held) _hold = Completer<void>();
  }

  /// Transcribes [recordingId] from its retained audio.
  ///
  /// Joins a replay already running or queued for the same recording.
  /// Re-runnable afterwards: the segments are replaced wholesale, which is what
  /// makes this the recovery path for a transcription interrupted by the app
  /// being killed.
  ///
  /// [modelPaths] is passed per call rather than held: the recogniser a
  /// recording is transcribed with is whichever is selected *now*, and
  /// re-running with a better model after downloading one is the point of
  /// keeping the audio.
  ///
  /// [replace] is *Transcribe again*, for a recording that already has a
  /// transcript: the row stays `ready`, the new segments are held in memory
  /// until the replay has finished, and only then swapped in, in one
  /// transaction. A replay that stops for any reason leaves the old transcript
  /// exactly as it was (`docs/eng/14-retranscribe-plan.md` §2).
  Future<Result<void>> transcribe(
    int recordingId,
    AsrModelPaths modelPaths, {
    bool replace = false,
  }) async {
    final existing = _running[recordingId];
    if (existing != null) return existing;
    _emit(recordingId, TranscriptionStatus.running);

    final job = _lane.then<Result<void>>(
      (_) async => _held
          ? Err<void>(replace ? _heldReplaceFailure : _heldFailure)
          : _run(recordingId, modelPaths, replace: replace),
    );
    // `_run` catches everything, so the lane never carries an error forward.
    _lane = job.then<void>((_) {});
    _running[recordingId] = job;
    final result = await job;

    _running.removeWhere((id, _) => id == recordingId);
    _emit(
      recordingId,
      result.isOk ? TranscriptionStatus.done : TranscriptionStatus.failed,
      failure: result.failureOrNull,
    );
    return result;
  }

  static const _heldFailure = AppFailure(
    FailureKind.cancelled,
    'Paused for a recording. It picks up again when the recording stops.',
  );

  /// Not resumed on its own, unlike [_heldFailure]: nothing is owed — the
  /// recording still has the transcript it had.
  static const _heldReplaceFailure = AppFailure(
    FailureKind.cancelled,
    'Stopped for a recording. The transcript is unchanged.',
  );

  static const String unchanged = 'The transcript is unchanged.';

  /// Shown when the recogniser cannot be loaded, or a replay had to stop
  /// because the next chunk would not have fitted. Says what is true — the
  /// audio is untouched — and the two things the user can do about it.
  static const String outOfMemoryMessage =
      'This speech model needs more memory than the phone has free. The '
      'audio is safe — try again with fewer apps open, or choose a smaller '
      'speech model.';

  /// Room for the recogniser, or the reason there is none.
  ///
  /// Asked before anything about the recording changes, so a refusal leaves a
  /// re-transcription of a finished recording exactly as it was, and a
  /// deferred one exactly as owed. Skipped when that recogniser is already
  /// resident: it needs no new memory, and probing would count it twice. The
  /// language models may then still be loaded beside it, and [_checkMemory] is
  /// what unloads them if the replay runs low.
  ///
  /// Throws [_Yielded] when a recording asks for the recogniser first.
  Future<Result<void>> _reserveRecogniser(AsrModelPaths modelPaths) async {
    final arbiter = scheduler;
    final estimate = modelPaths.residentEstimateBytes;
    if (arbiter == null || estimate == null) return const Ok(null);
    if (engine.loadedKey == modelPaths.loadKey) return const Ok(null);

    final room = await _unlessHeld(
      arbiter.reserve(ModelSlot.asr, ModelMemoryEstimate.resident(estimate)),
    );
    if (room case Err(:final failure)) {
      return Err(
        AppFailure(
          FailureKind.outOfMemory,
          outOfMemoryMessage,
          cause: failure,
        ),
      );
    }
    return const Ok(null);
  }

  /// Throws [_OutOfMemory] when the guard says the next chunk would not fit,
  /// and unloading the language models did not change that.
  Future<void> _checkMemory(String label) async {
    final guard = memoryGuard;
    if (guard == null) return;

    var verdict = await guard.check(label);
    if (verdict is MemoryLow && await _freeLanguageModels()) {
      logInfo(
        'asr',
        'memory low at $label: unloaded the language models, looking again',
      );
      verdict = await guard.check(label, afterFreeing: true);
    }
    if (verdict case MemoryLow(:final reason)) throw _OutOfMemory(reason);
  }

  /// True when a language model was unloaded.
  Future<bool> _freeLanguageModels() async {
    final arbiter = scheduler;
    if (arbiter == null) return false;
    return _unlessHeld(arbiter.freeForRecogniser(mayWaitForLlm: true));
  }

  /// What [makingRoom] returns, or [_Yielded] when a recording asks for the
  /// recogniser first.
  ///
  /// Unloading a language model waits for its generation in progress, which can
  /// take a minute, and [hold] waits for this replay. Without the race, Record
  /// would wait for a summary. The unload stays queued and runs when that
  /// generation ends.
  Future<T> _unlessHeld<T extends Object>(Future<T> makingRoom) async {
    final made = await Future.any<T?>([
      makingRoom,
      _hold.future.then((_) => null),
    ]);
    if (made == null) throw const _Yielded();
    return made;
  }

  Future<Result<void>> _run(
    int recordingId,
    AsrModelPaths modelPaths, {
    required bool replace,
  }) async {
    StreamSubscription<AsrOutput>? outputs;
    // Before the reservation, so no LLM job can unload the recogniser between
    // its load and the session that feeds it. Released once the replay's
    // last decode is done — cleanup, which follows, needs the LLM.
    final releaseRecogniser = scheduler?.claimRecogniser() ?? () {};
    try {
      final recording = await repository.byId(recordingId);
      final audioPath = recording?.audioPath;
      if (recording == null || audioPath == null) {
        return const Err(
          AppFailure(
            FailureKind.engineFailed,
            'The audio for this recording is no longer on the device.',
          ),
        );
      }
      // Replacing is only for a transcript that is finished and at rest. A
      // recording still being transcribed or cleaned would have its rows
      // swapped under the job writing them.
      if (replace && recording.state != RecordingLifecycle.ready) {
        return const Err(
          AppFailure(
            FailureKind.cancelled,
            'This recording is still being worked on. Try again once it is '
            'done.',
          ),
        );
      }

      final dir = Directory(audioPath);
      final chunks = await _chunkFiles(dir);
      if (chunks.isEmpty) {
        return const Err(
          AppFailure(
            FailureKind.engineFailed,
            'There is no audio to transcribe.',
          ),
        );
      }

      final room = await _reserveRecogniser(modelPaths);
      if (room case Err(:final failure)) return Err(failure);

      final gaps = await readGapSidecar(dir);
      // Indexed by the chunk they follow, so the replay loop is a lookup rather
      // than a scan per chunk.
      final gapsAfter = <int, RecordedGap>{
        for (final gap in gaps) gap.afterChunkIndex: gap,
      };

      if (!replace) {
        await repository.setState(recordingId, RecordingLifecycle.transcribing);
        // Replacing rather than appending. A re-run has to be able to follow
        // a run that died halfway, and appending would interleave two
        // attempts.
        await repository.deleteSegments(recordingId);
      }

      final loadTime = await engine.load(modelPaths);
      logInfo(
        'asr',
        'deferred: models ready in ${loadTime.inMilliseconds} ms '
            '(${modelPaths.modelId})',
      );
      memoryGuard?.reset();
      await _checkMemory('loaded');

      // No `wavDirectory`: the audio is already on disk, and passing one would
      // have the engine write a second copy of what it is reading.
      await engine.beginRecording(wavDirectory: null);

      if (!replace) {
        await cleanup?.beginRecording(recordingId);
        await attributor?.begin();
      }

      var nextIdx = 0;
      var writes = Future<void>.value();
      // Replace mode only: the whole new transcript, and what was heard for
      // each line, until the replay has finished and the swap can happen.
      final staged = <NewSegment>[];
      final heard = <int, AsrSegment>{};
      outputs = engine.results.listen((output) {
        if (output.segments.isEmpty) return;
        final rows = [
          for (final segment in output.segments)
            NewSegment(
              idx: nextIdx++,
              start: segment.start,
              end: segment.end,
              text: segment.text,
              isGap: segment.isGap,
            ),
        ];
        if (replace) {
          staged.addAll(rows);
          for (var i = 0; i < rows.length; i++) {
            heard[rows[i].idx] = output.segments[i];
          }
          return;
        }
        // Chained, never awaited inside the listener: the engine is streaming
        // and reordering these would scramble the transcript.
        writes = writes.then(
          (_) => repository.appendSegments(recordingId, rows),
        );
        if (ruleCleanup case final rules?) {
          writes = writes.then((_) => rules.apply(recordingId, rows));
        }

        final speakers = attributor;
        if (speakers != null) {
          for (var i = 0; i < rows.length; i++) {
            final segment = output.segments[i];
            final embedding = segment.embedding;
            final row = rows[i];
            if (embedding == null || row.isGap) continue;
            writes = writes.then(
              (_) => speakers.attribute(
                recordingId: recordingId,
                segmentIdx: row.idx,
                embedding: embedding,
                halvesApart: segment.halvesApart,
                start: row.start,
                end: row.end,
              ),
            );
          }
        }

        final cleanupService = cleanup;
        if (cleanupService != null) {
          for (final row in rows) {
            if (row.isGap) continue;
            cleanupService.enqueue(recordingId, idx: row.idx, text: row.text);
          }
        }
      });

      // A gap before any audio at all is recorded against -1.
      _insertGapAfter(gapsAfter, -1);

      for (var i = 0; i < chunks.length; i++) {
        // Awaited one at a time. This is the backpressure: the recogniser is
        // synchronous on the far side, and queueing a whole meeting's worth of
        // chunks at it would put the entire recording in the port's buffer.
        if (_held) throw const _Yielded();
        await engine.feedFile(chunks[i].path);
        _insertGapAfter(gapsAfter, i);
        _emit(
          recordingId,
          TranscriptionStatus.running,
          done: i + 1,
          total: chunks.length,
        );
        // Not after the last chunk: all that is left is the VAD tail, and
        // stopping there would throw away a finished replay to save one
        // segment's worth of memory.
        if (i + 1 < chunks.length) {
          await _checkMemory('chunk ${i + 1}/${chunks.length}');
        }
      }

      final summary = await engine.endRecording();
      releaseRecogniser();
      await writes;
      await outputs.cancel();
      outputs = null;

      logInfo(
        'asr',
        'deferred: ${summary.segmentCount} segments from ${chunks.length} '
            'chunks, speech '
            '${(summary.speechFraction * 100).toStringAsFixed(0)}% of '
            '${summary.audioIn.inSeconds} s, '
            'rtf ${summary.realTimeFactor.toStringAsFixed(3)}',
      );

      if (replace) {
        return await _swap(recordingId, modelPaths, staged, heard);
      }

      await repository.setTranscribedWith(
        recordingId,
        asrModelId: modelPaths.modelId,
        asrLanguage: modelPaths.forcedLanguage,
      );

      final cleanupService = cleanup;
      if (cleanupService != null && cleanupService.isActiveFor(recordingId)) {
        await repository.setState(recordingId, RecordingLifecycle.cleaning);
        await cleanupService.finish(recordingId);
      }
      await repository.setState(recordingId, RecordingLifecycle.ready);

      return const Ok(null);
    } on _Yielded {
      if (replace) {
        try {
          await engine.endRecording();
        } on Object catch (error) {
          logWarning('asr', 'again: closing the yielded replay failed', error);
        }
        return const Err(_heldReplaceFailure);
      }
      // Left `transcribing`, with whatever segments the replay had written:
      // the next run deletes them wholesale before it starts, and the state is
      // what tells the import queue and the detail screen that this is owed.
      try {
        await engine.endRecording();
      } on Object catch (error) {
        // The recording about to start resets the engine regardless.
        logWarning('asr', 'deferred: closing the yielded replay failed', error);
      }
      logInfo('asr', 'deferred: yielded the recogniser to a recording');
      return const Err(_heldFailure);
    } on _OutOfMemory catch (stop) {
      // Left `transcribing`, like a yield: the audio is intact and the
      // transcript is owed. What differs is the recogniser — kept loaded after
      // a yield because the recording about to start needs it, unloaded here
      // because it is the only model left that could be holding the memory.
      try {
        await engine.endRecording();
        await engine.unload();
      } on Object catch (error) {
        logWarning('asr', 'deferred: releasing the recogniser failed', error);
      }
      logWarning('asr', 'deferred: stopped before memory ran out (${stop.reason})');
      return Err(
        AppFailure(
          FailureKind.outOfMemory,
          replace ? '$outOfMemoryMessage $unchanged' : outOfMemoryMessage,
          cause: stop.reason,
        ),
      );
    } on Object catch (error, stack) {
      logError('asr', 'deferred transcription failed', error, stack);
      // Deliberately *not* marked failed: the audio is intact and this is
      // re-runnable, which is a different situation from a recording whose
      // capture broke. The state goes back to something the user can act on.
      await repository.setState(recordingId, RecordingLifecycle.ready);
      return Err(
        AppFailure(
          FailureKind.engineFailed,
          replace
              ? "Couldn't transcribe this recording again. $unchanged"
              : "Couldn't transcribe this recording. The audio is safe — you "
                    'can try again.',
          cause: error,
        ),
      );
    } finally {
      releaseRecogniser();
      await outputs?.cancel();
    }
  }

  /// The end of *Transcribe again*: the new transcript, decoded in full,
  /// replaces the old one, and the work that follows any transcript runs on
  /// it.
  Future<Result<void>> _swap(
    int recordingId,
    AsrModelPaths modelPaths,
    List<NewSegment> staged,
    Map<int, AsrSegment> heard,
  ) async {
    // A model told the wrong language, or audio that is all silence, can
    // produce nothing. Swapping that in would delete a transcript to make
    // room for none.
    if (!staged.any((s) => !s.isGap)) {
      return const Err(
        AppFailure(
          FailureKind.engineFailed,
          'Nothing was recognised this time. $unchanged',
        ),
      );
    }

    final old = await repository.segmentsOf(recordingId);
    final hadSpeakers = old.any((s) => s.speakerId != null);
    final speakers = hadSpeakers
        ? carrySpeakers(from: old, to: staged)
        : const <int, int>{};
    final embeddingModelId = attributor?.embeddingModelId;
    final samples = hadSpeakers && embeddingModelId != null
        ? [
            for (final row in staged)
              if ((speakers[row.idx], heard[row.idx]?.embedding) case (
                final speakerId?,
                final embedding?,
              ))
                NewSpeakerSample(
                  speakerId: speakerId,
                  start: row.start,
                  end: row.end,
                  embedding: embedding,
                  embeddingModelId: embeddingModelId,
                ),
          ]
        : null;

    await repository.replaceTranscript(
      recordingId,
      ReplacementTranscript(
        segments: staged,
        asrModelId: modelPaths.modelId,
        asrLanguage: modelPaths.forcedLanguage,
        speakers: speakers,
        samples: samples,
        samplesModelId: embeddingModelId,
      ),
    );
    logInfo(
      'asr',
      'again: ${staged.length} segments replaced recording $recordingId '
          '(${modelPaths.loadKey}), ${speakers.length} speakers carried',
    );

    // From here the new transcript is the record. Nothing below may report
    // "unchanged", so each step fails on its own and is logged.
    await _afterSwap(recordingId, staged, heard, attribute: !hadSpeakers);
    await repository.setState(recordingId, RecordingLifecycle.ready);
    return const Ok(null);
  }

  Future<void> _afterSwap(
    int recordingId,
    List<NewSegment> rows,
    Map<int, AsrSegment> heard, {
    required bool attribute,
  }) async {
    final speakers = attributor;
    // First-time attribution only: the old transcript had no voices to carry,
    // so this learns them the way any new recording would.
    if (attribute && speakers != null) {
      try {
        await speakers.begin();
        for (final row in rows) {
          final segment = heard[row.idx];
          final embedding = segment?.embedding;
          if (segment == null || embedding == null || row.isGap) continue;
          await speakers.attribute(
            recordingId: recordingId,
            segmentIdx: row.idx,
            embedding: embedding,
            halvesApart: segment.halvesApart,
            start: row.start,
            end: row.end,
          );
        }
      } on Object catch (error, stack) {
        logError('speakers', 'again: attribution failed', error, stack);
      }
    }

    try {
      await ruleCleanup?.apply(recordingId, rows);
    } on Object catch (error, stack) {
      logError('cleanup', 'again: rule cleanup failed', error, stack);
    }

    final cleanupService = cleanup;
    if (cleanupService == null) return;
    try {
      await cleanupService.beginRecording(recordingId);
      for (final row in rows) {
        if (row.isGap) continue;
        cleanupService.enqueue(recordingId, idx: row.idx, text: row.text);
      }
      if (cleanupService.isActiveFor(recordingId)) {
        await repository.setState(recordingId, RecordingLifecycle.cleaning);
        await cleanupService.finish(recordingId);
      }
    } on Object catch (error, stack) {
      logError('cleanup', 'again: model cleanup failed', error, stack);
    }
  }

  void _insertGapAfter(Map<int, RecordedGap> gaps, int chunkIndex) {
    final gap = gaps.remove(chunkIndex);
    if (gap == null) return;
    // Shifts the timeline as well as writing the marker, so everything after
    // the hole stays aligned to wall-clock rather than to audio position.
    engine.insertGap(gap.duration);
  }

  /// The chunk WAVs, in timeline order.
  ///
  /// Sorted by name, which the zero-padded `chunk_00000.wav` naming makes the
  /// same as sorting by index. A directory listing is not ordered.
  Future<List<File>> _chunkFiles(Directory dir) async {
    if (!dir.existsSync()) return const [];
    final files = <File>[
      await for (final entry in dir.list())
        if (entry is File && p.basename(entry.path).endsWith('.wav')) entry,
    ];
    files.sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
    return files;
  }

  void _emit(
    int recordingId,
    TranscriptionStatus status, {
    int done = 0,
    int total = 0,
    AppFailure? failure,
  }) {
    if (_progress.isClosed) return;
    _progress.add(
      TranscriptionProgress(
        recordingId: recordingId,
        status: status,
        chunksDone: done,
        chunksTotal: total,
        failure: failure,
      ),
    );
  }

  Future<void> dispose() async {
    if (!_progress.isClosed) await _progress.close();
  }
}

/// Thrown inside a replay when [DeferredTranscriber.hold] asks it to stop. Private: it never leaves `_run`.
class _Yielded implements Exception {
  const _Yielded();
}

/// Thrown inside a replay when the memory guard says the next chunk would not
/// fit. Private, like [_Yielded].
class _OutOfMemory implements Exception {
  const _OutOfMemory(this.reason);
  final String reason;
}
