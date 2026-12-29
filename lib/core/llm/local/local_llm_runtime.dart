/// The local model's residency, and the seam every engine sits behind.
///
/// A loaded model is one [LlmEngineHost]. Creating it is loading the model and
/// disposing it is unloading it, which makes the host the unit
/// `InferenceScheduler` moves in and out of memory
/// (`docs/eng/02-architecture.md` §4 rules 3 and 4).
///
/// The seam speaks in messages, not in tokens or turn markers: an instruction,
/// one user turn at a time, and text back. The engine applies the model's own
/// chat template. Nothing in this file names an engine; the one that ships is
/// `litert_engine_host.dart`, and only that file imports it. That is what lets
/// the scheduler, the cleanup service and the provider be tested on a machine
/// with no model on it.
library;

import 'dart:async';
import 'dart:io';

import '../../logging.dart';
import '../../memory_probe.dart';
import '../../models/model_catalog.dart';
import '../../result.dart';
import '../llm_input_too_long.dart';
import 'llm_model_traits.dart';

export '../llm_input_too_long.dart';
export 'llm_model_traits.dart';

/// The context window every local LLM role loads with on [tier].
///
/// One number rather than one per role: cleanup, summaries and Ask share one
/// resident engine, and when each asked for its own size the engine was
/// whichever size loaded first. The runtime reloads on a mismatch, and a single
/// size means that reload never happens.
///
/// 4096 on every tier. Nothing needs more: Ask caps its excerpts for latency
/// (`archiveContextBudgetChars`), and a summary too long for one pass is
/// written in parts.
int llmContextTokensFor(ResidencyTier tier) => 4096;

/// How a model should be loaded.
class LlmModelConfig {
  const LlmModelConfig({
    required this.modelId,
    required this.modelPath,
    required this.displayName,
    required this.backend,
    required this.family,
    required this.footprint,
    this.contextTokens = 4096,
  });

  /// The one way every role builds its config, so two roles asking for the same
  /// model ask for the same engine.
  ///
  /// Throws an [ArgumentError] for a catalog entry the engine cannot run. No
  /// user reaches it: selection never returns one.
  factory LlmModelConfig.forSpec(
    ModelSpec spec, {
    required String modelPath,
    required ResidencyTier tier,
  }) {
    final (backend, family, footprint) = switch (spec) {
      ModelSpec(:final llmBackend?, :final llmFamily?, :final llmFootprint?) =>
        (llmBackend, llmFamily, llmFootprint),
      _ => throw ArgumentError.value(spec.id, 'spec', 'not a language model'),
    };
    return LlmModelConfig(
      modelId: spec.id,
      modelPath: modelPath,
      displayName: spec.displayName,
      backend: backend,
      family: family,
      footprint: footprint,
      contextTokens: llmContextTokensFor(tier),
    );
  }

  final String modelId;
  final String modelPath;

  /// The name a user would recognise, for failure copy.
  final String displayName;

  /// What to try first. The engine may fall back; see
  /// [LlmEngineHost.activeBackend].
  final LlmBackend backend;

  final LlmFamily family;
  final LlmFootprint footprint;
  final int contextTokens;

  /// What loading this model will cost, split by how the memory behaves. See
  /// `MemoryReading.fits` for why the split matters.
  ModelMemoryEstimate memoryEstimate() => ModelMemoryEstimate(
    residentBytes: footprint.residentBytes,
    mappedBytes: footprint.outsideBytes,
  );
}

/// One finished question and answer.
class LlmExchange {
  const LlmExchange({required this.user, required this.reply});

  final String user;
  final String reply;
}

/// What one turn cost.
class GenerationTiming {
  const GenerationTiming({
    required this.timeToFirstToken,
    required this.total,
    required this.promptTokens,
    required this.tokens,
    required this.reachedLimit,
  });

  /// Prefill plus the first sample. The number the user experiences as "did
  /// anything happen".
  final Duration timeToFirstToken;

  final Duration total;

  /// Tokens the engine read before answering. Zero when it did not say.
  final int promptTokens;

  /// Tokens generated.
  final int tokens;

  /// True when the token cap ended the reply rather than the model.
  final bool reachedLimit;

  Duration get decodeTime => total - timeToFirstToken;

  /// The first token is the prefill's; every one after it is a decode.
  double get tokensPerSecond => tokens < 2 || decodeTime.inMicroseconds <= 0
      ? 0
      : (tokens - 1) * 1e6 / decodeTime.inMicroseconds;

  @override
  String toString() =>
      '$promptTokens tok in, ttft ${timeToFirstToken.inMilliseconds} ms, '
      '$tokens tok out in ${total.inMilliseconds} ms '
      '(${tokensPerSecond.toStringAsFixed(1)} tok/s)';
}

/// The engine cannot hold a reply to the JSON schema a session asked for.
///
/// Thrown by [LlmEngineHost.createSession] when it knows beforehand, and by a
/// turn's stream when it finds out. Not a failed job: the caller asks again
/// without the schema.
class LlmSchemaException implements Exception {
  const LlmSchemaException(this.message);

