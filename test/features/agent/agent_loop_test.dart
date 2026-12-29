import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/llm/llm_provider.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/agent/agent_loop.dart';
import 'package:minute/features/agent/agent_system_prompt.dart';
import 'package:minute/features/agent/agent_tier.dart';
import 'package:minute/features/agent/archive_repository.dart';
import 'package:minute/features/agent/tools/read_file_tool.dart';
import 'package:minute/features/agent/tools/search_tool.dart';
import 'package:minute/features/agent/tools/tool_registry.dart';

import '../../support/agent_eval/corpus.dart';
import '../../support/agent_eval/fake_provider.dart';

/// Loop mechanics — the things only the loop decides.
///
/// Every assertion here is about control flow rather than answer quality: the
/// synthesis fallback firing exactly once and never without tools, the cap
/// holding, tool errors being recoverable, results arriving in one message, and
/// the interrupt landing where it should. A real model cannot test any of this,
/// because a real model would make its own choices and the failures would be
/// unreproducible.
void main() {
  late AppDatabase db;
  late FakeLlmProvider provider;
  late ToolRegistry registry;

  setUp(() async {
    db = AppDatabase.memory();
    await seedCorpus(db);
    final archive = ArchiveRepository(db);
    provider = FakeLlmProvider();
    registry = ToolRegistry([SearchTool(archive), ReadFileTool(archive)]);
  });

  tearDown(() => db.close());

  AgentLoop loopFor(AgentTier tier) =>
      AgentLoop(provider: provider, registry: registry, tier: tier);

  ({String name, Map<String, Object?> input}) call(
    String name,
    Map<String, Object?> input,
  ) => (name: name, input: input);

  group('the happy path', () {
    test('search, then answer', () async {
      provider.script([
        ScriptedTurn(toolCalls: [call('search', {'query': 'audit'})]),
        const ScriptedTurn(text: 'The audit closes on the twenty third.'),
      ]);

      final loop = loopFor(AgentTier.full);
      final events = await loop.run('When does the audit close?').toList();

      expect(events.whereType<AgentToolCall>().single.name, 'search');
      expect(events.whereType<AgentToolResult>(), hasLength(1));
      expect(loop.lastRun.answer, 'The audit closes on the twenty third.');
      expect(loop.lastRun.stopReason, AgentStopReason.answered);
      expect(loop.lastRun.iterations, 2);
    });

    test('the date is in the first user message, never the system block',
        () async {
      // The system block is pinned by nKeep and must be byte-identical across
      // turns. A date there re-prefills the whole prompt every iteration.
      provider.script([const ScriptedTurn(text: 'ok')]);
      await loopFor(AgentTier.full).run('q').toList();

      final conversation = provider.conversations.single;
      expect(conversation.system, isNot(contains('Today is')));
      expect(
        (conversation.appendedPerTurn.first.single as TextBlock).text,
        contains('Today is'),
      );
    });

    test('a follow-up carries the thread in its first message', () async {
      // As text in the same block, never as replayed turns: the working behind
      // the earlier answers is not kept, and the model is told not to trust a
      // conclusion it cannot see the working for.
      provider.script([const ScriptedTurn(text: 'Ines.')]);
      await loopFor(AgentTier.full)
          .run(
            'And who owns it?',
            history: const [
              PriorTurn(
                question: 'When does the audit close?',
                answer: 'On the ninth, per Ines.',
              ),
            ],
          )
          .toList();

      final first =
          (provider.conversations.single.appendedPerTurn.first.single
                  as TextBlock)
              .text;
      expect(first, startsWith('Today is'));
      expect(first, contains('Q: When does the audit close?\nA: On the ninth, per Ines.'));
      expect(first, endsWith('Follow-up question: And who owns it?'));
      expect(provider.conversations.single.system, isNot(contains('per Ines')));
    });

    test('the system prompt is byte-identical on every turn', () async {
      // Asserted rather than assumed, because a violation costs nothing
      // visible: the answers are the same and only the device run is slow.
      provider.script([
        ScriptedTurn(toolCalls: [call('search', {'query': 'a'})]),
        ScriptedTurn(toolCalls: [call('search', {'query': 'b'})]),
        const ScriptedTurn(text: 'done'),
      ]);
      await loopFor(AgentTier.full).run('q').toList();

      final systems = provider.calls.map((c) => c.system).toSet();
      expect(systems, hasLength(1));
    });

    test('each turn appends only the new results', () async {
      provider.script([
        ScriptedTurn(toolCalls: [call('search', {'query': 'audit'})]),
        const ScriptedTurn(text: 'done'),
      ]);
      await loopFor(AgentTier.full).run('q').toList();

      final appended = provider.conversations.single.appendedPerTurn;
      expect(appended, hasLength(2));
      expect(appended[0].single, isA<TextBlock>());
      expect(appended[1].single, isA<ToolResultBlock>());
    });
  });

  group('all tool results arrive in one user message', () {
    test('two calls in a turn produce one appended message with two blocks',
        () async {
      // §2 is explicit about this. Two separate user messages would read to the
      // model as two separate turns and break the pairing with its own calls.
      provider.script([
        ScriptedTurn(
          toolCalls: [
            call('search', {'query': 'audit'}),
            call('search', {'query': 'runbook'}),
          ],
        ),
        const ScriptedTurn(text: 'done'),
      ]);
      await loopFor(AgentTier.full).run('q').toList();

      final second = provider.conversations.single.appendedPerTurn[1];
      expect(second, hasLength(2));
      expect(second.every((b) => b is ToolResultBlock), isTrue);
    });

    test('tools run sequentially, in the order the model asked', () async {
      provider.script([
        ScriptedTurn(
          toolCalls: [
            call('search', {'query': 'runbook'}),
            call('search', {'query': 'audit'}),
          ],
        ),
        const ScriptedTurn(text: 'done'),
      ]);
      final loop = loopFor(AgentTier.full);
      await loop.run('q').toList();

      expect(
        loop.lastRun.calls.map((c) => c.arguments['query']),
        ['runbook', 'audit'],
      );
    });
  });

  group('the synthesis fallback', () {
    test('fires when the model stops after tools without writing an answer',
        () async {
      // The reason this port exists. Weak local models routinely call a tool,
      // read the result, and stop.
      provider.script([
        ScriptedTurn(toolCalls: [call('search', {'query': 'audit'})]),
        const ScriptedTurn(),
        const ScriptedTurn(text: 'The audit closes Thursday.'),
      ]);

      final loop = loopFor(AgentTier.full);
      final events = await loop.run('q').toList();

      expect(
        events.whereType<AgentStatus>().map((e) => e.message),
        contains('Synthesizing answer…'),
      );
      expect(loop.lastRun.usedSynthesisFallback, isTrue);
      expect(loop.lastRun.answer, 'The audit closes Thursday.');
    });

    test('fires at most once', () async {
      // Guarded, or an empty-answering model loops until the cap producing
      // nothing.
      provider.script([
        ScriptedTurn(toolCalls: [call('search', {'query': 'a'})]),
        const ScriptedTurn(),
        const ScriptedTurn(),
      ]);

      final loop = loopFor(AgentTier.full);
      final events = await loop.run('q').toList();

      expect(
        events.whereType<AgentStatus>().where(
          (e) => e.message == 'Synthesizing answer…',
        ),
        hasLength(1),
      );
    });

    test('never fires when no tool was used', () async {
      // The model genuinely had nothing to find; nudging it to synthesize would
      // only invite a hallucination.
      provider.script([const ScriptedTurn()]);

      final loop = loopFor(AgentTier.full);
      final events = await loop.run('q').toList();

      expect(events.whereType<AgentStatus>(), isEmpty);
      expect(loop.lastRun.usedSynthesisFallback, isFalse);
      expect(loop.lastRun.iterations, 1);
    });
  });

  group('bounds and failures', () {
    test('the iteration cap holds and says so', () async {
      provider.script([
        for (var i = 0; i < 30; i++)
          ScriptedTurn(toolCalls: [call('search', {'query': 'q$i'})]),
      ]);

      final loop = loopFor(AgentTier.limited);
      final events = await loop.run('q').toList();

      expect(loop.lastRun.iterations, AgentTier.limited.maxIterations);
      expect(loop.lastRun.stopReason, AgentStopReason.iterationCap);
      expect(
        events.whereType<AgentStatus>().last.message,
        contains('Stopped after ${AgentTier.limited.maxIterations} steps'),
      );
    });

    test('a tool error is recovered from rather than fatal', () async {
      // The registry never throws; an error is text the model can read and act
      // on, and the loop must keep going so it can.
      provider.script([
        ScriptedTurn(toolCalls: [call('search', const {})]),
        const ScriptedTurn(text: 'Recovered.'),
      ]);

      final loop = loopFor(AgentTier.full);
      final events = await loop.run('q').toList();

      expect(events.whereType<AgentToolResult>().single.isError, isTrue);
      expect(loop.lastRun.calls.single.isError, isTrue);
      expect(loop.lastRun.answer, 'Recovered.');
      expect(loop.lastRun.stopReason, AgentStopReason.answered);
    });

    test('an unknown tool name is an error the model can read', () async {
      provider.script([
        ScriptedTurn(toolCalls: [call('find_file', {'q': 'x'})]),
        const ScriptedTurn(text: 'Recovered.'),
      ]);

      final loop = loopFor(AgentTier.full);
      final events = await loop.run('q').toList();

      expect(
        events.whereType<AgentToolResult>().single.output,
        contains('No tool named'),
      );
      expect(loop.lastRun.answer, 'Recovered.');
    });

    test('a provider failure ends the run with a readable error', () async {
      provider
        ..script([const ScriptedTurn(text: 'never reached')])
        ..error = StateError('engine died');

      final loop = loopFor(AgentTier.full);
      final events = await loop.run('q').toList();

      expect(events.whereType<AgentError>(), hasLength(1));
      expect(loop.lastRun.stopReason, AgentStopReason.failed);
    });

    test('a max-tokens stop says the answer was cut off', () async {
      provider.script([
        const ScriptedTurn(
          text: 'It was going well until',
          stopReason: LlmStopReason.maxTokens,
        ),
      ]);

      final loop = loopFor(AgentTier.full);
      final events = await loop.run('q').toList();

      expect(events.whereType<AgentError>().single.message, contains('cut off'));
      expect(loop.lastRun.stopReason, AgentStopReason.maxTokens);
    });
  });

  group('interruption', () {
    test('Stop abandons and keeps what was written', () async {
      final interrupter = AgentInterrupter()..stop();
      provider.script([const ScriptedTurn(text: 'never runs')]);

      final loop = loopFor(AgentTier.full);
      final events = await loop
          .run('q', interrupter: interrupter)
          .toList();

      expect(events.whereType<AgentStatus>().single.message, 'Stopped');
      expect(loop.lastRun.stopReason, AgentStopReason.stoppedByUser);
    });

    test('a recording starting jumps to synthesis rather than discarding work',
        () async {
      // Recording always wins — but an answer that has already done its
      // searching is worth the few seconds it takes to finish.
      provider.script([
        ScriptedTurn(toolCalls: [call('search', {'query': 'audit'})]),
        const ScriptedTurn(text: 'Wrapped up: the audit closes Thursday.'),
      ]);

      final interrupter = AgentInterrupter();
      final loop = loopFor(AgentTier.full);
      final events = <AgentEvent>[];

      await for (final event in loop.run('q', interrupter: interrupter)) {
        events.add(event);
        // Preempt as soon as the first tool result lands.
        if (event is AgentToolResult) interrupter.preempt();
      }

      expect(loop.lastRun.stopReason, AgentStopReason.preemptedByRecording);
      expect(loop.lastRun.answer, contains('Wrapped up'));
      expect(
        events.whereType<AgentStatus>().map((e) => e.message),
        contains('Recording started — wrapping up'),
      );
    });

    test('a preempt before any tool ran just stops', () async {
      // Nothing to synthesize from, so synthesizing would invent.
      final interrupter = AgentInterrupter()..preempt();
      provider.script([const ScriptedTurn(text: 'never runs')]);

      final loop = loopFor(AgentTier.full);
      final events = await loop.run('q', interrupter: interrupter).toList();

      expect(
        events.whereType<AgentStatus>().single.message,
        contains('recording started'),
      );
      expect(loop.lastRun.usedSynthesisFallback, isFalse);
    });
  });

  group('the tool-result taper', () {
    test('later results are capped harder than earlier ones', () async {
      // A flat budget overflows the window before the cap is reached, and the
      // eviction that follows drops the system block — which reads in an eval
      // as the model losing its tool discipline.
      provider.script([
        for (var i = 0; i < 6; i++)
          ScriptedTurn(toolCalls: [call('search', {'query': 'the'})]),
        const ScriptedTurn(text: 'done'),
      ]);

      final loop = loopFor(AgentTier.full);
      final events = await loop.run('q').toList();
      final results = events.whereType<AgentToolResult>().toList();

      expect(results.length, greaterThan(AgentTier.generousResults));
      expect(
        results.last.output.length,
        lessThanOrEqualTo(AgentTier.full.lateResultChars + 64),
      );
      expect(
        AgentTier.full.lateResultChars,
        lessThan(AgentTier.full.earlyResultChars),
      );
    });

    test('a truncated result says it was truncated', () async {
      // A silently truncated grep result reads to the model as a complete one,
      // and it will report confidently that nothing else matched.
      final loop = AgentLoop(
        provider: provider,
        registry: registry,
        tier: AgentTier.limited,
      );
      provider.script([
        for (var i = 0; i < 4; i++)
          ScriptedTurn(toolCalls: [call('search', {'query': 'the'})]),
        const ScriptedTurn(text: 'done'),
      ]);

      final events = await loop.run('q').toList();
      final truncated = events
          .whereType<AgentToolResult>()
          .where((r) => r.output.contains('truncated'));
      expect(truncated, isNotEmpty);
    });
  });

  group('a model that says nothing', () {
    test('is let go of when the user stops, and not at its next word',
        () async {
      // A server reading a long prompt sends nothing for minutes.
      final silent = _SilentProvider();
      final loop = AgentLoop(
        provider: silent,
        registry: registry,
        tier: AgentTier.full,
        onlineWriter: 'm ON h',
      );
      final interrupter = AgentInterrupter();
      final events = <AgentEvent>[];
      final over = Completer<void>();
      loop
          .run('q', interrupter: interrupter)
          .listen(events.add, onDone: over.complete);
      await silent.asked.future;

      interrupter.stop();
      await over.future.timeout(const Duration(seconds: 5));

      expect(silent.wasLetGo, isTrue);
      expect((events.single as AgentStatus).message, 'Stopped');
      expect(loop.lastRun.stopReason, AgentStopReason.stoppedByUser);
    });
  });

  group('a failure', () {
    test('that was written for the user is shown as it is', () async {
      provider.error = const AppFailure(
        FailureKind.networkUnavailable,
        'studio.local did not answer.',
        cause: 'errno 61',
      );
      final events = await loopFor(AgentTier.full).run('q').toList();
      expect(
        (events.single as AgentError).message,
        'studio.local did not answer.',
      );
    });
  });

  group('the run record matches what the UI saw', () {
    test('same calls, same order, same count', () async {
      // Two consumers, one source. If the harness reassembled the record from
      // the stream it would hold a second copy of the loop's state, free to
      // drift from the one the user was shown.
      provider.script([
        ScriptedTurn(
          toolCalls: [
            call('search', {'query': 'a'}),
            call('read_file', {'path': '/recordings/2026-07-21/platform-sync.md'}),
          ],
        ),
        const ScriptedTurn(text: 'done'),
      ]);

      final loop = loopFor(AgentTier.full);
      final events = await loop.run('q').toList();

      expect(
        loop.lastRun.calls.map((c) => c.name).toList(),
        events.whereType<AgentToolCall>().map((e) => e.name).toList(),
      );
    });

    test('timings are recorded', () async {
      provider.script([const ScriptedTurn(text: 'answer')]);
      final loop = loopFor(AgentTier.full);
      await loop.run('q').toList();

      expect(loop.lastRun.timeToFirstToken, isNotNull);
      expect(loop.lastRun.wallClock, greaterThanOrEqualTo(Duration.zero));
    });
  });

  group('tiers', () {
    test('the limited tier offers fewer tools', () {
      expect(AgentTier.limited.toolNames, {'search', 'read_file'});
    });

    test('the limited prompt omits the tools it does not have', () {
      final limited = agentSystemPrompt(AgentTier.limited);
      expect(limited, isNot(contains('- grep')));
      expect(limited, isNot(contains('- list_dir')));
      expect(agentSystemPrompt(AgentTier.full), contains('- grep'));
    });

    test('the prompt is deterministic', () {
      // Byte-identical across calls, or it is never found in the API's cache.
      expect(
        agentSystemPrompt(AgentTier.full),
        agentSystemPrompt(AgentTier.full),
      );
    });

    test('the prompt teaches reformulation, which is the loop\'s whole edge',
        () {
      // Measured paraphrase recall is 13%. Without this instruction a small
      // model searches once, finds nothing, and gives up — and the loop has no
      // advantage over a single retrieval at all.
      //
      // Whitespace is normalized before matching: the prompt is hard-wrapped,
      // so a phrase that reads as contiguous prose is not a contiguous
      // substring, and asserting on the raw text would break every time the
      // paragraph is re-wrapped rather than when the meaning changes.
      final prompt = agentSystemPrompt(
        AgentTier.full,
      ).replaceAll(RegExp(r'\s+'), ' ');

      expect(prompt, contains('search again'));
      expect(prompt, contains('said out loud'));
      expect(prompt, contains('rehearsal'), reason: 'a worked example helps');
    });
  });

  group('the context budget closes', () {
    test('at 8192 and at 4096', () async {
      // The arithmetic holds at both, so neither tier depends on a model
      // forgiving an overrun.
      for (final tier in [AgentTier.full, AgentTier.limited]) {
        final systemChars = agentSystemPrompt(tier).length + 800;
        expect(
          tier.fits(systemChars: systemChars),
          isTrue,
          reason:
              '${tier.id}: ${tier.estimatedPeakTokens(systemChars: systemChars, answerTokens: 512)} '
              'tokens exceeds ${tier.contextTokens}',
        );
      }
    });

    test('a flat un-tapered budget would not fit, which is why it tapers', () {
      // The counterfactual, so the taper's existence is justified by arithmetic
      // rather than by assertion.
      const flatChars = 4000;
      final flat = AgentTier.full.maxIterations * flatChars / 4;
      expect(flat, greaterThan(AgentTier.full.contextTokens));
    });
  });
}

/// An online model that takes the question and never says a word.
class _SilentProvider implements LlmProvider, LlmConversation {
  final asked = Completer<void>();
  bool wasLetGo = false;

  @override
  String get modelId => 'silent';

  @override
  bool get isLocal => false;

  @override
  Future<LlmConversation> startConversation({
    required String system,
    List<ToolSpec> tools = const [],
  }) async => this;

  @override
  Stream<LlmEvent> turn({
    List<ContentBlock> appended = const [],
    int maxTokens = 512,
  }) {
    return Stream.multi((listener) {
      asked.complete();
      listener.onCancel = () => wasLetGo = true;
    });
  }

  @override
  Stream<LlmEvent> stream({
    required String system,
    required List<LlmMessage> messages,
    List<ToolSpec> tools = const [],
    int maxTokens = 512,
  }) => turn();

  @override
  Future<void> dispose() async {}
}
