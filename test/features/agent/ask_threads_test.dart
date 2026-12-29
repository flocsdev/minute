import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/features/agent/agent_loop.dart' show serverWriter;
import 'package:minute/features/agent/ask_threads.dart';
import 'package:minute/features/agent/follow_up.dart';

/// Ask's kept threads, against real SQLite.
///
/// The things worth pinning are the ones a user would notice going wrong: the
/// list order, a delete that leaves turns behind, an Undo that does not bring
/// back exactly what went, and a provenance tag that is relabelled later.
void main() {
  late AppDatabase db;
  late DriftAskThreadRepository threads;
  var clock = DateTime(2026, 10, 6, 9);

  setUp(() {
    db = AppDatabase.memory();
    clock = DateTime(2026, 10, 6, 9);
    threads = DriftAskThreadRepository(db, now: () => clock);
  });

  tearDown(() => db.close());

  NewAskTurn turn(
    String question, {
    String answer = 'Friday, per Ines.',
    bool offDevice = false,
    List<AskStep> trail = const [],
  }) => NewAskTurn(
    question: question,
    answer: answer,
    provenance: offDevice
        ? 'ANSWER · WRITTEN BY ANTHROPIC'
        : 'ANSWER · WRITTEN ON THIS DEVICE · ONE SEARCH',
    offDevice: offDevice,
    trail: trail,
  );

  test('a first answer starts a thread named after its question', () async {
    final kept = await threads.record(turn('When is the vendor audit due?'));

    final thread = await threads.open(kept.threadId);
    expect(thread?.title, 'When is the vendor audit due?');
    expect(thread?.turns.single.position, 0);
  });

  test('a follow-up lands at the end of its thread', () async {
    final first = await threads.record(turn('When is the vendor audit due?'));
    clock = clock.add(const Duration(minutes: 3));
    await threads.record(
      turn('And who is preparing it?', answer: 'Ines and Bartholomew.'),
      threadId: first.threadId,
    );

    final thread = await threads.open(first.threadId);
    expect(thread?.turns.map((t) => t.question), [
      'When is the vendor audit due?',
      'And who is preparing it?',
    ]);
    expect(thread?.turns.last.position, 1);
  });

  test('the list is ordered by the newest activity, not by creation', () async {
    final older = await threads.record(turn('What did we decide on pricing?'));
    clock = clock.add(const Duration(hours: 1));
    await threads.record(turn('Who owns the Q3 roadmap?'));
    clock = clock.add(const Duration(hours: 1));
    // Coming back to the older thread brings it to the top.
    await threads.record(
      turn('Was that before or after the board call?'),
      threadId: older.threadId,
    );

    final list = await threads.watchThreads().first;
    expect(list.map((t) => t.title), [
      'What did we decide on pricing?',
      'Who owns the Q3 roadmap?',
    ]);
    expect(list.first.turnCount, 2);
  });

  test(
    'a row shows the answer its title asked for, and says when any answer '
    'left the phone',
    () async {
      final first = await threads.record(
        turn('When is the vendor audit due?', answer: 'On the 14th. Not before.'),
      );
      await threads.record(
        turn(
          'Who is preparing it?',
          answer: 'Ines and Bartholomew, with legal reviewing.',
          offDevice: true,
        ),
        threadId: first.threadId,
      );

      final row = (await threads.watchThreads().first).single;
      expect(row.gist, 'On the 14th.');
      expect(row.onlineWriters, {OnlineProvider.anthropic});
    },
  );

  test(
    'a thread written entirely on the phone does not claim otherwise',
    () async {
      await threads.record(turn('When is the vendor audit due?'));
      final row = (await threads.watchThreads().first).single;
      expect(row.onlineWriters, isEmpty);
    },
  );

  test('a thread says which of the two others wrote in it', () async {
    final first = await threads.record(
      NewAskTurn(
        question: 'When is the vendor audit due?',
        answer: 'Friday.',
        provenance:
            'ANSWER · WRITTEN BY '
            '${serverWriter(model: 'anthropic/x', host: 'studio.local:1234')}',
        offDevice: true,
      ),
    );
    var row = (await threads.watchThreads().first).single;
    expect(row.onlineWriters, {OnlineProvider.ownServer});

    await threads.record(
      turn('And who prepares it?', offDevice: true),
      threadId: first.threadId,
    );
    row = (await threads.watchThreads().first).single;
    expect(row.onlineWriters, {
      OnlineProvider.anthropic,
      OnlineProvider.ownServer,
    });
  });

  test('a thread names OpenAI and OpenRouter, whoever made the model', () async {
    for (final (host, model, provider) in [
      ('OpenAI', 'gpt-5.1', OnlineProvider.openAi),
      ('OpenRouter', 'anthropic/claude-sonnet-5', OnlineProvider.openRouter),
      // A computer that is called the same, which is in lower case.
      ('openai', 'qwen3', OnlineProvider.ownServer),
    ]) {
      await threads.deleteAll();
      await threads.record(
        NewAskTurn(
          question: 'When is the vendor audit due?',
          answer: 'Friday.',
          provenance:
              'ANSWER · WRITTEN BY ${serverWriter(model: model, host: host)}',
          offDevice: true,
        ),
      );
      final row = (await threads.watchThreads().first).single;
      expect(row.onlineWriters, {provider}, reason: host);
    }
  });

  test('the provenance tag is kept as it was shown', () async {
    // The route can change in Settings afterwards. History must not relabel
    // an answer the Anthropic API wrote as written on the device.
    final kept = await threads.record(
      turn('When is the vendor audit due?', offDevice: true),
    );
    final thread = await threads.open(kept.threadId);
    expect(thread?.turns.single.provenance, 'ANSWER · WRITTEN BY ANTHROPIC');
  });

  test('the working is kept with the answer', () async {
    final kept = await threads.record(
      turn(
        'When is the vendor audit due?',
        trail: const [
          AskStep(
            summary: 'most recent recordings',
            output: '/recordings/a.md',
          ),
          AskStep(
            summary: 'search "audit"',
            output: 'No matches',
            isError: true,
          ),
        ],
      ),
    );
    final steps = (await threads.open(kept.threadId))!.turns.single.trail;
    expect(steps.map((s) => s.summary), [
      'most recent recordings',
      'search "audit"',
    ]);
    expect(steps.last.isError, isTrue);
  });

  test('a huge step output is bounded on disk', () async {
    final kept = await threads.record(
      turn(
        'q',
        trail: [AskStep(summary: 'read_file', output: 'x' * 20000)],
      ),
    );
    final output = (await threads.open(
      kept.threadId,
    ))!.turns.single.trail.single.output!;
    expect(output.length, lessThan(5000));
    expect(output, contains('not kept'));
  });

  test('a long first question becomes a title that fits a row', () async {
    final question = 'Can you remind me ${'what exactly we agreed ' * 12}?';
    final kept = await threads.record(turn(question));
    final title = (await threads.open(kept.threadId))!.title;
    expect(title.length, lessThanOrEqualTo(121));
    expect(title, endsWith('…'));
  });

  test('a title says the question until it is cut or renamed', () {
    const asked = 'When is the vendor audit due?';
    expect(titleSays(threadTitleFor(asked), asked), isTrue);
    expect(titleSays(threadTitleFor(' When is\n the audit? '), ' When is\n the audit? '), isTrue);

    final long = 'Can you remind me ${'what exactly we agreed ' * 12}?';
    expect(titleSays(threadTitleFor(long), long), isFalse);
    expect(titleSays('Vendor audit', asked), isFalse);
    expect(titleSays(null, asked), isFalse);
  });

  test('delete takes the turns with it', () async {
    final first = await threads.record(turn('When is the vendor audit due?'));
    await threads.record(turn('Who?'), threadId: first.threadId);

    final snapshot = await threads.delete(first.threadId);
    expect(snapshot?.turns, hasLength(2));
    expect(await db.select(db.askTurns).get(), isEmpty);
    expect(await threads.watchThreads().first, isEmpty);
  });

  test('undo puts back exactly what went, ids included', () async {
    final first = await threads.record(turn('When is the vendor audit due?'));
    await threads.record(turn('Who?'), threadId: first.threadId);
    final before = await threads.open(first.threadId);

    final snapshot = await threads.delete(first.threadId);
    await threads.restore(snapshot!);

    final after = await threads.open(first.threadId);
    expect(after?.title, before?.title);
    expect(
      after?.turns.map((t) => (t.id, t.question, t.answer)),
      before?.turns.map((t) => (t.id, t.question, t.answer)),
    );
  });

  test('an answer for a thread deleted mid-write starts a new one', () async {
    // The race: the user deletes the thread while its newest answer is on the
    // way to disk. Losing the answer would be worse than one more row.
    final first = await threads.record(turn('When is the vendor audit due?'));
    await threads.delete(first.threadId);

    final kept = await threads.record(turn('Who?'), threadId: first.threadId);
    expect(kept.threadId, isNot(first.threadId));
    expect((await threads.open(kept.threadId))?.turns.single.question, 'Who?');
  });

  test('rename sticks, and a blank name is ignored', () async {
    final kept = await threads.record(turn('When is the vendor audit due?'));
    await threads.rename(kept.threadId, 'Vendor audit');
    await threads.rename(kept.threadId, '   ');
    expect((await threads.open(kept.threadId))?.title, 'Vendor audit');
  });

  test('delete all empties the history and nothing else', () async {
    await db
        .into(db.recordings)
        .insert(
          RecordingsCompanion.insert(
            uuid: 'rec-1',
            title: 'Budget review',
            startedAt: 1753000000000,
            kind: RecordingKind.meeting,
            asrModelId: 'sensevoice-small-int8-2025-09-09',
            effectiveSampleRate: 16000,
            state: RecordingLifecycle.ready,
          ),
        );
    await threads.record(turn('One'));
    await threads.record(turn('Two'));

    expect(await threads.deleteAll(), 2);
    expect(await threads.watchThreads().first, isEmpty);
    expect(await db.select(db.recordings).get(), hasLength(1));
  });

  test('citations are read out of a kept answer', () async {
    final kept = await threads.record(
      turn(
        'q',
        answer:
            'Friday (recordings/2026-07-21/platform-sync.md:34), confirmed '
            'later (/recordings/2026-07-28/standup.md:3).',
      ),
    );
    expect(citationsIn(kept.answer), [
      'recordings/2026-07-21/platform-sync.md:34',
      '/recordings/2026-07-28/standup.md:3',
    ]);
  });

  test('the list knows how the newest answer ended', () async {
    final first = await threads.record(
      const NewAskTurn(
        question: 'One',
        answer: 'By',
        provenance: 'ANSWER',
        offDevice: false,
        notice: 'Stopped',
      ),
    );
    expect((await threads.watchThreads().first).single.lastNotice, 'Stopped');

    await threads.record(turn('Two'), threadId: first.threadId);
    expect((await threads.watchThreads().first).single.lastNotice, isNull);
  });

  test('a first answer that was stopped is shown as far as it got', () async {
    final first = await threads.record(
      const NewAskTurn(
        question: 'What did we agree on the price?',
        answer: 'To charge by the seat and',
        provenance: 'ANSWER',
        offDevice: false,
        notice: 'Stopped',
      ),
    );
    await threads.record(turn('Since when?'), threadId: first.threadId);
    final row = (await threads.watchThreads().first).single;
    expect(row.gist, 'To charge by the seat and');
  });

  test('and its first sentence, without the paths in it', () async {
    const path = 'recordings/2026-07-21/platform-sync.md:34';
    Future<String?> gistOfAnswer(String answer) async {
      await threads.deleteAll();
      await threads.record(turn('q', answer: answer));
      return (await threads.watchThreads().first).single.gist;
    }

    expect(await gistOfAnswer('Friday ($path). Then on.'), 'Friday.');
    expect(await gistOfAnswer('$path\n\nFriday.'), 'Friday.');
    // Cut in the middle of a path, of which nothing may be left.
    final long = await gistOfAnswer('${'word ' * 116}($path) and on');
    expect(long, startsWith('word word'));
    expect(long, isNot(contains('rec')));
  });
}
