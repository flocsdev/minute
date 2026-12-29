/// The route through anything that speaks the Chat Completions API: OpenAI,
/// OpenRouter, or a server the user entered, which is LM Studio, Ollama or
/// llama.cpp on a computer of their own or another hosted service.
///
/// Built like `anthropic_provider.dart`, and like it only half trivial: the
/// transport is stateless, so a conversation accumulates messages and sends them
/// all again.
///
/// What is sent is the part of the Chat Completions API that every server takes
/// (`docs/eng/03-ml-stack.md` §2.5 has the list, and where each was looked up):
///
/// - **No limit on the length of a reply.** There is no field for it that they
///   all accept: OpenAI's newer models refuse `max_tokens` and other servers do
///   not know its successor. Models that think spend the same allowance on
///   that, so a limit meant for an answer would end the turn before it. The
///   server's own limit applies.
/// - **No `stream_options`.** It asks for token counts, which nothing shows. They
///   are read when they come anyway.
library;

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart' show CancelToken;

import '../../result.dart';
import '../llm_provider.dart';
import 'openai_compatible_client.dart';

class OpenAiCompatibleProvider implements LlmProvider {
  const OpenAiCompatibleProvider({
    required this._server,
    required this.modelId,
  });

  /// Why there is none, when none is set or its address may not be used: said
  /// when it is asked, as a missing key is on the Anthropic route.
  final Result<OpenAiCompatibleClient> _server;

  /// Empty when none has been chosen.
  @override
  final String modelId;

  @override
  bool get isLocal => false;

  /// [maxTokens] is not sent. See the library comment.
  @override
  Stream<LlmEvent> stream({
    required String system,
    required List<LlmMessage> messages,
    List<ToolSpec> tools = const [],
    int maxTokens = 512,
  }) => _send(
    system: system,
    messages: [for (final message in messages) ..._encode(message)],
    tools: tools,
    reply: _Reply(tools),
  );

  @override
  Future<LlmConversation> startConversation({
    required String system,
    List<ToolSpec> tools = const [],
  }) async => _Conversation(this, system, tools);

  /// Streams one reply into [reply] and out of here.
  ///
  /// A listener that goes away ends the request, at once and whatever it was
  /// waiting for. Unwinding a generator would do it at the next event, and a
  /// model that is reading a long prompt or thinking sends none: the user's
  /// computer would work on for minutes after Stop.
  Stream<LlmEvent> _send({
    required String system,
    required List<Map<String, Object?>> messages,
    required List<ToolSpec> tools,
    required _Reply reply,
  }) {
    final request = CancelToken();
    var isOver = false;
    StreamSubscription<LlmEvent>? reading;
    final events = StreamController<LlmEvent>();
    events
      ..onListen = () {
        reading =
            _read(
              system: system,
              messages: messages,
              tools: tools,
              reply: reply,
              cancelToken: request,
            ).listen(
              events.add,
              onError: events.addError,
              onDone: () {
                isOver = true;
                unawaited(events.close());
              },
            );
      }
      ..onPause = (() => reading?.pause())
      ..onResume = (() => reading?.resume())
      ..onCancel = () {
        if (isOver) return;
        request.cancel();
        // Not waited for: the request is already closed, and what it ends with
        // is of no use to anybody.
        reading?.cancel().ignore();
      };
    return events.stream;
  }

  Stream<LlmEvent> _read({
    required String system,
    required List<Map<String, Object?>> messages,
    required List<ToolSpec> tools,
    required _Reply reply,
    required CancelToken cancelToken,
  }) async* {
    final client = switch (_server) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
    if (modelId.isEmpty) {
      throw AppFailure(
        FailureKind.modelMissing,
        'No model is chosen for ${client.address.host}. Choose one in '
        'Settings, under Ask.',
      );
    }

    await for (final event in client.chat(
      {
        'model': modelId,
        'stream': true,
        'messages': [
          {'role': 'system', 'content': system},
          ...messages,
        ],
        if (tools.isNotEmpty)
          'tools': [
            for (final tool in tools)
              {'type': 'function', 'function': tool.toJson()},
          ],
      },
      cancelToken: cancelToken,
      isFinished: () => reply.isFinished,
    )) {
      final text = reply.add(event);
      if (text.isNotEmpty) yield LlmTextDelta(text);
    }
    final rest = reply.end();
    if (rest.isNotEmpty) yield LlmTextDelta(rest);

    if (reply.wasWithheld) {
      throw AppFailure(
        FailureKind.engineFailed,
        '${client.address.host} stopped this answer: its content filter held '
        'it back.',
      );
    }
    if (reply.wroteACallAsText) throw OpenAiCompatibleClient.noToolCalls();
    for (final call in reply.calls) {
      yield LlmToolUse(call.block);
    }
    yield LlmStop(reason: reply.stopReason, usage: reply.usage);
  }

