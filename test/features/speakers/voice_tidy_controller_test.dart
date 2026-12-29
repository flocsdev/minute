/// When *Tidy voices* is offered, and that it says no by itself when it is not.
///
/// A recording, a replay, Re-detect and *Learn voices again* each read the
/// voices once and write to them by id afterwards.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/capture/asr/deferred_transcriber.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/cleanup/summary_service.dart';
import 'package:minute/features/speakers/diarization_service.dart';
import 'package:minute/features/speakers/redetect_controller.dart';
import 'package:minute/features/speakers/voice_learning_controller.dart';
import 'package:minute/features/speakers/voice_tidy_controller.dart';

import '../settings/settings_fixtures.dart';

class _Capture extends CaptureController {
  @override
  RecordUiState build() => const RecordIdle();

  void put(RecordUiState next) => state = next;
}

class _Summaries extends SummaryController {
  @override
  Map<int, SummaryState> build() => const {};
}

class _Learning extends VoiceLearningController {
  void put(VoiceLearningState next) => state = next;
}

class _Transcriber extends Fake implements DeferredTranscriber {
  @override
  bool isBusy = false;
}

class _Diarization extends Fake implements DiarizationService {
  final listening = Completer<Result<DiarizationOutcome>>();

  @override
  Future<Result<DiarizationOutcome>> redetect(
    int recordingId, {
    int? expectedSpeakers,
    required bool Function() voicesHeld,
  }) {
    this.voicesHeld = voicesHeld;
    return listening.future;
  }

  bool Function()? voicesHeld;
}

void main() {
  late _Capture capture;
  late _Learning learning;
  late _Transcriber transcriber;
  late _Diarization diarization;
  late StreamController<TranscriptionProgress> replays;
  late FakeVoiceTidier tidier;
  late ProviderContainer container;

  setUp(() async {
    capture = _Capture();
    learning = _Learning();
    transcriber = _Transcriber();
    diarization = _Diarization();
    replays = StreamController.broadcast();
    addTearDown(replays.close);
    tidier = FakeVoiceTidier(strays: 3);
    container = ProviderContainer(
      overrides: [
        captureControllerProvider.overrideWith(() => capture),
        summaryControllerProvider.overrideWith(_Summaries.new),
        voiceLearningProvider.overrideWith(() => learning),
        deferredTranscriberProvider.overrideWith((ref) async => transcriber),
        transcriptionProgressProvider.overrideWith((ref) => replays.stream),
        diarizationServiceProvider.overrideWith((ref) async => diarization),
        voiceTidierProvider.overrideWithValue(tidier),
      ],
    );
    addTearDown(container.dispose);
    container.listen(tidyOfferProvider, (_, _) {});
    await container.read(deferredTranscriberProvider.future);
    await container.read(strayVoicesProvider.future);
    await container.pump();
  });

  int? offered() => container.read(tidyOfferProvider)?.count;

  /// Counted afresh: nothing asks the database while there is no offer.
  Future<void> expectOffered(int count) async {
    offered();
    await container.read(strayVoicesProvider.future);
    await container.pump();
    expect(offered(), count);
  }

  Future<void> expectRefused() async {
    expect(offered(), isNull);
    final result = await container.read(voiceTidyProvider).tidy();
    expect(result.failureOrNull?.kind, FailureKind.cancelled);
    expect(result.failureOrNull?.message, contains('No voices were removed'));
    expect(tidier.tidied, 0);
  }

  test('offered when nothing is going on, and gone once it is done', () async {
    await expectOffered(3);
    final result = await container.read(voiceTidyProvider).tidy();
    expect(result.isOk, isTrue);
    await container.pump();
    expect(offered(), isNull);
  });

  test('not from the press of Record until the recording is over', () async {
    capture.put(const RecordPreparing());
    await expectRefused();
    capture.put(const RecordIdle());
    await expectOffered(3);
  });

  test('not while a recording is transcribed', () async {
    Future<void> replay(TranscriptionStatus status) async {
      transcriber.isBusy = status == TranscriptionStatus.running;
      replays.add(TranscriptionProgress(recordingId: 1, status: status));
      await Future<void>.delayed(Duration.zero);
      await container.pump();
    }

    await replay(TranscriptionStatus.running);
    await expectRefused();
    await replay(TranscriptionStatus.done);
    await expectOffered(3);
  });

  test('not while voices are learned', () async {
    learning.put(const VoiceLearningRunning(done: 1, total: 4));
    await expectRefused();
    learning.put(const VoiceLearningIdle());
    await expectOffered(3);
  });

  group('not while speakers are found again', () {
    test('until they are on their lines', () async {
      final job = container.read(redetectProvider.notifier).redetect(1);
      await container.pump();
      await expectRefused();

      diarization.listening.complete(
        const Ok(DiarizationOutcome(speakersFound: 2, segmentsAttributed: 9)),
      );
      expect((await job)?.valueOrNull?.speakersFound, 2);
      await expectOffered(3);
    });

    test('and it learns, at the time it writes, whether a recording holds '
        'the voices', () async {
      final job = container.read(redetectProvider.notifier).redetect(1);
      await container.pump();
      // Its own run is not somebody else.
      expect(diarization.voicesHeld?.call(), isFalse);
      capture.put(const RecordPreparing());
      expect(diarization.voicesHeld?.call(), isTrue);
      capture.put(const RecordIdle());
      expect(diarization.voicesHeld?.call(), isFalse);

      diarization.listening.complete(
        const Ok(DiarizationOutcome(speakersFound: 0, segmentsAttributed: 0)),
      );
      await job;
    });

    test('or it broke', () async {
      final job = container.read(redetectProvider.notifier).redetect(1);
      await container.pump();
      await expectRefused();

      diarization.listening.completeError(StateError('no'));
      expect((await job)?.failureOrNull?.kind, FailureKind.engineFailed);
      await expectOffered(3);
    });
  });
}
