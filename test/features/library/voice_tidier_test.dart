/// Tidying the voices, against a real database.
///
/// The rule: exactly the strays go, exactly their lines lose a name, and
/// *Undo* leaves the archive byte for byte as it was. Whatever fails, fails
/// with nothing changed.
library;

import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/db/embeddings.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/features/index/index_repository.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/library/voice_tidier.dart';

final _camPlus = camPlusPlusZhEn.id;
final _titaNet = titaNetSmall.id;

void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late IndexRepository index;
  late VoiceTidier tidier;

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    index = IndexRepository(db);
    tidier = VoiceTidier(
      db,
      floors: {
        for (final spec in speakerCatalog) spec.id: ?spec.minimumEnrollEvidence,
      },
    );
  });

  tearDown(() => db.close());

  /// A finished recording of [lines] five-second lines.
  Future<int> record(String uuid, {int lines = 4}) async {
    final recording = await repo.startRecording(
      uuid: uuid,
      title: 'Kitchen plans',
      startedAt: DateTime(2026, 7, 21, 10),
      asrModelId: 'test-asr',
      effectiveSampleRate: 16000,
    );
    await repo.appendSegments(recording.id, [
      for (var i = 0; i < lines; i++)
        NewSegment(
          idx: i,
          start: Duration(seconds: i * 5),
          end: Duration(seconds: i * 5 + 4),
          text: 'The pipe has to move, line $i.',
        ),
    ]);
    await repo.setState(recording.id, RecordingLifecycle.ready);
    return recording.id;
  }

  Float32List voiceprint(int seed) =>
      Float32List.fromList([for (var i = 0; i < 192; i++) (seed + i) / 200]);

  Future<int> enroll({String? name, String? model}) => repo.enrollSpeaker(
    name: name,
    embedding: voiceprint(7),
    embeddingModelId: model ?? _camPlus,
  );

  Future<void> sample(
    int speaker,
    int recording, {
    required int ms,
    int line = 0,
    String? model,
  }) => repo.recordSpeakerSample(
    speakerId: speaker,
    recordingId: recording,
    start: Duration(seconds: line * 5),
    end: Duration(seconds: line * 5, milliseconds: ms),
    embedding: voiceprint(line),
    embeddingModelId: model ?? _camPlus,
  );

  Future<void> says(int speaker, int recording, int line) => repo
      .attributeSegment(recordingId: recording, idx: line, speakerId: speaker);

  /// A voice heard once, for two seconds, on line [line].
  Future<int> stray(int recording, {int line = 0}) async {
    final id = await enroll();
    await sample(id, recording, ms: 2000, line: line);
    await says(id, recording, line);
    return id;
  }

  /// Every row of every table a tidy could touch, embeddings included.
  Future<Map<String, List<Map<String, Object?>>>> everything() async => {
    for (final table in [
      'speakers',
      'speaker_samples',
      'transcript_segments',
      'recordings',
      'passage_embeddings',
      'wiki_entries',
      'wiki_suggestions',
      'segment_search',
    ])
      table: [
        for (final row
            in await db
                .customSelect('SELECT rowid AS r, * FROM $table ORDER BY rowid')
                .get())
          row.data,
      ],
  };

  Future<Set<int>> speakerIds() async => {
    for (final row in await db.select(db.speakers).get()) row.id,
  };

  Future<List<int?>> speakersOf(int recording) async => [
    for (final line in await repo.segmentsOf(recording)) line.speakerId,
  ];

  Future<int> strayCount() async => (await tidier.watch().first).count;

  test('removes the strays and nothing else, and takes the name off exactly '
      'their lines', () async {
    final meeting = await record('a');
    final other = await record('b');
    final first = await stray(meeting);
    final second = await stray(other, line: 3);
    // Two pieces, together still under the floor.
    final twice = await enroll();
    await sample(twice, meeting, ms: 3999, line: 1);
    await sample(twice, other, ms: 4000, line: 1);
    await says(twice, meeting, 1);

    final named = await enroll(name: 'Priya');
    await sample(named, meeting, ms: 2000, line: 2);
    await says(named, meeting, 2);
    final known = await enroll();
    await sample(known, other, ms: 4000);
    await sample(known, meeting, ms: 4000, line: 3);
    await says(known, meeting, 3);
    final titaNet = await enroll(model: _titaNet);
    await sample(titaNet, other, ms: 2000, line: 2, model: _titaNet);
    await says(titaNet, other, 2);

    expect(await strayCount(), 3);
    final tidied = await tidier.tidy();

    expect(tidied.count, 3);
    expect({for (final s in tidied.speakers) s.id}, {first, second, twice});
    expect(await speakerIds(), {named, known, titaNet});
    expect(await speakersOf(meeting), [null, null, named, known]);
    expect(await speakersOf(other), [null, null, titaNet, null]);
    expect(
      {for (final s in await db.select(db.speakerSamples).get()) s.speakerId},
      {named, known, titaNet},
    );
    expect((await repo.segmentsOf(meeting)).first.text, isNotEmpty);
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
    expect(await strayCount(), 0);
  });

  test(
    'a voice with lines and no samples cannot be measured, and stays',
    () async {
      final meeting = await record('a');
      final id = await enroll();
      await says(id, meeting, 0);

      expect(await strayCount(), 0);
      expect((await tidier.tidy()).count, 0);
      expect(await speakersOf(meeting), [id, null, null, null]);
    },
  );

  test('the owner of the phone stays', () async {
    final id = await stray(await record('a'));
    await (db.update(db.speakers)..where((s) => s.id.equals(id))).write(
      const SpeakersCompanion(isSelf: Value(true)),
    );
    expect(await strayCount(), 0);
  });

  test('a recording in the bin counts like any other', () async {
    final meeting = await record('a');
    final gone = await record('b');
    final known = await enroll();
    await sample(known, meeting, ms: 4000);
    await sample(known, gone, ms: 4000);
    final id = await stray(gone);
    await repo.softDelete(gone);

    expect(await strayCount(), 1);
    expect((await tidier.tidy()).speakers.single.id, id);
  });

  group('samples in two models’ spaces', () {
    test('are the same speech, counted once', () async {
      final meeting = await record('a');
      final id = await enroll();
      for (final model in [_camPlus, _titaNet]) {
        await sample(id, meeting, ms: 5000, model: model);
      }
      expect(await strayCount(), 1);
    });

    test('and a voice another model knows well is not a stray', () async {
      final meeting = await record('a');
      final id = await enroll();
      // Moved to this space by the one line that kept its audio.
      await sample(id, meeting, ms: 3000);
      for (var line = 0; line < 4; line++) {
        await sample(id, meeting, ms: 4000, line: line, model: _titaNet);
      }
      expect(await strayCount(), 0);
      expect((await tidier.tidy()).count, 0);
    });
  });

  group('a voice the index holds by id stays', () {
    test('through an entry', () async {
      final id = await stray(await record('a'));
      final entry = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Priya',
      );
      await index.bindSpeaker(entryId: entry, speakerId: id);
      expect(await strayCount(), 0);
      expect((await tidier.tidy()).count, 0);
    });

    test('through a question', () async {
      final id = await stray(await record('a'));
      final entry = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Priya',
      );
      await db
          .into(db.wikiSuggestions)
          .insert(
            WikiSuggestionsCompanion.insert(
              kind: WikiSuggestionKind.speakerBinding,
              targetEntryId: entry,
              candidateName: 'Priya',
              normalizedCandidate: 'priya',
              score: 0.5,
              speakerId: Value(id),
              status: WikiSuggestionStatus.pending,
              createdAt: 1,
            ),
          );
      expect(await strayCount(), 0);
      expect((await tidier.tidy()).count, 0);
    });
  });

  test('the count follows the archive', () async {
    final meeting = await record('a');
    final id = await stray(meeting);
    final counts = tidier.watch().map((s) => s.count).distinct();
    final seen = expectLater(counts, emitsInOrder([1, 0, 1, 0]));

    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 20));
    await settle();
    await repo.renameSpeaker(id, 'Priya');
    await settle();
    await repo.renameSpeaker(id, 'Recognized Voice 1');
    await settle();
    await tidier.tidy();
    await seen;
  });

  group('undo', () {
    test('puts back every row, byte for byte', () async {
      final meeting = await record('a');
      final other = await record('b');
      await stray(meeting);
      await stray(other, line: 2);
      final twice = await enroll();
      await sample(twice, meeting, ms: 1500, line: 1);
      await sample(twice, meeting, ms: 1500, line: 1, model: _titaNet);
      await says(twice, meeting, 1);
      await says(twice, other, 3);
      final before = await everything();

      final tidied = await tidier.tidy();
      expect(await everything(), isNot(before));
      await tidier.undo(tidied);

      expect(await everything(), before);
      expect(await strayCount(), 3);
    });

    test('leaves a line somebody has been given since alone', () async {
      final meeting = await record('a');
      final id = await stray(meeting);
      await says(id, meeting, 1);
      final priya = await enroll(name: 'Priya');

      final tidied = await tidier.tidy();
      await says(priya, meeting, 0);
      await tidier.undo(tidied);

      expect(await speakersOf(meeting), [priya, id, null, null]);
    });

    test('a voice learned in between never has one of the old ids', () async {
      final meeting = await record('a');
      final id = await stray(meeting);
      final tidied = await tidier.tidy();
      final newcomer = await enroll();
      expect(newcomer, greaterThan(id));

      await tidier.undo(tidied);
      expect(await speakerIds(), {id, newcomer});
    });
  });

  group('all or nothing', () {
    Future<void> failOn(String when) => db.customStatement(
      'CREATE TRIGGER fail_here $when BEGIN '
      "SELECT RAISE(ABORT, 'no room left'); END",
    );

    test('a tidy that fails at its last step has done none of it', () async {
      final meeting = await record('a');
      await stray(meeting);
      final before = await everything();
      await failOn('BEFORE DELETE ON speakers');

      await expectLater(tidier.tidy(), throwsA(anything));
      expect(await everything(), before);
    });

    test('an undo that fails at its last step has done none of it', () async {
      final meeting = await record('a');
      await stray(meeting);
      final tidied = await tidier.tidy();
      final after = await everything();
      await failOn('BEFORE UPDATE OF speaker_id ON transcript_segments');

      await expectLater(tidier.undo(tidied), throwsA(anything));
      expect(await everything(), after);
    });

    test('an undo whose id is taken overwrites nobody', () async {
      final meeting = await record('a');
      await stray(meeting);
      final tidied = await tidier.tidy();
      await db
          .into(db.speakers)
          .insert(
            tidied.speakers.single.copyWith(
              uuid: 'spk-other',
              displayName: const Value('Priya'),
            ),
          );
      final after = await everything();

      await expectLater(tidier.undo(tidied), throwsA(anything));
      expect(await everything(), after);
    });
  });

  test('neither touches what search reads', () async {
    final meeting = await record('a');
    await stray(meeting);
    // Read already, so a trigger that queued it again would show.
    await (db.update(db.recordings)..where((r) => r.id.equals(meeting))).write(
      const RecordingsCompanion(embeddedAt: Value(1234), indexedAt: Value(5)),
    );
    await db
        .into(db.passageEmbeddings)
        .insert(
          PassageEmbeddingsCompanion.insert(
            recordingId: meeting,
            segmentFrom: const Value(1),
            segmentTo: const Value(4),
            vector: encodeEmbedding(Float32List.fromList([1, 0])),
            dim: 2,
            modelId: 'test-embedder~r1',
            createdAt: 1,
          ),
        );
    Future<Object> searched() async {
      final all = await everything();
      return [
        all['recordings'],
        all['passage_embeddings'],
        all['segment_search'],
        [
          for (final row
              in await db
                  .customSelect(
                    'SELECT rowid AS r FROM segment_search '
                    "WHERE segment_search MATCH 'pipe' ORDER BY rowid",
                  )
                  .get())
            row.read<int>('r'),
        ],
      ];
    }

    // The index keeps no text of its own; this compares it with the lines.
    Future<void> checkIndex() => db.customStatement(
      "INSERT INTO segment_search (segment_search, rank) VALUES "
      "('integrity-check', 1)",
    );
    final before = await searched();

    final tidied = await tidier.tidy();
    expect(await searched(), before);
    await checkIndex();
    await tidier.undo(tidied);
    expect(await searched(), before);
    await checkIndex();
  });
}
