/// Measuring a language model on this phone, from its settings sheet.
///
/// The wiring around `LlmBenchmark`: which file, which context size, where the
/// result is kept. The measurement itself is plain Dart in `core/llm/local`
/// and tested there.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/llm/local/llm_benchmark.dart';
import '../../core/llm/local/local_llm_runtime.dart';
import '../../core/logging.dart';
import '../../core/memory_probe.dart';
import '../../core/models/model_catalog.dart';
import '../../core/models/model_downloader.dart';
import '../../core/process_memory.dart';
import '../../core/result.dart';
import '../../shared/formatters.dart';

/// A measurement in progress, or the reason the last one did not finish.
sealed class BenchmarkRun {
  const BenchmarkRun();
}

final class BenchmarkRunning extends BenchmarkRun {
  const BenchmarkRunning(this.stage);

  final LlmBenchmarkStage stage;
}

final class BenchmarkFailed extends BenchmarkRun {
  const BenchmarkFailed(this.message);

  final String message;
}

/// Runs a benchmark per model and keeps the result in the settings table.
///
/// The map holds only what is *not* a stored result: a run under way, or one
/// that failed. A finished run is in the settings table, where
/// [llmBenchmarkResultProvider] reads it, so it survives a restart.
class LlmBenchmarkController extends Notifier<Map<String, BenchmarkRun>> {
  @override
  Map<String, BenchmarkRun> build() => const {};

  bool isRunning(String modelId) => state[modelId] is BenchmarkRunning;

  /// Measures [spec]. A second tap while one runs joins nothing and starts
  /// nothing — the button is disabled — but it is also harmless here.
  Future<void> measure(ModelSpec spec) async {
    if (state.values.any((run) => run is BenchmarkRunning)) return;
    _set(spec.id, const BenchmarkRunning(LlmBenchmarkStage.waiting));

    try {
      final scheduler = await ref.read(inferenceReadyProvider.future);
      final file = await ModelDownloader.fileFor(spec, spec.primary);
      final benchmark = LlmBenchmark(
        scheduler: scheduler,
        runtime: ref.read(localLlmRuntimeProvider),
        probe: ref.read(memoryProbeProvider),
        process: Platform.isAndroid ? const ProcSelfMemoryReader() : null,
        graphics: Platform.isAndroid
            ? const PlatformGraphicsMemoryReader()
            : null,
      );

      final result = await benchmark.run(
        // The config every role loads with, so the figure is the one a
        // summary would actually pay.
        config: LlmModelConfig.forSpec(
          spec,
          modelPath: file.path,
          tier: scheduler.tier,
        ),
        onStage: (stage) => _set(spec.id, BenchmarkRunning(stage)),
      );

      switch (result) {
        case Ok(:final value):
          await ref
              .read(preferencesStoreProvider)
              .put(llmBenchmarkKey(spec.id), jsonEncode(value.toJson()));
          _clear(spec.id);
        case Err(:final failure):
          _set(spec.id, BenchmarkFailed(failure.message));
      }
    } on Object catch (error, stack) {
      logError('llm', 'benchmark of ${spec.id} failed', error, stack);
      _set(spec.id, BenchmarkFailed("Couldn't measure ${spec.displayName}."));
    }
  }

  void _set(String modelId, BenchmarkRun run) =>
      state = {...state, modelId: run};

  void _clear(String modelId) => state = {
    for (final entry in state.entries)
      if (entry.key != modelId) entry.key: entry.value,
  };
}

final llmBenchmarkControllerProvider =
    NotifierProvider<LlmBenchmarkController, Map<String, BenchmarkRun>>(
      LlmBenchmarkController.new,
    );

/// The last measurement of a model on this phone, or null.
final llmBenchmarkResultProvider = Provider.family<LlmBenchmarkResult?, String>(
  (ref, modelId) {
    final raw = ref
        .watch(preferencesProvider)
        .value
        ?.raw[llmBenchmarkKey(modelId)];
    if (raw == null) return null;
    try {
      return LlmBenchmarkResult.fromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  },
);

/// The state word for a run under way.
String benchmarkStageWord(LlmBenchmarkStage stage) => switch (stage) {
  LlmBenchmarkStage.waiting => 'WAITING FOR THE MODEL',
  LlmBenchmarkStage.loading => 'LOADING THE MODEL',
  LlmBenchmarkStage.prefilling => 'MEASURING HOW FAST IT READS',
  LlmBenchmarkStage.generating => 'MEASURING HOW FAST IT WRITES',
};

/// A stored result as the sheet prints it, one reading per line.
///
/// Memory is printed beside the estimate the scheduler decides with, because
/// that comparison is the point: a measurement far from its estimate is a
/// floor or a constant that is wrong for this model.
List<String> benchmarkLines(LlmBenchmarkResult result) {
  final measured = result.measuredBytes;
  final graphics = result.graphicsBytes;
  final estimate = formatBytes(result.estimate.totalBytes);
  return [
    'RAN ON ${result.backend.name.toUpperCase()}',
    'LOAD ${(result.loadTime.inMilliseconds / 1000).toStringAsFixed(1)} s',
    'PREFILL ${result.prefillTokensPerSecond.round()} tok/s over '
        '${result.promptTokens} tok',
    'DECODE ${result.decodeTokensPerSecond.toStringAsFixed(1)} tok/s',
    if (measured != null)
      'MEMORY ${formatBytes(measured)} measured against $estimate estimated'
    else
      'MEMORY $estimate estimated, as this phone cannot measure it',
    if (graphics != null) 'GRAPHICS ${formatBytes(graphics)} of that memory',
    'CONTEXT ${result.contextTokens}',
    'ON ${formatFullDate(result.measuredAt)}',
  ];
}
