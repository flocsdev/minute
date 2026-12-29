/// The provider-neutral language-model interface.
///
/// One shape for very different things: a model running on the phone, the
/// Anthropic API, and any server that speaks the OpenAI API. Ask is written
/// against this and nothing else.
///
/// Deliberately free of Flutter, Riverpod and drift.
library;

import 'dart:convert';

/// Who produced a message.
///
/// There is no `tool` role: tool results come back as [ToolResultBlock]s inside
/// a [LlmRole.user] message, all of one round's results in a single message.
/// That is the shape the ported agent loop expects
/// (`docs/eng/06-ported-logic.md` §2) and both wire formats render it.
enum LlmRole { system, user, assistant }

/// One piece of a message.
sealed class ContentBlock {
  const ContentBlock();
}

/// Prose.
final class TextBlock extends ContentBlock {
  const TextBlock(this.text);

  final String text;

  @override
  bool operator ==(Object other) => other is TextBlock && other.text == text;

  @override
  int get hashCode => text.hashCode;

  @override
  String toString() => 'TextBlock(${jsonEncode(text)})';
}

/// The model asking for a tool to run.
final class ToolUseBlock extends ContentBlock {
  const ToolUseBlock({
    required this.id,
    required this.name,
    required this.input,
  });

  /// Correlates this call with its [ToolResultBlock].
  final String id;

  final String name;
  final Map<String, Object?> input;

  @override
  bool operator ==(Object other) =>
      other is ToolUseBlock &&
      other.id == id &&
      other.name == name &&
      jsonEncode(other.input) == jsonEncode(input);

  @override
  int get hashCode => Object.hash(id, name, jsonEncode(input));

  @override
  String toString() => 'ToolUseBlock($id, $name, ${jsonEncode(input)})';
}

/// What the tool returned.
final class ToolResultBlock extends ContentBlock {
  const ToolResultBlock({
    required this.toolUseId,
    required this.output,
    this.isError = false,
  });

  final String toolUseId;
  final String output;

  /// A tool that failed still returns a result. It never throws into the loop —
  /// the model is better at recovering from "ERROR: no such path" than the loop
  /// is at deciding what to do with an exception.
  final bool isError;

  @override
  bool operator ==(Object other) =>
      other is ToolResultBlock &&
      other.toolUseId == toolUseId &&
      other.output == output &&
      other.isError == isError;

  @override
  int get hashCode => Object.hash(toolUseId, output, isError);

  @override
  String toString() => 'ToolResultBlock($toolUseId, error: $isError)';
}

/// One turn.
class LlmMessage {
  const LlmMessage({required this.role, required this.blocks});

  LlmMessage.text(this.role, String text) : blocks = [TextBlock(text)];

  final LlmRole role;
  final List<ContentBlock> blocks;

  /// The concatenated prose, ignoring tool blocks.
  String get text => blocks.whereType<TextBlock>().map((b) => b.text).join();

  @override
  String toString() => 'LlmMessage(${role.name}, ${blocks.length} blocks)';
}

/// A tool the model may call.
class ToolSpec {
  const ToolSpec({
    required this.name,
    required this.description,
    required this.parameters,
  });

  final String name;
  final String description;

  /// JSON Schema for the arguments object.
  final Map<String, Object?> parameters;

  Map<String, Object?> toJson() => {
    'name': name,
    'description': description,
    'parameters': parameters,
  };
}

/// Why generation ended.
enum LlmStopReason {
  /// The model finished its turn.
  endTurn,

  /// The model emitted at least one tool call.
  toolUse,

  /// The token budget ran out mid-answer.
  maxTokens,

  /// The caller cancelled.
  cancelled,
}

/// Token accounting.
///
/// Nothing in the UI shows it: on the local tier there is no price attached,
/// and a number would read like a bill.
class LlmUsage {
  const LlmUsage({this.inputTokens = 0, this.outputTokens = 0});

  final int inputTokens;
  final int outputTokens;

  bool get isEmpty => inputTokens == 0 && outputTokens == 0;

  LlmUsage operator +(LlmUsage other) => LlmUsage(
    inputTokens: inputTokens + other.inputTokens,
    outputTokens: outputTokens + other.outputTokens,
  );
}

/// One event from a streaming generation.
sealed class LlmEvent {
  const LlmEvent();
}

/// A fragment of the answer.
final class LlmTextDelta extends LlmEvent {
  const LlmTextDelta(this.text);

  final String text;

  @override
  String toString() => 'LlmTextDelta(${jsonEncode(text)})';
}

/// A completed tool call.
final class LlmToolUse extends LlmEvent {
  const LlmToolUse(this.block);

  final ToolUseBlock block;

  @override
  String toString() => 'LlmToolUse(${block.name})';
}

/// The end of the turn. Exactly one of these closes every successful stream.
final class LlmStop extends LlmEvent {
  const LlmStop({required this.reason, this.usage = const LlmUsage()});

  final LlmStopReason reason;
  final LlmUsage usage;

  @override
  String toString() => 'LlmStop(${reason.name})';
}

/// One multi-turn exchange with tools: what the agent loop runs over.
///
/// The caller hands over only what is new each turn and the conversation keeps
/// the rest. Only the online routes have one
/// (docs/eng/16-litert-lm-plan.md, D3).
abstract interface class LlmConversation {
  /// Streams one assistant turn after appending [appended] as a user message.
  Stream<LlmEvent> turn({
    List<ContentBlock> appended = const [],
    int maxTokens = 512,
  });

  Future<void> dispose();
}

/// A language model that can be streamed.
///
/// Implementations must not throw into the stream for ordinary failures — a
/// tool that could not be parsed is something the caller recovers from. Genuine
/// faults (no model loaded, an input too long for the window) do surface as
/// stream errors.
abstract interface class LlmProvider {
  /// Identifies the model behind this provider — written to
  /// `recordings.llmModelId` so a transcript records what cleaned it.
  String get modelId;

  /// True when nothing leaves the device. The settings screen states this as a
  /// fact rather than a promise.
  bool get isLocal;

  Stream<LlmEvent> stream({
    required String system,
    required List<LlmMessage> messages,
    List<ToolSpec> tools = const [],
    int maxTokens = 512,
  });

  /// Opens a multi-turn exchange.
  ///
  /// [system] and [tools] are fixed for the life of the conversation and must
  /// be byte-identical across turns: they are what the API caches, and one
  /// changing byte is a miss. That is why nothing that varies (a date, a step
  /// counter) belongs in the system block.
  ///
  /// Throws an [UnsupportedError] on a tier without tool calling.
  Future<LlmConversation> startConversation({
    required String system,
    List<ToolSpec> tools = const [],
  });
}
