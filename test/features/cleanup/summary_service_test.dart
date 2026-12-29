/// Summaries.
///
/// A summary is allowed to condense — that is the difference from cleanup — but
/// it is never allowed to invent, and it is never something the user waits on.
/// The transcript it reads is the cleaned text where cleanup got there and the
/// raw text everywhere else, with gaps marked rather than silently closed.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/core/llm/online_writer.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/cleanup/online_summaries.dart';
import 'package:minute/features/cleanup/summary_service.dart';
import 'package:minute/features/cleanup/summary_shape.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';

import '../../support/llm_fakes.dart';
import '../../support/online_model.dart';

const int gb = 1 << 30;

void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late FakeMemoryProbe probe;
  late FakeLlmEngineHost host;
  late Directory tempDir;
  late String modelPath;

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    probe = FakeMemoryProbe(totalBytes: 8 * gb, availableBytes: 6 * gb);
    host = FakeLlmEngineHost();
    tempDir = Directory.systemTemp.createTempSync('minute-summary-test');
    modelPath = '${tempDir.path}/model.litertlm';
    File(modelPath).writeAsBytesSync(List<int>.filled(16, 0));
  });

  tearDown(() async {
    await db.close();
    tempDir.deleteSync(recursive: true);
  });

  Future<Recording> newRecording({String? importedFrom}) => repo.startRecording(
    uuid: 'r1',
    title: '2026-07-21 14:05',
    importedFrom: importedFrom,
    startedAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
    asrModelId: 'sensevoice-small-int8-2025-09-09',
    effectiveSampleRate: 16000,
  );

  Future<SummaryService> buildService({
    ResidencyTier tier = ResidencyTier.coResident,
    SummaryShape? preferred,
    FakeOnlineSetup? online,
    void Function(AppFailure? refusal)? onOnlineOutcome,
    bool hasModel = true,
  }) async {
    final scheduler = InferenceScheduler(
      memoryProbe: probe,
      tierOverride: tier,
    );
    await scheduler.start();
    addTearDown(scheduler.dispose);

    final service = SummaryService(
      repository: repo,
      runtime: LocalLlmRuntime(loader: (_) async => host),
      scheduler: scheduler,
      modelConfig: hasModel ? fakeLlmConfig(modelPath: modelPath) : null,
      findOnlineWriter:
          online?.find ?? ({required asked}) async => null,
      onOnlineOutcome: onOnlineOutcome,
      preferredShape: () async => preferred,
    );
    addTearDown(service.dispose);
    return service;
  }

  const wellFormed = '''
TITLE
Closing the audit

SUMMARY
The audit closes on the 23rd. Devrim is confirming with the vendor.

TODO
Devrim — confirm audit close date (Thu)
Maya — brief the team''';

  test('stores the summary and to-dos as two notes', () async {
    host.sessionReplies = [ScriptedReply.whole(wellFormed)];
    final service = await buildService();
    final rec = await newRecording();
    await repo.appendSegments(rec.id, [
      const NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 2),
        text: 'THE AUDIT CLOSES ON THE TWENTY THIRD',
      ),
    ]);

    final result = await service.summarize(rec.id);

    expect(result.isOk, isTrue);
    final notes = await repo.notesOf(rec.id);
    expect(notes, hasLength(2));

    final summary = notes.firstWhere((n) => n.kind == NoteKind.summary);
    expect(summary.body, startsWith('The audit closes on the 23rd.'));
    expect(summary.generatedBy, 'test-llm');
    expect(summary.isGenerated, isTrue);

    final actions = notes.firstWhere((n) => n.kind == NoteKind.actionItems);
    expect(actions.lines, hasLength(2));
  });

  test('summarizes the cleaned text where cleanup reached it', () async {
    host.sessionReplies = [ScriptedReply.whole(wellFormed)];
    final service = await buildService();
    final rec = await newRecording();
    await repo.appendSegments(rec.id, [
      const NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 2),
        text: 'UM SO THE AUDIT CLOSES',
      ),
      const NewSegment(
        idx: 1,
        start: Duration(seconds: 2),
        end: Duration(seconds: 4),
        text: 'AND MAYA WILL BRIEF THE TEAM',
      ),
    ]);
    await repo.setCleanedText(rec.id, 0, 'The audit closes.');

    await service.summarize(rec.id);

    final sent = host.sessions.single.inputs.join();
    // Cleaned where available, raw where not — cheaper in tokens and a better
    // summary from the same model.
    expect(sent, contains('The audit closes.'));
    expect(sent, contains('AND MAYA WILL BRIEF THE TEAM'));
    expect(sent, isNot(contains('UM SO')));
  });

  test('marks a gap rather than closing it silently', () async {
    // A transcript that joins two sides of a two-minute hole reads as
    // continuous, and the model will happily invent the bridge.
    host.sessionReplies = [ScriptedReply.whole(wellFormed)];
    final service = await buildService();
    final rec = await newRecording();
    await repo.appendSegments(rec.id, [
      const NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 2),
        text: 'BEFORE THE CALL',
      ),
      const NewSegment(
        idx: 1,
        start: Duration(seconds: 2),
        end: Duration(seconds: 124),
        text: '',
        isGap: true,
      ),
      const NewSegment(
        idx: 2,
        start: Duration(seconds: 124),
        end: Duration(seconds: 126),
        text: 'AFTER THE CALL',
      ),
    ]);

    await service.summarize(rec.id);

    expect(
      host.sessions.single.inputs.join(),
      contains('[recording interrupted]'),
    );
  });

  test('refuses when there is no transcript yet', () async {
    final service = await buildService();
    final rec = await newRecording();

    final result = await service.summarize(rec.id);

    expect(result.failureOrNull?.message, contains('no transcript'));
    expect(host.sessions, isEmpty);
  });

  test('is not offered on a device with no local LLM', () async {
    final service = await buildService(tier: ResidencyTier.none);
    final rec = await newRecording();

    final result = await service.summarize(rec.id);

    expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
    expect(service.isEnabled, isFalse);
  });

  test('an unusable reply is reported and writes no note', () async {
    host.sessionReplies = [ScriptedReply.whole('...')];
    final service = await buildService();
    final rec = await newRecording();
    await repo.appendSegments(rec.id, [
      const NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 2),
        text: 'SOMETHING',
      ),
    ]);

    final result = await service.summarize(rec.id);

    expect(result.isOk, isFalse);
    expect(await repo.notesOf(rec.id), isEmpty);
  });

  test('a model that ignores the format still yields a summary', () async {
    // Small models do. A summary with its lists stuck on the end still beats
    // no summary.
    host.sessionReplies = [
      ScriptedReply.whole('We agreed to ship on Thursday.'),
    ];
    final service = await buildService();
    final rec = await newRecording();
    await repo.appendSegments(rec.id, [
      const NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 2),
        text: 'SHIP THURSDAY',
      ),
    ]);

    await service.summarize(rec.id);

    final notes = await repo.notesOf(rec.id);
    expect(notes, hasLength(1));
    expect(notes.single.kind, NoteKind.summary);
  });

  test('reports each step it reaches, then a terminal state', () async {
    host.sessionReplies = [ScriptedReply.whole(wellFormed)];
    final service = await buildService();
    final rec = await newRecording();
    await repo.appendSegments(rec.id, [
      const NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 2),
        text: 'SOMETHING',
      ),
    ]);

    final seen = <SummaryStatus>[];
    final sub = service.states.listen((s) => seen.add(s.status));

    await service.summarize(rec.id);
    // Broadcast delivery is a microtask behind the emit.
    await pumpEventQueue();
    await sub.cancel();

    // Waiting first, because the job has not reached the LLM queue; loading
    // only once it has and the model is not resident; running only once there
    // is a session to generate with. Claiming `running` from the first line
    // is what had the screen say WRITING while a summary sat in the queue.
    expect(seen, [
      SummaryStatus.waiting,
      SummaryStatus.loading,
      SummaryStatus.running,
      SummaryStatus.done,
    ]);
    expect(service.isRunningFor(rec.id), isFalse);
  });

  test('re-running replaces the previous summary', () async {
    host.sessionReplies = [
      ScriptedReply.whole('SUMMARY\nFirst pass.'),
      ScriptedReply.whole('SUMMARY\nSecond pass.'),
    ];
    final service = await buildService();
    final rec = await newRecording();
    await repo.appendSegments(rec.id, [
      const NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 2),
        text: 'SOMETHING',
      ),
    ]);

    await service.summarize(rec.id);
    await service.summarize(rec.id);

    final notes = await repo.notesOf(rec.id);
    expect(notes, hasLength(1));
    expect(notes.single.body, 'Second pass.');
  });

  group('shapes', () {
    const asMeeting = '''
TITLE
Audit readiness

SUMMARY
The audit closes on the 23rd.

DECIDED
Close the audit on the 23rd

TODO
Maya — brief the team''';

    const asTalk = '''
TITLE
How audits close

SUMMARY
Audits close when the evidence is in.

POINTS
Evidence first
Then the vendor''';

    /// Two voices in ten seconds, which Automatic calls general.
    Future<Recording> conversation({String? importedFrom}) async {
      final rec = await newRecording(importedFrom: importedFrom);
      await repo.appendSegments(rec.id, [
        for (var i = 0; i < 2; i++)
          NewSegment(
            idx: i,
            start: Duration(seconds: i * 5),
            end: Duration(seconds: i * 5 + 4),
            text: 'THE AUDIT CLOSES ON THE TWENTY THIRD',
          ),
      ]);
      return rec;
    }

    Future<void> voices(Recording rec, List<int> perSegment) async {
      final ids = <int, int>{};
      for (final (idx, voice) in perSegment.indexed) {
        final speaker = ids[voice] ??= await repo.enrollSpeaker(
          name: 'Voice $voice',
          embedding: Float32List.fromList([voice.toDouble(), 1]),
          embeddingModelId: 'campplus-zh-en',
        );
        await repo.attributeSegment(
          recordingId: rec.id,
          idx: idx,
          speakerId: speaker,
        );
      }
    }

    Future<void> lasting(Recording rec, Duration duration) =>
        repo.finishRecording(
          recordingId: rec.id,
          endedAt: rec.startedAt.add(duration),
          duration: duration,
        );

    Future<Map<NoteKind, Note>> stored(int id) async => {
      for (final note in await repo.notesOf(id)) note.kind: note,
    };

    test('writes each part under its own kind and title', () async {
      host.sessionReplies = [ScriptedReply.whole(asMeeting)];
      final service = await buildService();
      final rec = await conversation();
      await repo.setSummaryShape(rec.id, SummaryShape.meeting);

      await service.summarize(rec.id);

      final notes = await stored(rec.id);
      expect(notes.keys, [
        NoteKind.summary,
        NoteKind.keyPoints,
        NoteKind.actionItems,
      ]);
      expect(notes[NoteKind.keyPoints]?.title, 'Decided');
      expect(notes[NoteKind.keyPoints]?.lines, ['Close the audit on the 23rd']);
      expect(notes[NoteKind.keyPoints]?.generatedBy, 'test-llm');
      expect(notes[NoteKind.actionItems]?.title, 'To do');
      expect(notes[NoteKind.actionItems]?.lines, ['Maya — brief the team']);
      expect(host.sessions.single.system, SummaryShape.meeting.prompt);
    });

    test('a rewrite leaves nothing of the summary it replaced', () async {
      // A rewrite that produced no to-dos used to leave the old ones standing
      // under the new summary.
      host.sessionReplies = [
        ScriptedReply.whole(asMeeting),
        ScriptedReply.whole('SUMMARY\nNothing came of it.\n\nTODO\nNone'),
      ];
      final service = await buildService();
      final rec = await conversation();

      await service.summarize(rec.id, as: SummaryShape.meeting);
      expect(await stored(rec.id), hasLength(3));
      await service.summarize(rec.id);

      final notes = await stored(rec.id);
      expect(notes.keys, [NoteKind.summary]);
      expect(notes[NoteKind.summary]?.body, 'Nothing came of it.');
    });

    test('a rewrite does not touch what a person wrote', () async {
      host.sessionReplies = [ScriptedReply.whole(asTalk)];
      final service = await buildService();
      final rec = await conversation();
      await repo.upsertNote(
        recordingId: rec.id,
        kind: NoteKind.userNote,
        title: 'Mine',
        body: 'Ask about the vendor.',
      );

      await service.summarize(rec.id, as: SummaryShape.talk);

      expect((await stored(rec.id))[NoteKind.userNote]?.title, 'Mine');
    });

    test('nobody watching sees half of a rewrite', () async {
      host.sessionReplies = [
        ScriptedReply.whole(asMeeting),
        ScriptedReply.whole(asTalk),
      ];
      final service = await buildService();
      final rec = await conversation();
      final seen = <String>[];
      final sub = repo
          .watchNotes(rec.id)
          .listen(
            (notes) => seen.add([for (final n in notes) n.kind.name].join('+')),
          );
      addTearDown(sub.cancel);

      await service.summarize(rec.id, as: SummaryShape.meeting);
      await pumpEventQueue();
      await service.summarize(rec.id, as: SummaryShape.talk);
      await pumpEventQueue();

      expect(seen.where((kinds) => kinds.isNotEmpty).toSet(), {
        'summary+keyPoints+actionItems',
        'summary+keyPoints',
      });
    });

    test('a chosen shape is stored with the summary, and kept', () async {
      host.sessionReplies = [
        ScriptedReply.whole(asTalk),
        ScriptedReply.whole(asTalk),
      ];
      final service = await buildService(preferred: SummaryShape.interview);
      final rec = await conversation();

      await service.summarize(rec.id, as: SummaryShape.talk);
      expect((await repo.byId(rec.id))?.summaryShape, SummaryShape.talk);
      await service.summarize(rec.id);

      expect(host.sessions.last.system, SummaryShape.talk.prompt);
    });

    test('a rewrite that fails leaves the summary under its old name', () async {
      host.sessionReplies = [
        ScriptedReply.whole(asMeeting),
        ScriptedReply.whole('...'),
        // Headings with nothing under them is nothing either.
        ScriptedReply.whole('TITLE\n\nSUMMARY\n\nPOINTS\n'),
      ];
      final service = await buildService();
      final rec = await conversation();
      await service.summarize(rec.id, as: SummaryShape.meeting);

      for (var i = 0; i < 2; i++) {
        final result = await service.summarize(rec.id, as: SummaryShape.talk);
        expect(result.isOk, isFalse);
        expect((await repo.byId(rec.id))?.summaryShape, SummaryShape.meeting);
        expect(await stored(rec.id), hasLength(3));
      }
    });

    test('with none chosen, the default in Settings is used', () async {
      host.sessionReplies = [ScriptedReply.whole(asMeeting)];
      final service = await buildService(preferred: SummaryShape.interview);
      final rec = await conversation();

      await service.summarize(rec.id);

      expect(host.sessions.single.system, SummaryShape.interview.prompt);
      expect((await repo.byId(rec.id))?.summaryShape, SummaryShape.interview);
    });

    test('Automatic counts the voices and the minutes', () async {
      host.sessionReplies = List.filled(3, ScriptedReply.whole(asTalk));
      final service = await buildService();

      // Nobody attributed, for a moment.
      final note = await conversation();
      await lasting(note, const Duration(minutes: 1));
      await service.summarize(note.id);
      expect((await repo.byId(note.id))?.summaryShape, SummaryShape.voiceNote);

      Future<SummaryShape?> shapeOf(String uuid, List<int> heard) async {
        final rec = await repo.startRecording(
          uuid: uuid,
          title: uuid,
          startedAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
          asrModelId: 'sensevoice-small-int8-2025-09-09',
          effectiveSampleRate: 16000,
        );
        await repo.appendSegments(rec.id, [
          for (var i = 0; i < 2; i++)
            NewSegment(
              idx: i,
              start: Duration(minutes: i * 10),
              end: Duration(minutes: i * 10 + 1),
              text: 'ROADS',
            ),
        ]);
        await voices(rec, heard);
        await lasting(rec, const Duration(minutes: 20));
        await service.summarize(rec.id);
        return (await repo.byId(rec.id))?.summaryShape;
      }

      expect(await shapeOf('one voice', [1, 1]), SummaryShape.talk);
      expect(await shapeOf('two voices', [1, 2]), SummaryShape.general);
    });

    group('the title', () {
      test('replaces the timestamp once, and a rewrite keeps it', () async {
        // Saved citations are paths built from the title, so it holds still.
        host.sessionReplies = [
          ScriptedReply.whole(asMeeting),
          ScriptedReply.whole(asTalk),
        ];
        final service = await buildService();
        final rec = await conversation();

        await service.summarize(rec.id);
        expect((await repo.byId(rec.id))?.title, 'Audit readiness');
        await service.summarize(rec.id, as: SummaryShape.talk);
        final after = await repo.byId(rec.id);
        expect(after?.summaryShape, SummaryShape.talk);
        expect(after?.title, 'Audit readiness');
      });

      test('a summary with no title worth using leaves it to the next',
          () async {
        host.sessionReplies = [
          ScriptedReply.whole('TITLE\nMeeting\n\nSUMMARY\nWe met.'),
          ScriptedReply.whole(asMeeting),
        ];
        final service = await buildService();
        final rec = await conversation();

        await service.summarize(rec.id);
        await service.summarize(rec.id);

        expect((await repo.byId(rec.id))?.title, 'Audit readiness');
      });

      test('never replaces one a person gave', () async {
        host.sessionReplies = [ScriptedReply.whole(asMeeting)];
        final service = await buildService();
        final rec = await conversation();
        await repo.rename(rec.id, 'Vendor audit');

        await service.summarize(rec.id);

        expect((await repo.byId(rec.id))?.title, 'Vendor audit');
      });

      test('a rename while the summary is being written wins', () async {
        host.sessionReplies = [ScriptedReply.whole(asMeeting)];
        final service = await buildService();
        final rec = await conversation();
        final sub = service.states
            .where((state) => state.status == SummaryStatus.running)
            .listen((_) => unawaited(repo.rename(rec.id, 'Vendor audit')));
        addTearDown(sub.cancel);

        await service.summarize(rec.id);

        expect((await repo.byId(rec.id))?.title, 'Vendor audit');
      });

      test("never replaces an import's file name", () async {
        host.sessionReplies = [ScriptedReply.whole(asMeeting)];
        final service = await buildService();
        final rec = await conversation(importedFrom: 'audit.m4a');

        await service.summarize(rec.id);

        expect((await repo.byId(rec.id))?.title, '2026-07-21 14:05');
      });

      test('stays the timestamp when the model gives none worth using',
          () async {
        host.sessionReplies = [
          ScriptedReply.whole('TITLE\nMeeting\n\nSUMMARY\nWe met.'),
        ];
        final service = await buildService();
        final rec = await conversation();

        await service.summarize(rec.id);

        expect((await repo.byId(rec.id))?.title, '2026-07-21 14:05');
      });
    });
  });

  group('the durable queue', () {
    Future<Recording> owedRecording() async {
      final rec = await newRecording();
      await repo.appendSegments(rec.id, [
        const NewSegment(
          idx: 0,
          start: Duration.zero,
          end: Duration(seconds: 2),
          text: 'THE AUDIT CLOSES ON THE TWENTY THIRD',
        ),
      ]);
      await repo.setState(rec.id, RecordingLifecycle.ready);
      await repo.markSummaryPending(rec.id);
      return rec;
    }

    test('a written summary is no longer owed', () async {
      host.sessionReplies = [ScriptedReply.whole(wellFormed)];
      final service = await buildService();
      final rec = await owedRecording();

      await service.summarize(rec.id);

      expect(await repo.pendingSummaries(), isEmpty);
    });

    test('a failed one stays owed, until the attempts run out', () async {
      host.sessionReplies = [
        for (var i = 0; i < SummaryService.maxAttempts; i++)
          ScriptedReply.whole('...'),
      ];
      final service = await buildService();
      final rec = await owedRecording();

      for (var i = 1; i < SummaryService.maxAttempts; i++) {
        await service.summarize(rec.id);
        expect(await repo.pendingSummaries(), [rec.id], reason: 'attempt $i');
      }
      await service.summarize(rec.id);

      // Given up on, so it is not retried on every launch forever. The detail
      // screen's *Write summary* still works on demand.
      expect(await repo.pendingSummaries(), isEmpty);
    });

    test('running out of memory is not an attempt', () async {
      // A busy phone says nothing about whether this recording can be
      // summarized. It stays owed for the next launch or return to the app.
      probe.availableBytes = 64 << 20;
      final service = await buildService();
      final rec = await owedRecording();

      for (var i = 0; i < SummaryService.maxAttempts + 1; i++) {
        await service.summarize(rec.id);
      }

      expect(await repo.pendingSummaries(), [rec.id]);
    });
  });

  group('a recording too long for one pass', () {
    test('is summarized from per-part notes, in one summary', () async {
      // ~16k characters against a 4096-token window.
      final parts = splitForSummary(
        List.filled(400, 'we went through the rollback order again').join('\n'),
        maxChars: partChars(4096),
      );
      host.sessionReplies = [
        for (var i = 0; i < parts.length; i++)
          ScriptedReply.whole('Amaranta — rewrite the runbook (part ${i + 1})'),
        ScriptedReply.whole(wellFormed),
      ];
      final service = await buildService();
      final rec = await newRecording();
      await repo.appendSegments(rec.id, [
        for (var i = 0; i < 400; i++)
          NewSegment(
            idx: i,
            start: Duration(seconds: i * 2),
            end: Duration(seconds: i * 2 + 2),
            text: 'we went through the rollback order again',
          ),
      ]);

      final result = await service.summarize(rec.id);

      expect(result.isOk, isTrue);
      expect(parts.length, greaterThan(1));
      // One session per part, then one for the summary.
      expect(host.sessions, hasLength(parts.length + 1));
      expect(
        host.sessions.last.system,
        contains('from notes taken on consecutive parts'),
      );
      // The parts are read the same way whatever the shape, and only the last
      // pass names the recording.
      for (final session in host.sessions.take(parts.length)) {
        expect(session.system, chunkNotesPrompt);
      }
      expect((await repo.byId(rec.id))?.title, 'Closing the audit');
      expect(host.sessions.last.inputs.join(), contains('Part 1:'));
      final notes = await repo.notesOf(rec.id);
      expect(
        notes.firstWhere((n) => n.kind == NoteKind.summary).body,
        startsWith('The audit closes on the 23rd.'),
      );
    });

    test('a part with nothing notable is left out of the notes', () async {
      final parts = splitForSummary(
        List.filled(400, 'small talk about the weather').join('\n'),
        maxChars: partChars(4096),
      );
      host.sessionReplies = [
        for (var i = 0; i < parts.length; i++)
          ScriptedReply.whole(i == 0 ? 'Decided to ship Friday' : 'Nothing notable'),
        ScriptedReply.whole(wellFormed),
      ];
      final service = await buildService();
      final rec = await newRecording();
      await repo.appendSegments(rec.id, [
        for (var i = 0; i < 400; i++)
          NewSegment(
            idx: i,
            start: Duration(seconds: i * 2),
            end: Duration(seconds: i * 2 + 2),
            text: 'small talk about the weather',
          ),
      ]);

      await service.summarize(rec.id);

      final last = host.sessions.last.inputs.join();
      expect(last, contains('Decided to ship Friday'));
      expect(last, isNot(contains('Nothing notable')));
    });
  });

  group('a transcript denser than three characters a token', () {
    // Japanese and Chinese spend about a token on every character, so a part
    // sized in characters can be refused. The session counts the real tokens.
    Future<Recording> longRecording() async {
      final rec = await newRecording();
      await repo.appendSegments(rec.id, [
        for (var i = 0; i < 100; i++)
          NewSegment(
            idx: i,
            start: Duration(seconds: i * 2),
            end: Duration(seconds: i * 2 + 2),
            text: 'we went through the rollback order again',
          ),
      ]);
      return rec;
    }

    test('is written again in smaller parts', () async {
      host.sessionReplies = List.filled(20, ScriptedReply.whole(wellFormed));
      host.maxInputChars = 3000;
      final service = await buildService();
      final rec = await longRecording();

      final result = await service.summarize(rec.id);

      expect(result.isOk, isTrue);
      expect(await repo.notesOf(rec.id), isNotEmpty);
      expect(host.sessions.every((s) => s.disposed), isTrue);
    });

    test('gives up with the reason when nothing fits', () async {
      host.maxInputChars = 1;
      final service = await buildService();
      final rec = await longRecording();

      final result = await service.summarize(rec.id);

      expect(result.failureOrNull, isA<LlmInputTooLong>());
      expect(host.sessions.every((s) => s.disposed), isTrue);
    });
  });

  group('naming older recordings', () {
    /// One recorded at [day], as it was before summaries brought a title.
    Future<int> summarized(
      int day, {
      String? body,
      String? generatedBy = 'old-llm',
      String? importedFrom,
    }) async {
      final at = DateTime(2026, 7, day, 14, 5);
      final recording = await repo.startRecording(
        uuid: 'day-$day',
        title: importedFrom ?? timestampTitle(at),
        importedFrom: importedFrom,
        startedAt: at,
        asrModelId: 'sensevoice-small-int8-2025-09-09',
        effectiveSampleRate: 16000,
      );
      await repo.finishRecording(
        recordingId: recording.id,
        endedAt: at.add(const Duration(minutes: 2)),
        duration: const Duration(minutes: 2),
      );
      await repo.setState(recording.id, RecordingLifecycle.ready);
      await repo.upsertNote(
        recordingId: recording.id,
        kind: NoteKind.summary,
        title: 'Summary',
        body: body ?? 'What was said on day $day.',
        generatedBy: generatedBy,
      );
      return recording.id;
    }

    Future<String?> titleOf(int id) async => (await repo.byId(id))?.title;
    List<String> read() => [for (final s in host.sessions) ...s.inputs];
    bool always() => true;

    test('names the newest three, each from its own summary, in one session',
        () async {
      final ids = [for (var day = 1; day <= 4; day++) await summarized(day)];
      host.sessionReplies = [
        ScriptedReply.whole('Title: The glazier\n'),
        ScriptedReply.whole('"Order of the tiles."'),
        ScriptedReply.whole('Harbour photographs'),
      ];
      final service = await buildService();

      await service.nameOwed(mayStart: always);

      expect(read(), [
        for (final day in [4, 3, 2]) 'What was said on day $day.',
      ]);
      expect([for (final id in ids) await titleOf(id)], [
        '2026-07-01 14:05',
        'Harbour photographs',
        'Order of the tiles',
        'The glazier',
      ]);
      expect((await repo.byId(ids.last))?.titleIsAuto, isFalse);

      final session = host.sessions.single;
      expect(session.system, namingPrompt);
      expect(session.turns.map((t) => t.maxTokens).toSet(), {
        SummaryService.titleTokens,
      });
      expect(session.resets, 3, reason: 'none may borrow from the last');
      expect(session.disposed, isTrue);

      // The fourth is still owed, and is next.
      await service.nameOwed(mayStart: always);
      expect(read().last, 'What was said on day 1.');
      expect(read(), hasLength(4));
    });

    test('leaves alone what has a name, or nothing to be named from', () async {
      final renamed = await summarized(1);
      await repo.rename(renamed, 'Mine');
      await summarized(2, importedFrom: 'harbour.m4a');
      await summarized(3, generatedBy: null);
      final deleted = await summarized(4);
      await repo.softDelete(deleted);
      final pending = await summarized(5);
      await repo.markSummaryPending(pending);
      final service = await buildService();

      await service.nameOwed(mayStart: always);

      expect(host.sessions, isEmpty);
      expect(await titleOf(renamed), 'Mine');
    });

    test('a rename while the model is writing wins', () async {
      final id = await summarized(1);
      host.sessionReplies = [ScriptedReply.whole('The glazier')];
      final service = await buildService();
      // Read before the load, which is after the recording was chosen.
      probe.onRead = () => unawaited(repo.rename(id, 'Mine'));

      await service.nameOwed(mayStart: always);

      expect(read(), hasLength(1));
      expect(await titleOf(id), 'Mine');
    });

    test('one the model finds no name for is asked about once', () async {
      final id = await summarized(1);
      host.sessionReplies = [
        ScriptedReply.whole('Recording'),
        ScriptedReply.whole('The glazier'),
      ];
      final service = await buildService();

      await service.nameOwed(mayStart: always);
      await service.nameOwed(mayStart: always);

      expect(read(), hasLength(1));
      expect(await titleOf(id), '2026-07-01 14:05');
      expect((await repo.byId(id))?.titleIsAuto, isTrue, reason: 'still owed');

      // Until the app is started again.
      final next = await buildService();
      await next.nameOwed(mayStart: always);
      expect(await titleOf(id), 'The glazier');
    });

    test('one that fails is left owed, and the others are named', () async {
      final older = await summarized(1);
      final newer = await summarized(2);
      host
        ..generateError = StateError('native crash')
        ..sessionReplies = [ScriptedReply.whole('The glazier')];
      final service = await buildService();

      await service.nameOwed(mayStart: always);
      await service.nameOwed(mayStart: always);

      expect(await titleOf(newer), '2026-07-02 14:05');
      expect(await titleOf(older), 'The glazier');
      expect(read(), hasLength(2));
    });

    test('nothing starts when it may not', () async {
      await summarized(1);
      final service = await buildService();
      await service.nameOwed(mayStart: () => false);
      expect(host.sessions, isEmpty);
      expect(probe.reads, lessThanOrEqualTo(1), reason: 'only the scheduler');
    });

    test('nothing starts on a phone without room for a model', () async {
      await summarized(1);
      final service = await buildService(tier: ResidencyTier.none);
      await service.nameOwed(mayStart: always);
      expect(host.sessions, isEmpty);
    });

    test('nothing starts while something is transcribed, and it is asked again '
        'afterwards', () async {
      final id = await summarized(1);
      host.sessionReplies = [ScriptedReply.whole('The glazier')];
      final service = await buildService();
      final release = service.scheduler.claimRecogniser();

      await service.nameOwed(mayStart: always);
      expect(host.sessions, isEmpty);

      release();
      await service.nameOwed(mayStart: always);
      expect(await titleOf(id), 'The glazier');
    });

    test('Record stops it before the next one', () async {
      final older = await summarized(1);
      final newer = await summarized(2);
      host.sessionReplies = [
        ScriptedReply.whole('The glazier'),
        ScriptedReply.whole('Order of the tiles'),
      ];
      final service = await buildService();
      var asked = 0;

      await service.nameOwed(
        mayStart: () {
          // Pressed after the second was let through, before its turn.
          if (++asked == 2) service.scheduler.requestPreempt();
          return true;
        },
      );

      expect(await titleOf(newer), 'The glazier');
      expect(await titleOf(older), '2026-07-01 14:05');
      expect(host.sessions.single.disposed, isTrue);

      // Stopped, not refused: it is asked after the next recording.
      await service.nameOwed(mayStart: always);
      expect(await titleOf(older), 'Order of the tiles');
    });

    test('two that ask at once are one run', () async {
      await summarized(1);
      host.sessionReplies = [ScriptedReply.whole('The glazier')];
      final service = await buildService();
      await Future.wait([
        service.nameOwed(mayStart: always),
        service.nameOwed(mayStart: always),
      ]);
      expect(read(), hasLength(1));
    });
  });

  group('online', () {
    late FakeOnlineModel model;
    late FakeOnlineSetup setup;
    setUp(() {
      model = FakeOnlineModel(replies: [wellFormed]);
      setup = FakeOnlineSetup(model);
    });

    /// A recording that owes its summary, with [lines] said in it.
    Future<int> owed([List<String> lines = const ['THE AUDIT CLOSES']]) async {
      final rec = await newRecording();
      await repo.appendSegments(rec.id, [
        for (final (index, line) in lines.indexed)
          NewSegment(
            idx: index,
            start: Duration(seconds: index),
            end: Duration(seconds: index + 1),
            text: line,
          ),
      ]);
      await repo.setState(rec.id, RecordingLifecycle.ready);
      await repo.markSummaryPending(rec.id);
      return rec.id;
    }

    Future<Note> summaryOf(int id) async => (await repo.notesOf(
      id,
    )).singleWhere((note) => note.kind == NoteKind.summary);

    Future<bool> isOwed(int id) async =>
        (await repo.pendingSummaries()).contains(id);

    test('off, nothing is sent and the phone writes it', () async {
      setup.isOn = false;
      host.sessionReplies = [ScriptedReply.whole(wellFormed)];
      final service = await buildService(online: setup);
      final id = await owed();

      expect((await service.summarize(id)).isOk, isTrue);
      expect(model.requests, isEmpty);
      expect((await summaryOf(id)).generatedBy, 'test-llm');
      expect((await summaryOf(id)).generatedOn, isNull);
    });

    test('on, the whole transcript is sent with the instructions the phone '
        'gets, and the phone loads nothing', () async {
      final service = await buildService(online: setup);
      final id = await owed(['THE AUDIT CLOSES', 'ON THE TWENTY THIRD']);

      expect((await service.summarize(id)).isOk, isTrue);

      final request = model.requests.single;
      expect(request.input, 'THE AUDIT CLOSES\nON THE TWENTY THIRD');
      // One voice, and Automatic calls that a note.
      expect(request.system, SummaryShape.voiceNote.prompt);
      expect(request.maxTokens, OnlineWriter.replyTokens);
      expect(host.sessions, isEmpty);
      expect(service.runtime.isLoaded, isFalse);

      // Read as the phone's reply is, title and lists included.
      final notes = await repo.notesOf(id);
      expect(notes, hasLength(2));
      expect(notes.every((n) => n.generatedBy == 'gpt-5.1'), isTrue);
      expect(notes.every((n) => n.generatedOn == 'OpenAI'), isTrue);
      expect((await repo.byId(id))?.title, 'Closing the audit');
      expect(await isOwed(id), isFalse);
    });

    test('it does not wait for the recogniser, as the phone must', () async {
      final service = await buildService(online: setup);
      final id = await owed();
      final release = service.scheduler.claimRecogniser();
      addTearDown(release);
      expect((await service.summarize(id)).isOk, isTrue);
    });

    test('what fails is written on the phone, and says so', () async {
      model.failure = const AppFailure(
        FailureKind.engineFailed,
        'OpenAI did not accept the API key.',
      );
      host.sessionReplies = [ScriptedReply.whole(wellFormed)];
      final service = await buildService(online: setup);
      final id = await owed();

      expect((await service.summarize(id)).isOk, isTrue);
      expect(model.requests, hasLength(1));
      final summary = await summaryOf(id);
      expect(summary.generatedBy, 'test-llm');
      expect(summary.generatedOn, isNull);
      expect(await isOwed(id), isFalse);
    });

    test('so is a reply nothing can be read from', () async {
      model.replies = ['...'];
      host.sessionReplies = [ScriptedReply.whole(wellFormed)];
      final service = await buildService(online: setup);
      final id = await owed();
      expect((await service.summarize(id)).isOk, isTrue);
      expect((await summaryOf(id)).generatedOn, isNull);
    });

    test('the phone failing sends nothing while it is off', () async {
      setup.isOn = false;
      host.sessionReplies = [ScriptedReply.whole('...')];
      final service = await buildService(online: setup);
      expect((await service.summarize(await owed())).isOk, isFalse);
      expect(model.requests, isEmpty);
    });

    test('one asked for on the phone sends nothing while it is on, and is no '
        'longer from online', () async {
      final service = await buildService(online: setup);
      final id = await owed();
      await service.summarize(id);
      expect((await summaryOf(id)).generatedOn, 'OpenAI');

      host.sessionReplies = [ScriptedReply.whole(wellFormed)];
      await service.summarize(id, place: SummaryPlace.phone);
      expect(model.requests, hasLength(1));
      expect((await summaryOf(id)).generatedOn, isNull);

      // Nor when the phone fails at it.
      host.sessionReplies = [ScriptedReply.whole('...')];
      final failed = await service.summarize(id, place: SummaryPlace.phone);
      expect(failed.isOk, isFalse);
      expect(model.requests, hasLength(1));
    });

    test('what the user has to put right is told when the phone steps in, and '
        'that it is over when one succeeds', () async {
      final told = <String?>[];
      final service = await buildService(
        online: setup,
        onOnlineOutcome: (refusal) => told.add(refusal?.message),
      );
      final id = await owed();
      host.sessionReplies = List.filled(3, ScriptedReply.whole(wellFormed));
      Future<void> summarize(AppFailure? failure) async {
        model.failure = failure;
        expect((await service.summarize(id)).isOk, isTrue);
      }

      await summarize(const AppFailure(FailureKind.needsSetup, 'Bad key.'));
      expect(told, ['Bad key.']);
      // What passes by itself neither says anything nor takes it back.
      await summarize(const AppFailure(FailureKind.serviceBusy, 'Busy.'));
      await summarize(
        const AppFailure(FailureKind.networkUnavailable, 'No network.'),
      );
      expect(told, ['Bad key.']);

      model.replies = [wellFormed];
      await summarize(null);
      expect(told, ['Bad key.', null]);
    });

    group('on a phone that cannot write one', () {
      for (final (name, tier, hasModel) in [
        ('4 GB', ResidencyTier.none, true),
        ('no model', ResidencyTier.coResident, false),
      ]) {
        test('$name: it is what makes one', () async {
          final service = await buildService(
            online: setup,
            tier: tier,
            hasModel: hasModel,
          );
          final id = await owed();
          expect((await service.summarize(id)).isOk, isTrue);
          expect((await summaryOf(id)).generatedOn, 'OpenAI');
          expect(host.sessions, isEmpty);
        });

        test('$name: no network leaves it owed, with the reason', () async {
          model.failure = const AppFailure(
            FailureKind.networkUnavailable,
            "api.openai.com did not answer. Check the phone's connection.",
          );
          final service = await buildService(
            online: setup,
            tier: tier,
            hasModel: hasModel,
          );
          final id = await owed();
          // However often: being offline is not an attempt.
          for (var i = 0; i <= SummaryService.maxAttempts; i++) {
            final result = await service.summarize(id);
            expect(
              result.failureOrNull?.message,
              contains('did not answer'),
            );
          }
          expect(await isOwed(id), isTrue);
          expect(await repo.notesOf(id), isEmpty);
        });
      }

      for (final kind in [
        FailureKind.needsSetup,
        FailureKind.serviceBusy,
        FailureKind.networkUnavailable,
      ]) {
        test('${kind.name} is not an attempt', () async {
          model.failure = AppFailure(kind, 'No.');
          final service = await buildService(online: setup, hasModel: false);
          final id = await owed();
          for (var i = 0; i <= SummaryService.maxAttempts; i++) {
            final result = await service.summarize(id);
            expect(result.failureOrNull?.message, 'No.');
          }
          expect(await isOwed(id), isTrue);
        });
      }

      test('a failure of the work is one, as a failure here is', () async {
        model.failure = const AppFailure(FailureKind.engineFailed, 'No.');
        final service = await buildService(
          online: setup,
          tier: ResidencyTier.none,
        );
        final id = await owed();
        await service.summarize(id);
        expect(await isOwed(id), isTrue);
        for (var i = 1; i < SummaryService.maxAttempts; i++) {
          await service.summarize(id);
        }
        expect(await isOwed(id), isFalse);
      });

      test('turned off, it stays owed and nothing is sent', () async {
        setup.isOn = false;
        final service = await buildService(online: setup, hasModel: false);
        final id = await owed();
        for (var i = 0; i <= SummaryService.maxAttempts; i++) {
          final result = await service.summarize(id);
          expect(result.failureOrNull?.kind, FailureKind.modelMissing);
        }
        expect(model.requests, isEmpty);
        expect(await isOwed(id), isTrue);
      });
    });

    group('asked for one recording', () {
      setUp(() => setup.isOn = false);

      test('it is sent whatever the setting says', () async {
        final service = await buildService(online: setup);
        final id = await owed();
        final asked = <SummaryPlace>{};
        final states = service.states.listen((s) => asked.add(s.place));
        addTearDown(states.cancel);

        expect((await service.summarize(id, place: SummaryPlace.online)).isOk, isTrue);
        await pumpEventQueue();
        expect(model.requests, hasLength(1));
        expect((await summaryOf(id)).generatedOn, 'OpenAI');
        expect(await isOwed(id), isFalse);
        expect(asked, {SummaryPlace.online});

        // Only that one.
        host.sessionReplies = [ScriptedReply.whole(wellFormed)];
        await service.summarize(id);
        expect(model.requests, hasLength(1));
      });

      test('a failure is said, and the phone does not step in', () async {
        host.sessionReplies = [ScriptedReply.whole(wellFormed)];
        final service = await buildService(online: setup);
        final id = await owed();
        await service.summarize(id);
        final before = await summaryOf(id);
        await repo.markSummaryPending(id);

        model.failure = const AppFailure(FailureKind.engineFailed, 'No.');
        for (var i = 0; i <= SummaryService.maxAttempts; i++) {
          final result = await service.summarize(id, place: SummaryPlace.online);
          expect(result.failureOrNull?.message, 'No.');
        }
        expect(host.sessions, hasLength(1));
        expect((await summaryOf(id)).updatedAt, before.updatedAt);
        // What is owed is the queue's affair.
        expect(await isOwed(id), isTrue);
      });

      test('and so is that nothing is set up any more', () async {
        setup.isComplete = false;
        final service = await buildService(online: setup);
        final result = await service.summarize(await owed(), place: SummaryPlace.online);
        expect(result.failureOrNull?.message, contains('not set up'));
        expect(host.sessions, isEmpty);
      });
    });

    group('a long transcript', () {
      // About two hours: 100,000 characters.
      final lines = List.filled(1000, 'x' * 99);

      test('is one request to a provider in the list', () async {
        final service = await buildService(online: setup, hasModel: false);
        await service.summarize(await owed(lines));
        expect(model.requests, hasLength(1));
      });

      test('goes to a server in the parts the phone would take', () async {
        setup.contextTokens = onlineContextTokens(OnlineProvider.ownServer);
        final parts = splitForSummary(
          lines.join('\n'),
          maxChars: partChars(4096),
        ).length;
        model.replies = [
          for (var i = 0; i < parts; i++) '- a note',
          wellFormed,
        ];
        final service = await buildService(online: setup, hasModel: false);
        final id = await owed(lines);
        expect((await service.summarize(id)).isOk, isTrue);
        expect(model.requests, hasLength(parts + 1));
        expect(model.requests.first.system, chunkNotesPrompt);
        expect(model.requests.last.system, SummaryShape.voiceNote.notesPrompt);
      });

      test('goes in smaller parts to a model that reads less', () async {
        model
          ..maxInputChars = 60000
          ..replies = ['- a note', '- a note', '- a note', wellFormed];
        final service = await buildService(online: setup, hasModel: false);
        final id = await owed(lines);
        expect((await service.summarize(id)).isOk, isTrue);
        expect((await summaryOf(id)).generatedOn, 'OpenAI');
      });

      test('stops where it is when it is turned off', () async {
        setup.contextTokens = 4096;
        model
          ..replies = List.filled(100, '- a note')
          ..onRequest = () => setup.isOn = false;
        final service = await buildService(online: setup, hasModel: false);
        final id = await owed(lines);
        final result = await service.summarize(id);
        expect(model.requests, hasLength(1));
        expect(result.failureOrNull?.kind, FailureKind.cancelled);
        expect(await isOwed(id), isTrue);
      });

      test('and when another provider is chosen', () async {
        setup.contextTokens = 4096;
        model
          ..replies = List.filled(100, '- a note')
          ..onRequest = () => setup.recipient = '192.168.1.20:1234';
        final service = await buildService(online: setup, hasModel: false);
        await service.summarize(await owed(lines));
        expect(model.requests, hasLength(1));
      });
    });

    test('older recordings are named on the phone or not at all', () async {
      final service = await buildService(online: setup, hasModel: false);
      final id = await owed();
      model.replies = ['The audit closes on the 23rd.'];
      await service.summarize(id);
      await service.nameOwed(mayStart: () => true);
      expect(model.requests, hasLength(1));
    });
  });

  group('splitForSummary', () {
    test('splits on line boundaries', () {
      final parts = splitForSummary('aaaa\nbbbb\ncccc', maxChars: 10);
      expect(parts, ['aaaa\nbbbb', 'cccc']);
    });

    test('cuts a single overlong line at a space', () {
      final parts = splitForSummary('one two three four', maxChars: 9);
      expect(parts.every((p) => p.length <= 9), isTrue);
      expect(parts.join(' '), 'one two three four');
    });

    test('a short transcript is one part', () {
      expect(splitForSummary('hello', maxChars: 100), ['hello']);
    });
  });

  test('the output budget is capped', () async {
    host.sessionReplies = [ScriptedReply.whole(wellFormed)];
    final service = await buildService();
    final rec = await newRecording();
    await repo.appendSegments(rec.id, [
      const NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 2),
        text: 'THE AUDIT CLOSES ON THE TWENTY THIRD',
      ),
    ]);

    await service.summarize(rec.id);

    expect(
      host.sessions.single.turns.single.maxTokens,
      SummaryService.summaryTokens,
    );
    expect(host.sessions.single.disposed, isTrue);
  });
}

