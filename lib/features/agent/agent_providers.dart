/// The agent's object graph.
///
/// Split out of `bootstrap.dart` rather than added to it. That file is the
/// composition root and was already ~460 lines of capture, cleanup and model
/// wiring; the agent adds the archive repository, five tools, the registry, the
/// tier and the loop. A 600-line DI file that mixes four features
/// stops being the one place to look and becomes the place nobody reads.
///
/// `bootstrap.dart` re-exports this, so the composition root is still one
/// import for consumers. A deliberate departure from the one-bootstrap
/// convention, taken at the point where it earns its keep.
library;

import 'package:dio/dio.dart' show Dio;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/llm/anthropic/anthropic_provider.dart';
import '../../core/llm/api_key_store.dart';
import '../../core/llm/llm_provider.dart' show LlmProvider;
import '../../core/llm/local/local_llm_runtime.dart';
import '../../core/llm/local/scheduled_local_provider.dart';
import '../../core/llm/online_provider.dart';
import '../../core/llm/openai_compatible/openai_compatible_client.dart';
import '../../core/llm/openai_compatible/openai_compatible_provider.dart';
import '../../core/result.dart';
import '../capture/capture_controller.dart';
import '../library/recording.dart' show RecordingSummary;
import 'agent_loop.dart';
import 'agent_tier.dart';
import 'answer_sources.dart';
import 'archive_answerer.dart';
import 'archive_document.dart';
import 'archive_paths.dart';
import 'archive_repository.dart';
import 'ask_threads.dart';
import 'cited_answer.dart';
import 'online_route.dart';
import 'tools/grep_tool.dart';
import 'tools/list_dir_tool.dart';
import 'tools/read_file_tool.dart';
import 'tools/search_tool.dart';
import 'tools/tool_registry.dart';
import 'tools/write_file_tool.dart';

final archiveRepositoryProvider = Provider<ArchiveRepository>(
  (ref) => ArchiveRepository(ref.watch(appDatabaseProvider)),
);

/// Ask's kept threads. Not reachable from any tool — see [AskThreads].
final askThreadRepositoryProvider = Provider<AskThreadRepository>(
  (ref) => DriftAskThreadRepository(ref.watch(appDatabaseProvider)),
);

/// The history list, newest activity first.
final askThreadsProvider = StreamProvider<List<AskThreadSummary>>(
  (ref) => ref.watch(askThreadRepositoryProvider).watchThreads(),
);

/// What the archive's files are called, now and before, for turning a path in an
/// answer back into a recording.
///
/// Read once for as long as a thread is on screen, and again when a recording
/// comes, goes or is renamed.
final archiveNamesProvider = FutureProvider.autoDispose<ArchiveNames>(
  (ref) {
    ref.watch(
      recordingsProvider.select(
        (archive) => Object.hashAll([
          for (final summary in archive.value ?? const <RecordingSummary>[])
            (summary.recording.id, summary.recording.title),
        ]),
      ),
    );
    return ArchiveNames.read(ref.watch(appDatabaseProvider));
  },
  retry: (_, _) => null,
);

/// A recording as the model is shown it, whatever it is called now.
final recordingDocumentProvider = FutureProvider.autoDispose
    .family<ArchiveDocument?, int>((ref, recordingId) async {
      final archive = ref.watch(archiveRepositoryProvider);
      final path = await archive.recordingPath(recordingId);
      return path == null ? null : archive.document(parseArchivePath(path));
    }, retry: (_, _) => null);

/// An answer to look up the sources of, and when it was written.
typedef WrittenAnswer = ({String text, DateTime at});

/// Where the citations of an answer lead. Worked out when the answer is first
/// shown, not when it is drawn.
final answerSourcesProvider = FutureProvider.autoDispose
    .family<AnswerSources, WrittenAnswer>(
      (ref, answer) async => resolveSources(
        CitedAnswer.of(answer.text).citations,
        askedAt: answer.at,
        names: await ref.watch(archiveNamesProvider.future),
        // Watched, so that it is not let go of while it is being rendered.
        documentOf: (id) => ref.watch(recordingDocumentProvider(id).future),
      ),
      retry: (_, _) => null,
    );

/// Every tool that exists, including the one the Ask loop does not get.
///
/// `write_file` is built and tested but deliberately absent from
/// [askToolRegistryProvider]: an agent that writes to the archive while
/// answering a read question is a trust problem for a product whose claim is an
/// honest record. It gets registered when there is a UI that shows what it
/// wrote.
final allToolsProvider = Provider<ToolRegistry>((ref) {
  final archive = ref.watch(archiveRepositoryProvider);
  return ToolRegistry([
    SearchTool(archive),
    GrepTool(archive),
    ReadFileTool(archive),
    ListDirTool(archive),
    WriteFileTool(ref.watch(recordingRepositoryProvider)),
  ]);
});

