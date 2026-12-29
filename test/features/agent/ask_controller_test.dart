import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/features/agent/agent_loop.dart';
import 'package:minute/features/agent/ask_threads.dart';
import 'package:minute/features/agent/ui/ask_controller.dart';

import '../../support/llm_fakes.dart';
import '../../support/log_capture.dart';

/// Ask's controller: when a turn is kept, what a follow-up is given, and what
/// leaving, stopping and deleting do to a thread.
///
/// Real SQLite under the repository, a scripted asker over it. The answer
/// routes have their own tests; what is pinned here is the bookkeeping between
/// them and the store, which is where a lost answer would come from.
void main() {
  late AppDatabase db;
  late _ScriptedAsker asker;
  late ProviderContainer container;

  setUp(() {
    db = AppDatabase.memory();
    asker = _ScriptedAsker();
    container = ProviderContainer(
      overrides: [
        archiveAskerProvider.overrideWith((ref) async => asker),
        askThreadRepositoryProvider.overrideWithValue(
          DriftAskThreadRepository(db),
        ),
        inferenceSchedulerProvider.overrideWithValue(
          InferenceScheduler(memoryProbe: FakeMemoryProbe()),
        ),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  AskController controller() => container.read(askControllerProvider.notifier);
  AskState state() => container.read(askControllerProvider);
  Future<void> settle() => pumpEventQueue(times: 50);
  Future<List<AskThreadSummary>> kept() =>
      DriftAskThreadRepository(db).watchThreads().first;

  test('an answered question is kept as a new thread', () async {
    asker.answers.add('The audit closes on the 14th.');
    await controller().ask('When does the vendor audit close?');
    await settle();

    final answered = state() as AskAnswered;
    expect(answered.threadId, isNotNull);
    expect(answered.title, 'When does the vendor audit close?');
    expect(answered.titleIsFirstQuestion, isTrue);

    final threads = await kept();
    expect(threads.single.title, 'When does the vendor audit close?');
    expect(threads.single.firstAnswer, 'The audit closes on the 14th.');
  });

  test('the next question continues the thread, with it as context', () async {
    asker.answers.addAll(['On the 14th.', 'Ines owns it.']);
    await controller().ask('When does the vendor audit close?');
    await settle();
    await controller().ask('And who owns it?');
    await settle();

    expect(
      asker.histories.last.single.question,
      'When does the vendor audit close?',
    );
    expect(asker.histories.last.single.answer, 'On the 14th.');

    final answered = state() as AskAnswered;
    expect(answered.earlier.single.answer, 'On the 14th.');

    final threads = await kept();
    expect(threads.single.turnCount, 2);
  });

  test(
    'a question that failed before answering leaves nothing behind',
    () async {
      asker.failures.add('The model failed: out of memory');
      await controller().ask('When does the vendor audit close?');
      await settle();

      expect(state(), isA<AskFailed>());
      expect(await kept(), isEmpty);
    },
  );

  test('a stopped answer is kept with what it had, and says so', () async {
    final stream = StreamController<AgentEvent>();
    asker.streams.add(stream);
    await controller().ask('Summarize every meeting this month');
    stream.add(const AgentText('Three meetings: the platform sync,'));
    await settle();

    controller().stop();
    await settle();

    final answered = state() as AskAnswered;
    expect(answered.notice, 'Stopped');
    final thread = await DriftAskThreadRepository(
      db,
    ).open((await kept()).single.id);
    expect(thread?.turns.single.answer, 'Three meetings: the platform sync,');
    expect(thread?.turns.single.notice, 'Stopped');
    await stream.close();
  });

  test('a database that refuses the answer logs nothing that was said', () async {
    await db.customStatement(
      'CREATE TRIGGER refuse BEFORE INSERT ON ask_turns '
      "BEGIN SELECT RAISE(ABORT, 'refused'); END",
    );
    final logged = await printedBy(() async {
      asker.answers.add('Bartholomew closes it.');
      await controller().ask('Who closes the vendor audit?');
      await settle();
    });

    // Still on screen; only the history lost it.
    expect((state() as AskAnswered).threadId, isNull);
    // SQLITE_CONSTRAINT_TRIGGER.
    expect(logged, [
      'minute.ask: could not keep the answer (SqliteException(1811))',
    ]);
  });

  test('a thread that cannot be opened is logged by its code', () async {
    asker.answers.add('On the 14th.');
    await controller().ask('When does the vendor audit close?');
    await settle();
    final id = (state() as AskAnswered).threadId!;
    await db.customStatement('DROP TABLE ask_turns');
    final logged = await printedBy(() => controller().open(id));
    expect(logged, [
      'minute.ask: could not open thread $id (SqliteException(1))',
    ]);
  });

  test('an answer written off the phone is kept as such', () async {
    asker
      ..onDevice = false
      ..answers.add('Friday.');
    await controller().ask('When is the review?');
    await settle();

    expect((await kept()).single.onlineWriters, {OnlineProvider.anthropic});
  });

  test('an opened thread continues from its newest turn', () async {
    final repo = DriftAskThreadRepository(db);
    final first = await repo.record(
      const NewAskTurn(
        question: 'Who owns the Q3 roadmap?',
        answer: 'Priya.',
        provenance: defaultProvenance,
        offDevice: false,
      ),
    );

    await controller().open(first.threadId);
    expect(state(), isA<AskViewing>());
    expect((state() as AskViewing).title, 'Who owns the Q3 roadmap?');

    asker.answers.add('Since June.');
    await controller().ask('Since when?');
    await settle();

    expect(asker.histories.last.single.answer, 'Priya.');
    expect((await kept()).single.turnCount, 2);
  });

  test('leaving mid-answer stops it and keeps what was written', () async {
    final stream = StreamController<AgentEvent>();
    asker.streams.add(stream);
    await controller().ask('What did we decide on pricing?');
    stream.add(const AgentText('Two tiers,'));
    await settle();

    await controller().close();
    await settle();

    expect(state(), isA<AskIdle>());
    expect(controller().answer.value, isEmpty);
    expect((await kept()).single.firstAnswer, 'Two tiers,');
    await stream.close();
  });

  test('deleting the open thread closes it, and Undo brings it back', () async {
    asker.answers.add('On the 14th.');
    await controller().ask('When does the vendor audit close?');
    await settle();
    final id = (state() as AskAnswered).threadId!;

    final snapshot = await controller().delete(id);
    expect(state(), isA<AskIdle>());
    expect(await kept(), isEmpty);

    await controller().restore(snapshot!);
    expect((await kept()).single.id, id);
  });

  test('a question after closing starts a new thread', () async {
    asker.answers.addAll(['One.', 'Two.']);
    await controller().ask('First question');
    await settle();
    await controller().close();
    await controller().ask('Unrelated question');
    await settle();

    expect(asker.histories.last, isEmpty);
    expect(await kept(), hasLength(2));
  });

  test('renaming the open thread renames it on screen too', () async {
    asker.answers.add('On the 14th.');
    await controller().ask('When does the vendor audit close?');
    await settle();
    final id = (state() as AskAnswered).threadId!;

    await controller().renameThread(id, 'Vendor audit');
    expect((state() as AskAnswered).title, 'Vendor audit');
    expect((await kept()).single.title, 'Vendor audit');
  });
}

/// Answers from a script: a canned answer, a failure, or a stream the test
/// drives by hand.
class _ScriptedAsker implements ArchiveAsker {
  final List<String> answers = [];
  final List<String> failures = [];
  final List<StreamController<AgentEvent>> streams = [];
  final List<List<PriorTurn>> histories = [];
  bool onDevice = true;

  @override
  String get provenance => onDevice
      ? 'ANSWER · WRITTEN ON THIS DEVICE · ONE SEARCH'
      : 'ANSWER · WRITTEN BY ANTHROPIC';

  @override
  bool get isOnDevice => onDevice;

  @override
  Stream<AgentEvent> run(
    String question, {
    List<PriorTurn> history = const [],
    AgentInterrupter? interrupter,
  }) {
    histories.add(history);
    if (streams.isNotEmpty) return streams.removeAt(0).stream;
    if (failures.isNotEmpty) {
      return Stream.value(AgentError(failures.removeAt(0)));
    }
    return Stream.fromIterable([
      const AgentToolCall(id: 's', name: 'search', summary: 'search "audit"'),
      const AgentToolResult(id: 's', output: '3 results', isError: false),
      AgentText(answers.removeAt(0)),
    ]);
  }
}
