import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/settings/preferences.dart';
import 'package:minute/core/settings/preferences_store.dart';
import 'package:minute/features/settings/ui/online_model_screen.dart';
import 'package:minute/features/settings/ui/privacy_screen.dart';
import 'package:minute/features/settings/ui/settings_parts.dart';
import 'package:minute/features/settings/ui/settings_screen.dart';
import 'package:minute/shared/widgets/surfaces.dart';

import '../../support/fake_model_server.dart';
import 'settings_fixtures.dart';

/// Setting up the online model for Ask, and what Privacy says of it afterwards.
void main() {
  const address = 'http://192.168.1.20:1234/v1';
  const origin = 'http://192.168.1.20:1234';
  const host = '192.168.1.20:1234';

  late FakeModelServer server;
  late InMemoryPreferencesStore store;

  setUp(() => server = FakeModelServer(models: ['gemma-4', 'qwen3-30b']));

  /// The screen on a phone where Ask goes online. [hasKey] is one for Anthropic.
  Future<void> pump(
    WidgetTester tester, {
    OnlineProvider provider = OnlineProvider.ownServer,
    String? serverAddress,
    String? model,
    AgentBackend backend = AgentBackend.online,
    bool hasKey = false,
    Widget home = const OnlineModelScreen(),
    double textScale = 1,
    int ram = 8 * gb,
  }) async {
    store = InMemoryPreferencesStore({
      PreferenceKey.agentBackend: backend.stored,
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
      hasKey: hasKey,
      home: home,
      textScale: textScale,
    );
  }

  ModeRow row(WidgetTester tester, String label) => tester.widget<ModeRow>(
    find.byWidgetPredicate((w) => w is ModeRow && w.label == label),
  );

  /// The way to the screen, in Settings.
  String? answerOfRow(WidgetTester tester) => tester
      .widget<SettingsNavRow>(
        find.byWidgetPredicate(
          (w) => w is SettingsNavRow && w.label == 'Online model',
        ),
      )
      .answer;

  Future<void> open(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> typeAddress(WidgetTester tester, String typed) async {
    await tester.enterText(inSheet(find.byType(TextField)), typed);
    await tester.pump();
    await tester.tap(inSheet(find.text('Check')));
    await tester.pumpAndSettle();
  }

  group('where answers come from', () {
    testWidgets('is one of three, and Online leads to what it needs', (
      tester,
    ) async {
      await pump(
        tester,
        provider: OnlineProvider.anthropic,
        backend: AgentBackend.automatic,
        home: const SettingsScreen(),
      );
      expect(row(tester, 'Answers from').answer, 'Automatic, now on this phone');
      expect(find.text('Online model'), findsNothing);

      await open(tester, 'Answers from');
      expect(
        [
          for (final choice in tester.widgetList<SheetChoice>(
            inSheet(find.byType(SheetChoice)),
          ))
            choice.title,
        ],
        ['Automatic', 'On this phone', 'Online'],
      );
      await tester.tap(inSheet(find.text('Online')));
      await tester.pumpAndSettle();

      expect((await store.read()).agentBackend, AgentBackend.online);
      expect(find.byType(OnlineModelScreen), findsOneWidget);
      expect(row(tester, 'Provider').answer, 'Anthropic');
      expect(row(tester, 'API key').answer, 'Not stored');
      expect(row(tester, 'Model').answer, 'Not chosen');
      expect(find.text('Server'), findsNothing);
      expect(find.textContaining('Once this is set up'), findsOneWidget);
      expect(find.text('Check'), findsNothing, reason: 'nothing to ask yet');

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(row(tester, 'Answers from').answer, 'Online');
      expect(row(tester, 'Answers from').note, contains('is not set up'));
      expect(answerOfRow(tester), 'Anthropic, not set up');
      expect(server.requests, isEmpty);
    });

    testWidgets('Online stays in Settings when it is set up already', (
      tester,
    ) async {
      await pump(
        tester,
        serverAddress: address,
        model: 'qwen3-30b',
        backend: AgentBackend.local,
        home: const SettingsScreen(),
      );
      expect(find.text('Online model'), findsNothing);
      await open(tester, 'Answers from');
      expect(inSheet(find.textContaining('are sent to $host')), findsOneWidget);
      await tester.tap(inSheet(find.text('Online')));
      await tester.pumpAndSettle();
      expect(find.byType(OnlineModelScreen), findsNothing);
      expect(row(tester, 'Answers from').note, contains(host));
      expect(answerOfRow(tester), 'qwen3-30b, $host');
      expect(find.text('One exception is on'), findsOneWidget);
      // Opening Settings asks nobody.
      expect(server.requests, isEmpty);
    });

    testWidgets('Automatic on a phone that cannot answer asks for the rest, '
        'and uses it', (tester) async {
      await pump(
        tester,
        provider: OnlineProvider.anthropic,
        backend: AgentBackend.automatic,
        home: const SettingsScreen(),
        ram: 4 * gb,
      );
      server.listing = _listing;
      expect(row(tester, 'Answers from').answer, 'Automatic');
      expect(row(tester, 'Answers from').note, contains('too little memory'));
      expect(find.text('Nothing is uploaded'), findsOneWidget);

      await open(tester, 'Online model');
      expect(find.textContaining('Once this is set up'), findsOneWidget);
      await open(tester, 'API key');
      await tester.enterText(inSheet(find.byType(TextField)), 'sk-ant-test');
      await tester.pump();
      await tester.tap(inSheet(find.text('Save')));
      await tester.pumpAndSettle();
      // No model is assumed.
      expect(find.textContaining('Once this is set up'), findsOneWidget);
      await open(tester, 'Choose a model');
      await tester.tap(inSheet(find.text('Model Large 3')));
      await tester.pumpAndSettle();
      expect(find.textContaining('are sent to Anthropic'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(row(tester, 'Answers from').answer, 'Automatic, now online');
      expect(find.text('One exception is on'), findsOneWidget);
    });
  });

  group('the provider', () {
    testWidgets('is one of four, and only my own server has an address', (
      tester,
    ) async {
      await pump(tester, provider: OnlineProvider.anthropic, hasKey: true);
      await open(tester, 'Provider');
      expect(
        [
          for (final choice in tester.widgetList<SheetChoice>(
            inSheet(find.byType(SheetChoice)),
          ))
            (choice.title, choice.extra),
        ],
        [
          ('Anthropic', 'API key stored'),
          ('OpenAI', null),
          ('OpenRouter', null),
          ('My own server', null),
        ],
      );
      await tester.tap(inSheet(find.text('OpenAI')));
      await tester.pumpAndSettle();
      expect(row(tester, 'Provider').answer, 'OpenAI');
      expect(row(tester, 'API key').answer, 'Not stored');
      expect(row(tester, 'API key').note, 'Add the one OpenAI gave you');
      expect(row(tester, 'Model').answer, 'Not chosen');
      expect(find.text('Server'), findsNothing);

      await open(tester, 'Provider');
      await tester.tap(inSheet(find.text('My own server')));
      await tester.pumpAndSettle();
      expect(row(tester, 'Server').answer, 'Not set');
      expect(row(tester, 'API key').note, 'Only if the server asks for one');
      // Anthropic, as the screen opened, and nobody by being chosen.
      expect(server.requests.single.uri.host, 'api.anthropic.com');
    });

    testWidgets('that was set up before is found as it was left', (
      tester,
    ) async {
      server.models = ['gpt-5.1', 'gpt-5.1-mini'];
      await pump(tester, provider: OnlineProvider.openAi);
      await open(tester, 'API key');
      expect(
        inSheet(find.textContaining('Sent to api.openai.com and nowhere else')),
        findsOneWidget,
      );
      await tester.enterText(inSheet(find.byType(TextField)), 'sk-test');
      await tester.pump();
      await tester.tap(inSheet(find.text('Save')));
      await tester.pumpAndSettle();
      expect(find.text('Reachable, 2 models'), findsOneWidget);
      expect(
        '${server.requests.single.uri}',
        'https://api.openai.com/v1/models',
      );
      await open(tester, 'Choose a model');
      await tester.tap(inSheet(find.text('gpt-5.1')));
      await tester.pumpAndSettle();
      expect(find.text('Check again'), findsOneWidget);

      await open(tester, 'Provider');
      await tester.tap(inSheet(find.text('OpenRouter')));
      await tester.pumpAndSettle();
      expect(row(tester, 'API key').answer, 'Not stored');
      expect(row(tester, 'Model').answer, 'Not chosen');
      expect(find.text('Reachable, 2 models'), findsNothing);

      await open(tester, 'Provider');
      await tester.tap(inSheet(find.text('OpenAI')));
      await tester.pumpAndSettle();
      expect(row(tester, 'API key').answer, 'Stored');
      expect(row(tester, 'Model').answer, 'gpt-5.1');
      expect(find.text('Not checked yet'), findsOneWidget);
      expect(await server.keyFor(openAiOrigin).read(), 'sk-test');
    });

    testWidgets('without its key asks for that first', (tester) async {
      await pump(tester, provider: OnlineProvider.openRouter);
      await open(tester, 'Model');
      expect(inSheet(find.text('OpenRouter API key')), findsOneWidget);
      expect(server.requests, isEmpty);
    });

    testWidgets('says that a key is wrong, OpenRouter included', (
      tester,
    ) async {
      server.wantedKey = 'sk-right';
      for (final (provider, origin, uri, header) in [
        (
          OnlineProvider.anthropic,
          anthropicOrigin,
          'https://api.anthropic.com/v1/models',
          'x-api-key',
        ),
        (
          OnlineProvider.openRouter,
          openRouterOrigin,
          // Its `models` answers anybody.
          'https://openrouter.ai/api/v1/models/user',
          'authorization',
        ),
      ]) {
        server.requests.clear();
        await server.keyFor(origin).write('sk-wrong');
        await tester.pumpWidget(const SizedBox());
        await pump(tester, provider: provider);
        expect(
          find.textContaining('did not accept the API key'),
          findsOneWidget,
          reason: provider.label,
        );
        expect('${server.requests.single.uri}', uri);
        expect(server.requests.single.headers[header], contains('sk-wrong'));
      }
    });

    testWidgets('is asked for its models as the screen opens and on Check, and '
        'at no other time', (tester) async {
      server.listing = _listing;
      await pump(tester, provider: OnlineProvider.anthropic, hasKey: true);
      expect(find.text('Reachable, 3 models'), findsOneWidget);
      expect(server.requests, hasLength(1));
      expect(row(tester, 'Model').answer, 'Not chosen');

      await open(tester, 'Choose a model');
      await tester.tap(inSheet(find.text('Model Large 3')));
      await tester.pumpAndSettle();
      expect(
        (await store.read()).modelFor(OnlineProvider.anthropic),
        'model-large-3',
      );
      expect(row(tester, 'Model').answer, 'Model Large 3');
      expect(server.requests, hasLength(1), reason: 'it was here already');

      await open(tester, 'Check again');
      expect(server.requests, hasLength(2));
    });
  });

  group('the models of a provider', () {
    List<(String, String?, String?)> shown(WidgetTester tester) => [
      for (final choice in tester.widgetList<SheetChoice>(
        inSheet(find.byType(SheetChoice)),
      ))
        (choice.title, choice.detail, choice.trailing),
    ];

    testWidgets('are all there, the newest first, by name, id and date', (
      tester,
    ) async {
      server.listing = _listing;
      await pump(tester, provider: OnlineProvider.anthropic, hasKey: true);
      await open(tester, 'Model');
      expect(shown(tester), [
        ('Model Large 3', 'model-large-3', '21 Sep 2025'),
        ('Model Small 3', 'model-small-3', '2 Aug 2025'),
        ('Model Large 2', 'model-large-2', '30 Dec 2024'),
      ]);
      expect(inSheet(find.text('NEWEST FIRST')), findsOneWidget);
      expect(inSheet(find.text('CHOSEN')), findsNothing);
    });

    testWidgets('keep the chosen one on top, whatever is searched for', (
      tester,
    ) async {
      server.listing = _listing;
      await pump(
        tester,
        provider: OnlineProvider.anthropic,
        hasKey: true,
        model: 'model-large-2',
      );
      await open(tester, 'Model');
      expect(shown(tester).first.$1, 'Model Large 2');
      expect(shown(tester), hasLength(3));
      expect(
        tester
            .widgetList<SheetChoice>(inSheet(find.byType(SheetChoice)))
            .map((choice) => choice.selected),
        [true, false, false],
      );

      // In the name and in the id, in any order.
      await tester.enterText(inSheet(find.byType(TextField)), '3 small');
      await tester.pump();
      expect(shown(tester).map((choice) => choice.$1), [
        'Model Large 2',
        'Model Small 3',
        'Use “3 small”',
      ]);

      await tester.enterText(inSheet(find.byType(TextField)), 'nothing');
      await tester.pump();
      expect(
        inSheet(find.text('No model in the list matches “nothing”.')),
        findsOneWidget,
      );
      expect(shown(tester).first.$1, 'Model Large 2');
    });

    testWidgets('a search is not taken for an id by the key on the keyboard', (
      tester,
    ) async {
      server.listing = _listing;
      await pump(tester, provider: OnlineProvider.anthropic, hasKey: true);
      await open(tester, 'Model');
      await tester.enterText(inSheet(find.byType(TextField)), 'large');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect((await store.read()).modelFor(OnlineProvider.anthropic), isNull);

      await tester.enterText(inSheet(find.byType(TextField)), 'model-large-3');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(row(tester, 'Model').answer, 'Model Large 3');
    });

    testWidgets('newer than the chosen one are counted, and the newest has '
        'none', (tester) async {
      server.listing = _listing;
      for (final (chosen, note) in [
        ('model-large-2', '2 newer models'),
        ('model-small-3', '1 newer model'),
        ('model-large-3', null),
      ]) {
        await pump(
          tester,
          provider: OnlineProvider.anthropic,
          hasKey: true,
          model: chosen,
        );
        expect(row(tester, 'Model').note, note, reason: chosen);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('on OpenRouter are counted by the maker of the chosen one', (
      tester,
    ) async {
      server.listing = [
        for (final (index, id) in [
          'other/huge',
          'acme/large-4',
          '~acme/large-latest',
          'acme/large-3',
          'other/big',
          'acme/large-2',
        ].indexed)
          {
            'id': id,
            'created': 1790000000 - index * 86400,
            'supported_parameters': const ['tools'],
          },
      ];
      await server.keyFor(openRouterOrigin).write('sk-test');
      for (final (chosen, note) in [
        ('acme/large-2', '2 newer models from acme'),
        ('acme/large-3', '1 newer model from acme'),
        // Others are newer, and none of them is Acme's.
        ('acme/large-4', null),
        ('~acme/large-latest', null),
      ]) {
        await pump(tester, provider: OnlineProvider.openRouter, model: chosen);
        expect(row(tester, 'Model').note, note, reason: chosen);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('that lack the chosen one say so, and what to do', (
      tester,
    ) async {
      server.listing = _listing;
      await pump(
        tester,
        provider: OnlineProvider.anthropic,
        hasKey: true,
        model: 'model-large-1',
      );
      expect(row(tester, 'Model').answer, 'model-large-1');
      expect(
        row(tester, 'Model').note,
        'Anthropic does not list this model. Choose another, or answers may '
        'fail.',
      );
      await open(tester, 'Model');
      final chosen = tester.widget<SheetChoice>(
        inSheet(find.byType(SheetChoice)).first,
      );
      expect(chosen.title, 'model-large-1');
      expect(chosen.extra, 'Not in the list');
      expect(chosen.selected, isTrue);
    });

    testWidgets('that cannot use tools are marked, and so is the row of one '
        'that was chosen', (tester) async {
      server.listing = [
        {
          'id': 'maker/plain',
          'name': 'Maker: Plain',
          'created': 1790000000,
          'supported_parameters': ['temperature'],
        },
        {
          'id': 'maker/able',
          'name': 'Maker: Able',
          'created': 1780000000,
          'supported_parameters': ['temperature', 'tools'],
        },
      ];
      await server.keyFor(openRouterOrigin).write('sk-test');
      await pump(tester, provider: OnlineProvider.openRouter);
      await open(tester, 'Choose a model');
      const says = 'No tool calling: cannot be used for Ask';
      expect(
        [
          for (final choice in tester.widgetList<SheetChoice>(
            inSheet(find.byType(SheetChoice)),
          ))
            (choice.title, choice.extra),
        ],
        [('Maker: Plain', says), ('Maker: Able', null)],
      );
      // Summaries need none, so it can be chosen.
      await tester.tap(inSheet(find.text('Maker: Plain')));
      await tester.pumpAndSettle();
      expect(row(tester, 'Model').answer, 'Maker: Plain');
      expect(row(tester, 'Model').note, says);
    });

    testWidgets('that could not be fetched leave the reason and the name of '
        'the chosen one', (tester) async {
      server.listing = _listing;
      await pump(
        tester,
        provider: OnlineProvider.anthropic,
        hasKey: true,
        // Stored by a version that kept no name.
        model: 'model-large-2',
      );
      expect(row(tester, 'Model').answer, 'Model Large 2');
      server.isDown = true;
      await open(tester, 'Check again');
      expect(find.textContaining('did not answer'), findsOneWidget);
      expect(row(tester, 'Model').answer, 'Model Large 2');
      expect(row(tester, 'Model').note, isNull);

      await open(tester, 'Model');
      expect(inSheet(find.textContaining('did not answer')), findsOneWidget);
      expect(shown(tester), [('Model Large 2', 'model-large-2', null)]);
    });

    testWidgets('are not asked for without a key', (tester) async {
      await pump(
        tester,
        provider: OnlineProvider.anthropic,
        model: 'model-large-2',
      );
      expect(server.requests, isEmpty);
      expect(row(tester, 'Model').answer, 'model-large-2');
    });

    testWidgets('can be searched at twice the text size over the keyboard', (
      tester,
    ) async {
      for (final (provider, origin) in [
        (OnlineProvider.openAi, openAiOrigin),
        (OnlineProvider.openRouter, openRouterOrigin),
      ]) {
        server.listing = _listing;
        await server.keyFor(origin).write('sk-test');
        await pump(tester, provider: provider, textScale: 2);
        await open(tester, 'Choose a model');
        tester.view
          ..physicalSize = const Size(360, 780)
          ..viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
        await tester.enterText(inSheet(find.byType(TextField)), 'small');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.text('Model Small 3'),
          60,
          scrollable: inSheet(find.byType(Scrollable)).last,
        );
        await tester.pumpAndSettle();
        expect(tester.getRect(find.text('Model Small 3')).top, lessThan(480));
        await tester.pumpWidget(const SizedBox());
        tester.view.resetViewInsets();
      }
    });

    testWidgets('fit at twice the text size, hundreds of them', (tester) async {
      server.listing = [
        for (var i = 0; i < 400; i++)
          {
            'id': 'some-maker/a-model-with-a-long-name-$i-instruct-2507',
            'name': 'Some Maker: A Model With a Long Name $i Instruct',
            'created': 1790000000 - i * 86400,
            'supported_parameters': const <String>[],
          },
      ];
      await server.keyFor(openRouterOrigin).write('sk-test');
      await pump(tester, provider: OnlineProvider.openRouter, textScale: 2);
      await open(tester, 'Choose a model');
      expect(tester.takeException(), isNull);
      expect(
        inSheet(find.byType(SheetChoice)).evaluate().length,
        lessThan(60),
        reason: 'only what is on screen is built',
      );
    });
  });

  group('the address', () {
    testWidgets('is checked, stored, and leads to the models', (tester) async {
      await pump(tester);
      await open(tester, 'Server');
      await typeAddress(tester, ' $address/ ');

      expect(inSheet(find.text('Reachable, 2 models')), findsOneWidget);
      expect((await store.read()).serverAddress, address);

      await tester.tap(inSheet(find.text('Choose a model')));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('qwen3-30b')));
      await tester.pumpAndSettle();

      expect((await store.read()).modelFor(OnlineProvider.ownServer), 'qwen3-30b');
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Reachable, 2 models'), findsOneWidget);
      expect(row(tester, 'Model').note, isNull);
    });

    testWidgets('that may not be used is refused with the reason, and not '
        'stored', (tester) async {
      await pump(tester);
      await open(tester, 'Server');
      await typeAddress(tester, 'http://api.example.com/v1');
      expect(inSheet(find.textContaining('unencrypted')), findsOneWidget);
      expect((await store.read()).serverAddress, isNull);
      expect(server.requests, isEmpty);

      // The reason was about what stood there.
      await tester.enterText(inSheet(find.byType(TextField)), 'https://a.b/v1');
      await tester.pump();
      expect(inSheet(find.textContaining('unencrypted')), findsNothing);
    });

    testWidgets('of a server that is off is stored, and says why', (
      tester,
    ) async {
      server.isDown = true;
      await pump(tester);
      await open(tester, 'Server');
      await typeAddress(tester, address);
      expect(inSheet(find.textContaining('did not answer')), findsOneWidget);
      expect((await store.read()).serverAddress, address);

      await tester.tap(inSheet(find.text('Close')));
      await tester.pumpAndSettle();
      expect(find.textContaining('same network'), findsOneWidget);
    });

    testWidgets('says it is checking, and cannot be sent twice', (
      tester,
    ) async {
      final hold = server.hold = Completer<void>();
      await pump(tester);
      await open(tester, 'Server');
      await typeAddress(tester, address);
      expect(inSheet(find.text('Checking…')), findsOneWidget);
      expect(
        tester.widget<ActionButton>(inSheet(find.byType(ActionButton))).onTap,
        isNull,
      );
      hold.complete();
      await tester.pumpAndSettle();
      expect(inSheet(find.text('Reachable, 2 models')), findsOneWidget);
    });

    testWidgets('of another server forgets the key and the model of the last', (
      tester,
    ) async {
      await server.keyFor(origin).write('sk-first');
      await pump(tester, serverAddress: address, model: 'qwen3-30b');
      await open(tester, 'Server');
      await typeAddress(tester, 'https://models.example.com/v1');

      expect(await server.keyFor(origin).read(), isNull);
      expect((await store.read()).modelFor(OnlineProvider.ownServer), isNull);
      expect(
        [
          for (final request in server.requests)
            (request.uri.host, request.headers['authorization']),
        ],
        // The first as the screen opened, with the key that is its own.
        [('192.168.1.20', 'Bearer sk-first'), ('models.example.com', null)],
      );
    });

    testWidgets('of the same server at another path keeps both', (
      tester,
    ) async {
      await server.keyFor(origin).write('sk-first');
      await pump(tester, serverAddress: origin, model: 'qwen3-30b');
      await open(tester, 'Server');
      await typeAddress(tester, address);
      expect(await server.keyFor(origin).read(), 'sk-first');
      expect((await store.read()).modelFor(OnlineProvider.ownServer), 'qwen3-30b');
    });

    testWidgets('that was a provider in the list leaves that one its key', (
      tester,
    ) async {
      await server.keyFor(openAiOrigin).write('sk-openai');
      await pump(tester, serverAddress: 'https://api.openai.com/v1');
      await open(tester, 'Server');
      await typeAddress(tester, address);
      expect(await server.keyFor(openAiOrigin).read(), 'sk-openai');
      expect(
        [
          for (final request in server.requests)
            (request.uri.host, request.headers['authorization']),
        ],
        [('api.openai.com', 'Bearer sk-openai'), ('192.168.1.20', null)],
      );
    });

    testWidgets('that came with a backup and may not be used says so', (
      tester,
    ) async {
      await pump(
        tester,
        serverAddress: 'http://api.example.com/v1',
        home: const SettingsScreen(),
      );
      expect(row(tester, 'Answers from').note, contains('is not set up'));
      expect(answerOfRow(tester), 'Not usable');
      expect(find.text('Nothing is uploaded'), findsOneWidget);

      await open(tester, 'Online model');
      expect(row(tester, 'Server').answer, 'Not usable');
      expect(row(tester, 'Server').note, contains('unencrypted'));
      expect(find.text('Check'), findsNothing);
    });

    testWidgets('that may not be used can be removed where it is shown', (
      tester,
    ) async {
      await pump(
        tester,
        serverAddress: 'http://api.example.com/v1',
        model: 'qwen3-30b',
        hasKey: true,
      );
      await open(tester, 'Server');
      expect(inSheet(find.textContaining('unencrypted')), findsOneWidget);
      await tester.tap(inSheet(find.text('Remove server')));
      await tester.pumpAndSettle();

      final prefs = await store.read();
      expect(prefs.serverAddress, isNull);
      expect(prefs.modelFor(OnlineProvider.ownServer), isNull);
      expect(prefs.agentBackend, AgentBackend.local);
      expect(find.byType(BottomSheet), findsNothing);
      expect(row(tester, 'Server').answer, 'Not set');
      expect(find.textContaining('Not in use'), findsOneWidget);
      expect(server.requests, isEmpty);
    });

    testWidgets('that may be used is not removed here but on Privacy', (
      tester,
    ) async {
      await pump(tester, serverAddress: address);
      await open(tester, 'Server');
      expect(inSheet(find.text('Remove server')), findsNothing);
    });
  });

  group('the key', () {
    testWidgets('is taken when the server asks for one', (tester) async {
      server.wantedKey = 'sk-test';
      await pump(tester, serverAddress: address);
      await open(tester, 'Model');
      expect(
        inSheet(find.textContaining('asks for an API key')),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(200, 10));
      await tester.pumpAndSettle();

      await open(tester, 'API key');
      expect(
        inSheet(find.textContaining('Sent to $host and nowhere else')),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(inSheet(find.byType(TextField))).obscureText,
        isTrue,
      );
      // Nothing to save yet.
      await tester.tap(inSheet(find.text('Save')));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);

      await tester.enterText(inSheet(find.byType(TextField)), 'sk-test');
      await tester.pump();
      await tester.tap(inSheet(find.text('Save')));
      await tester.pumpAndSettle();

      expect(await server.keyFor(origin).read(), 'sk-test');
      expect(row(tester, 'API key').answer, 'Stored');
      expect(find.text('Reachable, 2 models'), findsOneWidget);
    });

    testWidgets('that is stored is replaced where it is shown', (tester) async {
      await server.keyFor(origin).write('sk-old');
      await pump(tester, serverAddress: address);
      await open(tester, 'API key');
      expect(
        inSheet(find.textContaining('replaces the key that is stored')),
        findsOneWidget,
      );
      expect(inSheet(find.text('sk-old')), findsNothing);
      await tester.enterText(inSheet(find.byType(TextField)), 'sk-new');
      await tester.pump();
      await tester.tap(inSheet(find.text('Save')));
      await tester.pumpAndSettle();
      expect(await server.keyFor(origin).read(), 'sk-new');
      expect((await store.read()).agentBackend, AgentBackend.online);
    });
  });

  group('the model', () {
    testWidgets('is found by typing a part of its name', (tester) async {
      await pump(tester, serverAddress: address);
      await open(tester, 'Model');
      await tester.enterText(inSheet(find.byType(TextField)), 'GEM');
      await tester.pump();
      expect(inSheet(find.text('gemma-4')), findsOneWidget);
      expect(inSheet(find.text('qwen3-30b')), findsNothing);
    });

    testWidgets('can be typed when the server lists none, or not at all', (
      tester,
    ) async {
      server.isDown = true;
      await pump(tester, serverAddress: address);
      await open(tester, 'Model');
      expect(inSheet(find.textContaining('did not answer')), findsOneWidget);
      await tester.enterText(inSheet(find.byType(TextField)), ' my-model ');
      await tester.pump();
      await tester.tap(inSheet(find.text('Use “my-model”')));
      await tester.pumpAndSettle();
      expect((await store.read()).modelFor(OnlineProvider.ownServer), 'my-model');
    });

    testWidgets('the server no longer has says so', (tester) async {
      await pump(tester, serverAddress: address, model: 'gone');
      await open(tester, 'Server');
      await tester.tap(inSheet(find.text('Check')));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('Close')));
      await tester.pumpAndSettle();
      expect(
        row(tester, 'Model').note,
        '$host does not list this model. Choose another, or answers may fail.',
      );
    });

    testWidgets('leads to the server while there is none', (tester) async {
      await pump(tester);
      await open(tester, 'Model');
      expect(inSheet(find.text('Check')), findsOneWidget);
    });
  });

  group('privacy', () {
    testWidgets('names the server while it is in use, and nobody else', (
      tester,
    ) async {
      await pump(
        tester,
        serverAddress: address,
        hasKey: true,
        home: const PrivacyScreen(),
      );
      final on = find.textContaining('On. Your questions, and the parts of');
      expect(on, findsOneWidget);
      final said = tester.widget<Text>(on).data ?? '';
      expect(said, contains('are sent to $host. Audio never is.'));
      expect(
        said,
        contains('cannot know who runs that server or what it keeps'),
      );
      expect(said, contains('does not encrypt'));
      expect(find.textContaining('Off'), findsOneWidget, reason: 'the calendar');
      // A key that is stored and not used is one to be rid of too.
      expect(find.text('Remove Anthropic key'), findsOneWidget);
    });

    testWidgets('names the provider and its address', (tester) async {
      await server.keyFor(openAiOrigin).write('sk-test');
      await server.keyFor(openRouterOrigin).write('sk-test');
      for (final (provider, says) in [
        (OnlineProvider.anthropic, 'Anthropic (api.anthropic.com)'),
        (OnlineProvider.openAi, 'OpenAI (api.openai.com)'),
        (OnlineProvider.openRouter, 'OpenRouter (openrouter.ai)'),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await pump(
          tester,
          provider: provider,
          hasKey: true,
          home: const PrivacyScreen(),
        );
        expect(
          find.textContaining('are sent to $says. Audio never is.'),
          findsOneWidget,
        );
        expect(
          find.textContaining('passes them on to a company'),
          provider == OnlineProvider.openRouter ? findsOneWidget : findsNothing,
        );
      }
    });

    testWidgets('a key that is missing is said', (tester) async {
      await pump(
        tester,
        provider: OnlineProvider.openAi,
        home: const PrivacyScreen(),
      );
      expect(
        find.textContaining('Off, because no API key is stored for OpenAI.'),
        findsOneWidget,
      );
      expect(find.textContaining('Remove'), findsNothing);
    });

    testWidgets('removing the key in use sets Ask back to the phone', (
      tester,
    ) async {
      await server.keyFor(openAiOrigin).write('sk-test');
      await pump(
        tester,
        provider: OnlineProvider.openAi,
        model: 'gpt-5.1',
        hasKey: true,
        home: const PrivacyScreen(),
      );
      await open(tester, 'Remove OpenAI key');
      final prefs = await store.read();
      expect(prefs.agentBackend, AgentBackend.local);
      expect(prefs.onlineProvider, OnlineProvider.openAi);
      expect(prefs.modelFor(OnlineProvider.openAi), 'gpt-5.1');
      expect(await server.keyFor(openAiOrigin).read(), isNull);
      expect(await server.keyFor(anthropicOrigin).read(), isNotNull);
      expect(find.textContaining('On. Your questions'), findsNothing);
    });

    testWidgets('removing a key that is not in use changes nothing else', (
      tester,
    ) async {
      await server.keyFor(openAiOrigin).write('sk-test');
      await pump(
        tester,
        provider: OnlineProvider.openAi,
        model: 'gpt-5.1',
        hasKey: true,
        home: const PrivacyScreen(),
      );
      await open(tester, 'Remove Anthropic key');
      expect((await store.read()).agentBackend, AgentBackend.online);
      expect(await server.keyFor(anthropicOrigin).read(), isNull);
      expect(await server.keyFor(openAiOrigin).read(), 'sk-test');
    });

    testWidgets('Automatic goes back to the phone too, and stays there', (
      tester,
    ) async {
      await server.keyFor(openAiOrigin).write('sk-test');
      await pump(
        tester,
        provider: OnlineProvider.openAi,
        model: 'gpt-5.1',
        backend: AgentBackend.automatic,
        ram: 4 * gb,
        home: const PrivacyScreen(),
      );
      expect(find.textContaining('On. Your questions'), findsOneWidget);
      await open(tester, 'Remove OpenAI key');
      expect((await store.read()).agentBackend, AgentBackend.local);
    });

    testWidgets('does not call an encrypted connection open', (tester) async {
      await pump(
        tester,
        serverAddress: 'https://models.example.com/v1',
        home: const PrivacyScreen(),
      );
      expect(find.textContaining('to models.example.com'), findsOneWidget);
      expect(find.textContaining('does not encrypt'), findsNothing);
    });

    testWidgets('a server that is set and not used is off', (tester) async {
      await pump(
        tester,
        serverAddress: address,
        backend: AgentBackend.local,
        home: const PrivacyScreen(),
      );
      expect(find.textContaining('Off, though $host is set up.'), findsOneWidget);
      expect(find.textContaining('On. Your questions'), findsNothing);
    });

    testWidgets('an address that may not be used is said, and can go', (
      tester,
    ) async {
      await pump(
        tester,
        serverAddress: 'http://api.example.com/v1',
        home: const PrivacyScreen(),
      );
      expect(
        find.textContaining('Off, because the address that is stored'),
        findsOneWidget,
      );
      await tester.tap(find.text('Remove server'));
      await tester.pumpAndSettle();
      expect((await store.read()).serverAddress, isNull);
      expect(find.text('Remove server'), findsNothing);
    });

    testWidgets('removing the server takes its key and its model along, and '
        'does not turn to Anthropic', (tester) async {
      await server.keyFor(origin).write('sk-test');
      await pump(
        tester,
        serverAddress: address,
        model: 'qwen3-30b',
        hasKey: true,
        home: const PrivacyScreen(),
      );
      await tester.tap(find.text('Remove server'));
      await tester.pumpAndSettle();

      final prefs = await store.read();
      expect(prefs.serverAddress, isNull);
      expect(prefs.modelFor(OnlineProvider.ownServer), isNull);
      expect(prefs.agentBackend, AgentBackend.local);
      expect(await server.keyFor(origin).read(), isNull);
      expect(find.textContaining('On. Your questions'), findsNothing);
      expect(find.text('Remove server'), findsNothing);
    });

    testWidgets('the key goes alone, and the server stays', (tester) async {
      await server.keyFor(origin).write('sk-test');
      await pump(tester, serverAddress: address, home: const PrivacyScreen());
      await tester.tap(find.text('Remove server key'));
      await tester.pumpAndSettle();
      expect(await server.keyFor(origin).read(), isNull);
      final prefs = await store.read();
      expect(prefs.serverAddress, address);
      // It may work without one, and then it goes on answering.
      expect(prefs.agentBackend, AgentBackend.online);
      expect(find.textContaining('are sent to $host'), findsOneWidget);
      expect(find.text('Remove server key'), findsNothing);
      expect(find.text('Remove server'), findsOneWidget);
    });
  });

  testWidgets('it all fits at twice the text size', (tester) async {
    await pump(
      tester,
      serverAddress: address,
      model: 'lmstudio-community/qwen3-30b-a3b-instruct-2507',
      textScale: 2,
    );
    await open(tester, 'Server');
    await typeAddress(tester, address);
    await tester.tap(inSheet(find.text('Choose a model')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

/// As Anthropic lists models, in names that are nobody's.
const List<Map<String, Object?>> _listing = [
  {
    'type': 'model',
    'id': 'model-small-3',
    'display_name': 'Model Small 3',
    'created_at': '2025-08-02T00:00:00Z',
  },
  {
    'type': 'model',
    'id': 'model-large-3',
    'display_name': 'Model Large 3',
    'created_at': '2025-09-21T00:00:00Z',
  },
  {
    'type': 'model',
    'id': 'model-large-2',
    'display_name': 'Model Large 2',
    'created_at': '2024-12-30T00:00:00Z',
  },
];
