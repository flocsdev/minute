/// Turning files into minutes, one at a time.
///
/// Staging → transcode → recording row → the deferred replay. Each step is
/// something the app already does for its own recordings; what this class
/// owns is the order, the waiting, and saying where each file is
/// (`docs/eng/10-import-export.md` §2).
///
/// Plain Dart with every collaborator injected, like `SummaryQueue`: the
/// providers in `import_providers.dart` are the wiring, and the tests drive
/// this with fakes and no platform at all.
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/logging.dart';
import '../../core/result.dart';
import '../capture/asr/asr_engine.dart';
import '../capture/background/recording_keep_alive.dart';
import '../library/recording.dart';
import '../library/recording_repository.dart';
import 'audio_files.dart';
import 'import_staging.dart';
import 'transcode_isolate.dart';
import 'transcoder.dart';

/// Where a file is. A sealed class rather than an enum because every phase
/// carries different readings, and the tray draws each one.
sealed class ImportPhase {
  const ImportPhase();
}

/// Not started, or put back to wait.
final class ImportWaiting extends ImportPhase {
  const ImportWaiting(this.reason);

  /// Null when it is simply next in line.
  final ImportWaitReason? reason;
}

enum ImportWaitReason {
  /// A recording holds the recogniser.
  recording,

  /// The replay was stopped for a recording and will run again after it.
  pausedForRecording,
}

/// Fetching the speech model.
final class ImportPreparing extends ImportPhase {
  const ImportPreparing({this.receivedBytes = 0, this.totalBytes = 0});

  final int receivedBytes;
  final int totalBytes;

  double? get fraction => totalBytes == 0 ? null : receivedBytes / totalBytes;
}

/// Decoding the file into chunks.
final class ImportReading extends ImportPhase {
  const ImportReading({required this.read, required this.total});

  final Duration read;

  /// Zero when the container does not say.
  final Duration total;

  double? get fraction => total == Duration.zero
      ? null
      : (read.inMicroseconds / total.inMicroseconds).clamp(0.0, 1.0);
}

final class ImportTranscribing extends ImportPhase {
  const ImportTranscribing({this.done = 0, this.total = 0});

  final int done;
  final int total;

  double? get fraction => total == 0 ? null : done / total;
}

final class ImportFiled extends ImportPhase {
  const ImportFiled(this.recordedAt);

  /// The date it was filed under, which is the point of telling the user: an
  /// interview from three weeks ago is three weeks down the archive.
  final DateTime recordedAt;
}

/// The same file is already in the archive, or already on its way there.
final class ImportDuplicate extends ImportPhase {
  const ImportDuplicate();
}

final class ImportFailed extends ImportPhase {
  const ImportFailed(this.message);
  final String message;
}

/// One file's journey.
class ImportJob {
  const ImportJob({
    required this.id,
    required this.name,
    required this.phase,
    this.recordingId,
  });

  /// The staging directory's name, then the recording's uuid.
  final String id;

  /// The file's own name, as the user knew it.
  final String name;

  final ImportPhase phase;

  /// Set once the row exists, which is when there is something to open.
  final int? recordingId;

  bool get isFinished =>
      phase is ImportFiled || phase is ImportFailed || phase is ImportDuplicate;

  /// Waiting, fetching the model, or reading. Once the row exists the work is
  /// the recording's, and deleting the recording is how it is undone.
  bool get isCancellable =>
      recordingId == null &&
      (phase is ImportWaiting ||
          phase is ImportPreparing ||
          phase is ImportReading);

  ImportJob copyWith({ImportPhase? phase, int? recordingId}) => ImportJob(
    id: id,
    name: name,
    phase: phase ?? this.phase,
    recordingId: recordingId ?? this.recordingId,
  );
}

/// Starts a transcode. [spawnTranscode] in the app.
typedef TranscodeStarter =
    TranscodeJob Function({
      required String sourcePath,
      required Directory outDir,
      void Function(Duration read, Duration total)? onProgress,
    });

