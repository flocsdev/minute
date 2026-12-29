/// The on-device benchmark, against a scripted model.
///
/// What is worth pinning down here is not the arithmetic but the manners: it
/// goes through the scheduler like any LLM job, it measures a *cold* load,
/// it is refused while a recording has the recogniser, and a stored result
/// that cannot be read is no result rather than a wrong one.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/llm/local/llm_benchmark.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/process_memory.dart';
import 'package:minute/core/result.dart';

import '../../support/llm_fakes.dart';

const int mb = 1 << 20;

void main() {
  late Directory dir;
  late FakeMemoryProbe probe;
  late InferenceScheduler scheduler;
  late List<FakeLlmEngineHost> hosts;
  late LocalLlmRuntime runtime;
  late LlmModelConfig config;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('benchmark');
    final model = File('${dir.path}/model.litertlm')..writeAsBytesSync([0]);
    probe = FakeMemoryProbe();
    scheduler = InferenceScheduler(
      memoryProbe: probe,
      tierOverride: ResidencyTier.coResident,
    );
    await scheduler.start();
    hosts = [];
    runtime = LocalLlmRuntime(
      loader: (_) async {
        final host = FakeLlmEngineHost(
          sessionReplies: [
            const ScriptedReply(['Ana', ' owns', ' the', ' sync', ' fix']),
          ],
        );
        hosts.add(host);
        return host;
      },
    );
    config = fakeLlmConfig(modelPath: model.path);
  });

  tearDown(() async {
    await scheduler.dispose();
    await dir.delete(recursive: true);
  });

  LlmBenchmark benchmark({
    ProcessMemoryReader? process,
    GraphicsMemoryReader? graphics,
  }) => LlmBenchmark(
    scheduler: scheduler,
    runtime: runtime,
    probe: probe,
    process: process,
    graphics: graphics,
    sampleEvery: const Duration(milliseconds: 1),
    clock: () => DateTime(2026, 10, 15, 9),
  );

  test('measures a cold load and a generation, in stage order', () async {
    // Something already resident: the figure that matters is what the first
    // summary after a recording pays, so it must not be measured warm.
    await runtime.load(config);
    scheduler.markResident(ModelSlot.llm, config.memoryEstimate());
    final stages = <LlmBenchmarkStage>[];

    final result = await benchmark().run(
      config: config,
      onStage: stages.add,
    );

    final measured = result.valueOrNull;
    expect(measured, isNotNull);
    expect(hosts, hasLength(2), reason: 'unloaded, then loaded again');
    expect(hosts.first.disposed, isTrue);
    expect(stages, [
      LlmBenchmarkStage.waiting,
      LlmBenchmarkStage.loading,
      LlmBenchmarkStage.prefilling,
      LlmBenchmarkStage.generating,
    ]);
    expect(measured?.generatedTokens, 5);
    expect(measured?.promptTokens, benchmarkPassage.length);
    expect(measured?.backend, LlmBackend.cpu);
    expect(measured?.estimate.mappedBytes, 700 * mb);
    expect(measured?.measuredAt, DateTime(2026, 10, 15, 9));

    // The prompt is the fixed passage, and the session is closed afterwards
    // while the model stays for the next job.
    final session = hosts.last.sessions.single;
    expect(session.system, benchmarkInstruction);
    expect(session.turns, [(input: benchmarkPassage, maxTokens: 128)]);
    expect(session.disposed, isTrue);
    expect(runtime.isLoaded, isTrue);
    expect(scheduler.residentSlots, contains(ModelSlot.llm));
  });

  test('is refused while a recording has the recogniser', () async {
    final release = scheduler.claimRecogniser();
    addTearDown(release);

    final result = await benchmark().run(config: config);

    expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
    expect(hosts, isEmpty);
  });

  test('reports how far the process grew, from before the load', () async {
    final process = _ProcessMemory(900 * mb);
    runtime = LocalLlmRuntime(
      loader: (_) async {
        // The model arriving is what grows the process.
        process.footprint = 2600 * mb;
        return FakeLlmEngineHost(
          sessionReplies: [
            const ScriptedReply(['one', ' two']),
          ],
        );
      },
    );

    final result = await benchmark(
      process: process,
    ).run(config: config);

    expect(result.valueOrNull?.growthSource, MemoryGrowthSource.process);
    expect(result.valueOrNull?.growthBytes, 1700 * mb);
  });

  test('reports the graphics memory beside the process, and both together',
      () async {
    final process = _ProcessMemory(900 * mb);
    final graphics = _GraphicsMemory(40 * mb);
    runtime = LocalLlmRuntime(
      loader: (_) async {
        process.footprint = 1500 * mb;
        graphics.bytes = 2040 * mb;
        return FakeLlmEngineHost(
          activeBackend: LlmBackend.gpu,
          sessionReplies: [
            const ScriptedReply(['one', ' two']),
          ],
        );
      },
    );

    final result = await benchmark(
      process: process,
      graphics: graphics,
    ).run(config: config);

    // The config asked for the CPU; what ran is what is reported.
    expect(result.valueOrNull?.backend, LlmBackend.gpu);
    expect(result.valueOrNull?.growthBytes, 600 * mb);
    expect(result.valueOrNull?.graphicsBytes, 2000 * mb);
    expect(result.valueOrNull?.measuredBytes, 2600 * mb);
  });

  test('a phone that does not say leaves the graphics figure out', () async {
    final result = await benchmark(
      graphics: _GraphicsMemory(null),
    ).run(config: config);
    expect(result.valueOrNull?.graphicsBytes, isNull);
  });

  test('a model that says nothing is a failure, not a zero', () async {
    runtime = LocalLlmRuntime(
      loader: (_) async => FakeLlmEngineHost(),
    );

    final result = await benchmark().run(config: config);

    expect(result.failureOrNull?.kind, FailureKind.engineFailed);
  });

  group('stored results', () {
    final measured = LlmBenchmarkResult(
      modelId: 'gemma-4-e2b-it-litert',
      measuredAt: DateTime.utc(2026, 10, 15, 9),
      contextTokens: 4096,
      loadTime: const Duration(milliseconds: 2400),
      promptTokens: 860,
      prefillTime: const Duration(milliseconds: 2000),
      generatedTokens: 129,
      decodeTime: const Duration(milliseconds: 8000),
      estimate: const ModelMemoryEstimate(
        residentBytes: 480 * mb,
        mappedBytes: 2963 * mb,
      ),
      deviceTotalBytes: 7242452 * 1024,
      growthBytes: 3100 * mb,
      growthSource: MemoryGrowthSource.process,
      backend: LlmBackend.gpu,
      graphicsBytes: 2000 * mb,
    );

    test('round-trip', () {
      final read = LlmBenchmarkResult.fromJson(measured.toJson());

      expect(read?.modelId, measured.modelId);
      expect(read?.measuredAt.toUtc(), measured.measuredAt);
      expect(read?.prefillTokensPerSecond, closeTo(430, 0.1));
      expect(read?.decodeTokensPerSecond, closeTo(16, 0.1));
      expect(read?.growthBytes, 3100 * mb);
      expect(read?.growthSource, MemoryGrowthSource.process);
      expect(read?.estimate.residentBytes, 480 * mb);
      expect(read?.backend, LlmBackend.gpu);
      expect(read?.graphicsBytes, 2000 * mb);
    });

    test('a version this build cannot read is no result', () {
      // Version 1 was measured on the engine this one replaced.
      for (final version in [1, 3]) {
        expect(
          LlmBenchmarkResult.fromJson({...measured.toJson(), 'v': version}),
          isNull,
        );
      }
      expect(
        LlmBenchmarkResult.fromJson({...measured.toJson(), 'backend': 'npu'}),
        isNull,
      );
      expect(LlmBenchmarkResult.fromJson({'v': 1, 'model': 'x'}), isNull);
      expect(LlmBenchmarkResult.fromJson('not a map'), isNull);
    });
  });
}

/// A process whose footprint is whatever the test last set.
class _ProcessMemory implements ProcessMemoryReader {
  _ProcessMemory(this.footprint);

  int footprint;

  @override
  Future<ProcessMemory?> read() async => ProcessMemory(
    rssBytes: footprint,
    swapBytes: 0,
    pssBytes: footprint,
    swapPssBytes: 0,
    peakRssBytes: footprint,
  );
}

class _GraphicsMemory implements GraphicsMemoryReader {
  _GraphicsMemory(this.bytes);

  int? bytes;

  @override
  Future<int?> read() async => bytes;
}
