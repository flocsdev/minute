import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart' show onlineSummaryTroubleProvider;
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/result.dart';
import 'package:minute/core/settings/preferences.dart';
import 'package:minute/core/settings/preferences_store.dart';
import 'package:minute/features/settings/ui/online_model_screen.dart';
import 'package:minute/features/settings/ui/privacy_screen.dart';
import 'package:minute/features/settings/ui/settings_parts.dart';
import 'package:minute/features/settings/ui/settings_screen.dart';

import '../../support/fake_model_server.dart';
import 'settings_fixtures.dart';

/// *Online summaries* in Settings and on the Online model screen, and what those
/// and Privacy say is sent.
void main() {
  /// Written out once more here, so that leaving something out of it is seen.
  String sentTo(String recipient) =>
      'The whole transcript of every recording is sent to $recipient, with its '
      'name and date, its summary, your note and the names you gave its '
      'speakers.';

  late FakeModelServer server;
  late InMemoryPreferencesStore store;
  setUp(() => server = FakeModelServer(models: ['gpt-5.1']));

  Future<void> pump(
    WidgetTester tester, {
    bool on = false,
    bool hasKey = true,
    OnlineProvider provider = OnlineProvider.openAi,
    String? model = 'gpt-5.1',
    String? serverAddress,
    AgentBackend ask = AgentBackend.local,
    Widget home = const SettingsScreen(),
    double textScale = 1,
    int ram = 8 * gb,
  }) async {
    if (hasKey) {
      await server.keyFor(openAiOrigin).write('sk-test');
      await server.keyFor(openRouterOrigin).write('sk-test');
    }
    store = InMemoryPreferencesStore({
      if (on) PreferenceKey.onlineSummaries: 'true',
      PreferenceKey.agentBackend: ask.stored,
      PreferenceKey.onlineProvider: provider.stored,
      PreferenceKey.serverAddress: ?serverAddress,
      PreferenceKey.modelFor(provider): ?model,
    });
    addTearDown(store.dispose);
    await pumpSettings(
      tester,
      settingsState(statuses: [present(lfm25_1_2b)], totalRamBytes: ram),
      store: store,
      server: server,
      home: home,
      textScale: textScale,
    );
  }

  final summaries = find.byWidgetPredicate(
    (w) => w is ModeRow && w.label == 'Online summaries',
  );
  ModeRow row(WidgetTester tester) => tester.widget<ModeRow>(summaries);

  Future<void> choose(WidgetTester tester, String title) async {
    await tester.tap(find.text('Online summaries'));
    await tester.pumpAndSettle();
    await tester.tap(inSheet(find.text(title)));
    await tester.pumpAndSettle();
  }

  testWidgets('is off, and turned on only by choosing it, over what is sent', (
    tester,
  ) async {
    await pump(tester);
    expect(row(tester).answer, 'Off');
    expect(row(tester).note, isNull);
    expect(find.text('Nothing is uploaded'), findsOneWidget);
    expect(find.text('Online model'), findsNothing);

    await tester.tap(find.text('Online summaries'));
    await tester.pumpAndSettle();
    expect(
      inSheet(find.textContaining(sentTo('OpenAI (api.openai.com)'))),
      findsOneWidget,
    );
    await tester.tap(inSheet(find.text('On')));
    await tester.pumpAndSettle();

    expect((await store.read()).onlineSummaries, isTrue);
    expect((await store.read()).agentBackend, AgentBackend.local);
    expect(row(tester).answer, 'On');
    expect(
      row(tester).note,
      '${sentTo('OpenAI (api.openai.com)')} Audio never is.',
    );
    expect(find.text('One exception is on'), findsOneWidget);
    expect(find.text('Online model'), findsOneWidget);

    await choose(tester, 'Off');
    expect((await store.read()).onlineSummaries, isFalse);
    expect(row(tester).answer, 'Off');
    expect(server.requests, isEmpty);
  });

  testWidgets('says what is missing, and leads to it', (tester) async {
    await pump(tester, hasKey: false);
    expect(row(tester).answer, 'Off');
    expect(
      row(tester).note,
      'Needs the online model. No API key is stored for OpenAI.',
    );
    await tester.tap(find.text('Online summaries'));
    await tester.pumpAndSettle();
    expect(find.byType(OnlineModelScreen), findsOneWidget);
    expect((await store.read()).onlineSummaries, isFalse);

    // There the same row asks for it.
    await tester.tap(summaries);
    await tester.pumpAndSettle();
    expect(inSheet(find.text('OpenAI API key')), findsOneWidget);
  });

  testWidgets('on and no longer set up, it says nothing is sent, and can still '
      'be turned off', (tester) async {
    await pump(tester, on: true, hasKey: false);
    expect(row(tester).answer, 'On');
    expect(
      row(tester).note,
      'Nothing is sent, because the online model is not set up. '
      'No API key is stored for OpenAI.',
    );
    expect(find.text('Nothing is uploaded'), findsOneWidget);
    expect(find.text('Set up the online model'), findsOneWidget);
    await choose(tester, 'Off');
    expect((await store.read()).onlineSummaries, isFalse);
  });

  testWidgets('turning Ask online leaves it off', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Answers from'));
    await tester.pumpAndSettle();
    await tester.tap(inSheet(find.text('Online')));
    await tester.pumpAndSettle();
    expect((await store.read()).agentBackend, AgentBackend.online);
    expect((await store.read()).onlineSummaries, isFalse);
    expect(row(tester).answer, 'Off');
  });

  testWidgets('Ask on the phone no longer claims that nothing leaves it', (
    tester,
  ) async {
    await pump(tester, on: true);
    await tester.tap(find.text('Answers from'));
    await tester.pumpAndSettle();
    expect(
      inSheet(find.textContaining('Nothing leaves the phone')),
      findsNothing,
    );
    expect(
      inSheet(find.textContaining('Transcripts are still sent to OpenAI')),
      findsOneWidget,
    );
  });

  testWidgets('a phone that cannot write one is told what Off means', (
    tester,
  ) async {
    await pump(tester, ram: 4 * gb);
    await tester.tap(find.text('Online summaries'));
    await tester.pumpAndSettle();
    expect(inSheet(find.textContaining('the summary waits')), findsOneWidget);
    expect(
      inSheet(find.textContaining('This phone cannot write one itself')),
      findsOneWidget,
    );
  });

  group('the phone wrote the last one, because the online model refused', () {
    const refusal = AppFailure(
      FailureKind.needsSetup,
      'api.openai.com did not accept the API key. Replace it in Settings, under '
      'Ask.',
    );
    const says =
        'The last summary was written on this phone instead. api.openai.com '
        'did not accept the API key. Replace it in Settings, under Ask.';

    ProviderContainer containerOf(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(ModeRow).first));

    testWidgets('it says so before who is sent what', (tester) async {
      await pump(tester, on: true);
      final container = containerOf(tester);
      container.read(onlineSummaryTroubleProvider.notifier).heard(refusal);
      await tester.pumpAndSettle();
      expect(row(tester).answer, 'On');
      expect(
        row(tester).note,
        '$says ${sentTo('OpenAI (api.openai.com)')} Audio never is.',
      );
      // Until the next one succeeds.
      container.read(onlineSummaryTroubleProvider.notifier).heard(null);
      await tester.pumpAndSettle();
      expect(row(tester).note, startsWith('The whole transcript'));
    });

    testWidgets('it says only that beside the setup, until another key is '
        'stored', (tester) async {
      await pump(tester, on: true, home: const OnlineModelScreen());
      expect(row(tester).note, isNull);
      containerOf(
        tester,
      ).read(onlineSummaryTroubleProvider.notifier).heard(refusal);
      await tester.pumpAndSettle();
      expect(row(tester).note, says);

      await tester.tap(find.text('API key'));
      await tester.pumpAndSettle();
      await tester.enterText(inSheet(find.byType(EditableText)), 'sk-new');
      await tester.pump();
      await tester.tap(inSheet(find.text('Save')));
      await tester.pumpAndSettle();
      expect(row(tester).note, isNull);
    });

    testWidgets('it is over when it is turned off', (tester) async {
      await pump(tester, on: true);
      containerOf(
        tester,
      ).read(onlineSummaryTroubleProvider.notifier).heard(refusal);
      await tester.pumpAndSettle();
      await choose(tester, 'Off');
      expect(row(tester).note, isNull);
      await choose(tester, 'On');
      expect(row(tester).note, startsWith('The whole transcript'));
    });
  });

  group('another recipient turns it off, and the row says so', () {
    Future<void> chooseProvider(WidgetTester tester, String name) async {
      await tester.tap(find.text('Provider'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text(name)));
      await tester.pumpAndSettle();
    }

    testWidgets('a provider that is not set up yet', (tester) async {
      await pump(tester, on: true, home: const OnlineModelScreen());
      await chooseProvider(tester, 'OpenRouter');
      expect((await store.read()).onlineSummaries, isFalse);
      expect(row(tester).answer, 'Off');
      expect(
        row(tester).note,
        'Turned off, because the provider changed. No model is chosen for '
        'OpenRouter.',
      );
    });

    testWidgets('one that is, until it is turned on again', (tester) async {
      await pump(tester, on: true, home: const OnlineModelScreen());
      await store.put(
        PreferenceKey.modelFor(OnlineProvider.openRouter),
        'acme/large',
      );
      await chooseProvider(tester, 'OpenRouter');
      expect(
        row(tester).note,
        'Turned off, because the provider changed. Turn it on again to have '
        'OpenRouter write summaries.',
      );
      await tester.ensureVisible(summaries);
      await choose(tester, 'On');
      expect((await store.read()).onlineSummaries, isTrue);
      expect(row(tester).answer, 'On');
      await choose(tester, 'Off');
      expect(row(tester).note, isNull);
    });

    testWidgets('another address of the own server', (tester) async {
      await pump(
        tester,
        on: true,
        provider: OnlineProvider.ownServer,
        serverAddress: 'http://192.168.1.20:1234/v1',
        home: const OnlineModelScreen(),
      );
      await tester.tap(find.text('Server'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(EditableText),
        'http://192.168.1.21:1234/v1',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect((await store.read()).onlineSummaries, isFalse);
      expect(
        row(tester).note,
        startsWith('Turned off, because the server address changed.'),
      );
    });

    testWidgets('and in Settings the row says it as well', (tester) async {
      await pump(tester, on: true);
      await tester.tap(find.text('Online model'));
      await tester.pumpAndSettle();
      await chooseProvider(tester, 'OpenRouter');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(OnlineModelScreen), findsNothing);
      expect(row(tester).note, startsWith('Turned off, because'));
    });
  });

  group('the Online model screen', () {
    testWidgets('says who is sent what, for each use of it', (tester) async {
      for (final (ask, on, says) in [
        (AgentBackend.local, false, 'Summaries are written on this phone.'),
        (
          AgentBackend.local,
          true,
          'Ask answers on this phone. ${sentTo('OpenAI (api.openai.com)')} '
              'Audio never is.',
        ),
        (
          AgentBackend.online,
          true,
          'Your questions, and the transcript excerpts that answer them, are '
              'sent to OpenAI. ${sentTo('OpenAI (api.openai.com)')} Audio '
              'never is.',
        ),
        (AgentBackend.online, false, 'Summaries are written on this phone.'),
      ]) {
        await pump(tester, ask: ask, on: on, home: const OnlineModelScreen());
        expect(find.textContaining(says), findsOneWidget, reason: '$ask $on');
        expect(summaries, findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('Privacy', () {
    testWidgets('states whole transcripts while they are sent', (tester) async {
      await pump(tester, on: true, home: const PrivacyScreen());
      expect(
        find.textContaining(sentTo('OpenAI (api.openai.com)')),
        findsOneWidget,
      );
      expect(find.textContaining('Audio never is.'), findsOneWidget);
      expect(find.textContaining('Your questions, and'), findsNothing);
      expect(
        find.textContaining(
          'Transcripts, and what is kept with them, are sent to OpenAI',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Nothing is uploaded'), findsNothing);

      await tester.tap(find.text('Stop writing summaries online'));
      await tester.pumpAndSettle();
      expect((await store.read()).onlineSummaries, isFalse);
      expect(
        find.textContaining('Summaries are written on this phone.'),
        findsOneWidget,
      );
      expect(find.text('Stop writing summaries online'), findsNothing);
    });

    testWidgets('names both when Ask is online too', (tester) async {
      await pump(
        tester,
        on: true,
        ask: AgentBackend.online,
        home: const PrivacyScreen(),
      );
      expect(find.textContaining('Your questions, and'), findsOneWidget);
      expect(find.textContaining('The whole transcript of'), findsOneWidget);
    });

    testWidgets('says that OpenRouter passes them on, and what is not known '
        'of a server', (tester) async {
      await pump(
        tester,
        on: true,
        provider: OnlineProvider.openRouter,
        home: const PrivacyScreen(),
      );
      expect(find.textContaining('OpenRouter passes them on'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await pump(
        tester,
        on: true,
        provider: OnlineProvider.ownServer,
        serverAddress: 'http://192.168.1.20:1234/v1',
        home: const PrivacyScreen(),
      );
      expect(
        find.textContaining('of every recording is sent to 192.168.1.20:1234'),
        findsOneWidget,
      );
      expect(find.textContaining('does not encrypt'), findsOneWidget);
    });

    testWidgets('says why nothing is sent when it is on and cannot be', (
      tester,
    ) async {
      await pump(tester, on: true, model: null, home: const PrivacyScreen());
      expect(
        find.textContaining('Off, because no model is chosen for OpenAI.'),
        findsOneWidget,
      );
    });

    testWidgets('removing the key turns it off', (tester) async {
      await pump(tester, on: true, home: const PrivacyScreen());
      await tester.tap(find.text('Remove OpenAI key'));
      await tester.pumpAndSettle();
      expect((await store.read()).onlineSummaries, isFalse);
    });
  });

  testWidgets('holds at 2.0x text, in every state', (tester) async {
    for (final (on, hasKey) in [
      (false, true),
      (true, true),
      (true, false),
      (false, false),
    ]) {
      for (final home in const <Widget>[
        SettingsScreen(),
        OnlineModelScreen(),
      ]) {
        await pump(tester, on: on, hasKey: hasKey, home: home, textScale: 2);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}