/// Makes the speech models present and returns their paths. Reports download
/// progress as `(received, total)` bytes.
typedef ModelPreparer =
    Future<Result<AsrModelPaths>> Function(
      void Function(int received, int total) onProgress,
    );

/// Runs the deferred replay for a recording. Reports `(done, total)` chunks.
///
/// [handOver] ends the queue's own claim on the recogniser. Call it once the
/// replay is on its way to one: the replay gives its claim up before cleanup,
/// which needs the language model, and a second claim would refuse that.
typedef Replay =
    Future<Result<void>> Function(
      int recordingId,
      AsrModelPaths paths,
      void Function(int done, int total) onProgress, {
      required void Function() handOver,
    });

/// Claims the recogniser, and returns once no language model is in memory.
/// What it returns gives the claim back, and may be called more than once.
typedef RecogniserTaker = Future<void Function()> Function();

class ImportQueue {
  ImportQueue({
    required this.staging,
    required this.repository,
    required this.chunkRoot,
    required this.prepareModels,
    required this.takeRecogniser,
    required this.replay,
    required this.canTranscribe,
    required this.keepAlive,
    required this.oweSummary,
    required this.afterDrain,
    TranscodeStarter? transcode,
  }) : _transcode = transcode ?? spawnTranscode;

  final ImportStaging staging;
  final RecordingRepository repository;

  /// Where recordings keep their chunk directories.
  final Future<Directory> Function() chunkRoot;

  final ModelPreparer prepareModels;

  /// Taken for each file before it is read, and not only for the replay after
  /// it. Reading an hour of audio takes minutes in which nothing uses the
  /// recogniser, and a language model loaded in them, or left from before, got
  /// the app killed on the S23.
  final RecogniserTaker takeRecogniser;

  final Replay replay;

  /// False while a recording is starting or running. The replay is held for
  /// the recording either way (`DeferredTranscriber.hold`); this is what lets
  /// the tray say *why* a file is waiting rather than showing it as failed.
  final bool Function() canTranscribe;

  /// Held from the moment a file is added until the summaries after it are
  /// written, so the work survives the user leaving the app.
  final ProcessingKeepAlive keepAlive;

  /// Marks a summary owed — before the transcription, the way Stop does, so a
  /// process that dies mid-replay still leaves the debt on disk.
  final Future<void> Function(int recordingId) oweSummary;

  /// Runs after the last file, with the keep-alive still held. The summary
  /// drain in the app.
  final Future<void> Function() afterDrain;

  final TranscodeStarter _transcode;

  final List<ImportJob> _jobs = [];
  final _changes = StreamController<List<ImportJob>>.broadcast();
  Future<void>? _draining;
  bool _holding = false;
  final Map<String, TranscodeJob> _transcodes = {};
  final Set<String> _cancelled = {};
  int _unreadable = 0;

  List<ImportJob> get jobs => List.unmodifiable(_jobs);
  Stream<List<ImportJob>> get changes => _changes.stream;

  /// True from when a file is accepted until none is left to work on.
  ///
  /// Wider than the claim: between two files, and while one waits for its
  /// model, nothing that nobody asked for may load a language model only to
  /// have it put out again. [afterDrain] finds it false.
  bool get isBusy => _jobs.any((job) => !job.isFinished);

  /// Admits files the platform has already copied into staging, and starts.
  ///
  /// Returns once they are admitted, not once they are imported — that is
  /// minutes of work, and [pump] is how to wait for it. Call while the app is
  /// in the foreground: the keep-alive is taken as the run starts, and Android
  /// will not start it from the background.
  Future<void> add(List<IncomingAudio> files) async {
    if (files.isEmpty) return;
    for (final file in files) {
      if (file.failed) {
        // Nothing was staged, so there is nothing to run — but a share that
        // silently does nothing is the worst answer to "did that work?".
        _jobs.add(
          ImportJob(
            id: 'unreadable-${_unreadable++}',
            name: file.name,
            phase: const ImportFailed(
              "Couldn't open this file. The original is unchanged.",
            ),
          ),
        );
        continue;
      }
      final staged = await staging.admit(file);
      final original = await _originalOf(staged);
      if (original != null) {
        // Said, not silently dropped: from the user's side they handed over a
        // file, and the answer is where it already is.
        await staging.remove(staged.id);
        _jobs.add(
          ImportJob(
            id: 'duplicate-${staged.id}',
            name: staged.name,
            phase: const ImportDuplicate(),
            recordingId: original,
          ),
        );
        continue;
      }
      await staging.remember(staged);
      _enqueue(staged);
    }
    _publish();
    unawaited(pump());
  }

