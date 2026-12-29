/// The ASR isolate: spawn, protocol, and lifetime.
///
/// One long-lived isolate, spawned with `Isolate.spawn` rather than
/// `Isolate.run`, because model load is expensive and must persist across
/// recordings (`docs/eng/02-architecture.md` §4 rule 1). Every sherpa call
/// happens on the far side of this boundary; the root isolate never touches
/// the FFI.
///
/// Audio moves rather than copies. `TransferableTypedData` hands ownership over
/// instead of duplicating the buffer (rule 2).
///
/// **The protocol is asymmetric on purpose.** Feeding audio is fire-and-forget:
/// the audio callback returns immediately and decode latency never pushes back
/// on capture. Segments come back unsolicited, whenever the VAD closes an
/// utterance, which is the only honest shape — the isolate knows when a
/// sentence ended and the caller does not.
library;

import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import '../../../core/logging.dart';
import 'asr_engine.dart';
import 'sherpa_offline_engine.dart';
import 'vad_segmenter.dart';

// ── Protocol ────────────────────────────────────────────────────────────────
// Plain data only. Anything holding a closure, a port, or a native handle
// cannot cross, and the failure is a runtime error at send time.

sealed class _Message {
  const _Message();
}

sealed class _Request extends _Message {
  const _Request(this.id);

  /// Correlates a reply. Negative for messages that expect none.
  final int id;
}

final class _LoadRequest extends _Request {
  const _LoadRequest(super.id, this.paths, this.numThreads, this.tuning);
  final AsrModelPaths paths;
  final int numThreads;
  final VadTuning tuning;
}

final class _PrepareRequest extends _Request {
  const _PrepareRequest(super.id, this.paths, this.numThreads, this.tuning);
  final AsrModelPaths paths;

  /// Carried even though nothing is loaded: this request can be the first one
  /// the isolate ever sees, so it has to be able to build the engine.
  final int numThreads;
  final VadTuning tuning;
}

final class _BeginRequest extends _Request {
  const _BeginRequest(super.id, this.wavDirectory, this.transcribe);
  final String? wavDirectory;
  final bool transcribe;
}

/// Replaying one chunk WAV from disk.
///
/// A [_Request] rather than a [_Message] on purpose: the reply is what paces a
/// replay. Deferred transcription feeds a whole recording back through the
/// recogniser, and the fire-and-forget [_FeedMessage] would queue every chunk
/// long before the isolate drained the first.
final class _FeedFileRequest extends _Request {
  const _FeedFileRequest(super.id, this.path);
  final String path;
}

final class _FeedMessage extends _Message {
  const _FeedMessage(this.payload, this.sampleCount);
  final TransferableTypedData payload;
  final int sampleCount;
}

final class _GapMessage extends _Message {
  const _GapMessage(this.durationMs);
  final int durationMs;
}

final class _EndRequest extends _Request {
  const _EndRequest(super.id);
}

/// Frees the models and keeps the isolate. See [AsrEngine.unload].
final class _UnloadRequest extends _Request {
  const _UnloadRequest(super.id);
}

final class _DisposeRequest extends _Request {
  const _DisposeRequest(super.id);
}

sealed class _Event {
  const _Event();
}

final class _ReplyEvent extends _Event {
  const _ReplyEvent(this.id, this.value);
  final int id;

  /// `int` micros for a load, an [AsrSummary] for an end, null otherwise.
  final Object? value;
}

final class _OutputEvent extends _Event {
  const _OutputEvent(this.output);
  final AsrOutput output;
}

/// The recognizer entered or left a decode.
///
/// Sent from inside the blocking decode, so the root isolate learns the
/// recognizer is busy while it still is. Read by `InferenceScheduler` to avoid
/// starting an LLM generation into a recognizer that wants the cores.
final class _DecodingEvent extends _Event {
  const _DecodingEvent(this.busy);
  final bool busy;
}

final class _FailureEvent extends _Event {
  const _FailureEvent(this.id, this.message, this.logText, this.stackTrace);

  /// Negative when the failure did not arise from a specific request.
  final int id;
  final String message;

  /// What a log may carry of the error (`describeError`).
  final String logText;
  final String stackTrace;
}

// ── Root-side handle ────────────────────────────────────────────────────────

/// Drives the ASR isolate from wherever the caller happens to live.
class SherpaAsrIsolate implements AsrEngine {
  SherpaAsrIsolate({this.numThreads = 2, this.tuning = const VadTuning()});

  final int numThreads;
  final VadTuning tuning;

  Isolate? _isolate;
  SendPort? _toIsolate;
  ReceivePort? _fromIsolate;
  ReceivePort? _onExit;
  ReceivePort? _onError;
  StreamSubscription<dynamic>? _events;

  final _results = StreamController<AsrOutput>.broadcast();
  final _decoding = StreamController<bool>.broadcast();
  final Map<int, Completer<Object?>> _pending = {};
  int _nextId = 0;

  /// How long the models took to load, recorded once per spawn. Appearing twice
  /// in a session means the isolate died and the cost is being paid again.
  Duration? loadTime;

  bool get isRunning => _isolate != null;

