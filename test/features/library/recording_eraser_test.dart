/// Forgetting a recording, against a real database.
///
/// The rule: once a deleted recording is purged, nothing that was made from it
/// is left, and nothing that was not made from it is touched. A delete that can
/// still be undone changes nothing at all.
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/features/agent/archive_repository.dart';
import 'package:minute/features/agent/ask_threads.dart';
import 'package:minute/features/index/entry_prose.dart';
import 'package:minute/features/index/index_repository.dart';
import 'package:minute/features/index/index_service.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/speakers/speaker_attributor.dart';
import 'package:minute/features/speakers/speaker_resolver.dart';

import '../../support/llm_fakes.dart';

const model = 'campplus-sv-zh-en-16k-common-advanced';
const otherModel = 'titanet-small';

/// Both real models are this wide, which is why mixing them raises no error.
Float32List voiceAt(double angle) => Float32List(192)
  ..[0] = math.cos(angle)
  ..[1] = math.sin(angle);

Matcher closeToVoice(Float32List expected) => predicate<Float32List>(
  (actual) =>
      actual.length == expected.length &&
      cosineDistance(actual, expected) < 1e-6,
  'is the voice expected',
);

void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late IndexRepository index;
  late DriftAskThreadRepository threads;
  late ArchiveRepository archive;
  late Directory home;

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    index = IndexRepository(db);
    threads = DriftAskThreadRepository(db);
    archive = ArchiveRepository(db);
    home = Directory.systemTemp.createTempSync('minute_erase');
  });

  tearDown(() async {
    await db.close();
    if (home.existsSync()) home.deleteSync(recursive: true);
  });

  /// A finished recording of [lines], with audio.
  Future<Recording> record(
    String uuid, {
    String title = 'Platform sync',
    DateTime? at,
    List<String> lines = const ['The audit closes on Thursday.'],
  }) async {
    final recording = await repo.startRecording(
      uuid: uuid,
      title: title,
      startedAt: at ?? DateTime(2026, 7, 21, 10),
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    await repo.appendSegments(recording.id, [
      for (final (i, line) in lines.indexed)
        NewSegment(
          idx: i,
          start: Duration(seconds: i * 5),
          end: Duration(seconds: i * 5 + 4),
          text: line,
        ),
    ]);
    final audio = Directory('${home.path}/$uuid')..createSync();
    File('${audio.path}/chunk-0000.wav').writeAsBytesSync([1, 2, 3]);
    await repo.finishRecording(
      recordingId: recording.id,
      endedAt: DateTime(2026, 7, 21, 11),
      duration: const Duration(seconds: 30),
      audioPath: audio.path,
      audioBytes: 3,
      audioRetained: true,
    );
    await repo.setState(recording.id, RecordingLifecycle.ready);
    return recording;
  }

  Future<void> purge(Recording recording) async {
    await repo.softDelete(recording.id);
    expect(await repo.purge(recording.id, audioHome: home), isTrue);
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
  }

  Future<int> enroll(String name, {String space = model, double at = 0}) =>
      repo.enrollSpeaker(
        name: name,
        embedding: voiceAt(at),
        embeddingModelId: space,
      );

  /// [speaker] says line [line] of [recording]. Without [voice] only the name
  /// is on the line, as when a person puts it there.
  Future<void> heard(
    int speaker,
    Recording recording, {
    double? voice,
    String space = model,
    int line = 0,
  }) async {
    await repo.attributeSegment(
      recordingId: recording.id,
      idx: line,
      speakerId: speaker,
    );
    if (voice == null) return;
    await repo.recordSpeakerSample(
      speakerId: speaker,
      recordingId: recording.id,
      start: Duration(seconds: line * 5),
      end: Duration(seconds: line * 5 + 4),
      embedding: voiceAt(voice),
      embeddingModelId: space,
    );
  }

  Future<SpeakerRow?> speaker(int id) =>
      (db.select(db.speakers)..where((s) => s.id.equals(id))).getSingleOrNull();

  /// An entry [recordings] mention, with a model's text about it if [prose].
  Future<int> entry(
    String name,
    List<Recording> recordings, {
    bool prose = true,
    WikiKind kind = WikiKind.person,
  }) async {
    final id = await index.createEntry(kind: kind, canonicalName: name);
    for (final recording in recordings) {
      await index.replaceLinksFor(
        entryId: id,
        recordingId: recording.id,
        links: [
          PendingLink(
            recordingId: recording.id,
            segmentId: (await repo.segmentsOf(recording.id)).first.id,
            occurredAt: recording.startedAt.millisecondsSinceEpoch,
            excerpt: '$name closes the audit.',
          ),
        ],
      );
    }
    if (prose) {
      await index.writeGenerated(
        entryId: id,
        summary: '$name closes the audit on Thursday.',
        body: '- Closes the audit.',
        generatedBy: 'test-llm',
        sourceWatermark: await index.newestRecordingId(),
      );
    }
    return id;
  }

  Future<WikiEntryRow?> entryRow(int id) => (db.select(
    db.wikiEntries,
  )..where((w) => w.id.equals(id))).getSingleOrNull();

  Future<int> thread(
    String answer, {
    List<AskStep> trail = const [],
    int? continuing,
  }) async => (await threads.record(
    NewAskTurn(
      question: 'When does the audit close?',
      answer: answer,
      provenance: 'ANSWER · WRITTEN ON THIS DEVICE',
      offDevice: false,
      trail: trail,
    ),
    threadId: continuing,
  )).threadId;

  Future<Set<int>> keptThreads() async => {
    for (final row in await db.select(db.askThreads).get()) row.id,
  };

  /// Every row the app stores, to tell whether anything changed at all.
  Future<Map<String, List<Map<String, Object?>>>> everything() async => {
    for (final table in db.allTables)
      if (table is! VirtualTableInfo)
        table.actualTableName: [
          for (final row
              in await db
                  .customSelect('SELECT * FROM ${table.actualTableName}')
                  .get())
            row.data,
        ],
  };

  Future<int> matches(String word) async {
    final found = await archive.search(word);
    return found.segments.length + found.notes.length + found.wiki.length;
  }

  group('a voice', () {
    test('heard only there is forgotten, also one somebody named', () async {
      final gone = await record('gone');
      final numbered = await enroll('Recognized Voice 1');
      final maya = await enroll('Maya', at: 1);
      await heard(numbered, gone, voice: 0);
      await heard(maya, gone, voice: 1);

      await purge(gone);

      expect(await db.select(db.speakers).get(), isEmpty);
    });

    test('heard elsewhere is made again from what is left', () async {
      final kept = await record('kept', lines: ['One.', 'Two.']);
      final gone = await record('gone');
      final maya = await enroll('Maya');
      await heard(maya, kept, voice: 0.1);
      await heard(maya, kept, voice: 0.3, line: 1);
      await heard(maya, gone, voice: 1.2);
      // A running average, the deleted recording in it.
      await repo.updateSpeakerEmbedding(
        speakerId: maya,
        merged: voiceAt(0.6),
        updateCount: 9,
      );
      final before = await speaker(maya);

      await purge(gone);

      final profile = (await repo.speakerProfilesIn(model)).single;
      expect(
        profile.embedding,
        meanEmbedding([voiceAt(0.1), voiceAt(0.3)]),
        reason: 'the routine that builds every profile from samples',
      );
      expect(profile.weight, 2);
      expect(profile.derived, isFalse);
      final row = await speaker(maya);
      expect(row?.displayName, 'Maya');
      expect(row?.embeddingDim, 192);
      expect(row?.lastSeenAt, before?.lastSeenAt, reason: 'nobody spoke');
    });

    test('nobody heard there is left as it was', () async {
      final kept = await record('kept');
      final gone = await record('gone');
      final dev = await enroll('Dev', at: 0.7);
      await heard(dev, kept, voice: 0.2);
      final before = await speaker(dev);

      await purge(gone);

      expect(await speaker(dev), before);
    });

    test('that is only a name on lines elsewhere keeps them, and matches '
        'nobody', () async {
      final kept = await record('kept');
      final gone = await record('gone');
      final maya = await enroll('Maya');
      await heard(maya, gone, voice: 0);
      await heard(maya, kept);

      await purge(gone);

      final row = await speaker(maya);
      expect(row?.displayName, 'Maya');
      expect(row?.embedding, isEmpty);
      expect(row?.embeddingDim, 0);
      expect(row?.updateCount, 0);
      expect((await repo.segmentsOf(kept.id)).single.speakerId, maya);
      expect((await repo.speakersIn(kept.id)).single.displayName, 'Maya');

      // Not a voice the model knows, for Settings or for a recording.
      expect(await repo.speakerProfilesIn(model), isEmpty);
      final coverage = await repo.watchVoiceCoverage(model).first;
      expect(coverage.total, 1);
      expect(coverage.unknown, 1);

      final next = await record('next');
      final attributor = SpeakerAttributor(
        repository: repo,
        tuning: const SpeakerTuning(matchDistanceThreshold: 0.35),
        embeddingModelId: model,
      );
      await attributor.begin();
      final heardNow = await attributor.attribute(
        recordingId: next.id,
        segmentIdx: 0,
        embedding: voiceAt(0),
        halvesApart: null,
        start: Duration.zero,
        end: const Duration(seconds: 4),
      );
      expect(heardNow, isNotNull);
      expect(heardNow, isNot(maya), reason: 'the same voice, and not known');
    });

    test('that was emptied can be learned again, in the same space', () async {
      final kept = await record('kept');
      final gone = await record('gone');
      final maya = await enroll('Maya');
      await heard(maya, gone, voice: 0);
      await heard(maya, kept);
      await purge(gone);

      // What Learn voices again writes, from the lines that carry her name.
      await repo.addSamples(
        recordingId: kept.id,
        samples: [
          NewSpeakerSample(
            speakerId: maya,
            start: Duration.zero,
            end: const Duration(seconds: 4),
            embedding: voiceAt(0.2),
            embeddingModelId: model,
          ),
        ],
      );

      final profile = (await repo.speakerProfilesIn(model)).single;
      expect(profile.derived, isTrue);
      expect(profile.embedding, closeToVoice(voiceAt(0.2)));
      expect((await repo.watchVoiceCoverage(model).first).unknown, 0);
    });

    test('merged into an emptied one gives it its profile', () async {
      final kept = await record('kept', lines: ['One.', 'Two.']);
      final gone = await record('gone');
      final maya = await enroll('Maya');
      await heard(maya, gone, voice: 0);
      await heard(maya, kept);
      await purge(gone);
      final stranger = await enroll('Recognized Voice 2', at: 0.4);
      await heard(stranger, kept, voice: 0.4, line: 1);

      await repo.mergeSpeakers(fromId: stranger, intoId: maya);

      final profile = (await repo.speakerProfilesIn(model)).single;
      expect(profile.speaker.displayName, 'Maya');
      expect(profile.embedding, closeToVoice(voiceAt(0.4)));
      expect(profile.weight, 1);
    });

    test('known to two models is forgotten in each by itself', () async {
      final kept = await record('kept', lines: ['One.', 'Two.']);
      final gone = await record('gone');
      final maya = await enroll('Maya');
      await heard(maya, kept, voice: 0.1);
      await heard(maya, kept, voice: 2, space: otherModel, line: 1);
      await heard(maya, gone, voice: 1);
      await heard(maya, gone, voice: 3, space: otherModel);

      await purge(gone);

      final here = (await repo.speakerProfilesIn(model)).single;
      expect(here.embedding, closeToVoice(voiceAt(0.1)));
      expect(here.weight, 1);
      final there = (await repo.speakerProfilesIn(otherModel)).single;
      expect(there.derived, isTrue);
      expect(there.embedding, closeToVoice(voiceAt(2)));
      expect(there.weight, 1);
    });

    test(
      'left only with samples of another model does not borrow them',
      () async {
        final kept = await record('kept');
        final gone = await record('gone');
        final maya = await enroll('Maya');
        await heard(maya, gone, voice: 0);
        await heard(maya, kept, voice: 2, space: otherModel);

        await purge(gone);

        final row = await speaker(maya);
        expect(row?.embeddingModelId, model);
        expect(row?.embedding, isEmpty);
        expect(await repo.speakerProfilesIn(model), isEmpty);
        expect(
          (await repo.speakerProfilesIn(otherModel)).single.embedding,
          closeToVoice(voiceAt(2)),
        );
      },
    );

    test('from before samples were kept is still forgotten', () async {
      // Names on lines, and a profile with nothing behind it to show where it
      // came from.
      final kept = await record('kept');
      final gone = await record('gone', lines: ['One.', 'Two.']);
      final onlyThere = await enroll('Priya');
      final onBoth = await enroll('Maya', at: 1);
      await heard(onlyThere, gone);
      await heard(onBoth, gone, line: 1);
      await heard(onBoth, kept);

      await purge(gone);

      expect(await speaker(onlyThere), isNull);
      expect((await speaker(onBoth))?.displayName, 'Maya');
      expect((await speaker(onBoth))?.embedding, isEmpty);
    });

    test('a sample that does not say its space is in none', () async {
      final kept = await record('kept');
      final gone = await record('gone');
      final maya = await enroll('Maya');
      await heard(maya, gone, voice: 0);
      await heard(maya, kept, voice: 2);
      await db.customStatement(
        'UPDATE speaker_samples SET embedding_model_id = NULL '
        'WHERE recording_id = ?',
        [kept.id],
      );

      await purge(gone);

      expect((await speaker(maya))?.embedding, isEmpty);
    });

    test(
      'heard in a recording that can still be restored is kept for it',
      () async {
        final deleted = await record('deleted');
        final gone = await record('gone');
        final maya = await enroll('Maya');
        await heard(maya, deleted, voice: 0.2);
        await heard(maya, gone, voice: 1);
        await repo.softDelete(deleted.id);

        await purge(gone);

        expect(
          (await repo.speakerProfilesIn(model)).single.embedding,
          closeToVoice(voiceAt(0.2)),
        );
      },
    );
  });

  group('an index entry', () {
    test('mentioned nowhere else goes, with its names and questions', () async {
      final kept = await record('kept');
      final gone = await record('gone');
      final maya = await entry('Maya Okonkwo', [kept]);
      final initials = await entry('Quillfeather', [gone]);
      await index.addAlias(initials, 'Q.F.');
      await index.suggestMerge(
        targetEntryId: maya,
        sourceEntryId: initials,
        candidateName: 'Quillfeather',
        score: 0.8,
        reason: 'initials',
        evidenceRecordingId: kept.id,
      );

      await purge(gone);

      expect(await entryRow(initials), isNull);
      expect(await index.aliasesOf(initials), isEmpty);
      expect(await db.select(db.wikiSuggestions).get(), isEmpty);
      expect(await matches('Quillfeather'), 0);
      expect(await entryRow(maya), isNotNull);
    });

    test(
      'mentioned in a recording that can be restored stays for it',
      () async {
        final deleted = await record('deleted');
        final gone = await record('gone');
        final maya = await entry('Maya', [deleted, gone]);
        await repo.softDelete(deleted.id);

        await purge(gone);
        expect(await entryRow(maya), isNotNull);

        await repo.restore(deleted.id);
        expect(
          (await index.watchEntries({WikiKind.person}).first).single.id,
          maya,
        );
      },
    );

    test('a person wrote is kept, and not listed', () async {
      final gone = await record('gone');
      final maya = await entry('Maya', [gone]);
      await index.saveByHand(
        entryId: maya,
        canonicalName: 'Maya Okonkwo',
        summary: 'My sister-in-law.',
        body: 'Allergic to walnuts.',
      );

      await purge(gone);

      final row = await entryRow(maya);
      expect(row?.summary, 'My sister-in-law.');
      expect(row?.body, 'Allergic to walnuts.');
      expect(await index.watchHasEntries().first, isFalse);
    });

    test(
      'a person wrote loses only the mention when there are others',
      () async {
        final kept = await record('kept');
        final gone = await record('gone');
        final maya = await entry('Maya', [kept, gone]);
        await index.saveByHand(
          entryId: maya,
          canonicalName: 'Maya Okonkwo',
          summary: 'My sister-in-law.',
          body: '',
        );
        final before = await entryRow(maya);

        await purge(gone);

        expect(await entryRow(maya), before);
        expect(await index.mentionsOf(maya), hasLength(1));
      },
    );

    test('a person had rewritten by the model is the model\'s', () async {
      final kept = await record('kept');
      final gone = await record('gone');
      final shared = await entry('Maya', [kept, gone]);
      final alone = await entry('Priya', [gone]);
      for (final id in [shared, alone]) {
        await index.saveByHand(
          entryId: id,
          canonicalName: 'Edited $id',
          summary: 'By hand.',
          body: '',
        );
        // *Update*, confirmed: the text is replaced and the flag stays.
        await index.writeGenerated(
          entryId: id,
          summary: 'Closes the audit.',
          body: '',
          generatedBy: 'test-llm',
          sourceWatermark: gone.id,
        );
      }

      await purge(gone);

      expect(await entryRow(alone), isNull);
      final row = await entryRow(shared);
      expect(row?.summary, isNull);
      expect(row?.autoGenerated, isTrue, reason: 'written again when opened');
    });

    test(
      'mentioned elsewhere loses what a model wrote, and only then',
      () async {
        final kept = await record('kept');
        final gone = await record('gone');
        final shared = await entry('Maya', [kept, gone]);
        final other = await entry('Dev', [kept]);
        final untouched = await entryRow(other);

        await purge(gone);

        final row = await entryRow(shared);
        expect(row?.canonicalName, 'Maya');
        expect(row?.summary, isNull);
        expect(row?.body, isEmpty);
        expect(row?.generatedBy, isNull);
        expect(row?.sourceWatermark, isNull);
        expect(await entryRow(other), untouched);
      },
    );

    test('that lost its text is written again when it is opened', () async {
      final kept = await record('kept');
      final gone = await record('gone', lines: ['A secret about walnuts.']);
      final maya = await entry('Maya', [kept, gone]);
      await purge(gone);

      final host = FakeLlmEngineHost(
        sessionReplies: [
          ScriptedReply.whole('Maya closes the audit.\n---\n- Closes it.'),
        ],
      );
      final modelFile = File('${home.path}/model.litertlm')
        ..writeAsBytesSync(List.filled(16, 0));
      final scheduler = InferenceScheduler(
        memoryProbe: FakeMemoryProbe(
          totalBytes: 8 << 30,
          availableBytes: 6 << 30,
        ),
        tierOverride: ResidencyTier.coResident,
      );
      await scheduler.start();
      addTearDown(scheduler.dispose);
      final service = IndexService(
        index: index,
        library: repo,
        runtime: LocalLlmRuntime(loader: (_) async => host),
        scheduler: scheduler,
        modelConfig: fakeLlmConfig(modelPath: modelFile.path),
        mayRead: () => true,
      );
      addTearDown(service.dispose);
      final container = ProviderContainer(
        overrides: [
          indexRepositoryProvider.overrideWithValue(index),
          indexServiceProvider.overrideWith((ref) async => service),
          indexWaitProvider.overrideWithValue(null),
          llmReadinessProvider.overrideWithValue(LlmReadiness.ready),
        ],
      );
      addTearDown(container.dispose);

      // The page is opened, and that is all.
      container.listen(entryProseProvider(maya), (_, _) {});
      final written = await index
          .watchDetail(maya)
          .firstWhere((detail) => detail?.hasProse ?? false)
          .timeout(const Duration(seconds: 5));

      expect(written?.entry.summary, 'Maya closes the audit.');
      expect(written?.isStale, isFalse);
      expect(host.sessions, hasLength(1));
    });
  });

  group('a question the index asks', () {
    late Recording kept;
    late Recording gone;
    late int maya;
    late int initials;

    Future<void> raise(Recording evidence) => index.suggestMerge(
      targetEntryId: maya,
      sourceEntryId: initials,
      candidateName: 'M.O.',
      score: 0.8,
      reason: 'initials',
      evidenceRecordingId: evidence.id,
      excerpt: 'M.O. closes the audit.',
    );

    setUp(() async {
      kept = await record('kept');
      gone = await record('gone');
      maya = await entry('Maya Okonkwo', [kept, gone]);
      initials = await entry('M.O.', [kept, gone]);
    });

    test('is withdrawn with the recording that raised it', () async {
      await raise(gone);
      await purge(gone);
      expect(await db.select(db.wikiSuggestions).get(), isEmpty);

      // Not for good: another recording may raise it again.
      await raise(kept);
      expect(await index.pendingSuggestions(), hasLength(1));
    });

    test('stands when another recording raised it', () async {
      await raise(kept);
      await purge(gone);
      expect(
        (await index.pendingSuggestions()).single.excerpt,
        'M.O. closes the audit.',
      );
    });

    test('that was answered stays answered, without the quote', () async {
      await raise(gone);
      final asked = (await index.pendingSuggestions()).single;
      await index.resolveSuggestion(asked.id, accepted: false);

      await purge(gone);

      final row = await db.select(db.wikiSuggestions).getSingle();
      expect(row.status, WikiSuggestionStatus.rejected);
      expect(row.excerpt, isNull);
      expect(row.evidenceRecordingId, isNull);
      await raise(kept);
      expect(await index.pendingSuggestions(), isEmpty);
    });
  });

  group('a kept answer', () {
    test('that read the recording goes whole, and the others stay', () async {
      final gone = await record('gone');
      final kept = await record('kept', title: 'Design review');
      final gonePath = await archive.recordingPath(gone.id);
      final keptPath = await archive.recordingPath(kept.id);

      final cites = await thread('On Thursday ($gonePath:4).');
      final shown = await thread(
        'I could not find it.',
        trail: [
          AskStep(
            summary: 'search "audit"',
            output: '$gonePath — the «audit» closes',
          ),
        ],
      );
      final followedUp = await thread('Ines owns it ($keptPath:4).');
      await thread('On Thursday ($gonePath:4).', continuing: followedUp);
      final elsewhere = await thread(
        'Friday ($keptPath:4).',
        trail: [AskStep(summary: 'read_file "$keptPath"', output: '1: Hello')],
      );
      final nothing = await thread('I could not find it.');
      expect(await keptThreads(), {
        cites,
        shown,
        followedUp,
        elsewhere,
        nothing,
      });

      await purge(gone);

      expect(await keptThreads(), {elsewhere, nothing});
      expect(
        (await db.select(db.askTurns).get()).map((t) => t.threadId).toSet(),
        {elsewhere, nothing},
      );
    });

    test('that read its summary goes too', () async {
      final kept = await record('kept', title: 'Design review');
      final gone = await record('gone');
      for (final recording in [kept, gone]) {
        await repo.upsertNote(
          recordingId: recording.id,
          kind: NoteKind.summary,
          title: 'Summary',
          body: 'The audit closes on Thursday.',
          generatedBy: 'test-llm',
        );
      }
      final keptNote = (await repo.notesOf(kept.id)).single;
      final goneNote = (await repo.notesOf(gone.id)).single;
      final other = await thread(
        'Friday.',
        trail: [
          AskStep(
            summary: 'search "audit"',
            output: '${await archive.notePath(keptNote.id)} — the audit',
          ),
        ],
      );
      await thread('Thursday (${await archive.notePath(goneNote.id)}:3).');

      await purge(gone);

      expect(await keptThreads(), {other});
    });
  });

  test('what search finds and compares goes with it', () async {
    final kept = await record('kept', lines: ['The walnut budget.']);
    final gone = await record('gone', lines: ['The walnut secret.']);
    for (final recording in [kept, gone]) {
      final line = (await repo.segmentsOf(recording.id)).single;
      await repo.upsertNote(
        recordingId: recording.id,
        kind: NoteKind.summary,
        title: 'Summary',
        body: 'Walnuts were discussed.',
      );
      await db
          .into(db.passageEmbeddings)
          .insert(
            PassageEmbeddingsCompanion.insert(
              recordingId: recording.id,
              segmentFrom: Value(line.id),
              segmentTo: Value(line.id),
              vector: Uint8List(8),
              dim: 2,
              modelId: 'embedder',
              createdAt: 0,
            ),
          );
    }
    expect(await matches('walnut'), 4);

    await purge(gone);

    expect(await matches('walnut'), 2);
    expect(await matches('secret'), 0);
    // Not only hidden by the join to rows that are gone.
    final postings = await db
        .customSelect(
          'SELECT rowid FROM segment_search '
          "WHERE segment_search MATCH 'secret'",
        )
        .get();
    expect(postings, isEmpty);
    expect(
      (await db.select(db.passageEmbeddings).get()).single.recordingId,
      kept.id,
    );
  });

  Future<void> tick(Recording recording) => db
      .into(db.doneToDos)
      .insert(
        DoneToDosCompanion.insert(
          recordingId: recording.id,
          lineKey: 'close the audit',
          doneAt: 1,
        ),
      );

  test('what was ticked off in it goes, and nothing ticked elsewhere', () async {
    final kept = await record('kept');
    final gone = await record('gone');
    await tick(kept);
    await tick(gone);

    await purge(gone);

    expect(
      (await db.select(db.doneToDos).get()).single.recordingId,
      kept.id,
    );
  });

  /// A recording with something of every kind made from it, and another that
  /// shares half of that.
  Future<Recording> somethingOfEverything() async {
    final kept = await record('kept', title: 'Design review');
    final gone = await record('gone');
    final maya = await enroll('Maya');
    final priya = await enroll('Priya', at: 1);
    await heard(maya, kept, voice: 0.1);
    await heard(maya, gone, voice: 0.9);
    await heard(priya, gone, voice: 1);
    final shared = await entry('Maya', [kept, gone]);
    final alone = await entry('Priya', [gone]);
    await index.bindSpeaker(entryId: alone, speakerId: priya);
    await index.suggestMerge(
      targetEntryId: shared,
      sourceEntryId: alone,
      candidateName: 'Priya',
      score: 0.8,
      reason: 'initials',
      evidenceRecordingId: gone.id,
    );
    await thread('Thursday (${await archive.recordingPath(gone.id)}:4).');
    await tick(gone);
    return gone;
  }

  test('a delete that is undone has changed nothing', () async {
    final recording = await somethingOfEverything();
    final before = await everything();

    await repo.softDelete(recording.id);
    final deleted = await everything();
    expect(
      {...deleted}..remove('recordings'),
      {...before}..remove('recordings'),
    );

    await repo.restore(recording.id);
    expect(await everything(), before);
  });

  test('a purge that fails part of the way has forgotten nothing, and the '
      'next one does it', () async {
    final recording = await somethingOfEverything();
    final beside = await record('beside');
    await repo.softDelete(recording.id);
    await repo.softDelete(beside.id);
    final before = await everything();
    // The entries are the last thing it does.
    await db.customStatement(
      'CREATE TRIGGER stuck BEFORE DELETE ON wiki_entries '
      "BEGIN SELECT RAISE(ABORT, 'stuck'); END",
    );

    await expectLater(
      repo.purge(recording.id, audioHome: home),
      throwsA(anything),
    );
    expect(await everything(), before);

    final nextLaunch = DateTime.now().add(const Duration(seconds: 1));
    await repo.purgeDeleted(deletedBefore: nextLaunch, audioHome: home);
    expect(await repo.byId(recording.id), isNotNull);
    expect(await repo.byId(beside.id), isNull, reason: 'not held up by it');

    await db.customStatement('DROP TRIGGER stuck');
    await repo.purgeDeleted(deletedBefore: nextLaunch, audioHome: home);
    expect(await repo.byId(recording.id), isNull);
    expect((await db.select(db.speakers).get()).single.displayName, 'Maya');
    expect(
      (await db.select(db.wikiEntries).get()).single.canonicalName,
      'Maya',
    );
    expect(await db.select(db.wikiSuggestions).get(), isEmpty);
    expect(await keptThreads(), isEmpty);
  });

  test('audio that will not go keeps everything for another try', () async {
    final recording = await somethingOfEverything();
    await repo.softDelete(recording.id);
    final before = await everything();
    await Process.run('chmod', ['500', '${home.path}/gone']);
    addTearDown(() => Process.run('chmod', ['700', '${home.path}/gone']));

    expect(await repo.purge(recording.id, audioHome: home), isFalse);
    expect(await everything(), before);

    await Process.run('chmod', ['700', '${home.path}/gone']);
    expect(await repo.purge(recording.id, audioHome: home), isTrue);
    expect(await repo.byId(recording.id), isNull);
  });

  test('refuses a recording nobody has deleted', () async {
    final recording = await somethingOfEverything();
    final before = await everything();

    await expectLater(
      repo.purge(recording.id, audioHome: home),
      throwsStateError,
    );

    expect(await everything(), before);
    expect(Directory('${home.path}/gone').existsSync(), isTrue);
  });
}
