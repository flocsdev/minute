/// The local language model's device gates, as runnable measurements.
///
/// **1. Cleanup.** Loads this phone's default model and cleans a few segments
/// in one session, the way the app does, printing each turn's timing. The
/// timing of the second and later turns shows what keeping the session saves.
///
/// **2. Memory.** Load the recognizer, then the LLM, then exercise both. No
/// jetsam, and `InferenceScheduler` observably frees the ASR slot on a device
/// that cannot hold both. Asserted from the scheduler's own state rather than
/// by feel.
///
/// ```sh
/// flutter drive --driver=test_driver/integration_test.dart \
///   --target=integration_test/llm_device_test.dart --profile -d <device>
/// ```
///
/// **Profile or release, on a physical device.** The iOS simulator is CPU-only
/// with a 256 MB Metal cap and a debug build runs the JIT; both will report a
/// throughput that is not true. Needs network on first run: the model is
/// 0.7 to 2.7 GB and is never bundled.
// The measured numbers are the deliverable, and they have to survive a release
// build where the logger is not visible.
// ignore_for_file: avoid_print
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/llm/local/litert_engine_host.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_downloader.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/capture/asr/sherpa_asr_isolate.dart';
import 'package:minute/features/cleanup/cleanup_prompt.dart';
import 'package:minute/features/library/recording.dart';

import 'support/device_models.dart';

