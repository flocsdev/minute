/// A scripted language model.
///
/// Fakes rather than mocks, for the same reason the ASR fakes exist: the real
/// thing is gigabytes behind FFI, and the behaviour worth testing here is what
/// the services do with the seam. The engine side of the seam has its own fakes
/// in `litert_engine_host_test.dart`.
library;

import 'dart:async';

import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';

/// One scripted reply, split into the fragments a real stream would deliver.
class ScriptedReply {
  const ScriptedReply(this.fragments, {this.reachedLimit = false});

  ScriptedReply.whole(String text, {this.reachedLimit = false})
    : fragments = [text];

  final List<String> fragments;

  /// True when the token cap ended the reply.
  final bool reachedLimit;
}

class FakeLlmSession implements LlmSessionHandle {
  FakeLlmSession({
    required this._nextReply,
    this.system = '',
    this.history = const [],
    this.jsonSchema,
  });

  /// Supplied by [FakeLlmEngineHost] so replies are consumed by the *model*
  /// rather than by each session. A service that opens a fresh session per job
  /// (summaries do) would otherwise replay the first scripted reply forever.
  final ScriptedReply Function() _nextReply;

  /// What [LlmEngineHost.createSession] was given.
  final String system;
  final List<LlmExchange> history;
  final Map<String, Object?>? jsonSchema;

  /// Every input, in order, with the reply cap that came with it.
  final List<({String input, int maxTokens})> turns = [];

  Iterable<String> get inputs => turns.map((turn) => turn.input);

  int resets = 0;
  bool disposed = false;

  /// Turns whose listener went away before the reply ended.
  int cancelled = 0;

  /// Set to make the next [complete] fail.
  Object? generateError;

  /// Longer inputs are refused, as a real session refuses what overruns its
  /// window.
  int? maxInputChars;

  /// Set to stall each fragment, so a test can cancel mid-stream.
  Duration fragmentDelay = Duration.zero;

  @override
  GenerationTiming? lastTiming;

  @override
  Stream<String> complete(String input, {int maxTokens = 512}) async* {
    if (disposed) throw StateError('complete() on a disposed session');
    turns.add((input: input, maxTokens: maxTokens));

    if (generateError case final error?) {
      generateError = null;
      throw error;
    }

    if (maxInputChars case final max? when input.length > max) {
      throw const LlmInputTooLong();
    }

    final reply = _nextReply();
    var ended = false;
    try {
      for (final fragment in reply.fragments) {
        if (fragmentDelay > Duration.zero) {
          await Future<void>.delayed(fragmentDelay);
        }
        yield fragment;
      }
      ended = true;
      lastTiming = GenerationTiming(
        timeToFirstToken: const Duration(milliseconds: 100),
        total: const Duration(milliseconds: 1100),
        promptTokens: input.length,
        tokens: reply.fragments.length,
        reachedLimit: reply.reachedLimit,
      );
    } finally {
      if (!ended) cancelled++;
    }
  }

  @override
  Future<void> reset() async => resets++;

  @override
  Future<void> dispose() async => disposed = true;
}

class FakeLlmEngineHost implements LlmEngineHost {
  FakeLlmEngineHost({
    this.sessionReplies = const [],
    this.activeBackend = LlmBackend.cpu,
  });

  /// What the model says, in order, across every session it hands out. When
  /// exhausted, a turn yields nothing and still ends cleanly, which is what a
  /// model with nothing to say looks like.
  List<ScriptedReply> sessionReplies;

  @override
  LlmBackend activeBackend;

  final List<FakeLlmSession> sessions = <FakeLlmSession>[];
  bool disposed = false;

  /// Set to make [createSession] throw.
  Object? createSessionError;

  /// False plays an engine that cannot hold a reply to a schema.
  bool supportsSchema = true;

  /// True plays one that only finds out once the turn is running.
  bool failsSchemaMidTurn = false;

  /// Armed on every session this host hands out, so a test can fail the *first*
  /// generation without racing the code that creates the session.
  Object? generateError;

  /// See [FakeLlmSession.maxInputChars].
  int? maxInputChars;

  int _replyIndex = 0;

  @override
  Future<LlmSessionHandle> createSession({
    required String system,
    List<LlmExchange> history = const [],
    Map<String, Object?>? jsonSchema,
  }) async {
    if (createSessionError case final error?) throw error;
    if (jsonSchema != null && !supportsSchema) {
      throw const LlmSchemaException('no constrained decoding here');
    }
    final session =
        FakeLlmSession(
            nextReply: _takeReply,
            system: system,
            history: history,
            jsonSchema: jsonSchema,
          )
          ..generateError = failsSchemaMidTurn && jsonSchema != null
              ? const LlmSchemaException('the constraint failed')
              : generateError
          ..maxInputChars = maxInputChars;
    sessions.add(session);
    return session;
  }

  ScriptedReply _takeReply() => _replyIndex < sessionReplies.length
      ? sessionReplies[_replyIndex++]
      : const ScriptedReply([]);

  @override
  Future<void> dispose() async => disposed = true;
}

/// A small model's config, for tests that only need one to load.
LlmModelConfig fakeLlmConfig({
  required String modelPath,
  String modelId = 'test-llm',
  int contextTokens = 4096,
  int residentBytes = 800 << 20,
}) => LlmModelConfig(
  modelId: modelId,
  modelPath: modelPath,
  displayName: 'Test model',
  backend: LlmBackend.cpu,
  family: LlmFamily.general,
  footprint: LlmFootprint(
    residentBytes: residentBytes,
    outsideBytes: 700 << 20,
  ),
  contextTokens: contextTokens,
);

/// What a Galaxy S23 reports as its total memory.
const int s23TotalBytes = 7242452 * 1024;

/// What the catalog says Gemma 4 E2B costs, on the GPU it asks for.
final ModelMemoryEstimate gemmaOnGpu = llmCostOf(gemma4E2b);

/// What Parakeet is reserved with, the turn splitter beside it included.
final ModelMemoryEstimate parakeetUltra = asrCostOf(parakeetTdt06bUltraInt8);

ModelMemoryEstimate llmCostOf(ModelSpec spec) => LlmModelConfig.forSpec(
  spec,
  modelPath: '/models/${spec.id}',
  tier: ResidencyTier.coResident,
).memoryEstimate();

/// As `asrModelPathsProvider` adds it up.
ModelMemoryEstimate asrCostOf(
  ModelSpec spec, {
  ModelSpec speaker = camPlusPlusZhEn,
}) => ModelMemoryEstimate.resident(
  spec.asrFootprintEstimateBytes + (speaker.turnSplitResidentBytes ?? 0),
);

/// A memory probe that answers whatever the test says.
class FakeMemoryProbe implements MemoryProbe {
  FakeMemoryProbe({
    this.totalBytes = 8 * (1 << 30),
    this.availableBytes = 4 * (1 << 30),
  });

  int totalBytes;
  int availableBytes;
  int reads = 0;

  /// Android's reading: cached apps are left out of [availableBytes].
  bool reclaimsCachedApps = false;

  /// False plays a device whose memory channel did not answer.
  bool isKnown = true;

  /// Called on every read, so a test can change the figures as time passes.
  void Function()? onRead;

  @override
  Future<MemoryReading> read() async {
    reads++;
    onRead?.call();
    return MemoryReading(
      totalBytes: totalBytes,
      availableBytes: availableBytes,
      reclaimsCachedApps: reclaimsCachedApps,
      isKnown: isKnown,
    );
  }
}
