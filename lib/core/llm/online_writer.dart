/// The online model as a summary uses it: one instruction, one text, one reply.
///
/// Ask holds a conversation with tools over the same [LlmProvider]. What writes
/// a summary, or reads a recording for its people and topics, needs neither.
library;

import '../result.dart';
import 'llm_input_too_long.dart';
import 'llm_provider.dart';

class OnlineWriter {
  const OnlineWriter({
    required this._model,
    required this.recipient,
    required this.contextTokens,
  });

  final LlmProvider _model;

  /// Who is sent the text, as `OnlineRoute.recipient` names it. Kept with what
  /// it writes.
  final String recipient;

  /// How much it is taken to read at once, reply included.
  final int contextTokens;

  String get modelId => _model.modelId;

  /// Whether [now], asked for again before the next request, is still this
  /// model at this place. Null is that it may not be used any more.
  bool isStill(OnlineWriter? now) =>
      now?.recipient == recipient && now?.modelId == modelId;

  /// Room for a reply and for the thinking before it. Models think unasked, and
  /// that counts against the same limit: the few hundred tokens a summary takes
  /// on the phone would be gone before its first word. Nothing is spent that is
  /// not written.
  static const int replyTokens = 16000;

  /// The reply to [input]. Never throws what went wrong at the other end.
  Future<Result<String>> reply({
    required String system,
    required String input,
  }) async {
    final text = StringBuffer();
    try {
      await for (final event in _model.stream(
        system: system,
        messages: [LlmMessage.text(LlmRole.user, input)],
        maxTokens: replyTokens,
      )) {
        switch (event) {
          case LlmTextDelta(text: final delta):
            text.write(delta);
          case LlmStop(reason: LlmStopReason.maxTokens)
              when '$text'.trim().isEmpty:
            return Err(
              AppFailure(
                FailureKind.engineFailed,
                '$recipient reached its length limit before it wrote '
                'anything. Try again, or choose another model in Settings, '
                'under Ask.',
              ),
            );
          case LlmToolUse() || LlmStop():
            break;
        }
      }
      return Ok('$text');
    } on LlmInputTooLong {
      // Without the words, which are about a question.
      return const Err(LlmInputTooLong());
    } on AppFailure catch (failure) {
      return Err(failure);
    }
  }
}
