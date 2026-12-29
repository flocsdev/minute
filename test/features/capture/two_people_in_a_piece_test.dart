/// A piece of speech with two people in it founds no voice, whichever way it
/// was transcribed.
///
/// The engine measures it and `ProvisionalVoices` decides on it, and three
/// callers carry the number between the two. One that dropped it would raise
/// no error: the archive would only fill up with people who do not exist.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/capture/asr/deferred_transcriber.dart';
import 'package:minute/features/capture/capture_session.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/speakers/speaker_attributor.dart';
import 'package:minute/features/speakers/speaker_resolver.dart';

import '../../support/fakes.dart';

const _modelId = 'campplus-sv-zh-en-16k-common-advanced';

void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late FakeAudioSource source;
  late FakeAsrEngine engine;
  late Directory chunks;

  final paths = AsrModelPaths.senseVoice(
    modelId: 'sensevoice-small-int8-2024-07-17',
    modelPath: '/models/model.int8.onnx',
    tokensPath: '/models/tokens.txt',
    vadModelPath: '/models/silero_vad.onnx',
  );

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    source = FakeAudioSource();
    engine = FakeAsrEngine();
    chunks = Directory.systemTemp.createTempSync('minute_two_people');
    File('${chunks.path}/chunk_00000.wav').writeAsBytesSync(const [0]);
  });

  tearDown(() async {
    await engine.dispose();
    await source.dispose();
    await db.close();
    if (chunks.existsSync()) chunks.deleteSync(recursive: true);
  });

  /// No floor, so one piece is enough to found a voice.
  SpeakerAttributor attributor() => SpeakerAttributor(
    repository: repo,
    tuning: const SpeakerTuning(
      matchDistanceThreshold: 0.48,
      ignoresMixedPieces: true,
    ),
    embeddingModelId: _modelId,
  );

  /// Two lines: the first is two people, the second is one.
  void say() {
    engine
      ..emitSegment(
        text: 'SHALL WE YES',
        start: Duration.zero,
        end: const Duration(seconds: 6),
        embedding: Float32List.fromList([1, 0]),
        halvesApart: 0.7,
      )
      ..emitSegment(
        text: 'LET US START',
        start: const Duration(seconds: 7),
        end: const Duration(seconds: 12),
        embedding: Float32List.fromList([0, 1]),
        halvesApart: 0.2,
      );
  }

  Future<void> expectOnlyTheSecondIsAVoice(int recordingId) async {
    final voice = (await repo.speakerProfiles()).single.speaker.id;
    final lines = await repo.segmentsOf(recordingId);
    expect([for (final line in lines) line.speakerId], [null, voice]);
  }

  Future<int> finished() async {
    final recording = await repo.startRecording(
      uuid: 'r1',
      title: 'Planning',
      startedAt: DateTime(2026, 12, 1),
      asrModelId: paths.modelId,
      effectiveSampleRate: 16000,
    );
    await repo.finishRecording(
      recordingId: recording.id,
      endedAt: DateTime(2026, 12, 1, 0, 1),
      duration: const Duration(minutes: 1),
      audioPath: chunks.path,
      audioBytes: 1,
      audioRetained: true,
    );
    return recording.id;
  }

  test('while recording', () async {
    final session = CaptureSession(
      source: source,
      engine: engine,
      repository: repo,
      modelPaths: paths,
      chunkDirectory: chunks,
      attributor: attributor(),
    );
    addTearDown(session.dispose);
    final id = await session.start(uuid: 'live', title: 'Planning');
    source.emitSamples(1600);
    await pumpEventQueue();
    say();
    await pumpEventQueue();
    await session.stop();
    await expectOnlyTheSecondIsAVoice(id!);
  });

  for (final again in [false, true]) {
    test(again ? 'when transcribed again' : 'when transcribed later', () async {
      final id = await finished();
      if (again) {
        // A transcript without a single name has none to carry over.
        await repo.appendSegments(id, const [
          NewSegment(
            idx: 0,
            start: Duration.zero,
            end: Duration(seconds: 12),
            text: 'SHALL WE',
          ),
        ]);
        await repo.setState(id, RecordingLifecycle.ready);
      }
      engine.onFeedFile = (_) async => say();
      final transcriber = DeferredTranscriber(
        repository: repo,
        engine: engine,
        attributor: attributor(),
      );
      addTearDown(transcriber.dispose);

      final result = await transcriber.transcribe(id, paths, replace: again);

      expect(result.failureOrNull?.message, isNull);
      await expectOnlyTheSecondIsAVoice(id);
    });
  }
}
