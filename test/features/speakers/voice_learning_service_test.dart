/// *Learn voices again*, with the isolate faked and a real database.
///
/// What these defend: a voice the selected model does not know is learned
/// from its kept audio; a voice whose lines disagree — two people the old
/// model merged — is not learned as one; and Record always wins.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/speakers/voice_learning_isolate.dart';
import 'package:minute/features/speakers/voice_learning_service.dart';

import '../../support/llm_fakes.dart';

const gb = 1 << 30;
const oldModel = 'campplus-sv-en-voxceleb-16k';
const newModel = 'campplus-sv-zh-en-16k-common-advanced';

Float32List vectorAt(double angle, {int dim = 8}) {
  final v = Float32List(dim);
  v[0] = math.cos(angle);
  v[1] = math.sin(angle);
  return v;
}

void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late InferenceScheduler scheduler;

  setUp(() async {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    scheduler = InferenceScheduler(
      memoryProbe: FakeMemoryProbe(totalBytes: 8 * gb, availableBytes: 6 * gb),
      tierOverride: ResidencyTier.coResident,
    );
    await scheduler.start();
  });

  tearDown(() async {
    await scheduler.dispose();
    await db.close();
  });

  /// A recording with kept audio and [lines] 4-second lines, all by
  /// [speakerId].
  Future<Recording> heard(String uuid, int speakerId, int lines) async {
    final r = await repo.startRecording(
      uuid: uuid,
      title: 'Weekly sync',
      startedAt: DateTime(2026, 9, 1),
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    await repo.appendSegments(r.id, [
      for (var i = 0; i < lines; i++)
        NewSegment(
          idx: i,
          start: Duration(seconds: i * 5),
          end: Duration(seconds: i * 5 + 4),
          text: 'Line $i of the weekly sync.',
        ),
    ]);
    for (var i = 0; i < lines; i++) {
      await repo.attributeSegment(
        recordingId: r.id,
        idx: i,
        speakerId: speakerId,
      );
    }
    await repo.finishRecording(
      recordingId: r.id,
      endedAt: DateTime(2026, 9, 1, 0, 5),
      duration: const Duration(minutes: 5),
      audioPath: '/audio/$uuid',
      audioRetained: true,
    );
    return r;
  }

  VoiceLearningService service(
    List<Float32List?> Function(VoiceEmbeddingRequest) embeddings,
  ) => VoiceLearningService(
    repository: repo,
    scheduler: scheduler,
    embeddingModelPath: '/models/campplus.onnx',
    embeddingModelId: newModel,
    matchDistanceThreshold: 0.5,
    run: (request) async => VoiceEmbeddingOk(embeddings(request)),
    chunksOf: (path) async =>
        (paths: ['$path/chunk_00000.wav'], bytes: 9600000, missing: 0),
  );

  test(
    'a voice the new model does not know is learned from kept audio',
    () async {
      final maya = await repo.enrollSpeaker(
        name: 'Maya',
        embedding: vectorAt(2),
        embeddingModelId: oldModel,
      );
      await heard('r1', maya, 3);

      final result = await service(
        (request) => [for (final _ in request.spans) vectorAt(0.05)],
      ).learn();

      final outcome = result.valueOrNull!;
      expect(outcome.learned, 1);
      expect(outcome.unlearned, 0);
      expect(outcome.recordingsRead, 1);
      final profile = (await repo.speakerProfilesIn(newModel)).single;
      expect(profile.speaker.displayName, 'Maya');
      expect(profile.sampleCount, 3);
    },
  );

  test('lines that are two people are not learned as one', () async {
    // The retired model merged different people. Half of "Maya"'s lines are
    // someone else, and the new model hears that: no majority, no profile.
    final maya = await repo.enrollSpeaker(
      name: 'Maya',
      embedding: vectorAt(2),
      embeddingModelId: oldModel,
    );
    await heard('r1', maya, 4);

    final result = await service(
      (request) => [
        for (var i = 0; i < request.spans.length; i++)
          vectorAt(i.isEven ? 0 : math.pi / 2),
      ],
    ).learn();

    expect(result.valueOrNull!.learned, 0);
    expect(result.valueOrNull!.unlearned, 1);
    expect(await repo.speakerProfilesIn(newModel), isEmpty);
  });

  test('a stray line is dropped and the rest are kept', () async {
    final maya = await repo.enrollSpeaker(
      name: 'Maya',
      embedding: vectorAt(2),
      embeddingModelId: oldModel,
    );
    await heard('r1', maya, 5);

    await service(
      (request) => [
        for (var i = 0; i < request.spans.length; i++)
          vectorAt(i == 2 ? math.pi : 0.02 * i),
      ],
    ).learn();

    expect((await repo.speakerProfilesIn(newModel)).single.sampleCount, 4);
  });

  test('only the longest lines, and none under two seconds', () async {
    final maya = await repo.enrollSpeaker(
      name: 'Maya',
      embedding: vectorAt(2),
      embeddingModelId: oldModel,
    );
    await heard('r1', maya, 10);
    var asked = 0;

    await service((request) {
      asked = request.spans.length;
      return [for (final _ in request.spans) vectorAt(0)];
    }).learn();

    expect(asked, VoiceLearningService.linesPerRecording);
  });

  test('voices the model already knows are left alone', () async {
    final maya = await repo.enrollSpeaker(
      name: 'Maya',
      embedding: vectorAt(0),
      embeddingModelId: newModel,
    );
    await heard('r1', maya, 3);
    var ran = false;

    final result = await service((request) {
      ran = true;
      return const [];
    }).learn();

    expect(ran, isFalse);
    expect(result.valueOrNull!.learned, 0);
  });

  test(
    'Record wins: the run stops at the next recording and says so',
    () async {
      final maya = await repo.enrollSpeaker(
        name: 'Maya',
        embedding: vectorAt(2),
        embeddingModelId: oldModel,
      );
      await heard('r1', maya, 3);
      await heard('r2', maya, 3);
      var recording = false;
      var reads = 0;

      final result = await service((request) {
        reads++;
        recording = true; // Record pressed during the first recording.
        return [for (final _ in request.spans) vectorAt(0)];
      }).learn(shouldYield: () => recording);

      expect(reads, 1);
      expect(result.valueOrNull!.stoppedEarly, isTrue);
      // What it learned before stopping is kept.
      expect(result.valueOrNull!.learned, 1);
    },
  );

  test('no LLM work runs beside it, and the claim is released', () async {
    final maya = await repo.enrollSpeaker(
      name: 'Maya',
      embedding: vectorAt(2),
      embeddingModelId: oldModel,
    );
    await heard('r1', maya, 3);
    var recognisingDuring = false;

    await service((request) {
      recognisingDuring = scheduler.recognising;
      return [for (final _ in request.spans) vectorAt(0)];
    }).learn();

    expect(recognisingDuring, isTrue);
    expect(scheduler.recognising, isFalse);
  });

  group('agreeing', () {
    test('one line cannot be checked and is kept', () {
      expect(agreeing([vectorAt(0)], 0.5), [0]);
    });

    test('a tight cluster is kept whole', () {
      expect(agreeing([vectorAt(0), vectorAt(0.1), vectorAt(0.2)], 0.5), [
        0,
        1,
        2,
      ]);
    });
  });
}