/// What this device can run.
///
/// Null on a 4 GB device: no local agent at all, and the UI offers keyword
/// search and the online routes instead rather than a worse answer.
final agentTierProvider = Provider<AgentTier?>((ref) {
  final reading = ref.watch(memoryReadingProvider).value;
  if (reading == null) return null;
  return AgentTier.forResidency(reading.tier);
});

/// The tools the loop is actually offered, narrowed to the tier.
final askToolRegistryProvider = Provider<ToolRegistry>((ref) {
  final tier = ref.watch(agentTierProvider);
  final all = ref.watch(allToolsProvider);
  // Without a tier there is no local loop; the full read-only set is still the
  // right answer for an online route.
  final allowed =
      tier?.toolNames ?? const {'search', 'grep', 'read_file', 'list_dir'};
  return all.restrictedTo(allowed);
});

/// Where the key for a provider at an address is kept.
final apiKeyStoreProvider = Provider.family<ApiKeyStore, OnlineEndpoint>(
  (ref, endpoint) => endpoint.provider == OnlineProvider.anthropic
      ? SecureApiKeyStore.anthropic()
      : SecureApiKeyStore.server(endpoint.address.origin),
);

/// Whether there is one. A server at home needs none.
final hasApiKeyProvider = FutureProvider.family<bool, OnlineEndpoint>(
  (ref, endpoint) => ref.watch(apiKeyStoreProvider(endpoint)).hasKey,
);

/// What asks a provider for its models, and all but Anthropic for its answers.
final onlineClientProvider =
    Provider.family<OpenAiCompatibleClient, OnlineEndpoint>(
      (ref, endpoint) => onlineClient(
        endpoint,
        keyStore: ref.watch(apiKeyStoreProvider(endpoint)),
      ),
    );

OpenAiCompatibleClient onlineClient(
  OnlineEndpoint endpoint, {
  required ApiKeyStore keyStore,
  Dio? dio,
}) => OpenAiCompatibleClient(
  address: endpoint.address,
  keyStore: keyStore,
  modelsPath: endpoint.provider.modelsPath,
  nextPageParameter: endpoint.provider.nextPageParameter,
  headersFor: endpoint.provider == OnlineProvider.anthropic
      ? anthropicHeaders
      : OpenAiCompatibleClient.bearer,
  dio: dio,
);

/// How far each provider is set up, the ones that are not in use included.
final onlineSetupOfProvider = Provider.family<OnlineRoute, OnlineProvider>((
  ref,
  provider,
) {
  final (entered, model) = ref.watch(
    preferencesProvider.select(
      (p) => (p.value?.serverAddress, p.value?.modelFor(provider)),
    ),
  );
  final address = provider.addressFrom(entered);
  final hasKey = switch (address?.valueOrNull) {
    final address? =>
      ref.watch(hasApiKeyProvider((provider: provider, address: address))),
    null => null,
  };
  return OnlineRoute(
    provider: provider,
    address: address,
    hasKey: hasKey?.value ?? false,
    model: model,
  );
});

/// What a model is called, by its id: the name its provider gave it when it was
/// chosen, or the id. Asks nobody.
final onlineModelNameProvider = Provider.family<String, String>(
  (ref, id) =>
      ref.watch(
        preferencesProvider.select((p) => p.value?.onlineModelName(id)),
      ) ??
      id,
);

/// The provider that is chosen, whether or not Ask uses it.
final onlineSetupProvider = Provider<OnlineRoute>((ref) {
  final provider = ref.watch(
    preferencesProvider.select((p) => p.value?.onlineProvider),
  );
  return ref.watch(
    onlineSetupOfProvider(provider ?? OnlineProvider.anthropic),
  );
});

/// [onlineSetupProvider], once the settings and the key it is made of have been
/// read. Before that it is the setup of a phone that has neither.
final settledOnlineSetupProvider = FutureProvider<OnlineRoute>((ref) async {
  await ref.watch(preferencesProvider.future);
  if (ref.watch(onlineSetupProvider).endpoint case final endpoint?) {
    await ref.watch(hasApiKeyProvider(endpoint).future);
  }
  return ref.watch(onlineSetupProvider);
});

/// Whether this phone has too little memory to answer by itself. False until
/// that is known: a question must not leave because the phone was slow to say.
final phoneCannotAnswerProvider = Provider<bool>(
  (ref) =>
      ref.watch(memoryReadingProvider).hasValue &&
      ref.watch(agentTierProvider) == null,
);

/// The online route in use, or null when questions are answered on this phone.
///
/// The one place that reads the setting. What Ask does, what Settings shows and
/// what Privacy admits to all come from here, so they cannot differ.
final onlineRouteProvider = Provider<OnlineRoute?>((ref) {
  final backend = ref.watch(
    preferencesProvider.select((p) => p.value?.agentBackend),
  );
  switch (backend ?? AgentBackend.automatic) {
    case AgentBackend.local:
      return null;
    // Half set up too: chosen outright, it is what fails.
    case AgentBackend.online:
      return ref.watch(onlineSetupProvider);
    case AgentBackend.automatic:
      if (!ref.watch(phoneCannotAnswerProvider)) return null;
      final setup = ref.watch(onlineSetupProvider);
      return setup.isComplete ? setup : null;
  }
});

