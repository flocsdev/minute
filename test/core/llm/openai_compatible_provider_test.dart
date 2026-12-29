import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/llm/llm_input_too_long.dart';
import 'package:minute/core/llm/api_key_store.dart';
import 'package:minute/core/llm/listed_model.dart';
import 'package:minute/core/llm/llm_provider.dart';
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/core/llm/openai_compatible/openai_compatible_client.dart';
import 'package:minute/core/llm/openai_compatible/openai_compatible_provider.dart';
import 'package:minute/core/llm/openai_compatible/server_address.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/agent/agent_providers.dart' show onlineClient;

import '../../support/log_capture.dart';

/// The route through the user's own server.
///
/// The fixtures are written by hand from the API reference and from what the
/// servers people run at home are documented to send. No real server is asked,
/// and no real key is anywhere. Where the wire itself is what matters (a
/// connection that is refused, dropped or closed by Stop, a redirect) a server
/// on this machine's loopback stands in.
void main() {
  const key = 'sk-secret-do-not-leak';
  const home = 'http://192.168.1.20:1234/v1';
  const model = 'qwen3-30b';

  const search = ToolSpec(
    name: 'search',
    description: 'Search the archive.',
    parameters: {
      'type': 'object',
      'properties': {
        'query': {'type': 'string'},
      },
    },
  );

  late _ScriptedAdapter server;
  setUp(() => server = _ScriptedAdapter());

  OpenAiCompatibleClient client({
    String address = home,
    String? key,
    HttpClientAdapter? adapter,
  }) => OpenAiCompatibleClient(
    address: _parsed(address),
    keyStore: InMemoryApiKeyStore(key),
    dio: Dio()..httpClientAdapter = adapter ?? server,
  );

  OpenAiCompatibleProvider provider({
    String address = home,
    String? key,
    String modelId = model,
    HttpClientAdapter? adapter,
  }) => OpenAiCompatibleProvider(
    server: Ok(client(address: address, key: key, adapter: adapter)),
    modelId: modelId,
  );

  Stream<LlmEvent> ask(
    OpenAiCompatibleProvider provider, {
    List<ToolSpec> tools = const [search],
  }) => provider.stream(
    system: 'You answer from the archive.',
    messages: [LlmMessage.text(LlmRole.user, 'When does the audit close?')],
    tools: tools,
  );

  String textOf(List<LlmEvent> events) =>
      events.whereType<LlmTextDelta>().map((e) => e.text).join();

  /// What the user is told.
  Future<AppFailure> failureOf(Stream<LlmEvent> stream) async {
    try {
      await stream.drain<void>();
    } on AppFailure catch (failure) {
      return failure;
    }
    fail('nothing went wrong');
  }

  group('the request', () {
    test('is what the API reference asks for', () async {
      server.reply(_answer('Thursday.'));
      await ask(provider(key: key)).drain<void>();

      final request = server.requests.single;
      expect('${request.uri}', '$home/chat/completions');
      expect(request.method, 'POST');
      expect(request.headers['authorization'], 'Bearer $key');
      expect(request.headers['content-type'], 'application/json');
      expect(server.bodies.single, {
        'model': model,
        'stream': true,
        'messages': [
          {'role': 'system', 'content': 'You answer from the archive.'},
          {'role': 'user', 'content': 'When does the audit close?'},
        ],
        'tools': [
          {
            'type': 'function',
            'function': {
              'name': 'search',
              'description': 'Search the archive.',
              'parameters': search.parameters,
            },
          },
        ],
      });
    });

    test('has no auth header without a key', () async {
      server.reply(_answer('Thursday.'));
      await ask(provider()).drain<void>();
      expect(
        server.requests.single.headers.keys.map((name) => name.toLowerCase()),
        isNot(contains('authorization')),
      );
    });

    test('leaves the tools out when there are none', () async {
      server.reply(_answer('Thursday.'));
      await ask(provider(), tools: const []).drain<void>();
      expect(server.bodies.single, isNot(contains('tools')));
    });

    test('reads the key each time and does not hold it', () async {
      final store = InMemoryApiKeyStore(key);
      final provider = OpenAiCompatibleProvider(
        server: Ok(
          OpenAiCompatibleClient(
            address: _parsed(home),
            keyStore: store,
            dio: Dio()..httpClientAdapter = server,
          ),
        ),
        modelId: model,
      );
      server
        ..reply(_answer('One.'))
        ..reply(_answer('Two.'));
      await ask(provider).drain<void>();
      await store.clear();
      await ask(provider).drain<void>();
      expect(server.requests.last.headers, isNot(contains('authorization')));
    });
  });

  group('a reply', () {
    test('streams its text through', () async {
      server.reply([
        _delta({'role': 'assistant', 'content': ''}),
        _delta({'content': 'The audit '}),
        _delta({'content': 'closes Thursday.'}),
        _finish('stop'),
        // The last event when a server counts tokens: no choices in it.
        _event({
          'choices': <Object?>[],
          'usage': {'prompt_tokens': 10, 'completion_tokens': 4},
        }),
        _done,
      ]);
      final events = await ask(provider()).toList();

      expect(events.whereType<LlmTextDelta>().map((e) => e.text), [
        'The audit ',
        'closes Thursday.',
      ]);
      final stop = events.last as LlmStop;
      expect(stop.reason, LlmStopReason.endTurn);
      expect((stop.usage.inputTokens, stop.usage.outputTokens), (10, 4));
    });

    test('is the same however the bytes are cut', () async {
      server.reply([
        _delta({'content': 'Şahin closes it.'}),
        _finish('stop'),
        _done,
      ], bytesAtOnce: 1);
      expect(textOf(await ask(provider()).toList()), 'Şahin closes it.');
    });

    test('may come with comments between the events', () async {
      server.reply([': OPENROUTER PROCESSING\n\n', ..._answer('Thursday.')]);
      expect(textOf(await ask(provider()).toList()), 'Thursday.');
    });

    test('may come as parts, of which only the text is read', () async {
      server.reply([
        _delta({
          'content': [
            {'type': 'thinking', 'thinking': 'Hm.'},
            {'type': 'text', 'text': 'Thursday.'},
          ],
        }),
        _finish('stop'),
        _done,
      ]);
      expect(textOf(await ask(provider()).toList()), 'Thursday.');
    });

    for (final (said, reason) in [
      ('stop', LlmStopReason.endTurn),
      ('length', LlmStopReason.maxTokens),
      ('tool_calls', LlmStopReason.toolUse),
      ('function_call', LlmStopReason.toolUse),
      ('something new', LlmStopReason.endTurn),
    ]) {
      test('that ends with "$said" is $reason', () async {
        server.reply([
          _delta({'content': 'Thursday.'}),
          _finish(said),
          _done,
        ]);
        final events = await ask(provider()).toList();
        expect((events.last as LlmStop).reason, reason);
      });
    }

    test('that a content filter held back is a failure, not an end', () async {
      server.reply([
        _delta({'content': 'The '}),
        _finish('content_filter'),
        _done,
      ]);
      final failure = await failureOf(ask(provider()));
      expect(failure.message, contains('content filter'));
    });

    test('that ends without [DONE] is whole when it had finished', () async {
      server.reply([
        _delta({'content': 'Thursday.'}),
        _finish('stop'),
      ]);
      expect(textOf(await ask(provider()).toList()), 'Thursday.');
    });

    test('that breaks off is not passed off as an answer', () async {
      server.reply([
        _delta({'content': 'The audit clo'}),
      ]);
      final failure = await failureOf(ask(provider()));
      expect(failure.kind, FailureKind.networkUnavailable);
      expect(failure.message, contains('before the answer was finished'));
    });

    test('that fails midway says why', () async {
      server.reply([
        _delta({'content': 'The '}),
        _event({
          'error': {'message': 'context length exceeded', 'code': 400},
        }),
      ]);
      final failure = await failureOf(ask(provider()));
      expect(failure.message, contains('192.168.1.20:1234 failed while'));
      expect(failure.message, contains('context length exceeded'));
    });
  });

  group('thinking', () {
    test('in a field of its own is not part of the answer', () async {
      server.reply([
        _delta({'reasoning_content': 'Let me look.'}),
        _delta({'reasoning': 'Let me look.'}),
        _delta({'content': 'Thursday.'}),
        _finish('stop'),
        _done,
      ]);
      expect(textOf(await ask(provider()).toList()), 'Thursday.');
    });

    test('in front of the answer is left out, wherever it is cut', () async {
      const whole = '\n<think>\nThe audit… </b> </think>\n\nThursday <b>.';
      for (var at = 1; at < whole.length; at++) {
        server.reply([
          _delta({'content': whole.substring(0, at)}),
          _delta({'content': whole.substring(at)}),
          _finish('stop'),
          _done,
        ]);
        final events = await ask(provider()).toList();
        expect(textOf(events), 'Thursday <b>.', reason: 'cut at $at');
      }
    });

    test('that never ends shows nothing', () async {
      server.reply([
        _delta({'content': '<think>The audit'}),
        _finish('length'),
        _done,
      ]);
      final events = await ask(provider()).toList();
      expect(textOf(events), isEmpty);
      expect((events.single as LlmStop).reason, LlmStopReason.maxTokens);
    });

    test('and an answer that only starts like it is whole', () async {
      for (final answer in ['<', '<th', '<thursday> it is', '  Thursday.']) {
        server.reply(_answer(answer));
        expect(textOf(await ask(provider()).toList()), answer);
      }
    });
  });

  group('tool calls', () {
    Future<List<ToolUseBlock>> callsIn(List<String> frames) async {
      server.reply(frames);
      final events = await ask(provider()).toList();
      expect((events.last as LlmStop).reason, LlmStopReason.toolUse);
      return [for (final e in events.whereType<LlmToolUse>()) e.block];
    }

    test('one, with its arguments in pieces', () async {
      expect(
        await callsIn([
          _call(0, id: 'call_a', name: 'search', arguments: ''),
          _call(0, arguments: '{"que'),
          _call(0, arguments: 'ry": "au'),
          _call(0, arguments: 'dit"}'),
          _finish('tool_calls'),
          _done,
        ]),
        const [
          ToolUseBlock(id: 'call_a', name: 'search', input: {'query': 'audit'}),
        ],
      );
    });

    const two = [
      ToolUseBlock(id: 'call_a', name: 'search', input: {'query': 'audit'}),
      ToolUseBlock(id: 'call_b', name: 'search', input: {'query': 'legal'}),
    ];

    test('two in one turn, their pieces interleaved', () async {
      expect(
        await callsIn([
          _call(0, id: 'call_a', name: 'search', arguments: '{"query":'),
          _call(1, id: 'call_b', name: 'search', arguments: '{"query":'),
          _call(0, arguments: '"audit"}'),
          _call(1, arguments: '"legal"}'),
          _finish('tool_calls'),
          _done,
        ]),
        two,
      );
    });

    test('two that are both numbered 0, or not at all', () async {
      for (final index in [0, null]) {
        expect(
          await callsIn([
            _call(index, id: 'call_a', name: 'search', arguments: '{"query":'),
            _call(index, arguments: '"audit"}'),
            _call(
              index,
              id: 'call_b',
              name: 'search',
              arguments: '{"query":"legal"}',
            ),
            _finish('stop'),
            _done,
          ]),
          two,
          reason: 'index $index',
        );
      }
    });

    test('without an id gets one', () async {
      final calls = await callsIn([
        _call(0, name: 'search', arguments: '{"query":"audit"}'),
        _call(1, name: 'search', arguments: '{"query":"legal"}'),
        _finish('tool_calls'),
        _done,
      ]);
      expect(calls.map((call) => call.id).toSet(), hasLength(2));
    });

    test(
      'with arguments that cannot be read has none, and does not throw',
      () async {
        for (final arguments in ['{"query": "aud', 'audit', '["audit"]', '']) {
          final calls = await callsIn([
            _call(0, id: 'call_a', name: 'search', arguments: arguments),
            _finish('tool_calls'),
            _done,
          ]);
          expect(calls.single.input, isEmpty, reason: arguments);
        }
      },
    );
  });

  group('a conversation', () {
    test('sends the calls and their results back', () async {
      server
        ..reply([
          _delta({'content': 'Looking.'}),
          _call(0, id: 'call_a', name: 'search', arguments: '{"query": "a"}'),
          _call(1, id: 'call_b', name: 'search', arguments: '{"query": "b"}'),
          _finish('tool_calls'),
          _done,
        ])
        ..reply(_answer('Thursday.'));

      final conversation = await provider().startConversation(
        system: 'S',
        tools: const [search],
      );
      await conversation
          .turn(appended: const [TextBlock('When?')])
          .drain<void>();
      final events = await conversation
          .turn(
            appended: const [
              ToolResultBlock(toolUseId: 'call_a', output: '3 results'),
              ToolResultBlock(
                toolUseId: 'call_b',
                output: 'No matches',
                isError: true,
              ),
            ],
          )
          .toList();

      expect(textOf(events), 'Thursday.');
      expect(server.bodies.last['messages'], [
        {'role': 'system', 'content': 'S'},
        {'role': 'user', 'content': 'When?'},
        {
          'role': 'assistant',
          'content': 'Looking.',
          'tool_calls': [
            {
              'id': 'call_a',
              'type': 'function',
              'function': {'name': 'search', 'arguments': '{"query": "a"}'},
            },
            {
              'id': 'call_b',
              'type': 'function',
              'function': {'name': 'search', 'arguments': '{"query": "b"}'},
            },
          ],
        },
        {'role': 'tool', 'tool_call_id': 'call_a', 'content': '3 results'},
        {'role': 'tool', 'tool_call_id': 'call_b', 'content': 'No matches'},
      ]);
    });

    test('gives a server back what it sent along with a call', () async {
      const signature = {
        'google': {'thought_signature': 'abc'},
      };
      server
        ..reply([
          _delta({'reasoning_content': 'Let me '}),
          _delta({'reasoning_content': 'look.'}),
          _delta({
            'tool_calls': [
              {
                'id': 'call_a',
                'type': 'function',
                'function': {'name': 'search', 'arguments': '{"query":"a"}'},
                'extra_content': signature,
              },
            ],
          }),
          _finish('tool_calls'),
          _done,
        ])
        ..reply(_answer('Thursday.'));

      final conversation = await provider().startConversation(system: 'S');
      await conversation
          .turn(appended: const [TextBlock('When?')])
          .drain<void>();
      await conversation
          .turn(
            appended: const [
              ToolResultBlock(toolUseId: 'call_a', output: '3 results'),
            ],
          )
          .drain<void>();

      expect(
        server.lastReplySentBack,
        containsPair('reasoning_content', 'Let me look.'),
      );
      expect(server.lastReplySentBack['tool_calls'], [
        containsPair('extra_content', signature),
      ]);
    });

    test('never sends back arguments that do not parse', () async {
      server
        ..reply([
          _call(0, id: 'call_a', name: 'search', arguments: '{"query": "a'),
          _finish('length'),
          _done,
        ])
        ..reply(_answer('Thursday.'));
      final conversation = await provider().startConversation(system: 'S');
      await conversation
          .turn(appended: const [TextBlock('When?')])
          .drain<void>();
      await conversation.turn().drain<void>();
      expect(server.lastReplySentBack['tool_calls'], [
        containsPair('function', {'name': 'search', 'arguments': '{}'}),
      ]);
    });
  });

  group('a model that cannot call tools', () {
    for (final (server_, status, said) in [
      (
        'Ollama',
        400,
        'registry.ollama.ai/library/gemma:2b does not support tools',
      ),
      ('OpenRouter', 404, 'No endpoints found that support tool use.'),
      ('llama.cpp', 500, 'tools param requires --jinja flag'),
      (
        'vLLM',
        400,
        '"auto" tool choice requires --enable-auto-tool-choice and '
            '--tool-call-parser to be set',
      ),
    ]) {
      test('is named as such when $server_ refuses the tools', () async {
        server.reply([_error(said)], status: status);
        final failure = await failureOf(ask(provider()));
        expect(failure.message, contains('did not use the tools'));
        expect(failure.message, contains('supports tool calling'));
        expect(failure.message, contains(said));
      });
    }

    for (final text in [
      '<tool_call>\n{"name": "search", "arguments": {"query": "audit"}}\n'
          '</tool_call>',
      '```json\n{"name": "search", "parameters": {"query": "audit"}}\n```',
      '[TOOL_CALLS][{"name": "search", "arguments": {"query": "audit"}}]',
      '<function=search>{"query": "audit"}</function>',
      '<|python_tag|>search(query="audit")',
      '```tool_code\nsearch(query="audit")\n```',
    ]) {
      test('is named as such when it writes ${jsonEncode(text)}', () async {
        server.reply(_answer(text));
        final failure = await failureOf(ask(provider()));
        expect(failure.message, contains('did not use the tools'));
      });
    }

    test(
      'is not what an answer with JSON or a tool\'s name in it is',
      () async {
        for (final text in [
          'They will search for a new office.',
          'The payload is {"name": "Ines", "arguments": 2}.',
          'Maya said to call the "search" endpoint.',
        ]) {
          server.reply(_answer(text));
          expect(textOf(await ask(provider()).toList()), text);
        }
      },
    );
  });

  group('when the server refuses', () {
    Future<AppFailure> refusal(
      int status, {
      String? said,
      String? key,
      Map<String, List<String>> headers = const {},
    }) {
      server.reply(
        [said == null ? '<html>nginx</html>' : _error(said)],
        status: status,
        headers: headers,
      );
      return failureOf(ask(provider(key: key)));
    }

    test('401 asks for a key, or says it was not accepted', () async {
      expect((await refusal(401)).message, contains('asks for an API key'));
      final failure = await refusal(401, key: key, said: 'Bad key');
      expect(failure.message, contains('did not accept the API key'));
      expect(failure.message, contains('“Bad key”'));
      expect('$failure', isNot(contains(key)));
    });

    test('404 is the model or the address, whichever it is', () async {
      final missing = await refusal(404, said: 'model "qwen3-30b" not found');
      expect(missing.message, contains('has no model called qwen3-30b'));
      expect((await refusal(404)).message, contains('Most end in /v1'));
    });

    test('LM Studio answers 200 to an address without /v1', () async {
      server.reply([
        '{"error":"Unexpected endpoint or method. (POST /chat/completions)"}',
      ]);
      final failure = await failureOf(ask(provider()));
      expect(failure.message, contains('Most end in /v1'));
      expect(failure.message, contains('Unexpected endpoint'));
    });

    test('402 and 429 are limits, and say what to do', () async {
      final unpaid = await refusal(402, key: key, said: 'Insufficient credits');
      expect(unpaid.message, contains('has no credit left'));
      expect(unpaid.message, contains('“Insufficient credits”'));
      final limited = await refusal(429);
      expect(limited.message, contains('no more requests'));
      expect(limited.message, contains('Wait a minute'));
    });

    test('a text that is too long is told apart, however it is said', () async {
      for (final said in [
        "This model's maximum context length is 128000 tokens.",
        'Your input exceeds the context window of this model.',
        'the request exceeds the available context size (4096 tokens)',
        'tokens to keep is greater than the context length',
      ]) {
        final failure = await refusal(400, said: said);
        expect(failure, isA<LlmInputTooLong>(), reason: said);
      }
      expect(await refusal(413), isA<LlmInputTooLong>());
      expect(
        await refusal(400, said: 'max_tokens is too large'),
        isNot(isA<LlmInputTooLong>()),
      );
    });

    test('a reason that repeats the key is not shown', () async {
      final failure = await refusal(401, key: key, said: 'Received key $key');
      expect(failure.message, contains('did not accept the API key'));
      expect('$failure', isNot(contains('It said')));
      expect('$failure', isNot(contains(key)));
    });

    test('a provider in the list has no address or log to look at', () async {
      Future<String> told(String address) async =>
          (await failureOf(ask(provider(address: address, key: key)))).message;
      const listed = 'https://api.openai.com/v1';
      const entered = 'https://models.example.com/v1';

      server
        ..fail(DioExceptionType.connectionError)
        ..fail(DioExceptionType.connectionError)
        ..reply([_error('Oops')], status: 500);
      expect(await told(entered), contains('Check the address'));
      expect(
        await told(listed),
        "api.openai.com did not answer. Check the phone's connection.",
      );
      expect(await told(listed), isNot(contains('log')));
    });

    test('5xx is the server\'s own trouble', () async {
      final failure = await refusal(503, said: 'loading model');
      expect(failure.message, contains('failed (503)'));
      expect(failure.message, contains('loading model'));
    });

    test(
      'anything else says what the server said, and not all of it',
      () async {
        final failure = await refusal(400, said: 'too long ' * 400);
        expect(failure.message, contains('refused the request (400)'));
        expect(failure.message.length, lessThan(400));
      },
    );

    test('none of them carries the question or the key away', () async {
      for (final status in [400, 401, 404, 429, 500]) {
        final failure = await refusal(status, said: 'No', key: key);
        expect(failure.cause, isNull);
        expect('$failure', isNot(contains('audit')));
        expect('$failure', isNot(contains(key)));
      }
    });

    test('a page that is not the API is said to be one', () async {
      server.reply(['data: <html>\n\n']);
      final failure = await failureOf(ask(provider()));
      expect(failure.message, contains('cannot read'));
    });
  });

  test('neither the key nor the question is ever logged', () async {
    final printed = await printedBy(() async {
      server
        ..reply(_answer('Thursday.'))
        ..reply([_error('No')], status: 401)
        ..fail(DioExceptionType.connectionError);
      for (var i = 0; i < 3; i++) {
        try {
          await ask(provider(key: key)).drain<void>();
        } on AppFailure {
          // The point is what it left behind.
        }
      }
    });
    expect(printed.join('\n'), isNot(contains(key)));
    expect(printed.join('\n'), isNot(contains('audit')));
  });

  group('nothing is asked', () {
    test('of a server that is not set', () async {
      const failure = AppFailure(FailureKind.networkUnavailable, 'None set.');
      const unset = OpenAiCompatibleProvider(
        server: Err(failure),
        modelId: model,
      );
      expect(await failureOf(ask(unset)), same(failure));
    });

    test('without a model', () async {
      final failure = await failureOf(ask(provider(modelId: '')));
      expect(failure.message, contains('No model is chosen'));
      expect(server.requests, isEmpty);
    });

    test('at an address the rule refuses, whatever let it through', () async {
      // Parsing refuses it already. This is the request itself.
      final dio = Dio()
        ..httpClientAdapter = server
        // Runs before the client's own, and sends the request elsewhere.
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) => handler.next(
              options.copyWith(path: 'http://example.com/v1/chat/completions'),
            ),
          ),
        );
      final redirected = OpenAiCompatibleProvider(
        server: Ok(
          OpenAiCompatibleClient(
            address: _parsed(home),
            keyStore: InMemoryApiKeyStore(key),
            dio: dio,
          ),
        ),
        modelId: model,
      );
      final failure = await failureOf(ask(redirected));
      expect(failure.message, contains('unencrypted'));
      expect(server.requests, isEmpty);
    });
  });

  group('the list of models', () {
    /// The one in the list, as the app reaches it.
    OpenAiCompatibleClient listedClient(OnlineProvider provider) =>
        onlineClient(
          (provider: provider, address: _parsed(provider.baseUrl ?? home)),
          keyStore: InMemoryApiKeyStore(key),
          dio: Dio()..httpClientAdapter = server,
        );

    test('is the ids, in the order they came, when there are no dates', () async {
      server.reply([
        jsonEncode({
          'object': 'list',
          'data': [
            {'id': 'qwen3-30b', 'object': 'model'},
            {'id': 'Gemma-4', 'object': 'model'},
            {'id': 'qwen3-30b', 'object': 'model'},
            {'object': 'model'},
          ],
        }),
      ]);
      final listed = await client(key: key).models();
      expect(listed.valueOrNull?.map((m) => m.id), ['qwen3-30b', 'Gemma-4']);
      expect('${server.requests.single.uri}', '$home/models');
      expect(server.requests.single.method, 'GET');
      expect(server.requests.single.headers['authorization'], 'Bearer $key');
    });

    test('may be empty', () async {
      server.reply(['{"object":"list","data":[]}']);
      expect((await client().models()).valueOrNull, isEmpty);
    });

    test('of Anthropic is every page of it, the newest first', () async {
      server
        ..reply([
          jsonEncode({
            'data': [
              {
                'type': 'model',
                'id': 'model-b',
                'display_name': 'Model B',
                'created_at': '2026-03-01T00:00:00Z',
              },
              {
                'type': 'model',
                'id': 'model-a',
                'display_name': 'Model A',
                'created_at': '1970-01-01T00:00:00Z',
              },
            ],
            'has_more': true,
            'first_id': 'model-b',
            'last_id': 'model-a',
          }),
        ])
        ..reply([
          jsonEncode({
            'data': [
              {
                'type': 'model',
                'id': 'model-c',
                'display_name': 'Model C',
                'created_at': '2026-09-21T00:00:00Z',
              },
            ],
            'has_more': false,
            'first_id': 'model-c',
            'last_id': 'model-c',
          }),
        ]);
      final listed = (await listedClient(
        OnlineProvider.anthropic,
      ).models()).valueOrNull;
      expect(listed?.map((m) => m.name), ['Model C', 'Model B', 'Model A']);
      expect(listed?.first.releasedAt, DateTime.utc(2026, 9, 21));
      expect(listed?.last.releasedAt, isNull, reason: 'the epoch is no date');
      expect(server.requests.map((request) => '${request.uri}'), [
        'https://api.anthropic.com/v1/models',
        'https://api.anthropic.com/v1/models?after_id=model-a',
      ]);
      for (final request in server.requests) {
        expect(request.headers['x-api-key'], key);
        expect(request.headers['anthropic-version'], isNotNull);
      }
    });

    test('of OpenAI goes on with its own parameter', () async {
      server
        ..reply([
          '{"data":[{"id":"a","created":1700000000}],"has_more":true,'
              '"last_id":"a"}',
        ])
        ..reply([
          '{"data":[{"id":"b","created":1790000000}],"has_more":false}',
        ]);
      final listed = (await listedClient(
        OnlineProvider.openAi,
      ).models()).valueOrNull;
      expect(listed?.map((m) => m.id), ['b', 'a']);
      expect(
        '${server.requests.last.uri}',
        'https://api.openai.com/v1/models?after=a',
      );
    });

    test('is not shown in part when a later page fails', () async {
      server
        ..reply(['{"data":[{"id":"a"}],"has_more":true,"last_id":"a"}'])
        ..reply([_error('Slow down')], status: 429);
      final listed = await client().models();
      expect(listed.failureOrNull?.kind, FailureKind.serviceBusy);
    });

    test('ends with a server that turns no pages', () async {
      const page = '{"data":[{"id":"a"}],"has_more":true,"last_id":"a"}';
      server
        ..reply([page])
        ..reply([page]);
      expect((await client().models()).valueOrNull, hasLength(1));
      expect(server.requests, hasLength(2));
    });

    test('of OpenRouter says which can use tools, and leaves out what is not '
        'answered over chat', () async {
      const chat = ['/api/v1/chat/completions', '/api/v1/messages'];
      server.reply([
        jsonEncode({
          'data': [
            {
              'id': 'maker/model',
              'name': 'Maker: Model',
              'created': 1790000000,
              'supported_parameters': ['temperature', 'tools'],
              'endpoints': chat,
            },
            {
              'id': 'maker/model:batch',
              'name': 'Maker: Model (batch)',
              'created': 1790000000,
              'supported_parameters': ['temperature', 'tools'],
              'endpoints': ['/api/v1/batches'],
            },
            {
              'id': 'maker/plain',
              'name': 'Maker: Plain',
              'created': 1780000000,
              'supported_parameters': ['temperature'],
              'endpoints': chat,
            },
          ],
          'total_count': 3,
          'links': {'next': null},
        }),
      ]);
      final listed = (await listedClient(
        OnlineProvider.openRouter,
      ).models()).valueOrNull;
      expect(
        [for (final m in listed ?? const <ListedModel>[]) (m.id, m.callsTools)],
        [('maker/model', true), ('maker/plain', false)],
      );
    });

    test('of a server at home has no dates: they are not about the model', () async {
      server.reply([
        '{"data":[{"id":"old","created":1700000000},'
            '{"id":"new","created":1790000000}]}',
      ]);
      final listed = (await client().models()).valueOrNull;
      expect(listed?.map((m) => m.id), ['old', 'new']);
      expect(listed?.map((m) => m.releasedAt), everyElement(isNull));
      expect(listed?.map((m) => m.callsTools), everyElement(isNull));
    });

    test('says what is wrong when there is none', () async {
      server
        ..reply(['{"error":"Unexpected endpoint or method. (GET /models)"}'])
        ..reply(['<html>'])
        ..reply([_error('No key')], status: 401)
        ..reply(['Not Found'], status: 404)
        ..fail(DioExceptionType.connectionTimeout);
      for (final says in [
        'Most end in /v1',
        'cannot read',
        'asks for an API key',
        'Most end in /v1',
        'did not answer',
      ]) {
        final failure = (await client().models()).failureOrNull;
        expect(failure?.message, contains(says));
      }
    });
  });

  // From here on over a real connection.
  group('on the wire', () {
    late HttpServer listening;
    late String address;

    setUp(() async {
      listening = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      address = 'http://127.0.0.1:${listening.port}/v1';
    });
    tearDown(() => listening.close(force: true));

    OpenAiCompatibleProvider wired() =>
        provider(address: address, key: key, adapter: Dio().httpClientAdapter);

    test('nothing listening says where to look', () async {
      await listening.close(force: true);
      final failure = await failureOf(ask(wired()));
      expect(failure.kind, FailureKind.networkUnavailable);
      // What `localhost` copied from the computer's own screen comes to.
      expect(failure.message, contains('this phone itself'));
    });

    test('a computer that is not there says so', () async {
      server.fail(DioExceptionType.connectionTimeout);
      final failure = await failureOf(ask(provider()));
      expect(failure.message, contains('same network'));
    });

    test('a redirect is not followed', () async {
      final asked = <Uri>[];
      listening.listen((request) async {
        asked.add(request.uri);
        request.response
          ..statusCode = HttpStatus.temporaryRedirect
          ..headers.set('location', 'http://127.0.0.1:${listening.port}/else');
        await request.response.close();
      });
      final failure = await failureOf(ask(wired()));
      expect(failure.message, contains('does not follow'));
      final listed = await client(
        address: address,
        adapter: Dio().httpClientAdapter,
      ).models();
      expect(listed.failureOrNull?.message, contains('does not follow'));
      expect(asked.map((uri) => uri.path), [
        '/v1/chat/completions',
        '/v1/models',
      ]);
    });

    for (final hasStarted in [false, true]) {
      final when = hasStarted ? 'thinks' : 'reads the question';
      test('Stop closes the connection while the model $when', () async {
        // There is no event then for a generator to unwind at. A bare socket,
        // because it is told when the other end goes away.
        final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(socket.close);
        final asked = Completer<void>();
        final closed = Completer<void>();
        void close() {
          if (!closed.isCompleted) closed.complete();
        }

        socket.listen((connection) {
          connection.listen(
            (_) {
              if (asked.isCompleted) return;
              if (hasStarted) {
                connection.write(
                  'HTTP/1.1 200 OK\r\ncontent-type: text/event-stream\r\n\r\n'
                  '${_delta({'content': 'Hm.'})}',
                );
              } else {
                asked.complete();
              }
            },
            onDone: close,
            onError: (Object _) => close(),
          );
        });

        final conversation = await provider(
          address: 'http://127.0.0.1:${socket.port}/v1',
          adapter: Dio().httpClientAdapter,
        ).startConversation(system: 'S');
        final reading = conversation
            .turn(appended: const [TextBlock('When?')])
            .listen((_) {
              if (!asked.isCompleted) asked.complete();
            });
        await asked.future;
        expect(closed.isCompleted, isFalse);

        await reading.cancel();
        await closed.future.timeout(const Duration(seconds: 5));
      });
    }
  });
}