  /// Tracked on this side rather than asked for: the answer is needed before a
  /// load, and a round trip to an isolate that may not be running yet would
  /// spawn it just to learn that nothing is loaded.
  AsrModelPaths? _loaded;

  @override
  String? get loadedKey => _loaded?.loadKey;

  @override
  int? get loadedResidentBytes => _loaded?.residentEstimateBytes;

  @override
  Stream<AsrOutput> get results => _results.stream;

  @override
  Stream<bool> get decoding => _decoding.stream;

  /// Spawns the isolate. Idempotent.
  Future<void> start() async {
    if (_isolate != null) return;

    final ready = Completer<SendPort>();
    final from = ReceivePort();
    final onExit = ReceivePort();
    final onError = ReceivePort();

    _events = from.listen((Object? message) {
      switch (message) {
        case SendPort():
          if (!ready.isCompleted) ready.complete(message);
        case _ReplyEvent(:final id, :final value):
          _pending.remove(id)?.complete(value);
        case _OutputEvent(:final output):
          if (!_results.isClosed) _results.add(output);
        case _DecodingEvent(:final busy):
          if (!_decoding.isClosed) _decoding.add(busy);
        case _FailureEvent(
          :final id,
          :final message,
          :final logText,
          :final stackTrace,
        ):
          final exception = AsrIsolateException(
            message,
            stackTrace,
            logText: logText,
          );
          if (id >= 0) {
            _pending.remove(id)?.completeError(exception);
          } else if (!_results.isClosed) {
            _results.addError(exception);
          }
      }
    });

    // Failures surface as an error on the waiting future or the result stream,
    // never as an isolate that dies silently (docs/eng/02-architecture.md §5).
    onError.listen((Object? message) {
      final description = message is List && message.isNotEmpty
          ? message.first.toString()
          : message.toString();
      _failAllPending(
        'ASR isolate error: $description',
        logText: 'uncaught, ${description.length} characters withheld',
      );
    });
    onExit.listen((_) {
      _failAllPending('ASR isolate exited unexpectedly');
      _isolate = null;
      _toIsolate = null;
      _loaded = null;
    });

    _isolate = await Isolate.spawn(
      _asrIsolateEntry,
      from.sendPort,
      onExit: onExit.sendPort,
      onError: onError.sendPort,
      errorsAreFatal: false,
      debugName: 'minute-asr',
    );

    _fromIsolate = from;
    _onExit = onExit;
    _onError = onError;
    _toIsolate = await ready.future;
  }

  @override
  Future<Duration> load(AsrModelPaths paths) async {
    await start();
    // Forgotten first: a load that throws has freed whatever was there.
    _loaded = null;
    final micros =
        await _request((id) => _LoadRequest(id, paths, numThreads, tuning))
            as int;
    _loaded = paths;
    final elapsed = Duration(microseconds: micros);
    // Zero means the models were already resident — don't overwrite the real
    // figure with it.
    if (elapsed > Duration.zero) loadTime = elapsed;
    return elapsed;
  }

  @override
  Future<void> unload() async {
    _loaded = null;
    if (_toIsolate == null) return;
    await _request(_UnloadRequest.new);
  }

  @override
  Future<void> prepareRetention(AsrModelPaths paths) async {
    await start();
    await _request((id) => _PrepareRequest(id, paths, numThreads, tuning));
  }

  @override
  Future<void> beginRecording({
    String? wavDirectory,
    bool transcribe = true,
  }) async {
    await start();
    await _request((id) => _BeginRequest(id, wavDirectory, transcribe));
  }

  @override
  Future<void> feedFile(String path) async {
    await start();
    await _request((id) => _FeedFileRequest(id, path));
  }

  @override
  void feed(Float32List samples) {
    if (samples.isEmpty) return;
    _toIsolate?.send(
      _FeedMessage(
        TransferableTypedData.fromList([
          Uint8List.view(
            samples.buffer,
            samples.offsetInBytes,
            samples.lengthInBytes,
          ),
        ]),
        samples.length,
      ),
    );
  }

  @override
  void insertGap(Duration duration) =>
      _toIsolate?.send(_GapMessage(duration.inMilliseconds));

  @override
  Future<AsrSummary> endRecording() async {
    if (_toIsolate == null) {
      return const AsrSummary(
        audioIn: Duration.zero,
        speechDecoded: Duration.zero,
        computeTime: Duration.zero,
        segmentCount: 0,
        chunksWritten: 0,
      );
    }
    return await _request(_EndRequest.new) as AsrSummary;
  }

  @override
  Future<void> dispose() async {
    if (_isolate == null) {
      await _teardown();
      return;
    }
    try {
      await _request(_DisposeRequest.new).timeout(const Duration(seconds: 5));
    } on Object {
      // A recognizer that will not shut down cleanly still has to let go of
      // the isolate.
    }
    _isolate?.kill(priority: Isolate.beforeNextEvent);
    _isolate = null;
    _toIsolate = null;
    _loaded = null;
    loadTime = null;
    await _teardown();
  }

