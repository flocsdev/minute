/// What a language model actually costs on this phone, measured.
///
/// The scheduler decides with a footprint written in the catalog, and that was
/// measured on one phone, or on none. A phone with another GPU may use another
/// backend and another amount of memory, and nothing would say so: a refusal is
/// a policy answer rather than an error. This is the measurement those numbers
/// are checked against: one cold load, one fixed prompt, one generation, the
/// process's own memory sampled throughout, and the graphics memory beside it.
///
/// It goes through [InferenceScheduler] like any other LLM job. A benchmark
/// that bypassed the scheduler would be the one LLM load on the phone that
/// could kill a recording.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import '../../inference/inference_scheduler.dart';
import '../../logging.dart';
import '../../memory_probe.dart';
import '../../process_memory.dart';
import '../../result.dart';
import 'local_llm_runtime.dart';

/// Where a run has got to, for the one line the settings sheet shows.
enum LlmBenchmarkStage {
  /// Queued behind other LLM work.
  waiting,
  loading,

  /// Reading the prompt.
  prefilling,
  generating,
}

/// Where a memory figure came from. They are not interchangeable.
enum MemoryGrowthSource {
  /// `/proc/self` PSS plus swap PSS (Android): this process, as the kernel
  /// charges it.
  process,

  /// The fall in `os_proc_available_memory` (iOS): also per process, read the
  /// other way round.
  available,
}

/// One measured run.
class LlmBenchmarkResult {
  const LlmBenchmarkResult({
    required this.modelId,
    required this.measuredAt,
    required this.contextTokens,
    required this.loadTime,
    required this.promptTokens,
    required this.prefillTime,
    required this.generatedTokens,
    required this.decodeTime,
    required this.estimate,
    required this.deviceTotalBytes,
    required this.backend,
    this.growthBytes,
    this.growthSource,
    this.graphicsBytes,
  });

  final String modelId;
  final DateTime measuredAt;
  final int contextTokens;

  /// From asking for the model to an engine ready to take a prompt.
  final Duration loadTime;

  final int promptTokens;

  /// From asking for the first token to receiving it: the prompt's prefill,
  /// plus one sample.
  final Duration prefillTime;

  final int generatedTokens;

  /// From the first token to the last.
  final Duration decodeTime;

  /// What the scheduler assumed this load would cost.
  final ModelMemoryEstimate estimate;

  final int deviceTotalBytes;

  /// What the engine actually ran on, after any fallback.
  final LlmBackend backend;

  /// How much this run grew the process at its peak, or null where it could
  /// not be read (Android without `/proc`, a desktop host).
  final int? growthBytes;
  final MemoryGrowthSource? growthSource;

  /// How much graphics memory this run took, or null where the phone does not
  /// say. Not part of [growthBytes]: the GPU driver holds it, not the process.
  final int? graphicsBytes;

  /// Everything the model cost that could be read, or null.
  int? get measuredBytes => switch (growthBytes) {
    final growth? => growth + (graphicsBytes ?? 0),
    null => null,
  };

  double get prefillTokensPerSecond => _rate(promptTokens, prefillTime);

  /// The first token is the prefill's; every one after it is a decode.
  double get decodeTokensPerSecond =>
      _rate(generatedTokens > 1 ? generatedTokens - 1 : 0, decodeTime);

  static double _rate(int tokens, Duration over) =>
      over.inMicroseconds == 0 ? 0 : tokens * 1e6 / over.inMicroseconds;

  static const int _version = 2;

  Map<String, Object?> toJson() => {
    'v': _version,
    'model': modelId,
    'at': measuredAt.toUtc().toIso8601String(),
    'ctx': contextTokens,
    'loadMs': loadTime.inMilliseconds,
    'promptTokens': promptTokens,
    'prefillMs': prefillTime.inMilliseconds,
    'generated': generatedTokens,
    'decodeMs': decodeTime.inMilliseconds,
    'estResident': estimate.residentBytes,
    'estMapped': estimate.mappedBytes,
    'total': deviceTotalBytes,
    'growth': growthBytes,
    'growthFrom': growthSource?.name,
    'backend': backend.name,
    'graphics': graphicsBytes,
  };

