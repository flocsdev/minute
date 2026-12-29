/// A local [LlmProvider] that asks the scheduler before it touches the model.
///
/// Ask used to load its engine once, when the provider was first built, and
/// hold the handle forever. Two things were wrong with that. The load skipped
/// `InferenceScheduler.reserve` — the live memory probe that is the only thing
/// between a model load and a killed recording — which CLAUDE.md names as the
/// one route every load must take. And the handle went stale: the scheduler
/// unloads the LLM to make room for the recognizer, cleanup may load a
/// different model, and the provider kept pointing at an engine that had been
/// disposed.
///
/// So this resolves the engine **per call**: reserve and load (a no-op when the
/// right model is already resident), then delegate to a [LocalLlmProvider] over
/// whatever engine is live now.
///
/// A failure to get the model is thrown as the [AppFailure] that explains it,
/// from inside the stream, so a caller sees the user-facing reason rather than
/// a generic one.
library;

import '../../inference/inference_scheduler.dart';
import '../../result.dart';
import '../llm_provider.dart';
import 'local_llm_provider.dart';
import 'local_llm_runtime.dart';

class ScheduledLocalLlmProvider implements LlmProvider {
  ScheduledLocalLlmProvider({
    required this.runtime,
    required this.scheduler,
    required this.config,
    this.userRequested = false,
    this.loadBlocker,
  });

  final LocalLlmRuntime runtime;
  final InferenceScheduler scheduler;
  final LlmModelConfig config;

  /// Forwarded to `InferenceScheduler.reserve`. See `SummaryService`.
  final bool userRequested;

  /// Returns why the model must not be loaded right now, or null.
  ///
  /// The case it exists for: a recording in progress on a phone that cannot
  /// hold both models. `reserve` would make room by unloading the recognizer —
  /// mid-recording. Refusing the question is the right trade; recording always
  /// wins.
  final AppFailure? Function()? loadBlocker;

  @override
  String get modelId => config.modelId;

  @override
  bool get isLocal => true;

  @override
  Stream<LlmEvent> stream({
    required String system,
    required List<LlmMessage> messages,
    List<ToolSpec> tools = const [],
    int maxTokens = 512,
  }) async* {
    // Before the load, which costs seconds and may unload the recogniser.
    if (tools.isNotEmpty) throw localToolsUnsupported('Tool calling');
    final provider = await _ready();
    yield* provider.stream(
      system: system,
      messages: messages,
      tools: tools,
      maxTokens: maxTokens,
    );
  }

  @override
  Future<LlmConversation> startConversation({
    required String system,
    List<ToolSpec> tools = const [],
  }) async => throw localToolsUnsupported('A tool-calling conversation');

  Future<LocalLlmProvider> _ready() async {
    if (loadBlocker?.call() case final blocked?) throw blocked;

    final loaded = await scheduler.loadInto(
      ModelSlot.llm,
      config.memoryEstimate(),
      () => runtime.load(config),
      userRequested: userRequested,
      loaded: runtime.holds(config),
    );
    final host = switch (loaded) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };

    return LocalLlmProvider(modelId: config.modelId, host: host);
  }
}
