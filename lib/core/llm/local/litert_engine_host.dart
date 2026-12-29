/// The LiteRT-LM engine behind the [LlmEngineHost] seam.
///
/// The only file in `lib/` that imports `flutter_edge_ai`. Everything the
/// package can do beyond running a file that is already on the phone is left
/// alone on purpose: it can also download models, and Minute has one download
/// path (`ModelTransfers`), so a model reaches the engine only as a local path.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';

import '../../logging.dart';
import '../../result.dart';
import 'local_llm_runtime.dart';

/// Opens the model [config] names. [_openModel] outside tests.
typedef LiteRtModelOpener =
    Future<InferenceModel> Function(LlmModelConfig config);

/// Loads models with LiteRT-LM. [load] is a `LocalLlmRuntime` loader.
class LiteRtLoader {
  LiteRtLoader({
    this.beforeInitialize,
    this._initialize = _initializeEngine,
    this._open = _openModel,
  });

  /// Runs once, before the engine's package initialises.
  ///
  /// Minute's own model downloads must be attached to the OS transfer service
  /// by then. The package shares that service, and five seconds after it
  /// initialises on Android it replays the stored updates of every download
  /// and deletes partial files it does not recognise.
  final Future<void> Function()? beforeInitialize;

  final Future<void> Function() _initialize;
  final LiteRtModelOpener _open;

  Future<void>? _ready;

  Future<LlmEngineHost> load(LlmModelConfig config) async {
    try {
      await _ensureReady();
      return LiteRtEngineHost(
        await _open(config),
        contextTokens: config.contextTokens,
        requestedBackend: config.backend,
      );
    } on Object catch (error, stack) {
      Error.throwWithStackTrace(
        classifyLiteRtLoadError(error, displayName: config.displayName),
        stack,
      );
    }
  }

  /// Single-flight, and forgotten on failure so the next load tries again.
  Future<void> _ensureReady() =>
      _ready ??= _prepare().onError((Object error, StackTrace stack) {
        _ready = null;
        return Future.error(error, stack);
      });

  Future<void> _prepare() async {
    await beforeInitialize?.call();
    await _initialize();
  }
}

Future<void> _initializeEngine() =>
    FlutterEdgeAi.initialize(inferenceEngines: const [LiteRtLmEngine()]);

Future<InferenceModel> _openModel(LlmModelConfig config) async {
  // Registers the path; nothing is copied. `activate: false` because the
  // package's process-wide "active model" would be a second owner beside
  // `LocalLlmRuntime`.
  final installation = await FlutterEdgeAi.installModel(
    modelType: switch (config.family) {
      LlmFamily.gemma4 => ModelType.gemma4,
      LlmFamily.general => ModelType.general,
    },
    fileType: ModelFileType.litertlm,
  ).fromFile(config.modelPath).install(activate: false);
  return FlutterEdgeAi.openModel(
    installation.spec,
    maxTokens: config.contextTokens,
    preferredBackend: switch (config.backend) {
      LlmBackend.gpu => PreferredBackend.gpu,
      LlmBackend.cpu => PreferredBackend.cpu,
    },
  );
}

/// Turns a load failure into something the user can act on.
///
/// A load tries the GPU and then the CPU, so one failure can carry two causes.
/// The one the user can do most about wins: a damaged file, then memory, then a
/// file this build cannot run.
AppFailure classifyLiteRtLoadError(
  Object error, {
  required String displayName,
}) {
  if (error is AppFailure) return error;

  final causes = error is BackendInitException
      ? [for (final attempt in error.attempts) attempt.error]
      : [error];
  final problems = causes
      .whereType<LiteRtLmBundleException>()
      .map((e) => e.problem)
      .toSet();

  if (problems.any(_damagedFile.contains)) {
    return AppFailure(
      FailureKind.modelCorrupt,
      "The $displayName file is damaged and can't be read. Delete it in "
      'Settings and download it again.',
      cause: error,
    );
  }
  if (causes.any(_isOutOfMemory)) {
    return AppFailure(
      FailureKind.outOfMemory,
      'There was not enough free memory to load $displayName. Close other '
      'apps and try again.',
      cause: error,
    );
  }
  if (problems.isNotEmpty) {
    return AppFailure(
      FailureKind.unsupportedModel,
      "This version of Minute can't run $displayName on this phone. The file "
      'is kept, so a later update may use it.',
      cause: error,
    );
  }
  return AppFailure(
    FailureKind.engineFailed,
    'The $displayName model could not be loaded.',
    cause: error,
  );
}

