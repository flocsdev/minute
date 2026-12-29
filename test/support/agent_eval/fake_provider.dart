/// A scriptable `LlmProvider`, for the arms that run in CI.
///
/// The fakes in `test/support/llm_fakes.dart` sit at the *session* seam, where
/// the services talk to a local model. This one sits at the `LlmProvider` seam,
/// which is where the agent loop and the RAG baselines talk.
///
/// It is **not a comparison arm.** A scripted model returns what it was
/// scripted to return, so measuring it measures the script. Its two jobs are
/// exercising loop mechanics deterministically, and proving the grader scores a
/// known-good run correctly.
// `FakeLlmConversation` takes a named `provider:` parameter backed by a private
// field, so the call site does not have to write `_provider:`.
// ignore_for_file: prefer_initializing_formals
library;

import 'package:minute/core/llm/llm_provider.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart'
    show LlmInputTooLong;

/// One scripted turn: some prose, and optionally some tool calls.
class ScriptedTurn {
  const ScriptedTurn({
    this.text = '',
    this.toolCalls = const [],
    this.stopReason,
  });

  /// Emitted as deltas, split on spaces so a consumer that assembles tokens is
  /// exercised rather than handed the whole string at once.
  final String text;

  final List<({String name, Map<String, Object?> input})> toolCalls;

  /// Defaults to `toolUse` when the turn calls tools, `endTurn` otherwise.
  final LlmStopReason? stopReason;
}

class FakeLlmProvider implements LlmProvider {
  FakeLlmProvider({List<ScriptedTurn> turns = const [], this.modelId = 'fake'})
    : _turns = List.of(turns);

  final List<ScriptedTurn> _turns;
  var _index = 0;

  @override
  final String modelId;

  @override
  bool get isLocal => true;

  /// Every call, so a test can assert what the loop asked for — the system
  /// prompt it sent, the tools it offered, and how the conversation grew.
  final List<({String system, List<LlmMessage> messages, List<ToolSpec> tools})>
  calls = [];

  /// Set to make the next `stream` fail, for the loop's error path.
  Object? error;

  /// Refuses a longer last message, as a local model with a full window does.
  int? maxInputChars;

  int get turnsConsumed => _index;

  void script(List<ScriptedTurn> turns) {
    _turns
      ..clear()
      ..addAll(turns);
    _index = 0;
  }

  @override
  Stream<LlmEvent> stream({
    required String system,
    required List<LlmMessage> messages,
    List<ToolSpec> tools = const [],
    int maxTokens = 512,
  }) async* {
    calls.add((system: system, messages: List.of(messages), tools: tools));

    if (error case final failure?) {
      error = null;
      throw failure;
    }
    if (maxInputChars case final limit?
        when messages.last.text.length > limit) {
      throw const LlmInputTooLong();
    }

    // Running out of script is a silent no-op turn rather than an exception:
    // that is what a model with nothing left to say looks like, and the loop
    // has to survive it.
    final turn = _index < _turns.length
        ? _turns[_index++]
        : const ScriptedTurn();

    for (final word in _fragments(turn.text)) {
      yield LlmTextDelta(word);
    }

    var callIndex = 0;
    for (final call in turn.toolCalls) {
      yield LlmToolUse(
        ToolUseBlock(
          id: 'call_${callIndex++}',
          name: call.name,
          input: call.input,
        ),
      );
    }

    yield LlmStop(
      reason: turn.stopReason ??
          (turn.toolCalls.isEmpty
              ? LlmStopReason.endTurn
              : LlmStopReason.toolUse),
    );
  }

  @override
  Future<LlmConversation> startConversation({
    required String system,
    List<ToolSpec> tools = const [],
  }) async {
    final conversation = FakeLlmConversation(
      provider: this,
      system: system,
      tools: tools,
    );
    conversations.add(conversation);
    return conversation;
  }

  /// Every conversation opened, so a test can read what each turn appended.
  final List<FakeLlmConversation> conversations = [];

  /// Splits on spaces, keeping them, so reassembling the deltas reproduces the
  /// original exactly. A consumer that drops or doubles a separator shows up
  /// here rather than as a mangled answer in a device run.
  static Iterable<String> _fragments(String text) sync* {
    if (text.isEmpty) return;
    final parts = text.split(' ');
    for (final (index, part) in parts.indexed) {
      yield index == parts.length - 1 ? part : '$part ';
    }
  }
}

/// A conversation that records exactly what each turn appended.
///
/// The rule — turn *n* hands over only what is new — has no observable effect
/// on the events a conversation returns. Recording the appended blocks per turn
/// makes it checkable in CI.
class FakeLlmConversation implements LlmConversation {
  FakeLlmConversation({
    required FakeLlmProvider provider,
    required this.system,
    this.tools = const [],
  }) : _provider = provider;

  final FakeLlmProvider _provider;

  /// Captured so a test can assert it never changes between turns. A stray date
  /// or step counter here is a cache miss on every iteration.
  final String system;
  final List<ToolSpec> tools;

  /// What each turn was given, in order. Turn 0 is the opening question; every
  /// later entry must be just that iteration's new tool results.
  final List<List<ContentBlock>> appendedPerTurn = [];

  bool disposed = false;

  @override
  Stream<LlmEvent> turn({
    List<ContentBlock> appended = const [],
    int maxTokens = 512,
  }) {
    appendedPerTurn.add(List.of(appended));
    return _provider.stream(
      system: system,
      // The fake provider records calls for inspection; the message list it is
      // handed here is only the delta, which is the whole point.
      messages: [LlmMessage(role: LlmRole.user, blocks: appended)],
      tools: tools,
      maxTokens: maxTokens,
    );
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}
