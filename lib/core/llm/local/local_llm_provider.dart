/// [LlmProvider] over the model running on this device.
///
/// One session per [stream] call, closed when the call ends. A provider that
/// kept state between unrelated calls would leak one conversation into the
/// next; the services that want one session for many inputs open it themselves.
library;

import 'dart:async';

import '../llm_provider.dart';
import 'local_llm_runtime.dart';

/// Tool calling is the online routes' alone (docs/eng/16-litert-lm-plan.md,
/// D3): the local route is one search and one answer (`ArchiveAnswerer`).
UnsupportedError localToolsUnsupported(String what) => UnsupportedError(
  '$what is not available on the local tier '
  '(docs/eng/16-litert-lm-plan.md, D3)',
);

class LocalLlmProvider implements LlmProvider {
  LocalLlmProvider({required this.modelId, required this.host});

  final LlmEngineHost host;

  @override
  final String modelId;

  @override
  bool get isLocal => true;

  @override
  Future<LlmConversation> startConversation({
    required String system,
    List<ToolSpec> tools = const [],
  }) async => throw localToolsUnsupported('A tool-calling conversation');

  @override
  Stream<LlmEvent> stream({
    required String system,
    required List<LlmMessage> messages,
    List<ToolSpec> tools = const [],
    int maxTokens = 512,
  }) async* {
    if (tools.isNotEmpty) throw localToolsUnsupported('Tool calling');
    final (:history, :input) = _split(messages);

    final session = await host.createSession(system: system, history: history);
    try {
      await for (final text in session.complete(input, maxTokens: maxTokens)) {
        if (text.isNotEmpty) yield LlmTextDelta(text);
      }

      final timing = session.lastTiming;
      yield LlmStop(
        reason: timing?.reachedLimit ?? false
            ? LlmStopReason.maxTokens
            : LlmStopReason.endTurn,
        usage: LlmUsage(
          inputTokens: timing?.promptTokens ?? 0,
          outputTokens: timing?.tokens ?? 0,
        ),
      );
    } finally {
      await session.dispose();
    }
  }

  /// The finished exchanges, and the user turn still to be answered.
  ///
  /// Neighbouring messages from one side are one turn: the engine replays
  /// strictly alternating turns.
  static ({List<LlmExchange> history, String input}) _split(
    List<LlmMessage> messages,
  ) {
    final history = <LlmExchange>[];
    final asked = <String>[];
    final replied = <String>[];

    void close() {
      if (replied.isEmpty) return;
      history.add(
        LlmExchange(user: asked.join('\n\n'), reply: replied.join('\n\n')),
      );
      asked.clear();
      replied.clear();
    }

    for (final message in messages) {
      if (message.blocks.any((block) => block is! TextBlock)) {
        throw localToolsUnsupported('A message with tool calls');
      }
      switch (message.role) {
        case LlmRole.user:
          close();
          asked.add(message.text);
        case LlmRole.assistant when asked.isNotEmpty:
          replied.add(message.text);
        case LlmRole.assistant || LlmRole.system:
          throw ArgumentError.value(
            message.role,
            'messages',
            'the first turn must be the user\'s, and instructions go in system',
          );
      }
    }
    if (asked.isEmpty || replied.isNotEmpty) {
      throw ArgumentError.value(messages, 'messages', 'must end with the user');
    }
    return (history: history, input: asked.join('\n\n'));
  }
}
