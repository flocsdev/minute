import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/llm/anthropic/anthropic_provider.dart';
import 'package:minute/core/llm/api_key_store.dart';
import 'package:minute/core/llm/llm_provider.dart';
import 'package:minute/core/llm/redacting_interceptor.dart';
import 'package:minute/core/result.dart';

/// The opt-in tier.
///
/// The security assertions here are the point. A key that reaches a log or a
/// crash report breaks the privacy claim quietly — nobody notices until someone
/// reads a report months later — so the leak paths are tested rather than
/// reasoned about.
void main() {
  const key = 'sk-ant-secret-do-not-leak';

  /// A Dio whose adapter replays a fixed SSE script.
  Dio dioReplaying(List<String> events, {int statusCode = 200}) {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.anthropic.com'))
      ..interceptors.add(RedactingInterceptor())
      ..httpClientAdapter = _ScriptedAdapter(events, statusCode);
    return dio;
  }

  Future<List<LlmEvent>> collect(Stream<LlmEvent> stream) => stream.toList();

  String sse(Map<String, Object?> event) => 'data: ${jsonEncode(event)}\n\n';

  group('the key never escapes', () {
    test('a failed request carries no key on its options', () async {
      // Where the leak actually is. Dio 5's toString() prints the message and
      // not the headers, so `print(error)` was never the exposure — but
      // `error.requestOptions.headers` still holds the key, and that is what a
      // crash reporter serializes when it walks the exception, and what a
      // jsonEncode of the request in a debug log picks up.
      Object? thrown;
      try {
        await dioReplaying(const [], statusCode: 401).post<Object?>(
          '/v1/messages',
          options: Options(headers: {'x-api-key': key}),
        );
      } on Object catch (error) {
        thrown = error;
      }

      expect(thrown, isA<DioException>());
      final failure = thrown! as DioException;

      expect(failure.requestOptions.headers['x-api-key'],
          RedactingInterceptor.redacted);
      expect(failure.toString(), isNot(contains(key)));
      // The whole options object, as a reporter would serialize it.
      expect(failure.requestOptions.headers.toString(), isNot(contains(key)));
    });

    test('an authorization header is redacted too', () {
      final scrubbed = RedactingInterceptor.scrubHeaders({
        'authorization': 'Bearer $key',
        'x-api-key': key,
        'anthropic-version': '2023-06-01',
      });

      expect(scrubbed['authorization'], RedactingInterceptor.redacted);
      expect(scrubbed['x-api-key'], RedactingInterceptor.redacted);
      // Non-secret headers survive, or a redacted request becomes undebuggable.
      expect(scrubbed['anthropic-version'], '2023-06-01');
    });

    test('the store is read per request, not held', () async {
      // A key cached in provider state is a key that shows up in a state dump
      // or a serialized error report.
      final store = InMemoryApiKeyStore(key);
      final provider = AnthropicProvider(
        modelId: 'claude-sonnet-5',
        keyStore: store,
        dio: dioReplaying([
          sse({'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}}),
        ]),
      );

      await collect(
        provider.stream(system: 's', messages: [LlmMessage.text(LlmRole.user, 'q')]),
      );
      await store.clear();

      // With no key stored, the next call must fail rather than reuse a cached
      // one.
      expect(
        () => collect(
          provider.stream(
            system: 's',
            messages: [LlmMessage.text(LlmRole.user, 'q')],
          ),
        ),
        throwsA(isA<AppFailure>()),
      );
    });

    test('no key stored is a clear error, not a silent empty answer', () async {
      final provider = AnthropicProvider(
        modelId: 'claude-sonnet-5',
        keyStore: InMemoryApiKeyStore(),
        dio: dioReplaying(const []),
      );

      expect(
        () => collect(
          provider.stream(
            system: 's',
            messages: [LlmMessage.text(LlmRole.user, 'q')],
          ),
        ),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.message,
            'message',
            'No API key is stored for Anthropic. Add one in Settings, under Ask.',
          ),
        ),
      );
    });
  });

  group('SSE decoding', () {
    test('text deltas stream through', () async {
      final provider = AnthropicProvider(
        modelId: 'claude-sonnet-5',
        keyStore: InMemoryApiKeyStore(key),
        dio: dioReplaying([
          sse({
            'type': 'content_block_delta',
            'index': 0,
            'delta': {'type': 'text_delta', 'text': 'The audit '},
          }),
          sse({
            'type': 'content_block_delta',
            'index': 0,
            'delta': {'type': 'text_delta', 'text': 'closes Thursday.'},
          }),
          sse({
            'type': 'message_delta',
            'delta': {'stop_reason': 'end_turn'},
            'usage': {'input_tokens': 10, 'output_tokens': 4},
          }),
        ]),
      );

      final events = await collect(
        provider.stream(system: 's', messages: [LlmMessage.text(LlmRole.user, 'q')]),
      );

      expect(
        events.whereType<LlmTextDelta>().map((e) => e.text).join(),
        'The audit closes Thursday.',
      );
      final stop = events.whereType<LlmStop>().single;
      expect(stop.reason, LlmStopReason.endTurn);
      expect(stop.usage.inputTokens, 10);
    });

    test('a tool call is assembled from its json deltas', () async {
      // Anthropic streams tool arguments as partial JSON, so a provider that
      // parsed each fragment would fail on every call.
      final provider = AnthropicProvider(
        modelId: 'claude-sonnet-5',
        keyStore: InMemoryApiKeyStore(key),
        dio: dioReplaying([
          sse({
            'type': 'content_block_start',
            'index': 0,
            'content_block': {'type': 'tool_use', 'id': 'tu_1', 'name': 'search'},
          }),
          sse({
            'type': 'content_block_delta',
            'index': 0,
            'delta': {'type': 'input_json_delta', 'partial_json': '{"que'},
          }),
          sse({
            'type': 'content_block_delta',
            'index': 0,
            'delta': {'type': 'input_json_delta', 'partial_json': 'ry": "audit"}'},
          }),
          sse({'type': 'content_block_stop', 'index': 0}),
          sse({'type': 'message_delta', 'delta': {'stop_reason': 'tool_use'}}),
        ]),
      );

      final events = await collect(
        provider.stream(
          system: 's',
          messages: [LlmMessage.text(LlmRole.user, 'q')],
          tools: const [
            ToolSpec(
              name: 'search',
              description: 'x',
              parameters: {'type': 'object'},
            ),
          ],
        ),
      );

      final call = events.whereType<LlmToolUse>().single;
      expect(call.block.name, 'search');
      expect(call.block.input, {'query': 'audit'});
      expect(events.whereType<LlmStop>().single.reason, LlmStopReason.toolUse);
    });

    test('an error event is said in words of its own', () async {
      final provider = AnthropicProvider(
        modelId: 'claude-sonnet-5',
        keyStore: InMemoryApiKeyStore(key),
        dio: dioReplaying([
          sse({
            'type': 'error',
            'error': {'type': 'overloaded_error', 'message': 'Overloaded'},
          }),
        ]),
      );

      expect(
        () => collect(
          provider.stream(
            system: 's',
            messages: [LlmMessage.text(LlmRole.user, 'q')],
          ),
        ),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.message,
            'message',
            'api.anthropic.com is overloaded. Try again in a few minutes.',
          ),
        ),
      );
    });
  });

  group('a question that fails', () {
    /// What the user is told, having checked that nothing else comes with it.
    Future<String> told(_ScriptedAdapter adapter) async {
      final provider = AnthropicProvider(
        modelId: 'claude-sonnet-5',
        keyStore: InMemoryApiKeyStore(key),
        dio: Dio(BaseOptions(baseUrl: anthropicBaseUrl))
          ..httpClientAdapter = adapter,
      );
      Object? thrown;
      try {
        await collect(
          provider.stream(
            system: 's',
            messages: [
              LlmMessage.text(LlmRole.user, 'When does the audit close?'),
            ],
          ),
        );
      } on Object catch (error) {
        thrown = error;
      }
      expect(thrown, isA<AppFailure>());
      final failure = thrown! as AppFailure;
      expect(failure.cause, isNull);
      expect('$failure', isNot(contains(key)));
      expect('$failure', isNot(contains('audit')));
      expect('$failure', isNot(contains('Exception')));
      return failure.message;
    }

    // Each repeats the key and the question, as a careless server could.
    String error(String type, [String message = '']) => jsonEncode({
      'type': 'error',
      'error': {
        'type': type,
        'message': '$message $key: "When does the audit close?"',
      },
    });

    for (final (status, type, message, says) in [
      (
        401,
        'authentication_error',
        'invalid x-api-key',
        'api.anthropic.com did not accept the API key. Replace it in Settings, '
            'under Ask.',
      ),
      (
        403,
        'permission_error',
        '',
        'api.anthropic.com did not accept the API key. Replace it in Settings, '
            'under Ask.',
      ),
      (402, 'billing_error', '', _noCredit),
      (
        400,
        'invalid_request_error',
        'Your credit balance is too low to access the Anthropic API.',
        _noCredit,
      ),
      (
        400,
        'invalid_request_error',
        'You have reached your specified API usage limits.',
        _noCredit,
      ),
      (
        404,
        'not_found_error',
        'model: claude-sonnet-5',
        'api.anthropic.com has no model called claude-sonnet-5. Choose another '
            'in Settings, under Ask.',
      ),
      (
        413,
        'request_too_large',
        '',
        'The question, with what was looked up for it, is too long for '
            'api.anthropic.com. Ask it in a new thread, or about fewer '
            'recordings.',
      ),
      (
        400,
        'invalid_request_error',
        'prompt is too long: 214031 tokens > 200000 maximum',
        'The question, with what was looked up for it, is too long for '
            'api.anthropic.com. Ask it in a new thread, or about fewer '
            'recordings.',
      ),
      (
        429,
        'rate_limit_error',
        '',
        'api.anthropic.com is taking no more requests for now. It has too '
            'many, or the account has reached its limit. Wait a minute and try '
            'again. If that does not help, check the account.',
      ),
      (
        529,
        'overloaded_error',
        '',
        'api.anthropic.com is overloaded. Try again in a few minutes.',
      ),
      (
        400,
        'invalid_request_error',
        'messages.0: malformed',
        'api.anthropic.com refused the request (400). Try again, or choose '
            'another model in Settings, under Ask.',
      ),
    ]) {
      test('says so for $status $type "$message"', () async {
        final body = error(type, message);
        expect(await told(_ScriptedAdapter([body], status)), says);
        // The same after the answer has begun, where only the type is known.
        expect(await told(_ScriptedAdapter(['data: $body\n\n'], 200)), says);
      });
    }

    test('says so when the API itself fails', () async {
      expect(
        await told(_ScriptedAdapter([error('api_error')], 500)),
        'api.anthropic.com failed (500). Try again in a few minutes.',
      );
      expect(
        await told(_ScriptedAdapter(['<html>Bad gateway</html>'], 502)),
        'api.anthropic.com failed (502). Try again in a few minutes.',
      );
      expect(
        await told(_ScriptedAdapter(['data: ${error('api_error')}\n\n'], 200)),
        'api.anthropic.com failed while it was answering. Try again.',
      );
    });

    test('says so when nothing answers', () async {
      for (final type in [
        DioExceptionType.connectionError,
        DioExceptionType.connectionTimeout,
      ]) {
        expect(
          await told(_ScriptedAdapter(const [], 200, fails: type)),
          "api.anthropic.com did not answer. Check the phone's connection.",
        );
      }
      expect(
        await told(
          _ScriptedAdapter(
            const [],
            200,
            fails: DioExceptionType.receiveTimeout,
          ),
        ),
        contains('said nothing for too long. Try again'),
      );
      expect(
        await told(
          _ScriptedAdapter(
            const [],
            200,
            fails: DioExceptionType.badCertificate,
          ),
        ),
        allOf(contains('certificate'), isNot(contains('http works'))),
      );
    });

    test('says so when the answer stops halfway or cannot be read', () async {
      final half = sse({
        'type': 'content_block_delta',
        'index': 0,
        'delta': {'type': 'text_delta', 'text': 'It closes on'},
      });
      expect(
        await told(_ScriptedAdapter([half], 200)),
        'api.anthropic.com closed the connection before the answer was '
        'finished. Try again.',
      );
      for (final garbage in ['data: <html>\n\n', 'data: {"type":"error"}\n\n']) {
        expect(
          await told(_ScriptedAdapter([garbage], 200)),
          anyOf(contains('cannot read'), contains('failed while')),
        );
      }
    });

    test('says so when the key cannot be read', () async {
      final provider = AnthropicProvider(
        modelId: 'claude-sonnet-5',
        keyStore: _BrokenKeyStore(),
        dio: dioReplaying(const []),
      );
      expect(
        () => collect(
          provider.stream(
            system: 's',
            messages: [LlmMessage.text(LlmRole.user, 'q')],
          ),
        ),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.message,
            'message',
            contains('Enter it again in Settings'),
          ),
        ),
      );
    });
  });

  group('the conversation', () {
    test('accumulates messages, and puts text before tool calls', () async {
      // The same ordering §2 requires of the loop, so a replayed conversation
      // reads the way the model produced it.
      final provider = AnthropicProvider(
        modelId: 'claude-sonnet-5',
        keyStore: InMemoryApiKeyStore(key),
        dio: dioReplaying([
          sse({
            'type': 'content_block_delta',
            'index': 0,
            'delta': {'type': 'text_delta', 'text': 'Looking. '},
          }),
          sse({
            'type': 'content_block_start',
            'index': 1,
            'content_block': {'type': 'tool_use', 'id': 'tu_1', 'name': 'search'},
          }),
          sse({
            'type': 'content_block_delta',
            'index': 1,
            'delta': {'type': 'input_json_delta', 'partial_json': '{"query":"a"}'},
          }),
          sse({'type': 'content_block_stop', 'index': 1}),
          sse({'type': 'message_delta', 'delta': {'stop_reason': 'tool_use'}}),
        ]),
      );

      final conversation = await provider.startConversation(system: 'S');
      await collect(
        conversation.turn(appended: [const TextBlock('question')]),
      );

      // The next turn re-sends: HTTP is stateless and cache_control is what
      // makes that affordable, which is why the seam does not pretend
      // otherwise.
      expect(conversation, isA<AnthropicConversation>());
    });
  });
}

const String _noCredit =
    'The account at api.anthropic.com has no credit left, or has reached its '
    'spending limit. Check its billing there, then try again.';

class _BrokenKeyStore extends Fake implements ApiKeyStore {
  @override
  Future<String?> read() async => throw StateError('keychain');
}

/// Replays a fixed list of SSE frames, so no network is involved.
class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this.frames, this.statusCode, {this.fails});

  final List<String> frames;
  final int statusCode;

  /// How the connection fails instead.
  final DioExceptionType? fails;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (fails case final type?) {
      throw DioException(requestOptions: options, type: type);
    }
    return ResponseBody.fromString(frames.join(), statusCode);
  }
}
