/// No language model beside an import, from the moment a file is accepted
/// until what follows it has run.
///
/// The app was killed on the S23 with Gemma loaded beside a file that was being
/// read. So this is the real wiring, with the real scheduler and the questions
/// everything asks before it loads a model. Only the decoder, the recogniser and
/// the models are fakes.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/capture/asr/deferred_transcriber.dart';
import 'package:minute/features/capture/background/recording_keep_alive.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/capture/transcript_follow_up.dart';
import 'package:minute/features/cleanup/summary_service.dart';
import 'package:minute/features/import/audio_files.dart';
import 'package:minute/features/import/import_providers.dart';
import 'package:minute/features/import/transcode_isolate.dart';
import 'package:minute/features/import/transcoder.dart';
import 'package:minute/features/index/index_service.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:path/path.dart' as p;

import '../../support/fakes.dart';
import '../../support/llm_fakes.dart';

class _Capture extends CaptureController {
  @override
  RecordUiState build() => const RecordIdle();
}

/// Writes nothing, and says what it was asked for.
class _Summaries extends SummaryController {
  _Summaries(this._events);
  final List<String> _events;

  @override
  Map<int, SummaryState> build() => const {};

  @override
  Future<void> summarize(
    int recordingId, {
    SummaryShape? as,
    SummaryPlace place = SummaryPlace.automatic,
  }) async => _events.add('summary');
}

class _Index extends Fake implements IndexService {
  _Index(this._events);
  final List<String> _events;

  @override
  Future<void> readOwed([int? recordingId]) async => _events.add('index');

  @override
  Future<void> catchUp() async => _events.add('catch up');
}

/// Takes the recogniser as the real one does, and leaves a language model
/// behind, as cleanup does.
class _Transcriber extends Fake implements DeferredTranscriber {
  _Transcriber(this._scheduler, this._recordings, this._events);
  final InferenceScheduler _scheduler;
  final RecordingRepository _recordings;
  final List<String> _events;

  Completer<void>? under;

  @override
  bool isBusy = false;

  @override
  Stream<TranscriptionProgress> get progress => const Stream.empty();

  @override
  Future<Result<void>> transcribe(
    int recordingId,
    AsrModelPaths modelPaths, {
    bool replace = false,
  }) async {
    isBusy = true;
    final release = _scheduler.claimRecogniser();
    _events.add('replay');
    await under?.future;
    release();
    _events.add(_scheduler.recognising ? 'cleanup refused' : 'cleanup');
    _scheduler.markResident(ModelSlot.llm, gemmaOnGpu);
    await _recordings.setState(recordingId, RecordingLifecycle.ready);
    isBusy = false;
    return const Ok(null);
  }
}

class _Port implements AudioFilePort {
  /// Copies into staging what was shared, as the platform does when asked.
  IncomingAudio Function()? shared;

  @override
  Stream<void> get sharedAvailable => const Stream.empty();

  @override
  Future<List<IncomingAudio>> pick(Directory dest) async => const [];

  @override
  Future<List<IncomingAudio>> takeShared(Directory dest) async {
    final copy = shared;
    shared = null;
    return [if (copy != null) copy()];
  }
}

