/// How a measurement reads on the model sheet.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/llm/local/llm_benchmark.dart';
import 'package:minute/core/llm/local/llm_model_traits.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/features/settings/llm_benchmark_controller.dart';

const int mb = 1 << 20;

void main() {
  LlmBenchmarkResult result({int? growth, int? graphics}) => LlmBenchmarkResult(
    modelId: 'gemma-4-e2b-it-litert',
    measuredAt: DateTime(2026, 10, 15, 9),
    contextTokens: 4096,
    loadTime: const Duration(milliseconds: 2440),
    promptTokens: 860,
    prefillTime: const Duration(milliseconds: 2000),
    generatedTokens: 129,
    decodeTime: const Duration(milliseconds: 8000),
    estimate: const ModelMemoryEstimate(
      residentBytes: 480 * mb,
      mappedBytes: 2963 * mb,
    ),
    deviceTotalBytes: 7242452 * 1024,
    backend: LlmBackend.gpu,
    growthBytes: growth,
    graphicsBytes: graphics,
    growthSource: growth == null ? null : MemoryGrowthSource.process,
  );

  test('prints the measured memory beside the estimate', () {
    expect(benchmarkLines(result(growth: 3100 * mb)), [
      'RAN ON GPU',
      'LOAD 2.4 s',
      'PREFILL 430 tok/s over 860 tok',
      'DECODE 16.0 tok/s',
      'MEMORY 3.0 GB measured against 3.4 GB estimated',
      'CONTEXT 4096',
      'ON Thursday 15 October',
    ]);
  });

  test('graphics memory is part of the measured figure, and said apart', () {
    expect(
      benchmarkLines(result(growth: 600 * mb, graphics: 2000 * mb)),
      containsAllInOrder([
        'MEMORY 2.5 GB measured against 3.4 GB estimated',
        'GRAPHICS 2.0 GB of that memory',
      ]),
    );
  });

  test('says so when memory could not be read, rather than printing zero', () {
    expect(
      benchmarkLines(result()),
      contains('MEMORY 3.4 GB estimated, as this phone cannot measure it'),
    );
  });

  test('every stage has words of its own', () {
    expect(LlmBenchmarkStage.values.map(benchmarkStageWord), [
      'WAITING FOR THE MODEL',
      'LOADING THE MODEL',
      'MEASURING HOW FAST IT READS',
      'MEASURING HOW FAST IT WRITES',
    ]);
  });
}
