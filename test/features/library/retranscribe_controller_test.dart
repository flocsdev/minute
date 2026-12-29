/// The wiring around *Transcribe again*: the language is for this run only,
/// the job is visible while it runs, and the summary is owed again only when
/// the transcript actually changed. And around *Transcribe now*: what the
/// recording was owed follows its transcript.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/capture/asr/deferred_transcriber.dart';
import 'package:minute/features/capture/background/recording_keep_alive.dart';
import 'package:minute/features/cleanup/summary_queue.dart';
import 'package:minute/features/cleanup/summary_service.dart';
import 'package:minute/features/index/index_service.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/library/retranscribe_controller.dart';
import 'package:minute/features/search/embedding_queue.dart';
import 'package:path/path.dart' as p;

import '../../support/fakes.dart';

class CountingKeepAlive implements ProcessingKeepAlive {
  int held = 0;

  @override
  Future<void> acquire() async => held++;

  @override
  Future<void> release() async => held--;
}

class RecordingEmbeddingQueue extends Fake implements EmbeddingQueue {
  final List<Set<int>?> drains = [];

  @override
  Future<void> drain({Set<int>? only}) async => drains.add(only);
}

class RecordingIndexReader extends Fake implements IndexService {
  final List<int?> read = [];
  Object? error;

  /// Called at the start of each.
  void Function()? onRead;

  /// How many had been read when the rest was let go on.
  final List<int> catchUps = [];

  /// Never finishes, as with hours of recordings to read.
  @override
  Future<void> catchUp() {
    catchUps.add(read.length);
    return Completer<void>().future;
  }

  @override
  Future<void> readOwed([int? recordingId]) async {
    onRead?.call();
    read.add(recordingId);
    if (error case final error?) throw error;
  }
}

/// Names older recordings, and remembers whether it was let.
class RecordingNamer extends Fake implements SummaryService {
  final List<bool> allowed = [];
  Object? error;

  /// Called at the start of each.
  void Function()? onName;

  @override
  Future<void> nameOwed({required bool Function() mayStart}) async {
    onName?.call();
    allowed.add(mayStart());
    if (error case final error?) throw error;
  }
}