/// Whether work nobody asked for may start: older recordings read into the
/// index, and everything else that waits its turn.
final _mayStart = Provider<({bool Function() index, bool Function() others})>(
  (ref) => (index: () => mayCatchUpNow(ref), others: () => mayWorkUnasked(ref)),
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late AppDatabase db;
  late DriftRecordingRepository repo;
  late InferenceScheduler scheduler;
  late _Transcriber transcriber;
  late _Port port;
  late ProviderContainer container;

  /// What happened, in order.
  late List<String> events;

  /// The files being read, for the test to finish.
  late List<Completer<void>> reading;

  Directory inTemp(String name) => Directory(p.join(temp.path, name));

  setUp(() async {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    temp = Directory.systemTemp.createTempSync('minute_import_memory');
    inTemp('imports').createSync();
    inTemp('recordings').createSync();
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    events = [];
    reading = [];
    // Plenty, on the tier that lets both models stay: what keeps them apart
    // must not be the phone running out.
    scheduler = InferenceScheduler(
      memoryProbe: FakeMemoryProbe(availableBytes: 7 * (1 << 30)),
    )..registerUnloader(ModelSlot.llm, () async => events.add('model out'));
    await scheduler.start();
    expect(scheduler.coResident, isTrue);
    transcriber = _Transcriber(scheduler, repo, events);
    port = _Port();

    container = ProviderContainer(
      overrides: [
        fakeModelTransfers(),
        audioFilePortProvider.overrideWithValue(port),
        importStagingRootProvider.overrideWith(
          (ref) async => inTemp('imports'),
        ),
        chunkDirectoryProvider.overrideWith(
          (ref) async => inTemp('recordings'),
        ),
        recordingRepositoryProvider.overrideWithValue(repo),
        inferenceSchedulerProvider.overrideWithValue(scheduler),
        inferenceReadyProvider.overrideWith((ref) async => scheduler),
        captureControllerProvider.overrideWith(_Capture.new),
        requiredModelsProvider.overrideWith((ref) async => const []),
        asrModelPathsProvider.overrideWith(
          (ref) async => AsrModelPaths.senseVoice(
            modelId: 'sensevoice',
            modelPath: '/models/model.int8.onnx',
            tokensPath: '/models/tokens.txt',
            vadModelPath: '/models/silero_vad.onnx',
          ),
        ),
        deferredTranscriberProvider.overrideWith((ref) async => transcriber),
        transcriptionProgressProvider.overrideWith(
          (ref) => const Stream.empty(),
        ),
        processingKeepAliveProvider.overrideWithValue(
          const NoopProcessingKeepAlive(),
        ),
        llmReadinessProvider.overrideWithValue(LlmReadiness.ready),
        summaryReadinessProvider.overrideWithValue(LlmReadiness.ready),
        summaryControllerProvider.overrideWith(() => _Summaries(events)),
        summaryServiceProvider.overrideWith((ref) async => null),
        embeddingQueueProvider.overrideWith((ref) async => null),
        indexServiceProvider.overrideWith((ref) async => _Index(events)),
        transcodeStarterProvider.overrideWithValue(({
          required sourcePath,
          required outDir,
          onProgress,
        }) {
          events.add('read');
          final done = Completer<void>();
          reading.add(done);
          return TranscodeJob(
            done.future.then(
              (_) => const TranscodeResult(
                chunks: 1,
                duration: Duration(hours: 1),
                bytes: 64,
                sourceSampleRate: 44100,
                recordedAt: null,
              ),
            ),
            () async {},
          );
        }),
      ],
    );
    container.listen(indexWaitProvider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    await scheduler.dispose();
    await db.close();
    temp.deleteSync(recursive: true);
  });

  /// A file as the platform leaves it in staging.
  IncomingAudio staged(String id) {
    final dir = Directory(p.join(temp.path, 'imports', id))..createSync();
    final file = File(p.join(dir.path, '$id.m4a'))
      ..writeAsBytesSync([1, 2, id.codeUnits.last]);
    return IncomingAudio(path: file.path, name: '$id.m4a');
  }

  /// Real files and a real database take as long as they take.
  Future<void> until(bool Function() happened) async {
    final clock = Stopwatch()..start();
    while (!happened()) {
      expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
  }

  Future<Result<void>> loadLanguageModel() => scheduler.reserve(
    ModelSlot.llm,
    const ModelMemoryEstimate.resident(1 << 30),
  );

  void nothingMayStart() {
    final may = container.read(_mayStart);
    expect(may.index(), isFalse, reason: 'older recordings for the index');
    expect(may.others(), isFalse, reason: 'names, search, the index');
    expect(container.read(summaryQueueProvider).canRun(), isFalse);
  }

  test('while a file is read, no language model is loaded or can be', () async {
    scheduler.markResident(ModelSlot.llm, gemmaOnGpu);
    final queue = await container.read(importQueueProvider.future);
    await queue.add([staged('one')]);
    nothingMayStart();

    await until(() => reading.isNotEmpty);
    expect(events, ['model out', 'read']);
    expect(scheduler.residentSlots, isNot(contains(ModelSlot.llm)));
    nothingMayStart();
    expect(
      (await loadLanguageModel()).failureOrNull?.kind,
      FailureKind.outOfMemory,
      reason: 'a question to Ask is refused as during a transcription',
    );
  });

  test('what an import is followed by comes after the last file, and is the '
      'first to use a language model', () async {
    final queue = await container.read(importQueueProvider.future);
    await queue.add([staged('one'), staged('two')]);

    await until(() => reading.length == 1);
    reading[0].complete();
    await until(() => reading.length == 2);
    nothingMayStart();
    expect(events, [
      'read',
      'replay',
      'cleanup',
      'model out',
      'read',
    ], reason: 'what the first cleanup loaded makes room for the second file');

    events.clear();
    reading[1].complete();
    await until(() => events.contains('catch up'));
    expect(events, [
      'replay',
      'cleanup',
      'summary',
      'summary',
      'index',
      'catch up',
    ]);
    final may = container.read(_mayStart);
    expect(may.index(), isTrue);
    expect(may.others(), isTrue);
    expect((await loadLanguageModel()).isOk, isTrue);
  });

  test('during the replay, its own claim is the only one', () async {
    final replaying = transcriber.under = Completer<void>();
    final queue = await container.read(importQueueProvider.future);
    await queue.add([staged('one')]);
    await until(() => reading.isNotEmpty);
    reading.single.complete();
    await until(() => events.contains('replay'));
    nothingMayStart();
    expect((await loadLanguageModel()).isOk, isFalse);
    replaying.complete();
    await until(() => events.contains('catch up'));
    expect(events, contains('cleanup'));
  });

  for (final (name, arrive) in [
    (
      'that a killed process left',
      (_Port _, IncomingAudio Function() file) => file(),
    ),
    (
      'that was shared while the app was closed',
      (_Port port, IncomingAudio Function() file) => port.shared = file,
    ),
  ]) {
    test('a file $name holds everything up once the app has started', () async {
      final older = await repo.startRecording(
        uuid: 'older',
        title: 'Older',
        startedAt: DateTime(2026),
        asrModelId: 'sensevoice',
        effectiveSampleRate: 16000,
      );
      await repo.setState(older.id, RecordingLifecycle.ready);
      await repo.markSummaryPending(older.id);

      arrive(port, () => staged('one'));
      await container.read(importControllerProvider.notifier).start();
      nothingMayStart();
      await container.pump();
      expect(container.read(indexWaitProvider), IndexWait.importing);

      // What the app does at launch.
      await container.read(summaryQueueProvider).drain();
      expect(events, isNot(contains('summary')));

      await until(() => reading.isNotEmpty);
      nothingMayStart();
      reading.single.complete();
      await until(() => events.contains('catch up'));
      expect(
        events.where((event) => event == 'summary'),
        hasLength(2),
        reason: 'the one that waited, and the one of the import',
      );
      await container.pump();
      expect(container.read(indexWaitProvider), isNull);
    });
  }
}