ServerAddress _parsed(String address) => switch (ServerAddress.parse(address)) {
  Ok(:final value) => value,
  Err(:final failure) => throw failure,
};

String _event(Map<String, Object?> event) => 'data: ${jsonEncode(event)}\n\n';

String _delta(Map<String, Object?> delta) => _event({
  'object': 'chat.completion.chunk',
  'choices': [
    {'index': 0, 'delta': delta, 'finish_reason': null},
  ],
});

String _finish(String reason) => _event({
  'object': 'chat.completion.chunk',
  'choices': [
    {'index': 0, 'delta': <String, Object?>{}, 'finish_reason': reason},
  ],
});

const String _done = 'data: [DONE]\n\n';

List<String> _answer(String text) => [
  _delta({'content': text}),
  _finish('stop'),
  _done,
];

/// A piece of a tool call. LM Studio and OpenAI send the id and the name with
/// the first one only.
String _call(
  int? index, {
  required String arguments,
  String? id,
  String? name,
}) => _delta({
  'tool_calls': [
    {
      'index': ?index,
      'id': ?id,
      'function': {'name': ?name, 'arguments': arguments},
    },
  ],
});

String _error(String message) => jsonEncode({
  'error': {'message': message, 'type': 'invalid_request_error'},
});

/// Plays back what the test gave it, in order, and keeps what it was asked.
class _ScriptedAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  final List<Map<String, Object?>> bodies = [];
  final List<Future<ResponseBody> Function(RequestOptions)> _script = [];

  /// The model's previous message, as the last request gave it back.
  Map<String, Object?> get lastReplySentBack =>
      (bodies.last['messages'] as List).cast<Map<String, Object?>>().lastWhere(
        (message) => message['role'] == 'assistant',
      );

  void reply(
    List<String> frames, {
    int status = 200,
    int? bytesAtOnce,
    Map<String, List<String>> headers = const {},
  }) => _script.add((_) async {
    final bytes = utf8.encode(frames.join());
    final size = bytesAtOnce ?? bytes.length;
    return ResponseBody(
      Stream.fromIterable([
        for (var at = 0; at < bytes.length; at += size)
          Uint8List.fromList(
            bytes.sublist(at, (at + size).clamp(0, bytes.length)),
          ),
      ]),
      status,
      headers: headers,
    );
  });

  void fail(DioExceptionType type) => _script.add(
    (options) async => throw DioException(requestOptions: options, type: type),
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (options.data case final Map<String, Object?> body) bodies.add(body);
    return _script.removeAt(0)(options);
  }

  @override
  void close({bool force = false}) {}
}