  final String message;

  @override
  String toString() => 'LlmSchemaException: $message';
}

/// One conversation with a loaded model.
abstract interface class LlmSessionHandle {
  /// Sends [input] as one user turn after everything already sent, and streams
  /// the reply's text.
  ///
  /// When the history leaves too little room for [input] and [maxTokens], the
  /// history is dropped first, as [reset] does. An input that does not fit even
  /// then fails the stream with [LlmInputTooLong].
  ///
  /// Cancelling the subscription stops the generation. The unfinished turn is
  /// not part of the history afterwards.
  Stream<String> complete(String input, {int maxTokens = 512});

  /// Drops the history and keeps the instruction.
  Future<void> reset();

  /// The last turn that ran to its end, or null.
  GenerationTiming? get lastTiming;

  Future<void> dispose();
}

/// A loaded model.
abstract interface class LlmEngineHost {
  /// What the engine actually initialised, after any fallback.
  LlmBackend get activeBackend;

  /// Opens a conversation under [system].
  ///
  /// [history] is replayed to the model as real earlier turns. [jsonSchema]
  /// constrains every reply to JSON values it accepts; an engine that cannot
  /// throws [LlmSchemaException].
  Future<LlmSessionHandle> createSession({
    required String system,
    List<LlmExchange> history = const [],
    Map<String, Object?>? jsonSchema,
  });

  Future<void> dispose();
}

/// Loads a model. An [AppFailure] it throws reaches the user as written.
typedef LlmEngineLoader = Future<LlmEngineHost> Function(LlmModelConfig config);

/// Owns at most one loaded model.
///
/// Load and unload are the expensive operations here, seconds and gigabytes,
/// so this is a long-lived object and the scheduler is what decides when to
/// call them. It does **not** decide that for itself: a runtime that unloaded
/// on its own would race the recording that is still feeding the recognizer.
class LocalLlmRuntime {
  LocalLlmRuntime({required this._loader});

  final LlmEngineLoader _loader;

  LlmEngineHost? _host;
  LlmModelConfig? _config;
  Future<Result<LlmEngineHost>>? _loading;

  bool get isLoaded => _host != null;

  /// The model currently in memory, or null.
  String? get loadedModelId => _config?.modelId;

  /// True when [config] is loaded now, and [load] would hand it back without
  /// loading anything.
  ///
  /// What a caller tells the scheduler before reserving: a model already in
  /// memory needs no room, and probing for it would count it twice.
  bool holds(LlmModelConfig config) {
    final loaded = _config;
    return _host != null &&
        loaded != null &&
        loaded.modelId == config.modelId &&
        loaded.contextTokens == config.contextTokens;
  }

  /// Loads [config], or returns the already-loaded engine when it matches.
  ///
  /// "Matches" is the model *and* the context size. Matching on the model alone
  /// once handed Ask an engine with half the window it had budgeted for. Every
  /// role now asks for the same size ([llmContextTokensFor]), so a mismatch
  /// should not happen; when it does, a reload is slower but correct.
  ///
  /// Concurrent callers share one load. Two loads at once is two copies of the
  /// model in memory, which is exactly the kill.
  Future<Result<LlmEngineHost>> load(LlmModelConfig config) {
    final host = _host;
    if (host != null && holds(config)) return Future.value(Ok(host));

    final inFlight = _loading;
    if (inFlight != null) return inFlight;

    final future = _load(config);
    _loading = future;
    return future.whenComplete(() => _loading = null);
  }

  Future<Result<LlmEngineHost>> _load(LlmModelConfig config) async {
    // A different model was resident. Free it before allocating the next one,
    // not after: holding both is the whole failure mode this guards.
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

    final clock = Stopwatch()..start();
    try {
      final host = await _loader(config);
      _host = host;
      _config = config;
      logInfo(
        'llm',
        'loaded ${config.modelId} in ${clock.elapsedMilliseconds} ms '
            '(ctx ${config.contextTokens}, asked for ${config.backend.name}, '
            'running on ${host.activeBackend.name})',
      );
      return Ok(host);
    } on Object catch (error, stack) {
      logError(
        'llm',
        'load failed for ${config.modelId}',
        NoUserText(error),
        stack,
      );
      return Err(
        error is AppFailure
            ? error
            : AppFailure(
                FailureKind.engineFailed,
                'The ${config.displayName} model could not be loaded.',
                cause: error,
              ),
      );
    }
  }

  /// Frees the model. Safe to call when nothing is loaded.
  Future<void> unload() async {
    final host = _host;
    _host = null;
    final id = _config?.modelId;
    _config = null;
    if (host == null) return;

    try {
      await host.dispose();
      logInfo('llm', 'unloaded $id');
    } on Object catch (error) {
      // An engine that will not shut down cleanly has already been detached
      // from `_host`, so the next load starts fresh regardless.
      logWarning('llm', 'unload of $id did not complete cleanly', error);
    }
  }
}
