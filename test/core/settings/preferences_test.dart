/// Parsing preferences, and the one rule that matters: nothing here throws.
///
/// A preference row is written by an earlier build, an interrupted migration,
/// or a user on a beta channel who has since rolled back. Every one of those
/// produces a value this build does not recognise, and the correct answer to
/// all of them is the default — not an exception on the launch path.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/core/settings/preferences.dart';
import 'package:minute/core/settings/preferences_store.dart';
import 'package:minute/core/summary_shape.dart';

void main() {
  group('ModelChoice', () {
    test('an absent row is Automatic', () {
      expect(ModelChoice.parse(null), const AutomaticChoice());
    });

    test('the sentinel is Automatic, and so is whitespace', () {
      expect(ModelChoice.parse('auto'), const AutomaticChoice());
      expect(ModelChoice.parse('  auto  '), const AutomaticChoice());
      expect(ModelChoice.parse(''), const AutomaticChoice());
      expect(ModelChoice.parse('   '), const AutomaticChoice());
    });

    test('anything else is a pin, unvalidated', () {
      // Deliberately not checked against the catalog. A pin to a model that has
      // since been deleted, or dropped from a later build, is an ordinary
      // outcome for the selection layer to resolve and report — not a parse
      // error, which would have nowhere useful to be caught.
      expect(
        ModelChoice.parse('parakeet-tdt-0.6b-v3-int8'),
        const PinnedChoice('parakeet-tdt-0.6b-v3-int8'),
      );
      expect(
        ModelChoice.parse('a-model-that-no-longer-exists'),
        const PinnedChoice('a-model-that-no-longer-exists'),
      );
    });

    test('round-trips through its stored form', () {
      for (final choice in const <ModelChoice>[
        AutomaticChoice(),
        PinnedChoice('qwen3-4b-instruct-2507-q4-k-m'),
      ]) {
        expect(ModelChoice.parse(choice.stored), choice);
      }
    });
  });

  group('AgentBackend', () {
    test('an unreadable value is automatic', () {
      for (final raw in [null, '', 'ANTHROPIC', 'openai', 'local ']) {
        expect(
          AgentBackend.parse(raw),
          raw == 'local ' ? AgentBackend.local : AgentBackend.automatic,
          reason: 'parsing "$raw"',
        );
      }
    });

    test('round-trips', () {
      for (final backend in AgentBackend.values) {
        expect(AgentBackend.parse(backend.stored), backend);
      }
    });
  });

  group('Preferences', () {
    test('an empty store is every default', () {
      const prefs = Preferences.empty();
      for (final key in PreferenceKey.all) {
        expect(prefs.choiceFor(key), const AutomaticChoice());
      }
      expect(prefs.agentBackend, AgentBackend.automatic);
      expect(prefs.onlineProvider, OnlineProvider.anthropic);
      for (final provider in OnlineProvider.values) {
        expect(prefs.modelFor(provider), isNull);
      }
      expect(prefs.retainAudio, isFalse);
      expect(prefs.onboardingSeen, isFalse);
    });

    test('a model of the sentinel is none', () {
      // Null here means "whatever AnthropicProvider defaults to", which keeps
      // the default model id in exactly one place.
      expect(
        const Preferences({
          PreferenceKey.anthropicModel: 'auto',
        }).modelFor(OnlineProvider.anthropic),
        isNull,
      );
      expect(
        const Preferences({
          PreferenceKey.anthropicModel: 'claude-opus-5',
        }).modelFor(OnlineProvider.anthropic),
        'claude-opus-5',
      );
    });

    test('each provider has a model of its own', () {
      final prefs = Preferences({
        for (final provider in OnlineProvider.values)
          PreferenceKey.modelFor(provider): 'model-of-${provider.stored}',
      });
      for (final provider in OnlineProvider.values) {
        expect(prefs.modelFor(provider), 'model-of-${provider.stored}');
      }
    });

    group('settings from before there was one Online option', () {
      test('Anthropic is Online, with Anthropic and its model', () {
        const prefs = Preferences({
          PreferenceKey.agentBackend: 'anthropic',
          PreferenceKey.anthropicModel: 'claude-opus-5',
        });
        expect(prefs.agentBackend, AgentBackend.online);
        expect(prefs.onlineProvider, OnlineProvider.anthropic);
        expect(prefs.modelFor(prefs.onlineProvider), 'claude-opus-5');
      });

      test('another server is Online, with that server and its model', () {
        const prefs = Preferences({
          PreferenceKey.agentBackend: ' server ',
          PreferenceKey.serverAddress: 'http://192.168.1.20:1234/v1',
          PreferenceKey.serverModel: 'qwen3-30b',
        });
        expect(prefs.agentBackend, AgentBackend.online);
        expect(prefs.onlineProvider, OnlineProvider.ownServer);
        expect(prefs.serverAddress, 'http://192.168.1.20:1234/v1');
        expect(prefs.modelFor(prefs.onlineProvider), 'qwen3-30b');
      });

      test('a provider chosen since then counts, whatever they say', () {
        const prefs = Preferences({
          PreferenceKey.agentBackend: 'server',
          PreferenceKey.onlineProvider: 'openai',
        });
        expect(prefs.onlineProvider, OnlineProvider.openAi);
      });

      test('a provider this version does not know is the default', () {
        const prefs = Preferences({PreferenceKey.onlineProvider: 'acme'});
        expect(prefs.onlineProvider, OnlineProvider.anthropic);
      });

      test('turning Ask back to the phone keeps which provider it was', () async {
        final store = InMemoryPreferencesStore({
          PreferenceKey.agentBackend: 'server',
        });
        addTearDown(store.dispose);
        await store.putAgentBackend(AgentBackend.local);

        final prefs = await store.read();
        expect(prefs.agentBackend, AgentBackend.local);
        expect(prefs.onlineProvider, OnlineProvider.ownServer);
      });
    });

    test('a flag is only true when it says true', () {
      expect(
        const Preferences({PreferenceKey.retainAudio: 'true'}).retainAudio,
        isTrue,
      );
      for (final raw in ['false', 'TRUE', '1', 'yes', '']) {
        expect(
          Preferences({PreferenceKey.retainAudio: raw}).retainAudio,
          isFalse,
          reason: 'parsing "$raw"',
        );
      }
    });

    test('the summary shape is a name, and anything else is Automatic', () {
      for (final shape in SummaryShape.values) {
        expect(
          Preferences({PreferenceKey.summaryShape: shape.name}).summaryShape,
          shape,
        );
      }
      // `lecture` stands for a shape a later version wrote and this one, after
      // a downgrade, does not know.
      for (final raw in ['auto', '', ' ', 'lecture', 'Meeting']) {
        expect(
          Preferences({PreferenceKey.summaryShape: raw}).summaryShape,
          isNull,
          reason: 'parsing "$raw"',
        );
      }
      expect(const Preferences.empty().summaryShape, isNull);
    });

    test('what an online model is called is kept by its id', () {
      final prefs = Preferences({
        PreferenceKey.onlineModelName('maker/model'): 'Maker: Model',
        PreferenceKey.onlineModelName('unnamed'): ' ',
      });
      expect(prefs.onlineModelName('maker/model'), 'Maker: Model');
      expect(prefs.onlineModelName('unnamed'), isNull);
      expect(prefs.onlineModelName('other'), isNull);
    });

    test('no two keys collide', () {
      expect(PreferenceKey.all.toSet(), hasLength(PreferenceKey.all.length));
    });
  });

  group('InMemoryPreferencesStore', () {
    test('emits the current snapshot before any write', () async {
      final store = InMemoryPreferencesStore({
        PreferenceKey.asrModel: 'sensevoice-small-int8-2025-09-09',
      });
      addTearDown(store.dispose);

      final first = await store.watch().first;
      expect(
        first.choiceFor(PreferenceKey.asrModel),
        const PinnedChoice('sensevoice-small-int8-2025-09-09'),
      );
    });

    test('emits again on every write and removal', () async {
      final store = InMemoryPreferencesStore();
      addTearDown(store.dispose);

      final seen = <ModelChoice>[];
      final sub = store
          .watch()
          .listen((p) => seen.add(p.choiceFor(PreferenceKey.summaryModel)));
      addTearDown(sub.cancel);

      await pumpEventQueue();
      await store.put(PreferenceKey.summaryModel, 'gemma-3-1b-it-q4-k-m');
      await pumpEventQueue();
      await store.remove(PreferenceKey.summaryModel);
      await pumpEventQueue();

      expect(seen, const [
        AutomaticChoice(),
        PinnedChoice('gemma-3-1b-it-q4-k-m'),
        AutomaticChoice(),
      ]);
    });
  });
}