  /// When [staged] is a file already imported or already queued: the
  /// recording to open (-1 when it is still queued and has none yet).
  /// Null when it is new — including when its earlier import failed or its
  /// recording was deleted, both of which make importing it again deliberate.
  Future<int?> _originalOf(StagedImport staged) async {
    final first = await staging.firstSeenAs(staged);
    if (first == null || first == staged.id) return null;
    // Still on its way: the duplicate waits on nothing and runs nothing.
    final queued = _byId(first);
    if (queued != null && !queued.isFinished) return queued.recordingId ?? -1;
    // Arrived: a duplicate only while its recording is still in the archive.
    return (await repository.liveByUuid(first))?.id;
  }

  /// Picks up whatever a previous process left in staging.
  ///
  /// A directory whose uuid is already a recording got as far as the row and
  /// was killed before it could clean up; its staging copy is deleted and
  /// nothing runs again. That recording's replay, if unfinished, is the
  /// detail screen's *Transcribe now*, as for any deferred recording.
  Future<void> recover() async {
    final known = {for (final job in _jobs) job.id};
    var added = false;
    for (final staged in await staging.pending()) {
      if (known.contains(staged.id)) continue;
      if (await repository.byUuid(staged.id) != null ||
          await _originalOf(staged) != null) {
        // Either this job got as far as its row before the process died, or
        // it is a replayed copy of a file imported under another id.
        await staging.remove(staged.id);
        continue;
      }
      await staging.remember(staged);
      if (_enqueue(staged)) added = true;
    }
    if (added) {
      _publish();
      unawaited(pump());
    }
  }

  /// False when the file is here already. One that is shared during [recover]
  /// lies in staging before [add] is told of it, so both find it, and the run
  /// would never end with two jobs under one id.
  bool _enqueue(StagedImport staged) {
    if (_byId(staged.id) != null) return false;
    _jobs.add(
      ImportJob(
        id: staged.id,
        name: staged.name,
        phase: const ImportWaiting(null),
      ),
    );
    return true;
  }

  /// Works through every waiting file. Joins a run already under way.
  ///
  /// Called after [add], after [recover], and when a recording stops.
  Future<void> pump() =>
      _draining ??= _drain().whenComplete(() => _draining = null);

  /// Stops a file that has not yet become a recording, and forgets it.
  Future<void> cancel(String id) async {
    final job = _byId(id);
    if (job == null || !job.isCancellable) return;
    _cancelled.add(id);
    final running = _transcodes[id];
    if (running != null) {
      // The run loop sees the cancellation as the transcode's failure and
      // cleans up behind it.
      await running.cancel();
      return;
    }
    _jobs.removeWhere((j) => j.id == id);
    await staging.remove(id);
    _publish();
  }

  /// Clears a finished file from the tray.
  ///
  /// A failure that never became a recording takes its staging copy with it:
  /// the user has the original, and the reason has been read.
  Future<void> dismiss(String id) async {
    final job = _byId(id);
    if (job == null || !job.isFinished) return;
    _jobs.removeWhere((j) => j.id == id);
    if (job.recordingId == null) await staging.remove(id);
    _publish();
  }

  Future<void> dispose() async {
    for (final running in [..._transcodes.values]) {
      await running.cancel();
    }
    await _changes.close();
  }

  // ── The run ───────────────────────────────────────────────────────────────

