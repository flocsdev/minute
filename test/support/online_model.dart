import 'package:minute/core/llm/llm_input_too_long.dart';
import 'package:minute/core/llm/llm_provider.dart';
import 'package:minute/core/llm/online_writer.dart';
import 'package:minute/core/result.dart';

/// The online model, without a network: what it was sent, and what it says.
class FakeOnlineModel implements LlmProvider {
  FakeOnlineModel({this.replies = const [], this.modelId = 'gpt-5.1'});

  /// What it says, in order. Nothing once they run out.
  List<String> replies;

  /// Thrown instead, for as long as it is set.
  AppFailure? failure;

  /// Longer texts are refused, as by a model that reads less.
  int? maxInputChars;

  LlmStopReason stopReason = LlmStopReason.endTurn;

  /// Called with every request, before it is answered.
  void Function()? onRequest;

  final List<({String system, String input, int maxTokens})> requests = [];

  @override
  final String modelId;

  @override
  bool get isLocal => false;

  @override
  Stream<LlmEvent> stream({
    required String system,
    required List<LlmMessage> messages,
    List<ToolSpec> tools = const [],
    int maxTokens = 512,
  }) async* {
    final input = messages.single.text;
    requests.add((system: system, input: input, maxTokens: maxTokens));
    onRequest?.call();
    if (failure case final failure?) throw failure;
    if (maxInputChars case final max? when input.length > max) {
      throw const LlmInputTooLong('The question is too long for it.');
    }
    if (replies.isNotEmpty) {
      final reply = replies.first;
      replies = replies.sublist(1);
      // In two, as a stream arrives.
      yield LlmTextDelta(reply.substring(0, reply.length ~/ 2));
      yield LlmTextDelta(reply.substring(reply.length ~/ 2));
    }
    yield LlmStop(reason: stopReason);
  }

  @override
  Future<LlmConversation> startConversation({
    required String system,
    List<ToolSpec> tools = const [],
  }) => throw UnsupportedError('Nothing here holds a conversation.');
}

/// The setting, and the provider it stands for, as the services ask for them.
class FakeOnlineSetup {
  FakeOnlineSetup(this.model, {this.isOn = true});

  final FakeOnlineModel model;

  /// *Online summaries*.
  bool isOn;

  /// Whether the provider can be used at all.
  bool isComplete = true;

  String recipient = 'OpenAI';
  int contextTokens = 64000;

  /// A `FindOnlineWriter`.
  Future<OnlineWriter?> find({required bool asked}) async =>
      isComplete && (isOn || asked)
      ? OnlineWriter(
          model: model,
          recipient: recipient,
          contextTokens: contextTokens,
        )
      : null;
}
