/// The embedding model's residency.
///
/// A second llama.cpp engine beside the one in `local_llm_runtime.dart`, not a
/// role of it. `LlamaEngine.embed` only works on an engine spawned with
/// `ContextParams(embeddings: true)`, and `LocalLlmRuntime` holds one model at a
/// time and unloads it for any other — so routing embeddings through it would
/// evict the answer model on every question, to embed a dozen words
/// (`docs/eng/11-semantic-search-plan.md` §0.1).
///
/// What the two share is the scheduler's queue, not memory: embedding a batch
/// and generating a token compete for the same cores, so both run inside
/// `InferenceScheduler.withLlm`. That is the caller's job; this file only loads
/// and runs.
///
/// Everything native sits behind [EmbedderHost], so the queue, the search and
/// the answerer are testable with no GGUF anywhere.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:llama_cpp_dart/llama_cpp_dart.dart';

import '../../logging.dart';
import '../../memory_probe.dart';
import '../../result.dart';
import '../native_runtime.dart';

/// How the embedding model is loaded.
class EmbedderConfig {
  const EmbedderConfig({
    required this.modelId,
    required this.modelPath,
    this.displayName = 'search',
    this.contextTokens = 1024,
    this.maxBatch = 4,
    this.threads = 4,
    this.repackWeights = false,
  });

  final String modelId;
  final String modelPath;
  final String displayName;

  /// Also the batch's token budget: `embedBatch` decodes every text of a batch
  /// in one pass, and refuses one whose tokens exceed it. 1,024 rather than
  /// the model's 2,048: passages are ~100–150 tokens, and the compute graph is
  /// sized for the whole budget — 2,048 · 8 peaked ~300 MB higher on the S23.
  final int contextTokens;

  /// Texts per pass — the engine's `nSeqMax`.
  final int maxBatch;

  final int threads;

  /// Whether llama.cpp may keep a second, re-laid-out copy of the weights
  /// for its ARM kernels (`ModelParams.useExtraBufts`). Faster matmuls, and
  /// a heap copy of the model on top of the mapped file.
  ///
  /// Off. Measured on the S23 (`docs/eng/11-semantic-search-plan.md` §7):
  /// repacking adds ~310 MB of heap to buy a meeting-hour in 25 s instead of
  /// 35 s — background work that was already well inside its minute, paid
  /// for in the memory a recording needs.
  final bool repackWeights;

  /// What loading it costs. The weights are mapped. What is resident is the
  /// engine and the compute graph for one full batch: measured on the S23 at
  /// ~40 MB over the mapped file after load and ~110 MB at its highest across
  /// a meeting-hour of passages (`docs/eng/11-semantic-search-plan.md` §7),
  /// with margin.
  ModelMemoryEstimate memoryEstimate(int fileBytes) =>
      ModelMemoryEstimate(residentBytes: 160 << 20, mappedBytes: fileBytes);
}

/// A loaded embedding model.
abstract interface class EmbedderHost {
  /// Embeds every text, in order. Each vector is the model's full width,
  /// L2-normalised. Batching is the host's concern, not the caller's.
  Future<List<Float32List>> embedAll(List<String> texts);

  Future<void> dispose();
}

typedef EmbedderLoader = Future<EmbedderHost> Function(EmbedderConfig config);

/// Owns at most one loaded embedding model.
///
/// The same shape as `LocalLlmRuntime`, and for the same reasons: concurrent
/// callers share one load, and it never unloads on its own — the scheduler
/// decides that.
class EmbeddingRuntime {
  EmbeddingRuntime({EmbedderLoader? loader, bool Function()? cpuSupported})
    : _loader = loader ?? spawnEmbedder,
      _cpuSupported = cpuSupported ?? cpuSupportsNativeLlama;

  final EmbedderLoader _loader;
  final bool Function() _cpuSupported;

  EmbedderHost? _host;
  EmbedderConfig? _config;
  Future<Result<EmbedderHost>>? _loading;

  bool get isLoaded => _host != null;

  String? get loadedModelId => _config?.modelId;

  Future<Result<EmbedderHost>> load(EmbedderConfig config) {
    final host = _host;
    if (host != null && _config?.modelId == config.modelId) {
      return Future.value(Ok(host));
    }
    final inFlight = _loading;
    if (inFlight != null) return inFlight;

    final future = _load(config);
    _loading = future;
    return future.whenComplete(() => _loading = null);
  }

  Future<Result<EmbedderHost>> _load(EmbedderConfig config) async {
    // The same dotprod build as the LLM: a CPU without it dies with SIGILL.
    if (!_cpuSupported()) return const Err(cpuTooOldForLlama);
    if (_host != null) await unload();

    if (!File(config.modelPath).existsSync()) {
      return Err(
        AppFailure(
          FailureKind.modelMissing,
          'The ${config.displayName} model has not been downloaded yet.',
          cause: config.modelPath,
        ),
      );
    }

    final started = DateTime.now();
    try {
      final host = await _loader(config);
      _host = host;
      _config = config;
      logInfo(
        'embed',
        'loaded ${config.modelId} in '
            '${DateTime.now().difference(started).inMilliseconds} ms',
      );
      return Ok(host);
    } on Object catch (error, stack) {
      logError(
        'embed',
        'load failed for ${config.modelId}',
        NoUserText(error),
        stack,
      );
      return Err(
        classifyLlamaLoadError(error, displayName: config.displayName),
      );
    }
  }

