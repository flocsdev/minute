import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_selection.dart';
import 'package:minute/core/settings/preferences_store.dart';
import 'package:minute/features/capture/background/recording_keep_alive.dart';
import 'package:minute/features/capture/transcript_follow_up.dart';
import 'package:minute/features/cleanup/summary_service.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/settings/online_controller.dart';

import '../support/fake_model_server.dart';
import '../support/llm_fakes.dart';

/// *Online summaries*, from the setting to the request, on a phone that can
/// write nothing itself: whatever is written here was written online.
void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late FakeModelServer server;
  late InMemoryPreferencesStore store;
  const small = MemoryReading(totalBytes: 4 << 30, availableBytes: 1 << 30);

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    server = FakeModelServer(models: ['gpt-5.1']);
  });
  tearDown(() => db.close());

  /// The file of a model the phone has, for the tests that give it one.
  late File ownModel;
  setUp(() {
    final dir = Directory.systemTemp.createTempSync('minute-online-summaries');
    addTearDown(() => dir.deleteSync(recursive: true));
    ownModel = File('${dir.path}/model.litertlm')..writeAsBytesSync([0]);
  });

  Future<ProviderContainer> phone({
    bool on = true,
    bool hasKey = true,
    AgentBackend ask = AgentBackend.local,
    OnlineProvider provider = OnlineProvider.openAi,
    LlmEngineHost? own,
  }) async {
    if (hasKey) await server.keyFor(openAiOrigin).write('sk-test');
    store = InMemoryPreferencesStore({
      if (on) PreferenceKey.onlineSummaries: 'true',
      PreferenceKey.agentBackend: ask.stored,
      PreferenceKey.onlineProvider: provider.stored,
      PreferenceKey.modelFor(provider): 'gpt-5.1',
    });
    addTearDown(store.dispose);
    final memory = own == null
        ? small
        : const MemoryReading(totalBytes: 12 << 30, availableBytes: 8 << 30);
    final scheduler = InferenceScheduler(
      memoryProbe: FakeMemoryProbe(
        totalBytes: memory.totalBytes,
        availableBytes: memory.availableBytes,
      ),
    );
    await scheduler.start();
    addTearDown(scheduler.dispose);

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        preferencesStoreProvider.overrideWithValue(store),
        memoryReadingProvider.overrideWith((ref) async => memory),
        modelSelectionProvider.overrideWith(
          (ref, role) async => own == null
              ? ModelSelection.none(role)
              : ModelSelection(
                  role: role,
                  spec: llmCatalog.first,
                  origin: SelectionOrigin.automatic,
                ),
        ),
        if (own != null) ...[
          modelPathProvider.overrideWith((ref, role) async => ownModel.path),
          localLlmRuntimeProvider.overrideWith(
            (ref) => LocalLlmRuntime(loader: (_) async => own),
          ),
        ],
        inferenceReadyProvider.overrideWith((ref) async => scheduler),
        deferredTranscriberProvider.overrideWith((ref) async => null),
        embeddingQueueProvider.overrideWith((ref) async => null),
        processingKeepAliveProvider.overrideWithValue(
          const NoopProcessingKeepAlive(),
        ),
        ...server.overrides,
      ],
    );
    addTearDown(container.dispose);
    // As the app does for as long as it runs.
    container
      ..listen(summaryReadinessProvider, (_, _) {})
      ..listen(onlineSummaryRouteProvider, (_, _) {})
      ..listen(summaryControllerProvider, (_, _) {});
    await pumpEventQueue();
    return container;
  }

  Future<int> finished() async {
    final rec = await repo.startRecording(
      uuid: 'r1',
      title: 'Platform sync',
      startedAt: DateTime(2026, 7, 1),
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    await repo.appendSegments(rec.id, [
      const NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 2),
        text: 'THE AUDIT CLOSES ON THE TWENTY THIRD',
      ),
    ]);
    await repo.setState(rec.id, RecordingLifecycle.ready);
    await repo.markSummaryPending(rec.id);
    return rec.id;
  }

  /// What a finished transcript sets off.
  Future<void> followUp(ProviderContainer container, int id) =>
      runTranscriptFollowUp(
        container.read(Provider((ref) => ref)),
        id,
        claim: const NoopProcessingKeepAlive(),
      );

  Future<Note?> summaryOf(int id) async => (await repo.notesOf(
    id,
  )).where((n) => n.kind == NoteKind.summary).firstOrNull;

  test('is off until somebody turns it on', () {
    expect(const Preferences.empty().onlineSummaries, isFalse);
  });

  test(
    'off, a finished recording sends nothing, with Ask online too',
    () async {
      final container = await phone(on: false, ask: AgentBackend.online);
      final id = await finished();
      await followUp(container, id);
      expect(server.requests, isEmpty);
      expect(await summaryOf(id), isNull);
      expect(await repo.pendingSummaries(), [id]);
      expect(container.read(onlineSummaryRouteProvider), isNull);
      expect(
        container.read(summaryReadinessProvider),
        LlmReadiness.unsupportedDevice,
      );
    },
  );

  test('on, it sends the transcript, though Ask stays on the phone', () async {
    final container = await phone();
    expect(container.read(summaryReadinessProvider), LlmReadiness.ready);
    final id = await finished();
    await followUp(container, id);

    // The summary, and then the people and topics: in the summary first, and
    // then in the transcript.
    expect(
      [
        for (final request in server.requests)
          '${request.data}'.contains('index builder') ? 'index' : 'summary',
      ],
      ['summary', 'index', 'index'],
    );
    for (final request in server.requests) {
      expect('${request.uri}', 'https://api.openai.com/v1/chat/completions');
    }
    for (final request in [server.requests.first, server.requests.last]) {
      expect('${request.data}', contains('THE AUDIT CLOSES'));
    }
    final summary = await summaryOf(id);
    expect(summary?.body, 'On Thursday.');
    expect(summary?.generatedBy, 'gpt-5.1');
    expect(summary?.generatedOn, 'OpenAI');
    expect(await repo.pendingSummaries(), isEmpty);
  });

  test('on and no longer set up, it sends nothing and stays on', () async {
    final container = await phone(hasKey: false);
    final id = await finished();
    await followUp(container, id);
    expect(server.requests, isEmpty);
    expect(await repo.pendingSummaries(), [id]);
    expect(container.read(onlineSummaryRouteProvider), isNull);
    expect((await store.read()).onlineSummaries, isTrue);
  });

  test('no network leaves it owed, and says why', () async {
    final container = await phone();
    server.isDown = true;
    final id = await finished();
    await followUp(container, id);
    expect(await repo.pendingSummaries(), [id]);
    expect(
      container.read(summaryControllerProvider)[id]?.failure?.message,
      contains('did not answer'),
    );

    server.isDown = false;
    await container.read(summaryQueueProvider).drain();
    expect((await summaryOf(id))?.generatedOn, 'OpenAI');
  });

  group('what waiting does not help, or helps by itself, stays owed', () {
    for (final (name, status, said, says) in [
      ('a refused key', 401, 'Bad key', 'did not accept the API key'),
      ('no credit', 402, 'Insufficient credits', 'has no credit left'),
      (
        'a model that is gone',
        404,
        'The model gpt-5.1 does not exist',
        'has no model called gpt-5.1',
      ),
      ('an address without the API', 404, 'Not found', 'not at this address'),
      ('an address that leads elsewhere', 307, '', 'passes requests on'),
      ('a limit', 429, 'Slow down', 'Wait a minute'),
      ('an outage', 503, 'Unavailable', 'failed (503)'),
    ]) {
      test('$name, however often it is met', () async {
        final container = await phone();
        server.refusal = (status: status, said: said);
        final id = await finished();
        await followUp(container, id);
        for (var i = 0; i < SummaryService.maxAttempts; i++) {
          await container.read(summaryQueueProvider).drain();
        }
        expect(
          container.read(summaryControllerProvider)[id]?.failure?.message,
          contains(says),
        );
        expect(await repo.pendingSummaries(), [id]);

        server.refusal = null;
        await container.read(summaryQueueProvider).drain();
        expect((await summaryOf(id))?.generatedOn, 'OpenAI');
        expect(await repo.pendingSummaries(), isEmpty);
      });
    }

    test('a refusal of the recording itself does not', () async {
      final container = await phone();
      server.refusal = (status: 422, said: 'Cannot be processed');
      final id = await finished();
      await repo.markSummaryPending(id);
      for (var i = 0; i < SummaryService.maxAttempts; i++) {
        expect(await repo.pendingSummaries(), [id]);
        await container.read(summaryQueueProvider).drain();
      }
      expect(await repo.pendingSummaries(), isEmpty);
    });
  });

  test('one recording can be sent while it is off', () async {
    final container = await phone(on: false);
    final id = await finished();
    await container
        .read(summaryControllerProvider.notifier)
        .summarize(id, place: SummaryPlace.online);
    expect(server.requests, hasLength(1));
    expect((await summaryOf(id))?.generatedOn, 'OpenAI');
    expect((await store.read()).onlineSummaries, isFalse);
  });

  test('one that fails says so, and can be asked again', () async {
    final container = await phone(on: false);
    server.isDown = true;
    final id = await finished();
    await container
        .read(summaryControllerProvider.notifier)
        .summarize(id, place: SummaryPlace.online);
    final state = container.read(summaryControllerProvider)[id];
    expect(state?.status, SummaryStatus.failed);
    expect(state?.place, SummaryPlace.online);
  });

  test('a key that is refused is known while the phone writes instead, until '
      'one is written online', () async {
    final host = FakeLlmEngineHost(
      sessionReplies: [ScriptedReply.whole('The audit closes on the 23rd.')],
    );
    final container = await phone(own: host);
    container.listen(onlineSummaryTroubleProvider, (_, _) {});
    server.refusal = (status: 401, said: 'Bad key');
    final id = await finished();
    final summaries = container.read(summaryControllerProvider.notifier);
    await summaries.summarize(id);
    final summary = await summaryOf(id);
    expect(summary?.body, contains('23rd'));
    expect(summary?.generatedOn, isNull);
    expect(
      container.read(onlineSummaryTroubleProvider)?.message,
      contains('did not accept the API key'),
    );

    server.refusal = null;
    await summaries.summarize(id);
    expect((await summaryOf(id))?.generatedOn, 'OpenAI');
    expect(container.read(onlineSummaryTroubleProvider), isNull);
  });

  group('the setting', () {
    test('is refused until the online model is set up', () async {
      final container = await phone(on: false, hasKey: false);
      final failure = await container
          .read(onlineControllerProvider.notifier)
          .writeSummaries(online: true);
      expect(failure?.message, contains('OpenAI'));
      expect((await store.read()).onlineSummaries, isFalse);
    });

    test('turning Ask online leaves it off', () async {
      final container = await phone(on: false);
      await store.putAgentBackend(AgentBackend.online);
      await pumpEventQueue();
      expect(container.read(wantsOnlineSummariesProvider), isFalse);
      expect(container.read(onlineSummaryRouteProvider), isNull);
    });

    test('goes on and off, and leaves Ask alone', () async {
      final container = await phone(on: false);
      final controller = container.read(onlineControllerProvider.notifier);
      expect(await controller.writeSummaries(online: true), isNull);
      expect((await store.read()).onlineSummaries, isTrue);
      expect((await store.read()).agentBackend, AgentBackend.local);
      expect(await controller.writeSummaries(online: false), isNull);
      expect((await store.read()).onlineSummaries, isFalse);
      expect(server.requests, isEmpty);
    });

    test('goes off with the provider it was turned on for, before the next one '
        'can be sent anything', () async {
      final container = await phone(ask: AgentBackend.online);
      container
        ..listen(onlineControllerProvider, (_, _) {})
        ..listen(summariesStoppedProvider, (_, _) {});
      await server.keyFor(openRouterOrigin).write('sk-other');
      await store.put(
        PreferenceKey.modelFor(OnlineProvider.openRouter),
        'acme/large',
      );
      await pumpEventQueue();
      final sentTo = <String?>[];
      container.listen(
        onlineSummaryRouteProvider,
        (_, route) => sentTo.add(route?.recipient),
      );

      final controller = container.read(onlineControllerProvider.notifier);
      expect(
        await controller.chooseProvider(OnlineProvider.openRouter),
        isNull,
      );
      await pumpEventQueue();
      expect((await store.read()).onlineSummaries, isFalse);
      expect((await store.read()).agentBackend, AgentBackend.online);
      expect(sentTo, isNot(contains('OpenRouter')));
      expect(
        container.read(summariesStoppedProvider),
        SummariesStopped.provider,
      );

      // Going back is not a yes either. Turning it on is, and ends the notice.
      await controller.chooseProvider(OnlineProvider.openAi);
      await pumpEventQueue();
      expect((await store.read()).onlineSummaries, isFalse);
      await controller.writeSummaries(online: true);
      expect((await store.read()).onlineSummaries, isTrue);
      expect(container.read(summariesStoppedProvider), isNull);
    });

    test('stays on with another model or key of the same provider, or the same '
        'one chosen again', () async {
      final container = await phone();
      container
        ..listen(onlineControllerProvider, (_, _) {})
        ..listen(summariesStoppedProvider, (_, _) {});
      final controller = container.read(onlineControllerProvider.notifier);
      await controller.chooseModel('gpt-5.1-mini');
      await controller.setKey('sk-test-2');
      await controller.chooseProvider(OnlineProvider.openAi);
      await pumpEventQueue();
      expect((await store.read()).onlineSummaries, isTrue);
      expect(container.read(summariesStoppedProvider), isNull);
    });

    test('goes off with another address of the own server', () async {
      final container = await phone(provider: OnlineProvider.ownServer);
      container
        ..listen(onlineControllerProvider, (_, _) {})
        ..listen(summariesStoppedProvider, (_, _) {});
      final controller = container.read(onlineControllerProvider.notifier);
      Future<void> startAt(String address) async {
        await store.put(PreferenceKey.serverAddress, address);
        await store.put(PreferenceKey.onlineSummaries, 'true');
        await pumpEventQueue();
      }

      const before = 'http://192.168.1.20:1234/v1';
      for (final (address, stays) in [
        (before, true),
        ('http://192.168.1.21:1234/v1', false),
        ('http://192.168.1.20:8080/v1', false),
        // Behind one name there can be several services.
        ('http://192.168.1.20:1234/other/v1', false),
      ]) {
        await startAt(before);
        expect(await controller.setAddress(address), isNull);
        await pumpEventQueue();
        expect((await store.read()).onlineSummaries, stays, reason: address);
        expect(
          container.read(summariesStoppedProvider),
          stays ? isNull : SummariesStopped.server,
          reason: address,
        );
      }
    });

    test('says nothing about a change made while it was off', () async {
      final container = await phone(on: false);
      container
        ..listen(onlineControllerProvider, (_, _) {})
        ..listen(summariesStoppedProvider, (_, _) {});
      await container
          .read(onlineControllerProvider.notifier)
          .chooseProvider(OnlineProvider.openRouter);
      expect(container.read(summariesStoppedProvider), isNull);
    });

    test('goes off with the key it was using, and with no other', () async {
      final container = await phone();
      await server.keyFor(openRouterOrigin).write('sk-other');
      final controller = container.read(onlineControllerProvider.notifier);
      await controller.removeKey(OnlineProvider.openRouter);
      expect((await store.read()).onlineSummaries, isTrue);
      await controller.removeKey(OnlineProvider.openAi);
      expect((await store.read()).onlineSummaries, isFalse);
    });
  });
}