  Future<void> _drain() async {
    try {
      while (true) {
        final next = _jobs.where((j) => j.phase is ImportWaiting).firstOrNull;
        if (next == null) break;

        if (!canTranscribe()) {
          // Every waiting file says why, not only the next one: from the
          // user's side they are all waiting for the same thing.
          for (final job in _jobs.where((j) => j.phase is ImportWaiting)) {
            final reason = (job.phase as ImportWaiting).reason;
            if (reason == null) {
              _update(
                job.id,
                (j) => j.copyWith(
                  phase: const ImportWaiting(ImportWaitReason.recording),
                ),
              );
            }
          }
          break;
        }

        if (!_holding) {
          await keepAlive.acquire();
          _holding = true;
        }

        try {
          final paused = await _runOne(next);
          if (paused) break;
        } on Object catch (error, stack) {
          // A file left unfinished would hold up every summary behind it.
          logError('import', 'import ${next.id} stopped', error, stack);
          _fail(
            next.id,
            "Couldn't import this file. The original is unchanged.",
          );
        }
      }
    } finally {
      if (_holding) {
        _holding = false;
        unawaited(
          afterDrain()
              .catchError((Object error) {
                logWarning('import', 'post-import drain failed', error);
              })
              .whenComplete(keepAlive.release),
        );
      }
    }
  }

  /// Runs one file as far as it can go. True when it was paused for a
  /// recording, which ends the run until the recording stops.
  Future<bool> _runOne(ImportJob job) async {
    _update(job.id, (j) => j.copyWith(phase: const ImportPreparing()));
    final models = await prepareModels((received, total) {
      _update(
        job.id,
        (j) => j.copyWith(
          phase: ImportPreparing(receivedBytes: received, totalBytes: total),
        ),
      );
    });
    if (_cancelled.remove(job.id)) {
      await _forget(job.id);
      return false;
    }
    final AsrModelPaths paths;
    switch (models) {
      case Err(:final failure):
        _fail(job.id, failure.message);
        return false;
      case Ok(:final value):
        paths = value;
    }

    final giveBack = await takeRecogniser();
    try {
      // Taking it can wait for a sentence the language model is writing.
      if (_cancelled.remove(job.id)) {
        await _forget(job.id);
        return false;
      }
      return await _readAndTranscribe(job, paths, handOver: giveBack);
    } finally {
      giveBack();
    }
  }

  /// [_runOne] once the recogniser is this file's.
  Future<bool> _readAndTranscribe(
    ImportJob job,
    AsrModelPaths paths, {
    required void Function() handOver,
  }) async {
    var recordingId = _byId(job.id)?.recordingId;
    if (recordingId == null) {
      recordingId = await _intoRecording(job, paths);
      if (recordingId == null) return false;
    }

    if (!canTranscribe()) {
      _update(
        job.id,
        (j) =>
            j.copyWith(phase: const ImportWaiting(ImportWaitReason.recording)),
      );
      return true;
    }

    _update(job.id, (j) => j.copyWith(phase: const ImportTranscribing()));
    final result = await replay(recordingId, paths, (done, total) {
      _update(
        job.id,
        (j) => j.copyWith(
          phase: ImportTranscribing(done: done, total: total),
        ),
      );
    }, handOver: handOver);

    switch (result) {
      case Err(:final failure) when failure.kind == FailureKind.cancelled:
        _update(
          job.id,
          (j) => j.copyWith(
            phase: const ImportWaiting(ImportWaitReason.pausedForRecording),
          ),
        );
        return true;
      case Err(:final failure):
        _fail(job.id, failure.message);
      case Ok():
        final recording = await repository.byId(recordingId);
        _update(
          job.id,
          (j) => j.copyWith(
            phase: ImportFiled(recording?.startedAt ?? DateTime.now()),
          ),
        );
    }
    return false;
  }

