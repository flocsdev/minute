import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/llm/anthropic/anthropic_provider.dart';
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/core/llm/openai_compatible/openai_compatible_provider.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/features/agent/agent_loop.dart';
import 'package:minute/features/agent/agent_tier.dart';
import 'package:minute/features/agent/ask_step_words.dart';

import '../../support/fake_model_server.dart';

/// Who is asked, for each answer to *Answers from* and each provider.
///
/// The phone here has no memory for a model of its own unless a test gives it
/// some, so that the route which stays on it is no route at all: `null`, and
/// never one of the others.
void main() {
  const address = 'http://192.168.1.20:1234/v1';
  const origin = 'http://192.168.1.20:1234';
  const large = MemoryReading(totalBytes: 8 << 30, availableBytes: 4 << 30);
  late FakeModelServer server;
  setUp(() => server = FakeModelServer());

  Future<ProviderContainer> containerFor(
    Map<String, String> settings, {
    Set<String> keysFor = const {},
    MemoryReading memory = const MemoryReading(
      totalBytes: 4 << 30,
      availableBytes: 1 << 30,
    ),
  }) async {
    for (final origin in keysFor) {
      await server.keyFor(origin).write('sk-test');
    }
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        preferencesProvider.overrideWith(
          (ref) => Stream.value(Preferences(settings)),
        ),
        memoryReadingProvider.overrideWith((ref) async => memory),
        ...server.overrides,
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<ArchiveAsker?> askerFor(
    Map<String, String> settings, {
    Set<String> keysFor = const {},
  }) async {
    final container = await containerFor(settings, keysFor: keysFor);
    final asker = container.listen(archiveAskerProvider, (_, _) {});
    addTearDown(asker.close);
    return container.read(archiveAskerProvider.future);
  }

  Map<String, String> settings(
    OnlineProvider provider, {
    AgentBackend backend = AgentBackend.online,
    String? serverAddress,
    String? model,
  }) => {
    PreferenceKey.agentBackend: backend.stored,
    PreferenceKey.onlineProvider: provider.stored,
    PreferenceKey.serverAddress: ?serverAddress,
    PreferenceKey.modelFor(provider): ?model,
  };

  Future<String> failureFrom(ArchiveAsker? asker) async {
    final events = await asker?.run('When?').toList() ?? const [];
    return (events.single as AgentError).message;
  }

  Future<String> answerFrom(ArchiveAsker? asker) async {
    final events = await asker?.run('When?').toList() ?? const [];
    return (events.single as AgentText).delta;
  }

  group('Automatic', () {
    /// The route, once everything it is decided by has been read.
    Future<OnlineProvider?> routeOf(
      Map<String, String> settings, {
      required MemoryReading memory,
      Set<String> keysFor = const {},
    }) async {
      final container = await containerFor(
        settings,
        keysFor: keysFor,
        memory: memory,
      );
      container.listen(onlineRouteProvider, (_, _) {});
      container.listen(onlineSetupProvider, (_, _) {});
      await pumpEventQueue();
      return container.read(onlineRouteProvider)?.provider;
    }

    const small = MemoryReading(
      totalBytes: 4 << 30,
      availableBytes: 1 << 30,
    );

    test('is the phone, on one that can run a model, whatever is set up',
        () async {
      for (final provider in OnlineProvider.values) {
        expect(
          await routeOf(
            settings(
              provider,
              backend: AgentBackend.automatic,
              serverAddress: address,
              model: 'a-model',
            ),
            memory: large,
            keysFor: {anthropicOrigin, openAiOrigin, openRouterOrigin},
          ),
          isNull,
          reason: provider.label,
        );
      }
    });

    test('is the provider that is set up, on one that cannot', () async {
      for (final provider in OnlineProvider.values) {
        expect(
          await routeOf(
            settings(
              provider,
              backend: AgentBackend.automatic,
              serverAddress: address,
              model: 'a-model',
            ),
            memory: small,
            keysFor: {anthropicOrigin, openAiOrigin, openRouterOrigin},
          ),
          provider,
        );
      }
    });

    test('does not go online half set up, or with another provider', () async {
      for (final (provider, model, serverAddress, keysFor) in [
        // The key of another.
        (OnlineProvider.anthropic, null, address, {openAiOrigin}),
        (OnlineProvider.openAi, 'gpt-5.1', address, {anthropicOrigin}),
        // No model.
        (OnlineProvider.anthropic, null, address, {anthropicOrigin}),
        (OnlineProvider.openAi, null, address, {openAiOrigin}),
        (OnlineProvider.ownServer, null, address, {anthropicOrigin}),
        // No server, and one that may not be used.
        (OnlineProvider.ownServer, 'qwen3', null, {anthropicOrigin}),
        (
          OnlineProvider.ownServer,
          'qwen3',
          'http://api.example.com/v1',
          {anthropicOrigin},
        ),
      ]) {
        server = FakeModelServer();
        expect(
          await routeOf(
            settings(
              provider,
              backend: AgentBackend.automatic,
              serverAddress: serverAddress,
              model: model,
            ),
            memory: small,
            keysFor: keysFor,
          ),
          isNull,
          reason: '$provider $model $serverAddress',
        );
      }
    });

    test('does not leave the phone while its memory is not known', () async {
      final container = ProviderContainer(
        overrides: [
          preferencesProvider.overrideWith(
            (ref) => Stream.value(
              const Preferences({PreferenceKey.anthropicModel: 'a-model'}),
            ),
          ),
          memoryReadingProvider.overrideWith(
            (ref) => Future.delayed(const Duration(hours: 1), () => small),
          ),
          ...server.overrides,
        ],
      );
      addTearDown(container.dispose);
      await server.keyFor(anthropicOrigin).write('sk-test');
      container.listen(onlineSetupProvider, (_, _) {});
      container.listen(onlineRouteProvider, (_, _) {});
      await pumpEventQueue();
      expect(container.read(onlineSetupProvider).isComplete, isTrue);
      expect(container.read(onlineRouteProvider), isNull);
    });
  });

  test('On this phone stays there', () async {
    expect(
      await askerFor(
        settings(
          OnlineProvider.ownServer,
          backend: AgentBackend.local,
          serverAddress: address,
          model: 'qwen3',
        ),
        keysFor: {anthropicOrigin},
      ),
      isNull,
    );
  });

  test('Anthropic answers over its own API, and says when its key is missing',
      () async {
    final asker = await askerFor(
      settings(
        OnlineProvider.anthropic,
        serverAddress: address,
        model: 'claude-opus-5',
      ),
    );
    final provider = (asker as AgentLoop?)?.provider;
    expect(provider, isA<AnthropicProvider>());
    expect((provider as AnthropicProvider?)?.modelId, 'claude-opus-5');
    expect(writtenBy(asker?.provenance ?? ''), 'Written by Anthropic');
    expect(
      await failureFrom(asker),
      'No API key is stored for Anthropic. Add one in Settings, under Ask.',
    );
    expect(server.requests, isEmpty);
  });

  test('OpenAI and OpenRouter are asked at their own address, with their own '
      'key and model', () async {
    for (final (provider, origin, uri, name) in [
      (
        OnlineProvider.openAi,
        openAiOrigin,
        'https://api.openai.com/v1/chat/completions',
        'Written by a-model on OpenAI',
      ),
      (
        OnlineProvider.openRouter,
        openRouterOrigin,
        'https://openrouter.ai/api/v1/chat/completions',
        'Written by a-model on OpenRouter',
      ),
    ]) {
      server.requests.clear();
      await server.keyFor(origin).write('sk-of-$name');
      final asker = await askerFor(
        // The address of the own server is stored, and is not asked.
        settings(provider, serverAddress: address, model: 'a-model'),
      );
      expect(asker?.isOnDevice, isFalse);
      expect(writtenBy(asker?.provenance ?? ''), name);
      expect(await answerFrom(asker), 'On Thursday.');
      final request = server.requests.single;
      expect('${request.uri}', uri);
      expect(request.headers['authorization'], 'Bearer sk-of-$name');
    }
  });

  test('my own server is that server, and its answers say so', () async {
    final asker = await askerFor(
      settings(
        OnlineProvider.ownServer,
        serverAddress: address,
        model: 'qwen3',
      ),
      keysFor: {anthropicOrigin},
    );
    final loop = asker as AgentLoop?;
    expect(loop?.provider, isA<OpenAiCompatibleProvider>());
    expect(loop?.tier, AgentTier.full);
    expect(
      writtenBy(loop?.provenance ?? ''),
      'Written by qwen3 on 192.168.1.20:1234',
    );

    expect(await answerFrom(asker), 'On Thursday.');
    expect('${server.requests.single.uri}', '$address/chat/completions');
  });

  test('settings from before there was one Online option still answer',
      () async {
    final byServer = await askerFor({
      PreferenceKey.agentBackend: 'server',
      PreferenceKey.serverAddress: address,
      PreferenceKey.serverModel: 'qwen3',
    }, keysFor: {origin, anthropicOrigin});
    expect(await answerFrom(byServer), 'On Thursday.');
    expect('${server.requests.single.uri}', '$address/chat/completions');
    expect(server.requests.single.headers['authorization'], 'Bearer sk-test');

    final byAnthropic = await askerFor({
      PreferenceKey.agentBackend: 'anthropic',
      PreferenceKey.anthropicModel: 'claude-opus-5',
      PreferenceKey.serverAddress: address,
      PreferenceKey.serverModel: 'qwen3',
    }, keysFor: {anthropicOrigin});
    final provider = (byAnthropic as AgentLoop?)?.provider;
    expect(provider, isA<AnthropicProvider>());
    expect(provider?.modelId, 'claude-opus-5');
  });

  test('Anthropic without a model that was chosen asks for one, whatever used '
      'to stand in for it', () async {
    server.requests.clear();
    final asker = await askerFor({
      PreferenceKey.agentBackend: 'anthropic',
    }, keysFor: {anthropicOrigin});
    expect(
      await failureFrom(asker),
      'No model is chosen for Anthropic. Choose one in Settings, under Ask.',
    );
    expect(server.requests, isEmpty);
  });

  test('a provider that is not set up says what is missing, and nobody else is '
      'asked', () async {
    for (final (provider, serverAddress, model, says) in [
      (OnlineProvider.ownServer, null, null, 'No server is set'),
      (OnlineProvider.ownServer, address, null, 'No model is chosen'),
      // A backup restored from a phone where somebody edited it.
      (
        OnlineProvider.ownServer,
        'http://api.example.com/v1',
        'qwen3',
        'unencrypted',
      ),
      (
        OnlineProvider.openAi,
        address,
        'gpt-5.1',
        'No API key is stored for OpenAI',
      ),
      (
        OnlineProvider.openRouter,
        address,
        null,
        'No API key is stored for OpenRouter',
      ),
    ]) {
      final asker = await askerFor(
        settings(provider, serverAddress: serverAddress, model: model),
        keysFor: {anthropicOrigin},
      );
      expect(await failureFrom(asker), contains(says));
    }
    expect(server.requests, isEmpty);
  });

  test('a server that is not there is said to be, and nobody else is asked',
      () async {
    server.isDown = true;
    final asker = await askerFor(
      settings(
        OnlineProvider.ownServer,
        serverAddress: address,
        model: 'qwen3',
      ),
      keysFor: {anthropicOrigin},
    );
    expect(
      await failureFrom(asker),
      startsWith('192.168.1.20:1234 did not answer.'),
    );
    expect(server.requests.map((r) => r.uri.host).toSet(), {'192.168.1.20'});
  });
}
