import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/llm/llm_provider.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/llm/local/scheduled_local_provider.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/result.dart';

import '../../support/llm_fakes.dart';

/// Ask's local provider: every call goes through the scheduler's memory check
/// and gets whichever engine is live *now*, never one cached at startup.
void main() {
  late Directory tempDir;
  late String modelPath;
  late FakeMemoryProbe probe;
  late List<FakeLlmEngineHost> hosts;
  late LocalLlmRuntime runtime;
  late InferenceScheduler scheduler;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('minute-scheduled-llm');
    modelPath = '${tempDir.path}/model.litertlm';
    File(modelPath).writeAsBytesSync(List<int>.filled(64, 0));

    probe = FakeMemoryProbe();
    hosts = [];
    runtime = LocalLlmRuntime(
      loader: (config) async {
        final host = FakeLlmEngineHost(
          sessionReplies: [ScriptedReply.whole('An answer.')],
        );
        hosts.add(host);
        return host;
      },
    );
    scheduler = InferenceScheduler(
      memoryProbe: probe,
      tierOverride: ResidencyTier.coResident,
    );
    await scheduler.start();
    scheduler.registerUnloader(ModelSlot.llm, () async {
      await runtime.unload();
      scheduler.markFreed(ModelSlot.llm);
    });
  });

  tearDown(() async {
    await scheduler.dispose();
    tempDir.deleteSync(recursive: true);
  });

  ScheduledLocalLlmProvider provider({AppFailure? Function()? blocker}) =>
      ScheduledLocalLlmProvider(
        runtime: runtime,
        scheduler: scheduler,
        config: fakeLlmConfig(modelPath: modelPath),
        loadBlocker: blocker,
      );

  Stream<LlmEvent> ask(ScheduledLocalLlmProvider p) => p.stream(
    system: 'system',
    messages: [LlmMessage.text(LlmRole.user, 'question')],
  );

  test('loads on first use and marks the slot resident', () async {
    final events = await ask(provider()).toList();

    expect(hosts, hasLength(1));
    expect(scheduler.residentSlots, contains(ModelSlot.llm));
    expect(
      events.whereType<LlmTextDelta>().map((e) => e.text).join(),
      'An answer.',
    );
  });

  test('an engine unloaded since the last question is loaded again', () async {
    // The stale-handle bug: the old provider held the engine it was built
    // with, and the scheduler had since disposed it.
    final p = provider();
    await ask(p).drain<void>();
    await scheduler.unload(ModelSlot.llm);
    expect(hosts.single.disposed, isTrue);

    await ask(p).drain<void>();

    expect(hosts, hasLength(2));
    expect(hosts.last.disposed, isFalse);
  });

  test('refuses when the live probe says it will not fit', () async {
    probe.availableBytes = 64 << 20;

    await expectLater(
      ask(provider()),
      emitsError(
        isA<AppFailure>().having(
          (f) => f.kind,
          'kind',
          FailureKind.outOfMemory,
        ),
      ),
    );
    expect(hosts, isEmpty);
  });

  test('a blocker refuses before anything is reserved or loaded', () async {
    const recording = AppFailure(
      FailureKind.outOfMemory,
      'This phone cannot answer questions and record at the same time.',
    );
    final readsBefore = probe.reads;

    await expectLater(
      ask(provider(blocker: () => recording)),
      emitsError(same(recording)),
    );
    expect(probe.reads, readsBefore);
    expect(hosts, isEmpty);
  });

  test('tools are refused before the model is loaded', () async {
    const tool = ToolSpec(name: 'search', description: '', parameters: {});
    final readsBefore = probe.reads;

    await expectLater(
      provider().stream(
        system: 'system',
        messages: [LlmMessage.text(LlmRole.user, 'question')],
        tools: const [tool],
      ),
      emitsError(isUnsupportedError),
    );
    await expectLater(
      provider().startConversation(system: 'system'),
      throwsUnsupportedError,
    );
    expect(probe.reads, readsBefore);
    expect(hosts, isEmpty);
  });
}