/// What answers a question: the agent loop over an online provider, or one
/// search and one answer on this device.
///
/// **The local route is not the agent loop.** That is the pre-registered
/// degradation in `docs/eng/07-testing.md` §4.4, taken because the loop failed
/// before it could be measured: small models write tool calls in their own
/// trained dialects and the loop shows them to the user as the answer.
/// `ArchiveAnswerer` asks the model for nothing it can get wrong that way. The
/// local tier has no tool calling at all now
/// (`docs/eng/16-litert-lm-plan.md`, D3).
final archiveAskerProvider = FutureProvider<ArchiveAsker?>((ref) async {
  // Waited for, all that the route below is decided by: it takes what is there,
  // and before that has been read it is the way of a phone without a setting.
  final prefs = await ref.watch(preferencesProvider.future);
  if (prefs.agentBackend == AgentBackend.automatic) {
    await ref.watch(memoryReadingProvider.future);
  }
  if (prefs.agentBackend != AgentBackend.local) {
    await ref.watch(settledOnlineSetupProvider.future);
  }
  final tier = ref.watch(agentTierProvider);

  if (ref.watch(onlineRouteProvider) case final route?) {
    return AgentLoop(
      provider: ref.watch(onlineModelProvider),
      registry: ref.watch(askToolRegistryProvider),
      // An online run on a 4 GB device still needs a shape; the full tier is
      // right, because the constraint that produced `limited` was local memory
      // and there is no local model here.
      tier: tier ?? AgentTier.full,
      onlineWriter: route.writer,
    );
  }

  if (tier == null) return null;

  final selection = await ref.watch(selectedModel(ModelRole.agent));
  final spec = selection.spec;
  final path = await ref.watch(modelPathProvider(ModelRole.agent).future);
  if (spec == null || path == null) return null;

  final scheduler = await ref.watch(inferenceReadyProvider.future);
  final config = LlmModelConfig.forSpec(
    spec,
    modelPath: path,
    tier: scheduler.tier,
  );

  return ArchiveAnswerer(
    provider: ScheduledLocalLlmProvider(
      runtime: ref.watch(localLlmRuntimeProvider),
      scheduler: scheduler,
      config: config,
      userRequested: selection.isUserPinned,
      // On every tier: one model at a time (`InferenceScheduler.reserve`).
      // The scheduler would refuse anyway; this says why in Ask's words.
      loadBlocker: () =>
          ref.read(captureControllerProvider) is RecordCapturing
          ? const AppFailure(
              FailureKind.outOfMemory,
              'Minute does not answer questions while it records. Ask again '
              'when the recording has stopped.',
            )
          : null,
    ),
    archive: ref.watch(archiveRepositoryProvider),
    gate: scheduler.streamWithLlm,
    contextBudgetChars: archiveContextBudgetChars(config.contextTokens),
    // Null without the search model, and then Ask is keyword search alone.
    semantic: await ref.watch(semanticRetrieverProvider.future),
  );
});

/// The model behind [onlineSetupProvider].
///
/// Given even when something is missing. Its own failure names what, which is
/// what a user who chose it needs to hear: quietly answering locally instead
/// would look like it worked.
final onlineModelProvider = Provider<LlmProvider>((ref) {
  final route = ref.watch(onlineSetupProvider);
  final endpoint = route.endpoint;
  final model = route.model;
  if (endpoint != null &&
      model != null &&
      route.provider == OnlineProvider.anthropic) {
    return AnthropicProvider(
      keyStore: ref.watch(apiKeyStoreProvider(endpoint)),
      modelId: model,
    );
  }
  return OpenAiCompatibleProvider(
    server: switch (route.ready) {
      Ok(:final value) => Ok(ref.watch(onlineClientProvider(value))),
      Err(:final failure) => Err(failure),
    },
    modelId: model ?? '',
  );
});

/// How many characters of excerpts the answer prompt carries.
///
/// **Latency is the binding constraint, not the window.** Every character here
/// is read before the first word of the answer, and a phone without a usable
/// GPU reads 121–128 tok/s (Galaxy S23, both catalog models on the CPU). So the
/// budget is capped at ~1,700 tokens, about fourteen seconds there, which holds
/// the eight hits and three recent summaries the answerer gathers.
///
/// Three characters per token, deliberately pessimistic: transcribed speech
/// tokenizes worse than prose, and an answer that runs over the window fails.
int archiveContextBudgetChars(int contextTokens) {
  const reservedTokens = 350 + 150 + 400;
  const latencyCapChars = 5000;
  final windowChars = (contextTokens - reservedTokens) * 3;
  return windowChars.clamp(2000, latencyCapChars);
}