const Set<LiteRtLmBundleProblem> _damagedFile = {
  LiteRtLmBundleProblem.notLitertlm,
  LiteRtLmBundleProblem.malformed,
  LiteRtLmBundleProblem.incomplete,
};

/// `absl::StatusCode::kResourceExhausted`, as LiteRT-LM reports it.
const int _resourceExhausted = 8;

final RegExp _memoryWords = RegExp(
  'out of memory|resource_exhausted|failed to allocate|cannot allocate',
  caseSensitive: false,
);

bool _isOutOfMemory(Object error) =>
    error is OutOfMemoryError ||
    (error is LiteRtLmEngineCreateException &&
        error.nativeCode == _resourceExhausted) ||
    _memoryWords.hasMatch('$error');

/// [LlmEngineHost] over one open [InferenceModel].
class LiteRtEngineHost implements LlmEngineHost {
  LiteRtEngineHost(
    this._model, {
    required this.contextTokens,
    required this.requestedBackend,
  });

  final InferenceModel _model;
  final int contextTokens;
  final LlmBackend requestedBackend;

  @override
  LlmBackend get activeBackend => switch (_model.activeBackend) {
    PreferredBackend.gpu => LlmBackend.gpu,
    PreferredBackend.cpu => LlmBackend.cpu,
    PreferredBackend.npu || null => requestedBackend,
  };

  @override
  Future<LlmSessionHandle> createSession({
    required String system,
    List<LlmExchange> history = const [],
    Map<String, Object?>? jsonSchema,
  }) async {
    final format = jsonSchema == null
        ? null
        : ResponseFormat.jsonSchema(jsonSchema);
    final refusal = format == null ? null : _model.refusalFor(format);
    if (refusal != null) throw LlmSchemaException(refusal.message);
    return LiteRtSession(
      _model,
      system: system,
      history: history,
      format: format,
      contextTokens: contextTokens,
    );
  }

  /// Closes every session still open, then frees the model.
  @override
  Future<void> dispose() => _model.close();
}

/// [LlmSessionHandle] over a LiteRT-LM session.
///
/// The native session is opened by the first turn, because the reply cap is
/// fixed when it opens and the seam gives it per turn. It is replaced, with the
/// finished turns replayed, when the cap changes or when a turn did not run to
/// its end and left it in an unknown state.
class LiteRtSession implements LlmSessionHandle {
  LiteRtSession(
    this._model, {
    required this._system,
    required this._contextTokens,
    List<LlmExchange> history = const [],
    this._format,
  }) : _turns = [...history];

  final InferenceModel _model;
  final String _system;
  final int _contextTokens;
  final ResponseFormat? _format;

  /// Every finished turn since the start or the last [reset].
  final List<LlmExchange> _turns;

  InferenceModelSession? _native;
  int _nativeCap = 0;

  /// What the native session had counted when the current turn began. Its
  /// metrics add up over the session's life.
  ({int input, int output}) _counted = (input: 0, output: 0);

  int? _systemTokens;

  /// Tokens [_turns] take up. Null until the first turn counts them.
  int? _historyTokens;

  GenerationTiming? _lastTiming;
  _Turn? _running;
  bool _disposed = false;

  @override
  GenerationTiming? get lastTiming => _lastTiming;

  /// Turn markers the chat template adds around one message pair, rounded up.
  static const int _turnOverhead = 16;

  /// Kept free on top of what was counted, for template text nobody counted.
  static const int _margin = 64;

  @override
  Stream<String> complete(String input, {int maxTokens = 512}) {
    final turn = _Turn();
    late final StreamController<String> out;
    out = StreamController<String>(
      onListen: () => turn.finished = _run(input, maxTokens, out, turn),
      onPause: () => turn.text?.pause(),
      onResume: () => turn.text?.resume(),
      onCancel: () async {
        await turn.cancel();
        await turn.finished;
      },
    );
    return out.stream;
  }

