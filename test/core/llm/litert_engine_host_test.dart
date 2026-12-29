/// The seam over LiteRT-LM, against a model that only pretends.
///
/// The fakes stand where the engine's package expects an engine, so what is
/// tested is this app's code *and* the package's own checks above it: a format
/// refused, a structured reply cut short, a session closed twice.
library;

import 'dart:async';

import 'package:flutter_edge_ai/engine.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/llm/local/litert_engine_host.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/result.dart';

import '../../support/llm_fakes.dart';

const Map<String, Object?> _schema = {
  'type': 'array',
  'items': {'type': 'string'},
};

void main() {
  late _Model model;

  setUp(() => model = _Model());

  Future<LlmSessionHandle> open({
    int contextTokens = 4096,
    List<LlmExchange> history = const [],
    Map<String, Object?>? jsonSchema,
  }) =>
      LiteRtEngineHost(
        model,
        contextTokens: contextTokens,
        requestedBackend: LlmBackend.gpu,
      ).createSession(
        system: 'Be brief.',
        history: history,
        jsonSchema: jsonSchema,
      );

  group('a session', () {
    test('is greedy, with the instruction and the cap', () async {
      model.replies = [
        const _Reply(['Hi', ' there']),
      ];
      final session = await open();

      expect(await session.complete('Hello', maxTokens: 40).toList(), [
        'Hi',
        ' there',
      ]);

      final request = model.opened.single.request;
      expect(request.systemInstruction, 'Be brief.');
      expect(request.maxOutputTokens, 40);
      expect(request.topK, 1);
      expect(request.repetitionPenalty, 1.1);
      expect(request.enableThinking, isFalse);
      expect(request.responseFormat, isNull);
    });

    test('keeps its turns in one native session', () async {
      final session = await open();
      await session.complete('one').drain<void>();
      await session.complete('two').drain<void>();

      expect(model.opened.single.messages, [('user', 'one'), ('user', 'two')]);
    });

    test('a different cap opens another, with the turns replayed', () async {
      model.replies = [
        const _Reply(['first']),
        const _Reply(['second']),
      ];
      final session = await open();
      await session.complete('one', maxTokens: 100).drain<void>();
      await session.complete('two', maxTokens: 200).drain<void>();

      final [first, second] = model.opened;
      expect(first.isClosed, isTrue);
      expect(second.request.maxOutputTokens, 200);
      expect(second.messages, [
        ('user', 'one'),
        ('model', 'first'),
        ('user', 'two'),
      ]);
    });

    test('replays the history it was given as real turns', () async {
      final session = await open(
        history: const [LlmExchange(user: 'Who?', reply: 'Maya.')],
      );
      await session.complete('Since when?').drain<void>();

      expect(model.opened.single.messages, [
        ('user', 'Who?'),
        ('model', 'Maya.'),
        ('user', 'Since when?'),
      ]);
    });

    test('reset forgets the turns and keeps the instruction', () async {
      final session = await open();
      await session.complete('one').drain<void>();
      await session.reset();
      await session.complete('two').drain<void>();

      expect(model.opened.first.isClosed, isTrue);
      expect(model.opened.last.messages, [('user', 'two')]);
      expect(model.opened.last.request.systemInstruction, 'Be brief.');
    });
  });

  group('timing', () {
    test('counts one turn, not everything the session has counted', () async {
      model.replies = [
        const _Reply(['a', 'b']),
        const _Reply(['c', 'd', 'e']),
      ];
      final session = await open();
      expect(session.lastTiming, isNull);

      await session.complete('12345').drain<void>();
      expect(session.lastTiming?.promptTokens, 5);
      expect(session.lastTiming?.tokens, 2);
      expect(session.lastTiming?.reachedLimit, isFalse);

      await session.complete('123').drain<void>();
      expect(session.lastTiming?.promptTokens, 3);
      expect(session.lastTiming?.tokens, 3);
    });

    test('says when the cap ended the reply', () async {
      model.replies = [
        const _Reply(['a', 'b', 'c']),
      ];
      final session = await open();
      await session.complete('go on', maxTokens: 3).drain<void>();
      expect(session.lastTiming?.reachedLimit, isTrue);
    });
  });

  group('the window', () {
    // The fake counts a character as a token.
    test('drops the history before a turn that would overrun it', () async {
      final session = await open(contextTokens: 400);
      await session.complete('a' * 150, maxTokens: 100).drain<void>();
      await session.complete('b' * 150, maxTokens: 100).drain<void>();

      expect(model.opened, hasLength(2));
      expect(model.opened.last.messages, [('user', 'b' * 150)]);
    });

    test('keeps it while there is room', () async {
      final session = await open(contextTokens: 1000);
      await session.complete('a' * 150, maxTokens: 100).drain<void>();
      await session.complete('b' * 150, maxTokens: 100).drain<void>();
      expect(model.opened, hasLength(1));
    });

    test('an input that cannot fit is refused in words, unread', () async {
      final session = await open(contextTokens: 400);

      await expectLater(
        session.complete('a' * 300, maxTokens: 100),
        emitsError(
          isA<LlmInputTooLong>().having(
            (f) => f.kind,
            'kind',
            FailureKind.engineFailed,
          ),
        ),
      );
      expect(model.opened.single.messages, isEmpty);

      // The session is still good for one that does.
      await session.complete('short', maxTokens: 100).drain<void>();
    });

    test(
      'when the engine counts more, once more without the history',
      () async {
        model.replies = [
          const _Reply(['first']),
          const _Reply([], error: ContextLimitException('full')),
          const _Reply(['second']),
        ];
        final session = await open();
        await session.complete('one').drain<void>();

        expect(await session.complete('two').join(), 'second');
        expect(model.opened.last.messages, [('user', 'two')]);
      },
    );

    test('and then the input is what does not fit', () async {
      model.replies = [const _Reply([], error: ContextLimitException('full'))];
      final session = await open();
      await expectLater(
        session.complete('one'),
        emitsError(isA<LlmInputTooLong>()),
      );
      expect(model.opened.every((s) => s.isClosed), isTrue);
    });
  });

  group('stopping', () {
    test('cancelling stops the engine, not only the stream', () async {
      model.replies = [
        const _Reply(['one', 'two'], hangs: true),
        const _Reply(['done']),
      ];
      final session = await open();

      expect(await session.complete('go').first, 'one');

      final native = model.opened.single;
      expect(native.stops, 1);
      expect(native.isClosed, isTrue);

      // The unfinished turn is not in the history of the next one.
      expect(await session.complete('again').join(), 'done');
      expect(model.opened.last.messages, [('user', 'again')]);
    });

    test('cancelling while the session opens never generates', () async {
      model.openGate = Completer<void>();
      final session = await open();
      final subscription = session.complete('go').listen((_) {});
      await pumpEventQueue();

      final cancelled = subscription.cancel();
      model.openGate?.complete();
      await cancelled;

      expect(model.opened.single.generations, 0);
      expect(model.opened.single.isClosed, isTrue);
    });

    test('dispose stops a turn somebody is still reading', () async {
      model.replies = [
        const _Reply(['one'], hangs: true),
      ];
      final session = await open();
      final events = <Object>[];
      session.complete('go').listen(events.add, onError: events.add);
      await pumpEventQueue();

      await session.dispose();
      await pumpEventQueue();

      expect(events, ['one', isStateError]);
      expect(model.opened.single.stops, 1);
      expect(model.opened.single.isClosed, isTrue);
    });

    test('a second turn beside a running one is refused', () async {
      model.replies = [
        const _Reply(['one'], hangs: true),
      ];
      final session = await open();
      final first = session.complete('go').listen((_) {});
      await pumpEventQueue();

      await expectLater(session.complete('me too'), emitsError(isStateError));
      await expectLater(session.reset(), throwsStateError);
      await first.cancel();
    });
  });

  group('the native session is closed', () {
    test('by dispose, and only once', () async {
      final session = await open();
      await session.complete('one').drain<void>();
      await session.dispose();
      await session.dispose();
      expect(model.opened.single.closes, 1);
      await expectLater(session.complete('two'), emitsError(isStateError));
    });

    test('when a turn fails, and the next one starts afresh', () async {
      model.replies = [
        _Reply(const ['par'], error: StateError('decode failed')),
        const _Reply(['fine']),
      ];
      final session = await open();
      await expectLater(session.complete('one').join(), throwsStateError);
      expect(model.opened.single.isClosed, isTrue);
      expect(await session.complete('two').join(), 'fine');
    });

    test('with the model', () async {
      final host = LiteRtEngineHost(
        model,
        contextTokens: 4096,
        requestedBackend: LlmBackend.cpu,
      );
      final session = await host.createSession(system: 's');
      await session.complete('one').drain<void>();
      await host.dispose();
      expect(model.opened.single.isClosed, isTrue);
      expect(model.closed, isTrue);
    });
  });

  group('a schema', () {
    test('reaches the engine', () async {
      model.replies = [
        const _Reply(['["a"', ']']),
      ];
      final session = await open(jsonSchema: _schema);
      expect(await session.complete('go').join(), '["a"]');
      expect(model.opened.single.request.responseFormat, isNotNull);
    });

    test('is refused up front by an engine that cannot hold to it', () async {
      model.structured = const StructuredOutputSupport.none('not here');
      await expectLater(
        open(jsonSchema: _schema),
        throwsA(isA<LlmSchemaException>()),
      );
      expect(model.opened, isEmpty);
    });

    test('a reply the cap cut short is still a reply', () async {
      model.replies = [
        const _Reply(['["a", "b'], end: TurnEnd.outputLimit),
      ];
      final session = await open(jsonSchema: _schema);
      expect(await session.complete('go').join(), '["a", "b');
      expect(session.lastTiming?.reachedLimit, isTrue);
    });

    test('a reply that broke it is a schema failure', () async {
      model.replies = [
        const _Reply(['Sure! Here you go:']),
      ];
      final session = await open(jsonSchema: _schema);
      await expectLater(
        session.complete('go').join(),
        throwsA(isA<LlmSchemaException>()),
      );
      expect(model.opened.single.isClosed, isTrue);
    });
  });

  test('the backend is the one that ran, not the one asked for', () {
    LlmBackend active(PreferredBackend? backend) => LiteRtEngineHost(
      model..activeBackend = backend,
      contextTokens: 4096,
      requestedBackend: LlmBackend.gpu,
    ).activeBackend;

    expect(active(PreferredBackend.cpu), LlmBackend.cpu);
    expect(active(PreferredBackend.gpu), LlmBackend.gpu);
    // Not reported: what was asked for is the best answer there is.
    expect(active(null), LlmBackend.gpu);
  });

  group('LiteRtLoader', () {
    final config = fakeLlmConfig(modelPath: '/x.litertlm');

    test('attaches our downloads before the package starts', () async {
      // The package replays stored download updates when it starts. Attached
      // second, ours would be gone.
      final order = <String>[];
      final loader = LiteRtLoader(
        beforeInitialize: () async {
          order.add('downloads: attaching');
          await Future<void>.delayed(Duration.zero);
          order.add('downloads: attached');
        },
        initialize: () async => order.add('initialize'),
        open: (config) async {
          order.add('open');
          return model;
        },
      );

      await loader.load(config);
      await loader.load(config);

      expect(order, [
        'downloads: attaching',
        'downloads: attached',
        'initialize',
        'open',
        'open',
      ]);
    });

    test('initialises once for loads that overlap', () async {
      var initialised = 0;
      final loader = LiteRtLoader(
        initialize: () async => initialised++,
        open: (config) async => model,
      );
      await Future.wait([loader.load(config), loader.load(config)]);
      expect(initialised, 1);
    });

    test('a failed start is tried again by the next load', () async {
      var fails = true;
      final loader = LiteRtLoader(
        initialize: () async => fails ? throw StateError('no library') : null,
        open: (config) async => model,
      );
      await expectLater(loader.load(config), throwsA(isA<AppFailure>()));
      fails = false;
      expect(await loader.load(config), isA<LiteRtEngineHost>());
    });
  });

  group('classifyLiteRtLoadError', () {
    AppFailure classify(Object error) =>
        classifyLiteRtLoadError(error, displayName: 'Gemma 4 E2B');

    BackendInitException attempts(List<Object> errors) => BackendInitException(
      attempts: [
        for (final error in errors)
          BackendInitAttemptFailure(
            backend: PreferredBackend.gpu,
            error: error,
            stackTrace: StackTrace.empty,
          ),
      ],
    );

    test('a damaged file says to fetch it again', () {
      for (final problem in [
        LiteRtLmBundleProblem.notLitertlm,
        LiteRtLmBundleProblem.malformed,
        LiteRtLmBundleProblem.incomplete,
      ]) {
        final failure = classify(LiteRtLmBundleException(problem, 'x'));
        expect(failure.kind, FailureKind.modelCorrupt, reason: problem.name);
        expect(failure.message, contains('Gemma 4 E2B'));
        expect(failure.message, contains('download it again'));
      }
    });

    test('memory is memory, by code or in words, in either attempt', () {
      for (final error in [
        const LiteRtLmEngineCreateException('x', nativeCode: 8),
        Exception('RESOURCE_EXHAUSTED: failed to allocate 512 MB'),
      ]) {
        expect(classify(error).kind, FailureKind.outOfMemory);
        expect(
          classify(attempts([Exception('no OpenCL'), error])).kind,
          FailureKind.outOfMemory,
        );
      }
    });

    test('a file this build cannot run is kept', () {
      final rest = LiteRtLmBundleProblem.values.toSet().difference({
        LiteRtLmBundleProblem.notLitertlm,
        LiteRtLmBundleProblem.malformed,
        LiteRtLmBundleProblem.incomplete,
      });
      expect(rest, isNotEmpty);
      for (final problem in rest) {
        final failure = classify(LiteRtLmBundleException(problem, 'x'));
        expect(failure.kind, FailureKind.unsupportedModel);
        expect(failure.message, contains('kept'));
      }
    });

    test('anything else names the model and keeps the cause for the log', () {
      final failure = classify(attempts([Exception('no OpenCL')]));
      expect(failure.kind, FailureKind.engineFailed);
      expect(failure.message, contains('Gemma 4 E2B'));
      expect('${failure.cause}', contains('no OpenCL'));
    });

    test('a failure already in our words is passed on', () {
      const ours = AppFailure(FailureKind.modelMissing, 'Gone.');
      expect(classify(ours), same(ours));
    });
  });
}

