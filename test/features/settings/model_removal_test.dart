import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/llm/local/embedding_runtime.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_transfers.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import '../../support/fakes.dart';
import '../../support/llm_fakes.dart';

/// Deleting a model through the real settings controller, registry, runtimes
/// and scheduler, over fake engines.
///
/// The bug this pins: on the S23, deleting the loaded Gemma 4 E2B removed its
/// file and left 2 GB of graphics memory held.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory support;
  late AppDatabase db;
  late FakeAsrEngine asr;
  late InferenceScheduler scheduler;
  late LocalLlmRuntime llm;
  late EmbeddingRuntime embedder;
  late SettingsController controller;

  /// What happened, in order. An engine that goes notes whether its model's
  /// file was still there.
  late List<String> events;

  File fileOf(ModelSpec spec) =>
      File(p.join(support.path, 'models', spec.id, spec.primary.fileName));

  void noteUnload(String modelId, String path) => events.add(
    'unloaded $modelId, file ${File(path).existsSync() ? 'present' : 'gone'}',
  );

  setUp(() async {
    support = await Directory.systemTemp.createTemp('minute_removal');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => support.path,
        );
    db = AppDatabase.memory();
    asr = FakeAsrEngine();
    events = [];

    for (final spec in [
      gemma4E2b,
      lfm25_1_2b,
      embeddingGemma300mQ8,
      senseVoiceSmallInt8,
      whisperBaseInt8,
    ]) {
      fileOf(spec)
        ..createSync(recursive: true)
        ..writeAsBytesSync([0]);
    }

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        memoryProbeProvider.overrideWithValue(FakeMemoryProbe()),
        modelTransfersProvider.overrideWith((ref) {
          final transfers = ModelTransfers(
            engine: FakeTransferEngine(),
            registry: ref.watch(modelRegistryProvider),
            sweepLegacyPartials: () async {},
          );
          ref.onDispose(transfers.dispose);
          return transfers;
        }),
        asrEngineProvider.overrideWithValue(asr),
        localLlmRuntimeProvider.overrideWith((ref) {
          final runtime = LocalLlmRuntime(
            loader: (config) async =>
                _LlmHost(() => noteUnload(config.modelId, config.modelPath)),
          );
          ref
              .watch(inferenceSchedulerProvider)
              .registerUnloader(ModelSlot.llm, runtime.unload);
          return runtime;
        }),
        embeddingRuntimeProvider.overrideWith((ref) {
          final runtime = EmbeddingRuntime(
            cpuSupported: () => true,
            loader: (config) async => _EmbedderHost(
              () => noteUnload(config.modelId, config.modelPath),
            ),
          );
          ref
              .watch(inferenceSchedulerProvider)
              .registerUnloader(ModelSlot.embedding, runtime.unload);
          return runtime;
        }),
      ],
    );
    addTearDown(container.dispose);

    scheduler = await container.read(inferenceReadyProvider.future);
    llm = container.read(localLlmRuntimeProvider);
    embedder = container.read(embeddingRuntimeProvider);
    await container.read(settingsControllerProvider.future);
    controller = container.read(settingsControllerProvider.notifier);
  });

  tearDown(() async {
    await db.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await support.delete(recursive: true);
  });

  LlmModelConfig configOf(ModelSpec spec) => LlmModelConfig.forSpec(
    spec,
    modelPath: fileOf(spec).path,
    tier: ResidencyTier.coResident,
  );

  Future<void> loadLlm(ModelSpec spec) async {
    expect((await llm.load(configOf(spec))).isOk, isTrue);
    scheduler.markResident(ModelSlot.llm, configOf(spec).memoryEstimate());
  }

  Future<void> loadEmbedder() async {
    final loaded = await embedder.load(
      EmbedderConfig(
        modelId: embeddingGemma300mQ8.id,
        modelPath: fileOf(embeddingGemma300mQ8).path,
      ),
    );
    expect(loaded.isOk, isTrue);
    scheduler.markResident(
      ModelSlot.embedding,
      const ModelMemoryEstimate.resident(480 << 20),
    );
  }

  Future<void> loadRecogniser(ModelSpec spec, {String? language}) => asr.load(
    AsrModelPaths(
      modelId: spec.id,
      architecture: spec.architecture!,
      assetPaths: const {},
      vadModelPath: '',
      forcedLanguage: language,
    ),
  );

  test('the loaded language model is unloaded before its file goes', () async {
    await loadLlm(gemma4E2b);

    await controller.remove(gemma4E2b);

    expect(events, ['unloaded ${gemma4E2b.id}, file present']);
    expect(llm.isLoaded, isFalse);
    expect(scheduler.residentSlots, isNot(contains(ModelSlot.llm)));
    expect(fileOf(gemma4E2b).existsSync(), isFalse);
  });

  test('the loaded search model is unloaded before its file goes', () async {
    await loadLlm(gemma4E2b);
    await loadEmbedder();

    await controller.remove(embeddingGemma300mQ8);

    expect(events, ['unloaded ${embeddingGemma300mQ8.id}, file present']);
    expect(embedder.isLoaded, isFalse);
    expect(llm.isLoaded, isTrue);
    expect(fileOf(embeddingGemma300mQ8).existsSync(), isFalse);
  });

  test('deleting a model that is not loaded unloads nothing, and does not '
      'wait for the one that is working', () async {
    await loadLlm(gemma4E2b);
    await loadEmbedder();
    await loadRecogniser(senseVoiceSmallInt8);
    final generating = Completer<void>();
    final answer = scheduler.withLlm(() => generating.future);

    await controller.remove(lfm25_1_2b);
    await controller.remove(whisperBaseInt8);

    expect(events, isEmpty);
    expect(asr.unloadCalls, 0);
    expect(llm.loadedModelId, gemma4E2b.id);
    expect(fileOf(lfm25_1_2b).existsSync(), isFalse);
    expect(fileOf(whisperBaseInt8).existsSync(), isFalse);
    generating.complete();
    await answer;
  });

  test('the unload waits for the running job, and the job queued behind it '
      'cannot load the model again', () async {
    await loadLlm(gemma4E2b);
    final generating = Completer<void>();
    final answer = scheduler.withLlm(() async {
      await generating.future;
      events.add('answered');
    });

    final removing = controller.remove(gemma4E2b);
    // Long enough for everything but the queue to have run.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(events, isEmpty);
    expect(fileOf(gemma4E2b).existsSync(), isTrue);

    // A summary's next part: it reloads whatever it finds unloaded.
    final next = scheduler.withLlm(() => llm.load(configOf(gemma4E2b)));
    generating.complete();
    await answer;
    await removing;

    expect(events, ['answered', 'unloaded ${gemma4E2b.id}, file present']);
    expect((await next).isOk, isFalse);
    expect(llm.isLoaded, isFalse);
  });

  group('the recogniser', () {
    test('is unloaded when its model is deleted, whatever language it was '
        'loaded for', () async {
      await loadRecogniser(whisperBaseInt8, language: 'de');

      await controller.remove(whisperBaseInt8);

      expect(asr.unloadCalls, 1);
      expect(fileOf(whisperBaseInt8).existsSync(), isFalse);
    });

    test('is left alone while a recording or a replay has it', () async {
      await loadRecogniser(senseVoiceSmallInt8);
      final release = scheduler.claimRecogniser();
      addTearDown(release);

      await controller.remove(senseVoiceSmallInt8);

      expect(asr.unloadCalls, 0);
      expect(fileOf(senseVoiceSmallInt8).existsSync(), isFalse);
    });
  });
}

/// A language engine that says when it is let go.
class _LlmHost extends FakeLlmEngineHost {
  _LlmHost(this._onDispose);

  final void Function() _onDispose;

  @override
  Future<void> dispose() async {
    _onDispose();
    await super.dispose();
  }
}

class _EmbedderHost implements EmbedderHost {
  _EmbedderHost(this._onDispose);

  final void Function() _onDispose;

  @override
  Future<List<Float32List>> embedAll(List<String> texts) async => const [];

  @override
  Future<void> dispose() async => _onDispose();
}