  /// A message as the API has it. The results of one round are one message here
  /// and one for each there.
  static Iterable<Map<String, Object?>> _encode(LlmMessage message) sync* {
    if (message.role == LlmRole.assistant) {
      final calls = message.blocks.whereType<ToolUseBlock>();
      yield {
        'role': 'assistant',
        'content': message.text,
        if (calls.isNotEmpty)
          'tool_calls': [
            for (final call in calls)
              {
                'id': call.id,
                'type': 'function',
                'function': {
                  'name': call.name,
                  'arguments': jsonEncode(call.input),
                },
              },
          ],
      };
      return;
    }
    for (final block in message.blocks) {
      if (block is ToolResultBlock) {
        yield {
          'role': 'tool',
          'tool_call_id': block.toolUseId,
          'content': block.output,
        };
      }
    }
    if (message.text.isNotEmpty) {
      yield {'role': message.role.name, 'content': message.text};
    }
  }
}

/// Keeps the messages as they went over the wire rather than as blocks.
///
/// A server can put more into a tool call than the seam has a field for, and
/// wants it back: Gemini refuses the next turn without the signature it sent
/// along, and DeepSeek without the reasoning.
class _Conversation implements LlmConversation {
  _Conversation(this._provider, this._system, this._tools);

  final OpenAiCompatibleProvider _provider;
  final String _system;
  final List<ToolSpec> _tools;
  final List<Map<String, Object?>> _messages = [];

  @override
  Stream<LlmEvent> turn({
    List<ContentBlock> appended = const [],
    int maxTokens = 512,
  }) {
    if (appended.isNotEmpty) {
      _messages.addAll(
        OpenAiCompatibleProvider._encode(
          LlmMessage(role: LlmRole.user, blocks: appended),
        ),
      );
    }
    final reply = _Reply(_tools);
    // Mapped rather than re-yielded, so that a listener that goes away is known
    // about at once.
    return _provider
        ._send(
          system: _system,
          messages: List.of(_messages),
          tools: _tools,
          reply: reply,
        )
        .map((event) {
          if (event is LlmStop && !reply.isEmpty) _messages.add(reply.message);
          return event;
        });
  }

  @override
  Future<void> dispose() async {}
}

/// One reply, put together from its pieces.
class _Reply {
  _Reply(this._tools);

  final List<ToolSpec> _tools;
  final _text = _VisibleText();
  final _reasoning = StringBuffer();
  final List<_Call> calls = [];

  String? _finish;
  LlmUsage usage = const LlmUsage();

  bool get isFinished => _finish != null;
  bool get isEmpty => _text.shown.isEmpty && calls.isEmpty;

  /// Takes in one event and gives the text in it that is part of the answer.
  String add(Map<String, Object?> event) {
    if (event['usage'] case final Map<String, Object?> counts) {
      usage = LlmUsage(
        inputTokens: _count(counts['prompt_tokens']),
        outputTokens: _count(counts['completion_tokens']),
      );
    }
    // Empty in the event that only brings the token counts.
    if (event['choices'] case [final Map<String, Object?> choice, ...]) {
      if (choice['finish_reason'] case final String reason) _finish = reason;
      if (choice['delta'] case final Map<String, Object?> delta) {
        if (delta['tool_calls'] case final List<Object?> pieces) {
          pieces.whereType<Map<String, Object?>>().forEach(_addToCall);
        }
        if (delta['reasoning_content'] case final String thought) {
          _reasoning.write(thought);
        }
        return _text.add(_textOf(delta['content']));
      }
    }
    return '';
  }

  /// The text still held back when the reply ended.
  String end() => _text.end();

  LlmStopReason get stopReason => switch (_finish) {
    // Some servers call the end of a turn with calls in it `stop`.
    _ when calls.isNotEmpty => LlmStopReason.toolUse,
    'tool_calls' || 'function_call' => LlmStopReason.toolUse,
    'length' => LlmStopReason.maxTokens,
    _ => LlmStopReason.endTurn,
  };

  bool get wasWithheld => _finish == 'content_filter';

  /// Whether the answer is a call to one of the tools, written out as text: what
  /// comes of a model that was never taught to call them, or of a server that
  /// does not know its way of doing it. Only noticed, never acted on.
  bool get wroteACallAsText {
    if (_tools.isEmpty || calls.isNotEmpty) return false;
    final text = _text.shown.toString();
    if (_callMarkup.hasMatch(text)) return true;
    final names = _tools.map((tool) => RegExp.escape(tool.name)).join('|');
    return RegExp('"name"\\s*:\\s*"($names)"').hasMatch(text) &&
        RegExp(r'"(arguments|parameters)"\s*:').hasMatch(text);
  }

  static final RegExp _callMarkup = RegExp(
    r'<\|?tool_call|\[TOOL_CALLS?\]|<function=|<\|python_tag\|>|```tool_code',
  );