  Future<void> _run(
    String input,
    int maxTokens,
    StreamController<String> out,
    _Turn turn,
  ) async {
    try {
      if (_disposed) throw StateError('complete() on a disposed session');
      if (_running != null) throw StateError('A turn is already running');
      _running = turn;
      try {
        await _generate(input, maxTokens, out, turn);
      } finally {
        _running = null;
        if (turn.cancelled) await _closeNative();
      }
      // Only [dispose] stops a turn somebody is still reading.
      if (turn.cancelled) throw StateError('Disposed during a turn');
    } on Object catch (error, stack) {
      out.addError(error, stack);
    }
    // Not awaited: it completes only once the listener has gone.
    unawaited(out.close());
  }

  Future<void> _generate(
    String input,
    int maxTokens,
    StreamController<String> out,
    _Turn turn,
  ) async {
    final hadHistory = _turns.isNotEmpty;
    try {
      await _attempt(input, maxTokens, out, turn);
    } on ContextLimitException {
      // The engine counted more than [_prepare] did. Once without the history,
      // and then the input itself is what does not fit.
      if (!hadHistory) throw const LlmInputTooLong();
      logInfo('llm', 'the engine found the window full; dropping the history');
      await _dropHistory();
      try {
        await _attempt(input, maxTokens, out, turn);
      } on ContextLimitException {
        await _closeNative();
        throw const LlmInputTooLong();
      }
    }
  }

  Future<void> _attempt(
    String input,
    int maxTokens,
    StreamController<String> out,
    _Turn turn,
  ) async {
    final (native, inputTokens) = await _prepare(input, maxTokens);
    if (turn.cancelled) return;

    final clock = Stopwatch()..start();
    Duration? firstToken;
    var fragments = 0;
    final reply = StringBuffer();
    var limited = false;
    try {
      await native.addQueryChunk(Message.text(text: input, isUser: true));
      if (turn.cancelled) return;
      await turn.listen(native, (text) {
        if (text.isEmpty) return;
        firstToken ??= clock.elapsed;
        fragments++;
        reply.write(text);
        out.add(text);
      });
    } on IncompleteStructuredOutputException catch (error) {
      // The cap or the window cut the value short. What arrived is still the
      // reply, and the caller's parser takes what it can from it.
      if (error.end != TurnEnd.outputLimit &&
          error.end != TurnEnd.contextLimit) {
        await _closeNative();
        rethrow;
      }
      limited = true;
    } on StructuredOutputException catch (error) {
      await _closeNative();
      throw LlmSchemaException(error.message);
    } on Object {
      await _closeNative();
      rethrow;
    }
    if (turn.cancelled) return;
    final total = clock.elapsed;

    final spent = _spentBy(native);
    final generated = spent.output > 0 ? spent.output : fragments;
    _turns.add(LlmExchange(user: input, reply: '$reply'));
    await _countHistory(native, inputTokens + generated + _turnOverhead);
    _lastTiming = GenerationTiming(
      timeToFirstToken: firstToken ?? total,
      total: total,
      promptTokens: spent.input,
      tokens: generated,
      reachedLimit: limited || generated >= maxTokens,
    );
  }

  /// The native session, with room for this turn in the window, and the
  /// tokens in [input].
  Future<(InferenceModelSession, int)> _prepare(
    String input,
    int maxTokens,
  ) async {
    var native = await _open(maxTokens);
    final system = _systemTokens ??= await native.sizeInTokens(_system);
    final inputTokens = await native.sizeInTokens(input);
    final needed = system + inputTokens + maxTokens + _margin;
    if (needed > _contextTokens) throw const LlmInputTooLong();

    final history = _historyTokens ??= await _measureHistory(native);
    if (needed + history > _contextTokens) {
      logInfo('llm', 'dropping $history tokens of history to fit the turn');
      await _dropHistory();
      native = await _open(maxTokens);
    }
    return (native, inputTokens);
  }

  Future<int> _measureHistory(InferenceModelSession native) async {
    var tokens = 0;
    for (final turn in _turns) {
      tokens += await native.sizeInTokens(turn.user) + _turnOverhead;
      tokens += await native.sizeInTokens(turn.reply);
    }
    return tokens;
  }

