/// A language model that is still loading, and something that needs it gone.
///
/// Loading Gemma takes seconds, up to eighteen the first time, and it is what
/// follows every recording, so the next Record, replay or import often lands in
/// it. The real services do the loading here: what is under test is that they
/// tell the scheduler, and that they load where it can wait for them.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/llm/llm_provider.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/llm/local/scheduled_local_provider.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/cleanup/cleanup_service.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:path/path.dart' as p;

import '../../support/llm_fakes.dart';

void main() {
  late Directory temp;
  late FakeMemoryProbe probe;
  late LocalLlmRuntime runtime;
  late LlmModelConfig gemma;

  /// What the engine did, in order.
  late List<String> events;

  /// Open while Gemma is loading. An error put in it fails the load.
  late Completer<void> loading;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('minute_load_in_flight');
    final file = File(p.join(temp.path, 'gemma.litertlm'))
      ..writeAsBytesSync([1]);
    gemma = LlmModelConfig.forSpec(
      gemma4E2b,
      modelPath: file.path,
      tier: ResidencyTier.coResident,
    );
    // An S23 with a few apps in the background.
    probe = FakeMemoryProbe(totalBytes: s23TotalBytes, availableBytes: 1 << 30)
      ..reclaimsCachedApps = true;
    events = [];
    loading = Completer<void>();
    runtime = LocalLlmRuntime(
      loader: (config) async {
        events.add('loading');
        await loading.future;
        events.add('loaded');
        return FakeLlmEngineHost()
          ..sessionReplies = [ScriptedReply.whole('An answer.')];
      },
    );
  });

  tearDown(() => temp.deleteSync(recursive: true));

  Future<InferenceScheduler> phone({ResidencyTier? tier}) async {
    final scheduler = InferenceScheduler(
      memoryProbe: probe,
      tierOverride: tier,
    );
    await scheduler.start();
    addTearDown(scheduler.dispose);
    scheduler.registerUnloader(ModelSlot.llm, () async {
      if (runtime.isLoaded) events.add('unloaded');
      await runtime.unload();
    });
    return scheduler;
  }

  /// Asks a question, and returns once Gemma is loading for it. The future
  /// ends with the answer, or with what went wrong.
  Future<Future<Object?>> asking(InferenceScheduler scheduler) async {
    final provider = ScheduledLocalLlmProvider(
      runtime: runtime,
      scheduler: scheduler,
      config: gemma,
    );
    final answer = scheduler
        .streamWithLlm(
          () => provider.stream(
            system: 'Answer.',
            messages: [LlmMessage.text(LlmRole.user, 'What was decided?')],
          ),
        )
        .toList()
        .then<Object?>((events) => events, onError: (Object e) => e);
    while (events.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(events, ['loading']);
    return answer;
  }

  Future<Result<void>> reserveRecogniser(
    InferenceScheduler scheduler, {
    bool mayWaitForLlm = true,
  }) {
    scheduler.claimRecogniser();
    return scheduler.reserve(
      ModelSlot.asr,
      parakeetUltra,
      mayWaitForLlm: mayWaitForLlm,
    );
  }

  test('a replay waits for the load to end, then has it unloaded', () async {
    final scheduler = await phone();
    final answer = await asking(scheduler);

    final replay = reserveRecogniser(
      scheduler,
    ).whenComplete(() => events.add('room'));
    await pumpEventQueue();
    expect(events, ['loading'], reason: 'not beside a model on its way in');

    loading.complete();
    expect((await replay).isOk, isTrue);
    await answer;
    expect(events, ['loading', 'loaded', 'unloaded', 'room']);
  });

  for (final tier in [ResidencyTier.coResident, ResidencyTier.sequential]) {
    test('an import does too, on the ${tier.name} tier', () async {
      final scheduler = await phone(tier: tier);
      final answer = await asking(scheduler);

      scheduler.claimRecogniser();
      final freed = scheduler
          .freeForRecogniser(mayWaitForLlm: true)
          .whenComplete(() => events.add('room'));
      await pumpEventQueue();
      expect(events, ['loading']);

      loading.complete();
      expect(await freed, isTrue);
      await answer;
      expect(events, ['loading', 'loaded', 'unloaded', 'room']);
    });
  }

  test('Record does not wait, and is told there is no room', () async {
    // Which `CaptureSession` turns into "record now, transcribe after".
    final scheduler = await phone();
    final answer = await asking(scheduler);

    final room = await reserveRecogniser(
      scheduler,
      mayWaitForLlm: false,
    ).timeout(const Duration(seconds: 2));

    expect(room.failureOrNull?.kind, FailureKind.outOfMemory);
    expect(events, ['loading'], reason: 'the load is left alone');
    loading.complete();
    await answer;
  });

  test('Record is live beside a load of which both fit', () async {
    final scheduler = await phone();
    final answer = await asking(scheduler);
    scheduler.claimRecogniser();

    final room = await scheduler.reserve(
      ModelSlot.asr,
      asrCostOf(senseVoiceSmallInt8),
      mayWaitForLlm: false,
    );

    expect(room.isOk, isTrue);
    loading.complete();
    await answer;
  });

  test('a model still loading is not said to be loaded', () async {
    final scheduler = await phone();
    final answer = await asking(scheduler);
    expect(scheduler.residentSlots, isEmpty);

    loading.complete();
    await answer;
    expect(scheduler.residentSlots, {ModelSlot.llm});
  });

  group('gives its cost back', () {
    /// Whether Record finds room while another job has the queue, so that
    /// nothing could be unloaded for it. It must not need to be.
    Future<bool> recordIsLive(InferenceScheduler scheduler) async {
      final other = Completer<void>();
      final job = scheduler.withLlm(() => other.future);
      await pumpEventQueue();
      final room = await reserveRecogniser(scheduler, mayWaitForLlm: false);
      other.complete();
      await job;
      return room.isOk;
    }

    test('a load that fails', () async {
      final scheduler = await phone();
      final answer = await asking(scheduler);
      loading.completeError(StateError('no such backend'));
      expect(await answer, isA<AppFailure>());

      expect(await recordIsLive(scheduler), isTrue);
    });

    test('a load that throws', () async {
      final scheduler = await phone();
      await expectLater(
        scheduler.withLlm(
          () => scheduler.loadInto<void>(
            ModelSlot.llm,
            gemmaOnGpu,
            () async => throw StateError('gone'),
          ),
        ),
        throwsStateError,
      );

      expect(await recordIsLive(scheduler), isTrue);
    });

    test('a load that fails in the place of a loaded model', () async {
      // The runtime unloads the old one before it tries the new one.
      final scheduler = await phone();
      loading.complete();
      await scheduler.withLlm(
        () => scheduler.loadInto(
          ModelSlot.llm,
          gemma.memoryEstimate(),
          () => runtime.load(gemma),
        ),
      );
      expect(scheduler.residentSlots, {ModelSlot.llm});
      final gone = LlmModelConfig.forSpec(
        lfm25_1_2b,
        modelPath: p.join(temp.path, 'deleted.litertlm'),
        tier: ResidencyTier.coResident,
      );
      final result = await scheduler.withLlm(
        () => scheduler.loadInto(
          ModelSlot.llm,
          gone.memoryEstimate(),
          () => runtime.load(gone),
        ),
      );
      expect(result.failureOrNull?.kind, FailureKind.modelMissing);
      expect(runtime.isLoaded, isFalse);

      expect(scheduler.residentSlots, isEmpty);
      expect(await recordIsLive(scheduler), isTrue);
    });

    test('a load there was no room for', () async {
      final scheduler = await phone();
      probe.availableBytes = 100 << 20;
      final result = await scheduler.withLlm(
        () => scheduler.loadInto(
          ModelSlot.llm,
          gemma.memoryEstimate(),
          () => runtime.load(gemma),
        ),
      );
      expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
      expect(events, isEmpty);

      probe.availableBytes = 1 << 30;
      expect(await recordIsLive(scheduler), isTrue);
    });
  });

  test(
    'a load nobody waits for any more is still unloaded for an import',
    () async {
      // Stop, while the model is loading for the answer. The load goes on.
      final scheduler = await phone();
      final provider = ScheduledLocalLlmProvider(
        runtime: runtime,
        scheduler: scheduler,
        config: gemma,
      );
      final answer = scheduler
          .streamWithLlm(
            () => provider.stream(
              system: 'Answer.',
              messages: [LlmMessage.text(LlmRole.user, 'What was decided?')],
            ),
          )
          .listen((_) {});
      while (events.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      final stopped = answer.cancel();

      scheduler.claimRecogniser();
      final freed = scheduler.freeForRecogniser(mayWaitForLlm: true);
      await pumpEventQueue();
      loading.complete();

      expect(await freed, isTrue);
      await stopped;
      expect(events, ['loading', 'loaded', 'unloaded']);
      expect(runtime.isLoaded, isFalse);
    },
  );

  test('a recording that begins while memory is read comes first', () async {
    // The claim falls between the first look at it and the grant.
    final scheduler = await phone();
    probe.onRead = scheduler.claimRecogniser;

    final result = await scheduler.withLlm(
      () => scheduler.loadInto(
        ModelSlot.llm,
        gemma.memoryEstimate(),
        () => runtime.load(gemma),
      ),
    );

    expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
    expect(events, isEmpty);
  });

  test('cleanup loads where an import can wait for it', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final repo = DriftRecordingRepository(db);
    final recording = await repo.startRecording(
      uuid: 'r1',
      title: 'Platform sync',
      startedAt: DateTime.utc(2026),
      asrModelId: 'parakeet',
      effectiveSampleRate: 16000,
    );
    final scheduler = await phone();
    final cleanup = CleanupService(
      repository: repo,
      runtime: runtime,
      scheduler: scheduler,
      modelConfig: gemma,
    );
    addTearDown(cleanup.dispose);
    await cleanup.beginRecording(recording.id);
    cleanup.enqueue(recording.id, idx: 0, text: 'UM SO THE AUDIT CLOSES');
    final cleaning = cleanup.finish(recording.id);
    while (events.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }

    scheduler.claimRecogniser();
    final freed = scheduler
        .freeForRecogniser(mayWaitForLlm: true)
        .whenComplete(() => events.add('room'));
    await pumpEventQueue();
    expect(events, ['loading']);

    loading.complete();
    expect(await freed, isTrue);
    await cleaning;
    expect(events, ['loading', 'loaded', 'unloaded', 'room']);
  });
}