  /// As it goes back to the server with the next turn.
  Map<String, Object?> get message => {
    'role': 'assistant',
    'content': _text.shown.toString(),
    if (_reasoning.isNotEmpty) 'reasoning_content': _reasoning.toString(),
    if (calls.isNotEmpty)
      'tool_calls': [for (final call in calls) call.toJson()],
  };

  /// A call arrives as its id and name, and then its arguments a few characters
  /// at a time. `index` says which call a piece belongs to, where it is sent
  /// and right: Gemini leaves it out, and servers that number every call 0
  /// tell them apart only by their ids.
  void _addToCall(Map<String, Object?> piece) {
    final index = piece['index'];
    final id = switch (piece['id']) {
      final String id when id.isNotEmpty => id,
      _ => null,
    };
    var call = index is int
        ? calls.where((call) => call.index == index).lastOrNull
        : (id == null ? calls.lastOrNull : null);
    if (call == null || (id != null && call.id != null && call.id != id)) {
      call = _Call(index: index is int ? index : null, place: calls.length);
      calls.add(call);
    }
    call.add(piece, id: id);
  }

  static int _count(Object? value) => value is num ? value.toInt() : 0;

  /// A string, or a list of parts of which only the text is for reading.
  static String _textOf(Object? content) => switch (content) {
    final String text => text,
    final List<Object?> parts => [
      for (final part in parts)
        if (part case {'type': 'text', 'text': final String text}) text,
    ].join(),
    _ => '',
  };
}

/// One tool call, put together from its pieces.
class _Call {
  _Call({required this.index, required this.place});

  final int? index;

  /// Its place among the calls of the reply, for a server that gives no ids.
  final int place;

  String? id;
  String _name = '';
  Object? _extraContent;
  final _arguments = StringBuffer();

  void add(Map<String, Object?> piece, {required String? id}) {
    this.id ??= id;
    if (piece['extra_content'] case final Object extra) _extraContent = extra;
    if (piece['function'] case final Map<String, Object?> function) {
      if (function['name'] case final String name when _name.isEmpty) {
        _name = name;
      }
      switch (function['arguments']) {
        case final String fragment:
          _arguments.write(fragment);
        case final Map<String, Object?> whole:
          _arguments.write(jsonEncode(whole));
      }
    }
  }

  String get _id => id ?? 'call_$place';

  /// Null when what came is not the JSON object it has to be.
  Map<String, Object?>? get _input {
    try {
      final decoded = jsonDecode('$_arguments');
      return decoded is Map<String, Object?> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  /// Arguments that cannot be read are passed on as none, which the tool
  /// answers with a sentence that says what it needs. The model reads that and
  /// tries again.
  ToolUseBlock get block =>
      ToolUseBlock(id: _id, name: _name, input: _input ?? const {});

  Map<String, Object?> toJson() => {
    'id': _id,
    'type': 'function',
    'function': {
      'name': _name,
      // Word for word, or nothing: Ollama refuses the whole conversation over
      // arguments that do not parse.
      'arguments': _input == null ? '{}' : '$_arguments',
    },
    'extra_content': ?_extraContent,
  };
}

/// The text of a reply without the thinking in front of it.
///
/// Servers put a model's thinking in a field of its own, except the ones that do
/// not know the model or were told not to (it is a switch in LM Studio). Then it
/// comes first, as `<think>…</think>`, and is pages long.
class _VisibleText {
  static const String _open = '<think>';
  static const String _close = '</think>';

  /// Everything given out so far.
  final shown = StringBuffer();

  /// What cannot be judged yet, or null once the thinking is over or there
  /// turned out to be none.
  String? _held = '';

  /// Between the thinking and the first word of the answer: the blank lines
  /// there belong to neither.
  bool _isAfterThinking = false;

  String add(String text) {
    final held = _held;
    if (held == null) return _show(text);

    final all = held + text;
    final start = all.trimLeft();
    if (!start.startsWith(_open)) {
      final undecided = _open.startsWith(start);
      _held = undecided ? all : null;
      return undecided ? '' : _show(all);
    }
    final thought = start.substring(_open.length);
    final end = thought.indexOf(_close);
    if (end >= 0) {
      _held = null;
      _isAfterThinking = true;
      return _show(thought.substring(end + _close.length));
    }
    // Only the end of it can matter: the closing tag may arrive in two pieces.
    final from = thought.length - _close.length;
    _held = '$_open${from > 0 ? thought.substring(from) : thought}';
    return '';
  }

  /// A reply that ended inside its thinking has nothing to show.
  String end() {
    final held = _held ?? '';
    _held = null;
    return held.trimLeft().startsWith(_open) ? '' : _show(held);
  }

  String _show(String text) {
    final visible = _isAfterThinking ? text.trimLeft() : text;
    if (visible.isNotEmpty) _isAfterThinking = false;
    shown.write(visible);
    return visible;
  }
}
