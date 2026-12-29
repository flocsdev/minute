/// Fakes, not mocks.
///
/// A fake engine that returns scripted segments is more realistic and far less
/// brittle than a mock, and it is the only way to exercise the capture pipeline
/// off-device: `record` is a platform channel and `sherpa_onnx` is blocking FFI
/// over a 226 MiB model.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/models/model_downloader.dart';
import 'package:minute/core/models/model_registry.dart';
import 'package:minute/core/models/model_transfers.dart';
import 'package:minute/core/models/transfer_engine.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/calendar/calendar_port.dart';
import 'package:minute/features/calendar/meeting_name.dart';
import 'package:minute/features/capture/audio/audio_source.dart';
import 'package:minute/features/capture/background/recording_keep_alive.dart';
import 'package:minute/features/capture/quick_start.dart';

/// The launcher, the tile and the widget, under test control.
class FakeQuickStartPort implements QuickStartPort {
  /// A request nobody has taken yet.
  bool waiting = false;

  final List<RecorderReport> reports = [];

  /// Set to make the platform fail to answer.
  Object? failure;

  final _requested = StreamController<void>.broadcast();

  /// Record is pressed outside the app.
  void request() {
    waiting = true;
    _requested.add(null);
  }

  @override
  Stream<void> get requested => _requested.stream;

  @override
  Future<bool> takeRequest() async {
    if (failure case final failure?) throw failure;
    final taken = waiting;
    waiting = false;
    return taken;
  }

  @override
  Future<void> report(RecorderReport recorder) async {
    if (failure case final failure?) throw failure;
    reports.add(recorder);
  }
}

/// The phone's calendar, under test control. Empty, and not allowed, until told
/// otherwise.
class FakeCalendarPort implements CalendarPort {
  FakeCalendarPort({
    this.allowed = CalendarAccess.denied,
    this.answer = CalendarAccess.granted,
    this.events = const [],
  });

  /// What there is now, and what asking for it leads to.
  CalendarAccess allowed;
  CalendarAccess answer;

  List<CalendarEvent> events;

  /// Set to make the platform fail to answer.
  Object? failure;

  /// Set to make the calendar take its time.
  Completer<void>? busy;

  int looks = 0;
  int requests = 0;
  final List<(DateTime from, DateTime to)> reads = [];

  @override
  Future<CalendarAccess> access() async {
    looks++;
    if (failure case final failure?) throw failure;
    return allowed;
  }

  @override
  Future<CalendarAccess> requestAccess() async {
    requests++;
    if (failure case final failure?) throw failure;
    return allowed = answer;
  }

  @override
  Future<List<CalendarEvent>> eventsBetween(DateTime from, DateTime to) async {
    reads.add((from, to));
    await busy?.future;
    if (failure case final failure?) throw failure;
    return events;
  }
}

/// A microphone under test control.
class FakeAudioSource implements AudioSource {
  FakeAudioSource({this.permitted = true});

  bool permitted;
  bool started = false;
  bool stopped = false;
  bool paused = false;
  int? requestedSampleRate;

  /// Set to make [start] throw — the platform would not open the microphone.
  Object? startError;

  /// Set to make [resume] throw — the twenty-minute-call case.
  Object? resumeError;

  final _controller = StreamController<Uint8List>();
  bool _everListened = false;
  final _interruptions = StreamController<CaptureInterruption>.broadcast();
  void Function(int)? _onEffectiveSampleRate;

  @override
  Stream<CaptureInterruption> get interruptions => _interruptions.stream;

  @override
  Future<bool> ensurePermission() async => permitted;

  /// What [currentInput] answers. Null is a platform that cannot say.
  InputRoute? input;

  @override
  Future<InputRoute?> currentInput() async => input;

  @override
  Future<Stream<Uint8List>> start({
    required int sampleRate,
    required void Function(int effectiveSampleRate) onEffectiveSampleRate,
  }) async {
    if (startError case final error?) throw error;
    started = true;
    requestedSampleRate = sampleRate;
    _onEffectiveSampleRate = onEffectiveSampleRate;
    _everListened = true;
    return _controller.stream;
  }

  /// Pushes [sampleCount] samples of a constant, easily-identified level.
  void emitSamples(int sampleCount, {double amplitude = 0.25}) {
    final bytes = Uint8List(sampleCount * 2);
    final view = ByteData.view(bytes.buffer);
    for (var i = 0; i < sampleCount; i++) {
      view.setInt16(i * 2, (amplitude * 32767).round(), Endian.little);
    }
    _controller.add(bytes);
  }

