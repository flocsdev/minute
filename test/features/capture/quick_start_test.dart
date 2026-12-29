import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/capture/capture_session.dart';
import 'package:minute/features/capture/quick_start.dart';
import 'package:minute/features/library/recording.dart';

import '../../support/fakes.dart';
import '../../support/log_capture.dart';
import '../../support/summaries.dart';

RecordCapturing _at(CaptureStatus status, [int seconds = 0]) => RecordCapturing(
  CaptureState(
    status: status,
    recordingId: 1,
    elapsed: Duration(seconds: seconds),
  ),
);

class _Recorder extends CaptureController {
  @override
  RecordUiState build() => const RecordIdle();

  void becomes(RecordUiState next) => state = next;
}

void main() {
  group('a request', () {
    late FakeQuickStartPort port;
    late QuickStart quickStart;
    setUp(() {
      port = FakeQuickStartPort();
      quickStart = QuickStart(port);
      addTearDown(quickStart.dispose);
    });

    test('that launched the app waits until somebody serves, and is served '
        'once', () async {
      port.request();
      await pumpEventQueue();
      expect(port.waiting, isTrue, reason: 'nobody could act on it yet');

      var served = 0;
      quickStart.serve(() => served++);
      await pumpEventQueue();
      expect(served, 1);
      expect(port.waiting, isFalse);

      // A new control, as after a rebuild of the shell.
      quickStart.serve(() => served++);
      await pumpEventQueue();
      expect(served, 1);
    });

    test('that arrives while somebody serves goes to them', () async {
      var served = 0;
      quickStart.serve(() => served++);
      await pumpEventQueue();
      expect(served, 0);
      port.request();
      await pumpEventQueue();
      expect(served, 1);
    });

    test('goes to the latest to serve, whatever the one before does', () async {
      final served = <String>[];
      final stopFirst = quickStart.serve(() => served.add('first'));
      final stopSecond = quickStart.serve(() => served.add('second'));
      stopFirst();
      port.request();
      await pumpEventQueue();
      expect(served, ['second']);

      stopSecond();
      port.request();
      await pumpEventQueue();
      expect(served, ['second']);
      expect(port.waiting, isTrue);
    });

    test('that is refused does not come back for the next to serve', () async {
      port.request();
      quickStart.refuse();
      await pumpEventQueue();
      port.request();
      await pumpEventQueue();

      var served = 0;
      quickStart.serve(() => served++);
      await pumpEventQueue();
      expect(served, 0);
      port.request();
      await pumpEventQueue();
      expect(served, 1);
    });

    test('that cannot be taken is logged, and the next one works', () async {
      var served = 0;
      port.failure = PlatformException(code: 'gone');
      final lines = await printedBy(() async {
        quickStart.serve(() => served++);
        await pumpEventQueue();
      });
      expect(lines.join('\n'), contains('could not take a request'));
      expect(served, 0);

      port.failure = null;
      port.request();
      await pumpEventQueue();
      expect(served, 1);
    });
  });

  group('the tile and the widget', () {
    test('are told of a change, and not of every second', () async {
      final port = FakeQuickStartPort();
      final container = ProviderContainer(
        overrides: [
          quickStartPortProvider.overrideWithValue(port),
          captureControllerProvider.overrideWith(_Recorder.new),
        ],
      );
      addTearDown(container.dispose);
      // Read and never listened to, as the record control does.
      container.read(quickStartProvider);
      final recorder =
          container.read(captureControllerProvider.notifier) as _Recorder;

      for (final state in [
        const RecordPreparing(),
        // Not open yet: `live` is never early.
        _at(CaptureStatus.starting),
        _at(CaptureStatus.recording, 1),
        _at(CaptureStatus.recording, 2),
        _at(CaptureStatus.recording, 3),
        _at(CaptureStatus.paused, 3),
        _at(CaptureStatus.recording, 4),
        _at(CaptureStatus.interrupted, 4),
        _at(CaptureStatus.recording, 5),
        // Closed, though the recording is still being put away.
        _at(CaptureStatus.finishing, 5),
        _at(CaptureStatus.done, 5),
        const RecordIdle(),
      ]) {
        recorder.becomes(state);
        await pumpEventQueue();
      }
      expect(port.reports, [
        RecorderReport.recording,
        RecorderReport.paused,
        RecorderReport.recording,
        RecorderReport.paused,
        RecorderReport.recording,
        RecorderReport.idle,
      ]);
    });

    test('are told when a recording ends by failing', () async {
      final port = FakeQuickStartPort();
      final quickStart = QuickStart(port);
      addTearDown(quickStart.dispose);
      quickStart
        ..recorderChanged(_at(CaptureStatus.recording))
        ..recorderChanged(
          const RecordFailed(AppFailure(FailureKind.engineFailed, 'It broke.')),
        );
      await pumpEventQueue();
      expect(port.reports, [RecorderReport.recording, RecorderReport.idle]);
    });

    test('that cannot be told do not stop the recording', () async {
      final port = FakeQuickStartPort()
        ..failure = PlatformException(code: 'gone');
      final quickStart = QuickStart(port);
      addTearDown(quickStart.dispose);
      final lines = await printedBy(() async {
        quickStart.recorderChanged(_at(CaptureStatus.recording));
        await pumpEventQueue();
      });
      expect(lines.join('\n'), contains('could not report recording'));
    });
  });

  group('the channel', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('dev.flocs.minute/quick_start');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('speaks the words QuickStart.kt and QuickStart.swift listen for', () async {
      final calls = <(String, Object?)>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add((call.method, call.arguments));
        return call.method == 'takeRequest' ? true : null;
      });
      final port = PlatformQuickStartPort();
      expect(await port.takeRequest(), isTrue);
      for (final report in RecorderReport.values) {
        await port.report(report);
      }
      expect(calls, [
        ('takeRequest', null),
        ('report', 'idle'),
        ('report', 'recording'),
        ('report', 'paused'),
      ]);
    });

    test('that announces a request already taken starts nothing more', () async {
      // A cold start on iOS: Dart can ask before the app is active, which is
      // when the request is announced.
      var waiting = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        final taken = waiting;
        waiting = false;
        return taken;
      });
      final quickStart = QuickStart(PlatformQuickStartPort());
      addTearDown(quickStart.dispose);
      var served = 0;
      quickStart.serve(() => served++);
      await pumpEventQueue();
      expect(served, 1);

      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('requested')),
        (_) {},
      );
      await pumpEventQueue();
      expect(served, 1);
    });

    test('says when a request arrives', () async {
      final port = PlatformQuickStartPort();
      final arrived = port.requested.first;
      unawaited(
        messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(const MethodCall('requested')),
          (_) {},
        ),
      );
      await arrived;
    });
  });

  test('what Record does follows the recorder', () {
    expect(const RecordIdle().onPress, RecordPress.start);
    expect(
      const RecordFailed(AppFailure(FailureKind.io, 'Full.')).onPress,
      RecordPress.start,
    );
    expect(const RecordPreparing().onPress, RecordPress.none);
    expect(
      {for (final s in CaptureStatus.values) s: _at(s).onPress},
      {
        CaptureStatus.idle: RecordPress.start,
        CaptureStatus.starting: RecordPress.open,
        CaptureStatus.recording: RecordPress.open,
        CaptureStatus.paused: RecordPress.open,
        CaptureStatus.interrupted: RecordPress.open,
        CaptureStatus.finishing: RecordPress.none,
        CaptureStatus.discarding: RecordPress.none,
        CaptureStatus.done: RecordPress.start,
        CaptureStatus.failed: RecordPress.start,
      },
    );
  });

  test('the recorder knows which unfinished row it is making', () {
    final unfinished = summaryOf(
      id: 1,
      state: RecordingLifecycle.recording,
    ).recording;
    final another = summaryOf(
      id: 2,
      state: RecordingLifecycle.recording,
    ).recording;
    for (final status in [
      CaptureStatus.starting,
      CaptureStatus.recording,
      CaptureStatus.paused,
      CaptureStatus.interrupted,
      CaptureStatus.finishing,
      CaptureStatus.discarding,
    ]) {
      expect(_at(status).isMaking(unfinished), isTrue, reason: '$status');
      expect(_at(status).isMaking(another), isFalse, reason: '$status');
    }

    // The row is there before the capture that names it.
    expect(const RecordPreparing().isMaking(unfinished), isTrue);
    expect(
      const RecordCapturing(CaptureState()).isMaking(unfinished),
      isTrue,
    );

    // Left behind by a process that was killed.
    expect(const RecordIdle().isMaking(unfinished), isFalse);
    expect(
      const RecordFailed(
        AppFailure(FailureKind.io, 'Full.'),
      ).isMaking(unfinished),
      isFalse,
    );

    // Saved, and only still being cleaned up.
    expect(
      _at(CaptureStatus.finishing).isMaking(
        summaryOf(id: 1, state: RecordingLifecycle.cleaning).recording,
      ),
      isFalse,
    );
  });
}