  /// Null for anything this version cannot read. A stored figure is a
  /// convenience; a misread one would be a confident wrong number on screen.
  static LlmBenchmarkResult? fromJson(Object? json) {
    if (json is! Map<String, Object?> || json['v'] != _version) return null;
    final model = json['model'];
    final at = DateTime.tryParse('${json['at']}');
    final ints = [
      for (final key in const [
        'ctx',
        'loadMs',
        'promptTokens',
        'prefillMs',
        'generated',
        'decodeMs',
        'estResident',
        'estMapped',
        'total',
      ])
        json[key],
    ];
    final backend = LlmBackend.values
        .where((b) => b.name == json['backend'])
        .firstOrNull;
    if (model is! String ||
        at == null ||
        backend == null ||
        ints.any((v) => v is! int)) {
      return null;
    }
    final values = ints.cast<int>();
    final growth = json['growth'];
    final graphics = json['graphics'];
    final source = MemoryGrowthSource.values
        .where((s) => s.name == json['growthFrom'])
        .firstOrNull;
    return LlmBenchmarkResult(
      modelId: model,
      measuredAt: at.toLocal(),
      contextTokens: values[0],
      loadTime: Duration(milliseconds: values[1]),
      promptTokens: values[2],
      prefillTime: Duration(milliseconds: values[3]),
      generatedTokens: values[4],
      decodeTime: Duration(milliseconds: values[5]),
      estimate: ModelMemoryEstimate(
        residentBytes: values[6],
        mappedBytes: values[7],
      ),
      deviceTotalBytes: values[8],
      backend: backend,
      growthBytes: growth is int ? growth : null,
      growthSource: growth is int ? source : null,
      graphicsBytes: graphics is int ? graphics : null,
    );
  }
}

/// The settings row a model's last result is kept in.
///
/// The settings table rather than a table of its own: one small JSON value
/// per model, read by one sheet, is not worth a schema migration.
String llmBenchmarkKey(String modelId) => 'benchmark.llm.$modelId';

