/// Voices across speaker models, against a real database.
///
/// Every voice is learned in one model's vector space. What these defend is
/// that a model change neither corrupts a profile (by averaging two spaces
/// that happen to share a width) nor forgets a voice the new model has samples
/// for.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/speakers/redetected_voices.dart';
import 'package:minute/features/speakers/speaker_attributor.dart';
import 'package:minute/features/speakers/speaker_resolver.dart';

const oldModel = 'campplus-sv-en-voxceleb-16k';
const newModel = 'campplus-sv-zh-en-16k-common-advanced';

Float32List vectorAt(double angle, {int dim = 192}) {
  final v = Float32List(dim);
  v[0] = math.cos(angle);
  v[1] = math.sin(angle);
  return v;
}

void main() {
  late AppDatabase db;
  late RecordingRepository repo;

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
  });

  tearDown(() => db.close());

  Future<Recording> recording(String uuid, {bool audio = false}) async {
    final r = await repo.startRecording(
      uuid: uuid,
      title: 'Design review',
      startedAt: DateTime(2026, 9, 1),
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    await repo.appendSegments(r.id, [
      const NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 4),
        text: 'The prototype ships Friday.',
      ),
    ]);
    await repo.finishRecording(
      recordingId: r.id,
      endedAt: DateTime(2026, 9, 1, 0, 5),
      duration: const Duration(minutes: 5),
      audioPath: audio ? '/audio/$uuid' : null,
      audioRetained: audio,
    );
    return r;
  }

  Future<void> sample(int speaker, int recordingId, Float32List v, String m) =>
      repo.recordSpeakerSample(
        speakerId: speaker,
        recordingId: recordingId,
        start: Duration.zero,
        end: const Duration(seconds: 4),
        embedding: v,
        embeddingModelId: m,
      );

  group('speakerProfilesIn', () {
    test('a voice the model learned directly comes back as stored', () async {
      final id = await repo.enrollSpeaker(
        name: 'Maya',
        embedding: vectorAt(0),
        embeddingModelId: newModel,
      );
      final profiles = await repo.speakerProfilesIn(newModel);
      expect(profiles.single.speaker.id, id);
      expect(profiles.single.derived, isFalse);
    });

    test(
      'a voice from another model is left out without samples here',
      () async {
        await repo.enrollSpeaker(
          name: 'Maya',
          embedding: vectorAt(0),
          embeddingModelId: oldModel,
        );
        expect(await repo.speakerProfilesIn(newModel), isEmpty);
      },
    );

    test(
      'a voice from another model is known through its samples here',
      () async {
        final r = await recording('r1');
        final maya = await repo.enrollSpeaker(
          name: 'Maya',
          embedding: vectorAt(0),
          embeddingModelId: oldModel,
        );
        await sample(maya, r.id, vectorAt(1.0), newModel);
        await sample(maya, r.id, vectorAt(1.2), newModel);
        // An old-space sample must not leak into the new-space profile.
        await sample(maya, r.id, vectorAt(3.0), oldModel);

        final profile = (await repo.speakerProfilesIn(newModel)).single;
        expect(profile.derived, isTrue);
        expect(profile.sampleCount, 2);
        expect(
          cosineDistance(profile.embedding, vectorAt(1.1)),
          lessThan(1e-4),
        );
      },
    );
  });

  group('merging across spaces', () {
    test('does not average two models into a vector that is nobody', () async {
      final r = await recording('r1');
      final maya = await repo.enrollSpeaker(
        name: 'Maya',
        embedding: vectorAt(0),
        embeddingModelId: oldModel,
      );
      final stranger = await repo.enrollSpeaker(
        name: 'Recognized Voice 4',
        embedding: vectorAt(math.pi / 2),
        embeddingModelId: newModel,
      );
      await sample(stranger, r.id, vectorAt(math.pi / 2), newModel);

      await repo.mergeSpeakers(fromId: stranger, intoId: maya);

      final all = await repo.speakerProfiles();
      expect(all, hasLength(1));
      // Maya's own profile is untouched — the same width would have let the
      // average through without an error.
      expect(cosineDistance(all.single.embedding, vectorAt(0)), lessThan(1e-6));
      // And the new model now knows her by the sample she inherited.
      final known = await repo.speakerProfilesIn(newModel);
      expect(known.single.speaker.displayName, 'Maya');
      expect(known.single.derived, isTrue);
    });

    test('within one space still folds the two profiles', () async {
      final a = await repo.enrollSpeaker(
        name: 'Maya',
        embedding: vectorAt(0),
        embeddingModelId: newModel,
      );
      final b = await repo.enrollSpeaker(
        name: 'Recognized Voice 2',
        embedding: vectorAt(0.4),
        embeddingModelId: newModel,
      );
      await repo.mergeSpeakers(fromId: b, intoId: a);
      final merged = (await repo.speakerProfiles()).single;
      expect(cosineDistance(merged.embedding, vectorAt(0)), greaterThan(1e-3));
      expect(merged.speaker.updateCount, 2);
    });
  });

  group('the attributor after a model change', () {
    test('recognises a voice through its samples and moves it here', () async {
      final old = await recording('r-old');
      final maya = await repo.enrollSpeaker(
        name: 'Maya',
        embedding: vectorAt(2.0),
        embeddingModelId: oldModel,
      );
      // What Learn voices again would have written.
      await sample(maya, old.id, vectorAt(0), newModel);

      final now = await recording('r-new');
      final attributor = SpeakerAttributor(
        repository: repo,
        tuning: const SpeakerTuning(matchDistanceThreshold: 0.35),
        embeddingModelId: newModel,
      );
      await attributor.begin();
      final id = await attributor.attribute(
        recordingId: now.id,
        segmentIdx: 0,
        embedding: vectorAt(0.1),
        halvesApart: null,
        start: Duration.zero,
        end: const Duration(seconds: 4),
      );

      expect(id, maya, reason: 'Maya, not Recognized Voice 2');
      final stored = (await repo.speakerProfiles()).single.speaker;
      expect(stored.embeddingModelId, newModel);
      // The space she left is rebuilt from her samples on request.
      expect(await repo.speakerProfilesIn(oldModel), isEmpty);
    });
  });

  group('voice coverage', () {
    test('counts the voices a model does not know, named ones apart', () async {
      final r = await recording('r1');
      await repo.enrollSpeaker(
        name: 'Maya',
        embedding: vectorAt(0),
        embeddingModelId: oldModel,
      );
      await repo.enrollSpeaker(
        name: 'Recognized Voice 2',
        embedding: vectorAt(1),
        embeddingModelId: oldModel,
      );
      final dev = await repo.enrollSpeaker(
        name: 'Dev',
        embedding: vectorAt(2),
        embeddingModelId: oldModel,
      );
      await sample(dev, r.id, vectorAt(2), newModel);

      final coverage = await repo.watchVoiceCoverage(newModel).first;
      expect(coverage.total, 3);
      expect(coverage.named, 2);
      expect(coverage.unknown, 2);
      expect(coverage.unknownNamed, 1);
    });
  });

  group('recordingsWithAudioHearing', () {
    test(
      'only recordings that kept their audio, with those voices in them',
      () async {
        final kept = await recording('kept', audio: true);
        final gone = await recording('gone');
        final other = await recording('other', audio: true);
        final maya = await repo.enrollSpeaker(
          name: 'Maya',
          embedding: vectorAt(0),
          embeddingModelId: oldModel,
        );
        for (final r in [kept, gone]) {
          await repo.attributeSegment(
            recordingId: r.id,
            idx: 0,
            speakerId: maya,
          );
        }

        final found = await repo.recordingsWithAudioHearing({maya});
        expect(found.map((r) => r.id), [kept.id]);
        expect(found.map((r) => r.id), isNot(contains(other.id)));
      },
    );
  });

  test('Re-detect leaves other models\' samples alone', () async {
    final r = await recording('r1');
    final maya = await repo.enrollSpeaker(
      name: 'Maya',
      embedding: vectorAt(0),
      embeddingModelId: oldModel,
    );
    await sample(maya, r.id, vectorAt(0), oldModel);
    await sample(maya, r.id, vectorAt(0), newModel);

    await repo.replaceVoices(
      recordingId: r.id,
      embeddingModelId: newModel,
      voices: [
        RedetectedVoice(
          speakerId: maya,
          embedding: vectorAt(0.2),
          lines: const [],
          turns: [
            (
              start: Duration.zero,
              end: const Duration(seconds: 2),
              embedding: vectorAt(0.2),
            ),
          ],
        ),
      ],
      removeUnheard: true,
    );

    final rows = await db.select(db.speakerSamples).get();
    expect(rows.where((s) => s.embeddingModelId == oldModel), hasLength(1));
    expect(rows.where((s) => s.embeddingModelId == newModel), hasLength(1));
    expect(rows.firstWhere((s) => s.embeddingModelId == newModel).endMs, 2000);
  });

  test('Transcribe again replaces samples in its own space only', () async {
    final r = await recording('r1');
    final maya = await repo.enrollSpeaker(
      name: 'Maya',
      embedding: vectorAt(0),
      embeddingModelId: newModel,
    );
    await sample(maya, r.id, vectorAt(0), oldModel);
    await sample(maya, r.id, vectorAt(0), newModel);

    await repo.replaceTranscript(
      r.id,
      ReplacementTranscript(
        segments: const [
          NewSegment(
            idx: 0,
            start: Duration.zero,
            end: Duration(seconds: 4),
            text: 'The prototype ships on Friday.',
          ),
        ],
        asrModelId: 'parakeet-tdt-0.6b-v3-int8',
        speakers: {0: maya},
        samples: [
          NewSpeakerSample(
            speakerId: maya,
            start: Duration.zero,
            end: const Duration(seconds: 4),
            embedding: vectorAt(0.1),
            embeddingModelId: newModel,
          ),
        ],
        samplesModelId: newModel,
      ),
    );

    final rows = await db.select(db.speakerSamples).get();
    expect(rows.where((s) => s.embeddingModelId == oldModel), hasLength(1));
    expect(rows.where((s) => s.embeddingModelId == newModel), hasLength(1));
  });
}
