/// The indexing job.
///
/// Harness copied from `summary_service_test.dart` — same fakes, same tier
/// override, same temp model file — because this service is deliberately the
/// same shape and any divergence should be visible here.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/index/extraction_prompt.dart';
import 'package:minute/features/index/index_repository.dart';
import 'package:minute/features/index/index_service.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';

import '../../support/llm_fakes.dart';
import '../../support/online_model.dart';

const int gb = 1 << 30;

void main() {
  late AppDatabase db;
  late RecordingRepository library;
  late IndexRepository index;
  late FakeMemoryProbe probe;
  late FakeLlmEngineHost host;
  late Directory tempDir;
  late String modelPath;

  setUp(() {
    db = AppDatabase.memory();
    library = DriftRecordingRepository(db);
    index = IndexRepository(db);
    probe = FakeMemoryProbe(totalBytes: 8 * gb, availableBytes: 6 * gb);
    host = FakeLlmEngineHost();
    tempDir = Directory.systemTemp.createTempSync('minute-index-test');
    modelPath = '${tempDir.path}/model.litertlm';
    File(modelPath).writeAsBytesSync(List<int>.filled(16, 0));
  });

  tearDown(() async {
    await db.close();
    tempDir.deleteSync(recursive: true);
  });

  Future<IndexService> buildService({
    ResidencyTier tier = ResidencyTier.coResident,
    bool Function()? mayRead,
    bool Function()? mayCatchUp,
    FakeOnlineSetup? online,
    bool hasModel = true,
  }) async {
    final scheduler = InferenceScheduler(
      memoryProbe: probe,
      tierOverride: tier,
    );
    await scheduler.start();
    addTearDown(scheduler.dispose);

    final service = IndexService(
      index: index,
      library: library,
      runtime: LocalLlmRuntime(loader: (_) async => host),
      scheduler: scheduler,
      modelConfig: hasModel ? fakeLlmConfig(modelPath: modelPath) : null,
      findOnlineWriter:
          online?.find ?? ({required asked}) async => null,
      mayRead: mayRead ?? () => true,
      mayCatchUp: mayCatchUp ?? () => true,
    );
    addTearDown(service.dispose);
    return service;
  }

  /// A finished recording with one utterance naming a person and a project.
  Future<Recording> readyRecording({
    String uuid = 'r1',
    String text = 'Maya owns the platform migration sign-off.',
  }) async {
    final recording = await library.startRecording(
      uuid: uuid,
      title: 'Platform sync',
      startedAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    await library.appendSegments(recording.id, [
      NewSegment(
        idx: 0,
        start: Duration.zero,
        end: const Duration(seconds: 3),
        text: text,
      ),
    ]);
    await library.setState(recording.id, RecordingLifecycle.ready);
    return recording;
  }

  const extraction =
      'person\tMaya\tOwns the sign-off.\n'
      'project\tplatform migration\tNeeds a sign-off.\n';

  const extractionJson =
      '[{"kind":"person","name":"Maya","fact":"Owns the sign-off."},'
      '{"kind":"project","name":"platform migration","fact":""}]';

  const prose = 'Maya owns the platform sign-off.\n---\n- Owns the sign-off.';

  test('reads a recording into entries, links and a watermark', () async {
    host.sessionReplies = [
      ScriptedReply.whole(extraction),
      ScriptedReply.whole(prose),
      ScriptedReply.whole(prose),
    ];
    final service = await buildService();
    final recording = await readyRecording();

    final result = await service.run();
    expect(result.isOk, isTrue);

    final entries = await index.existingEntries();
    expect(entries.map((e) => e.canonicalName), containsAll(['Maya']));

    // The recording is off the queue, and exactly once.
    expect(await index.unindexedRecordingIds(), isEmpty);
    final row = await (db.select(
      db.recordings,
    )..where((r) => r.id.equals(recording.id))).getSingle();
    expect(row.indexedAt, isNotNull);
  });

  test('holds the reading pass to the schema, and not the writing', () async {
    host.sessionReplies = [
      ScriptedReply.whole(extractionJson),
      ScriptedReply.whole(prose),
      ScriptedReply.whole(prose),
    ];
    final service = await buildService();
    await readyRecording();

    expect((await service.run()).isOk, isTrue);

    final [reading, writing] = host.sessions;
    expect(reading.jsonSchema, entitySchema);
    expect(reading.system, entityJsonInstructions);
    expect(writing.jsonSchema, isNull);
    expect(writing.system, entryWriteInstructions);
    expect(host.sessions.every((s) => s.disposed), isTrue);
    expect(
      (await index.existingEntries()).map((e) => e.canonicalName),
      containsAll(['Maya', 'platform migration']),
    );
  });

  test('indexes without a schema when the engine has none', () async {
    host
      ..supportsSchema = false
      ..sessionReplies = [
        ScriptedReply.whole(extraction),
        ScriptedReply.whole(prose),
        ScriptedReply.whole(prose),
      ];
    final service = await buildService();
    await readyRecording();

    expect((await service.run()).isOk, isTrue);

    expect(host.sessions.first.system, entityLineInstructions);
    expect(
      (await index.existingEntries()).map((e) => e.canonicalName),
      containsAll(['Maya', 'platform migration']),
    );
  });

  test('emits reading progress then writing progress, people first', () async {
    host.sessionReplies = [
      ScriptedReply.whole(extraction),
      ScriptedReply.whole(prose),
      ScriptedReply.whole(prose),
    ];
    final service = await buildService();
    await readyRecording();

    final seen = <IndexState>[];
    final subscription = service.states.listen(seen.add);
    await service.run();
    // The terminal `done` is added synchronously as `run` returns; a broadcast
    // controller delivers on the next microtask, so cancelling immediately
    // would drop it.
    await Future<void>.delayed(Duration.zero);
    await subscription.cancel();

    final phases = seen.map((s) => s.phase).toList();
    expect(phases, contains(IndexPhase.reading));
    expect(phases, contains(IndexPhase.writing));
    expect(phases.last, IndexPhase.done);

    // Reading finishes before any writing starts — that is what makes the
    // "4 of 11 people" count a real number rather than an estimate.
    final lastRead = phases.lastIndexOf(IndexPhase.reading);
    final firstWrite = phases.indexOf(IndexPhase.writing);
    expect(lastRead, lessThan(firstWrite));

    final firstUnit = seen
        .firstWhere((s) => s.phase == IndexPhase.writing)
        .unit;
    expect(firstUnit, WikiKind.person);
  });

  test('a hand-written entry keeps its body and its watermark', () async {
    // Links are observed facts; prose is authorship. The indexer may add the
    // former and must never touch the latter — and it must not advance the
    // watermark either, or a truthful staleness signal becomes a lie.
    host.sessionReplies = [
      ScriptedReply.whole(extraction),
      ScriptedReply.whole(prose),
    ];
    final service = await buildService();
    await readyRecording();

    final entryId = await index.createEntry(
      kind: WikiKind.person,
      canonicalName: 'Maya',
    );
    await index.saveByHand(
      entryId: entryId,
      canonicalName: 'Maya',
      summary: 'Mine.',
      body: 'I wrote this.',
    );

    await service.run();

    final detail = await index.detail(entryId);
    expect(detail!.entry.body, 'I wrote this.');
    expect(detail.entry.autoGenerated, isFalse);
    expect(detail.entry.sourceWatermark, isNull);
    // But the mentions did land.
    expect(detail.mentions, isNotEmpty);
  });

  test('a second run does nothing, because the queue is empty', () async {
    host.sessionReplies = [
      ScriptedReply.whole(extraction),
      ScriptedReply.whole(prose),
      ScriptedReply.whole(prose),
    ];
    final service = await buildService();
    await readyRecording();

    await service.run();
    final afterFirst = (await index.existingEntries()).length;

    await service.run();
    expect((await index.existingEntries()).length, afterFirst);
    expect(await db.select(db.wikiLinks).get(), hasLength(afterFirst));
  });

  Future<Set<int>> read() async => {
    for (final row in await db.select(db.recordings).get())
      if (row.indexedAt != null) row.id,
  };

  /// Long enough to be read in two passes.
  Future<Recording> longRecording({String uuid = 'r1'}) async {
    final long = List.filled(200, 'Maya owns the sign-off.').join(' ');
    final recording = await readyRecording(uuid: uuid, text: long);
    await library.appendSegments(recording.id, [
      NewSegment(
        idx: 1,
        start: const Duration(minutes: 5),
        end: const Duration(minutes: 10),
        text: long,
      ),
    ]);
    return recording;
  }

  group('reading after a recording', () {
    test('leaves entries that can be listed, searched and opened, and writes '
        'nothing about them', () async {
      host.sessionReplies = [ScriptedReply.whole(extraction)];
      final service = await buildService();
      final recording = await readyRecording();

      await service.readOwed(recording.id);

      final [maya] = await index.watchEntries({WikiKind.person}).first;
      expect(maya.canonicalName, 'Maya');
      final detail = await index.detail(maya.id);
      expect(detail?.hasProse, isFalse);
      expect(detail?.isStale, isFalse, reason: 'there is nothing to be stale');
      expect(detail?.recordingCount, 1);
      expect(detail?.mentions.single.recordingId, recording.id);
      expect(await db.searchWiki('maya', 5).get(), hasLength(1));
      expect(await db.searchWikiAliases('maya', 5).get(), hasLength(1));

      // One session, for reading.
      expect(host.sessions.single.jsonSchema, entitySchema);
      expect(host.sessions.single.disposed, isTrue);
      expect(await read(), {recording.id});
    });

    test('reads its own first, then two that are owed, newest first', () async {
      final service = await buildService();
      final ids = [
        for (var i = 0; i < 5; i++) (await readyRecording(uuid: 'r$i')).id,
      ];
      final order = <int>[];
      final subscription = db.select(db.recordings).watch().listen((rows) {
        for (final row in rows) {
          if (row.indexedAt != null && !order.contains(row.id)) {
            order.add(row.id);
          }
        }
      });

      // Not the newest: it was transcribed again.
      await service.readOwed(ids[1]);
      await pumpEventQueue();
      expect(await read(), {ids[1], ids[4], ids[3]});
      expect(order.first, ids[1]);

      await service.readOwed();
      await pumpEventQueue();
      expect(await read(), ids.toSet());
      await subscription.cancel();
    });

    test('one that owes nothing still takes two of the others', () async {
      final service = await buildService();
      final ids = [
        for (var i = 0; i < 4; i++) (await readyRecording(uuid: 'r$i')).id,
      ];
      await index.markIndexed(ids[3]);
      await service.readOwed(ids[3]);
      expect(await read(), {ids[3], ids[2], ids[1]});
    });

    test('a recording whose summary is still owed waits for it', () async {
      final service = await buildService();
      final recording = await readyRecording();
      await library.markSummaryPending(recording.id);
      await service.readOwed(recording.id);
      expect(await read(), isEmpty);

      await library.clearSummaryPending(recording.id);
      await service.readOwed();
      expect(await read(), {recording.id});
    });

    test('stops for Record with nothing stored, and the next one finishes '
        'it', () async {
      host.sessionReplies = [
        for (var i = 0; i < 6; i++) ScriptedReply.whole(extraction),
      ];
      final service = await buildService();
      final older = await readyRecording(uuid: 'older');
      final recording = await longRecording();
      // Pressed while the first excerpt is being read.
      probe.onRead = () {
        probe.onRead = null;
        service.scheduler.requestPreempt();
      };

      await service.readOwed(recording.id);
      expect(host.sessions.single.turns, hasLength(1));
      expect(host.sessions.single.disposed, isTrue);
      expect(await read(), isEmpty, reason: 'nor is another one started');
      expect(await index.existingEntries(), isEmpty);

      await service.readOwed();
      expect(await read(), {older.id, recording.id});
    });

    test('starts none while it may not', () async {
      var recordingNow = true;
      final service = await buildService(mayRead: () => !recordingNow);
      final recording = await readyRecording();
      await service.readOwed(recording.id);
      expect(host.sessions, isEmpty);
      expect(await read(), isEmpty);

      recordingNow = false;
      await service.readOwed(recording.id);
      expect(await read(), {recording.id});
    });

    test('gives way to a recogniser, and says nothing has failed', () async {
      final service = await buildService();
      final recording = await readyRecording();
      final seen = <IndexPhase>[];
      final subscription = service.states.listen((s) => seen.add(s.phase));
      final release = service.scheduler.claimRecogniser();

      await service.readOwed(recording.id);
      await pumpEventQueue();
      expect(host.sessions, isEmpty);
      expect(await read(), isEmpty);
      expect(seen, isNot(contains(IndexPhase.failed)));
      expect(seen.last, IndexPhase.idle);

      release();
      await service.readOwed(recording.id);
      expect(await read(), {recording.id});
      await subscription.cancel();
    });

    test('a reading that breaks leaves that one owed, and reads the '
        'others', () async {
      final service = await buildService();
      final older = await readyRecording(uuid: 'older');
      final recording = await readyRecording();
      host.generateError = StateError('decode failed');
      probe.onRead = () {
        if (host.sessions.isNotEmpty) host.generateError = null;
      };

      await service.readOwed(recording.id);
      expect(await read(), {older.id});
    });

    test('does nothing on a phone with no room for a model', () async {
      final service = await buildService(tier: ResidencyTier.none);
      final recording = await readyRecording();
      final seen = <IndexPhase>[];
      final subscription = service.states.listen((s) => seen.add(s.phase));
      await service.readOwed(recording.id);
      await pumpEventQueue();
      expect(seen, [IndexPhase.idle]);
      expect(host.sessions, isEmpty);
      await subscription.cancel();
    });

    test('read again, it is no longer mentioned where it no longer is', () async {
      host.sessionReplies = [
        ScriptedReply.whole(extraction),
        ScriptedReply.whole('person\tDevrim\tAsked for a date.'),
      ];
      final service = await buildService();
      final recording = await readyRecording(
        text: 'Maya owns the platform migration, says Devrim.',
      );
      await service.readOwed(recording.id);
      await (db.update(db.recordings)).write(
        const RecordingsCompanion(indexedAt: Value(null)),
      );

      await service.readOwed(recording.id);
      final people = await index.watchEntries({WikiKind.person}).first;
      expect(people.map((e) => e.canonicalName), ['Devrim']);
    });
  });

  group('an update that is stopped for a recording', () {
    test('says so, and keeps what it had read', () async {
      host.sessionReplies = [ScriptedReply.whole(extraction)];
      final service = await buildService();
      final first = await readyRecording(uuid: 'a');
      await readyRecording(uuid: 'b');
      final subscription = service.states.listen((state) {
        if (state.phase == IndexPhase.reading && state.done == 1) {
          service.scheduler.requestPreempt();
        }
      });

      final result = await service.run();
      await pumpEventQueue();
      expect(result.failureOrNull?.kind, FailureKind.cancelled);
      expect(await index.unindexedRecordingIds(), isNot(contains(first.id)));
      expect((await service.states.first).phase, IndexPhase.failed);
      await subscription.cancel();
    });

    test('a second tap joins the first', () async {
      final service = await buildService();
      await readyRecording();
      expect(identical(service.run(), service.run()), isTrue);
      await service.run();
      expect(host.sessions, hasLength(1));
    });
  });

  group('writing one entry', () {
    Future<int> mayaIn(Recording recording) async {
      final id = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya',
      );
      await index.replaceLinksFor(
        entryId: id,
        recordingId: recording.id,
        links: [
          PendingLink(
            recordingId: recording.id,
            occurredAt: 1764000000000,
            excerpt: 'Maya owns the sign-off.',
          ),
        ],
      );
      return id;
    }

    test('says each step, and leaves it current', () async {
      host.sessionReplies = [ScriptedReply.whole(prose)];
      final service = await buildService();
      final id = await mayaIn(await readyRecording());

      final steps = <EntryStep>[];
      final result = await service.regenerate(id, onStep: steps.add);
      expect(result.isOk, isTrue);
      expect(steps, [EntryStep.waiting, EntryStep.loading, EntryStep.writing]);

      final detail = await index.detail(id);
      expect(detail?.entry.summary, 'Maya owns the platform sign-off.');
      expect(detail?.newMentionCount, 0);
    });

    test('a model with nothing to say is a failure, and the old prose '
        'stays', () async {
      host.sessionReplies = [ScriptedReply.whole(prose)];
      final service = await buildService();
      final id = await mayaIn(await readyRecording());
      await service.regenerate(id);

      final result = await service.regenerate(id);
      expect(result.failureOrNull?.kind, FailureKind.engineFailed);
      expect((await index.detail(id))?.hasProse, isTrue);
    });

    test('does not start beside a recogniser', () async {
      final service = await buildService();
      final id = await mayaIn(await readyRecording());
      final release = service.scheduler.claimRecogniser();
      final result = await service.regenerate(id);
      expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
      expect(host.sessions, isEmpty);
      release();
    });
  });

  group('catching up', () {
    /// What was asked of the model, over every session.
    int excerpts() =>
        host.sessions.fold(0, (sum, session) => sum + session.turns.length);

    test('reads all that is owed, newest first, one at a time, and writes '
        'nothing', () async {
      final service = await buildService();
      final ids = [
        for (var i = 0; i < 5; i++) (await readyRecording(uuid: 'r$i')).id,
      ];
      final seen = <IndexState>[];
      final subscription = service.states.listen(seen.add);

      await service.catchUp();
      await pumpEventQueue();
      expect(await read(), ids.toSet());

      // One session for all of them, for reading, and let go of at the end.
      expect(host.sessions.single.jsonSchema, entitySchema);
      expect(host.sessions.single.disposed, isTrue);

      final counts = [
        for (final state in seen)
          if (state.isRunning && !state.loading) (state.done, state.total),
      ];
      expect(counts.toSet().toList(), [
        for (var i = 0; i < 5; i++) (i, 5),
      ]);
      expect(seen.where((s) => s.isRunning).every((s) => s.catchingUp), isTrue);
      expect(seen.any((s) => s.mustBeWaitedFor), isFalse);
      expect(seen.last.phase, IndexPhase.idle);
      await subscription.cancel();
    });

    test('starts with the newest', () async {
      var asked = 0;
      final service = await buildService(mayRead: () => asked++ == 0);
      await readyRecording(uuid: 'older');
      final newest = await readyRecording(uuid: 'newest');
      await service.catchUp();
      expect(await read(), {newest.id});
    });

    test('says nothing and loads nothing when nothing is owed', () async {
      final service = await buildService();
      await index.markIndexed((await readyRecording()).id);
      final seen = <IndexPhase>[];
      final subscription = service.states.listen((s) => seen.add(s.phase));
      await service.catchUp();
      await pumpEventQueue();
      expect(seen, [IndexPhase.idle]);
      expect(service.runtime.isLoaded, isFalse);
      await subscription.cancel();
    });

    test('starts none while the phone is wanted by something else', () async {
      var free = false;
      final service = await buildService(mayCatchUp: () => free);
      final recording = await readyRecording();
      await service.catchUp();
      expect(host.sessions, isEmpty);
      expect(service.runtime.isLoaded, isFalse);

      free = true;
      await service.catchUp();
      expect(await read(), {recording.id});
    });

    test('stops at the next excerpt when something else wants the phone, and '
        'goes on when it is asked again', () async {
      var free = true;
      final service = await buildService(mayCatchUp: () => free);
      final older = await readyRecording(uuid: 'older');
      final recording = await longRecording();
      probe.onRead = () => free = false;

      await service.catchUp();
      expect(excerpts(), 1);
      expect(host.sessions.single.disposed, isTrue);
      expect(await read(), isEmpty, reason: 'nor is another one started');
      expect(await index.existingEntries(), isEmpty);

      probe.onRead = null;
      free = true;
      await service.catchUp();
      expect(await read(), {older.id, recording.id});
    });

    test('stops at the next excerpt for Record', () async {
      final service = await buildService();
      await readyRecording(uuid: 'older');
      await longRecording();
      probe.onRead = () {
        probe.onRead = null;
        service.scheduler.requestPreempt();
      };
      await service.catchUp();
      expect(excerpts(), 1);
      expect(await read(), isEmpty);
    });

    test('a refused load ends it, and the same one is read next time', () async {
      final service = await buildService(tier: ResidencyTier.sequential);
      final ids = [
        for (var i = 0; i < 3; i++) (await readyRecording(uuid: 'r$i')).id,
      ];
      final room = probe.availableBytes;
      probe.availableBytes = 0;
      final seen = <IndexPhase>[];
      final subscription = service.states.listen((s) => seen.add(s.phase));
      await service.catchUp();
      await pumpEventQueue();
      expect(host.sessions, isEmpty);
      expect(await read(), isEmpty);
      expect(seen, isNot(contains(IndexPhase.failed)));
      expect(seen.last, IndexPhase.idle);

      probe.availableBytes = room;
      await service.catchUp();
      expect(await read(), ids.toSet());
      await subscription.cancel();
    });

    test('one that cannot be read ends it, and does not hold back the older '
        'ones for good', () async {
      final service = await buildService();
      final ids = [
        for (var i = 0; i < 3; i++) (await readyRecording(uuid: 'r$i')).id,
      ];
      host.generateError = StateError('decode failed');
      await service.catchUp();
      expect(excerpts(), 1, reason: 'not tried again by itself');
      expect(await read(), isEmpty);

      host.generateError = null;
      await service.catchUp();
      expect(await read(), {ids[0], ids[1]});
      expect(await index.unindexedRecordingIds(), [ids[2]]);

      // Still there for whoever asks.
      expect((await service.run()).isOk, isTrue);
      expect(await read(), ids.toSet());
    });

    test('a failure that came with leaving the app is not held against the '
        'recording', () async {
      var free = true;
      final service = await buildService(mayCatchUp: () => free);
      final recording = await readyRecording();
      host.generateError = StateError('no graphics in the background');
      probe.onRead = () => free = false;
      await service.catchUp();
      expect(await read(), isEmpty);

      probe.onRead = null;
      host.generateError = null;
      free = true;
      await service.catchUp();
      expect(await read(), {recording.id});
    });

    test('makes way for Update at the next excerpt, which answers at '
        'once', () async {
      final service = await buildService();
      await readyRecording(uuid: 'older');
      await longRecording();
      final seen = <IndexState>[];
      final subscription = service.states.listen(seen.add);
      Future<Result<void>>? update;
      probe.onRead = () {
        probe.onRead = null;
        update = service.run();
      };

      await service.catchUp();
      expect((await update)?.isOk, isTrue);
      await pumpEventQueue();

      final asked = seen.indexWhere((s) => s.mustBeWaitedFor);
      expect(asked, isNot(-1));
      expect(
        seen.skip(asked).any((s) => s.catchingUp || s.phase == IndexPhase.idle),
        isFalse,
        reason: 'the update has the screen until it is done',
      );
      expect(seen.last.phase, IndexPhase.done);
      expect(await index.unindexedRecordingIds(), isEmpty);
      await subscription.cancel();
    });

    test('makes way for an entry somebody opened, and goes on after '
        'it', () async {
      var asked = 0;
      void Function()? onFirstExcerpt;
      final service = await buildService(
        // Once before the recording, then before each excerpt.
        mayCatchUp: () {
          if (++asked == 2) onFirstExcerpt?.call();
          return true;
        },
      );
      final before = await readyRecording(uuid: 'before');
      host.sessionReplies = [
        ScriptedReply.whole(extraction),
        ScriptedReply.whole('[]'),
        ScriptedReply.whole(prose),
      ];
      await service.readOwed(before.id);
      final [maya] = await index.watchEntries({WikiKind.person}).first;
      final older = await readyRecording(uuid: 'older');
      final recording = await longRecording(uuid: 'long');

      Future<Result<void>>? opened;
      onFirstExcerpt = () => opened = service.regenerate(maya.id);

      await service.catchUp();
      expect((await opened)?.isOk, isTrue);
      final [_, reading, writing, rest] = host.sessions;
      expect(reading.turns, hasLength(1), reason: 'one of its two excerpts');
      expect(writing.system, entryWriteInstructions);
      expect(rest.jsonSchema, entitySchema);
      expect(await read(), {before.id, older.id, recording.id});
    });

    test('a second call joins the first', () async {
      final service = await buildService();
      final recording = await readyRecording();
      await Future.wait([service.catchUp(), service.catchUp()]);
      expect(excerpts(), 1);
      expect(await read(), {recording.id});
    });

    test('does nothing on a phone with no room for a model, nor on one without '
        'it', () async {
      await readyRecording();
      for (final service in [
        await buildService(tier: ResidencyTier.none),
        await buildService(hasModel: false),
      ]) {
        await service.catchUp();
        expect(host.sessions, isEmpty);
        expect(await read(), isEmpty);
      }
    });

    test('ends with the service it belongs to', () async {
      final service = await buildService();
      await readyRecording(uuid: 'older');
      await longRecording();
      probe.onRead = () {
        probe.onRead = null;
        service.dispose().ignore();
      };
      await service.catchUp();
      expect(excerpts(), 1);
      expect(await read(), isEmpty);
    });

    group('never goes online:', () {
      late FakeOnlineModel model;
      late FakeOnlineSetup setup;
      setUp(() {
        model = FakeOnlineModel(replies: [extraction]);
        setup = FakeOnlineSetup(model);
      });

      test('where reading would, nothing is read at all', () async {
        final service = await buildService(online: setup);
        final recording = await readyRecording();
        await service.catchUp();
        expect(model.requests, isEmpty);
        expect(host.sessions, isEmpty);
        expect(await index.unindexedRecordingIds(), [recording.id]);
      });

      test('nor on a phone that has nothing else to read with', () async {
        final service = await buildService(
          online: setup,
          tier: ResidencyTier.none,
          hasModel: false,
        );
        await readyRecording();
        await service.catchUp();
        expect(model.requests, isEmpty);
      });

      test('turned on halfway, it finishes the one on this phone and starts no '
          'other', () async {
        setup.isOn = false;
        final service = await buildService(online: setup);
        final older = await readyRecording(uuid: 'older');
        final recording = await longRecording();
        probe.onRead = () => setup.isOn = true;
        await service.catchUp();
        expect(model.requests, isEmpty);
        expect(await read(), {recording.id});
        expect(await index.unindexedRecordingIds(), [older.id]);
      });
    });
  });

  group('online', () {
    late FakeOnlineModel model;
    late FakeOnlineSetup setup;
    setUp(() {
      model = FakeOnlineModel(replies: [extraction]);
      setup = FakeOnlineSetup(model);
    });

    Future<Set<String>> names() async => {
      for (final entry in await index.existingEntries()) entry.canonicalName,
    };

    test('off, a recording is read on the phone and nothing is sent', () async {
      setup.isOn = false;
      host.sessionReplies = [ScriptedReply.whole(extractionJson)];
      final service = await buildService(online: setup);
      final recording = await readyRecording();
      await service.readOwed(recording.id);
      expect(model.requests, isEmpty);
      expect(await names(), {'Maya', 'platform migration'});
    });

    test('on, it is read online, and the phone loads nothing', () async {
      final service = await buildService(online: setup);
      final recording = await readyRecording();
      await service.readOwed(recording.id);

      final request = model.requests.single;
      expect(request.system, entityLineInstructions);
      expect(request.input, contains('Maya owns the platform migration'));
      expect(host.sessions, isEmpty);
      expect(service.runtime.isLoaded, isFalse);
      expect(await names(), {'Maya', 'platform migration'});
      expect(await index.unindexedRecordingIds(), isEmpty);
    });

    test('a phone that cannot read is no reason not to', () async {
      final service = await buildService(
        online: setup,
        tier: ResidencyTier.none,
        hasModel: false,
      );
      final recording = await readyRecording();
      await service.readOwed(recording.id);
      expect(await names(), {'Maya', 'platform migration'});
    });

    test('what fails is read on the phone, and so is the rest', () async {
      model.failure = const AppFailure(FailureKind.networkUnavailable, 'No.');
      host.sessionReplies = [
        ScriptedReply.whole(extractionJson),
        ScriptedReply.whole('[]'),
      ];
      final service = await buildService(online: setup);
      await readyRecording(uuid: 'r1');
      final recording = await readyRecording(uuid: 'r2');
      await service.readOwed(recording.id);
      expect(model.requests, hasLength(1));
      expect(await names(), {'Maya', 'platform migration'});
      expect(await index.unindexedRecordingIds(), isEmpty);
    });

    test('where the phone cannot, it stays owed', () async {
      model.failure = const AppFailure(FailureKind.networkUnavailable, 'No.');
      final service = await buildService(online: setup, hasModel: false);
      final recording = await readyRecording();
      await service.readOwed(recording.id);
      expect(await index.unindexedRecordingIds(), [recording.id]);
      expect(await names(), isEmpty);
    });

    test('Record stops it before its next excerpt', () async {
      final service = await buildService(online: setup);
      model.onRequest = service.scheduler.requestPreempt;
      final recording = await readyRecording(
        text: List.filled(200, 'Maya owns the platform migration.').join(' '),
      );
      await library.appendSegments(recording.id, [
        NewSegment(
          idx: 1,
          start: const Duration(seconds: 3),
          end: const Duration(seconds: 6),
          text: List.filled(200, 'Maya owns the sign-off.').join(' '),
        ),
      ]);
      await service.readOwed(recording.id);
      expect(model.requests, hasLength(1));
      expect(host.sessions, isEmpty);
      expect(await index.unindexedRecordingIds(), [recording.id]);
    });

    test('Update reads online and writes on the phone', () async {
      host.sessionReplies = [
        ScriptedReply.whole(prose),
        ScriptedReply.whole(prose),
      ];
      final service = await buildService(online: setup);
      await readyRecording();
      expect((await service.run()).isOk, isTrue);
      expect(model.requests, hasLength(1));
      expect(host.sessions.single.system, entryWriteInstructions);
    });

    test('Update only reads where the phone cannot write', () async {
      final service = await buildService(online: setup, hasModel: false);
      await readyRecording();
      expect((await service.run()).isOk, isTrue);
      expect(model.requests, hasLength(1));
      expect(await names(), {'Maya', 'platform migration'});
    });

    test('Update says why it could not', () async {
      model.failure = const AppFailure(FailureKind.networkUnavailable, 'No.');
      final service = await buildService(online: setup, hasModel: false);
      await readyRecording();
      expect((await service.run()).failureOrNull?.message, 'No.');
    });
  });

  group('the 4 GB tier', () {
    test('run refuses rather than being killed for it', () async {
      final service = await buildService(tier: ResidencyTier.none);
      await readyRecording();

      expect(service.isEnabled, isFalse);
      final result = await service.run();
      expect(result.isOk, isFalse);
      expect(result.failureOrNull!.kind, FailureKind.outOfMemory);
    });

    test('relinkOnly still writes real entries, with no model', () async {
      // What the Index screen shows on a 4 GB phone: entries with sources and
      // no generated prose. renderWikiDocument has a branch for exactly this.
      final service = await buildService(tier: ResidencyTier.none);
      final recording = await readyRecording();

      final speakerId = await library.enrollSpeaker(
        name: 'Maya Okonkwo',
        embedding: Float32List.fromList(const [1, 0, 0, 0]),
        embeddingModelId: 'cam++',
      );
      await library.attributeSegment(
        recordingId: recording.id,
        idx: 0,
        speakerId: speakerId,
      );

      final result = await service.relinkOnly();
      expect(result.isOk, isTrue);

      final entries = await index.existingEntries();
      expect(entries.map((e) => e.canonicalName), ['Maya Okonkwo']);
      expect(entries.single.speakerId, speakerId);

      // No prose, and no model was ever loaded to write any.
      final detail = await index.detail(entries.single.id);
      expect(detail!.entry.body, isEmpty);
      expect(detail.entry.isGenerated, isFalse);
      expect(detail.mentions, isNotEmpty);
      expect(host.sessions, isEmpty);
    });
  });

  test('an unnamed voice is not promoted to a person', () async {
    // A `Recognized Voice 3` placeholder is a clustering guess. Turning it into
    // an index entry is how an archive invents people (risk 7).
    final service = await buildService(tier: ResidencyTier.none);
    final recording = await readyRecording();

    final speakerId = await library.enrollSpeaker(
      name: 'Recognized Voice 3',
      embedding: Float32List.fromList(const [1, 0, 0, 0]),
      embeddingModelId: 'cam++',
    );
    await library.attributeSegment(
      recordingId: recording.id,
      idx: 0,
      speakerId: speakerId,
    );

    await service.relinkOnly();

    expect(await index.existingEntries(), isEmpty);
  });

  test('regenerate leaves a hand-written entry alone unless forced', () async {
    host.sessionReplies = [ScriptedReply.whole(prose), ScriptedReply.whole(prose)];
    final service = await buildService();
    final recording = await readyRecording();

    final entryId = await index.createEntry(
      kind: WikiKind.person,
      canonicalName: 'Maya',
    );
    await index.saveByHand(
      entryId: entryId,
      canonicalName: 'Maya',
      summary: 'Mine.',
      body: 'I wrote this.',
    );
    await index.replaceLinksFor(
      entryId: entryId,
      recordingId: recording.id,
      links: [
        PendingLink(
          recordingId: recording.id,
          occurredAt: 1764000000000,
          excerpt: 'Maya owns the sign-off.',
        ),
      ],
    );

    await service.regenerate(entryId);
    expect((await index.detail(entryId))!.entry.body, 'I wrote this.');

    await service.regenerate(entryId, force: true);
    expect((await index.detail(entryId))!.entry.body, isNot('I wrote this.'));
  });
}
