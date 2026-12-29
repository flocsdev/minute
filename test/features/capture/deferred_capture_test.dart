/// Deferred capture: record now, recognise later.
///
/// Two properties carry the whole mode, and both fail silently if broken.
///
/// **The audio is the record.** Until the replay has run there is no transcript
/// at all, so a deferred recording that honoured a "don't retain audio"
/// preference at `stop()` would delete the only copy of a meeting before
/// anything had read it. That is unrecoverable, and it is one boolean away.
///
/// **The holes survive.** An interruption is not in the audio — the recording
/// stops and starts again — so replaying the chunks straight through produces a
/// transcript that joins both sides of a two-minute gap and reads as
/// continuous. `docs/eng/04-audio-capture.md` §4 forbids exactly that, and the
/// sidecar is what keeps the promise across an app that might be killed between
/// the capture and the replay.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/process_memory.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/capture/asr/deferred_transcriber.dart';
import 'package:minute/features/capture/asr/replay_memory_guard.dart';
import 'package:minute/features/capture/capture_session.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:path/path.dart' as p;

import '../../support/fakes.dart';
import '../../support/llm_fakes.dart';

void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late FakeAudioSource source;
  late FakeAsrEngine engine;
  late Directory chunkRoot;

  final modelPaths = AsrModelPaths.senseVoice(
    modelId: 'sensevoice-small-int8-2024-07-17',
    modelPath: '/models/model.int8.onnx',
    tokensPath: '/models/tokens.txt',
    vadModelPath: '/models/silero_vad.onnx',
  );

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    source = FakeAudioSource();
    engine = FakeAsrEngine();
    chunkRoot = Directory.systemTemp.createTempSync('minute_deferred');
  });

  tearDown(() async {
    await engine.dispose();
    await source.dispose();
    await db.close();
    if (chunkRoot.existsSync()) chunkRoot.deleteSync(recursive: true);
  });

  CaptureSession buildSession({
    CaptureMode mode = CaptureMode.deferred,
    bool retainChunks = false,
  }) => CaptureSession(
    source: source,
    engine: engine,
    repository: repo,
    modelPaths: modelPaths,
    chunkDirectory: chunkRoot,
    mode: mode,
    retainChunks: retainChunks,
  );

  group('capture', () {
    test('loads no recogniser while the microphone is open', () async {
      // The point of the mode. A model resident through the recording is the
      // cost deferred capture exists to avoid, and `load` is what pays it.
      final session = buildSession();
      addTearDown(session.dispose);

      await session.start(uuid: 'deferred-1', title: 'Platform sync');

      expect(engine.loadCalls, 0);
      expect(engine.prepareCalls, 1);
      // Bindings still initialize, because chunks are written with sherpa's
      // own WAV writer.
      expect(engine.transcribe, isFalse);
    });

    test('live capture still loads, and still transcribes', () async {
      final session = buildSession(mode: CaptureMode.live);
      addTearDown(session.dispose);

      await session.start(uuid: 'live-1', title: 'Platform sync');

      expect(engine.loadCalls, 1);
      expect(engine.prepareCalls, 0);
      expect(engine.transcribe, isTrue);
    });

    test('keeps the audio even when retention is off', () async {
      // The unrecoverable one. There is no transcript yet, so deleting the
      // chunks here destroys the meeting.
      final session = buildSession(retainChunks: false);
      addTearDown(session.dispose);

      final id = await session.start(uuid: 'deferred-2', title: 'Sync');
      source.emitSamples(1600);
      await pumpEventQueue();
      await session.stop();

      final recording = await repo.byId(id!);
      expect(recording?.audioRetained, isTrue);
      expect(recording?.audioPath, isNotNull);
      expect(Directory(recording!.audioPath!).existsSync(), isTrue);
    });

    test(
      'a live recording with retention off still discards its audio',
      () async {
        // Guards the inverse: the deferred exception must not have quietly become
        // the rule for everyone.
        final session = buildSession(
          mode: CaptureMode.live,
          retainChunks: false,
        );
        addTearDown(session.dispose);

        final id = await session.start(uuid: 'live-2', title: 'Sync');
        source.emitSamples(1600);
        await pumpEventQueue();
        await session.stop();

        expect((await repo.byId(id!))?.audioRetained, isFalse);
      },
    );

    test('leaves the recording marked as still needing a transcript', () async {
      // `ready` here would be a lie: the recording has no words in it. Saying
      // `transcribing` is what makes an app killed at this moment recoverable
      // rather than a recording that looks finished and is empty.
      final session = buildSession();
      addTearDown(session.dispose);

      final id = await session.start(uuid: 'deferred-3', title: 'Sync');
      source.emitSamples(1600);
      await pumpEventQueue();
      await session.stop();

      expect((await repo.byId(id!))?.state, RecordingLifecycle.transcribing);
    });

    group('with no room for the recogniser', () {
      late InferenceScheduler scheduler;
      late FakeMemoryProbe probe;

      setUp(() async {
        probe = FakeMemoryProbe(
          totalBytes: 7 * (1 << 30),
          availableBytes: 100 << 20,
        )..reclaimsCachedApps = true;
        scheduler = InferenceScheduler(
          memoryProbe: probe,
          tierOverride: ResidencyTier.coResident,
        );
        await scheduler.start();
      });

      tearDown(() => scheduler.dispose());

      CaptureSession liveSession() => CaptureSession(
        source: source,
        engine: engine,
        repository: repo,
        modelPaths: AsrModelPaths(
          modelId: 'parakeet-tdt-0.6b-v3-int8',
          architecture: modelPaths.architecture,
          assetPaths: modelPaths.assetPaths,
          vadModelPath: modelPaths.vadModelPath,
          residentEstimateBytes: 1500 << 20,
        ),
        chunkDirectory: chunkRoot,
        mode: CaptureMode.live,
        scheduler: scheduler,
      );

      test('a live recording records anyway, to transcribe after', () async {
        // Never refused: the meeting is happening whether or not the model
        // fits. Deferred capture is "audio now, transcript later" already.
        final session = liveSession();
        addTearDown(session.dispose);

        final id = await session.start(uuid: 'live-oom', title: 'Sync');

        expect(id, isNotNull);
        expect(engine.loadCalls, 0);
        expect(engine.prepareCalls, 1);
        expect(engine.transcribe, isFalse);
        expect(session.isDeferred, isTrue);
        expect(session.state.isDeferred, isTrue);
        expect(session.state.deferredForMemory, isTrue);
      });

      test('a summary that is being written beside it defers it too', () async {
        // Free memory is not the trouble here: the two are too much for the
        // phone together, and Record does not wait for the summary.
        probe
          ..totalBytes = s23TotalBytes
          ..availableBytes = 1 << 30;
        final unloads = <String>[];
        scheduler
          ..registerUnloader(ModelSlot.llm, () async => unloads.add('llm'))
          ..markResident(ModelSlot.llm, gemmaOnGpu);
        final writing = Completer<void>();
        final summary = scheduler.withLlm(() => writing.future);
        await pumpEventQueue();
        final session = liveSession();
        addTearDown(session.dispose);

        final id = await session
            .start(uuid: 'live-beside', title: 'Sync')
            .timeout(const Duration(seconds: 2));

        expect(id, isNotNull);
        expect(session.state.isActive, isTrue);
        expect(session.state.deferredForMemory, isTrue);
        expect(engine.loadCalls, 0);
        expect(unloads, isEmpty);
        writing.complete();
        await summary;
      });

      test('and keeps its audio, owed a transcript', () async {
        final session = liveSession();
        addTearDown(session.dispose);

        final id = await session.start(uuid: 'live-oom-2', title: 'Sync');
        source.emitSamples(1600);
        await pumpEventQueue();
        await session.stop();

        final recording = await repo.byId(id!);
        expect(recording?.audioRetained, isTrue);
        expect(recording?.state, RecordingLifecycle.transcribing);
      });

      test('with room, a live recording stays live', () async {
        probe.availableBytes = 2 * (1 << 30);
        final session = liveSession();
        addTearDown(session.dispose);

        await session.start(uuid: 'live-room', title: 'Sync');

        expect(engine.loadCalls, 1);
        expect(session.state.deferredForMemory, isFalse);
        expect(session.isDeferred, isFalse);
      });
    });
  });

  group('the gap sidecar', () {
    test('is written beside the audio, not into the database', () async {
      // Beside the audio because it is meaningless without it and should die
      // with it — and on disk rather than in memory because the app may not
      // survive to the replay.
      final dir = Directory(p.join(chunkRoot.path, 'gaps-1'))
        ..createSync(recursive: true);

      await writeGapSidecar(dir, const [
        RecordedGap(afterChunkIndex: 2, durationMs: 120000),
      ]);

      final file = File(p.join(dir.path, gapsFileName));
      expect(file.existsSync(), isTrue);
      expect(jsonDecode(file.readAsStringSync()), [
        {'afterChunkIndex': 2, 'durationMs': 120000},
      ]);
    });

    test(
      'is not written at all when nothing interrupted the recording',
      () async {
        // No file beats an empty one: the reader treats absent and empty the
        // same, and a stray file per recording is litter.
        final dir = Directory(p.join(chunkRoot.path, 'gaps-2'))
          ..createSync(recursive: true);

        await writeGapSidecar(dir, const []);

        expect(File(p.join(dir.path, gapsFileName)).existsSync(), isFalse);
      },
    );

    test('round-trips', () async {
      final dir = Directory(p.join(chunkRoot.path, 'gaps-3'))
        ..createSync(recursive: true);
      const gaps = [
        RecordedGap(afterChunkIndex: 0, durationMs: 5000),
        RecordedGap(afterChunkIndex: 7, durationMs: 120000),
      ];

      await writeGapSidecar(dir, gaps);
      final read = await readGapSidecar(dir);

      expect(read.map((g) => g.afterChunkIndex), [0, 7]);
      expect(read.map((g) => g.durationMs), [5000, 120000]);
    });

    test('a corrupt sidecar loses the markers, never the transcript', () async {
      // The trade is stated in the code and asserted here: a recording whose
      // audio is intact must still be transcribable.
      final dir = Directory(p.join(chunkRoot.path, 'gaps-4'))
        ..createSync(recursive: true);
      File(p.join(dir.path, gapsFileName)).writeAsStringSync('{not json');

      expect(await readGapSidecar(dir), isEmpty);
    });

    test('missing means no gaps, not an error', () async {
      final dir = Directory(p.join(chunkRoot.path, 'gaps-5'))
        ..createSync(recursive: true);
      expect(await readGapSidecar(dir), isEmpty);
    });
  });

  group('replay', () {
    late DeferredTranscriber transcriber;

    setUp(() {
      transcriber = DeferredTranscriber(repository: repo, engine: engine);
    });

    tearDown(() => transcriber.dispose());

    /// A finished deferred recording with [chunks] chunk WAVs on disk.
    Future<int> captured(
      int chunks, {
      List<RecordedGap> gaps = const [],
    }) async {
      final recording = await repo.startRecording(
        uuid: 'replay-${DateTime.now().microsecondsSinceEpoch}',
        title: 'Platform sync',
        startedAt: DateTime(2026),
        asrModelId: modelPaths.modelId,
        effectiveSampleRate: 16000,
      );
      final dir = Directory(p.join(chunkRoot.path, 'rec-${recording.id}'))
        ..createSync(recursive: true);
      for (var i = 0; i < chunks; i++) {
        File(
          p.join(dir.path, 'chunk_${i.toString().padLeft(5, '0')}.wav'),
        ).writeAsBytesSync(const [0]);
      }
      await writeGapSidecar(dir, gaps);
      await repo.finishRecording(
        recordingId: recording.id,
        endedAt: DateTime(2026, 1, 1, 0, 30),
        duration: const Duration(minutes: 30),
        audioPath: dir.path,
        audioBytes: chunks * 44,
        audioRetained: true,
      );
      return recording.id;
    }

    test('feeds every chunk, in timeline order', () async {
      // A directory listing is not ordered. Sorted by name, which the
      // zero-padded naming makes the same as sorted by index — get this wrong
      // and the transcript is shuffled, with no error anywhere.
      final id = await captured(12);

      await transcriber.transcribe(id, modelPaths);

      expect(engine.filesFed, hasLength(12));
      expect(engine.filesFed.map(p.basename), [
        for (var i = 0; i < 12; i++)
          'chunk_${i.toString().padLeft(5, '0')}.wav',
      ]);
    });

    test('re-inserts the gaps where they happened', () async {
      final id = await captured(
        4,
        gaps: const [RecordedGap(afterChunkIndex: 1, durationMs: 120000)],
      );

      await transcriber.transcribe(id, modelPaths);

      // The hole is back in the timeline, so the words either side of it can
      // never land in one segment.
      expect(engine.gaps, [const Duration(minutes: 2)]);
    });

    test('writes no second copy of the audio it is reading', () async {
      final id = await captured(2);

      await transcriber.transcribe(id, modelPaths);

      expect(engine.wavDirectory, isNull);
      expect(engine.transcribe, isTrue);
    });

    test('replaces the transcript rather than appending to it', () async {
      // The recovery path for a run that died halfway. Appending would
      // interleave two attempts into one unreadable transcript.
      final id = await captured(2);
      await repo.appendSegments(id, [
        const NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 2),
          text: 'FROM A RUN THAT DIED',
        ),
      ]);

      await transcriber.transcribe(id, modelPaths);

      expect(await repo.segmentsOf(id), isEmpty);
    });

    test('a recording whose audio is gone fails without throwing', () async {
      final id = await captured(1);
      Directory((await repo.byId(id))!.audioPath!).deleteSync(recursive: true);

      final result = await transcriber.transcribe(id, modelPaths);

      expect(result.isOk, isFalse);
      // Never left stuck in `transcribing`, which is the state that claims a
      // job is in flight. This particular failure is caught before the state
      // is touched at all, which is why the assertion is "not transcribing"
      // rather than a specific value.
      expect(
        (await repo.byId(id))?.state,
        isNot(RecordingLifecycle.transcribing),
      );
    });

    test('joining a run already in flight does not start a second', () async {
      final id = await captured(3);

      await Future.wait([
        transcriber.transcribe(id, modelPaths),
        transcriber.transcribe(id, modelPaths),
      ]);

      // Three chunks, fed once — not twice against one engine.
      expect(engine.filesFed, hasLength(3));
    });
  
    test('a hold stops the replay at the next chunk and leaves it owed', () async {
      // Record always wins. The replay shares the ASR isolate with the live
      // path, so it has to be off the engine before a recording begins — and
      // it must come back as owed, not failed: its audio is untouched.
      final id = await captured(6);
      final atSecond = Completer<void>();
      final release = Completer<void>();
      engine.onFeedFile = (path) async {
        if (engine.filesFed.length == 2) {
          atSecond.complete();
          await release.future;
        }
      };

      final run = transcriber.transcribe(id, modelPaths);
      await atSecond.future;
      final held = transcriber.hold();
      release.complete();
      await held;
      final result = await run;

      expect(result.failureOrNull?.kind, FailureKind.cancelled);
      expect(engine.filesFed, hasLength(2));
      expect((await repo.byId(id))?.state, RecordingLifecycle.transcribing);
      expect(transcriber.isBusy, isFalse);
    });

    test('a replay asked for while held does not start until released', () async {
      final id = await captured(2);
      await transcriber.hold();

      final held = await transcriber.transcribe(id, modelPaths);
      expect(held.failureOrNull?.kind, FailureKind.cancelled);
      expect(engine.filesFed, isEmpty);

      transcriber.release();
      final ran = await transcriber.transcribe(id, modelPaths);
      expect(ran.isOk, isTrue);
      expect(engine.filesFed, hasLength(2));
    });

    test('two recordings replay one after the other, never interleaved', () async {
      // An import and a just-stopped deferred recording can both ask at once.
      // One engine: interleaved chunks would be two transcripts in one stream.
      final first = await captured(3);
      final second = await captured(3);
      // The fake clears `filesFed` at each `beginRecording`; this log does not.
      final fed = <String>[];
      engine.onFeedFile = (path) async {
        fed.add(path);
        // A real chunk takes time; yielding here is what would let a second
        // replay slip in between if nothing serialized them.
        await Future<void>.delayed(Duration.zero);
      };

      await Future.wait([
        transcriber.transcribe(first, modelPaths),
        transcriber.transcribe(second, modelPaths),
      ]);

      final dirs = fed.map((f) => p.basename(p.dirname(f))).toList();
      expect(dirs, [
        'rec-$first', 'rec-$first', 'rec-$first',
        'rec-$second', 'rec-$second', 'rec-$second',
      ]);
    });
    group('memory', () {
      const gb = 1 << 30;
      const mb = 1 << 20;
      late FakeMemoryProbe probe;
      late InferenceScheduler scheduler;
      late _FakeProcessMemory process;

      // Parakeet-sized, so a refusal and a pass are both easy to arrange.
      final guardedPaths = AsrModelPaths(
        modelId: 'parakeet-tdt-0.6b-v3-int8',
        architecture: modelPaths.architecture,
        assetPaths: modelPaths.assetPaths,
        vadModelPath: modelPaths.vadModelPath,
        residentEstimateBytes: 1500 * mb,
      );

      setUp(() async {
        probe = FakeMemoryProbe(totalBytes: 7 * gb, availableBytes: 2 * gb)
          ..reclaimsCachedApps = true;
        scheduler = InferenceScheduler(
          memoryProbe: probe,
          tierOverride: ResidencyTier.coResident,
        );
        await scheduler.start();
        process = _FakeProcessMemory();
        transcriber = DeferredTranscriber(
          repository: repo,
          engine: engine,
          scheduler: scheduler,
          memoryGuard: ReplayMemoryGuard(probe: probe, process: process),
        );
      });

      tearDown(() => scheduler.dispose());

      test('a refused load changes nothing about the recording', () async {
        // A finished recording being re-transcribed with a better model must
        // keep its transcript when there is no room to try.
        final id = await captured(3);
        await repo.appendSegments(id, [
          const NewSegment(
            idx: 0,
            start: Duration.zero,
            end: Duration(seconds: 2),
            text: 'THE TRANSCRIPT IT ALREADY HAS',
          ),
        ]);
        await repo.setState(id, RecordingLifecycle.ready);
        probe.availableBytes = 100 * mb;

        final result = await transcriber.transcribe(id, guardedPaths);

        expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
        expect(
          result.failureOrNull?.message,
          DeferredTranscriber.outOfMemoryMessage,
        );
        expect(engine.loadCalls, 0);
        expect(await repo.segmentsOf(id), hasLength(1));
        expect((await repo.byId(id))?.state, RecordingLifecycle.ready);
      });

      test('a recogniser already resident is not asked about again', () async {
        // It needs no new memory, and the probe would count it twice.
        final id = await captured(1);
        engine.loadedKey = guardedPaths.loadKey;
        probe.availableBytes = 100 * mb;
        process.footprint = 0;

        // The guard still reads after load; give it room so only the
        // reservation is under test.
        probe.onRead = () => probe.availableBytes =
            probe.reads == 1 ? 100 * mb : 2 * gb;
        final before = probe.reads;

        final result = await transcriber.transcribe(id, guardedPaths);

        expect(result.isOk, isTrue);
        // One read: the guard's, after load. None for a reservation.
        expect(probe.reads - before, 1);
      });

      test('stops between chunks when the next would not fit, and owes the '
          'rest', () async {
        final id = await captured(8);
        // 300 MB of growth per chunk against a shrinking device.
        engine.onFeedFile = (path) async {
          process.footprint += 300 * mb;
          probe.availableBytes -= 300 * mb;
        };

        final result = await transcriber.transcribe(id, guardedPaths);

        expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
        // 2 GB available, 300 MB gone per chunk, and the next chunk projected
        // at 1.5× the worst so far (450 MB). After chunk 4: 800 − 450 = 350,
        // above the 300 MB floor. After chunk 5: 500 − 450 = 50, under it.
        expect(engine.filesFed, hasLength(5));
        expect((await repo.byId(id))?.state, RecordingLifecycle.transcribing);
        // Holding two gigabytes of recogniser is what left the phone short.
        expect(engine.unloadCalls, 1);
        expect(transcriber.isBusy, isFalse);
      });

      /// The field case: the recogniser is already loaded, so nothing is
      /// reserved and nothing unloads the LLM beside it. Chunk 1 then leaves
      /// the phone short.
      Future<int> lowAfterFirstChunk({required int llmBytes}) async {
        final id = await captured(3);
        engine.loadedKey = guardedPaths.loadKey;
        process.footprint = 3000 * mb;
        engine.onFeedFile = (path) async {
          if (engine.filesFed.length > 1) return;
          process.footprint += 300 * mb;
          probe.availableBytes = 460 * mb;
        };
        scheduler
          ..registerUnloader(ModelSlot.llm, () async {
            process.footprint -= llmBytes;
            probe.availableBytes += llmBytes;
          })
          ..markResident(ModelSlot.llm, gemmaOnGpu);
        return id;
      }

      test('low memory unloads the LLM, and the replay goes on', () async {
        final id = await lowAfterFirstChunk(llmBytes: 2000 * mb);

        final result = await transcriber.transcribe(id, guardedPaths);

        expect(result.isOk, isTrue);
        expect(engine.filesFed, hasLength(3));
        expect(scheduler.residentSlots, isNot(contains(ModelSlot.llm)));
        expect((await repo.byId(id))?.state, RecordingLifecycle.ready);
      });

      test('still low without the LLM: stops, and owes the rest', () async {
        final id = await lowAfterFirstChunk(llmBytes: 0);

        final result = await transcriber.transcribe(id, guardedPaths);

        expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
        expect(engine.filesFed, hasLength(1));
        expect(scheduler.residentSlots, isNot(contains(ModelSlot.llm)));
        expect((await repo.byId(id))?.state, RecordingLifecycle.transcribing);
      });

      test('low with no language model loaded: stops at once', () async {
        final id = await lowAfterFirstChunk(llmBytes: 2000 * mb);
        scheduler.markFreed(ModelSlot.llm);
        final before = probe.reads;

        final result = await transcriber.transcribe(id, guardedPaths);

        expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
        expect(engine.filesFed, hasLength(1));
        // After load and after chunk 1. Nothing changed, so no second look.
        expect(probe.reads - before, 2);
        expect(engine.unloadCalls, 1);
        expect((await repo.byId(id))?.state, RecordingLifecycle.transcribing);
      });

      test('Record does not wait for the generation the unload waits for',
          () async {
        final id = await lowAfterFirstChunk(llmBytes: 2000 * mb);
        final generating = Completer<void>();
        final summary = scheduler.withLlm(() => generating.future);
        final replay = transcriber.transcribe(id, guardedPaths);
        while (engine.filesFed.isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(transcriber.isBusy, isTrue);

        await transcriber.hold().timeout(const Duration(seconds: 2));

        expect((await replay).failureOrNull?.kind, FailureKind.cancelled);
        expect((await repo.byId(id))?.state, RecordingLifecycle.transcribing);
        transcriber.release();
        generating.complete();
        await summary;
      });

      test('nor for the one a replay waits for before it loads', () async {
        final sequential = InferenceScheduler(
          memoryProbe: probe,
          tierOverride: ResidencyTier.sequential,
        );
        await sequential.start();
        addTearDown(sequential.dispose);
        sequential
          ..registerUnloader(ModelSlot.llm, () async {})
          ..markResident(ModelSlot.llm, gemmaOnGpu);
        final waiting = DeferredTranscriber(
          repository: repo,
          engine: engine,
          scheduler: sequential,
        );
        final id = await captured(2);
        await repo.setState(id, RecordingLifecycle.transcribing);
        final generating = Completer<void>();
        final summary = sequential.withLlm(() => generating.future);
        final replay = waiting.transcribe(id, guardedPaths);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(engine.loadCalls, 0);

        await waiting.hold().timeout(const Duration(seconds: 2));

        expect((await replay).failureOrNull?.kind, FailureKind.cancelled);
        expect(sequential.recognising, isFalse);
        expect((await repo.byId(id))?.state, RecordingLifecycle.transcribing);

        // Owed, and run again once the recording has stopped.
        waiting.release();
        generating.complete();
        await summary;
        expect((await waiting.transcribe(id, guardedPaths)).isOk, isTrue);
        expect(engine.filesFed, hasLength(2));
      });

      test('a second look moves the baseline and keeps the growth', () async {
        final guard = ReplayMemoryGuard(probe: probe, process: process);
        process.footprint = 3000 * mb;
        await guard.check('loaded');
        process.footprint = 3300 * mb;
        probe.availableBytes = 400 * mb;
        expect(await guard.check('chunk 1/3'), isA<MemoryLow>());

        // The LLM is unloaded.
        process.footprint = 1300 * mb;
        probe.availableBytes = 2400 * mb;
        expect(
          await guard.check('chunk 1/3', afterFreeing: true),
          isA<MemoryOk>(),
        );

        // 200 MB from the new baseline; the 300 MB before the unload is still
        // the worst recent growth, times 1.5. Had the second look been added
        // after the first, the 2000 MB drop would have hidden both.
        process.footprint = 1500 * mb;
        probe.availableBytes = 700 * mb;
        final verdict = await guard.check('chunk 2/3');
        expect((verdict as MemoryLow).reason, contains('next chunk +450 MB'));
      });

      test('the recogniser is claimed while chunks are fed, and given back',
          () async {
        // One model at a time: nothing may load the LLM — or unload the
        // recogniser for it — between the replay's load and its last decode.
        final id = await captured(3);
        final claimed = <bool>[];
        engine.onFeedFile = (path) async => claimed.add(scheduler.recognising);

        final result = await transcriber.transcribe(id, guardedPaths);

        expect(result.isOk, isTrue);
        expect(claimed, [true, true, true]);
        expect(scheduler.recognising, isFalse);
      });

      test('a replay that fails still gives the recogniser back', () async {
        final id = await captured(2);
        engine.onFeedFile = (path) async => throw StateError('decoder died');

        final result = await transcriber.transcribe(id, guardedPaths);

        expect(result.isOk, isFalse);
        expect(scheduler.recognising, isFalse);
      });

      test('a finished replay is never stopped for its last chunk', () async {
        final id = await captured(2);
        engine.onFeedFile = (path) async {
          if (engine.filesFed.length == 2) probe.availableBytes = 10 * mb;
        };

        final result = await transcriber.transcribe(id, guardedPaths);

        expect(result.isOk, isTrue);
        expect((await repo.byId(id))?.state, RecordingLifecycle.ready);
      });

      test('a device that will not say does not stop a replay', () async {
        final id = await captured(3);
        probe
          ..isKnown = false
          ..availableBytes = 0;

        final result = await transcriber.transcribe(id, guardedPaths);

        expect(result.isOk, isTrue);
        expect(engine.filesFed, hasLength(3));
      });

      test('the process footprint alone can stop it', () async {
        // The device still reports room — zram is absorbing the growth — but
        // the process is past the share of the phone it may take.
        final id = await captured(6);
        process.footprint = 3900 * mb;
        engine.onFeedFile = (path) async => process.footprint += 200 * mb;

        final result = await transcriber.transcribe(id, guardedPaths);

        expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
        expect(engine.filesFed.length, lessThan(6));
      });
    });
});
}

/// A process whose footprint the test sets directly.
class _FakeProcessMemory implements ProcessMemoryReader {
  int footprint = 1 << 30;

  @override
  Future<ProcessMemory?> read() async => ProcessMemory(
    rssBytes: footprint,
    swapBytes: 0,
    pssBytes: footprint,
    swapPssBytes: 0,
    peakRssBytes: footprint,
  );
}