  /// Transcodes the staged file and writes its recording row. Returns the row
  /// id, or null when the job ended here — failed or cancelled.
  Future<int?> _intoRecording(ImportJob job, AsrModelPaths paths) async {
    final staged = await staging.find(job.id);
    if (staged == null) {
      _fail(
        job.id,
        'The copy of this file is gone. The original is unchanged.',
      );
      return null;
    }

    final root = await chunkRoot();
    final partial = Directory(p.join(root.path, '${job.id}.partial'));
    final finished = Directory(p.join(root.path, job.id));
    try {
      // Leftovers from a run that was killed. Neither can be trusted: a
      // `.partial` is incomplete by definition, and a finished directory with
      // no row is one whose rename landed and whose row did not.
      for (final dir in [partial, finished]) {
        if (dir.existsSync()) await dir.delete(recursive: true);
      }
      await partial.create(recursive: true);

      _update(
        job.id,
        (j) => j.copyWith(
          phase: const ImportReading(read: Duration.zero, total: Duration.zero),
        ),
      );
      final transcode = _transcode(
        sourcePath: staged.source.path,
        outDir: partial,
        onProgress: (read, total) => _update(
          job.id,
          (j) => j.copyWith(
            phase: ImportReading(read: read, total: total),
          ),
        ),
      );
      _transcodes[job.id] = transcode;
      final TranscodeResult result;
      try {
        result = await transcode.result;
      } finally {
        _transcodes.remove(job.id);
      }

      // The rename is the commit: a chunk directory under the recording's own
      // name exists only once every chunk in it does.
      await partial.rename(finished.path);

      final recordedAt =
          result.recordedAt ?? staged.modifiedAt ?? staged.addedAt;
      final recording =
          await repository.byUuid(job.id) ??
          await repository.startRecording(
            uuid: job.id,
            title: titleFromFileName(staged.name),
            startedAt: recordedAt,
            asrModelId: paths.modelId,
            effectiveSampleRate: result.sourceSampleRate,
            importedFrom: staged.name,
          );
      await repository.finishRecording(
        recordingId: recording.id,
        endedAt: recordedAt.add(result.duration),
        duration: result.duration,
        audioPath: finished.path,
        audioBytes: result.bytes,
        audioRetained: true,
      );
      await repository.setState(recording.id, RecordingLifecycle.transcribing);
      await staging.remove(job.id);

      try {
        await oweSummary(recording.id);
      } on Object catch (error) {
        logWarning('import', 'could not queue the summary', error);
      }

      _update(job.id, (j) => j.copyWith(recordingId: recording.id));
      logInfo(
        'import',
        '${result.chunks} chunks, ${result.duration.inSeconds} s from '
            '${result.sourceSampleRate} Hz',
      );
      return recording.id;
    } on AppFailure catch (failure) {
      await _discard(partial);
      if (failure.kind == FailureKind.cancelled || _cancelled.remove(job.id)) {
        await _forget(job.id);
      } else {
        _fail(job.id, failure.message);
      }
      return null;
    } on Object catch (error, stack) {
      logError('import', 'import ${job.id} failed', error, stack);
      await _discard(partial);
      _fail(job.id, "Couldn't import this file. The original is unchanged.");
      return null;
    }
  }

  // ── State ─────────────────────────────────────────────────────────────────

  ImportJob? _byId(String id) => _jobs.where((j) => j.id == id).firstOrNull;

  void _update(String id, ImportJob Function(ImportJob) change) {
    final index = _jobs.indexWhere((j) => j.id == id);
    if (index < 0) return;
    _jobs[index] = change(_jobs[index]);
    _publish();
  }

  void _fail(String id, String message) =>
      _update(id, (j) => j.copyWith(phase: ImportFailed(message)));

  Future<void> _forget(String id) async {
    _cancelled.remove(id);
    _jobs.removeWhere((j) => j.id == id);
    await staging.remove(id);
    _publish();
  }

  Future<void> _discard(Directory dir) async {
    try {
      if (dir.existsSync()) await dir.delete(recursive: true);
    } on FileSystemException catch (error) {
      logWarning('import', 'could not delete ${dir.path}', error);
    }
  }

  void _publish() {
    if (!_changes.isClosed) _changes.add(jobs);
  }
}