  Future<Object?> _request(_Request Function(int id) build) {
    final port = _toIsolate;
    if (port == null) {
      return Future.error(StateError('ASR isolate is not running'));
    }
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    port.send(build(id));
    return completer.future;
  }

  void _failAllPending(String message, {String? logText}) {
    final pending = List.of(_pending.values);
    _pending.clear();
    for (final completer in pending) {
      completer.completeError(
        AsrIsolateException(message, '', logText: logText ?? message),
      );
    }
  }

  Future<void> _teardown() async {
    await _events?.cancel();
    _events = null;
    _fromIsolate?.close();
    _onExit?.close();
    _onError?.close();
    _fromIsolate = null;
    _onExit = null;
    _onError = null;
    if (!_results.isClosed) await _results.close();
    if (!_decoding.isClosed) await _decoding.close();
  }
}

/// Something went wrong on the far side of the port.
class AsrIsolateException implements Exception, LogSafeError {
  const AsrIsolateException(
    this.message,
    this.stackTrace, {
    required this._logText,
  });

  final String message;
  final String stackTrace;

  /// Written on the far side, where the error still had a type: [message] is
  /// flattened, and one from reading a result can quote the transcript.
  final String _logText;

  @override
  String get logText => 'AsrIsolateException: $_logText';

  @override
  String toString() => 'AsrIsolateException: $message';
}

// ── Isolate side ────────────────────────────────────────────────────────────

/// Entry point for the ASR isolate.
///
/// Annotated for the AOT compiler: without it, a release build can tree-shake
/// the entry point and the spawn fails at runtime rather than at build time.
@pragma('vm:entry-point')
Future<void> _asrIsolateEntry(SendPort toRoot) async {
  final fromRoot = ReceivePort();
  toRoot.send(fromRoot.sendPort);

  // Built on the first load so the thread count and tuning come from the
  // caller rather than being baked in here.
  SherpaOfflineEngine? engine;
  StreamSubscription<AsrOutput>? outputs;
  StreamSubscription<bool>? decoding;

  // Deferred capture prepares the isolate without ever loading a model, so
  // construction cannot live inside the load branch any more.
  SherpaOfflineEngine ensureEngine(int numThreads, VadTuning tuning) {
    final existing = engine;
    if (existing != null) return existing;
    final built = SherpaOfflineEngine(numThreads: numThreads, tuning: tuning);
    outputs = built.results.listen(
      (output) => toRoot.send(_OutputEvent(output)),
    );
    decoding = built.decoding.listen(
      (busy) => toRoot.send(_DecodingEvent(busy)),
    );
    engine = built;
    return built;
  }

  await for (final Object? message in fromRoot) {
    if (message is! _Message) continue;

    try {
      switch (message) {
        case _LoadRequest(
          :final id,
          :final paths,
          :final numThreads,
          :final tuning,
        ):
          final elapsed = await ensureEngine(numThreads, tuning).load(paths);
          toRoot.send(_ReplyEvent(id, elapsed.inMicroseconds));

        case _PrepareRequest(
          :final id,
          :final paths,
          :final numThreads,
          :final tuning,
        ):
          await ensureEngine(numThreads, tuning).prepareRetention(paths);
          toRoot.send(_ReplyEvent(id, null));

        case _BeginRequest(:final id, :final wavDirectory, :final transcribe):
          await _require(
            engine,
          ).beginRecording(wavDirectory: wavDirectory, transcribe: transcribe);
          toRoot.send(_ReplyEvent(id, null));

        case _FeedFileRequest(:final id, :final path):
          await _require(engine).feedFile(path);
          toRoot.send(_ReplyEvent(id, null));

        case _FeedMessage(:final payload, :final sampleCount):
          final bytes = payload.materialize().asUint8List();
          _require(engine).feed(
            Float32List.view(bytes.buffer, bytes.offsetInBytes, sampleCount),
          );

        case _GapMessage(:final durationMs):
          _require(engine).insertGap(Duration(milliseconds: durationMs));

        case _EndRequest(:final id):
          final summary = await _require(engine).endRecording();
          // The recognizer is idle by definition once the recording is over.
          // Saying so explicitly is what stops a cleanup drain that is waiting
          // for a decode window from waiting for one that will never come.
          toRoot.send(const _DecodingEvent(false));
          toRoot.send(_ReplyEvent(id, summary));

        case _UnloadRequest(:final id):
          await engine?.unload();
          toRoot.send(_ReplyEvent(id, null));

        case _DisposeRequest(:final id):
          await outputs?.cancel();
          await decoding?.cancel();
          await engine?.dispose();
          toRoot.send(_ReplyEvent(id, null));
          fromRoot.close();
          return;
      }
    } on Object catch (error, stack) {
      final id = message is _Request ? message.id : -1;
      // Nobody has been heard yet when a model is being loaded.
      final loading = message is _LoadRequest || message is _PrepareRequest;
      toRoot.send(
        _FailureEvent(
          id,
          '$error',
          describeError(loading ? NoUserText(error) : error),
          '$stack',
        ),
      );
    }
  }
}

SherpaOfflineEngine _require(SherpaOfflineEngine? engine) {
  if (engine == null) throw StateError('ASR engine used before load()');
  return engine;
}