/// One scripted reply of the native engine.
class _Reply {
  const _Reply(
    this.fragments, {
    this.error,
    this.end = TurnEnd.endOfSequence,
    this.hangs = false,
  });

  final List<String> fragments;

  /// Raised after [fragments].
  final Object? error;
  final TurnEnd end;

  /// Keeps the reply open after [fragments], until it is stopped.
  final bool hangs;
}

final class _Model extends InferenceModel {
  /// Consumed in order across sessions; then every reply is `ok`.
  List<_Reply> replies = [];
  int _next = 0;

  final List<_Session> opened = [];
  bool closed = false;

  /// Holds [openEngineSession] until completed.
  Completer<void>? openGate;

  StructuredOutputSupport structured = const StructuredOutputSupport(
    keywords: ResponseFormat.dialect,
  );

  _Reply take() =>
      _next < replies.length ? replies[_next++] : const _Reply(['ok']);

  @override
  PreferredBackend? activeBackend = PreferredBackend.cpu;

  @override
  ModelFileType get fileType => ModelFileType.litertlm;

  @override
  int get maxTokens => 4096;

  @override
  InferenceModelSession? get session => null;

  @override
  List<InferenceModelSession> get engineSessions => opened;

  @override
  bool get supportsRepetitionPenalty => true;

