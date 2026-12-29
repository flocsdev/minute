/// Re-detecting speakers on a finished recording.
///
/// The isolate is injected, so this exercises the part that carries judgement:
/// what happens when the audio is gone, and — the line that matters most —
/// that diarization improves the clustering without being allowed to assert an
/// identity the resolver would have refused.
library;

import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/library/voice_tidier.dart';
import 'package:minute/features/speakers/diarization_isolate.dart';
import 'package:minute/features/speakers/diarization_service.dart';
import 'package:minute/features/speakers/redetected_voices.dart';
import 'package:minute/features/speakers/speaker_resolver.dart';

import '../../support/llm_fakes.dart';

const int gb = 1 << 30;

/// No other job is using the archive's voices.
bool _notHeld() => false;

void main() {
  late AppDatabase db;
  late RecordingRepository library;
  late InferenceScheduler scheduler;

  setUp(() async {
    db = AppDatabase.memory();
    library = DriftRecordingRepository(db);
    scheduler = InferenceScheduler(
      memoryProbe: FakeMemoryProbe(
        totalBytes: 8 * gb,
        availableBytes: 6 * gb,
      ),
      tierOverride: ResidencyTier.coResident,
    );
    await scheduler.start();
  });

  tearDown(() async {
    await scheduler.dispose();
    await db.close();
  });

  /// What the service last asked the isolate for.
  DiarizationRequest? sent;

  DiarizationService buildService(
    DiarizationResult result, {
    Duration? minimumEnrollEvidence,
    double? minimumEnrollShare,
  }) => DiarizationService(
        repository: library,
        scheduler: scheduler,
        libraryDirectory: '/lib',
        segmentationModelPath: '/seg.onnx',
        embeddingModelPath: '/emb.onnx',
        embeddingModelId: 'cam++',
        // The catalog value for the model, not a global constant — the
        // threshold is a property of the embedding space.
        tuning: SpeakerTuning(
          matchDistanceThreshold: 0.35,
          minimumEnrollEvidence: minimumEnrollEvidence,
          minimumEnrollShare: minimumEnrollShare,
        ),
        clusterThreshold: 0.62,
        run: (request) async {
          sent = request;
          return result;
        },
        // Kept audio is a directory of chunks; the fake has one.
        chunksOf: (path) async => (
          paths: ['$path/chunk_00000.wav'],
          bytes: 192000, missing: 0),
      );

  Float32List unit(List<double> v) => Float32List.fromList(v);

  /// Two 3-second utterances, both with embeddings already on file.
  Future<Recording> recordingWithSamples({
    bool audioRetained = true,
    Float32List? firstEmbedding,
    Float32List? secondEmbedding,
  }) async {
    final recording = await library.startRecording(
      uuid: 'r1',
      title: 'Platform sync',
      startedAt: DateTime(2026, 3, 3),
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    await library.appendSegments(recording.id, [
      const NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 3),
        text: 'The audit closes Thursday.',
      ),
      const NewSegment(
        idx: 1,
        start: Duration(seconds: 3),
        end: Duration(seconds: 6),
        text: 'I will confirm with the vendor.',
      ),
    ]);
    await library.finishRecording(
      recordingId: recording.id,
      endedAt: DateTime(2026, 3, 3, 0, 1),
      duration: const Duration(seconds: 6),
      audioPath: audioRetained ? '/audio/r1.wav' : null,
      audioRetained: audioRetained,
    );

    // A speaker to hang the samples off. The samples are what re-clustering
    // reads; the profile itself is replaced by whatever the resolver decides.
    final placeholder = await library.enrollSpeaker(
      name: 'Recognized Voice 1',
      embedding: Float32List.fromList(const [1, 0, 0, 0]),
      embeddingModelId: 'cam++',
    );
    await library.recordSpeakerSample(
      speakerId: placeholder,
      recordingId: recording.id,
      start: Duration.zero,
      end: const Duration(seconds: 3),
      embedding: firstEmbedding ?? Float32List.fromList(const [1, 0, 0, 0]),
      embeddingModelId: 'cam++',
    );
    await library.recordSpeakerSample(
      speakerId: placeholder,
      recordingId: recording.id,
      start: const Duration(seconds: 3),
      end: const Duration(seconds: 6),
      embedding: secondEmbedding ?? Float32List.fromList(const [0, 1, 0, 0]),
      embeddingModelId: 'cam++',
    );

    return library.byId(recording.id).then((r) => r!);
  }

  test('separates two voices and attributes each utterance', () async {
    final recording = await recordingWithSamples();
    final service = buildService(
      DiarizationOk([
        DiarizedTurn(
          start: Duration.zero,
          end: const Duration(seconds: 3),
          speaker: 0,
          embedding: unit(const [1, 0, 0, 0]),
        ),
        DiarizedTurn(
          start: const Duration(seconds: 3),
          end: const Duration(seconds: 6),
          speaker: 1,
          embedding: unit(const [0, 1, 0, 0]),
        ),
      ]),
    );

    final result = await service.redetect(recording.id, voicesHeld: _notHeld);
    expect(result.isOk, isTrue);
    expect(result.valueOrNull!.segmentsAttributed, 2);
    expect(result.valueOrNull!.speakersFound, 2);

    final segments = await library.segmentsOf(recording.id);
    final ids = segments.map((s) => s.speakerId).toSet();
    expect(ids, hasLength(2));
    expect(ids, isNot(contains(null)));
  });

  test('the chunks, the gaps, the count and the model threshold reach the '
      'isolate', () async {
    final recording = await recordingWithSamples();
    await buildService(const DiarizationOk([])).redetect(
      recording.id,
      expectedSpeakers: 3,
      voicesHeld: _notHeld,
    );

    // The directory itself used to be handed to readWave, which read nothing.
    expect(sent!.chunkPaths, ['/audio/r1.wav/chunk_00000.wav']);
    expect(sent!.expectedSpeakers, 3);
    expect(sent!.clusterThreshold, 0.62);
  });

  test('Not sure leaves the count to the clustering', () async {
    final recording = await recordingWithSamples();
    await buildService(const DiarizationOk([])).redetect(recording.id, voicesHeld: _notHeld);
    expect(sent!.expectedSpeakers, isNull);
  });

  test('the whole recording is counted in the memory it asks for', () {
    // An hour of 16-bit chunks is ~115 MB on disk and ~460 MB of float
    // samples held twice. The scheduler must be told, not find out.
    const hour = 3600 * 16000 * 2;
    expect(
      DiarizationService.estimatedBytes(hour),
      greaterThan(hour * 3),
    );
  });

  test('a recording made before any speaker model is still separated',
      () async {
    // No samples at all: nothing was embedded while it was captured. The turns
    // carry their own embeddings, so there is still something to cluster.
    final recording = await library.startRecording(
      uuid: 'r-bare',
      title: 'Planning',
      startedAt: DateTime(2026, 3, 4),
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    await library.appendSegments(recording.id, [
      const NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 4),
        text: 'Let us start with the budget.',
      ),
      const NewSegment(
        idx: 1,
        start: Duration(seconds: 4),
        end: Duration(seconds: 8),
        text: 'It went up again.',
      ),
    ]);
    await library.finishRecording(
      recordingId: recording.id,
      endedAt: DateTime(2026, 3, 4, 0, 1),
      duration: const Duration(seconds: 8),
      audioPath: '/audio/r-bare',
      audioRetained: true,
    );

    final result = await buildService(
      DiarizationOk([
        DiarizedTurn(
          start: Duration.zero,
          end: const Duration(seconds: 4),
          speaker: 0,
          embedding: unit(const [1, 0, 0, 0]),
        ),
        DiarizedTurn(
          start: const Duration(seconds: 4),
          end: const Duration(seconds: 8),
          speaker: 1,
          embedding: unit(const [0, 0, 0, 1]),
        ),
      ]),
    ).redetect(recording.id, voicesHeld: _notHeld);

    expect(result.valueOrNull!.speakersFound, 2);
    expect(result.valueOrNull!.segmentsAttributed, 2);
    // The turns are the evidence now, in this model's space.
    final profiles = await library.speakerProfilesIn('cam++');
    expect(profiles, hasLength(2));
  });

  test('a voice learned by another model is not matched across spaces',
      () async {
    final recording = await recordingWithSamples();
    // A named voice from a different model, with the same vector by
    // coincidence. Matching it would be comparing two spaces.
    await library.enrollSpeaker(
      name: 'Maya',
      embedding: unit(const [0, 1, 0, 0]),
      embeddingModelId: 'titanet',
    );

    await buildService(
      DiarizationOk([
        DiarizedTurn(
          start: const Duration(seconds: 3),
          end: const Duration(seconds: 6),
          speaker: 0,
          embedding: unit(const [0, 1, 0, 0]),
        ),
      ]),
    ).redetect(recording.id, voicesHeld: _notHeld);

    final speakers = await library.speakersIn(recording.id);
    expect(speakers.map((s) => s.displayName), isNot(contains('Maya')));
  });

  test('a recording that discarded its audio says so', () async {
    // Who was talking only ever existed in the waveform; the transcript
    // cannot answer it, and failing obscurely would suggest otherwise.
    final recording = await recordingWithSamples(audioRetained: false);
    final result = await buildService(
      const DiarizationOk([]),
    ).redetect(recording.id, voicesHeld: _notHeld);

    expect(result.isOk, isFalse);
    expect(result.failureOrNull!.kind, FailureKind.notFound);
    expect(result.failureOrNull!.message, contains('original audio'));
  });

  test('a missing recording is reported, not crashed on', () async {
    final result = await buildService(const DiarizationOk([])).redetect(999, voicesHeld: _notHeld);
    expect(result.failureOrNull!.kind, FailureKind.notFound);
  });

  test('an engine failure leaves the transcript untouched', () async {
    final recording = await recordingWithSamples();
    final before = await library.segmentsOf(recording.id);

    final result = await buildService(
      const DiarizationFailed('model not found'),
    ).redetect(recording.id, voicesHeld: _notHeld);

    expect(result.isOk, isFalse);
    expect(result.failureOrNull!.kind, FailureKind.engineFailed);

    final after = await library.segmentsOf(recording.id);
    expect(
      after.map((s) => s.speakerId),
      before.map((s) => s.speakerId),
    );
  });

  test('turns that cover nothing attribute nothing', () async {
    final recording = await recordingWithSamples();
    final result = await buildService(
      const DiarizationOk([
        DiarizedTurn(
          start: Duration(minutes: 5),
          end: Duration(minutes: 6),
          speaker: 0,
        ),
      ]),
    ).redetect(recording.id, voicesHeld: _notHeld);

    expect(result.isOk, isTrue);
    expect(result.valueOrNull!.segmentsAttributed, 0);
  });

  test('a cluster too short to enrol is left unattributed', () async {
    // The 2-second enrolment floor is the resolver's, and diarization does not
    // get to override it — a voice heard for half a second is not a person the
    // archive should start referring to (risk 7).
    final recording = await library.startRecording(
      uuid: 'r-short',
      title: 'Standup',
      startedAt: DateTime(2026, 3, 3),
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    await library.appendSegments(recording.id, [
      const NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(milliseconds: 600),
        text: 'Yes.',
      ),
    ]);
    await library.finishRecording(
      recordingId: recording.id,
      endedAt: DateTime(2026, 3, 3, 0, 1),
      duration: const Duration(milliseconds: 600),
      audioPath: '/audio/r-short.wav',
      audioRetained: true,
    );
    final placeholder = await library.enrollSpeaker(
      name: 'Recognized Voice 1',
      embedding: Float32List.fromList(const [1, 0, 0, 0]),
      embeddingModelId: 'cam++',
    );
    await library.recordSpeakerSample(
      speakerId: placeholder,
      recordingId: recording.id,
      start: Duration.zero,
      end: const Duration(milliseconds: 600),
      embedding: Float32List.fromList(const [0, 0, 1, 0]),
      embeddingModelId: 'cam++',
    );

    final result = await buildService(
      DiarizationOk([
        DiarizedTurn(
          start: Duration.zero,
          end: const Duration(milliseconds: 600),
          speaker: 0,
          embedding: unit(const [0, 0, 1, 0]),
        ),
      ]),
    ).redetect(recording.id, voicesHeld: _notHeld);

    expect(result.isOk, isTrue);
    expect(result.valueOrNull!.segmentsAttributed, 0);
  });

  group('with a floor for new voices', () {
    const floor = Duration(seconds: 4);

    /// Two clusters of three seconds each: one is the voice already stored,
    /// the other nobody's.
    DiarizationOk twoShortClusters() => DiarizationOk([
      DiarizedTurn(
        start: Duration.zero,
        end: const Duration(seconds: 3),
        speaker: 0,
        embedding: unit(const [1, 0, 0, 0]),
      ),
      DiarizedTurn(
        start: const Duration(seconds: 3),
        end: const Duration(seconds: 6),
        speaker: 1,
        embedding: unit(const [0, 1, 0, 0]),
      ),
    ]);

    test('a cluster under it is matched but never enrolled', () async {
      final recording = await recordingWithSamples();
      final result = await buildService(
        twoShortClusters(),
        minimumEnrollEvidence: floor,
      ).redetect(recording.id, voicesHeld: _notHeld);

      expect(result.valueOrNull!.speakersFound, 1);
      expect(result.valueOrNull!.segmentsAttributed, 1);
      final known = (await library.speakerProfiles()).single.speaker.id;
      final segments = await library.segmentsOf(recording.id);
      expect([for (final s in segments) s.speakerId], [known, null]);
    });

    test('a cluster that reaches it is enrolled, under a free number',
        () async {
      final recording = await recordingWithSamples();
      await library.enrollSpeaker(
        name: 'Recognized Voice 8',
        embedding: unit(const [0, 0, 0, 1]),
        embeddingModelId: 'titanet',
      );
      final result = await buildService(
        DiarizationOk([
          DiarizedTurn(
            start: Duration.zero,
            end: const Duration(seconds: 6),
            speaker: 0,
            embedding: unit(const [0, 1, 0, 0]),
          ),
        ]),
        minimumEnrollEvidence: floor,
      ).redetect(recording.id, voicesHeld: _notHeld);

      expect(result.valueOrNull!.segmentsAttributed, 2);
      expect(
        (await library.speakersIn(recording.id)).single.displayName,
        'Recognized Voice 9',
      );
    });

    /// One new voice that covers just enough of both three-second lines to be
    /// given them: six seconds of lines, and twice [each] of its own speech.
    DiarizationOk newVoiceIn(Duration each) => DiarizationOk([
      for (final start in const [Duration.zero, Duration(seconds: 3)])
        DiarizedTurn(
          start: start,
          end: start + each,
          speaker: 0,
          embedding: unit(const [0, 0, 1, 0]),
        ),
      // Too short to describe a voice, so it is stored nowhere.
      const DiarizedTurn(
        start: Duration(milliseconds: 5500),
        end: Duration(seconds: 6),
        speaker: 0,
      ),
    ]);

    Future<int> straysUnder(Duration floor) async => (await VoiceTidier(
      db,
      floors: {'cam++': floor},
    ).watch().first).count;

    test('a voice founded on exactly the floor is not one to tidy', () async {
      final recording = await recordingWithSamples();
      final result = await buildService(
        newVoiceIn(floor ~/ 2),
        minimumEnrollEvidence: floor,
      ).redetect(recording.id, voicesHeld: _notHeld);

      expect(result.valueOrNull!.segmentsAttributed, 2);
      expect(
        (await library.speakersIn(recording.id)).single.displayName,
        'Recognized Voice 2',
      );
      expect(await straysUnder(floor), 0);
      // It is the tidy's own measure that puts it on the line.
      expect(
        await straysUnder(floor + const Duration(milliseconds: 1)),
        1,
      );
    });

    test('lines over the floor do not found a voice whose samples would be '
        'under it', () async {
      final recording = await recordingWithSamples();
      final result = await buildService(
        newVoiceIn(floor ~/ 2 - const Duration(milliseconds: 1)),
        minimumEnrollEvidence: floor,
      ).redetect(recording.id, voicesHeld: _notHeld);

      expect(result.valueOrNull!.segmentsAttributed, 0);
      expect(await library.speakerProfiles(), hasLength(1));
      expect(await straysUnder(floor), 0);
    });

    test('speech outside the lines it is given does not found a voice',
        () async {
      final recording = await recordingWithSamples();
      final result = await buildService(
        DiarizationOk([
          // Over the floor by itself, but it covers all of the first line and
          // only half of the second: three seconds of lines.
          DiarizedTurn(
            start: Duration.zero,
            end: const Duration(milliseconds: 4500),
            speaker: 0,
            embedding: unit(const [0, 0, 1, 0]),
          ),
        ]),
        minimumEnrollEvidence: floor,
      ).redetect(recording.id, voicesHeld: _notHeld);

      expect(result.valueOrNull!.speakersFound, 0);
      expect(result.valueOrNull!.segmentsAttributed, 0);
      expect(await library.speakerProfiles(), hasLength(1));
    });
  });

  group('with a share for every voice', () {
    /// Three seconds of the stored voice, then three of somebody new: each has
    /// half of the speech, which is asked to be more than half.
    Future<Result<DiarizationOutcome>> redetect(
      Recording recording, {
      int? expectedSpeakers,
    }) =>
        buildService(
          DiarizationOk([
            DiarizedTurn(
              start: Duration.zero,
              end: const Duration(seconds: 3),
              speaker: 0,
              embedding: unit(const [1, 0, 0, 0]),
            ),
            DiarizedTurn(
              start: const Duration(seconds: 3),
              end: const Duration(seconds: 6),
              speaker: 1,
              embedding: unit(const [0, 1, 0, 0]),
            ),
          ]),
          minimumEnrollShare: 0.6,
        ).redetect(
          recording.id,
          expectedSpeakers: expectedSpeakers,
          voicesHeld: _notHeld,
        );

    Future<int> stored() async =>
        (await library.speakerProfiles()).single.speaker.id;

    test('a stored voice nobody named is not left on too little', () async {
      final recording = await recordingWithSamples();
      final result = await redetect(recording);
      expect(result.valueOrNull!.speakersFound, 0);
    });

    test('one with a name is, and the new one is still not', () async {
      final recording = await recordingWithSamples();
      final maya = await stored();
      await library.renameSpeaker(maya, 'Maya');
      await redetect(recording);
      final lines = await library.segmentsOf(recording.id);
      expect([for (final line in lines) line.speakerId], [maya, null]);
    });

    test("so is the owner's own, without a name", () async {
      final recording = await recordingWithSamples();
      final owner = await stored();
      await db
          .update(db.speakers)
          .write(const SpeakersCompanion(isSelf: Value(true)));
      await redetect(recording);
      final lines = await library.segmentsOf(recording.id);
      expect([for (final line in lines) line.speakerId], [owner, null]);
    });

    test('told how many there were, both are left', () async {
      final recording = await recordingWithSamples();
      final result = await redetect(recording, expectedSpeakers: 2);
      expect(result.valueOrNull!.speakersFound, 2);
    });
  });

  group('what the new result does not say is not kept from the old one', () {
    /// Every line under [id], as a recording left it.
    Future<void> put(Recording recording, int id) async {
      for (final segment in await library.segmentsOf(recording.id)) {
        await library.attributeSegment(
          recordingId: recording.id,
          idx: segment.idx,
          speakerId: id,
        );
      }
    }

    /// The first line's voice only. The second line is silence to it.
    DiarizationOk firstLineIs(List<double> voice) => DiarizationOk([
      DiarizedTurn(
        start: Duration.zero,
        end: const Duration(seconds: 3),
        speaker: 0,
        embedding: unit(voice),
      ),
    ]);

    Future<List<int?>> speakersOfLines(Recording recording) async => [
      for (final line in await library.segmentsOf(recording.id)) line.speakerId,
    ];

    Future<Set<int>> voices() async => {
      for (final voice in await library.speakerProfiles()) voice.speaker.id,
    };

    test('a line it gives nobody loses the name it had', () async {
      final recording = await recordingWithSamples();
      final known = (await voices()).single;
      await put(recording, known);

      final result = await buildService(
        firstLineIs(const [1, 0, 0, 0]),
      ).redetect(recording.id, voicesHeld: _notHeld);

      expect(result.valueOrNull!.segmentsAttributed, 1);
      expect(await speakersOfLines(recording), [known, null]);
    });

    test('a voice nobody named goes with its last line, a named one stays',
        () async {
      final recording = await recordingWithSamples();
      final stray = (await voices()).single;
      await put(recording, stray);
      final maya = await library.enrollSpeaker(
        name: 'Maya',
        embedding: unit(const [0, 0, 1, 0]),
        embeddingModelId: 'cam++',
      );
      await library.attributeSegment(
        recordingId: recording.id,
        idx: 1,
        speakerId: maya,
      );

      await buildService(
        firstLineIs(const [0, 0, 0, 1]),
      ).redetect(recording.id, voicesHeld: _notHeld);

      final [found, unsaid] = await speakersOfLines(recording);
      expect(unsaid, isNull);
      expect(await voices(), {maya, found});
      expect(found, isNot(stray));
    });

    test('a voice still heard in another recording stays', () async {
      final recording = await recordingWithSamples();
      final onALine = (await voices()).single;
      await put(recording, onALine);
      final onASample = await library.enrollSpeaker(
        embedding: unit(const [0, 0, 1, 0]),
        embeddingModelId: 'cam++',
      );
      final other = await library.startRecording(
        uuid: 'other',
        title: 'Planning',
        startedAt: DateTime(2026, 3, 5),
        asrModelId: 'sensevoice-small-int8-2025-09-09',
        effectiveSampleRate: 16000,
      );
      await library.appendSegments(other.id, [
        const NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 3),
          text: 'Same time next week.',
        ),
      ]);
      await put(other, onALine);
      await library.recordSpeakerSample(
        speakerId: onASample,
        recordingId: other.id,
        start: Duration.zero,
        end: const Duration(seconds: 3),
        embedding: unit(const [0, 0, 1, 0]),
        embeddingModelId: 'cam++',
      );

      await buildService(
        firstLineIs(const [0, 0, 0, 1]),
      ).redetect(recording.id, voicesHeld: _notHeld);

      expect(await voices(), containsAll([onALine, onASample]));
      expect(await speakersOfLines(other), [onALine]);
    });

    test('nobody recognised is no result, and changes nothing', () async {
      final recording = await recordingWithSamples();
      final known = (await voices()).single;
      await put(recording, known);

      final result = await buildService(
        firstLineIs(const [0, 0, 1, 0]),
        minimumEnrollEvidence: const Duration(seconds: 4),
      ).redetect(recording.id, voicesHeld: _notHeld);

      expect(result.valueOrNull!.segmentsAttributed, 0);
      expect(await speakersOfLines(recording), [known, known]);
      expect(await library.samplesOf(recording.id), hasLength(2));
    });

    test('no voice is removed while another job holds them, and the next run '
        'takes it', () async {
      final recording = await recordingWithSamples();
      final stray = (await voices()).single;
      await put(recording, stray);
      final service = buildService(firstLineIs(const [0, 0, 0, 1]));

      await service.redetect(recording.id, voicesHeld: () => true);
      expect(await voices(), contains(stray));
      expect(await speakersOfLines(recording), isNot(contains(stray)));

      await service.redetect(recording.id, voicesHeld: _notHeld);
      expect(await voices(), isNot(contains(stray)));
    });

    test('a write that fails leaves every line as it was', () async {
      final recording = await recordingWithSamples();
      final known = (await voices()).single;
      await put(recording, known);
      // The last thing written for a voice.
      await db.customStatement(
        'CREATE TRIGGER full BEFORE INSERT ON speaker_samples '
        "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
      );

      final result = await buildService(
        firstLineIs(const [0, 0, 0, 1]),
      ).redetect(recording.id, voicesHeld: _notHeld);

      expect(result.failureOrNull!.message, contains('unchanged'));
      expect(await speakersOfLines(recording), [known, known]);
      expect(await voices(), {known});
    });
  });

  test('samplesOf reads back what the capture path wrote', () async {
    // The audit trail's read side. Without it, re-clustering would need the
    // audio a second time — which is exactly what this feature cannot assume.
    final recording = await recordingWithSamples();
    final samples = await library.samplesOf(recording.id);

    final segments = await library.segmentsOf(recording.id);
    expect(samples.keys.toSet(), segments.map((s) => s.id).toSet());
    expect(samples.values.first, hasLength(4));
  });
}
