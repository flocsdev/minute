/// Model residency.
///
/// The rule being defended: never two models in memory at once. On the tier
/// that needs this most — a 6 GB iPhone with the recognizer also loaded — a
/// second copy of the model is not a slowdown, it is a kill, and a kill
/// loses the recording in progress.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/agent/agent_providers.dart';

import '../../support/llm_fakes.dart';

void main() {
  late Directory tempDir;
  late String modelPath;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('minute-llm-test');
    modelPath = '${tempDir.path}/model.litertlm';
    File(modelPath).writeAsBytesSync(List<int>.filled(64, 0));
  });

  tearDown(() => tempDir.deleteSync(recursive: true));

  LlmModelConfig configFor(String id) =>
      fakeLlmConfig(modelId: id, modelPath: modelPath);

  ({LocalLlmRuntime runtime, List<FakeLlmEngineHost> hosts}) build({
    Object? loadError,
  }) {
    final hosts = <FakeLlmEngineHost>[];
    final runtime = LocalLlmRuntime(
      loader: (config) async {
        if (loadError != null) throw loadError;
        final host = FakeLlmEngineHost();
        hosts.add(host);
        return host;
      },
    );
    return (runtime: runtime, hosts: hosts);
  }

  test('starts with nothing loaded', () {
    final (:runtime, :hosts) = build();
    expect(runtime.isLoaded, isFalse);
    expect(runtime.loadedModelId, isNull);
  });

  test('loads a model', () async {
    final (:runtime, :hosts) = build();

    final result = await runtime.load(configFor('small'));

    expect(result.isOk, isTrue);
    expect(runtime.isLoaded, isTrue);
    expect(runtime.loadedModelId, 'small');
    expect(hosts, hasLength(1));
  });

  test('loading the same model again does not start a second engine', () async {
    final (:runtime, :hosts) = build();

    await runtime.load(configFor('small'));
    await runtime.load(configFor('small'));

    expect(hosts, hasLength(1));
  });

  test('the same model at a different context size is a reload', () async {
    // The field bug: cleanup loaded the model at 4096, Ask reused that engine
    // while budgeting for 8192, and the conversation died partway through.
    // Matching on the model id alone cannot see it.
    final (:runtime, :hosts) = build();

    await runtime.load(configFor('small'));
    await runtime.load(
      fakeLlmConfig(modelId: 'small', modelPath: modelPath, contextTokens: 8192),
    );

    expect(hosts, hasLength(2));
    expect(hosts.first.disposed, isTrue);
  });

  group('one context size for every role', () {
    test('every tier loads the same window', () {
      // Cleanup, summaries, the index and Ask share one resident engine; if
      // their sizes differed, each would reload it in turn.
      final sizes = {for (final t in ResidencyTier.values) llmContextTokensFor(t)};
      expect(sizes, {4096});
    });

    test("Ask's prompt fits that window with room for the answer", () {
      // Instructions + question (~500 tokens), excerpts at a pessimistic three
      // characters per token, and the 400-token answer.
      final window = llmContextTokensFor(ResidencyTier.coResident);
      final prompt = 500 + archiveContextBudgetChars(window) ~/ 3 + 400;
      expect(prompt, lessThanOrEqualTo(window));
    });
  });

  test('switching models frees the old one before loading the new', () async {
    final (:runtime, :hosts) = build();

    await runtime.load(configFor('small'));
    final first = hosts.single;
    expect(first.disposed, isFalse);

    await runtime.load(configFor('large'));

    // The ordering is the whole point: dispose, then load. Both resident at
    // once is the failure this class exists to prevent.
    expect(first.disposed, isTrue);
    expect(hosts, hasLength(2));
    expect(runtime.loadedModelId, 'large');
  });

  test('concurrent loads share one', () async {
    final (:runtime, :hosts) = build();

    final results = await Future.wait([
      runtime.load(configFor('small')),
      runtime.load(configFor('small')),
      runtime.load(configFor('small')),
    ]);

    expect(results.every((r) => r.isOk), isTrue);
    expect(hosts, hasLength(1));
  });

  test('a missing file is reported, not attempted', () async {
    final (:runtime, :hosts) = build();

    final result = await runtime.load(
      fakeLlmConfig(modelPath: '/nowhere/model.litertlm'),
    );

    expect(result.failureOrNull?.kind, FailureKind.modelMissing);
    expect(hosts, isEmpty);
    expect(runtime.isLoaded, isFalse);
  });

  test('a load failure leaves the runtime unloaded rather than half-loaded',
      () async {
    final (:runtime, :hosts) = build(loadError: StateError('no device'));

    final result = await runtime.load(configFor('small'));

    expect(result.failureOrNull?.kind, FailureKind.engineFailed);
    expect(runtime.isLoaded, isFalse);
    expect(runtime.loadedModelId, isNull);
  });

  test("a loader's own failure reaches the user as written", () async {
    const damaged = AppFailure(FailureKind.modelCorrupt, 'The file is damaged.');
    final (:runtime, :hosts) = build(loadError: damaged);

    final result = await runtime.load(configFor('small'));

    expect(result.failureOrNull, same(damaged));
  });

  test('a failed load does not poison the next one', () async {
    var shouldFail = true;
    final hosts = <FakeLlmEngineHost>[];
    final runtime = LocalLlmRuntime(
      loader: (config) async {
        if (shouldFail) throw StateError('transient');
        final host = FakeLlmEngineHost();
        hosts.add(host);
        return host;
      },
    );

    expect((await runtime.load(configFor('small'))).isOk, isFalse);
    shouldFail = false;
    expect((await runtime.load(configFor('small'))).isOk, isTrue);
    expect(runtime.isLoaded, isTrue);
  });

  test('unload frees the engine and is safe to repeat', () async {
    final (:runtime, :hosts) = build();
    await runtime.load(configFor('small'));

    await runtime.unload();
    expect(hosts.single.disposed, isTrue);
    expect(runtime.isLoaded, isFalse);

    await runtime.unload();
    expect(runtime.isLoaded, isFalse);
  });

  test('an engine that will not shut down cleanly still frees the slot',
      () async {
    final runtime = LocalLlmRuntime(
      loader: (config) async => _StubbornHost(),
    );
    await runtime.load(configFor('small'));

    await runtime.unload();

    // The next load must not be blocked by an engine that refused to die.
    expect(runtime.isLoaded, isFalse);
    expect(runtime.loadedModelId, isNull);
  });

  group('forSpec', () {
    test('carries everything the engine and the scheduler need', () {
      final config = LlmModelConfig.forSpec(
        gemma4E2b,
        modelPath: '/x.litertlm',
        tier: ResidencyTier.coResident,
      );

      expect(config.modelId, gemma4E2b.id);
      expect(config.displayName, gemma4E2b.displayName);
      expect(config.backend, LlmBackend.gpu);
      expect(config.family, LlmFamily.gemma4);
      expect(config.contextTokens, 4096);
    });

    test('refuses an entry this engine cannot run', () {
      for (final spec in [retiredLlmCatalog.first, senseVoiceSmallInt8]) {
        expect(
          () => LlmModelConfig.forSpec(
            spec,
            modelPath: '/x',
            tier: ResidencyTier.coResident,
          ),
          throwsArgumentError,
          reason: spec.id,
        );
      }
    });
  });

  group('memoryEstimate', () {
    LlmModelConfig configOf(ModelSpec spec) => LlmModelConfig.forSpec(
      spec,
      modelPath: '/x.litertlm',
      tier: ResidencyTier.coResident,
    );

    test('is the measured footprint, split by how the memory behaves', () {
      // GPU memory and file-backed caches are not the process's own pages.
      // Charging them as resident is what refuses a model on a phone with room
      // for it.
      final estimate = configOf(gemma4E2b).memoryEstimate();
      expect(estimate.residentBytes, gemma4E2b.llmFootprint?.residentBytes);
      expect(estimate.mappedBytes, gemma4E2b.llmFootprint?.outsideBytes);
    });

    test('a Galaxy S23 with its usual free memory takes the default', () {
      const s23 = MemoryReading(
        totalBytes: 7242452 * 1024,
        availableBytes: 949 << 20,
        reclaimsCachedApps: true,
      );
      expect(s23.fits(configOf(gemma4E2b).memoryEstimate()), isTrue);
      expect(s23.fits(configOf(lfm25_1_2b).memoryEstimate()), isTrue);
    });
  });
}

/// An engine that refuses to shut down.
class _StubbornHost extends FakeLlmEngineHost {
  @override
  Future<void> dispose() async => throw StateError('worker is wedged');
}