  /// Simulates the platform disagreeing with the requested rate.
  void reportEffectiveSampleRate(int rate) => _onEffectiveSampleRate?.call(rate);

  void interrupt(CaptureInterruption event) => _interruptions.add(event);

  void emitError(Object error) => _controller.addError(error);

  @override
  Future<void> pause() async => paused = true;

  @override
  Future<void> resume() async {
    if (resumeError != null) throw resumeError!;
    paused = false;
  }

  @override
  Future<void> stop() async {
    stopped = true;
    await _closeAudio();
  }

  @override
  Future<void> dispose() async {
    await _closeAudio();
    if (!_interruptions.isClosed) await _interruptions.close();
  }

  /// Closing a **single-subscription** controller that was never listened to
  /// returns a future that never completes. The real `record` stream is
  /// single-subscription, so the fake is too — and a test that denies
  /// permission never subscribes, which is exactly the case that would hang.
  Future<void> _closeAudio() async {
    if (_controller.isClosed) return;
    if (!_everListened) {
      // `hasListener` is false both before a subscription and after it is
      // cancelled, so it cannot be the test — the stream can only be listened
      // to once.
      _everListened = true;
      unawaited(_controller.stream.drain<void>());
    }
    await _controller.close();
  }
}

/// A recognizer that segments on command.
///
/// Stands in for the VAD as well as the model: [emitSegment] is the test's way
/// of saying *the detector just closed an utterance*.
class FakeAsrEngine implements AsrEngine {
  FakeAsrEngine({this.loadDuration = const Duration(milliseconds: 900)});

  final Duration loadDuration;

  final _results = StreamController<AsrOutput>.broadcast();
  final _decoding = StreamController<bool>.broadcast();

  int loadCalls = 0;
  int unloadCalls = 0;
  int beginCalls = 0;
  int endCalls = 0;
  int prepareCalls = 0;
  bool disposed = false;
  String? wavDirectory;

  /// What the last [beginRecording] asked for. False is deferred capture:
  /// audio to disk, nothing decoded.
  bool transcribe = true;

  /// Chunk WAVs replayed through [feedFile], in order.
  final List<String> filesFed = [];

  /// Samples handed over since the last [beginRecording].
  int samplesFed = 0;

  /// Gaps recorded, in order.
  final List<Duration> gaps = [];

  /// Pushes a recognizer failure onto the results stream.
  ///
  /// The real engine surfaces an isolate error this way rather than by
  /// throwing, and the session turns it into `CaptureStatus.failed` — which is
  /// the state the audio-retention promise hangs on.
  void failWith(String message) {
    if (!_results.isClosed) _results.addError(StateError(message));
  }

  Duration _speech = Duration.zero;
  Duration _compute = Duration.zero;
  int _segments = 0;

  @override
  Stream<AsrOutput> get results => _results.stream;

  @override
  Stream<bool> get decoding => _decoding.stream;

  /// Opens or closes a decode window, the way a real utterance would.
  void setDecoding(bool busy) {
    if (!_decoding.isClosed) _decoding.add(busy);
  }

  @override
  String? loadedKey;

  @override
  int? loadedResidentBytes;

  @override
  Future<Duration> load(AsrModelPaths paths) async {
    loadCalls++;
    loadedKey = paths.loadKey;
    loadedResidentBytes = paths.residentEstimateBytes;
    // A second load is free, exactly as the real engine reports it — that is
    // how "model load happens once per launch" is observable.
    return loadCalls == 1 ? loadDuration : Duration.zero;
  }

  @override
  Future<void> unload() async {
    unloadCalls++;
    loadedKey = null;
    loadedResidentBytes = null;
  }

  @override
  Future<void> prepareRetention(AsrModelPaths paths) async => prepareCalls++;

  @override
  Future<void> beginRecording({
    String? wavDirectory,
    bool transcribe = true,
  }) async {
    beginCalls++;
    this.wavDirectory = wavDirectory;
    this.transcribe = transcribe;
    samplesFed = 0;
    filesFed.clear();
    gaps.clear();
    _speech = Duration.zero;
    _compute = Duration.zero;
    _segments = 0;
  }

  @override
  void feed(Float32List samples) => samplesFed += samples.length;

  @override
  Future<void> feedFile(String path) async {
    filesFed.add(path);
    await onFeedFile?.call(path);
  }

  /// Awaited inside every [feedFile], so a test can hold a replay mid-chunk.
  Future<void> Function(String path)? onFeedFile;

