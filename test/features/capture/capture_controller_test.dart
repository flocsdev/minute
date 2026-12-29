/// What the record button does when a recording does not work out.
///
/// The session's own failures are `capture_session_test.dart`'s. This is the
/// layer above: that every one of them reaches the bar as a [RecordFailed]
/// that says what to do, and that Record works again afterwards.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/core/models/model_downloader.dart';
import 'package:minute/core/models/model_registry.dart';
import 'package:minute/core/models/model_transfers.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/calendar/calendar_port.dart';
import 'package:minute/features/calendar/meeting_name.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/capture/asr/deferred_transcriber.dart';
import 'package:minute/features/capture/audio/audio_source.dart';
import 'package:minute/features/capture/background/recording_keep_alive.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/capture/capture_session.dart';
import 'package:minute/features/cleanup/cleanup_service.dart';
import 'package:minute/features/cleanup/summary_queue.dart';
import 'package:minute/features/library/recording_repository.dart';

import '../../support/fake_model_server.dart';
import '../../support/fakes.dart';

/// Counts the holds Record takes on replays.
class _Replays extends Fake implements DeferredTranscriber {
  bool held = false;
  final List<int> transcribed = [];
  Completer<Result<void>>? transcribing;

  @override
  Future<Result<void>> transcribe(
    int recordingId,
    AsrModelPaths modelPaths, {
    bool replace = false,
  }) async {
    transcribed.add(recordingId);
    return await transcribing?.future ?? const Ok(null);
  }

  @override
  Future<void> hold() async => held = true;

  @override
  void release() => held = false;
}

class _Summaries extends Fake implements SummaryQueue {
  int drains = 0;
  final List<int> owed = [];

  @override
  Future<void> owe(int recordingId) async => owed.add(recordingId);

  @override
  Future<void> drain() async => drains++;
}

/// A model pass that ends when it is told to.
class _Cleanup extends Fake implements CleanupService {
  final Completer<void> done = Completer<void>();

  @override
  Future<Result<void>> beginRecording(int recordingId) async => const Ok(null);

  @override
  bool isActiveFor(int recordingId) => true;

  @override
  Future<void> finish(int recordingId) => done.future;
}

class _Processing implements ProcessingKeepAlive {
  int held = 0;
  Completer<void> _free = Completer<void>()..complete();

  /// When the phone is let go of, which is the last thing done for a
  /// recording.
  Future<void> get free => _free.future;

  @override
  Future<void> acquire() async {
    if (held++ == 0) _free = Completer<void>();
  }

  @override
  Future<void> release() async {
    if (--held == 0) _free.complete();
  }
}

