/// Attribution against a real database.
///
/// The resolver decides; this decides what gets written, and the thing worth
/// defending is that **nothing it does can damage the transcript**. Every
/// failure path here — no known speakers, a broken read, a segment too short —
/// ends with the words intact and unattributed.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/db/embeddings.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/speakers/speaker_attributor.dart';
import 'package:minute/features/speakers/speaker_resolver.dart';

const modelId = 'campplus-sv-en-voxceleb-16k';
const tuning = SpeakerTuning(matchDistanceThreshold: 0.35);

Float32List vectorAt(double angle, {int dim = 192}) {
  final v = Float32List(dim);
  v[0] = math.cos(angle);
  v[1] = math.sin(angle);
  return v;
}

void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late SpeakerAttributor attributor;

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    attributor = SpeakerAttributor(
      repository: repo,
      tuning: tuning,
      embeddingModelId: modelId,
    );
  });

  tearDown(() => db.close());

  Future<Recording> newRecording([String uuid = 'r1']) => repo.startRecording(
    uuid: uuid,
    title: 'Platform sync',
    startedAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
    asrModelId: 'sensevoice-small-int8-2025-09-09',
    effectiveSampleRate: 16000,
  );

  Future<void> addSegment(int recordingId, int idx, String text) =>
      repo.appendSegments(recordingId, [
        NewSegment(
          idx: idx,
          start: Duration(seconds: idx * 5),
          end: Duration(seconds: idx * 5 + 4),
          text: text,
        ),
      ]);

  Future<int?> attribute(
    int recordingId,
    int idx,
    Float32List embedding, {
    Duration length = const Duration(seconds: 4),
    double? halvesApart,
  }) => attributor.attribute(
    recordingId: recordingId,
    segmentIdx: idx,
    embedding: embedding,
    halvesApart: halvesApart,
    start: Duration(seconds: idx * 5),
    end: Duration(seconds: idx * 5) + length,
  );

  test('the first voice enrols and the segment points at it', () async {
    final rec = await newRecording();
    await addSegment(rec.id, 0, 'THE AUDIT CLOSES');
    await attributor.begin();

    final id = await attribute(rec.id, 0, vectorAt(0));

    expect(id, isNotNull);
    final segment = (await repo.segmentsOf(rec.id)).single;
    expect(segment.speakerId, id);

    final speakers = await repo.speakerProfiles();
    expect(speakers, hasLength(1));
    expect(speakers.single.speaker.displayName, 'Recognized Voice 1');
    // Visibly a placeholder, not a name the app is confident about.
    expect(speakers.single.speaker.isNamed, isFalse);
  });

  test('the same voice again matches instead of enrolling', () async {
    final rec = await newRecording();
    await addSegment(rec.id, 0, 'ONE');
    await addSegment(rec.id, 1, 'TWO');
    await attributor.begin();

    final first = await attribute(rec.id, 0, vectorAt(0));
    final second = await attribute(rec.id, 1, vectorAt(0.05));

    expect(second, first);
    expect(await repo.speakerProfiles(), hasLength(1));
  });

  test('a distinct voice enrols separately', () async {
    final rec = await newRecording();
    await addSegment(rec.id, 0, 'ONE');
    await addSegment(rec.id, 1, 'TWO');
    await attributor.begin();

    final first = await attribute(rec.id, 0, vectorAt(0));
    final second = await attribute(rec.id, 1, vectorAt(math.pi / 2));

    expect(second, isNot(first));
    expect(await repo.speakerProfiles(), hasLength(2));
  });

  test('the profile folds in as the recording proceeds', () async {
    // Later segments compare against the profile as it now stands, not as it
    // was when the recording started.
    final rec = await newRecording();
    for (var i = 0; i < 3; i++) {
      await addSegment(rec.id, i, 'X');
    }
    await attributor.begin();

    await attribute(rec.id, 0, vectorAt(0));
    await attribute(rec.id, 1, vectorAt(0.1));
    await attribute(rec.id, 2, vectorAt(0.2));

    final profile = (await repo.speakerProfiles()).single;
    expect(profile.speaker.updateCount, 3);
    expect(await repo.speakerProfiles(), hasLength(1));
  });

  test('every attribution leaves its evidence behind', () async {
    // `speaker_samples` is what makes re-clustering possible when the
    // threshold is finally measured rather than guessed.
    final rec = await newRecording();
    await addSegment(rec.id, 0, 'ONE');
    await attributor.begin();

    await attribute(rec.id, 0, vectorAt(0));

    final samples = await db.select(db.speakerSamples).get();
    expect(samples, hasLength(1));
    expect(samples.single.recordingId, rec.id);
    expect(samples.single.embedding.length, 192 * 4);
  });

  test('a segment too short to identify is left unattributed', () async {
    final rec = await newRecording();
    await addSegment(rec.id, 0, 'MM');
    await attributor.begin();

    final id = await attribute(
      rec.id,
      0,
      vectorAt(0),
      length: const Duration(milliseconds: 700),
    );

    expect(id, isNull);
    expect((await repo.segmentsOf(rec.id)).single.speakerId, isNull);
    expect(await repo.speakerProfiles(), isEmpty);
  });

  test('profiles from a different embedder are never compared against',
      () async {
    // A vector from another model lives in another space. Matching against it
    // would produce a confident answer from a meaningless number.
    final rec = await newRecording();
    await addSegment(rec.id, 0, 'ONE');
    await repo.enrollSpeaker(
      name: 'From an older build',
      embedding: vectorAt(0),
      embeddingModelId: 'some-other-embedder',
    );

    await attributor.begin();
    await attribute(rec.id, 0, vectorAt(0));

    final speakers = await repo.speakerProfiles();
    expect(speakers, hasLength(2), reason: 'enrolled fresh, did not match');
    expect(
      speakers.where((s) => s.speaker.embeddingModelId == modelId),
      hasLength(1),
    );
  });

  test('speakers carry across recordings', () async {
    final first = await newRecording('r1');
    await addSegment(first.id, 0, 'ONE');
    await attributor.begin();
    final id = await attribute(first.id, 0, vectorAt(0));

    // A second recording, a fresh attributor — as a new session would be.
    final second = await newRecording('r2');
    await addSegment(second.id, 0, 'AGAIN');
    final next = SpeakerAttributor(
      repository: repo,
      tuning: tuning,
      embeddingModelId: modelId,
    );
    await next.begin();
    final again = await next.attribute(
      recordingId: second.id,
      segmentIdx: 0,
      embedding: vectorAt(0.05),
      halvesApart: null,
      start: Duration.zero,
      end: const Duration(seconds: 4),
    );

    expect(again, id);
    expect(await repo.speakerProfiles(), hasLength(1));
  });

  group('a new voice waits for enough speech', () {
    const floor = SpeakerTuning(
      matchDistanceThreshold: 0.35,
      minimumEnrollEvidence: Duration(seconds: 8),
      ignoresMixedPieces: true,
    );
    const three = Duration(seconds: 3);
    late Recording rec;

    setUp(() async {
      attributor = SpeakerAttributor(
        repository: repo,
        tuning: floor,
        embeddingModelId: modelId,
      );
      rec = await newRecording();
      for (var i = 0; i < 5; i++) {
        await addSegment(rec.id, i, 'LINE $i');
      }
    });

    Future<List<int?>> names() async => [
      for (final segment in await repo.segmentsOf(rec.id)) segment.speakerId,
    ];

    Future<List<SpeakerSampleRow>> samples() =>
        db.select(db.speakerSamples).get();

    test('one short piece that matches nobody leaves nothing behind', () async {
      await attributor.begin();

      final id = await attribute(rec.id, 0, vectorAt(0), length: three);

      expect(id, isNull);
      expect(await names(), everyElement(isNull));
      expect(await repo.speakerProfiles(), isEmpty);
      expect(await samples(), isEmpty);
    });

    test('the piece that reaches the floor names them all', () async {
      await attributor.begin();

      expect(await attribute(rec.id, 0, vectorAt(0), length: three), isNull);
      expect(await attribute(rec.id, 1, vectorAt(0.1), length: three), isNull);
      final id = await attribute(rec.id, 2, vectorAt(0.2), length: three);

      expect(id, isNotNull);
      expect(await names(), [id, id, id, null, null]);
      final profile = (await repo.speakerProfiles()).single;
      expect(profile.speaker.displayName, 'Recognized Voice 1');
      expect(profile.speaker.updateCount, 3);
      expect(cosineDistance(profile.embedding, vectorAt(0.1)), lessThan(1e-6));

      final kept = await samples();
      expect([for (final s in kept) s.startMs], [0, 5000, 10000]);
      expect([for (final s in kept) s.endMs], [3000, 8000, 13000]);
      expect({for (final s in kept) s.embeddingModelId}, {modelId});
      // Each piece as it was heard, not the average they made.
      expect(decodeEmbedding(kept.first.embedding), vectorAt(0));

      // From here on it is a voice like any other.
      expect(await attribute(rec.id, 3, vectorAt(0.1), length: three), id);
      expect((await repo.speakerProfiles()).single.speaker.updateCount, 4);
      expect(await samples(), hasLength(4));
    });

    test('a line with somebody else in it gets the name, and is no evidence',
        () async {
      await attributor.begin();
      await attribute(rec.id, 0, vectorAt(0), length: three);
      expect(
        await attribute(
          rec.id,
          1,
          vectorAt(0.4),
          length: const Duration(seconds: 5),
          halvesApart: 0.6,
        ),
        isNull,
      );
      await attribute(rec.id, 2, vectorAt(0), length: three);
      final id = await attribute(rec.id, 3, vectorAt(0), length: three);

      expect(await names(), [id, id, id, id, null]);
      expect([for (final s in await samples()) s.startMs], [0, 10000, 15000]);
      final profile = (await repo.speakerProfiles()).single;
      expect(profile.speaker.updateCount, 3);
      expect(cosineDistance(profile.embedding, vectorAt(0)), lessThan(1e-6));
    });

    test('one piece as long as the floor enrols at once', () async {
      await attributor.begin();
      final id = await attribute(
        rec.id,
        0,
        vectorAt(0),
        length: const Duration(seconds: 8),
      );
      expect(id, isNotNull);
      expect(await samples(), hasLength(1));
    });

    test('a piece nearer a waiting voice than a stored one joins it', () async {
      final maya = await repo.enrollSpeaker(
        name: 'Maya',
        embedding: vectorAt(0),
        embeddingModelId: modelId,
      );
      await attributor.begin();

      await attribute(rec.id, 0, vectorAt(0.9), length: three);
      // Within the distance of Maya too (0.30), but much closer to the other.
      expect(await attribute(rec.id, 1, vectorAt(0.8), length: three), isNull);
      final id = await attribute(rec.id, 2, vectorAt(0.85), length: three);

      expect(id, isNot(maya));
      expect(await names(), [id, id, id, null, null]);
      expect(
        (await repo.speakerProfiles())
            .firstWhere((p) => p.speaker.id == maya)
            .speaker
            .updateCount,
        1,
      );
    });

    test('a stored voice still learns from one short piece', () async {
      final maya = await repo.enrollSpeaker(
        name: 'Maya',
        embedding: vectorAt(0),
        embeddingModelId: modelId,
      );
      await attributor.begin();

      expect(await attribute(rec.id, 0, vectorAt(0.2), length: three), maya);

      final profile = (await repo.speakerProfiles()).single;
      expect(profile.speaker.updateCount, 2);
      expect(cosineDistance(profile.embedding, vectorAt(0.1)), lessThan(1e-6));
      expect(await samples(), hasLength(1));
    });

    test('voices still waiting are gone with the next recording', () async {
      await attributor.begin();
      await attribute(rec.id, 0, vectorAt(0), length: three);
      await attribute(rec.id, 1, vectorAt(0), length: three);

      final next = await newRecording('r2');
      await addSegment(next.id, 0, 'AGAIN');
      await attributor.begin();
      expect(await attribute(next.id, 0, vectorAt(0), length: three), isNull);

      expect(await names(), everyElement(isNull));
      expect(await repo.speakerProfiles(), isEmpty);
    });

    test('a voice that cannot be stored leaves no half of itself', () async {
      await attributor.begin();
      await attribute(rec.id, 0, vectorAt(0), length: three);
      await attribute(rec.id, 1, vectorAt(0), length: three);
      // Fails on the last write of the transaction's first piece, when the
      // speaker and a line already are in it.
      await db.customStatement(
        'CREATE TRIGGER full BEFORE INSERT ON speaker_samples '
        "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
      );

      expect(await attribute(rec.id, 2, vectorAt(0), length: three), isNull);

      expect(await repo.speakerProfiles(), isEmpty);
      expect(await names(), everyElement(isNull));
      expect(
        [for (final s in await repo.segmentsOf(rec.id)) s.displayText],
        [for (var i = 0; i < 5; i++) 'LINE $i'],
      );

      // It is still waiting, so the next piece brings the others with it.
      await db.customStatement('DROP TRIGGER full');
      final id = await attribute(rec.id, 3, vectorAt(0), length: three);
      expect(id, isNotNull);
      expect(await names(), [id, id, id, id, null]);
    });

    test('everything drawn from the lines hears of a late name', () async {
      // The live strip and the detail screen watch the segments, the archive
      // strip their bounds, the masthead the speakers.
      final segments = <List<int?>>[];
      final bounds = <List<int?>>[];
      final speakers = <int>[];
      final subscriptions = [
        repo
            .watchSegments(rec.id)
            .listen((s) => segments.add([for (final x in s) x.speakerId])),
        repo
            .watchBounds(rec.id)
            .listen((s) => bounds.add([for (final x in s) x.speakerId])),
        repo.watchSpeakersIn(rec.id).listen((s) => speakers.add(s.length)),
      ];
      await attributor.begin();
      await attribute(rec.id, 0, vectorAt(0), length: three);
      await attribute(rec.id, 1, vectorAt(0), length: three);
      await pumpEventQueue();
      expect(bounds.last, everyElement(isNull));

      final id = await attribute(rec.id, 2, vectorAt(0), length: three);
      await pumpEventQueue();

      expect(segments.last, [id, id, id, null, null]);
      expect(bounds.last, [id, id, id, null, null]);
      expect(speakers.last, 1);
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
    });
  });

  group('the number of a new voice', () {
    Future<String?> nameOf(int id) async => (await repo.speakerProfiles())
        .firstWhere((p) => p.speaker.id == id)
        .speaker
        .displayName;

    test('is not taken again after a merge', () async {
      final rec = await newRecording();
      for (var i = 0; i < 4; i++) {
        await addSegment(rec.id, i, 'X');
      }
      await attributor.begin();
      final one = (await attribute(rec.id, 0, vectorAt(0)))!;
      final two = (await attribute(rec.id, 1, vectorAt(math.pi / 2)))!;
      final three = (await attribute(rec.id, 2, vectorAt(math.pi)))!;
      expect(await nameOf(three), 'Recognized Voice 3');
      await repo.mergeSpeakers(fromId: two, intoId: one);

      // Two voices are left, and one of them is already number 3.
      await attributor.begin();
      final next = (await attribute(rec.id, 3, vectorAt(math.pi / 2 * 3)))!;
      expect(await nameOf(next), 'Recognized Voice 4');
    });

    test('counts voices another model learned', () async {
      await repo.enrollSpeaker(
        name: 'Recognized Voice 6',
        embedding: vectorAt(0),
        embeddingModelId: 'some-other-embedder',
      );
      final rec = await newRecording();
      await addSegment(rec.id, 0, 'ONE');
      await attributor.begin();
      final id = (await attribute(rec.id, 0, vectorAt(0)))!;
      expect(await nameOf(id), 'Recognized Voice 7');
    });

    test('is not used up by voices that are only waiting', () async {
      attributor = SpeakerAttributor(
        repository: repo,
        tuning: const SpeakerTuning(
          matchDistanceThreshold: 0.35,
          minimumEnrollEvidence: Duration(seconds: 8),
        ),
        embeddingModelId: modelId,
      );
      final rec = await newRecording();
      for (var i = 0; i < 3; i++) {
        await addSegment(rec.id, i, 'X');
      }
      await attributor.begin();
      await attribute(rec.id, 0, vectorAt(0));
      await attribute(rec.id, 1, vectorAt(math.pi / 2));
      final id = (await attribute(rec.id, 2, vectorAt(math.pi / 2)))!;
      expect(await nameOf(id), 'Recognized Voice 1');
    });

    test('ignores chosen names, and numbers too long to be ours', () {
      expect(Speaker.nextGeneratedName(const []), 'Recognized Voice 1');
      expect(
        Speaker.nextGeneratedName([
          null,
          'Maya Okonkwo',
          'Recognized Voice 2',
          'Recognized Voice 9 (guest)',
          'Recognized Voice 99999999999999999999999',
        ]),
        'Recognized Voice 3',
      );
    });
  });

  test('without begin() nothing is attributed and nothing breaks', () async {
    final rec = await newRecording();
    await addSegment(rec.id, 0, 'ONE');

    final id = await attribute(rec.id, 0, vectorAt(0));

    expect(id, isNull);
    expect((await repo.segmentsOf(rec.id)).single.displayText, 'ONE');
  });

  group('speakersIn', () {
    test('lists them in the order they first spoke', () async {
      final rec = await newRecording();
      for (var i = 0; i < 3; i++) {
        await addSegment(rec.id, i, 'X');
      }
      await attributor.begin();

      // Second voice speaks first in the timeline order 0, 1, 2.
      await attribute(rec.id, 0, vectorAt(math.pi / 2));
      await attribute(rec.id, 1, vectorAt(0));
      await attribute(rec.id, 2, vectorAt(math.pi / 2 + 0.05));

      final speakers = await repo.speakersIn(rec.id);
      expect(speakers, hasLength(2));
      expect(speakers.first.displayName, 'Recognized Voice 1');
    });

    test('is empty for an unattributed recording', () async {
      final rec = await newRecording();
      await addSegment(rec.id, 0, 'ONE');
      expect(await repo.speakersIn(rec.id), isEmpty);
    });
  });

  group('mergeSpeakers', () {
    test('re-points segments and samples, folds the profile, leaves no orphan',
        () async {
      final rec = await newRecording();
      await addSegment(rec.id, 0, 'ONE');
      await addSegment(rec.id, 1, 'TWO');
      await attributor.begin();

      final a = (await attribute(rec.id, 0, vectorAt(0)))!;
      final b = (await attribute(rec.id, 1, vectorAt(math.pi / 2)))!;
      expect(a, isNot(b));

      await repo.mergeSpeakers(fromId: b, intoId: a);

      final segments = await repo.segmentsOf(rec.id);
      expect(segments.map((s) => s.speakerId), [a, a]);

      final speakers = await repo.speakerProfiles();
      expect(speakers, hasLength(1));
      expect(speakers.single.speaker.id, a);
      // Both sides' history is now behind the surviving profile.
      expect(speakers.single.speaker.updateCount, 2);

      final samples = await db.select(db.speakerSamples).get();
      expect(samples.map((s) => s.speakerId), [a, a]);
    });

    test('each side counts for as much as it has heard', () async {
      // Nine pieces of one voice against one of the other, whichever way
      // round the merge is asked for.
      for (final intoTheLarger in [true, false]) {
        final large = await repo.enrollSpeaker(
          name: 'Maya',
          embedding: vectorAt(0),
          embeddingModelId: modelId,
        );
        await repo.updateSpeakerEmbedding(
          speakerId: large,
          merged: vectorAt(0),
          updateCount: 9,
        );
        final small = await repo.enrollSpeaker(
          name: 'Recognized Voice 1',
          embedding: vectorAt(math.pi / 2),
          embeddingModelId: modelId,
        );
        final (from, into) = intoTheLarger ? (small, large) : (large, small);

        await repo.mergeSpeakers(fromId: from, intoId: into);

        final merged = (await repo.speakerProfiles()).firstWhere(
          (p) => p.speaker.id == into,
        );
        expect(merged.speaker.updateCount, 10);
        expect(
          cosineDistance(merged.embedding, vectorAt(math.atan(1 / 9))),
          lessThan(1e-6),
          reason: 'into the larger: $intoTheLarger',
        );
      }
    });

    test('merging a speaker into itself does nothing', () async {
      final rec = await newRecording();
      await addSegment(rec.id, 0, 'ONE');
      await attributor.begin();
      final a = (await attribute(rec.id, 0, vectorAt(0)))!;

      await repo.mergeSpeakers(fromId: a, intoId: a);

      expect(await repo.speakerProfiles(), hasLength(1));
      expect((await repo.segmentsOf(rec.id)).single.speakerId, a);
    });

    test('an unknown id is a no-op rather than a half-merge', () async {
      final rec = await newRecording();
      await addSegment(rec.id, 0, 'ONE');
      await attributor.begin();
      final a = (await attribute(rec.id, 0, vectorAt(0)))!;

      await repo.mergeSpeakers(fromId: 9999, intoId: a);

      expect(await repo.speakerProfiles(), hasLength(1));
      expect((await repo.segmentsOf(rec.id)).single.speakerId, a);
    });
  });

  group('renameSpeaker', () {
    test('a chosen name is distinguishable from a generated one', () async {
      final rec = await newRecording();
      await addSegment(rec.id, 0, 'ONE');
      await attributor.begin();
      final id = (await attribute(rec.id, 0, vectorAt(0)))!;

      expect((await repo.speakerProfiles()).single.speaker.isNamed, isFalse);

      await repo.renameSpeaker(id, 'Maya Okonkwo');

      final speaker = (await repo.speakerProfiles()).single.speaker;
      expect(speaker.displayName, 'Maya Okonkwo');
      expect(speaker.isNamed, isTrue);
    });

    test('the name applies everywhere that speaker appears', () async {
      // Renaming is archive-wide by nature: the speaker row is shared, so
      // every recording pointing at it re-renders with the new name.
      final first = await newRecording('r1');
      await addSegment(first.id, 0, 'ONE');
      await attributor.begin();
      final id = (await attribute(first.id, 0, vectorAt(0)))!;

      final second = await newRecording('r2');
      await addSegment(second.id, 0, 'AGAIN');
      await attributor.attribute(
        recordingId: second.id,
        segmentIdx: 0,
        embedding: vectorAt(0.05),
        halvesApart: null,
        start: Duration.zero,
        end: const Duration(seconds: 4),
      );

      await repo.renameSpeaker(id, 'Maya Okonkwo');

      expect((await repo.speakersIn(first.id)).single.displayName, 'Maya Okonkwo');
      expect(
        (await repo.speakersIn(second.id)).single.displayName,
        'Maya Okonkwo',
      );
    });
  });
}