  @override
  void insertGap(Duration duration) {
    gaps.add(duration);
    _segments++;
    _results.add(
      AsrOutput(
        segments: [
          AsrSegment(startMs: 0, endMs: duration.inMilliseconds, text: '', isGap: true),
        ],
        speechDecoded: Duration.zero,
        computeTime: Duration.zero,
      ),
    );
  }

  /// The detector closed an utterance and the recognizer decoded it.
  void emitSegment({
    required String text,
    required Duration start,
    required Duration end,
    Duration compute = const Duration(milliseconds: 120),
    Float32List? embedding,
    double? halvesApart,
  }) {
    _segments++;
    _speech += end - start;
    _compute += compute;
    _results.add(
      AsrOutput(
        segments: [
          AsrSegment(
            startMs: start.inMilliseconds,
            endMs: end.inMilliseconds,
            text: text,
            embedding: embedding,
            halvesApart: halvesApart,
          ),
        ],
        speechDecoded: end - start,
        computeTime: compute,
      ),
    );
  }

  /// A chunk WAV reached disk. No segments — the two are independent.
  void emitChunkWritten({int bytes = 960044, String? headerCheck}) {
    _results.add(
      AsrOutput(
        segments: const [],
        speechDecoded: Duration.zero,
        computeTime: Duration.zero,
        wavBytesWritten: bytes,
        headerCheck: headerCheck,
      ),
    );
  }

  void emitError(Object error) => _results.addError(error);

  /// Set to make [endRecording] throw.
  Object? endError;

  @override
  Future<AsrSummary> endRecording() async {
    endCalls++;
    if (endError case final error?) throw error;
    return AsrSummary(
      audioIn: Duration(milliseconds: samplesFed * 1000 ~/ 16000),
      speechDecoded: _speech,
      computeTime: _compute,
      segmentCount: _segments,
      chunksWritten: 0,
    );
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await _results.close();
    await _decoding.close();
  }
}

/// Records what the keep-alive was asked to do.
class FakeKeepAlive implements RecordingKeepAlive {
  bool started = false;
  bool stopped = false;
  final List<String> updates = [];

  @override
  Future<void> start({required String title}) async => started = true;

  @override
  Future<void> update({required String title, required String body}) async =>
      updates.add('$title · $body');

  @override
  Future<void> stop() async => stopped = true;
}

/// The OS transfer service, under test control.
///
/// Nothing moves until the test says so: [emit] stands in for the OS reporting
/// on a transfer, and writing the file is the test's job — as it is the OS's.
class FakeTransferEngine implements TransferEngine {
  void Function(TransferEvent)? _onEvent;

  final List<TransferRequest> enqueued = [];
  final Set<String> liveIds = {};
  final List<TrackedTransfer> trackedRecords = [];
  final List<String> cancelled = [];
  final Set<String> forgotten = {};

  /// False makes the OS refuse every enqueue.
  bool accepts = true;

  bool get started => _onEvent != null;

  void emit(TransferEvent event) => _onEvent?.call(event);

  @override
  Future<void> start(void Function(TransferEvent) onEvent) async =>
      _onEvent = onEvent;

  @override
  Future<List<TrackedTransfer>> tracked() async => [...trackedRecords];

  @override
  Future<Set<String>> live() async => {...liveIds};

  @override
  Future<bool> enqueue(TransferRequest request) async {
    enqueued.add(request);
    if (accepts) liveIds.add(request.taskId);
    return accepts;
  }

  @override
  Future<void> cancel(Iterable<String> taskIds) async {
    for (final id in [...taskIds]) {
      cancelled.add(id);
      if (liveIds.remove(id)) {
        emit(TransferChanged(id, TransferOutcome.canceled));
      }
    }
  }

  @override
  Future<void> forget(Iterable<String> taskIds) async =>
      forgotten.addAll(taskIds);
}

/// Model downloads for a widget test.
///
/// The real coordinator over [FakeTransferEngine]: `AppHome` starts it at
/// launch, and on a desktop test host the plugin would otherwise fall back to
/// a live in-process downloader.
Override fakeModelTransfers() => modelTransfersProvider.overrideWith((ref) {
  final db = AppDatabase.memory();
  final transfers = ModelTransfers(
    engine: FakeTransferEngine(),
    registry: ModelRegistry(database: db, downloader: ModelDownloader()),
    sweepLegacyPartials: () async {},
  );
  ref.onDispose(() {
    transfers.dispose();
    unawaited(db.close());
  });
  return transfers;
});