void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late FakeAsrEngine engine;
  late DeferredTranscriber transcriber;
  late Directory chunkRoot;
  late CountingKeepAlive keepAlive;
  late List<int> summarized;
  late RecordingEmbeddingQueue embeddings;
  late RecordingIndexReader index;
  late RecordingNamer namer;

  const paths = AsrModelPaths(
    modelId: 'whisper-small-int8',
    architecture: AsrArchitecture.whisper,
    assetPaths: {},
    vadModelPath: '/models/silero_vad.onnx',
  );

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    engine = FakeAsrEngine();
    transcriber = DeferredTranscriber(repository: repo, engine: engine);
    chunkRoot = Directory.systemTemp.createTempSync('minute_again_ctrl');
    keepAlive = CountingKeepAlive();
    summarized = [];
    embeddings = RecordingEmbeddingQueue();
    index = RecordingIndexReader();
    namer = RecordingNamer();
  });

  tearDown(() async {
    await transcriber.dispose();
    await engine.dispose();
    await db.close();
    chunkRoot.deleteSync(recursive: true);
  });

  ProviderContainer container({
    LlmReadiness readiness = LlmReadiness.ready,
    String? settingsLanguage,
    bool modelMissing = false,
    Object? summaryError,
  }) {
    final c = ProviderContainer(
      overrides: [
        recordingRepositoryProvider.overrideWithValue(repo),
        deferredTranscriberProvider.overrideWith((ref) async => transcriber),
        asrModelSpecProvider.overrideWith((ref) async => whisperSmallInt8),
        asrModelPathsProvider.overrideWith(
          (ref) async =>
              modelMissing ? null : paths.withForcedLanguage(settingsLanguage),
        ),
        processingKeepAliveProvider.overrideWithValue(keepAlive),
        llmReadinessProvider.overrideWithValue(readiness),
        summaryQueueProvider.overrideWithValue(
          SummaryQueue(
            repository: repo,
            summarize: (id) async {
              summarized.add(id);
              await repo.clearSummaryPending(id);
            },
            keepAlive: const NoopProcessingKeepAlive(),
            canRun: () => summaryError == null
                ? readiness == LlmReadiness.ready
                : throw summaryError,
          ),
        ),
        embeddingQueueProvider.overrideWith((ref) async => embeddings),
        indexServiceProvider.overrideWith((ref) async => index),
        summaryServiceProvider.overrideWith((ref) async => namer),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<int> finished() async {
    final recording = await repo.startRecording(
      uuid: 'ctrl-${DateTime.now().microsecondsSinceEpoch}',
      title: 'Planungsrunde',
      startedAt: DateTime(2026, 10, 1),
      asrModelId: 'qwen3-asr-0.6b-int8-2026-03-25',
      effectiveSampleRate: 16000,
    );
    final dir = Directory(p.join(chunkRoot.path, '${recording.id}'))
      ..createSync();
    File(p.join(dir.path, 'chunk_00000.wav')).writeAsBytesSync(const [0]);
    await repo.appendSegments(recording.id, const [
      NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 3),
        text: '是的',
      ),
    ]);
    await repo.finishRecording(
      recordingId: recording.id,
      endedAt: DateTime(2026, 10, 1, 0, 1),
      duration: const Duration(minutes: 1),
      audioPath: dir.path,
      audioRetained: true,
    );
    await repo.setState(recording.id, RecordingLifecycle.ready);
    return recording.id;
  }

  /// Captured to be transcribed later, and the app closed before it was.
  Future<int> owed() async {
    final id = await finished();
    await repo.deleteSegments(id);
    await repo.setState(id, RecordingLifecycle.transcribing);
    await repo.markSummaryPending(id);
    return id;
  }

  /// The follow-up is handed off, not awaited.
  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 20 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  void hears(String text) => engine.onFeedFile = (_) async =>
      engine.emitSegment(
        text: text,
        start: Duration.zero,
        end: const Duration(seconds: 3),
      );

  test('the language reaches this run and not Settings', () async {
    final id = await finished();
    final c = container(settingsLanguage: 'en');
    hears('JA GENAU');

    await c.read(retranscribeProvider.notifier).start(id, language: 'de');

    expect((await repo.byId(id))?.asrLanguage, 'de');
    expect(engine.loadedKey, 'whisper-small-int8@de');
    // The setting is untouched: the provider still builds English paths.
    expect((await c.read(asrModelPathsProvider.future))?.forcedLanguage, 'en');
  });

  test('Automatic tells the recogniser nothing', () async {
    final id = await finished();
    final c = container(settingsLanguage: 'en');
    hears('JA GENAU');

    await c.read(retranscribeProvider.notifier).start(id, language: null);

    expect((await repo.byId(id))?.asrLanguage, isNull);
    expect(engine.loadedKey, 'whisper-small-int8');
  });

  test('running is visible, and success clears it', () async {
    final id = await finished();
    final c = container();
    final seen = <RetranscribeJob?>[];
    c.listen(
      retranscribeProvider.select((m) => m[id]),
      (_, next) => seen.add(next),
    );
    hears('JA GENAU');

    await c.read(retranscribeProvider.notifier).start(id, language: 'de');

    expect(seen.first, isA<RetranscribeRunning>());
    expect((seen.first as RetranscribeRunning?)?.language, 'de');
    expect(seen.last, isNull);
  });

  test('success owes the summary again and writes it', () async {
    final id = await finished();
    final c = container();
    hears('JA GENAU');

    await c.read(retranscribeProvider.notifier).start(id, language: 'de');
    await until(() => summarized.isNotEmpty);

    expect(summarized, [id]);
    await until(() => embeddings.drains.isNotEmpty);
    expect(embeddings.drains, [
      {id},
    ]);
  });

  test('a failure stays visible, and nothing is owed', () async {
    final id = await finished();
    final c = container();
    engine.onFeedFile = (_) async {};

    await c.read(retranscribeProvider.notifier).start(id, language: 'de');
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final job = c.read(retranscribeProvider)[id];
    expect(job, isA<RetranscribeFailed>());
    expect((job as RetranscribeFailed?)?.message, contains('unchanged'));
    expect(summarized, isEmpty);
    expect((await repo.byId(id))?.summaryPending, isFalse);

    c.read(retranscribeProvider.notifier).dismiss(id);
    expect(c.read(retranscribeProvider)[id], isNull);
  });

  test('the keep-alive is given back either way', () async {
    final id = await finished();
    final c = container();
    engine.onFeedFile = (_) async {};

    await c.read(retranscribeProvider.notifier).start(id, language: 'de');
    expect(keepAlive.held, 0);

    hears('JA GENAU');
    await c.read(retranscribeProvider.notifier).start(id, language: 'de');
    await until(() => keepAlive.held == 0);
    expect(keepAlive.held, 0);
  });

  group('Transcribe now', () {
    test('writes the owed summary, then embeds the recording', () async {
      final id = await owed();
      final c = container();
      hears('JA GENAU');

      final result = await c
          .read(retranscribeProvider.notifier)
          .transcribeOwed(id);
      await until(() => embeddings.drains.isNotEmpty && keepAlive.held == 0);

      expect(result.isOk, isTrue);
      expect((await repo.byId(id))?.state, RecordingLifecycle.ready);
      expect(summarized, [id]);
      expect(embeddings.drains, [
        {id},
      ]);
      expect(keepAlive.held, 0);
      // Not a *Transcribe again* job: the screen announces those.
      expect(c.read(retranscribeProvider), isEmpty);
    });

    test('reads it into the index last, and lets go only then', () async {
      final id = await owed();
      final c = container();
      hears('JA GENAU');
      final before = <Object>[];
      index.onRead = () => before.addAll([
        ...summarized,
        for (final embedded in embeddings.drains) ?embedded,
        ...namer.allowed,
        keepAlive.held,
      ]);

      await c.read(retranscribeProvider.notifier).transcribeOwed(id);
      await until(() => index.read.isNotEmpty && keepAlive.held == 0);

      expect(before, [
        id,
        {id},
        true,
        1,
      ]);
      expect(index.read, [id]);
      // The rest is read after it, and nothing is held for that.
      expect(index.catchUps, [1]);
      expect(keepAlive.held, 0);
    });

    test('names older recordings once its own search vectors are there, and '
        'embeds nothing for it', () async {
      final id = await owed();
      final c = container();
      hears('JA GENAU');
      final before = <Object>[];
      namer.onName = () => before.addAll([
        ...summarized,
        for (final embedded in embeddings.drains) ?embedded,
        index.read.length,
      ]);

      await c.read(retranscribeProvider.notifier).transcribeOwed(id);
      await until(() => index.read.isNotEmpty && keepAlive.held == 0);

      expect(before, [
        id,
        {id},
        0,
      ]);
      expect(embeddings.drains, hasLength(1), reason: 'that is the backfill\'s');
    });

    test('names that could not be given fail nothing after them', () async {
      final id = await owed();
      final c = container();
      hears('JA GENAU');
      namer.error = StateError('no');

      final result = await c
          .read(retranscribeProvider.notifier)
          .transcribeOwed(id);
      await until(() => index.read.isNotEmpty && keepAlive.held == 0);

      expect(result.isOk, isTrue);
      expect(namer.allowed, hasLength(1));
      expect(index.read, [id]);
      expect(keepAlive.held, 0);
    });

    test('no name is started without a model that is ready', () async {
      final id = await owed();
      final c = container(readiness: LlmReadiness.notDownloaded);
      hears('JA GENAU');

      await c.read(retranscribeProvider.notifier).transcribeOwed(id);
      await until(() => namer.allowed.isNotEmpty && keepAlive.held == 0);

      expect(namer.allowed, [false]);
    });

    test('an index that cannot be read into fails nothing', () async {
      final id = await owed();
      final c = container();
      hears('JA GENAU');
      index.error = StateError('no');

      final result = await c
          .read(retranscribeProvider.notifier)
          .transcribeOwed(id);
      await until(() => index.read.isNotEmpty && keepAlive.held == 0);

      expect(result.isOk, isTrue);
      expect(summarized, [id]);
      expect(keepAlive.held, 0);
    });

    test('a failed transcription starts nothing after it', () async {
      final id = await owed();
      final c = container();
      engine.onFeedFile = (_) async => throw StateError('recogniser died');

      final result = await c
          .read(retranscribeProvider.notifier)
          .transcribeOwed(id);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(result.failureOrNull?.message, isNotEmpty);
      expect(summarized, isEmpty);
      expect(embeddings.drains, isEmpty);
      expect(keepAlive.held, 0);
    });

    test('nor does one stopped for a recording', () async {
      final id = await owed();
      // Another recording's summary is owed, and must not start either.
      await repo.markSummaryPending(await finished());
      final c = container();
      await transcriber.hold();

      final result = await c
          .read(retranscribeProvider.notifier)
          .transcribeOwed(id);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(result.failureOrNull?.kind, FailureKind.cancelled);
      expect(summarized, isEmpty);
      expect(embeddings.drains, isEmpty);
      expect(keepAlive.held, 0);
    });

    test('says when there is no speech model', () async {
      final id = await owed();
      final c = container(modelMissing: true);

      final result = await c
          .read(retranscribeProvider.notifier)
          .transcribeOwed(id);

      expect(
        result.failureOrNull?.message,
        'The transcription model is not on this device.',
      );
      expect(keepAlive.held, 0);
    });

    test('a follow-up that fails is not a failed transcription', () async {
      final id = await owed();
      final c = container(summaryError: StateError('queue broke'));
      hears('JA GENAU');

      final result = await c
          .read(retranscribeProvider.notifier)
          .transcribeOwed(id);
      await until(() => keepAlive.held == 0);

      expect(result.isOk, isTrue);
      expect(keepAlive.held, 0);
    });
  });
}