void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late FakeAudioSource source;
  late FakeAsrEngine engine;
  late Directory audio;
  late _Replays replays;
  late _Summaries summaries;
  late _Cleanup cleanup;
  late _Processing processing;
  late FakeCalendarPort calendar;
  late FakeModelServer server;
  late Preferences preferences;
  late ProviderContainer container;
  AsrModelPaths? modelPaths;

  /// Thrown while Record is getting ready, before there is a session.
  Object? broken;

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    source = FakeAudioSource();
    engine = FakeAsrEngine();
    audio = Directory.systemTemp.createTempSync('minute_capture');
    replays = _Replays();
    summaries = _Summaries();
    cleanup = _Cleanup();
    processing = _Processing();
    calendar = FakeCalendarPort(allowed: CalendarAccess.granted);
    preferences = const Preferences({});
    server = FakeModelServer();
    broken = null;
    modelPaths = AsrModelPaths.senseVoice(
      modelId: 'sensevoice-small-int8-2024-07-17',
      modelPath: '/models/model.int8.onnx',
      tokensPath: '/models/tokens.txt',
      vadModelPath: '/models/silero_vad.onnx',
    );
    container = ProviderContainer(
      overrides: [
        // Over the test's own database, not a second one.
        modelTransfersProvider.overrideWith((ref) {
          final transfers = ModelTransfers(
            engine: FakeTransferEngine(),
            registry: ModelRegistry(
              database: db,
              downloader: ModelDownloader(),
            ),
            sweepLegacyPartials: () async {},
          );
          ref.onDispose(transfers.dispose);
          return transfers;
        }),
        requiredModelsProvider.overrideWith((ref) async => const []),
        recordingRepositoryProvider.overrideWithValue(repo),
        // A new one each time it is read, as a stopped microphone cannot be
        // listened to twice.
        audioSourceProvider.overrideWith((ref) => source),
        asrEngineProvider.overrideWithValue(engine),
        chunkDirectoryProvider.overrideWith((ref) async {
          if (broken case final error?) throw error;
          return audio;
        }),
        asrModelPathsProvider.overrideWith((ref) async => modelPaths),
        speakerAttributorProvider.overrideWith((ref) async => null),
        preferencesProvider.overrideWith(
          (ref) => Stream.value(preferences),
        ),
        cleanupServiceProvider.overrideWith((ref) async => cleanup),
        deferredTranscriberProvider.overrideWith((ref) async => replays),
        summaryQueueProvider.overrideWithValue(summaries),
        llmReadinessProvider.overrideWithValue(LlmReadiness.unsupportedDevice),
        ...server.overrides,
        embeddingQueueProvider.overrideWith((ref) async => null),
        keepAliveProvider.overrideWithValue(const NoopKeepAlive()),
        processingKeepAliveProvider.overrideWithValue(processing),
        calendarPortProvider.overrideWithValue(calendar),
      ],
    )..listen(captureControllerProvider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    await engine.dispose();
    await source.dispose();
    await db.close();
    if (audio.existsSync()) audio.deleteSync(recursive: true);
  });

  CaptureController controller() =>
      container.read(captureControllerProvider.notifier);
  RecordUiState state() => container.read(captureControllerProvider);
  AppFailure failure() => (state() as RecordFailed).failure;

  Future<void> startAndHear() async {
    await controller().start();
    source.emitSamples(1600);
    await pumpEventQueue();
    expect(
      (state() as RecordCapturing).capture.status,
      CaptureStatus.recording,
    );
  }

  /// As if chosen in Settings, before Record is pressed.
  Future<void> prefer(String key) async {
    preferences = Preferences({key: 'true'});
    container
      ..invalidate(preferencesProvider)
      ..listen(preferencesProvider, (_, _) {});
    await container.read(preferencesProvider.future);
  }

  /// Record is not dead: a second tap reaches the microphone.
  Future<void> expectRecordWorksAgain() async {
    source = FakeAudioSource();
    container.invalidate(audioSourceProvider);
    await startAndHear();
  }

  test('a refused microphone says so, and can be asked for again', () async {
    source.permitted = false;
    await controller().start();

    expect(failure().kind, FailureKind.permissionDenied);
    expect((state() as RecordFailed).recordingEnded, isFalse);
    expect(failure().message, contains('Settings'));
    expect(replays.held, isFalse);

    await expectRecordWorksAgain();
  });

  test('no speech model says so, and points at Models', () async {
    modelPaths = null;
    await controller().start();

    expect(failure().kind, FailureKind.modelMissing);
    expect(failure().message, contains('Models'));
    expect(replays.held, isFalse);
  });

  test('something thrown on the way is a failure, not a bar stuck on '
      'Getting ready', () async {
    broken = StateError('no database');
    await controller().start();

    expect(failure().kind, FailureKind.engineFailed);
    expect(failure().message, contains('Tap Record'));
    expect(replays.held, isFalse);
  });

  test('dismissing a failure clears it, and nothing else', () async {
    source.permitted = false;
    await controller().start();
    controller().dismissFailure();
    expect(state(), isA<RecordIdle>());

    await expectRecordWorksAgain();
    controller().dismissFailure();
    expect(state(), isA<RecordCapturing>());
  });

  test('an engine that dies mid-recording ends it, and Record works '
      'again', () async {
    await startAndHear();
    engine.emitError(StateError('recognizer died'));
    await pumpEventQueue();

    expect(failure().kind, FailureKind.engineFailed);
    expect((state() as RecordFailed).recordingEnded, isTrue);
    expect(source.stopped, isTrue);
    expect(replays.held, isFalse, reason: 'imports are not left waiting');

    await expectRecordWorksAgain();
  });

  test('a recording that cannot resume is finished like a stopped one, and '
      'says why it ended', () async {
    await startAndHear();
    source.interrupt(CaptureInterruption.began);
    await pumpEventQueue();
    source.resumeError = StateError('session gone');

    await controller().resume();
    await pumpEventQueue();

    expect(failure().message, contains('saved'));
    expect((state() as RecordFailed).recordingEnded, isTrue);
    expect(replays.held, isFalse);
    expect(summaries.drains, 1, reason: 'the follow-up Stop would have run');
    final saved = (await repo.watchAll().first).single.recording;
    expect(saved.state, RecordingLifecycle.ready);

    await expectRecordWorksAgain();
  });

  group('Stop', () {
    test('hands back the recording it saved', () async {
      await startAndHear();
      final recording = await controller().stop();

      expect(state(), isA<RecordIdle>());
      final saved = (await repo.watchAll().first).single.recording;
      expect(recording?.id, saved.id);
      expect(recording?.state, RecordingLifecycle.ready);
      await pumpEventQueue();
      expect(summaries.drains, 1);

      await expectRecordWorksAgain();
    });

    test('does not wait for a transcript that comes afterwards', () async {
      await prefer(PreferenceKey.deferredTranscription);
      final replay = Completer<Result<void>>();
      replays.transcribing = replay;
      await startAndHear();

      final recording = await controller().stop();
      expect(recording?.state, RecordingLifecycle.transcribing);
      expect(state(), isA<RecordIdle>());
      expect(replays.held, isFalse);
      await pumpEventQueue();
      expect(replays.transcribed, [recording?.id]);
      expect(summaries.drains, 0, reason: 'there is nothing to summarise yet');

      replay.complete(const Ok(null));
      await pumpEventQueue();
      expect(summaries.drains, 1);
      expect(processing.held, 0);
    });

    test('a transcript that breaks lets go of the phone', () async {
      await prefer(PreferenceKey.deferredTranscription);
      replays.transcribing = Completer<Result<void>>()
        ..future.ignore()
        ..completeError(StateError('isolate died'));
      await startAndHear();

      expect(await controller().stop(), isNotNull);
      await pumpEventQueue();
      expect(processing.held, 0);
      expect(summaries.drains, 0);
    });

    test('does not wait for the model to clean up what was said', () async {
      await prefer(PreferenceKey.llmCleanupAfterRecording);
      await startAndHear();

      final recording = await controller().stop();
      expect(recording?.state, RecordingLifecycle.cleaning);
      expect(await controller().stop(), isNull, reason: 'it is stopping');

      expect(processing.held, 1, reason: 'there is work left');

      cleanup.done.complete();
      // Not a number of turns of the event loop: what is left includes
      // deleting the audio, which takes the file system as long as it takes.
      await processing.free;
      expect(state(), isA<RecordIdle>());
      expect((await repo.byId(recording!.id))?.state, RecordingLifecycle.ready);
      expect(summaries.drains, 1);
      expect(processing.held, 0);
      await expectRecordWorksAgain();
    });

    test('with nothing running, or one that failed, has nothing to show',
        () async {
      expect(await controller().stop(), isNull);

      await startAndHear();
      engine.emitError(StateError('recognizer died'));
      await pumpEventQueue();
      expect(await controller().stop(), isNull);
      expect(state(), isA<RecordFailed>());
    });

    test('one the archive would not finish is said, and Record still '
        'works', () async {
      await startAndHear();
      await db.customStatement(
        'CREATE TRIGGER stuck BEFORE UPDATE OF ended_at ON recordings '
        "BEGIN SELECT RAISE(ABORT, 'stuck'); END",
      );
      expect(await controller().stop(), isNull);

      expect(failure().message, contains("couldn't be saved completely"));
      expect((state() as RecordFailed).recordingEnded, isTrue);
      expect(source.stopped, isTrue);
      expect(replays.held, isFalse);
      expect(processing.held, 0);

      await db.customStatement('DROP TRIGGER stuck');
      await expectRecordWorksAgain();
    });
  });

  group('on a phone that can write no summary, Stop', () {
    /// As `AppShell` does for as long as the app runs.
    Future<void> set(Map<String, String> chosen) async {
      preferences = Preferences(chosen);
      await server.keyFor(openAiOrigin).write('sk-test');
      container
        ..invalidate(preferencesProvider)
        ..listen(summaryReadinessProvider, (_, _) {});
      await pumpEventQueue();
    }

    final openAi = {
      PreferenceKey.onlineProvider: OnlineProvider.openAi.stored,
      PreferenceKey.modelFor(OnlineProvider.openAi): 'gpt-5.1',
    };

    test('owes none', () async {
      await set(openAi);
      await startAndHear();
      await controller().stop();
      expect(summaries.owed, isEmpty);
    });

    test('owes one while the online model writes them', () async {
      await set({...openAi, PreferenceKey.onlineSummaries: 'true'});
      await startAndHear();
      await controller().stop();
      final recording = await db.select(db.recordings).getSingle();
      expect(summaries.owed, [recording.id]);
      expect(summaries.drains, 1);
    });
  });

  group('discarding', () {
    /// What is on disk for recordings, whatever their names.
    List<FileSystemEntity> kept() => audio.listSync();

    test('leaves no recording, no audio and no summary owed, and Record works '
        'again', () async {
      await startAndHear();
      expect(kept(), isNotEmpty);
      expect(replays.held, isTrue);

      await controller().discard();
      await pumpEventQueue();

      expect(state(), isA<RecordIdle>());
      expect(await repo.watchAll().first, isEmpty);
      expect(await db.select(db.recordings).get(), isEmpty);
      expect(kept(), isEmpty);
      expect(await repo.pendingSummaries(), isEmpty);
      expect(summaries.drains, 0);
      expect(source.stopped, isTrue);
      expect(replays.held, isFalse, reason: 'imports are not left waiting');

      await expectRecordWorksAgain();
    });

    test('twice is once, and with nothing running it is nothing', () async {
      await controller().discard();
      expect(state(), isA<RecordIdle>());

      await startAndHear();
      await Future.wait([controller().discard(), controller().discard()]);
      expect(engine.endCalls, 1);
      expect(state(), isA<RecordIdle>());
    });

    test('one the archive would not give up is said, and Record still '
        'works', () async {
      await startAndHear();
      await db.customStatement(
        'CREATE TRIGGER stuck BEFORE UPDATE OF deleted_at ON recordings '
        "BEGIN SELECT RAISE(ABORT, 'stuck'); END",
      );
      await controller().discard();

      expect(failure().message, contains("couldn't be discarded"));
      expect((state() as RecordFailed).recordingEnded, isTrue);
      expect(source.stopped, isTrue);
      expect(replays.held, isFalse);

      await db.customStatement('DROP TRIGGER stuck');
      await expectRecordWorksAgain();
    });
  });

  group('names from the calendar', () {
    /// In it now, whenever this runs.
    CalendarEvent meeting(String title) => CalendarEvent(
      title: title,
      begin: DateTime.now().subtract(const Duration(minutes: 5)),
      end: DateTime.now().add(const Duration(hours: 1)),
    );

    Future<String> title() async =>
        (await repo.watchAll().first).single.recording.title;
    final time = matches(RegExp(r'^\d{4}-\d\d-\d\d \d\d:\d\d$'));

    test('are not looked for until they are turned on', () async {
      calendar.events = [meeting('Harbour project')];
      await startAndHear();
      expect(calendar.reads, isEmpty);
      expect(calendar.looks + calendar.requests, 0);
      expect(await title(), time);
    });

    test('the meeting names the recording, live or deferred', () async {
      calendar.events = [meeting('Harbour project')];
      await prefer(PreferenceKey.namesFromCalendar);
      await startAndHear();
      expect(await title(), 'Harbour project');
      expect(calendar.requests, 0, reason: 'nobody is asked mid-recording');

      preferences = const Preferences({
        PreferenceKey.namesFromCalendar: 'true',
        PreferenceKey.deferredTranscription: 'true',
      });
      await controller().stop();
      await pumpEventQueue();
      container.invalidate(preferencesProvider);
      await container.read(preferencesProvider.future);
      calendar.events = [meeting('Budget review')];
      await expectRecordWorksAgain();
      final titles = [
        for (final summary in await repo.watchAll().first)
          summary.recording.title,
      ];
      expect(titles, unorderedEquals(['Harbour project', 'Budget review']));
    });

    test('the microphone does not wait for them', () async {
      calendar
        ..events = [meeting('Harbour project')]
        ..busy = Completer<void>();
      await prefer(PreferenceKey.namesFromCalendar);

      await startAndHear();
      expect(source.started, isTrue);
      expect(calendar.reads, hasLength(1), reason: 'and still no answer');
      expect(await title(), time);

      calendar.busy?.complete();
      await pumpEventQueue();
      expect(await title(), 'Harbour project');
    });

    test('one that arrives after Stop still names it', () async {
      calendar
        ..events = [meeting('Harbour project')]
        ..busy = Completer<void>();
      await prefer(PreferenceKey.namesFromCalendar);
      await startAndHear();
      final stopped = await controller().stop();
      expect(stopped?.title, time);

      calendar.busy?.complete();
      await pumpEventQueue();
      expect(await title(), 'Harbour project');
    });

    test('one that arrives after Discard brings nothing back', () async {
      calendar
        ..events = [meeting('Harbour project')]
        ..busy = Completer<void>();
      await prefer(PreferenceKey.namesFromCalendar);
      await startAndHear();
      await controller().discard();

      calendar.busy?.complete();
      await pumpEventQueue();
      expect(await db.select(db.recordings).get(), isEmpty);
      expect(state(), isA<RecordIdle>());
    });

    test('a calendar that breaks leaves the time, and the recording '
        'running', () async {
      calendar.failure = StateError('no provider');
      await prefer(PreferenceKey.namesFromCalendar);
      await startAndHear();
      expect(calendar.reads, hasLength(1));
      expect(await title(), time);
      expect(controller().isRecording, isTrue);
    });
  });

  group('a speech model that could not be fetched', () {
    test('always names the model and leads to Models', () {
      for (final kind in FailureKind.values) {
        const download = 'raw download message';
        final cause = AppFailure(kind, download);
        final shown = speechModelFailure(cause);

        expect(shown.kind, FailureKind.modelMissing, reason: kind.name);
        expect(shown.message, contains('speech model'), reason: kind.name);
        expect(
          shown.message,
          anyOf(contains('Record'), contains('Models')),
          reason: '${kind.name} says what to do next',
        );
        expect(shown.message, isNot(contains(download)));
        expect(shown.cause, cause);
      }
    });
  });
}
