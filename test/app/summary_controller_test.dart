/// When a summary is allowed to run.
///
/// The policy lives on the controller because two callers want it: the capture
/// pipeline fires a summary automatically after every recording, and the `⋯`
/// menu fires one on demand. A device that cannot run the model must not have
/// work queued against it from either.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/cleanup/summary_service.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';

import '../support/llm_fakes.dart';

const int gb = 1 << 30;

void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late FakeLlmEngineHost host;
  late Directory tempDir;
  late String modelPath;

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    host = FakeLlmEngineHost();
    tempDir = Directory.systemTemp.createTempSync('minute-summary-ctrl');
    modelPath = '${tempDir.path}/model.litertlm';
    File(modelPath).writeAsBytesSync(List<int>.filled(16, 0));
  });

  tearDown(() async {
    await db.close();
    tempDir.deleteSync(recursive: true);
  });

  Future<SummaryService> buildService({
    Future<LlmEngineHost> Function()? load,
  }) async {
    final scheduler = InferenceScheduler(
      memoryProbe: FakeMemoryProbe(totalBytes: 8 * gb, availableBytes: 6 * gb),
      tierOverride: ResidencyTier.coResident,
    );
    await scheduler.start();
    addTearDown(scheduler.dispose);

    return SummaryService(
      repository: repo,
      runtime: LocalLlmRuntime(loader: (_) => load?.call() ?? Future.value(host)),
      scheduler: scheduler,
      modelConfig: fakeLlmConfig(modelPath: modelPath),
      preferredShape: () async => null,
    );
  }

  Future<ProviderContainer> containerFor(LlmReadiness readiness) async {
    final service = await buildService();
    addTearDown(service.dispose);

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        llmReadinessProvider.overrideWithValue(readiness),
        summaryServiceProvider.overrideWith((ref) async => service),
        recordingRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<int> recordingWithTranscript() async {
    final rec = await repo.startRecording(
      uuid: 'r1',
      title: 'Platform sync',
      startedAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    await repo.appendSegments(rec.id, [
      const NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 2),
        text: 'THE AUDIT CLOSES ON THE TWENTY THIRD',
      ),
    ]);
    return rec.id;
  }

  test('runs when the device is ready', () async {
    host.sessionReplies = [
      ScriptedReply.whole('SUMMARY\nThe audit closes on the 23rd.'),
    ];
    final container = await containerFor(LlmReadiness.ready);
    final id = await recordingWithTranscript();

    await container.read(summaryControllerProvider.notifier).summarize(id);

    final notes = await repo.notesOf(id);
    expect(notes, hasLength(1));
    expect(notes.single.body, 'The audit closes on the 23rd.');
  });

  for (final readiness in [
    LlmReadiness.checking,
    LlmReadiness.notDownloaded,
    LlmReadiness.unsupportedDevice,
  ]) {
    test('does nothing while readiness is ${readiness.name}', () async {
      final container = await containerFor(readiness);
      final id = await recordingWithTranscript();

      await container.read(summaryControllerProvider.notifier).summarize(id);

      // No model was loaded and no note was written. `checking` matters as much
      // as the other two: firing during the memory probe would queue work
      // against a device that has not said what it can do yet.
      expect(host.sessions, isEmpty);
      expect(await repo.notesOf(id), isEmpty);
    });
  }

  test('surfaces status so the WRITING SUMMARY band has something to show',
      () async {
    host.sessionReplies = [ScriptedReply.whole('SUMMARY\nDone.')];
    final container = await containerFor(LlmReadiness.ready);
    final id = await recordingWithTranscript();

    await container.read(summaryControllerProvider.notifier).summarize(id);
    // Broadcast delivery is a microtask behind the emit.
    await pumpEventQueue();

    expect(
      container.read(summaryStatusProvider(id))?.status,
      SummaryStatus.done,
    );
  });

  test('a service rebuilt mid-job cannot strand WRITING SUMMARY on screen',
      () async {
    // The field bug. A download finishing or the selection changing rebuilds
    // `summaryServiceProvider`; the controller re-subscribes to the new
    // service, and the old one's `done` went to nobody. The screen said
    // WRITING SUMMARY for the rest of the session — over a summary that had
    // been written.
    host.sessionReplies = [ScriptedReply.whole('SUMMARY\nWritten anyway.')];
    final gate = Completer<void>();
    final first = await buildService(
      load: () async {
        await gate.future;
        return host;
      },
    );
    final second = await buildService();
    addTearDown(first.dispose);
    addTearDown(second.dispose);

    final services = [first, second];
    final container = ProviderContainer(
      overrides: [
        llmReadinessProvider.overrideWithValue(LlmReadiness.ready),
        summaryServiceProvider.overrideWith((ref) async => services.removeAt(0)),
        recordingRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    final id = await recordingWithTranscript();

    final job = container.read(summaryControllerProvider.notifier).summarize(id);
    await pumpEventQueue();
    expect(container.read(summaryStatusProvider(id))?.isActive, isTrue);

    // Rebuilt while the first service is still loading its model.
    container.invalidate(summaryServiceProvider);
    await container.read(summaryServiceProvider.future);

    gate.complete();
    await job;
    await pumpEventQueue();

    expect(
      container.read(summaryStatusProvider(id))?.status,
      SummaryStatus.done,
    );
    expect((await repo.notesOf(id)).single.body, 'Written anyway.');
  });

  test('reports the step the job is on, not WRITING from the start',
      () async {
    host.sessionReplies = [ScriptedReply.whole('SUMMARY\nDone.')];
    final gate = Completer<void>();
    final service = await buildService(
      load: () async {
        await gate.future;
        return host;
      },
    );
    addTearDown(service.dispose);
    final container = ProviderContainer(
      overrides: [
        llmReadinessProvider.overrideWithValue(LlmReadiness.ready),
        summaryServiceProvider.overrideWith((ref) async => service),
        recordingRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    final id = await recordingWithTranscript();

    final job = container.read(summaryControllerProvider.notifier).summarize(id);
    await pumpEventQueue();
    expect(
      container.read(summaryStatusProvider(id))?.status,
      SummaryStatus.loading,
    );

    gate.complete();
    await job;
  });

  test('a ready device with no model file is told so, not ignored', () async {
    // Readiness reads the selection; the service also needs the file. The
    // button used to do nothing at all in that gap.
    final container = ProviderContainer(
      overrides: [
        llmReadinessProvider.overrideWithValue(LlmReadiness.ready),
        summaryServiceProvider.overrideWith((ref) async => null),
        recordingRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    final id = await recordingWithTranscript();

    await container.read(summaryControllerProvider.notifier).summarize(id);

    final state = container.read(summaryStatusProvider(id));
    expect(state?.status, SummaryStatus.failed);
    expect(state?.failure?.kind, FailureKind.modelMissing);
  });

  test('a second tap joins the job in flight', () async {
    host.sessionReplies = [ScriptedReply.whole('SUMMARY\nOnce.')];
    final container = await containerFor(LlmReadiness.ready);
    final id = await recordingWithTranscript();
    final controller = container.read(summaryControllerProvider.notifier);

    await Future.wait([controller.summarize(id), controller.summarize(id)]);

    expect(host.sessions, hasLength(1));
  });

  test('a failure is left in the state rather than thrown at the caller',
      () async {
    // The capture pipeline fires this unawaited; an exception escaping here
    // would be an unhandled error on a path the user cannot see.
    host.generateError = StateError('decode failed');
    final container = await containerFor(LlmReadiness.ready);
    final id = await recordingWithTranscript();

    await container.read(summaryControllerProvider.notifier).summarize(id);
    await pumpEventQueue();

    expect(
      container.read(summaryStatusProvider(id))?.status,
      SummaryStatus.failed,
    );
  });
}
