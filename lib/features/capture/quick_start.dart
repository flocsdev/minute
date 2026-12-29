/// Record, pressed outside the app (`docs/eng/04-audio-capture.md` §7). On
/// Android that is the launcher shortcut, the Quick Settings tile and the
/// home-screen widget; on iOS the action on the app's icon, and the one that
/// Shortcuts, Siri and the Action button run.
///
/// A request starts nothing by itself. It is handed to the record control,
/// which does what a tap on it does, so there is one way into a recording. The
/// other direction is here too: what the tile and the widget say about the
/// recorder is what it last reported. iOS has nothing that says it.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/logging.dart';
import 'capture_controller.dart';
import 'capture_session.dart';

/// What the tile and the widget say. The names are the channel's.
enum RecorderReport {
  /// Nothing is being recorded, or not yet: they offer to record.
  idle,

  /// The microphone is open. Not said a moment early or late, because `live`
  /// is drawn from it.
  recording,

  /// There is a recording, and the microphone is closed until it goes on.
  paused;

  factory RecorderReport.of(RecordUiState state) => switch (state) {
    RecordCapturing(:final capture) => switch (capture.status) {
      CaptureStatus.recording => recording,
      CaptureStatus.paused || CaptureStatus.interrupted => paused,
      _ => idle,
    },
    _ => idle,
  };
}

/// The platform's side of it.
abstract interface class QuickStartPort {
  /// Fires when a request arrives while the app is running.
  Stream<void> get requested;

  /// Whether a request is waiting. Taking it uses it up.
  Future<bool> takeRequest();

  Future<void> report(RecorderReport recorder);
}

/// Where nothing outside the app can ask for a recording: tests.
class NoQuickStartPort implements QuickStartPort {
  const NoQuickStartPort();

  @override
  Stream<void> get requested => const Stream.empty();

  @override
  Future<bool> takeRequest() async => false;

  @override
  Future<void> report(RecorderReport recorder) async {}
}

class PlatformQuickStartPort implements QuickStartPort {
  PlatformQuickStartPort({
    this.channel = const MethodChannel('dev.flocs.minute/quick_start'),
  }) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'requested') _requested.add(null);
    });
  }

  final MethodChannel channel;
  final _requested = StreamController<void>.broadcast();

  @override
  Stream<void> get requested => _requested.stream;

  @override
  Future<bool> takeRequest() async =>
      await channel.invokeMethod<bool>('takeRequest') ?? false;

  @override
  Future<void> report(RecorderReport recorder) =>
      channel.invokeMethod<void>('report', recorder.name);
}

/// Brings requests to whoever can act on them, one at a time.
class QuickStart {
  QuickStart(this._port) {
    _requests = _port.requested.listen((_) => unawaited(_collect()));
  }

  final QuickStartPort _port;
  late final StreamSubscription<void> _requests;

  void Function()? _onRequest;
  RecorderReport _reported = RecorderReport.idle;

  /// Hands every request to [onRequest] until the returned function is called,
  /// starting with one that is already waiting.
  ///
  /// The platform keeps a request until it is taken, and it is not taken while
  /// nobody serves: one that launched the app waits for the record control.
  /// The latest to serve is the one that does.
  VoidCallback serve(void Function() onRequest) {
    _onRequest = onRequest;
    unawaited(_collect());
    return () {
      if (identical(_onRequest, onRequest)) _onRequest = null;
    };
  }

  /// Lets requests go, the waiting one included, until somebody serves.
  void refuse() => serve(() {});

  Future<void> _collect() async {
    if (_onRequest == null) return;
    try {
      if (await _port.takeRequest()) _onRequest?.call();
    } on Object catch (error, stack) {
      logError('quick start', 'could not take a request', error, stack);
    }
  }

  /// Tells the tile and the widget, when what they say has changed. The
  /// recorder's state itself changes with every second of a recording.
  void recorderChanged(RecordUiState state) {
    final report = RecorderReport.of(state);
    if (report == _reported) return;
    _reported = report;
    unawaited(_send(report));
  }

  Future<void> _send(RecorderReport report) async {
    try {
      await _port.report(report);
    } on Object catch (error, stack) {
      logError('quick start', 'could not report ${report.name}', error, stack);
    }
  }

  void dispose() => unawaited(_requests.cancel());
}

final quickStartPortProvider = Provider<QuickStartPort>(
  (ref) => Platform.isAndroid || Platform.isIOS
      ? PlatformQuickStartPort()
      : const NoQuickStartPort(),
);

final quickStartProvider = Provider<QuickStart>((ref) {
  final quickStart = QuickStart(ref.watch(quickStartPortProvider));
  ref
    ..onDispose(quickStart.dispose)
    ..listen(
      captureControllerProvider,
      (_, next) => quickStart.recorderChanged(next),
    );
  return quickStart;
});
