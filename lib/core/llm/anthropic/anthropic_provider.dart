/// Anthropic, as one of the providers Ask can go online with.
///
/// Decision M5: a user-supplied key, never bundled, never a default. It exists
/// so the archive agent can be good on devices where a 4B is not, and the
/// opt-in is what keeps the on-device claim honest.
///
/// Implements both provider surfaces. `stream` serves the RAG baselines;
/// `startConversation` serves the agent loop, and for HTTP it is the trivial
/// case — the transport is stateless, so the conversation just accumulates
/// messages and re-sends them, with `cache_control` keeping that affordable.
// `AnthropicConversation` takes a named `provider:` parameter backed by a
// private field, so the call site does not have to write `_provider:`.
// ignore_for_file: prefer_initializing_formals
library;

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../../result.dart';
import '../api_key_store.dart';
import '../llm_provider.dart';
import '../online_failure.dart';
import '../redacting_interceptor.dart';

/// The one address of the Anthropic API. Always `https`: a phone's own network
/// is the only place plain HTTP is allowed (`server_address.dart`).
const String anthropicBaseUrl = 'https://api.anthropic.com';

/// How a key is sent there.
Map<String, String> anthropicHeaders(String key) => {
  'x-api-key': key,
  'anthropic-version': '2023-06-01',
};

/// Anthropic's own reason is never quoted: it can repeat what was sent. What it
/// is about is in the status and in the type of the error.
const OnlineFailures _failures = OnlineFailures(
  host: 'api.anthropic.com',
  whereToLook: "Check the phone's connection.",
  unreadable: AppFailure(
    FailureKind.engineFailed,
    'api.anthropic.com answered with something Minute cannot read. Try again.',
  ),
);

/// Every failure leaves here as one of [OnlineFailures].
class AnthropicProvider implements LlmProvider {
  AnthropicProvider({
    required ApiKeyStore keyStore,
    required this.modelId,
    Dio? dio,
  }) : _keys = keyStore,
       // A separate Dio from model_downloader.dart, deliberately: the
       // downloader's interceptors must never see the key, and a shared
       // instance is how that happens by accident.
       _dio = dio ??
           (Dio(
             BaseOptions(
               baseUrl: anthropicBaseUrl,
               connectTimeout: const Duration(seconds: 20),
               receiveTimeout: const Duration(minutes: 5),
             ),
           )..interceptors.add(RedactingInterceptor()));

