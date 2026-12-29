import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/capture/audio/audio_source.dart';
import 'package:minute/features/capture/capture_session.dart';
import 'package:minute/features/library/recording_repository.dart';

import '../../support/fakes.dart';
import '../../support/log_capture.dart';

void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late FakeAudioSource source;
  late FakeAsrEngine engine;
  late FakeKeepAlive keepAlive;
  late Directory chunkRoot;
  late CaptureSession session;
  late DateTime now;

  final modelPaths = AsrModelPaths.senseVoice(
    modelId: 'sensevoice-small-int8-2024-07-17',
    modelPath: '/models/model.int8.onnx',
    tokensPath: '/models/tokens.txt',
    vadModelPath: '/models/silero_vad.onnx',
  );

  /// A session whose wall clock is [now], moved by the test.
  CaptureSession sessionWithClock() => CaptureSession(
    source: source,
    engine: engine,
    repository: repo,
    modelPaths: modelPaths,
    chunkDirectory: chunkRoot,
    keepAlive: keepAlive,
    clock: () => now,
  );

  setUp(() {
    now = DateTime(2026, 7, 28, 10);
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    source = FakeAudioSource();
    engine = FakeAsrEngine();
    keepAlive = FakeKeepAlive();
    chunkRoot = Directory.systemTemp.createTempSync('minute_chunks');
    session = CaptureSession(
      source: source,
      engine: engine,
      repository: repo,
      modelPaths: modelPaths,
      chunkDirectory: chunkRoot,
      keepAlive: keepAlive,
    );
  });

  tearDown(() async {
    await session.dispose();
    await engine.dispose();
    await source.dispose();
    await db.close();
    if (chunkRoot.existsSync()) chunkRoot.deleteSync(recursive: true);
  });

  Future<int> startRecording() async {
    final id = await session.start(uuid: 'test-1', title: 'Platform sync');
    expect(id, isNotNull);
    return id!;
  }

  /// Audio has to actually arrive before the session leaves `starting`.
  Future<void> feed(int samples) async {
    source.emitSamples(samples);
    await pumpEventQueue();
  }

  group('start', () {
    test('creates a recording and opens the microphone', () async {
      final id = await startRecording();

      expect(source.started, isTrue);
      expect(source.requestedSampleRate, 16000);
      expect(engine.beginCalls, 1);

      final recording = await repo.byId(id);
      expect(recording?.title, 'Platform sync');
      expect(recording?.state, RecordingLifecycle.recording);
    });

    test('is in the starting state until the first buffer arrives', () async {
      await startRecording();
      expect(session.state.status, CaptureStatus.starting);

      await feed(1600);
      expect(session.state.status, CaptureStatus.recording);
    });

    test('loads the models before opening the microphone', () async {
      await startRecording();
      expect(engine.loadCalls, 1);
      expect(session.state.modelLoadTime, isNotNull);
    });

    test('starts the keep-alive in the same gesture as the tap', () async {
      // Android 14 rejects a microphone foreground service started from the
      // background, so this must happen before the stream opens.
      await startRecording();
      expect(keepAlive.started, isTrue);
    });

    test("logs the kind of microphone, not its owner's name", () async {
      source.input = const InputRoute(
        InputKind.bluetooth,
        name: "Bartholomew's Buds",
      );
      final logged = (await printedBy(() async {
        await startRecording();
        await pumpEventQueue();
      })).join('\n');

      expect(session.state.inputRoute?.name, "Bartholomew's Buds");
      expect(logged, contains('minute.capture: input: '));
      expect(logged, isNot(contains('Bartholomew')));
    });

    test('a refused microphone fails without creating a recording', () async {
      source.permitted = false;
      final id = await session.start(uuid: 'denied', title: 'x');

      expect(id, isNull);
      expect(session.state.status, CaptureStatus.failed);
      expect(session.state.failure?.kind, FailureKind.permissionDenied);
      expect(session.state.failure?.message, contains('microphone'));
      expect(await repo.watchAll().first, isEmpty);
      expect(source.started, isFalse);
      expect(keepAlive.started, isFalse);
    });

    test('the chunk directory is per-recording', () async {
      await startRecording();
      expect(engine.wavDirectory, contains('test-1'));
      expect(Directory('${chunkRoot.path}/test-1').existsSync(), isTrue);
    });
  });

  group('the pipeline', () {
    test('feeds resampled audio to the engine', () async {
      await startRecording();
      await feed(16000);
      expect(engine.samplesFed, 16000);
    });

    test('segments from the engine land in drift, in order', () async {
      final id = await startRecording();
      await feed(1600);

      engine
        ..emitSegment(
          text: "The migration can't land before the audit closes.",
          start: const Duration(seconds: 2),
          end: const Duration(seconds: 8),
        )
        ..emitSegment(
          text: 'Then we cut scope.',
          start: const Duration(seconds: 9),
          end: const Duration(seconds: 12),
        );
      await pumpEventQueue();
      await session.stop();

      final segments = await repo.segmentsOf(id);
      expect(segments.map((s) => s.idx), [0, 1]);
      expect(segments.first.start, const Duration(seconds: 2));
      expect(segments.last.text, 'Then we cut scope.');
    });

    test('VAD boundaries are kept verbatim, not snapped to a grid', () async {
      // The whole point of Phase 2: a segment ends where the speaker stopped,
      // not where a 30-second timer fired.
      final id = await startRecording();
      await feed(1600);

      engine.emitSegment(
        text: 'Sorry — I can confirm Thursday.',
        start: const Duration(minutes: 16, seconds: 26, milliseconds: 340),
        end: const Duration(minutes: 16, seconds: 48, milliseconds: 910),
      );
      await pumpEventQueue();
      await session.stop();

      final segment = (await repo.segmentsOf(id)).single;
      expect(segment.start.inMilliseconds, 986340);
      expect(segment.end.inMilliseconds, 1008910);
    });

    test('heardAnything stays false until speech lands', () async {
      await startRecording();
      await feed(16000);
      expect(session.state.heardAnything, isFalse);

      engine.emitSegment(
        text: 'hello',
        start: Duration.zero,
        end: const Duration(seconds: 1),
      );
      await pumpEventQueue();
      expect(session.state.heardAnything, isTrue);
    });

    test('a chunk write with no segments is still accounted for', () async {
      await startRecording();
      await feed(1600);

      engine.emitChunkWritten(headerCheck: 'OK rate=16000 samples=480000');
      await pumpEventQueue();

      expect(session.state.chunkBytesOnDisk, 960044);
      expect(session.state.wavHeaderCheck, startsWith('OK'));
      expect(session.state.segmentCount, 0);
    });

    test('chunk WAVs are deleted when the recording is finalized', () async {
      await startRecording();
      final sessionDir = Directory('${chunkRoot.path}/test-1');
      expect(sessionDir.existsSync(), isTrue);

      await feed(1600);
      await session.stop();

      expect(sessionDir.existsSync(), isFalse);
    });

    test('a failed transcription keeps the audio, as both screens promise',
        () async {
      // The bug this pins: the delete sat *outside* the failure guard, so the
      // one case where the audio is the only remaining record — the transcript
      // did not survive — was the one case it was thrown away. Two screens said
      // "audio kept" and "your audio is safe" over an empty directory.
      final id = await startRecording();
      final sessionDir = Directory('${chunkRoot.path}/test-1');
      await feed(1600);

      engine.failWith('decoder died');
      await pumpEventQueue();
      await session.stop();

      expect(session.state.status, CaptureStatus.failed);
      expect(sessionDir.existsSync(), isTrue, reason: 'the audio is kept');

      expect(
        (await repo.byId(id))!.audioRetained,
        isTrue,
        reason: 'and the detail screen can offer to export or retry it',
      );
    });

    test('the level notifier tracks the buffer, not the state stream', () async {
      // Eight updates a second must not go through the provider graph.
      await startRecording();
      expect(session.level.value, 0);

      await feed(1600);
      expect(session.level.value, greaterThan(0));
    });
  });

  group('pause and resume', () {
    test('pause stops the source and freezes the level', () async {
      await startRecording();
      await feed(1600);

      await session.pause();
      expect(session.state.status, CaptureStatus.paused);
      expect(source.paused, isTrue);
      expect(session.level.value, 0);
    });

    test('audio arriving while paused is ignored', () async {
      await startRecording();
      await feed(1600);
      await session.pause();

      await feed(16000);
      expect(engine.samplesFed, 1600);
    });

    test('resume returns to recording and writes no gap', () async {
      // A user-chosen pause is not a hole in the record — they know it
      // happened, and the transcript should not imply otherwise.
      await startRecording();
      await feed(1600);
      await session.pause();
      await session.resume();

      expect(session.state.status, CaptureStatus.recording);
      expect(engine.gaps, isEmpty);
    });

    test('pause is a no-op unless recording', () async {
      await session.pause();
      expect(session.state.status, CaptureStatus.idle);
    });
  });

  group('interruption', () {
    test('a phone call moves to interrupted, not paused, and says why',
        () async {
      await startRecording();
      await feed(1600);

      source.interrupt(CaptureInterruption.began);
      await pumpEventQueue();

      expect(session.state.status, CaptureStatus.interrupted);
      expect(session.state.interruptionReason, contains('microphone'));
      expect(keepAlive.updates, isNotEmpty);
    });

    test('the interruption ending does NOT resume recording', () async {
      // The rule the whole design rests on: a recorder that silently restarts
      // after a phone call is a privacy incident, whatever the OS permits.
      await startRecording();
      await feed(1600);

      source.interrupt(CaptureInterruption.began);
      await pumpEventQueue();
      source.interrupt(CaptureInterruption.ended);
      await pumpEventQueue();

      expect(session.state.status, CaptureStatus.interrupted);
      expect(source.paused, isFalse, reason: 'nothing resumed on its own');
    });

    test('resuming after an interruption writes an explicit gap', () async {
      await startRecording();
      await feed(1600);

      source.interrupt(CaptureInterruption.began);
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await session.resume();

      expect(engine.gaps, hasLength(1));
      expect(engine.gaps.single.inMilliseconds, greaterThan(0));
      expect(session.state.status, CaptureStatus.recording);
      expect(session.state.interruptionReason, isNull);
    });

    test('the gap reaches the transcript as a gap row', () async {
      final id = await startRecording();
      await feed(1600);

      source.interrupt(CaptureInterruption.began);
      await pumpEventQueue();
      await session.resume();
      await pumpEventQueue();
      await session.stop();

      final segments = await repo.segmentsOf(id);
      expect(segments.single.isGap, isTrue);
      expect(segments.single.text, isEmpty);
    });

    test('a mic steal is treated as an interruption, not a crash', () async {
      // On Android another app taking the input terminates the stream.
      final id = await startRecording();
      await feed(1600);

      source.emitError(StateError('mic stolen by another app'));
      await pumpEventQueue();

      expect(session.state.status, CaptureStatus.interrupted);
      expect((await repo.byId(id))?.state, RecordingLifecycle.recording);
    });

    test('a resume that fails finalizes rather than pretending', () async {
      // The twenty-minute call: the session is gone and cannot come back.
      final id = await startRecording();
      await feed(1600);
      source.interrupt(CaptureInterruption.began);
      await pumpEventQueue();

      source.resumeError = StateError('session gone');
      await session.resume();

      expect(session.state.status, CaptureStatus.done);
      expect(session.state.failure, isA<RecordingEnded>());
      expect(session.state.failure?.message, contains('saved'));
      expect((await repo.byId(id))?.state, RecordingLifecycle.ready);
    });

    test('a route change does not interrupt', () async {
      // Headphones unplugged: recording continues on the new route.
      await startRecording();
      await feed(1600);

      source.interrupt(CaptureInterruption.routeChanged);
      await pumpEventQueue();

      expect(session.state.status, CaptureStatus.recording);
    });
  });

  group('the sample-rate trap', () {
    test('the resampler stays disengaged when 16 kHz is honored', () async {
      await startRecording();
      await feed(16000);

      expect(session.state.resamplerEngaged, isFalse);
      expect(engine.samplesFed, 16000);
    });

    test('a 48 kHz platform engages the resampler and is recorded', () async {
      final id = await startRecording();
      await feed(1600);

      source.reportEffectiveSampleRate(48000);
      expect(session.state.resamplerEngaged, isTrue);

      // Three seconds at 48 kHz must reach the engine as one second at 16 kHz.
      // If it arrives as three, sherpa transcribes nonsense and reports no
      // error at all.
      await feed(48000 * 3);

      expect(engine.samplesFed - 1600, closeTo(48000, 60));
      expect((await repo.byId(id))?.effectiveSampleRate, 48000);
      expect((await repo.byId(id))?.wasResampled, isTrue);
    });
  });

  group('measuring the rate the platform never reports', () {
    // `record` declares `onConfigChanged` but no platform package implements
    // it — `record_android` does not mention it once. So the callback the
    // resampler depends on never fires, and a phone that quietly hands back
    // 48 kHz is fed to sherpa labelled 16 kHz. Models are 16 kHz only and
    // return plausible-looking garbage rather than an error, so nothing
    // downstream notices either. Counting samples against the clock needs no
    // plugin support and cannot be removed by a dependency bump.
    test('detects 48 kHz with no callback at all and engages the resampler',
        () async {
      session = sessionWithClock();
      final id = await session.start(uuid: 'r-rate', title: 'Platform sync');

      // Three seconds of wall clock, three seconds of audio at 48 kHz — and
      // the platform says nothing.
      await feed(48000);
      now = now.add(const Duration(seconds: 1));
      await feed(48000);
      now = now.add(const Duration(seconds: 1));
      await feed(48000);
      now = now.add(const Duration(seconds: 1));
      await feed(48000);

      expect(session.state.effectiveSampleRate, 48000);
      expect(session.state.resamplerEngaged, isTrue);
      expect((await repo.byId(id!))?.wasResampled, isTrue);
    });

    test('confirms 16 kHz without touching anything', () async {
      session = sessionWithClock();
      await session.start(uuid: 'r-rate-ok', title: 'Platform sync');

      await feed(16000);
      now = now.add(const Duration(seconds: 1));
      await feed(16000);
      now = now.add(const Duration(seconds: 1));
      await feed(16000);
      now = now.add(const Duration(seconds: 1));

      expect(session.state.effectiveSampleRate, 16000);
      expect(session.state.resamplerEngaged, isFalse);
      // Nothing was resampled, so every sample reached the engine.
      expect(engine.samplesFed, 48000);
    });

    // Time without audio, counted as if there had been some: one second of
    // 16 kHz sound around a three second hole measured as 8 kHz, and the
    // resampler was pointed there for the rest of the recording.
    for (final (name, stopAudio) in <(String, Future<void> Function())>[
      ('a pause', () => session.pause()),
      (
        'an interruption',
        () async {
          source.interrupt(CaptureInterruption.began);
          await pumpEventQueue();
        },
      ),
    ]) {
      test('$name inside the window starts the measurement again', () async {
        session = sessionWithClock();
        final logged = await printedBy(() async {
          await session.start(uuid: 'r-rate-hole', title: 'Platform sync');
          await feed(16000);
          now = now.add(const Duration(seconds: 1));
          await feed(16000);

          await stopAudio();
          now = now.add(const Duration(seconds: 3));
          await session.resume();

          await feed(16000);
          for (var i = 0; i < 2; i++) {
            now = now.add(const Duration(seconds: 1));
            await feed(16000);
          }
        });

        expect(session.state.effectiveSampleRate, 16000);
        expect(session.state.resamplerEngaged, isFalse);
        expect(engine.samplesFed, 5 * 16000);
        expect(
          logged,
          contains('minute.capture: capture rate confirmed at 16000 Hz'),
        );
      });
    }

    test('measures nothing until the window has passed', () async {
      // Half a second is not enough to tell 16 from 48 kHz, and acting early
      // would resample correct audio.
      session = sessionWithClock();
      await session.start(uuid: 'r-rate-early', title: 'Platform sync');

      await feed(24000);
      now = now.add(const Duration(milliseconds: 500));
      await feed(24000);

      expect(session.state.resamplerEngaged, isFalse);
      expect(session.state.effectiveSampleRate, 16000);
    });

    test('ignores a rate that matches nothing a phone captures at', () async {
      // A stalled stream or a scheduler hiccup must not be mistaken for a
      // configuration, or the resampler is pointed somewhere absurd.
      session = sessionWithClock();
      await session.start(uuid: 'r-rate-junk', title: 'Platform sync');

      await feed(700);
      now = now.add(const Duration(seconds: 3));
      await feed(700);

      expect(session.state.resamplerEngaged, isFalse);
      expect(session.state.effectiveSampleRate, 16000);
    });
  });

  group('the length of a recording', () {
    setUp(() => session = sessionWithClock());

    Future<void> feedSeconds(int seconds) async {
      for (var i = 0; i < seconds; i++) {
        await feed(16000);
        now = now.add(const Duration(seconds: 1));
      }
    }

    test('does not count the time the user paused it', () async {
      // Seen on a phone: 49 s of audio and transcript under a heading that
      // said 1:51, because the clock ran through a 62 s pause.
      final id = await startRecording();
      await feedSeconds(3);
      await session.pause();
      now = now.add(const Duration(seconds: 62));
      await session.resume();
      await feedSeconds(1);
      await session.stop();

      final recording = await repo.byId(id);
      expect(recording?.duration, const Duration(seconds: 4));
      expect(
        recording?.endedAt?.difference(recording.startedAt),
        const Duration(seconds: 66),
        reason: 'when it ended is still the clock',
      );
    });

    test('counts an interruption, because the transcript shows it', () async {
      final id = await startRecording();
      await feedSeconds(3);
      source.interrupt(CaptureInterruption.began);
      await pumpEventQueue();
      now = now.add(const Duration(seconds: 62));
      await session.resume();
      await feedSeconds(1);
      await session.stop();

      expect(engine.gaps, [const Duration(seconds: 62)]);
      expect((await repo.byId(id))?.duration, const Duration(seconds: 66));
    });

    test('is the same for a recording that failed', () async {
      final id = await startRecording();
      await feedSeconds(3);
      await session.pause();
      now = now.add(const Duration(seconds: 62));
      await session.resume();
      source.interrupt(CaptureInterruption.began);
      await pumpEventQueue();
      now = now.add(const Duration(seconds: 10));
      await session.resume();
      await feedSeconds(1);
      engine.emitError(StateError('recognizer died'));
      await pumpEventQueue();

      final recording = await repo.byId(id);
      expect(recording?.state, RecordingLifecycle.failed);
      expect(recording?.duration, const Duration(seconds: 14));
    });
  });

  group('stop', () {
    test('marks the recording ready, writes a duration, stops the keep-alive',
        () async {
      final id = await startRecording();
      await feed(16000);
      await session.stop();

      final recording = await repo.byId(id);
      expect(recording?.state, RecordingLifecycle.ready);
      expect(recording?.endedAt, isNotNull);
      expect(session.state.status, CaptureStatus.done);
      expect(source.stopped, isTrue);
      expect(keepAlive.stopped, isTrue);
    });

    test('waits for pending segment writes to commit', () async {
      final id = await startRecording();
      await feed(1600);

      for (var i = 0; i < 5; i++) {
        engine.emitSegment(
          text: 'segment $i',
          start: Duration(seconds: i * 2),
          end: Duration(seconds: i * 2 + 1),
        );
      }
      // Deliberately not pumped: stop() has to drain them.
      await session.stop();

      expect(await repo.segmentsOf(id), hasLength(5));
    });

    test('stopping when idle does nothing', () async {
      await session.stop();
      expect(session.state.status, CaptureStatus.idle);
    });

    test('stopping while paused still finalizes', () async {
      final id = await startRecording();
      await feed(1600);
      await session.pause();
      await session.stop();

      expect((await repo.byId(id))?.state, RecordingLifecycle.ready);
    });

    test('the engine outlives the session', () async {
      await startRecording();
      await feed(1600);
      await session.stop();
      await session.dispose();

      // Model residency must survive across recordings.
      expect(engine.disposed, isFalse);
    });
  });

  test('deleting its row does not stop a recording, and the next launch erases '
      'all of it', () async {
    // Why neither menu offers Delete while one is being made
    // (`watchBeingRecorded`): there is no row left to say it goes on.
    session = CaptureSession(
      source: source,
      engine: engine,
      repository: repo,
      modelPaths: modelPaths,
      chunkDirectory: chunkRoot,
      keepAlive: keepAlive,
      retainChunks: true,
    );
    final id = await startRecording();
    await feed(1600);
    await repo.softDelete(id);

    expect(await repo.watchAll().first, isEmpty);
    expect(session.state.status, CaptureStatus.recording);
    expect(source.stopped, isFalse);
    engine.emitSegment(
      text: 'said after it was deleted',
      start: Duration.zero,
      end: const Duration(seconds: 1),
    );
    await pumpEventQueue();
    await session.stop();
    expect(session.state.status, CaptureStatus.done);
    expect(await repo.segmentsOf(id), hasLength(1));
    expect(await repo.watchAll().first, isEmpty);

    await repo.purgeDeleted(
      deletedBefore: DateTime.now().add(const Duration(seconds: 1)),
      audioHome: chunkRoot,
    );
    expect(await repo.byId(id), isNull);
    expect(await repo.segmentsOf(id), isEmpty);
    expect(Directory('${chunkRoot.path}/test-1').existsSync(), isFalse);
  });

  group('discard', () {
    late int id;
    Directory folder() => Directory('${chunkRoot.path}/test-1');

    Future<void> recordSomething() async {
      id = await startRecording();
      await feed(1600);
      File('${folder().path}/chunk-0000.wav').writeAsBytesSync([1, 2, 3]);
    }

    test('keeps nothing, and lets go of the phone', () async {
      await recordSomething();
      await session.discard();

      expect(await repo.watchAll().first, isEmpty);
      expect(folder().existsSync(), isFalse);
      expect(source.stopped, isTrue);
      expect(keepAlive.stopped, isTrue);
      expect(engine.endCalls, 1, reason: 'it is done with the folder');
      expect(session.state.failure, isNull);
    });

    test('forgets the voice it learned, without waiting for the next '
        'launch', () async {
      await recordSomething();
      engine.emitSegment(
        text: 'nobody is meant to keep this',
        start: Duration.zero,
        end: const Duration(seconds: 1),
      );
      await pumpEventQueue();
      final speaker = await repo.enrollSpeaker(
        name: 'Recognized Voice 1',
        embedding: Float32List.fromList([1, 0, 0]),
        embeddingModelId: 'campplus',
      );
      await repo.attributeSegment(
        recordingId: id,
        idx: 0,
        speakerId: speaker,
      );

      await session.discard();

      expect(await repo.byId(id), isNull);
      expect(await repo.segmentsOf(id), isEmpty);
      expect(await repo.speakerProfiles(), isEmpty);
      expect(folder().existsSync(), isFalse);
    });

    test('one that cannot be removed yet is out of the archive, and left for '
        'the launch purge', () async {
      await recordSomething();
      await db.customStatement(
        'CREATE TRIGGER stuck BEFORE DELETE ON recordings '
        "BEGIN SELECT RAISE(ABORT, 'stuck'); END",
      );
      await session.discard();

      expect(await repo.watchAll().first, isEmpty);
      expect(await repo.byId(id), isNotNull);
      expect(folder().existsSync(), isFalse);
      expect(source.stopped, isTrue);
      expect(keepAlive.stopped, isTrue);

      await db.customStatement('DROP TRIGGER stuck');
      await repo.purgeDeleted(
        deletedBefore: DateTime.now().add(const Duration(seconds: 1)),
        audioHome: chunkRoot,
      );
      expect(await repo.byId(id), isNull);
    });

    test('keeps the row while the engine may still be writing', () async {
      // The row is the only thing that would find a chunk written after this.
      await recordSomething();
      engine.endError = StateError('no answer');
      await session.discard();

      expect(await repo.watchAll().first, isEmpty);
      expect(await repo.byId(id), isNotNull);
      expect(folder().existsSync(), isFalse);

      Directory(folder().path).createSync();
      File('${folder().path}/chunk-0001.wav').writeAsBytesSync([1]);
      await repo.purgeDeleted(
        deletedBefore: DateTime.now().add(const Duration(seconds: 1)),
        audioHome: chunkRoot,
      );
      expect(await repo.byId(id), isNull);
      expect(folder().existsSync(), isFalse);
    });

    test('is never reported as saving', () async {
      await recordSomething();
      final seen = <CaptureStatus>[];
      final sub = session.states.listen((s) => seen.add(s.status));
      await session.discard();
      await pumpEventQueue();
      await sub.cancel();

      expect(seen, contains(CaptureStatus.discarding));
      expect(seen, isNot(contains(CaptureStatus.finishing)));
    });

    test('writes nothing that is decoded on the way out', () async {
      await recordSomething();
      final discarded = session.discard();
      engine
        ..emitSegment(
          text: 'too late',
          start: Duration.zero,
          end: const Duration(seconds: 1),
        )
        ..emitError(StateError('and broken'));
      await discarded;
      await pumpEventQueue();

      expect(await repo.segmentsOf(id), isEmpty);
      expect(session.state.failure, isNull);
    });

    test('works while paused, and is nothing when idle', () async {
      await session.discard();
      expect(session.state.status, CaptureStatus.idle);

      await recordSomething();
      await session.pause();
      await session.discard();
      expect(await repo.watchAll().first, isEmpty);
      expect(folder().existsSync(), isFalse);
    });
  });

  group('failure', () {
    test('an engine failure marks the recording and keeps what was written',
        () async {
      final id = await startRecording();
      await feed(1600);

      engine.emitSegment(
        text: 'before the failure',
        start: Duration.zero,
        end: const Duration(seconds: 3),
      );
      await pumpEventQueue();
      engine.emitError(StateError('recognizer died'));
      await pumpEventQueue();

      expect(session.state.status, CaptureStatus.failed);
      final recording = await repo.byId(id);
      expect(recording?.state, RecordingLifecycle.failed);

      // Nothing about a failure discards what was already captured.
      expect(await repo.segmentsOf(id), hasLength(1));
    });

    test('an engine failure closes the microphone, once', () async {
      // The bar says Record again after this. Nothing may still be listening.
      final id = await startRecording();
      await feed(1600);

      engine
        ..emitError(StateError('recognizer died'))
        ..emitError(StateError('and again'));
      await pumpEventQueue();

      expect(source.stopped, isTrue);
      expect(keepAlive.stopped, isTrue);
      expect(engine.endCalls, 1, reason: 'the last partial chunk is written');
      expect(session.state.failure?.kind, FailureKind.engineFailed);
      expect(session.state.failure, isA<RecordingEnded>());
      // The words shown are ours, never the engine's.
      expect(session.state.failure?.message, isNot(contains('died')));
      expect(
        (await repo.byId(id))?.errorMessage,
        isNot(contains('died')),
      );
    });

    test('a microphone that will not open is a failure, not an exception, and '
        'leaves nothing behind', () async {
      source.startError = StateError('in use');

      final id = await session.start(uuid: 'test-1', title: 'x');

      expect(id, isNull);
      expect(session.state.status, CaptureStatus.failed);
      expect(session.state.failure?.kind, FailureKind.engineFailed);
      expect(session.state.failure?.message, contains('Tap Record'));
      expect(session.state.failure, isNot(isA<RecordingEnded>()));
      expect(await repo.watchAll().first, isEmpty);
      expect(Directory('${chunkRoot.path}/test-1').existsSync(), isFalse);
      expect(keepAlive.stopped, isTrue);
    });
  });
}
