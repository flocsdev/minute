import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/llm/llm_input_too_long.dart';
import 'package:minute/core/llm/llm_provider.dart';
import 'package:minute/core/llm/online_writer.dart';
import 'package:minute/core/result.dart';

import '../../support/online_model.dart';

void main() {
  late FakeOnlineModel model;
  setUp(() => model = FakeOnlineModel(replies: ['The audit closes.']));

  OnlineWriter writer({String recipient = 'OpenAI'}) =>
      OnlineWriter(model: model, recipient: recipient, contextTokens: 64000);

  Future<Result<String>> reply() =>
      writer().reply(system: 'Summarize.', input: 'So. The audit closes.');

  test('is one turn, with room to think before it writes', () async {
    expect((await reply()).valueOrNull, 'The audit closes.');
    expect(model.requests.single, (
      system: 'Summarize.',
      input: 'So. The audit closes.',
      maxTokens: OnlineWriter.replyTokens,
    ));
  });

  test(
    'a reply cut off at the limit is kept, and none at all says why',
    () async {
      model.stopReason = LlmStopReason.maxTokens;
      expect((await reply()).valueOrNull, 'The audit closes.');
      expect(
        (await reply()).failureOrNull?.message,
        startsWith('OpenAI reached its length limit before it wrote anything.'),
      );
    },
  );

  test('an empty reply is one: there may be nobody to name', () async {
    model.replies = [];
    expect((await reply()).valueOrNull, isEmpty);
  });

  test('gives back what went wrong', () async {
    model.failure = const AppFailure(FailureKind.networkUnavailable, 'No.');
    expect((await reply()).failureOrNull, model.failure);
  });

  test('a text that is too long is not called a question', () async {
    model.maxInputChars = 3;
    final failure = (await reply()).failureOrNull;
    expect(failure, isA<LlmInputTooLong>());
    expect(
      failure?.message,
      'This is too long for the model to read in one go.',
    );
  });

  test('is still itself for the same model at the same place', () {
    expect(writer().isStill(writer()), isTrue);
    expect(writer().isStill(writer(recipient: 'OpenRouter')), isFalse);
    expect(writer().isStill(null), isFalse);
  });
}