  Future<void> unload() async {
    final host = _host;
    final id = _config?.modelId;
    _host = null;
    _config = null;
    if (host == null) return;
    try {
      await host.dispose();
      logInfo('embed', 'unloaded $id');
    } on Object catch (error) {
      logWarning('embed', 'unload of $id did not complete cleanly', error);
    }
  }
}

// ── The real engine ─────────────────────────────────────────────────────────

/// Spawns a `llama_cpp_dart` worker set up for embeddings.
///
/// [libraryPath] is for `flutter test` on a dev machine, which loads the
/// dylibs `tool/build_llama_host.sh` builds. The app passes nothing.
Future<EmbedderHost> spawnEmbedder(
  EmbedderConfig config, {
  String? libraryPath,
}) async {
  final modelParams = ModelParams(
    path: config.modelPath,
    // CPU on both platforms, deliberately. A 300M encoder does not need the
    // GPU, and iOS gives a backgrounded app none — an indexer that was using
    // Metal would fail mid-batch the moment the user left the app.
    gpuLayers: 0,
    useMmap: true,
    useMlock: false,
    useExtraBufts: config.repackWeights,
  );

  final contextParams = ContextParams(
    nCtx: config.contextTokens,
    // A non-causal encoder sees the whole sequence at once, so a sequence may
    // not be split across micro-batches: the physical batch is the logical one.
    nBatch: config.contextTokens,
    nUbatch: config.contextTokens,
    nSeqMax: config.maxBatch,
    // One context shared by every sequence of a batch, rather than divided
    // into `maxBatch` slices too short for a passage.
    kvUnified: true,
    nThreads: config.threads,
    nThreadsBatch: config.threads,
    embeddings: true,
    poolingType: PoolingType.mean,
  );

  final engine = libraryPath != null
      ? await LlamaEngine.spawn(
          libraryPath: libraryPath,
          modelParams: modelParams,
          contextParams: contextParams,
        )
      : Platform.isIOS || Platform.isMacOS
      ? await LlamaEngine.spawnFromProcess(
          modelParams: modelParams,
          contextParams: contextParams,
        )
      : await LlamaEngine.spawn(
          libraryPath: 'libllama.so',
          modelParams: modelParams,
          contextParams: contextParams,
        );

  return LlamaEmbedderHost(engine, config);
}

/// [EmbedderHost] over a real [LlamaEngine].
class LlamaEmbedderHost implements EmbedderHost {
  LlamaEmbedderHost(this._engine, this._config);

  final LlamaEngine _engine;
  final EmbedderConfig _config;

  /// Characters per token, pessimistic. The worker refuses a batch whose
  /// tokens exceed the budget, so packing errs toward smaller batches; a batch
  /// that is refused anyway is split and retried rather than failed.
  static const double _charsPerToken = 2.5;

  @override
  Future<List<Float32List>> embedAll(List<String> texts) async {
    final out = <Float32List>[];
    for (final batch in packBatches(
      texts,
      maxCount: _config.maxBatch,
      // Headroom for the special tokens the template adds to each text.
      maxChars:
          ((_config.contextTokens - 16 * _config.maxBatch) * _charsPerToken)
              .floor(),
    )) {
      out.addAll(await _embedBatch(batch));
    }
    return out;
  }

  Future<List<Float32List>> _embedBatch(List<String> batch) async {
    try {
      final results = await _engine.embedBatch(batch);
      return [for (final r in results) r.vector];
    } on LlamaLibraryException catch (error) {
      if (batch.length == 1 || !error.message.contains('nBatch')) rethrow;
      final half = batch.length ~/ 2;
      return [
        ...await _embedBatch(batch.sublist(0, half)),
        ...await _embedBatch(batch.sublist(half)),
      ];
    }
  }

  @override
  Future<void> dispose() => _engine.dispose();
}

/// Greedy batches of at most [maxCount] texts and [maxChars] characters.
///
/// A single text longer than [maxChars] is cut to it: the model has a hard
/// context, and the head of a passage is better than no passage. Passages are
/// a few hundred characters (`passages.dart`), so this guards the rare note.
List<List<String>> packBatches(
  List<String> texts, {
  required int maxCount,
  required int maxChars,
}) {
  final batches = <List<String>>[];
  var current = <String>[];
  var chars = 0;
  for (final raw in texts) {
    final text = raw.length > maxChars ? raw.substring(0, maxChars) : raw;
    if (current.isNotEmpty &&
        (current.length >= maxCount || chars + text.length > maxChars)) {
      batches.add(current);
      current = [];
      chars = 0;
    }
    current.add(text);
    chars += text.length;
  }
  if (current.isNotEmpty) batches.add(current);
  return batches;
}
