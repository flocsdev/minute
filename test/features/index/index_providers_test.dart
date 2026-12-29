/// What the index gives way to, and how it learns that it may go on.
library;

import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/capture/asr/deferred_transcriber.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/capture/transcript_follow_up.dart';
import 'package:minute/features/cleanup/summary_service.dart';

class _Capture extends CaptureController {
  @override
  RecordUiState build() => const RecordIdle();

  void put(RecordUiState next) => state = next;
}

class _Summaries extends SummaryController {
  @override
  Map<int, SummaryState> build() => const {};

  void put(SummaryStatus status) =>
      state = {1: SummaryState(recordingId: 1, status: status)};
}

class _Transcriber extends Fake implements DeferredTranscriber {
  @override
  bool isBusy = false;
}

final _mayCatchUp = Provider<bool Function()>((ref) => () => mayCatchUpNow(ref));

final _mayWork = Provider<bool Function()>((ref) => () => mayWorkUnasked(ref));

void main() {
  late _Capture capture;
  late _Summaries summaries;
  late _Transcriber transcriber;
  late StreamController<TranscriptionProgress> replays;
  late ProviderContainer container;

  setUp(() async {
    capture = _Capture();
    summaries = _Summaries();
    transcriber = _Transcriber();
    replays = StreamController.broadcast();
    addTearDown(replays.close);
    container = ProviderContainer(
      overrides: [
        captureControllerProvider.overrideWith(() => capture),
        summaryControllerProvider.overrideWith(() => summaries),
        deferredTranscriberProvider.overrideWith((ref) async => transcriber),
        transcriptionProgressProvider.overrideWith((ref) => replays.stream),
      ],
    );
    addTearDown(container.dispose);
    container.listen(indexWaitProvider, (_, _) {});
    await container.read(deferredTranscriberProvider.future);
    await container.pump();
  });

  Future<void> replay({required bool running}) async {
    transcriber.isBusy = running;
    replays.add(
      TranscriptionProgress(
        recordingId: 1,
        status: running
            ? TranscriptionStatus.running
            : TranscriptionStatus.done,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    await container.pump();
  }

  test('nothing to wait for on a phone that is doing nothing', () {
    expect(container.read(indexWaitProvider), isNull);
    expect(container.read(_mayWork)(), isTrue);
  });

  test('a recording, from the press of Record until it has stopped', () {
    capture.put(const RecordPreparing());
    expect(container.read(indexWaitProvider), IndexWait.recording);
    expect(container.read(_mayWork)(), isFalse);

    // The band stays up until it is dismissed, and nothing is recording.
    capture.put(
      const RecordFailed(AppFailure(FailureKind.engineFailed, 'It broke.')),
    );
    expect(container.read(indexWaitProvider), isNull);
    expect(container.read(_mayWork)(), isTrue);
  });

  test('a transcription, until it has ended', () async {
    await replay(running: true);
    expect(container.read(indexWaitProvider), IndexWait.transcription);
    expect(container.read(_mayWork)(), isFalse);

    await replay(running: false);
    expect(container.read(indexWaitProvider), isNull);
    expect(container.read(_mayWork)(), isTrue);
  });

  test('a summary, from when it is queued until it is written', () {
    for (final status in [SummaryStatus.waiting, SummaryStatus.running]) {
      summaries.put(status);
      expect(container.read(indexWaitProvider), IndexWait.summary);
    }
    summaries.put(SummaryStatus.done);
    expect(container.read(indexWaitProvider), isNull);
  });

  group('older recordings are read', () {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();

    void put(AppLifecycleState state) =>
        binding.handleAppLifecycleStateChanged(state);
    setUp(() => put(AppLifecycleState.resumed));
    tearDown(() => put(AppLifecycleState.resumed));

    bool may() => container.read(_mayCatchUp)();

    test('with the app in front and nothing else going on', () {
      expect(may(), isTrue);
    });

    test('not during a recording', () {
      capture.put(const RecordPreparing());
      expect(may(), isFalse);
      capture.put(const RecordIdle());
      expect(may(), isTrue);
    });

    test('not during a transcription', () async {
      await replay(running: true);
      expect(may(), isFalse);
      await replay(running: false);
      expect(may(), isTrue);
    });

    test('not while a summary is wanted', () {
      for (final status in [SummaryStatus.waiting, SummaryStatus.running]) {
        summaries.put(status);
        expect(may(), isFalse);
      }
      summaries.put(SummaryStatus.done);
      expect(may(), isTrue);
    });

    test('not with the app away, and still under the notification shade', () {
      put(AppLifecycleState.inactive);
      expect(may(), isTrue);
      put(AppLifecycleState.hidden);
      expect(may(), isFalse);
      put(AppLifecycleState.paused);
      expect(may(), isFalse);
    });
  });

  test('the recording is what is named, when there are several', () {
    summaries.put(SummaryStatus.running);
    capture.put(const RecordPreparing());
    expect(container.read(indexWaitProvider), IndexWait.recording);
  });
}