/// Raw transcript segments, in the shape SenseVoice actually produces:
/// upper case, no punctuation, fillers intact.
const List<String> _segments = [
  'SO UM LIKE THE AUDIT CLOSES ON THE TWENTY THIRD AND WE CANT SHIP BEFORE THAT',
  'YEAH I MEAN DEVRIM IS CONFIRMING WITH THE VENDOR TODAY YOU KNOW',
  'BASICALLY IF IT SLIPS AGAIN WE PUSH THE WHOLE MIGRATION TO Q FOUR',
  'MAYA CAN YOU BRIEF THE TEAM ON THURSDAY SORT OF BEFORE STANDUP',
  'RIGHT AND ILL UPDATE THE RUNBOOK UH BY END OF WEEK',
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final runtime = LocalLlmRuntime(
    loader: LiteRtLoader(beforeInitialize: deviceModels.start).load,
  );
  late LlmModelConfig config;
  late LlmEngineHost host;
  late InferenceScheduler scheduler;

  setUpAll(() async {
    const probe = PlatformMemoryProbe();
    final reading = await probe.read();
    print('MEMORY  $reading');

    if (reading.tier == ResidencyTier.none) {
      print('SKIP    this device is below the local-LLM floor, by design');
      return;
    }

    scheduler = InferenceScheduler(memoryProbe: probe);
    await scheduler.start();

    final spec = defaultLlmFor(reading.totalBytes)!;
    print('MODEL   ${spec.id} (${spec.totalBytes >> 20} MB)');

    final ready = await deviceModels.ensureAll([
      spec,
    ], onProgress: (d) => print('DOWNLOAD ${d.progress.byteSummary}'));
    expect(ready.isOk, isTrue, reason: '${ready.failureOrNull?.message}');

    final file = await ModelDownloader.fileFor(spec, spec.primary);
    config = LlmModelConfig.forSpec(
      spec,
      modelPath: file.path,
      tier: reading.tier,
    );

    final loadStarted = DateTime.now();
    final loaded = await runtime.load(config);
    expect(loaded.isOk, isTrue, reason: '${loaded.failureOrNull?.message}');
    host = loaded.valueOrNull!;
    scheduler
      ..registerUnloader(ModelSlot.llm, runtime.unload)
      ..markResident(ModelSlot.llm, config.memoryEstimate());

    print(
      'LOAD    ${DateTime.now().difference(loadStarted).inMilliseconds} ms, '
      'on ${host.activeBackend.name}',
    );
  });

  tearDownAll(() async {
    await runtime.unload();
    await scheduler.dispose();
  });

  testWidgets('device gate: cleanup in one session', (tester) async {
    final session = await host.createSession(
      system: cleanupInstructions(const [
        Correction(wrong: 'dev rim', right: 'Devrim'),
        Correction(wrong: 'open telemetry', right: 'OpenTelemetry'),
      ]),
    );
    addTearDown(session.dispose);

    for (final segment in _segments) {
      final text = await session.complete(segment, maxTokens: 256).join();
      print('CLEANED ${session.lastTiming}  →  ${_oneLine(text)}');
      expect(text.trim(), isNotEmpty);
    }
  }, timeout: const Timeout(Duration(minutes: 30)));

  testWidgets('device gate: ASR and the LLM in sequence, no jetsam',
      (tester) async {
    // The recogniser first, as after a recording.
    await scheduler.unload(ModelSlot.llm);
    final asr = SherpaAsrIsolate();
    addTearDown(asr.dispose);

    final vadFile = await ModelDownloader.fileFor(sileroVad, sileroVad.primary);
    const asrSpec = senseVoiceSmallInt8;
    final modelFile = await ModelDownloader.fileFor(
      asrSpec,
      asrSpec.assetNamed('model.int8.onnx'),
    );
    final tokensFile = await ModelDownloader.fileFor(
      asrSpec,
      asrSpec.assetNamed('tokens.txt'),
    );

    await deviceModels.ensureAll(const [sileroVad, asrSpec]);
    await asr.load(
      AsrModelPaths.senseVoice(
        modelId: asrSpec.id,
        modelPath: modelFile.path,
        tokensPath: tokensFile.path,
        vadModelPath: vadFile.path,
      ),
    );
    scheduler
      ..registerUnloader(ModelSlot.asr, asr.dispose)
      ..markResident(
        ModelSlot.asr,
        ModelMemoryEstimate.resident(asrSpec.asrFootprintEstimateBytes),
      );

    final before = await scheduler.availableMemoryBytes();
    print('ASR RESIDENT   ${before >> 20} MB available');
    print('SLOTS          ${scheduler.residentSlots.map((s) => s.name)}');

    // Ask for room the way cleanup does. On the sequential tier this must free
    // the recognizer first; on the co-resident tier it must not.
    final room = await scheduler.reserve(
      ModelSlot.llm,
      config.memoryEstimate(),
    );
    print('RESERVE        ${room.isOk ? 'ok' : room.failureOrNull!.message}');
    print('SLOTS AFTER    ${scheduler.residentSlots.map((s) => s.name)}');

    switch (scheduler.tier) {
      case ResidencyTier.coResident:
        expect(scheduler.residentSlots, contains(ModelSlot.asr),
            reason: 'an 8 GB device keeps the recognizer loaded');
      case ResidencyTier.sequential:
        expect(scheduler.residentSlots, isNot(contains(ModelSlot.asr)),
            reason: 'a 6 GB device must free the recognizer before the LLM');
      case ResidencyTier.none:
        expect(room.isOk, isFalse);
    }

    // Then actually generate, which is where a device that lied about its
    // headroom gets killed.
    if (!room.isOk) return;
    final loaded = await runtime.load(config);
    expect(loaded.isOk, isTrue, reason: '${loaded.failureOrNull?.message}');
    scheduler.markResident(ModelSlot.llm, config.memoryEstimate());
    host = loaded.valueOrNull!;
    final session = await host.createSession(
      system: cleanupInstructions(const []),
    );
    for (final segment in _segments) {
      await session.complete(segment, maxTokens: 256).join();
    }
    await session.dispose();

    final after = await scheduler.availableMemoryBytes();
    print('AFTER GENERATE ${after >> 20} MB available');
    print('SURVIVED       no jetsam');
  }, timeout: const Timeout(Duration(minutes: 30)));
}

String _oneLine(String text) {
  final flat = text.replaceAll('\n', ' ').trim();
  return flat.length <= 70 ? flat : '${flat.substring(0, 70)}…';
}
