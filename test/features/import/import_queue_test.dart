/// The import queue's order of work, and what it leaves behind when the work
/// stops halfway.
///
/// Every collaborator is a fake except the repository, which is the real
/// drift one over an in-memory database: whether a row exists is the fact
/// recovery turns on, and a fake repository would only assert what the fake
/// was told.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/capture/background/recording_keep_alive.dart';
import 'package:minute/features/import/audio_files.dart';
import 'package:minute/features/import/import_queue.dart';
import 'package:minute/features/import/import_staging.dart';
import 'package:minute/features/import/transcode_isolate.dart';
import 'package:minute/features/import/transcoder.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:path/path.dart' as p;

import '../../support/log_capture.dart';

class _CountingKeepAlive implements ProcessingKeepAlive {
  int held = 0;
  int acquired = 0;

  @override
  Future<void> acquire() async {
    held++;
    acquired++;
  }

  @override
  Future<void> release() async => held--;
}

void main() {
  late Directory temp;
  late Directory stagingRoot;
  late Directory chunkRoot;
  late AppDatabase db;
  late RecordingRepository repo;
  late _CountingKeepAlive keepAlive;
  late ImportQueue queue;

  // Knobs each test turns.
  late bool recording;
  late Result<void> Function(int id) replayResult;
  late Future<TranscodeResult> Function(Directory out) transcodeResult;
  late List<int> owed;
  late List<int> replayed;
  late int drains;
  late Future<Result<AsrModelPaths>> Function() prepare;

  /// What the queue asked for, in order.
  late List<String> events;
  Completer<void>? beforeTaken;
  bool? busyAfterwards;

  final paths = AsrModelPaths.senseVoice(
    modelId: 'sensevoice-small-int8-2024-07-17',
    modelPath: '/models/model.int8.onnx',
    tokensPath: '/models/tokens.txt',
    vadModelPath: '/models/silero_vad.onnx',
  );

  Future<TranscodeResult> writesOneChunk(Directory out) async {
    File(
      p.join(out.path, 'chunk_00000.wav'),
    ).writeAsBytesSync(List.filled(64, 0));
    return TranscodeResult(
      chunks: 1,
      duration: const Duration(minutes: 23, seconds: 14),
      bytes: 64,
      sourceSampleRate: 44100,
      recordedAt: DateTime(2026, 9, 3, 14, 5),
    );
  }

  ImportQueue build() => ImportQueue(
    staging: ImportStaging(stagingRoot),
    repository: repo,
    chunkRoot: () async => chunkRoot,
    prepareModels: (_) => prepare(),
    takeRecogniser: () async {
      events.add('take');
      await beforeTaken?.future;
      var given = false;
      return () {
        if (!given) events.add('give back');
        given = true;
      };
    },
    replay: (id, _, onProgress, {required handOver}) async {
      events.add('replay');
      handOver();
      events.add('cleanup');
      replayed.add(id);
      onProgress(1, 1);
      return replayResult(id);
    },
    canTranscribe: () => !recording,
    keepAlive: keepAlive,
    oweSummary: (id) async => owed.add(id),
    afterDrain: () async {
      drains++;
      busyAfterwards = queue.isBusy;
    },
    transcode: ({required sourcePath, required outDir, onProgress}) {
      events.add('read');
      onProgress?.call(const Duration(seconds: 30), const Duration(minutes: 1));
      return TranscodeJob(transcodeResult(outDir), () async {});
    },
  );

  /// A file as the platform leaves it in staging.
  IncomingAudio incoming(String id, String name) {
    final dir = Directory(p.join(stagingRoot.path, id))
      ..createSync(recursive: true);
    final file = File(p.join(dir.path, name))..writeAsBytesSync([1, 2, 3]);
    return IncomingAudio(path: file.path, name: name);
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('minute_import');
    stagingRoot = Directory(p.join(temp.path, 'imports'))..createSync();
    chunkRoot = Directory(p.join(temp.path, 'chunks'))..createSync();
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    keepAlive = _CountingKeepAlive();
    recording = false;
    replayResult = (_) => const Ok(null);
    transcodeResult = writesOneChunk;
    owed = [];
    replayed = [];
    drains = 0;
    prepare = () async => Ok(paths);
    events = [];
    beforeTaken = null;
    busyAfterwards = null;
    queue = build();
  });

  tearDown(() async {
    await queue.dispose();
    await db.close();
    temp.deleteSync(recursive: true);
  });

  test('a file becomes a recording filed under the date it was made', () async {
    await queue.add([incoming('job-1', 'Interview_with_Dana.m4a')]);
    await queue.pump();

    final recording = await repo.byUuid('job-1');
    expect(recording, isNotNull);
    expect(recording!.title, 'Interview with Dana');
    expect(recording.importedFrom, 'Interview_with_Dana.m4a');
    expect(recording.startedAt, DateTime(2026, 9, 3, 14, 5));
    expect(recording.duration, const Duration(minutes: 23, seconds: 14));
    expect(recording.effectiveSampleRate, 44100);
    expect(recording.audioRetained, isTrue);
    expect(recording.audioPath, p.join(chunkRoot.path, 'job-1'));
    expect(
      recording.state,
      RecordingLifecycle.transcribing,
      reason: 'the fake replay does not advance the state; the real one does',
    );

    // The chunk directory is committed under the recording's own name, and
    // the staging copy is gone once the row exists.
    expect(Directory(p.join(chunkRoot.path, 'job-1')).existsSync(), isTrue);
    expect(
      Directory(p.join(chunkRoot.path, 'job-1.partial')).existsSync(),
      isFalse,
    );
    expect(Directory(p.join(stagingRoot.path, 'job-1')).existsSync(), isFalse);

    expect(owed, [recording.id], reason: 'owed before the replay, like Stop');
    expect(replayed, [recording.id]);
    expect(queue.jobs.single.phase, isA<ImportFiled>());
    expect(queue.jobs.single.recordingId, recording.id);

    // The keep-alive is handed to the summary drain, then released.
    await Future<void>.delayed(Duration.zero);
    expect(drains, 1);
    expect(keepAlive.held, 0);
  });

  test('files wait while a recording runs, and go when it stops', () async {
    recording = true;
    await queue.add([
      incoming('job-1', 'One.m4a'),
      incoming('job-2', 'Two.m4a'),
    ]);
    await queue.pump();

    expect(queue.jobs.map((j) => j.phase), everyElement(isA<ImportWaiting>()));
    expect(
      queue.jobs.map((j) => (j.phase as ImportWaiting).reason),
      everyElement(ImportWaitReason.recording),
    );
    expect(await repo.byUuid('job-1'), isNull);
    expect(keepAlive.acquired, 0, reason: 'nothing ran, so nothing was held');

    recording = false;
    await queue.pump();
    expect(queue.jobs.map((j) => j.phase), everyElement(isA<ImportFiled>()));
  });

  test(
    'a replay paused for a recording resumes without re-reading the file',
    () async {
      var calls = 0;
      replayResult = (_) => ++calls == 1
          ? const Err(
              AppFailure(FailureKind.cancelled, 'Paused for a recording.'),
            )
          : const Ok(null);
      var transcodes = 0;
      transcodeResult = (out) {
        transcodes++;
        return writesOneChunk(out);
      };

      await queue.add([incoming('job-1', 'One.m4a')]);
      await queue.pump(); // joins the run `add` started, which pauses
      final paused = queue.jobs.single;
      expect(
        (paused.phase as ImportWaiting).reason,
        ImportWaitReason.pausedForRecording,
      );
      expect(paused.recordingId, isNotNull);

      await queue.pump();
      expect(queue.jobs.single.phase, isA<ImportFiled>());
      expect(transcodes, 1, reason: 'the row and its audio already exist');
      expect(replayed, [paused.recordingId, paused.recordingId]);
    },
  );

  test(
    'a file the phone cannot read fails, and leaves no half-written audio',
    () async {
      transcodeResult = (out) async {
        File(p.join(out.path, 'chunk_00000.wav')).writeAsBytesSync([0]);
        throw const AppFailure(
          FailureKind.engineFailed,
          "This phone can't read Opus audio.",
        );
      };

      await queue.add([incoming('job-1', 'voice-note.opus')]);
      await queue.pump();

      final job = queue.jobs.single;
      expect(
        (job.phase as ImportFailed).message,
        "This phone can't read Opus audio.",
      );
      expect(job.recordingId, isNull);
      expect(await repo.byUuid('job-1'), isNull);
      expect(chunkRoot.listSync(), isEmpty);

      // Dismissing takes the staging copy with it; the user has the original.
      await queue.dismiss('job-1');
      expect(queue.jobs, isEmpty);
      expect(
        Directory(p.join(stagingRoot.path, 'job-1')).existsSync(),
        isFalse,
      );
    },
  );

  test('a file that breaks the import is logged without its name', () async {
    transcodeResult = (out) => throw FileSystemException(
      'Cannot open file',
      p.join(stagingRoot.path, 'job-1', 'Interview_with_Dana.m4a'),
    );
    final logged = (await printedBy(() async {
      await queue.add([incoming('job-1', 'Interview_with_Dana.m4a')]);
      await queue.pump();
    })).join('\n');

    expect(queue.jobs.single.phase, isA<ImportFailed>());
    expect(logged, contains('import job-1 failed (FileSystemException())'));
    expect(logged, isNot(contains('Dana')));
  });

  test('a failed replay keeps the recording and offers it', () async {
    replayResult = (_) => const Err(
      AppFailure(
        FailureKind.engineFailed,
        "Couldn't transcribe this recording.",
      ),
    );
    await queue.add([incoming('job-1', 'One.m4a')]);
    await queue.pump();

    final job = queue.jobs.single;
    expect(job.phase, isA<ImportFailed>());
    expect(job.recordingId, isNotNull, reason: 'Open leads to Transcribe now');
    expect(job.isCancellable, isFalse);
  });

  test('a file the platform could not copy is shown, not dropped', () async {
    await queue.add([
      const IncomingAudio(path: '', name: 'voice-note.opus', failed: true),
    ]);
    final job = queue.jobs.single;
    expect(job.name, 'voice-note.opus');
    expect(job.phase, isA<ImportFailed>());
    await queue.dismiss(job.id);
    expect(queue.jobs, isEmpty);
  });

  test('a waiting file can be cancelled, and nothing of it remains', () async {
    recording = true;
    await queue.add([incoming('job-1', 'One.m4a')]);
    await queue.cancel('job-1');

    expect(queue.jobs, isEmpty);
    expect(Directory(p.join(stagingRoot.path, 'job-1')).existsSync(), isFalse);
  });

  test('a file being read can be cancelled', () async {
    final started = Completer<void>();
    final reading = Completer<TranscodeResult>();
    var cancelled = false;
    final q = ImportQueue(
      staging: ImportStaging(stagingRoot),
      repository: repo,
      chunkRoot: () async => chunkRoot,
      prepareModels: (_) async => Ok(paths),
      takeRecogniser: () async => () {},
      replay: (id, _, _, {required handOver}) async => const Ok(null),
      canTranscribe: () => true,
      keepAlive: keepAlive,
      oweSummary: (_) async {},
      afterDrain: () async {},
      transcode: ({required sourcePath, required outDir, onProgress}) {
        started.complete();
        return TranscodeJob(reading.future, () async {
          cancelled = true;
          reading.completeError(
            const AppFailure(FailureKind.cancelled, 'Import cancelled.'),
          );
        });
      },
    );
    addTearDown(q.dispose);

    await q.add([incoming('job-1', 'Long lecture.mp3')]);
    final run = q.pump();
    // Real files are staged first, which takes as long as the disk takes.
    await started.future;
    expect(q.jobs.single.phase, isA<ImportReading>());

    await q.cancel('job-1');
    await run;
    expect(cancelled, isTrue);
    expect(q.jobs, isEmpty);
    expect(chunkRoot.listSync(), isEmpty);
    expect(stagingRoot.listSync().whereType<Directory>(), isEmpty);
  });

  group('the recogniser', () {
    test('is taken before each file is read, and handed to its replay, which '
        'gives it up for cleanup', () async {
      await queue.add([
        incoming('job-1', 'One.m4a'),
        incoming('job-2', 'Two.m4a'),
      ]);
      await queue.pump();

      const one = ['take', 'read', 'replay', 'give back', 'cleanup'];
      expect(events, [...one, ...one]);
    });

    test('is taken for a replay that goes on after a recording', () async {
      replayResult = (_) =>
          const Err(AppFailure(FailureKind.cancelled, 'Paused.'));
      await queue.add([incoming('job-1', 'One.m4a')]);
      await queue.pump();
      events.clear();

      replayResult = (_) => const Ok(null);
      await queue.pump();
      expect(events, ['take', 'replay', 'give back', 'cleanup']);
    });

    test('is given back when a file cannot be read', () async {
      transcodeResult = (_) async =>
          throw const AppFailure(FailureKind.io, 'Unreadable.');
      await queue.add([incoming('job-1', 'One.m4a')]);
      await queue.pump();
      expect(events, ['take', 'read', 'give back']);
    });

    test('is given back when a file is cancelled while waiting for it', () async {
      final waiting = beforeTaken = Completer<void>();
      await queue.add([incoming('job-1', 'One.m4a')]);
      while (!events.contains('take')) {
        await Future<void>.delayed(Duration.zero);
      }
      await queue.cancel('job-1');
      waiting.complete();
      await queue.pump();

      expect(events, ['take', 'give back'], reason: 'nothing was read');
      expect(queue.jobs, isEmpty);
      expect(queue.isBusy, isFalse);
    });
  });

  group('is busy', () {
    test('from the moment a file is accepted until none is left, and not when '
        'what follows runs', () async {
      expect(queue.isBusy, isFalse);
      final seen = <bool>[];
      final changes = queue.changes.listen((_) => seen.add(queue.isBusy));
      addTearDown(changes.cancel);
      final models = Completer<Result<AsrModelPaths>>();
      prepare = () => models.future;

      await queue.add([incoming('job-1', 'One.m4a')]);
      expect(queue.isBusy, isTrue, reason: 'its model is still on the way');
      models.complete(Ok(paths));
      await queue.pump();

      expect(queue.isBusy, isFalse);
      expect(busyAfterwards, isFalse);
      expect(seen, isNotEmpty);
    });

    test('while files wait for a recording', () async {
      recording = true;
      await queue.add([incoming('job-1', 'One.m4a')]);
      await queue.pump();
      expect(queue.isBusy, isTrue);
    });

    test('no longer when something nobody expected broke', () async {
      final captured = await printedBy(() async {
        prepare = () => throw StateError('no such provider');
        await queue.add([incoming('job-1', 'One.m4a')]);
        await queue.pump();
      });
      expect(queue.jobs.single.phase, isA<ImportFailed>());
      expect(queue.isBusy, isFalse);
      expect(drains, 1, reason: 'what waited for it is let go');
      expect(captured, isNotEmpty);
    });
  });

  test('a file that was found in staging and then handed over runs once', () async {
    final file = incoming('job-1', 'One.m4a');
    recording = true;
    await queue.recover();
    await queue.add([file]);
    expect(queue.jobs, hasLength(1));
    // The run that found a recording in its way ends first.
    await queue.pump();

    recording = false;
    await queue.pump();
    expect(replayed, hasLength(1));
    expect(queue.jobs.single.isFinished, isTrue);
  });

  group('the same file twice', () {
    test('while the first is still queued, the second is answered, not run', () async {
      recording = true; // keep the first one waiting
      await queue.add([incoming('job-1', 'Voice 260909_091327.m4a')]);
      await queue.add([incoming('job-2', 'Voice 260909_091327.m4a')]);

      expect(queue.jobs.map((j) => j.phase.runtimeType), [
        ImportWaiting,
        ImportDuplicate,
      ]);
      expect(Directory(p.join(stagingRoot.path, 'job-2')).existsSync(), isFalse);
    });

    test('after it is filed, a replayed share points at the recording', () async {
      // The crash loop: Android relaunched with the share, over and over.
      await queue.add([incoming('job-1', 'Voice 260909_091327.m4a')]);
      await queue.pump();
      final original = (await repo.byUuid('job-1'))!.id;

      await queue.add([incoming('job-2', 'Voice 260909_091327.m4a')]);
      final duplicate = queue.jobs.last;
      expect(duplicate.phase, isA<ImportDuplicate>());
      expect(duplicate.recordingId, original);
      expect(await repo.byUuid('job-2'), isNull);
      expect(replayed, hasLength(1));
    });

    test('a file whose recording was deleted can be imported again', () async {
      await queue.add([incoming('job-1', 'Standup.m4a')]);
      await queue.pump();
      await repo.softDelete((await repo.byUuid('job-1'))!.id);

      await queue.add([incoming('job-2', 'Standup.m4a')]);
      await queue.pump();
      expect(queue.jobs.last.phase, isA<ImportFiled>());
      expect(await repo.byUuid('job-2'), isNotNull);
    });

    test('a file whose import failed can be tried again', () async {
      transcodeResult = (_) async =>
          throw const AppFailure(FailureKind.io, "Couldn't read this file.");
      await queue.add([incoming('job-1', 'Lecture.m4a')]);
      await queue.pump();
      transcodeResult = writesOneChunk;

      await queue.add([incoming('job-2', 'Lecture.m4a')]);
      await queue.pump();
      expect(queue.jobs.last.phase, isA<ImportFiled>());
    });

    test('a different file with the same name is not a duplicate', () async {
      await queue.add([incoming('job-1', 'New Recording.m4a')]);
      await queue.pump();
      final other = incoming('job-2', 'New Recording.m4a');
      File(other.path).writeAsBytesSync(List.filled(64, 9));

      await queue.add([other]);
      await queue.pump();
      expect(queue.jobs.last.phase, isA<ImportFiled>());
    });

    test('a replayed copy left in staging is cleaned up at launch', () async {
      await queue.add([incoming('job-1', 'Voice.m4a')]);
      await queue.pump();
      // What the crash loop left behind: a second staged copy, never run.
      final copy = incoming('job-2', 'Voice.m4a');
      await ImportStaging(stagingRoot).admit(copy);

      final fresh = build();
      addTearDown(fresh.dispose);
      await fresh.recover();
      expect(fresh.jobs, isEmpty);
      expect(Directory(p.join(stagingRoot.path, 'job-2')).existsSync(), isFalse);
    });
  });

  group('recovery after a killed process', () {
    test('staging with no recording is imported again', () async {
      final file = incoming('job-1', 'One.m4a');
      await ImportStaging(stagingRoot).admit(file);
      // Leftovers from the run that died mid-read.
      Directory(p.join(chunkRoot.path, 'job-1.partial')).createSync();

      await queue.recover();
      await queue.pump();

      expect(await repo.byUuid('job-1'), isNotNull);
      expect(
        Directory(p.join(chunkRoot.path, 'job-1.partial')).existsSync(),
        isFalse,
      );
      expect(queue.jobs.single.phase, isA<ImportFiled>());
    });

    test(
      'staging whose recording exists is cleaned up, not run twice',
      () async {
        // Killed between writing the row and deleting the staging copy.
        await ImportStaging(stagingRoot).admit(incoming('job-1', 'One.m4a'));
        await repo.startRecording(
          uuid: 'job-1',
          title: 'One',
          startedAt: DateTime(2026),
          asrModelId: paths.modelId,
          effectiveSampleRate: 44100,
          importedFrom: 'One.m4a',
        );

        await queue.recover();

        expect(queue.jobs, isEmpty);
        expect(
          Directory(p.join(stagingRoot.path, 'job-1')).existsSync(),
          isFalse,
        );
        expect(replayed, isEmpty);
      },
    );
  });
}