  @override
  StructuredOutputSupport get engineStructuredOutputSupport => structured;

  @override
  Future<InferenceModelSession> createSession({
    double? temperature,
    int? randomSeed,
    int? topK,
    double? topP,
    String? loraPath,
    bool? enableVisionModality,
    bool? enableAudioModality,
    String? systemInstruction,
    bool enableThinking = false,
    List<Tool> tools = const [],
    int? maxOutputTokens,
  }) => throw UnimplementedError('the host opens sessions, never this');

  @override
  Future<InferenceModelSession> openEngineSession(
    SessionRequest request,
  ) async {
    await openGate?.future;
    final session = _Session(this, request);
    opened.add(session);
    return session;
  }

  @override
  Future<void> closeModel() async => closed = true;
}

final class _Session extends InferenceModelSession {
  _Session(this._model, this.request);

  final _Model _model;
  final SessionRequest request;

  /// Everything sent, as (who, text).
  final List<(String, String)> messages = [];
  int generations = 0;
  int stops = 0;
  int closes = 0;

  int _read = 0;
  int _input = 0;
  int _output = 0;
  Completer<void>? _hanging;

  @override
  Future<int> sizeInTokens(String text) async => text.length;

  @override
  Future<void> addQueryChunk(Message message) async =>
      messages.add((message.isUser ? 'user' : 'model', message.text));

  @override
  EngineTurn startTurn() {
    final reply = _model.take();
    return EngineTurn(text: _generate(reply), end: Future.value(reply.end));
  }

  @override
  Stream<String> getResponseAsync() => _generate(_model.take());

  Stream<String> _generate(_Reply reply) async* {
    generations++;
    for (final (_, text) in messages.skip(_read)) {
      _input += text.length;
    }
    _read = messages.length;
    for (final fragment in reply.fragments) {
      _output++;
      yield fragment;
    }
    if (reply.error case final error?) throw error;
    if (reply.hangs) await (_hanging = Completer<void>()).future;
  }

  @override
  Future<String> getResponse() => getResponseAsync().join();

  @override
  Future<void> stopGeneration() async {
    stops++;
    final hanging = _hanging;
    if (hanging != null && !hanging.isCompleted) hanging.complete();
  }

  @override
  SessionMetrics getSessionMetrics() =>
      SessionMetrics(inputTokens: _input, outputTokens: _output);

  @override
  Future<void> closeSession() async => closes++;
}