  final ApiKeyStore _keys;
  final Dio _dio;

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
  }) => _send(
    system: system,
    messages: messages,
    tools: tools,
    maxTokens: maxTokens,
  );

  @override
  Future<LlmConversation> startConversation({
    required String system,
    List<ToolSpec> tools = const [],
  }) async => AnthropicConversation(
    provider: this,
    system: system,
    tools: tools,
  );

  Stream<LlmEvent> _send({
    required String system,
    required List<LlmMessage> messages,
    required List<ToolSpec> tools,
    required int maxTokens,
  }) async* {
    try {
      final key = await readApiKey(_keys);
      if (key == null) {
        throw const AppFailure(
          FailureKind.networkUnavailable,
          'No API key is stored for Anthropic. Add one in Settings, under Ask.',
        );
      }

      final response = await _dio.post<ResponseBody>(
        '/v1/messages',
        data: {
          'model': modelId,
          'max_tokens': maxTokens,
          'stream': true,
          'system': [
            {
              'type': 'text',
              'text': system,
              // The system block and the tool definitions are identical on every
              // turn, so caching them is what makes a fifteen-iteration loop
              // affordable.
              'cache_control': {'type': 'ephemeral'},
            },
          ],
          if (tools.isNotEmpty)
            'tools': [
              for (final tool in tools)
                {
                  'name': tool.name,
                  'description': tool.description,
                  'input_schema': tool.parameters,
                },
            ],
          'messages': [for (final message in messages) _encode(message)],
        },
        options: Options(
          responseType: ResponseType.stream,
          // Read here instead: the reason is in the body.
          validateStatus: (_) => true,
          headers: {
            ...anthropicHeaders(key),
            'content-type': 'application/json',
          },
        ),
      );

      final body = response.data;
      if (body == null) throw _failures.unreadable;
      if (body.statusCode != 200) throw await _refused(body);
      // Not `yield*`, which would hand on an error without passing the catch.
      await for (final event in _parseSse(body)) {
        yield event;
      }
    } on Object catch (error) {
      throw _failures.of(error);
    }
  }

  Future<AppFailure> _refused(ResponseBody body) async {
    Object? decoded;
    try {
      decoded = jsonDecode(
        await const Utf8Decoder(
          allowMalformed: true,
        ).bind(body.stream.map(List<int>.from)).join(),
      );
    } on FormatException {
      // A page from something on the way there. The status says enough.
    }
    return _failureOf(body.statusCode, switch (decoded) {
      {'error': final Map<String, Object?> error} => error,
      _ => null,
    });
  }

  AppFailure _failureOf(int status, Map<String, Object?>? error) {
    final said = '${error?['message']}'.toLowerCase();
    // An account without credit, or at the limit its owner set, is a 400 like a
    // request that is malformed, and so is a prompt that is too long. Only the
    // words tell them apart.
    final isOutOfCredit =
        said.contains('credit balance') || said.contains('usage limits');
    return _failures.refused(
      switch (status) {
        400 when isOutOfCredit => 402,
        400 when OnlineFailures.saysTooLong(said) => 413,
        _ => status,
      },
      hasKey: true,
      missingModel: modelId,
    );
  }

  /// An error that arrives in a stream has a type and no status.
  AppFailure _failedMidway(Map<String, Object?>? error) =>
      switch (_statusOf[error?['type']]) {
        final status? => _failureOf(status, error),
        null => _failures.failedMidway(),
      };

  /// From platform.claude.com/docs/en/api/errors. Without `api_error`, about
  /// which there is nothing to say but that it failed.
  static const Map<String, int> _statusOf = {
    'invalid_request_error': 400,
    'authentication_error': 401,
    'billing_error': 402,
    'permission_error': 403,
    'not_found_error': 404,
    'request_too_large': 413,
    'rate_limit_error': 429,
    'overloaded_error': 529,
  };

  /// Server-sent events into [LlmEvent]s.
  ///
  /// Tool calls arrive as native blocks rather than as text, so there is no
  /// parser here: `ContentBlock` maps one-to-one.
  Stream<LlmEvent> _parseSse(ResponseBody body) async* {
    final blocks = <int, ({String id, String name, StringBuffer json})>{};
    var stopReason = LlmStopReason.endTurn;
    var usage = const LlmUsage();
    var isFinished = false;

    await for (final line in utf8.decoder
        .bind(body.stream.map(List<int>.from))
        .transform(const LineSplitter())) {
      if (!line.startsWith('data:')) continue;
      final payload = line.substring(5).trim();
      if (payload.isEmpty || payload == '[DONE]') continue;

      final event = jsonDecode(payload) as Map<String, Object?>;
      switch (event['type']) {
        case 'content_block_start':
          final block = event['content_block'] as Map<String, Object?>?;
          if (block?['type'] == 'tool_use') {
            blocks[(event['index']! as num).toInt()] = (
              id: block!['id']! as String,
              name: block['name']! as String,
              json: StringBuffer(),
            );
          }

        case 'content_block_delta':
          final delta = event['delta']! as Map<String, Object?>;
          switch (delta['type']) {
            case 'text_delta':
              yield LlmTextDelta(delta['text']! as String);
            case 'input_json_delta':
              blocks[(event['index']! as num).toInt()]?.json.write(
                delta['partial_json']! as String,
              );
          }

        case 'content_block_stop':
          final block = blocks.remove((event['index']! as num).toInt());
          if (block == null) break;
          final raw = block.json.toString();
          yield LlmToolUse(
            ToolUseBlock(
              id: block.id,
              name: block.name,
              input: raw.isEmpty
                  ? const {}
                  : jsonDecode(raw) as Map<String, Object?>,
            ),
          );

        case 'message_delta':
          final delta = event['delta']! as Map<String, Object?>;
          isFinished = true;
          stopReason = switch (delta['stop_reason']) {
            'tool_use' => LlmStopReason.toolUse,
            'max_tokens' => LlmStopReason.maxTokens,
            _ => LlmStopReason.endTurn,
          };
          if (event['usage'] case final Map<String, Object?> counts) {
            usage = LlmUsage(
              inputTokens: (counts['input_tokens'] as num? ?? 0).toInt(),
              outputTokens: (counts['output_tokens'] as num? ?? 0).toInt(),
            );
          }

        case 'error':
          throw _failedMidway(event['error'] as Map<String, Object?>?);
      }
    }

    if (!isFinished) throw _failures.closedEarly;
    yield LlmStop(reason: stopReason, usage: usage);
  }

  static Map<String, Object?> _encode(LlmMessage message) => {
    'role': message.role == LlmRole.assistant ? 'assistant' : 'user',
    'content': [
      for (final block in message.blocks)
        switch (block) {
          TextBlock(:final text) => {'type': 'text', 'text': text},
          ToolUseBlock(:final id, :final name, :final input) => {
            'type': 'tool_use',
            'id': id,
            'name': name,
            'input': input,
          },
          ToolResultBlock(:final toolUseId, :final output, :final isError) => {
            'type': 'tool_result',
            'tool_use_id': toolUseId,
            'content': output,
            if (isError) 'is_error': true,
          },
        },
    ],
  };
}

/// HTTP is stateless, so a conversation is just an accumulating message list.
///
/// It loses nothing by re-sending: `cache_control` on the system block means the
/// prefix is not re-processed.
class AnthropicConversation implements LlmConversation {
  AnthropicConversation({
    required AnthropicProvider provider,
    required this.system,
    this.tools = const [],
  }) : _provider = provider;

  final AnthropicProvider _provider;
  final String system;
  final List<ToolSpec> tools;

  final List<LlmMessage> _messages = [];

  @override
  Stream<LlmEvent> turn({
    List<ContentBlock> appended = const [],
    int maxTokens = 512,
  }) async* {
    if (appended.isNotEmpty) {
      _messages.add(LlmMessage(role: LlmRole.user, blocks: appended));
    }

    final assistant = <ContentBlock>[];
    final text = StringBuffer();

    await for (final event in _provider.stream(
      system: system,
      messages: List.of(_messages),
      tools: tools,
      maxTokens: maxTokens,
    )) {
      switch (event) {
        case LlmTextDelta(text: final delta):
          text.write(delta);
        case LlmToolUse(:final block):
          assistant.add(block);
        case LlmStop():
          break;
      }
      yield event;
    }

    // Text first, then tool calls — the same ordering §2 requires of the loop,
    // so a replayed conversation reads the way the model produced it.
    if (text.isNotEmpty) assistant.insert(0, TextBlock(text.toString()));
    if (assistant.isNotEmpty) {
      _messages.add(LlmMessage(role: LlmRole.assistant, blocks: assistant));
    }
  }

  @override
  Future<void> dispose() async {}
}
