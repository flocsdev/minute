/// Residency arbitration.
///
/// The three behaviours worth pinning down: an over-budget load is refused
/// rather than attempted, the sequential tier frees the recognizer *before*
/// checking whether the LLM fits, and a recognizer that never goes quiet
/// degrades cleanup to "slower" rather than "never".
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/result.dart';

import '../../support/llm_fakes.dart';

const int gb = 1 << 30;

/// What `EmbeddingService` reserves for the default search model.
final searchModelCost = ModelMemoryEstimate(
  residentBytes: 160 << 20,
  mappedBytes: embeddingGemma300mQ8.primary.expectedBytes,
);

void main() {
  late FakeMemoryProbe probe;
  late StreamController<bool> asrDecoding;
  late List<String> unloaded;

  setUp(() {
    probe = FakeMemoryProbe();
    asrDecoding = StreamController<bool>.broadcast();
    unloaded = <String>[];
  });

  tearDown(() => asrDecoding.close());

  Future<InferenceScheduler> build({
    ResidencyTier? tier,
    Duration idleTimeout = const Duration(seconds: 20),
    bool residentAsr = true,
  }) async {
    final scheduler = InferenceScheduler(
      memoryProbe: probe,
      tierOverride: tier,
      asrIdleTimeout: idleTimeout,
    );
    await scheduler.start(asrDecoding: asrDecoding.stream);
    scheduler
      ..registerUnloader(ModelSlot.asr, () async => unloaded.add('asr'))
      ..registerUnloader(ModelSlot.llm, () async => unloaded.add('llm'));
    if (residentAsr) scheduler.markResident(ModelSlot.asr, parakeetUltra);
    addTearDown(scheduler.dispose);
    return scheduler;
  }

  group('tiering', () {
    test('reads the tier from the device once', () async {
      probe.totalBytes = 8 * gb;
      final scheduler = await build();

      expect(scheduler.tier, ResidencyTier.coResident);
      expect(scheduler.coResident, isTrue);
      expect(scheduler.llmAvailable, isTrue);
    });

    test('a 6 GB device is sequential, not co-resident', () async {
      probe.totalBytes = 6 * gb;
      final scheduler = await build();

      expect(scheduler.tier, ResidencyTier.sequential);
      expect(scheduler.coResident, isFalse);
      expect(scheduler.llmAvailable, isTrue);
    });

    test('a 4 GB device has no local LLM', () async {
      probe.totalBytes = 4 * gb;
      final scheduler = await build();

      expect(scheduler.llmAvailable, isFalse);
    });

    test(
      'reading the tier before start is a programming error, not a guess',
      () {
        final scheduler = InferenceScheduler(memoryProbe: probe);
        expect(() => scheduler.tier, throwsStateError);
        expect(scheduler.isReady, isFalse);
      },
    );
  });

  group('reserve', () {
    test('refuses outright on a device with no LLM tier', () async {
      final scheduler = await build(tier: ResidencyTier.none);

      final result = await scheduler.reserve(
        ModelSlot.llm,
        const ModelMemoryEstimate.resident(100),
      );

      expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
      // Not even probed: the answer does not depend on free memory.
      expect(
        result.failureOrNull?.message,
        contains('does not have enough memory'),
      );
    });

    test('a deliberate pick clears the tier gate', () async {
      // The user asked to find out. Policy stops deciding for them here —
      // `selectModel` already honoured the pin, and refusing at this layer
      // would mean holding a choice while pretending to accept it.
      probe.availableBytes = 3 * gb;
      final scheduler = await build(tier: ResidencyTier.none);

      final result = await scheduler.reserve(
        ModelSlot.llm,
        const ModelMemoryEstimate.resident(100),
        userRequested: true,
      );

      expect(result.isOk, isTrue);
    });

    test(
      'a deliberate pick still cannot clear a real memory shortfall',
      () async {
        // The boundary this whole flag lives inside. `userRequested` suspends a
        // policy, never the probe: what stands between the app and a jetsam kill
        // is `fits()`, and a killed process loses the recording in progress.
        probe.availableBytes = 200 << 20;
        final scheduler = await build(tier: ResidencyTier.none);

        final result = await scheduler.reserve(
          ModelSlot.llm,
          const ModelMemoryEstimate.resident(1200 << 20),
          userRequested: true,
        );

        expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
        expect(
          result.failureOrNull?.message,
          contains('Not enough free memory'),
          reason: 'the honest reason, not the policy one',
        );
      },
    );

    test('an inherited default does not clear the tier gate', () async {
      // Automatic returns null on this tier, so nothing should be reaching
      // `reserve` without a pin — but if it does, the old refusal stands.
      probe.availableBytes = 3 * gb;
      final scheduler = await build(tier: ResidencyTier.none);

      final result = await scheduler.reserve(
        ModelSlot.llm,
        const ModelMemoryEstimate.resident(100),
      );

      expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
      expect(
        result.failureOrNull?.message,
        contains('does not have enough memory'),
      );
    });

    test(
      'refuses a load that would not fit rather than attempting it',
      () async {
        // Being killed loses the recording in progress. Refusing does not.
        probe.availableBytes = 900 << 20;
        final scheduler = await build(tier: ResidencyTier.coResident);

        final result = await scheduler.reserve(
          ModelSlot.llm,
          const ModelMemoryEstimate.resident(1200 << 20),
        );

        expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
      },
    );

    test('allows a load with headroom to spare', () async {
      probe.availableBytes = 3 * gb;
      final scheduler = await build(tier: ResidencyTier.coResident);

      expect(
        (await scheduler.reserve(
          ModelSlot.llm,
          const ModelMemoryEstimate.resident(1200 << 20),
        )).isOk,
        isTrue,
      );
    });

    test(
      're-probes every time, because another app may have woken up',
      () async {
        final scheduler = await build(tier: ResidencyTier.coResident);
        final before = probe.reads;

        await scheduler.reserve(
          ModelSlot.llm,
          const ModelMemoryEstimate.resident(1),
        );
        await scheduler.reserve(
          ModelSlot.llm,
          const ModelMemoryEstimate.resident(1),
        );

        expect(probe.reads, before + 2);
      },
    );

    test('the sequential tier frees the recognizer before it checks', () async {
      // Order is the whole point, and this is the case that proves it: there is
      // not room for the LLM until the recognizer goes. Checking first would
      // measure memory that is about to be freed, and refuse a load that would
      // in fact have fitted.
      probe.availableBytes = 900 << 20;
      final scheduler = InferenceScheduler(
        memoryProbe: probe,
        tierOverride: ResidencyTier.sequential,
      );
      await scheduler.start(asrDecoding: asrDecoding.stream);
      addTearDown(scheduler.dispose);
      scheduler
        ..registerUnloader(ModelSlot.asr, () async {
          unloaded.add('asr');
          // Freeing SenseVoice really does hand ~250 MB of weights back, plus
          // its scratch buffers.
          probe.availableBytes = 2 * gb;
        })
        ..markResident(ModelSlot.asr, parakeetUltra);

      final result = await scheduler.reserve(
        ModelSlot.llm,
        const ModelMemoryEstimate.resident(1200 << 20),
      );

      expect(unloaded, ['asr']);
      expect(result.isOk, isTrue);
      expect(scheduler.residentSlots, isNot(contains(ModelSlot.asr)));
    });

    test('the co-resident tier keeps the recognizer loaded', () async {
      probe.availableBytes = 4 * gb;
      final scheduler = await build(tier: ResidencyTier.coResident);

      await scheduler.reserve(
        ModelSlot.llm,
        const ModelMemoryEstimate.resident(1200 << 20),
      );

      expect(unloaded, isEmpty);
      expect(scheduler.residentSlots, contains(ModelSlot.asr));
    });
  });

  group('reserving the recogniser', () {
    const parakeet = ModelMemoryEstimate.resident(1500 << 20);

    test('on Android it is held to the phone, not to availMem', () async {
      // The reference S23 reports about 1 GB available at rest with a few
      // apps in the background, and imports Parakeet fine. Holding 1.5 GB of
      // recogniser to that figure would refuse it every time.
      probe
        ..totalBytes = 7 * gb
        ..availableBytes = 1 * gb
        ..reclaimsCachedApps = true;
      final scheduler = await build(tier: ResidencyTier.coResident);

      expect((await scheduler.reserve(ModelSlot.asr, parakeet)).isOk, isTrue);
    });

    test('on Android it is refused once the cached apps are gone', () async {
      probe
        ..totalBytes = 7 * gb
        ..availableBytes = 200 << 20
        ..reclaimsCachedApps = true;
      final scheduler = await build(tier: ResidencyTier.coResident);

      final result = await scheduler.reserve(ModelSlot.asr, parakeet);

      expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
    });

    test('a recogniser larger than the phone can give is refused', () async {
      probe
        ..totalBytes = 7 * gb
        ..availableBytes = 3 * gb
        ..reclaimsCachedApps = true;
      final scheduler = await build(tier: ResidencyTier.coResident);

      final result = await scheduler.reserve(
        ModelSlot.asr,
        const ModelMemoryEstimate.resident(5 * gb),
      );

      expect(result.isOk, isFalse);
    });

    test('an unknown reading does not stop transcription', () async {
      // Recognisers loaded unchecked until now. A memory channel that does
      // not answer must not become a phone that cannot transcribe.
      probe
        ..availableBytes = 0
        ..isKnown = false;
      final scheduler = await build(tier: ResidencyTier.coResident);

      expect((await scheduler.reserve(ModelSlot.asr, parakeet)).isOk, isTrue);
    });

    test('below co-resident the LLM goes first, as ASR does for it', () async {
      probe.availableBytes = 4 * gb;
      final scheduler = await build(tier: ResidencyTier.sequential);
      scheduler.markResident(ModelSlot.llm, gemmaOnGpu);

      await scheduler.reserve(ModelSlot.asr, parakeet);

      expect(unloaded, ['llm']);
      expect(scheduler.residentSlots, isNot(contains(ModelSlot.llm)));
    });

    test('co-resident keeps the LLM when there is room', () async {
      probe.availableBytes = 4 * gb;
      final scheduler = await build(tier: ResidencyTier.coResident);
      scheduler.markResident(ModelSlot.llm, gemmaOnGpu);

      expect((await scheduler.reserve(ModelSlot.asr, parakeet)).isOk, isTrue);
      expect(unloaded, isEmpty);
    });

    test('co-resident frees the LLM and asks again before refusing', () async {
      probe.availableBytes = 1 * gb;
      final scheduler = InferenceScheduler(
        memoryProbe: probe,
        tierOverride: ResidencyTier.coResident,
      );
      await scheduler.start(asrDecoding: asrDecoding.stream);
      addTearDown(scheduler.dispose);
      scheduler
        ..registerUnloader(ModelSlot.llm, () async {
          unloaded.add('llm');
          probe.availableBytes = 3 * gb;
        })
        ..markResident(ModelSlot.llm, gemmaOnGpu);

      final result = await scheduler.reserve(ModelSlot.asr, parakeet);

      expect(unloaded, ['llm']);
      expect(result.isOk, isTrue);
    });

    test('the unload waits for the generation in progress', () async {
      probe.availableBytes = 1 * gb;
      final scheduler = InferenceScheduler(
        memoryProbe: probe,
        tierOverride: ResidencyTier.coResident,
      );
      await scheduler.start(asrDecoding: asrDecoding.stream);
      addTearDown(scheduler.dispose);
      final events = <String>[];
      scheduler
        ..registerUnloader(ModelSlot.llm, () async {
          events.add('unload');
          probe.availableBytes = 3 * gb;
        })
        ..markResident(ModelSlot.llm, gemmaOnGpu);

      final generating = Completer<void>();
      final answer = scheduler.withLlm(() async {
        events.add('generate:start');
        await generating.future;
        events.add('generate:end');
      });
      await Future<void>.delayed(Duration.zero);

      final reserved = scheduler.reserve(ModelSlot.asr, parakeet);
      await Future<void>.delayed(Duration.zero);
      expect(events, ['generate:start']);

      generating.complete();
      await answer;
      expect((await reserved).isOk, isTrue);
      expect(events, ['generate:start', 'generate:end', 'unload']);
    });

    test('Record does not wait: a busy LLM is a refusal, not a stall',
        () async {
      probe.availableBytes = 1 * gb;
      final scheduler = await build(tier: ResidencyTier.coResident);
      scheduler.markResident(ModelSlot.llm, gemmaOnGpu);
      final generating = Completer<void>();
      final answer = scheduler.withLlm(() => generating.future);
      await Future<void>.delayed(Duration.zero);

      final result = await scheduler.reserve(
        ModelSlot.asr,
        parakeet,
        mayWaitForLlm: false,
      );

      expect(result.isOk, isFalse);
      expect(unloaded, isEmpty);
      generating.complete();
      await answer;
    });
  });

  group('freeing the language models for the recogniser', () {
    Future<InferenceScheduler> withBoth({bool resident = true}) async {
      final scheduler = await build(tier: ResidencyTier.coResident);
      scheduler.registerUnloader(
        ModelSlot.embedding,
        () async => unloaded.add('embedding'),
      );
      if (resident) {
        scheduler
          ..markResident(ModelSlot.embedding, searchModelCost)
          ..markResident(ModelSlot.llm, gemmaOnGpu);
      }
      return scheduler;
    }

    test('unloads the search model, then the LLM', () async {
      final scheduler = await withBoth();

      expect(await scheduler.freeForRecogniser(mayWaitForLlm: true), isTrue);

      expect(unloaded, ['embedding', 'llm']);
      expect(scheduler.residentSlots, {ModelSlot.asr});
    });

    test('says so when there was nothing to unload', () async {
      final scheduler = await withBoth(resident: false);

      expect(await scheduler.freeForRecogniser(mayWaitForLlm: true), isFalse);
      expect(unloaded, isEmpty);
    });

    test('works while the caller holds the recogniser, mid-decode', () async {
      // How a replay calls it: under its own claim, with the last busy signal
      // of the chunk perhaps not yet over. The timeout is far longer than the
      // test may take, so finishing proves it did not wait for either.
      final scheduler = await withBoth();
      final release = scheduler.claimRecogniser();
      asrDecoding.add(true);
      await Future<void>.delayed(Duration.zero);
      expect(scheduler.asrBusy, isTrue);

      final freeing = scheduler.freeForRecogniser(mayWaitForLlm: true);
      await Future<void>.delayed(Duration.zero);
      expect(unloaded, isEmpty);
      asrDecoding.add(false);

      expect(await freeing.timeout(const Duration(seconds: 2)), isTrue);
      expect(unloaded, ['embedding', 'llm']);
      expect(scheduler.recognising, isTrue);
      release();
    });

    test('an LLM job queued ahead is refused, not waited for forever',
        () async {
      // The one way this could deadlock: a job in the queue waiting for the
      // claim to end, while the claim holder waits for the queue.
      final scheduler = await withBoth();
      final release = scheduler.claimRecogniser();
      final job = scheduler.withLlm(
        () => scheduler.reserve(
          ModelSlot.llm,
          const ModelMemoryEstimate.resident(1 << 20),
          loaded: true,
        ),
      );

      final freed = await scheduler
          .freeForRecogniser(mayWaitForLlm: true)
          .timeout(const Duration(seconds: 2));

      expect(freed, isTrue);
      expect((await job).failureOrNull?.kind, FailureKind.outOfMemory);
      release();
    });

    test('without waiting, leaves the models of a running job alone', () async {
      final scheduler = await withBoth();
      final generating = Completer<void>();
      final answer = scheduler.withLlm(() => generating.future);
      await Future<void>.delayed(Duration.zero);

      expect(await scheduler.freeForRecogniser(mayWaitForLlm: false), isFalse);
      expect(unloaded, isEmpty);

      generating.complete();
      await answer;
    });
  });

  group('one model at a time', () {
    const llm = ModelMemoryEstimate(
      residentBytes: 480 << 20,
      mappedBytes: 3 * gb,
    );

    /// A scheduler that asks a fake engine what it holds, the way the app's
    /// does, instead of being told with [InferenceScheduler.markResident].
    Future<(InferenceScheduler, void Function(bool))> tracked({
      required ResidencyTier tier,
    }) async {
      var loaded = true;
      final scheduler = InferenceScheduler(
        memoryProbe: probe,
        tierOverride: tier,
      );
      await scheduler.start(asrDecoding: asrDecoding.stream);
      addTearDown(scheduler.dispose);
      scheduler
        ..registerUnloader(ModelSlot.asr, () async {
          unloaded.add('asr');
          loaded = false;
          probe.availableBytes += 1500 << 20;
        })
        ..registerUnloader(ModelSlot.llm, () async => unloaded.add('llm'))
        ..trackRecogniser(() => loaded ? parakeetUltra : null);
      return (scheduler, (bool value) => loaded = value);
    }

    test('the recogniser reads as resident without being marked', () async {
      // The bug: nothing ever marked the slot, so the step that frees it for
      // the LLM did nothing on every tier.
      final (scheduler, _) = await tracked(tier: ResidencyTier.sequential);

      expect(scheduler.residentSlots, contains(ModelSlot.asr));
      await scheduler.reserve(ModelSlot.llm, llm);
      expect(unloaded, ['asr']);
      expect(scheduler.residentSlots, isNot(contains(ModelSlot.asr)));
    });

    test('co-resident frees an idle recogniser before refusing the LLM',
        () async {
      // The S23 case: Qwen3-ASR still loaded from the recording that just
      // ended, and too little left beside it for the summary model.
      probe
        ..totalBytes = 7242452 * 1024
        ..availableBytes = 400 << 20
        ..reclaimsCachedApps = true;
      final (scheduler, _) = await tracked(tier: ResidencyTier.coResident);

      final result = await scheduler.reserve(ModelSlot.llm, llm);

      expect(unloaded, ['asr']);
      expect(result.isOk, isTrue);
    });

    test('co-resident keeps an idle recogniser while both fit', () async {
      probe.availableBytes = 6 * gb;
      final (scheduler, _) = await tracked(tier: ResidencyTier.coResident);

      expect((await scheduler.reserve(ModelSlot.llm, llm)).isOk, isTrue);
      expect(unloaded, isEmpty);
    });

    test('no LLM work starts while the recogniser is claimed, on any tier',
        () async {
      probe.availableBytes = 6 * gb;
      final (scheduler, _) = await tracked(tier: ResidencyTier.coResident);
      final release = scheduler.claimRecogniser();
      final readsBefore = probe.reads;

      final result = await scheduler.reserve(
        ModelSlot.llm,
        llm,
        loaded: true,
      );

      // Refused although it fits and is even loaded: the cores are the
      // recording's. `outOfMemory` keeps a refused summary owed without
      // spending an attempt.
      expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
      expect(probe.reads, readsBefore);
      expect(unloaded, isEmpty);

      release();
      expect(scheduler.recognising, isFalse);
      expect((await scheduler.reserve(ModelSlot.llm, llm)).isOk, isTrue);
    });

    test('claims count, and releasing one twice releases it once', () async {
      final (scheduler, _) = await tracked(tier: ResidencyTier.coResident);
      final recording = scheduler.claimRecogniser();
      final replay = scheduler.claimRecogniser();

      recording();
      recording();
      expect(scheduler.recognising, isTrue);

      replay();
      expect(scheduler.recognising, isFalse);
    });

    test('a model already loaded is not probed for again', () async {
      // A long summary reserves before every part; its own model counted as
      // used was enough to refuse the next one.
      probe.availableBytes = 100 << 20;
      final (scheduler, _) = await tracked(tier: ResidencyTier.coResident);
      final readsBefore = probe.reads;

      final result = await scheduler.reserve(ModelSlot.llm, llm, loaded: true);

      expect(result.isOk, isTrue);
      expect(probe.reads, readsBefore);
      expect(unloaded, isEmpty);
    });
  });

  group('two models on an 8 GB phone', () {
    /// What is loaded now, in the order it was loaded and unloaded.
    late List<String> events;

    /// The recogniser the fake engine holds, or null.
    late ModelMemoryEstimate? recogniser;

    /// A Galaxy S23 with a few apps in the background, wired as the app wires
    /// it: the engine is asked, everything else is marked.
    Future<InferenceScheduler> phone({
      int totalBytes = s23TotalBytes,
      bool android = true,
      ResidencyTier? tier,
    }) async {
      probe
        ..totalBytes = totalBytes
        ..availableBytes = 1 * gb
        ..reclaimsCachedApps = android;
      events = [];
      recogniser = null;
      final scheduler = InferenceScheduler(
        memoryProbe: probe,
        tierOverride: tier,
      );
      await scheduler.start(asrDecoding: asrDecoding.stream);
      addTearDown(scheduler.dispose);
      scheduler
        ..trackRecogniser(() => recogniser)
        ..registerUnloader(ModelSlot.asr, () async {
          events.add('asr out');
          recogniser = null;
        })
        ..registerUnloader(ModelSlot.llm, () async => events.add('llm out'))
        ..registerUnloader(
          ModelSlot.embedding,
          () async => events.add('embedding out'),
        );
      return scheduler;
    }

    /// Reserves, and loads when there is room.
    Future<bool> load(
      InferenceScheduler scheduler,
      ModelSlot slot,
      ModelMemoryEstimate cost, {
      bool mayWaitForLlm = true,
    }) async {
      final room = await scheduler.reserve(
        slot,
        cost,
        mayWaitForLlm: mayWaitForLlm,
      );
      if (!room.isOk) return false;
      events.add('${slot.name} in');
      if (slot == ModelSlot.asr) {
        recogniser = cost;
      } else {
        scheduler.markResident(slot, cost);
      }
      return true;
    }

    test('the default pair is under the share only by a hair', () {
      // Why the floor is part of the rule. When a measured cost for Parakeet
      // moves this, decision M41 has to be read again.
      final sum = gemmaOnGpu.totalBytes + parakeetUltra.totalBytes;
      const share = s23TotalBytes * MemoryReading.modelShareOfTotal;

      expect(sum >> 20, 4198);
      expect(share.round() >> 20, 4243);
    });

    test('the LLM unloads the idle recogniser, then loads', () async {
      final scheduler = await phone();
      expect(scheduler.tier, ResidencyTier.coResident);
      await load(scheduler, ModelSlot.asr, parakeetUltra);

      expect(await load(scheduler, ModelSlot.llm, gemmaOnGpu), isTrue);

      expect(events, ['asr in', 'asr out', 'llm in']);
      expect(scheduler.residentSlots, {ModelSlot.llm});
    });

    test('the recogniser unloads the LLM, then loads', () async {
      final scheduler = await phone();
      await load(scheduler, ModelSlot.llm, gemmaOnGpu);

      expect(await load(scheduler, ModelSlot.asr, parakeetUltra), isTrue);

      expect(events, ['llm in', 'llm out', 'asr in']);
      expect(scheduler.residentSlots, {ModelSlot.asr});
    });

    test('a replay waits for the generation in progress to unload it',
        () async {
      final scheduler = await phone();
      await load(scheduler, ModelSlot.llm, gemmaOnGpu);
      final generating = Completer<void>();
      final summary = scheduler.withLlm(() => generating.future);
      await pumpEventQueue();

      final replay = load(scheduler, ModelSlot.asr, parakeetUltra);
      await pumpEventQueue();
      expect(events, ['llm in']);

      generating.complete();
      await summary;
      expect(await replay, isTrue);
      expect(events, ['llm in', 'llm out', 'asr in']);
    });

    test('Gemma and SenseVoice both stay, whichever came first', () async {
      final senseVoice = asrCostOf(senseVoiceSmallInt8);
      for (final llmFirst in [true, false]) {
        final scheduler = await phone();
        final loads = [
          (ModelSlot.llm, gemmaOnGpu),
          (ModelSlot.asr, senseVoice),
        ];
        for (final (slot, cost) in llmFirst ? loads : loads.reversed) {
          expect(await load(scheduler, slot, cost), isTrue);
        }

        expect(scheduler.residentSlots, {ModelSlot.asr, ModelSlot.llm});
        expect(events, hasLength(2), reason: 'nothing was unloaded');
      }
    });

    test('a 12 GB phone keeps its heaviest three', () async {
      // 10.8 GB is the least a phone sold with 12 may report and be offered
      // E4B at all.
      final scheduler = await phone(totalBytes: gemma4E4b.minRamBytes ?? 0);
      final qwen = asrCostOf(qwen3Asr06bInt8, speaker: titaNetSmall);

      expect(await load(scheduler, ModelSlot.asr, qwen), isTrue);
      expect(
        await load(scheduler, ModelSlot.llm, llmCostOf(gemma4E4b)),
        isTrue,
      );
      expect(
        await load(scheduler, ModelSlot.embedding, searchModelCost),
        isTrue,
      );

      expect(scheduler.residentSlots, ModelSlot.values.toSet());
      expect(events, ['asr in', 'llm in', 'embedding in']);
    });

    test('a model is not counted beside itself', () async {
      // Gemma twice, or Parakeet twice, would be far over the share.
      final scheduler = await phone();
      await load(scheduler, ModelSlot.llm, gemmaOnGpu);
      await load(scheduler, ModelSlot.embedding, searchModelCost);
      expect(await load(scheduler, ModelSlot.llm, gemmaOnGpu), isTrue);
      expect(events, ['llm in', 'embedding in', 'llm in']);

      final other = await phone();
      await load(other, ModelSlot.asr, parakeetUltra);
      await load(other, ModelSlot.embedding, searchModelCost);
      expect(await load(other, ModelSlot.asr, parakeetUltra), isTrue);
      expect(events, isNot(contains('asr out')));
    });

    test('separating speakers does not change what the recogniser costs',
        () async {
      // It reserves the same slot for models of its own, a fraction of the
      // size, and the recogniser is still loaded when it is done.
      final scheduler = await phone();
      await load(scheduler, ModelSlot.asr, parakeetUltra);
      await scheduler.reserve(
        ModelSlot.asr,
        const ModelMemoryEstimate.resident(100 << 20),
      );

      await load(scheduler, ModelSlot.llm, gemmaOnGpu);

      expect(events, ['asr in', 'asr out', 'llm in']);
    });

    test('Record unloads an idle LLM and is live', () async {
      final scheduler = await phone();
      await load(scheduler, ModelSlot.llm, gemmaOnGpu);
      scheduler.claimRecogniser();

      final live = await load(
        scheduler,
        ModelSlot.asr,
        parakeetUltra,
        mayWaitForLlm: false,
      );

      expect(live, isTrue);
      expect(events, ['llm in', 'llm out', 'asr in']);
    });

    group('Record while the LLM is generating', () {
      Future<bool> record(
        InferenceScheduler scheduler,
        ModelMemoryEstimate cost,
      ) async {
        await load(scheduler, ModelSlot.llm, gemmaOnGpu);
        final generating = Completer<void>();
        final summary = scheduler.withLlm(() => generating.future);
        await pumpEventQueue();
        scheduler.claimRecogniser();
        final live = await load(
          scheduler,
          ModelSlot.asr,
          cost,
          mayWaitForLlm: false,
        ).timeout(const Duration(seconds: 2));
        generating.complete();
        await summary;
        return live;
      }

      test('is told there is no room, at once', () async {
        // Which `CaptureSession` turns into "record now, transcribe after".
        final scheduler = await phone();

        expect(await record(scheduler, parakeetUltra), isFalse);
        expect(events, ['llm in'], reason: 'the generation keeps its model');
      });

      test('is live beside it when the two fit', () async {
        final scheduler = await phone();

        expect(
          await record(scheduler, asrCostOf(senseVoiceSmallInt8)),
          isTrue,
        );
      });

      test('is live on the sequential tier, as before', () async {
        final scheduler = await phone(tier: ResidencyTier.sequential);

        expect(await record(scheduler, parakeetUltra), isTrue);
      });
    });

    test('on iOS the live reading decides alone, as before', () async {
      for (final llmFirst in [true, false]) {
        final scheduler = await phone(android: false);
        // What is left beside whichever is loaded, for this process.
        probe.availableBytes = 4 * gb;
        final loads = [
          (ModelSlot.llm, gemmaOnGpu),
          (ModelSlot.asr, parakeetUltra),
        ];
        for (final (slot, cost) in llmFirst ? loads : loads.reversed) {
          expect(await load(scheduler, slot, cost), isTrue);
        }

        expect(scheduler.residentSlots, {ModelSlot.asr, ModelSlot.llm});
        expect(events, hasLength(2));
      }
    });

    group('with the search model', () {
      // The one pair of the catalog that fits by itself on the S23 and not
      // with the search model as well.
      final whisper = asrCostOf(whisperSmallInt8, speaker: titaNetSmall);

      test('three that do not fit cost the idle recogniser its place',
          () async {
        final scheduler = await phone();
        await load(scheduler, ModelSlot.asr, whisper);
        await load(scheduler, ModelSlot.llm, gemmaOnGpu);
        expect(events, ['asr in', 'llm in']);

        expect(
          await load(scheduler, ModelSlot.embedding, searchModelCost),
          isTrue,
        );

        expect(events, ['asr in', 'llm in', 'asr out', 'embedding in']);
      });

      test('a recogniser in use is left alone, and search still loads',
          () async {
        final scheduler = await phone();
        await load(scheduler, ModelSlot.asr, whisper);
        await load(scheduler, ModelSlot.llm, gemmaOnGpu);
        scheduler.claimRecogniser();

        expect(
          await load(scheduler, ModelSlot.embedding, searchModelCost),
          isTrue,
        );

        expect(events, isNot(contains('asr out')));
      });

      test('an LLM loaded last counts it too', () async {
        final scheduler = await phone();
        await load(scheduler, ModelSlot.asr, whisper);
        await load(scheduler, ModelSlot.embedding, searchModelCost);

        expect(await load(scheduler, ModelSlot.llm, gemmaOnGpu), isTrue);

        expect(events, ['asr in', 'embedding in', 'asr out', 'llm in']);
        expect(scheduler.residentSlots, {ModelSlot.llm, ModelSlot.embedding});
      });
    });
  });

  group('unload', () {
    test('is a no-op when the slot holds nothing', () async {
      final scheduler = await build(residentAsr: false);

      await scheduler.unload(ModelSlot.asr);

      expect(unloaded, isEmpty);
    });

    test('frees a resident slot exactly once', () async {
      final scheduler = await build();

      await scheduler.unload(ModelSlot.asr);
      await scheduler.unload(ModelSlot.asr);

      expect(unloaded, ['asr']);
    });
  });

  group('withLlm', () {
    test('runs immediately when the recognizer is idle', () async {
      final scheduler = await build(tier: ResidencyTier.coResident);

      expect(await scheduler.withLlm(() async => 'done'), 'done');
    });

    test('serializes concurrent work', () async {
      // Two generations at once compete for the same cores and memory.
      final scheduler = await build(tier: ResidencyTier.coResident);
      final order = <String>[];

      final first = scheduler.withLlm(() async {
        order.add('first-start');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        order.add('first-end');
      });
      final second = scheduler.withLlm(() async {
        order.add('second-start');
      });

      await Future.wait([first, second]);

      expect(order, ['first-start', 'first-end', 'second-start']);
    });

    test('waits for a decode window to close before starting', () async {
      final scheduler = await build(tier: ResidencyTier.coResident);
      asrDecoding.add(true);
      await pumpEventQueue();
      expect(scheduler.asrBusy, isTrue);

      var started = false;
      final work = scheduler.withLlm(() async {
        started = true;
        return 1;
      });

      await pumpEventQueue();
      expect(started, isFalse, reason: 'must not start into a live decode');

      asrDecoding.add(false);
      expect(await work, 1);
      expect(started, isTrue);
    });

    test('does not preempt work already under way', () async {
      // A generation two seconds in is not worth discarding for a decode burst
      // that lasts forty milliseconds.
      final scheduler = await build(tier: ResidencyTier.coResident);

      final work = scheduler.withLlm(() async {
        asrDecoding.add(true);
        await pumpEventQueue();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return 'finished';
      });

      expect(await work, 'finished');
    });

    test(
      'a recognizer that never goes quiet degrades to slower, not never',
      () async {
        final scheduler = await build(
          tier: ResidencyTier.coResident,
          idleTimeout: const Duration(milliseconds: 40),
        );
        asrDecoding.add(true);
        await pumpEventQueue();

        expect(await scheduler.withLlm(() async => 'ran anyway'), 'ran anyway');
      },
    );

    test('a failure propagates without wedging the queue', () async {
      final scheduler = await build(tier: ResidencyTier.coResident);

      await expectLater(
        scheduler.withLlm(() async => throw StateError('decode failed')),
        throwsStateError,
      );

      expect(await scheduler.withLlm(() async => 'still works'), 'still works');
    });
  });

  group('streamWithLlm', () {
    test('holds the queue until the stream is done', () async {
      final scheduler = await build(residentAsr: false);
      final order = <String>[];
      final release = StreamController<String>();

      final streamed = scheduler
          .streamWithLlm(() => release.stream)
          .listen(order.add);
      final after = scheduler.withLlm(() async => order.add('next job'));

      release.add('token');
      await pumpEventQueue();
      expect(order, ['token'], reason: 'the next job ran mid-stream');

      await release.close();
      await after;
      await streamed.cancel();
      expect(order, ['token', 'next job']);
    });

    test('a cancelled stream releases the queue', () async {
      // What Stop does. Without this, an abandoned answer holds the model
      // until its token cap and every cleanup behind it waits.
      final scheduler = await build(residentAsr: false);
      final endless = StreamController<int>();
      addTearDown(endless.close);

      final subscription = scheduler
          .streamWithLlm(() => endless.stream)
          .listen((_) {});
      await pumpEventQueue();
      await subscription.cancel();

      expect(await scheduler.withLlm(() async => 'ran'), 'ran');
    });

    test('a stream cancelled while queued never starts', () async {
      final scheduler = await build(residentAsr: false);
      final blocker = Completer<void>();
      final first = scheduler.withLlm(() => blocker.future);

      var started = false;
      final queued = scheduler.streamWithLlm(() {
        started = true;
        return const Stream<int>.empty();
      }).listen((_) {});
      await queued.cancel();

      blocker.complete();
      await first;
      await pumpEventQueue();
      expect(started, isFalse);
    });

    test('an error in the body reaches the listener', () async {
      final scheduler = await build(residentAsr: false);

      await expectLater(
        scheduler.streamWithLlm<int>(
          () => Stream.error(StateError('model failed')),
        ),
        emitsError(isA<StateError>()),
      );
      expect(await scheduler.withLlm(() async => 'ran'), 'ran');
    });
  });

  test('dispose releases anyone waiting on an idle window', () async {
    final scheduler = InferenceScheduler(
      memoryProbe: probe,
      tierOverride: ResidencyTier.coResident,
    );
    await scheduler.start(asrDecoding: asrDecoding.stream);
    asrDecoding.add(true);
    await pumpEventQueue();

    final work = scheduler.withLlm(() async => 'released');
    await pumpEventQueue();
    await scheduler.dispose();

    expect(await work, 'released');
  });

  group('the search model', () {
    const searchModel = ModelMemoryEstimate(
      residentBytes: 128 << 20,
      mappedBytes: 334 << 20,
    );

    Future<InferenceScheduler> withSearch({ResidencyTier? tier}) async {
      final scheduler = await build(tier: tier);
      scheduler.registerUnloader(
        ModelSlot.embedding,
        () async => unloaded.add('embedding'),
      );
      return scheduler;
    }

    test('loads beside a resident LLM when the probe says it fits', () async {
      final scheduler = await withSearch(tier: ResidencyTier.sequential);
      scheduler.markResident(ModelSlot.llm, gemmaOnGpu);

      final result = await scheduler.reserve(ModelSlot.embedding, searchModel);

      expect(result.isOk, isTrue);
      expect(unloaded, isEmpty);
    });

    test('is refused rather than evict the answer model', () async {
      // A 1.3 GB reload for a few-hundred-megabyte helper is the wrong trade:
      // Ask still answers by keyword without it.
      final scheduler = await withSearch(tier: ResidencyTier.sequential);
      scheduler.markResident(ModelSlot.llm, gemmaOnGpu);
      probe.availableBytes = 100 << 20;

      final result = await scheduler.reserve(ModelSlot.embedding, searchModel);

      expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
      expect(unloaded, isEmpty);
    });

    test('goes first when the recogniser needs room, on every tier', () async {
      for (final tier in ResidencyTier.values) {
        unloaded.clear();
        final scheduler = await withSearch(tier: tier);
        scheduler.markResident(ModelSlot.embedding, searchModelCost);

        await scheduler.reserve(
          ModelSlot.asr,
          const ModelMemoryEstimate.resident(1 << 30),
        );

        expect(unloaded, contains('embedding'), reason: tier.name);
        expect(scheduler.residentSlots, isNot(contains(ModelSlot.embedding)));
      }
    });

    test('is released after going idle, and each use restarts the clock',
        () async {
      final scheduler = await withSearch();
      const idle = Duration(milliseconds: 80);
      scheduler
        ..markResident(ModelSlot.embedding, searchModelCost)
        ..releaseWhenIdle(ModelSlot.embedding, idle);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      // Used again: the clock starts over.
      scheduler.releaseWhenIdle(ModelSlot.embedding, idle);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(unloaded, isEmpty);

      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(unloaded, ['embedding']);
    });
  });
}
