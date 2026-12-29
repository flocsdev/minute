/// The local provider: messages in, `LlmEvent`s out.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/llm/llm_provider.dart';
import 'package:minute/core/llm/local/local_llm_provider.dart';

import '../../support/llm_fakes.dart';

void main() {
  late FakeLlmEngineHost host;
  late LocalLlmProvider provider;

  setUp(() {
    host = FakeLlmEngineHost();
    provider = LocalLlmProvider(modelId: 'test-llm', host: host);
  });

  Stream<LlmEvent> ask(List<LlmMessage> messages, {int maxTokens = 512}) =>
      provider.stream(
        system: 'You answer questions about the archive.',
        messages: messages,
        maxTokens: maxTokens,
      );

  Future<List<LlmEvent>> run() => ask([
    LlmMessage.text(LlmRole.user, 'When does the audit close?'),
  ]).toList();

  test('identifies itself and says it is local', () {
    expect(provider.modelId, 'test-llm');
    expect(provider.isLocal, isTrue);
  });

  test('streams text, then exactly one stop', () async {
    host.sessionReplies = [
      const ScriptedReply(['The audit ', '', 'closes on ', 'the 23rd.']),
    ];

    final events = await run();

    expect(events.whereType<LlmTextDelta>().map((e) => e.text), [
      'The audit ',
      'closes on ',
      'the 23rd.',
    ]);
    expect(events.whereType<LlmStop>(), hasLength(1));
    final stop = events.last as LlmStop;
    expect(stop.reason, LlmStopReason.endTurn);
    expect(stop.usage.inputTokens, 'When does the audit close?'.length);
    expect(stop.usage.outputTokens, 4);
  });

  test('passes the instructions, the question and the cap through', () async {
    await ask([
      LlmMessage.text(LlmRole.user, 'When?'),
    ], maxTokens: 400).drain<void>();

    final session = host.sessions.single;
    expect(session.system, 'You answer questions about the archive.');
    expect(session.history, isEmpty);
    expect(session.jsonSchema, isNull);
    expect(session.turns, [(input: 'When?', maxTokens: 400)]);
  });

  test('reports maxTokens rather than pretending the turn ended', () async {
    host.sessionReplies = [
      const ScriptedReply(['A very long answer that got'], reachedLimit: true),
    ];

    expect(((await run()).last as LlmStop).reason, LlmStopReason.maxTokens);
  });

  group('earlier turns', () {
    test('reach the model as finished exchanges', () async {
      await ask([
        LlmMessage.text(LlmRole.user, 'Who owns the audit?'),
        LlmMessage.text(LlmRole.assistant, 'Maya.'),
        LlmMessage.text(LlmRole.user, 'Since when?'),
        LlmMessage.text(LlmRole.assistant, 'March.'),
        LlmMessage.text(LlmRole.user, 'And before her?'),
      ]).drain<void>();

      final session = host.sessions.single;
      expect(session.history.map((turn) => (turn.user, turn.reply)), [
        ('Who owns the audit?', 'Maya.'),
        ('Since when?', 'March.'),
      ]);
      expect(session.inputs, ['And before her?']);
    });

    test('neighbours from one side are one turn', () async {
      await ask([
        LlmMessage.text(LlmRole.user, 'a'),
        LlmMessage.text(LlmRole.user, 'b'),
        LlmMessage.text(LlmRole.assistant, 'c'),
        LlmMessage.text(LlmRole.assistant, 'd'),
        LlmMessage.text(LlmRole.user, 'e'),
        LlmMessage.text(LlmRole.user, 'f'),
      ]).drain<void>();

      final session = host.sessions.single;
      expect(session.history.single.user, 'a\n\nb');
      expect(session.history.single.reply, 'c\n\nd');
      expect(session.inputs, ['e\n\nf']);
    });

    test('a list the engine cannot replay is refused', () async {
      final user = LlmMessage.text(LlmRole.user, 'a');
      final model = LlmMessage.text(LlmRole.assistant, 'b');
      for (final messages in <List<LlmMessage>>[
        [],
        [model, user],
        [user, model],
        [LlmMessage.text(LlmRole.system, 's'), user],
      ]) {
        await expectLater(ask(messages), emitsError(isArgumentError));
      }
      expect(host.sessions, isEmpty);
    });
  });

  group('tools', () {
    test('offered on a turn are refused, naming the decision', () async {
      const tool = ToolSpec(name: 'search', description: '', parameters: {});
      await expectLater(
        provider.stream(
          system: 's',
          messages: [LlmMessage.text(LlmRole.user, 'q')],
          tools: const [tool],
        ),
        emitsError(
          isUnsupportedError.having((e) => '$e', 'message', contains('D3')),
        ),
      );
      expect(host.sessions, isEmpty);
    });

    test('there is no tool-calling conversation', () async {
      await expectLater(
        provider.startConversation(system: 's'),
        throwsA(
          isUnsupportedError.having((e) => '$e', 'message', contains('D3')),
        ),
      );
    });

    test('a history with tool calls is refused, not quietly trimmed', () async {
      await expectLater(
        ask([
          const LlmMessage(
            role: LlmRole.user,
            blocks: [ToolResultBlock(toolUseId: 'x', output: 'y')],
          ),
        ]),
        emitsError(isUnsupportedError),
      );
    });
  });

  group('the session is closed', () {
    test('when the stream completes', () async {
      host.sessionReplies = [ScriptedReply.whole('Done.')];
      await run();
      expect(host.sessions.single.disposed, isTrue);
    });

    test('when generation fails, and the failure is passed on', () async {
      host.generateError = StateError('decode failed');
      await expectLater(run(), throwsStateError);
      expect(host.sessions.single.disposed, isTrue);
    });

    test(
      'when the listener stops reading, which also stops the turn',
      () async {
        host.sessionReplies = [
          const ScriptedReply(['one', 'two', 'three']),
        ];

        final first = await ask([LlmMessage.text(LlmRole.user, 'q')]).first;

        expect((first as LlmTextDelta).text, 'one');
        expect(host.sessions.single.cancelled, 1);
        expect(host.sessions.single.disposed, isTrue);
      },
    );
  });
}