/// Runs the measurement.
class LlmBenchmark {
  LlmBenchmark({
    required this.scheduler,
    required this.runtime,
    required this.probe,
    this.process,
    this.graphics,
    this.sampleEvery = const Duration(milliseconds: 250),
    this.maxTokens = 128,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final InferenceScheduler scheduler;
  final LocalLlmRuntime runtime;
  final MemoryProbe probe;

  /// This process's memory. Null where there is no `/proc` (iOS), and then
  /// the fall in the probe's per-process figure stands in.
  final ProcessMemoryReader? process;

  /// Null where the phone does not report graphics memory.
  final GraphicsMemoryReader? graphics;

  final Duration sampleEvery;
  final int maxTokens;
  final DateTime Function() _clock;

  /// Measures [config]: a cold load, then [benchmarkPassage] prefilled and
  /// [maxTokens] generated.
  ///
  /// Leaves the model loaded, like any other job: the next summary finds it
  /// resident.
  Future<Result<LlmBenchmarkResult>> run({
    required LlmModelConfig config,
    void Function(LlmBenchmarkStage stage)? onStage,
  }) {
    onStage?.call(LlmBenchmarkStage.waiting);
    return scheduler.withLlm(() => _run(config, onStage));
  }

  Future<Result<LlmBenchmarkResult>> _run(
    LlmModelConfig config,
    void Function(LlmBenchmarkStage stage)? onStage,
  ) async {
    // A cold load is the figure that matters — it is what the first summary
    // after a recording pays — so whatever is resident goes first. Freed
    // through the runtime rather than the scheduler's unloader: the same
    // thing, but this does not depend on the unloader having been registered.
    if (runtime.isLoaded) {
      await runtime.unload();
      scheduler.markFreed(ModelSlot.llm);
    }

    final estimate = config.memoryEstimate();
    final watch = _MemoryWatch(probe: probe, process: process);

    LlmSessionHandle? session;
    try {
      final loadClock = Stopwatch();
      final loaded = await scheduler.loadInto<_Ready>(
        ModelSlot.llm,
        estimate,
        () async {
          // Read once there is room: making it may have unloaded the
          // recogniser, and that is not this model's doing.
          final before = await probe.read();
          final graphicsBefore = await graphics?.read();
          await watch.start(sampleEvery);
          onStage?.call(LlmBenchmarkStage.loading);
          loadClock.start();
          final loaded = await runtime.load(config);
          loadClock.stop();
          return switch (loaded) {
            Ok(value: final host) => Ok((
              host: host,
              deviceTotalBytes: before.totalBytes,
              graphicsBefore: graphicsBefore,
            )),
            Err(:final failure) => Err(failure),
          };
        },
        // The user asked for this model by name; the tier is policy, and they
        // have asked to find out. The live check still applies.
        userRequested: true,
      );
      final ready = loaded.valueOrNull;
      if (ready == null) {
        return Err(
          loaded.failureOrNull ??
              const AppFailure(
                FailureKind.engineFailed,
                'The model did not load.',
              ),
        );
      }
      final (:host, :deviceTotalBytes, :graphicsBefore) = ready;

      session = await host.createSession(system: benchmarkInstruction);
      onStage?.call(LlmBenchmarkStage.prefilling);
      var answered = false;
      await for (final _ in session.complete(
        benchmarkPassage,
        maxTokens: maxTokens,
      )) {
        if (answered) continue;
        answered = true;
        onStage?.call(LlmBenchmarkStage.generating);
      }

      final timing = session.lastTiming;
      if (!answered || timing == null) {
        return const Err(
          AppFailure(
            FailureKind.engineFailed,
            'The model loaded but generated nothing, so there is no speed to '
            'report.',
          ),
        );
      }

      await watch.stop();
      // Read once, now. Reading it costs the phone tens of milliseconds, which
      // during the generation would have been in the speed, and a GPU backend
      // keeps what it took until the model is unloaded.
      final graphicsAfter = await graphics?.read();
      final result = LlmBenchmarkResult(
        modelId: config.modelId,
        measuredAt: _clock(),
        contextTokens: config.contextTokens,
        loadTime: loadClock.elapsed,
        promptTokens: timing.promptTokens,
        prefillTime: timing.timeToFirstToken,
        generatedTokens: timing.tokens,
        decodeTime: timing.decodeTime,
        estimate: estimate,
        deviceTotalBytes: deviceTotalBytes,
        growthBytes: watch.growthBytes,
        growthSource: watch.source,
        backend: host.activeBackend,
        graphicsBytes: graphicsBefore == null || graphicsAfter == null
            ? null
            : math.max(0, graphicsAfter - graphicsBefore),
      );
      logInfo(
        'llm',
        'benchmark ${config.modelId} on ${result.backend.name}: load '
            '${result.loadTime.inMilliseconds} ms, prefill ${result.promptTokens} tok at '
            '${result.prefillTokensPerSecond.toStringAsFixed(1)} tok/s, decode '
            '${result.decodeTokensPerSecond.toStringAsFixed(1)} tok/s, growth '
            '${_mb(result.growthBytes)} MB (${result.growthSource?.name}), '
            'graphics ${_mb(result.graphicsBytes)} MB, estimate $estimate',
      );
      return Ok(result);
    } on Object catch (error, stack) {
      // It reads a passage of our own, never a recording.
      logError(
        'llm',
        'benchmark of ${config.modelId} failed',
        NoUserText(error),
        stack,
      );
      return Err(
        AppFailure(
          FailureKind.engineFailed,
          "Couldn't measure ${config.displayName}. Nothing was changed.",
          cause: error,
        ),
      );
    } finally {
      await watch.stop();
      try {
        await session?.dispose();
      } on Object catch (error) {
        logWarning(
          'llm',
          'benchmark session did not close cleanly',
          NoUserText(error),
        );
      }
    }
  }

  static String _mb(int? bytes) => bytes == null ? '?' : '${bytes >> 20}';
}

/// The loaded model, and what was read right before it was loaded.
typedef _Ready = ({
  LlmEngineHost host,
  int deviceTotalBytes,
  int? graphicsBefore,
});

/// Samples this process's memory until stopped, keeping the extremes.
class _MemoryWatch {
  _MemoryWatch({required this.probe, required this.process});

  final MemoryProbe probe;
  final ProcessMemoryReader? process;

  int? _baselineFootprint;
  int? _peakFootprint;
  int? _baselineAvailable;
  int? _leastAvailable;
  bool _running = false;
  Future<void> _loop = Future<void>.value();

  /// Takes the baseline, then a reading [every] so often until [stop].
  Future<void> start(Duration every) async {
    await sample();
    _loop = _run(every);
  }

  Future<void> _run(Duration every) async {
    _running = true;
    while (_running) {
      await Future<void>.delayed(every);
      if (!_running) return;
      await sample();
    }
  }

  /// Stops the loop and takes one last reading. Safe to call twice, and
  /// without a [start].
  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    await _loop;
    await sample();
  }

  Future<void> sample() async {
    final reader = process;
    if (reader != null) {
      final reading = await reader.read();
      if (reading != null) {
        final footprint = reading.footprintBytes;
        _baselineFootprint ??= footprint;
        final peak = _peakFootprint;
        if (peak == null || footprint > peak) _peakFootprint = footprint;
      }
      return;
    }
    // Only iOS's figure is per process. Android's `availMem` is the whole
    // phone's, and another app waking up would read as this model's cost.
    if (!Platform.isIOS) return;
    final reading = await probe.read();
    if (!reading.isKnown) return;
    final available = reading.availableBytes;
    _baselineAvailable ??= available;
    final least = _leastAvailable;
    if (least == null || available < least) _leastAvailable = available;
  }

  int? get growthBytes {
    final baseFootprint = _baselineFootprint;
    final peakFootprint = _peakFootprint;
    if (baseFootprint != null && peakFootprint != null) {
      return peakFootprint - baseFootprint;
    }
    final baseAvailable = _baselineAvailable;
    final least = _leastAvailable;
    if (baseAvailable != null && least != null) return baseAvailable - least;
    return null;
  }

  MemoryGrowthSource? get source => _baselineFootprint != null
      ? MemoryGrowthSource.process
      : _baselineAvailable != null
      ? MemoryGrowthSource.available
      : null;
}

/// What the model is asked to do. Fixed, so two runs are comparable.
const String benchmarkInstruction =
    'You write meeting notes. List every decision and every action item from '
    'the transcript, one per line, each with its owner.';

/// An invented meeting, long enough that prefill dominates the first token.
///
/// Invented on purpose — names, product and numbers are fiction — and fixed:
/// changing a word changes the token count, and results from before and after
/// would stop being comparable.
const String benchmarkPassage = '''
Priya: Okay, let's start. The goal today is to settle the launch plan for the field notebook app, because marketing needs a date by Friday.
Tomasz: Before the date, can we talk about the sync bug? Two testers lost a page of notes when their phones went offline in the middle of an edit.
Priya: Yes, that comes first. Ana, you looked at it yesterday?
Ana: I did. The page is saved locally, but the conflict check runs before the local save finishes, so the server copy wins and the edit is dropped. It only happens if the network drops within about two seconds of the last keystroke.
Tomasz: So it's rare, but when it happens it's the worst possible bug. People trust a notebook to keep what they wrote.
Priya: Agreed. Ana, can you own the fix? What would it take?
Ana: Two days to fix it properly, plus a day to write a test that cuts the network at the right moment. I'd rather not ship without that test.
Priya: Fine. Ana owns the sync fix, three days, with the network test. Decision: we don't launch until that test passes.
Marcus: That pushes the date. Marketing wanted the twelfth.
Priya: Then it's the nineteenth. Marcus, can you tell marketing today, and ask whether the press note can move with it?
Marcus: I'll do it after this call. They'll want a reason, and I'll say it's a data-safety fix, which is true.
Tomasz: Second thing: the export. Right now it only writes plain text. Three of the five pilot schools asked for a format they can print with the sketches.
Ana: A printable export is a week on its own. The layout engine for sketches isn't small.
Priya: Then it's not in the launch. Decision: launch with plain text export, printable export goes on the roadmap for the next release. Tomasz, can you write to the pilot schools and say so, with a rough month?
Tomasz: Yes. I'll say next quarter rather than a month, so we don't promise something we can't keep.
Priya: Good. Last item: the onboarding screens. Lena sent new drawings on Monday.
Marcus: I liked them, but the third screen asks for location before the user has seen a single note. That reads as creepy.
Priya: Let's move the location request to the moment someone first tags a note with a place. Marcus, can you ask Lena to redraw the third screen?
Marcus: I'll send her the change today, along with the date move, so she sees both.
Priya: Then to recap before we go: sync fix first, launch on the nineteenth, plain text export only, location asked for in context. Anything else?
Ana: One small thing. The crash reporter is still pointing at the test project. Someone should switch it before the release build.
Tomasz: I'll do that tomorrow morning, it's five minutes.
Priya: Thanks, everyone.
''';
