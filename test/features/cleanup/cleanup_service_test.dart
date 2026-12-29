/// Cleanup of a finished recording, segment by segment.
///
/// Two properties this file exists to protect:
///
/// 1. **Cleanup can never lose the record.** Whatever fails — the model won't
///    load, the device is too small, a segment comes back as `...` — the raw
///    transcript is still there and still what `displayText` returns.
/// 2. **Nothing runs while the microphone is open.** Segments queue, and the
///    model loads when the recording ends.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/cleanup/cleanup_prompt.dart';
import 'package:minute/features/cleanup/cleanup_service.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';

import '../../support/llm_fakes.dart';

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
    tempDir = Directory.systemTemp.createTempSync('minute-cleanup-test');
    modelPath = '${tempDir.path}/model.litertlm';
    File(modelPath).writeAsBytesSync(List<int>.filled(16, 0));
  });

  tearDown(() async {
    await db.close();
    tempDir.deleteSync(recursive: true);
  });

  Future<Recording> newRecording() => repo.startRecording(
    uuid: 'r1',
    title: 'Platform sync',
    startedAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
    asrModelId: 'sensevoice-small-int8-2025-09-09',
    effectiveSampleRate: 16000,
  );

  Future<CleanupService> buildService({
    required ResidencyTier tier,
    Object? loadError,
  }) async {
    final scheduler = InferenceScheduler(
      memoryProbe: probe,
      tierOverride: tier,
    );
    await scheduler.start();
    scheduler.markResident(
      ModelSlot.asr,
      const ModelMemoryEstimate.resident(500 << 20),
    );
    scheduler.registerUnloader(ModelSlot.asr, () async {});
    addTearDown(scheduler.dispose);

    final runtime = LocalLlmRuntime(
      loader: (config) async {
        if (loadError != null) throw loadError;
        return host;
      },
    );

    final service = CleanupService(
      repository: repo,
      runtime: runtime,
      scheduler: scheduler,
      modelConfig: fakeLlmConfig(modelPath: modelPath),
    );
    addTearDown(service.dispose);
    return service;
  }

  Future<void> appendSegment(int recordingId, int idx, String text) =>
      repo.appendSegments(recordingId, [
        NewSegment(
          idx: idx,
          start: Duration(seconds: idx * 2),
          end: Duration(seconds: idx * 2 + 2),
          text: text,
        ),
      ]);

  group('nothing runs while the microphone is open', () {
    // On every device, including one with the memory to hold both models: a
    // model generating for seconds takes cores from a recognizer that has to
    // keep up with a live microphone.
    for (final tier in [ResidencyTier.coResident, ResidencyTier.sequential]) {
      test('no model is loaded during a recording on the ${tier.name} tier',
          () async {
        host.sessionReplies = [ScriptedReply.whole('The audit closes.')];
        final service = await buildService(tier: tier);
        final rec = await newRecording();
        await appendSegment(rec.id, 0, 'UM SO THE AUDIT CLOSES');

        await service.beginRecording(rec.id);
        service.enqueue(rec.id, idx: 0, text: 'UM SO THE AUDIT CLOSES');
        await pumpEventQueue(times: 60);

        // No session means no model resident and no generation competing for
        // cores while audio is still arriving.
        expect(host.sessions, isEmpty);
        expect((await repo.segmentsOf(rec.id)).single.cleanedText, isNull);

        // And it all still happens the moment the recording ends.
        await service.finish(rec.id);
        expect(
          (await repo.segmentsOf(rec.id)).single.cleanedText,
          'The audit closes.',
        );
      });
    }

    test('the recording is still tracked so segments queue up', () async {
      final service = await buildService(tier: ResidencyTier.coResident);
      final rec = await newRecording();

      await service.beginRecording(rec.id);

      expect(service.isEnabled, isTrue);
      expect(service.isActiveFor(rec.id), isTrue);
    });
  });

  group('the instructions are sent once per recording', () {
    test('reuses one session across segments', () async {
      host.sessionReplies = [
        ScriptedReply.whole('First.'),
        ScriptedReply.whole('Second.'),
      ];
      final service = await buildService(tier: ResidencyTier.coResident);
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'ONE');
      await appendSegment(rec.id, 1, 'TWO');

      await service.beginRecording(rec.id);
      service.enqueue(rec.id, idx: 0, text: 'ONE');
      service.enqueue(rec.id, idx: 1, text: 'TWO');
      await service.finish(rec.id);

      // Two sessions would read the instructions again for every segment.
      expect(host.sessions, hasLength(1));
      expect(host.sessions.single.system, basePrompt);
      expect(host.sessions.single.inputs, ['ONE', 'TWO']);
      expect(host.sessions.single.disposed, isTrue);
    });

    test('carries the correction hints into the instructions', () async {
      await repo.upsertCorrection(wrong: 'dev rim', right: 'Devrim');
      host.sessionReplies = [ScriptedReply.whole('The Devrim thing.')];
      final service = await buildService(tier: ResidencyTier.coResident);
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'THE DEV RIM THING');

      await service.beginRecording(rec.id);
      service.enqueue(rec.id, idx: 0, text: 'THE DEV RIM THING');
      await service.finish(rec.id);

      expect(host.sessions.single.system, contains('dev rim -> Devrim'));
    });
  });

  group('sequential tier', () {
    test('queues during the recording and drains at finish', () async {
      host.sessionReplies = [
        ScriptedReply.whole('One.'),
        ScriptedReply.whole('Two.'),
      ];
      final service = await buildService(tier: ResidencyTier.sequential);
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'ONE');
      await appendSegment(rec.id, 1, 'TWO');

      await service.beginRecording(rec.id);
      service.enqueue(rec.id, idx: 0, text: 'ONE');
      service.enqueue(rec.id, idx: 1, text: 'TWO');
      await pumpEventQueue(times: 40);

      // Nothing yet: the recognizer still owns the memory.
      expect(host.sessions, isEmpty);
      var segments = await repo.segmentsOf(rec.id);
      expect(segments.every((s) => s.cleanedText == null), isTrue);

      await service.finish(rec.id);

      segments = await repo.segmentsOf(rec.id);
      expect(segments.map((s) => s.cleanedText), ['One.', 'Two.']);
    });

    test('still cleans segment by segment, not in one batch', () async {
      // Each segment is written as it finishes, so a run that stops halfway
      // keeps what it had. Two turns, not one with both segments in it.
      host.sessionReplies = [
        ScriptedReply.whole('One.'),
        ScriptedReply.whole('Two.'),
      ];
      final service = await buildService(tier: ResidencyTier.sequential);
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'ONE');
      await appendSegment(rec.id, 1, 'TWO');

      await service.beginRecording(rec.id);
      service.enqueue(rec.id, idx: 0, text: 'ONE');
      service.enqueue(rec.id, idx: 1, text: 'TWO');
      await service.finish(rec.id);

      expect(host.sessions.single.turns, [
        (input: 'ONE', maxTokens: 512),
        (input: 'TWO', maxTokens: 512),
      ]);
    });
  });

  group('no-LLM tier', () {
    test('says so once instead of failing per segment', () async {
      final service = await buildService(tier: ResidencyTier.none);
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'ONE');

      final result = await service.beginRecording(rec.id);

      expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
      expect(result.failureOrNull?.message, contains('Transcripts still work'));
      expect(service.isEnabled, isFalse);
    });

    test('leaves the transcript untouched', () async {
      final service = await buildService(tier: ResidencyTier.none);
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'UM SO THE AUDIT CLOSES');

      await service.beginRecording(rec.id);
      service.enqueue(rec.id, idx: 0, text: 'UM SO THE AUDIT CLOSES');
      await service.finish(rec.id);

      final segment = (await repo.segmentsOf(rec.id)).single;
      expect(segment.cleanedText, isNull);
      expect(segment.displayText, 'UM SO THE AUDIT CLOSES');
      expect(host.sessions, isEmpty);
    });
  });

  group('failure never loses the record', () {
    test('an unusable cleanup result leaves the raw transcript', () async {
      // The model returned an ellipsis: nothing to say. The segment keeps its
      // raw text rather than being blanked.
      host.sessionReplies = [ScriptedReply.whole('...')];
      final service = await buildService(tier: ResidencyTier.coResident);
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'UM SO THE AUDIT CLOSES');

      await service.beginRecording(rec.id);
      service.enqueue(rec.id, idx: 0, text: 'UM SO THE AUDIT CLOSES');
      await service.finish(rec.id);

      final segment = (await repo.segmentsOf(rec.id)).single;
      expect(segment.cleanedText, isNull);
      expect(segment.displayText, 'UM SO THE AUDIT CLOSES');
    });

    test('a model that will not load is reported, transcript intact', () async {
      // The model is loaded at `finish`, not at record-start, so this is where
      // the failure now appears — and it appears on the progress stream, which
      // is what the detail screen's cleanup-failed band reads.
      final service = await buildService(
        tier: ResidencyTier.coResident,
        loadError: StateError('no metal device'),
      );
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'ONE');

      final seen = <CleanupProgress>[];
      final sub = service.progress.listen(seen.add);

      expect((await service.beginRecording(rec.id)).isOk, isTrue,
          reason: 'a recording must never be blocked by the cleanup model');
      service.enqueue(rec.id, idx: 0, text: 'ONE');
      await service.finish(rec.id);
      await sub.cancel();

      expect(
        seen.map((p) => p.failure?.kind),
        contains(FailureKind.engineFailed),
      );
      expect((await repo.segmentsOf(rec.id)).single.displayText, 'ONE');
    });

    test('too little free memory refuses rather than being killed', () async {
      probe.availableBytes = 400 << 20;
      final service = await buildService(tier: ResidencyTier.coResident);
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'ONE');

      final seen = <CleanupProgress>[];
      final sub = service.progress.listen(seen.add);

      await service.beginRecording(rec.id);
      service.enqueue(rec.id, idx: 0, text: 'ONE');
      await service.finish(rec.id);
      await sub.cancel();

      expect(
        seen.map((p) => p.failure?.kind),
        contains(FailureKind.outOfMemory),
      );
      expect(host.sessions, isEmpty);
    });

    test('a mid-drain failure stops cleanly and reports it', () async {
      // Armed on the host so it lands on the very first generation, with no
      // dependence on when the drain happens to create its session.
      host.generateError = StateError('decode failed');
      final service = await buildService(tier: ResidencyTier.coResident);
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'ONE');
      await appendSegment(rec.id, 1, 'TWO');

      final seen = <CleanupProgress>[];
      final sub = service.progress.listen(seen.add);

      await service.beginRecording(rec.id);
      service.enqueue(rec.id, idx: 0, text: 'ONE');
      service.enqueue(rec.id, idx: 1, text: 'TWO');
      await service.finish(rec.id);
      await sub.cancel();

      expect(
        seen.map((p) => p.failure?.kind),
        contains(FailureKind.engineFailed),
      );
      // The drain stops rather than grinding through every remaining segment
      // against an engine that is not working.
      expect((await repo.segmentsOf(rec.id)).map((s) => s.cleanedText),
          everyElement(isNull));
      // And the record is whole.
      expect(
        (await repo.segmentsOf(rec.id)).map((s) => s.displayText),
        ['ONE', 'TWO'],
      );
    });
  });

  test('a line corrected before the model reaches it stays theirs', () async {
    host.sessionReplies = [ScriptedReply.whole('The audit closes.')];
    final service = await buildService(tier: ResidencyTier.coResident);
    final rec = await newRecording();
    await appendSegment(rec.id, 0, 'THE AUDIT CLOSES');
    await service.beginRecording(rec.id);
    service.enqueue(rec.id, idx: 0, text: 'THE AUDIT CLOSES');
    await repo.correctSegment(
      recordingId: rec.id,
      segmentId: (await repo.segmentsOf(rec.id)).single.id,
      text: 'The audit closed.',
    );

    await service.finish(rec.id);

    expect(
      (await repo.segmentsOf(rec.id)).single.displayText,
      'The audit closed.',
    );
  });

  test('a recording nobody keeps is not cleaned', () async {
    final service = await buildService(tier: ResidencyTier.coResident);
    final rec = await newRecording();
    await appendSegment(rec.id, 0, 'THE AUDIT CLOSES');
    await service.beginRecording(rec.id);
    service.enqueue(rec.id, idx: 0, text: 'THE AUDIT CLOSES');

    await service.abandon(rec.id);
    await service.finish(rec.id);

    expect(host.sessions, isEmpty);
    expect((await repo.segmentsOf(rec.id)).single.cleanedText, isNull);
  });

  group('recleanRecording', () {
    // The recovery path: after a failed cleanup, after changing the correction
    // hints, and for anything recorded before a model was downloaded.
    test('cleans a recording that is already finished', () async {
      host.sessionReplies = [
        ScriptedReply.whole('One.'),
        ScriptedReply.whole('Two.'),
      ];
      final service = await buildService(tier: ResidencyTier.coResident);
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'ONE');
      await appendSegment(rec.id, 1, 'TWO');

      // No beginRecording — this recording was made before the model existed.
      final result = await service.recleanRecording(rec.id);

      expect(result.isOk, isTrue);
      expect(
        (await repo.segmentsOf(rec.id)).map((s) => s.cleanedText),
        ['One.', 'Two.'],
      );
    });

    test('replaces text an earlier pass produced', () async {
      // A re-run is something the user asked for — usually because the hints
      // or the model changed — so it redoes the work rather than skipping it.
      host.sessionReplies = [ScriptedReply.whole('Second pass.')];
      final service = await buildService(tier: ResidencyTier.coResident);
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'ONE');
      await repo.setCleanedText(rec.id, 0, 'First pass.');

      await service.recleanRecording(rec.id);

      expect((await repo.segmentsOf(rec.id)).single.cleanedText, 'Second pass.');
    });

    test('leaves a line a person corrected, and does the rest', () async {
      host.sessionReplies = [
        ScriptedReply.whole('One, the model says.'),
        ScriptedReply.whole('Two.'),
      ];
      final service = await buildService(tier: ResidencyTier.coResident);
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'ONE');
      await appendSegment(rec.id, 1, 'TWO');
      await repo.correctSegment(
        recordingId: rec.id,
        segmentId: (await repo.segmentsOf(rec.id)).first.id,
        text: 'Won.',
      );

      await service.recleanRecording(rec.id);

      expect(
        (await repo.segmentsOf(rec.id)).map((s) => s.cleanedText),
        ['Won.', 'Two.'],
      );
    });

    test('skips gaps, which have no words in them', () async {
      host.sessionReplies = [ScriptedReply.whole('Before.')];
      final service = await buildService(tier: ResidencyTier.coResident);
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
      ]);

      await service.recleanRecording(rec.id);

      final segments = await repo.segmentsOf(rec.id);
      expect(segments[0].cleanedText, 'Before.');
      expect(segments[1].cleanedText, isNull);
    });

    test('reports a failure rather than silently doing nothing', () async {
      host.generateError = StateError('decode failed');
      final service = await buildService(tier: ResidencyTier.coResident);
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'ONE');

      final result = await service.recleanRecording(rec.id);

      expect(result.failureOrNull?.kind, FailureKind.engineFailed);
      expect((await repo.segmentsOf(rec.id)).single.displayText, 'ONE');
    });

    test('refuses on a device with no local LLM', () async {
      final service = await buildService(tier: ResidencyTier.none);
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'ONE');

      final result = await service.recleanRecording(rec.id);

      expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
    });

    test('says there is nothing to clean when the transcript is empty',
        () async {
      final service = await buildService(tier: ResidencyTier.coResident);
      final rec = await newRecording();

      final result = await service.recleanRecording(rec.id);

      expect(result.failureOrNull?.message, contains('no transcript'));
      expect(host.sessions, isEmpty);
    });
  });

  group('bookkeeping', () {
    test('records which model cleaned the recording', () async {
      host.sessionReplies = [ScriptedReply.whole('One.')];
      final service = await buildService(tier: ResidencyTier.coResident);
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'ONE');

      await service.beginRecording(rec.id);
      service.enqueue(rec.id, idx: 0, text: 'ONE');
      await service.finish(rec.id);

      final row = await db.select(db.recordings).getSingle();
      expect(row.llmModelId, 'test-llm');
    });

    test('does not claim a model when nothing was cleaned', () async {
      final service = await buildService(tier: ResidencyTier.coResident);
      final rec = await newRecording();

      await service.beginRecording(rec.id);
      await service.finish(rec.id);

      expect((await db.select(db.recordings).getSingle()).llmModelId, isNull);
    });

    test('reports progress as segments complete', () async {
      host.sessionReplies = [
        ScriptedReply.whole('One.'),
        ScriptedReply.whole('Two.'),
      ];
      final service = await buildService(tier: ResidencyTier.sequential);
      final rec = await newRecording();
      await appendSegment(rec.id, 0, 'ONE');
      await appendSegment(rec.id, 1, 'TWO');

      final seen = <String>[];
      final sub = service.progress.listen((p) => seen.add('${p.done}/${p.total}'));

      await service.beginRecording(rec.id);
      service.enqueue(rec.id, idx: 0, text: 'ONE');
      service.enqueue(rec.id, idx: 1, text: 'TWO');
      await service.finish(rec.id);
      await sub.cancel();

      expect(seen, containsAllInOrder(['0/1', '0/2', '1/2', '2/2']));
    });

    test('ignores segments addressed to a different recording', () async {
      final service = await buildService(tier: ResidencyTier.coResident);
      final rec = await newRecording();

      await service.beginRecording(rec.id);
      service.enqueue(rec.id + 999, idx: 0, text: 'STRAY');
      await service.finish(rec.id);

      expect(host.sessions.single.inputs, isNot(contains('STRAY')));
    });

    test('ignores whitespace-only segments', () async {
      final service = await buildService(tier: ResidencyTier.coResident);
      final rec = await newRecording();

      await service.beginRecording(rec.id);
      service.enqueue(rec.id, idx: 0, text: '   ');
      await service.finish(rec.id);

      expect(host.sessions.single.inputs, isNot(contains('   ')));
    });
  });
}
