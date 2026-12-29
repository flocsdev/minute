import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/capture/background/recording_keep_alive.dart';
import 'package:minute/features/cleanup/summary_queue.dart';
import 'package:minute/features/library/recording_repository.dart';

/// The durable summary queue. What it defends: a summary owed is never
/// silently lost because the process did not live to write it.
void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late CountingKeepAlive keepAlive;
  late List<int> summarized;
  late bool canRun;

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    keepAlive = CountingKeepAlive();
    summarized = [];
    canRun = true;
  });

  tearDown(() => db.close());

  Future<int> recording(String uuid, {RecordingLifecycle? state}) async {
    final r = await repo.startRecording(
      uuid: uuid,
      title: uuid,
      startedAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    await repo.setState(r.id, state ?? RecordingLifecycle.ready);
    return r.id;
  }

  SummaryQueue queue({Future<void> Function(int id)? summarize}) =>
      SummaryQueue(
        repository: repo,
        summarize:
            summarize ??
            (id) async {
              summarized.add(id);
              await repo.clearSummaryPending(id);
            },
        keepAlive: keepAlive,
        canRun: () => canRun,
      );

  test('writes every owed summary, oldest first', () async {
    final first = await recording('a');
    final second = await recording('b');
    final q = queue();
    await q.owe(first);
    await q.owe(second);

    await q.drain();

    expect(summarized, [first, second]);
    expect(await repo.pendingSummaries(), isEmpty);
  });

  test('a recording not yet ready waits for its own pipeline', () async {
    // A deferred recording is owed its summary at Stop, before transcription
    // has produced anything to summarize.
    final transcribing = await recording(
      'a',
      state: RecordingLifecycle.transcribing,
    );
    final q = queue();
    await q.owe(transcribing);

    await q.drain();
    expect(summarized, isEmpty);

    await repo.setState(transcribing, RecordingLifecycle.ready);
    await q.drain();
    expect(summarized, [transcribing]);
  });

  test('holds the keep-alive only while there is work', () async {
    final q = queue();
    await q.drain();
    expect(keepAlive.acquired, 0, reason: 'nothing owed, nothing held');

    await q.owe(await recording('a'));
    await q.drain();
    expect(keepAlive.acquired, 1);
    expect(keepAlive.held, 0);
  });

  test('does not start work it may not run', () async {
    // iOS in the background, or no model yet. The debt stays on disk.
    canRun = false;
    final q = queue();
    final id = await recording('a');
    await q.owe(id);

    await q.drain();

    expect(summarized, isEmpty);
    expect(await repo.pendingSummaries(), [id]);
  });

  test('a summary left owed is tried once per drain, not in a loop', () async {
    // Out of memory leaves the summary owed without counting an attempt.
    // Without the per-drain guard, a busy phone would spin on it.
    final id = await recording('a');
    var calls = 0;
    final q = queue(summarize: (_) async => calls++);
    await q.owe(id);

    await q.drain();

    expect(calls, 1);
    expect(await repo.pendingSummaries(), [id]);
  });

  test('one failing summary does not strand the rest', () async {
    final bad = await recording('a');
    final good = await recording('b');
    final q = queue(
      summarize: (id) async {
        if (id == bad) throw StateError('model failed');
        summarized.add(id);
        await repo.clearSummaryPending(id);
      },
    );
    await q.owe(bad);
    await q.owe(good);

    await q.drain();

    expect(summarized, [good]);
    expect(keepAlive.held, 0);
  });

  test('one asked for again waits for the first, and tries what that left', () async {
    final id = await recording('a');
    final firstTry = Completer<void>();
    var calls = 0;
    final q = queue(
      summarize: (id) async {
        calls++;
        if (calls == 1) return firstTry.future;
        await repo.clearSummaryPending(id);
      },
    );
    await q.owe(id);

    final first = q.drain();
    final again = q.drainAgain();
    await pumpEventQueue();
    expect(calls, 1);
    firstTry.complete();
    await Future.wait([first, again]);
    expect(calls, 2);
    expect(await repo.pendingSummaries(), isEmpty);
  });

  test('concurrent drains share one pass', () async {
    final q = queue();
    await q.owe(await recording('a'));

    await Future.wait([q.drain(), q.drain(), q.drain()]);

    expect(summarized, hasLength(1));
  });

  test('owing is idempotent and keeps the original place', () async {
    final first = await recording('a');
    final second = await recording('b');
    final q = queue();
    await q.owe(first);
    await q.owe(second);
    await q.owe(first);

    expect(await repo.pendingSummaries(), [first, second]);
  });

  group('recovery', () {
    test(
      'a recording left cleaning becomes ready and is owed a summary',
      () async {
        // A process that died during cleanup. The transcript is complete — the
        // screen falls back to raw text wherever cleanup did not reach.
        final stuck = await recording('a', state: RecordingLifecycle.cleaning);
        final q = queue();

        await q.recoverInterrupted();
        await q.drain();

        final row = await repo.byId(stuck);
        expect(row?.state, RecordingLifecycle.ready);
        expect(summarized, [stuck]);
      },
    );

    test('nothing else is touched', () async {
      final ready = await recording('a');
      final failed = await recording('b', state: RecordingLifecycle.failed);
      final q = queue();

      await q.recoverInterrupted();
      await q.drain();

      expect(summarized, isEmpty);
      expect((await repo.byId(ready))?.state, RecordingLifecycle.ready);
      expect((await repo.byId(failed))?.state, RecordingLifecycle.failed);
    });
  });
}

class CountingKeepAlive implements ProcessingKeepAlive {
  int acquired = 0;
  int held = 0;

  @override
  Future<void> acquire() async {
    acquired++;
    held++;
  }

  @override
  Future<void> release() async => held--;
}