  Future<InferenceModelSession> _open(int cap) async {
    final open = _native;
    if (open != null && _nativeCap == cap) return open;
    await _closeNative();

    final native = await _model.openSession(
      systemInstruction: _system,
      // Greedy. Every job here reproduces or condenses text that already
      // exists, where creativity is indistinguishable from error.
      topK: 1,
      // Enough to break a loop, low enough not to punish a transcript that
      // legitimately repeats a name or a number.
      repetitionPenalty: 1.1,
      maxOutputTokens: cap,
      responseFormat: _format,
    );
    if (_disposed) {
      await native.close();
      throw StateError('The session was disposed while it was opening');
    }
    _native = native;
    _nativeCap = cap;
    _counted = (input: 0, output: 0);
    for (final turn in _turns) {
      // A model turn with no text cannot be replayed.
      if (turn.reply.isEmpty) continue;
      await native.addQueryChunk(Message.text(text: turn.user, isUser: true));
      await native.addQueryChunk(Message.text(text: turn.reply));
    }
    return native;
  }

  /// This turn's share of the native session's running token counts.
  ({int input, int output}) _spentBy(InferenceModelSession native) {
    final metrics = native.getSessionMetrics();
    final before = _counted;
    _counted = (input: metrics.inputTokens, output: metrics.outputTokens);
    // The engine may rebuild its conversation, and then counts from zero.
    int since(int now, int then) => now >= then ? now - then : now;
    return (
      input: since(_counted.input, before.input),
      output: since(_counted.output, before.output),
    );
  }

  /// Takes the larger of our own count and the engine's: overcounting drops
  /// the history a turn early, undercounting overruns the window.
  Future<void> _countHistory(InferenceModelSession native, int added) async {
    final own = (_historyTokens ?? 0) + added;
    int? engine;
    try {
      engine = await native.contextTokens();
    } on StateError catch (error) {
      logWarning('llm', 'the engine did not report its context', error);
    }
    _historyTokens = math.max(own, (engine ?? 0) - (_systemTokens ?? 0));
  }

  Future<void> _dropHistory() async {
    await _closeNative();
    _turns.clear();
    _historyTokens = 0;
  }

  Future<void> _closeNative() async {
    final native = _native;
    _native = null;
    try {
      await native?.close();
    } on Object catch (error) {
      logWarning('llm', 'a session did not close cleanly', error);
    }
  }

  @override
  Future<void> reset() async {
    if (_running != null) throw StateError('reset() while a turn is running');
    await _dropHistory();
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final running = _running;
    if (running != null) {
      await running.cancel();
      await running.finished;
    }
    await _closeNative();
  }
}

/// One turn in flight, and how to stop it.
class _Turn {
  /// Completes when the turn has let go of the native session. Never fails.
  Future<void> finished = Future.value();

  bool cancelled = false;
  InferenceModelSession? _native;
  StreamSubscription<String>? text;

  /// Ends the current [listen]. New for each: a turn can take two attempts.
  Completer<void> _ended = Completer();

  /// Generates over what is queued on [native] until the reply ends, fails, or
  /// [cancel] is called.
  Future<void> listen(
    InferenceModelSession native,
    void Function(String text) onText,
  ) {
    _native = native;
    final ended = _ended = Completer();
    text = native.getResponseAsync().listen(
      onText,
      onError: (Object error, StackTrace stack) {
        if (!ended.isCompleted) ended.completeError(error, stack);
      },
      onDone: () {
        if (!ended.isCompleted) ended.complete();
      },
      cancelOnError: true,
    );
    return ended.future;
  }

  /// Stops the engine, not only the Dart side of the stream.
  Future<void> cancel() async {
    if (cancelled) return;
    // Also when nothing is generating: a second attempt must not start.
    cancelled = true;
    final native = _native;
    if (native == null || _ended.isCompleted) return;
    try {
      await native.stopGeneration();
      await text?.cancel();
    } on Object catch (error) {
      logWarning('llm', 'stopping a generation failed', error);
    }
    if (!_ended.isCompleted) _ended.complete();
  }
}
