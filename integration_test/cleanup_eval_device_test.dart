/// What the cleanup prompt makes the model write, on a real device.
///
/// Runs every line of `test/support/cleanup_eval/cleanup_cases.dart` through this
/// device's default language model, and prints each reply with its verdict and
/// then a table. **The rule a new prompt has to pass is decision M39**, and the
/// numbers are in `docs/eng/07-testing.md` §8.
///
/// It goes the way the app goes: `CleanupService` opens one session per
/// recording, instructions once, and sends each segment's raw text as a turn.
/// Here each group of cases is a recording. Only the `hints` group has
/// corrections. The whole set is run for each prompt before the next.
///
/// ```sh
/// flutter run --profile -d <device> \
///   -t integration_test/cleanup_eval_device_test.dart
/// ```
///
/// **Never `flutter drive`**: it uninstalls the app when it finishes, and the
/// recordings go with it. The run above replaces the app with this test and keeps
/// its data; install the app again afterwards. Without `--no-resident`, because
/// on iOS the output is read through `flutter run`; on Android add it and read
/// `adb logcat -s flutter`. Keep the device unlocked: the GPU is refused to an
/// app in the background.
///
/// Timings are not printed. What is measured is what the model writes, which
/// depends on the model file and the prompt.
// The replies are the deliverable.
// ignore_for_file: avoid_print
library;

import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/llm/local/litert_engine_host.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_downloader.dart';
import 'package:minute/features/cleanup/cleanup_prompt.dart';
import 'package:minute/features/cleanup/cleanup_service.dart';
import 'package:minute/features/library/recording.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../test/support/cleanup_eval/cleanup_cases.dart';
import '../test/support/cleanup_eval/cleanup_score.dart';
import 'support/device_models.dart';

/// The prompts to measure, by the name the output carries.
///
/// A prompt on trial is added here as `candidate`, so both run on the same
/// device in one go, and moves to `cleanup_prompt.dart` only if it passes.
const Map<String, String Function(List<Correction>)> _prompts = {
  'shipping': cleanupInstructions,
};

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the cleanup prompt, on the frozen lines', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: Text('Measuring the cleanup prompt…')),
      ),
    );
    await WakelockPlus.enable();
    addTearDown(WakelockPlus.disable);

    const probe = PlatformMemoryProbe();
    final reading = await probe.read();
    final spec = defaultLlmFor(reading.totalBytes);
    if (spec == null || reading.tier == ResidencyTier.none) {
      print('SKIP this device is below the local-LLM floor, by design');
      return;
    }

    final ready = await deviceModels.ensureAll([spec]);
    expect(ready.isOk, isTrue, reason: '${ready.failureOrNull?.message}');
    final file = await ModelDownloader.fileFor(spec, spec.primary);

    final scheduler = InferenceScheduler(memoryProbe: probe);
    await scheduler.start();
    addTearDown(scheduler.dispose);
    final runtime = LocalLlmRuntime(
      loader: LiteRtLoader(beforeInitialize: deviceModels.start).load,
    );
    addTearDown(runtime.unload);

    final config = LlmModelConfig.forSpec(
      spec,
      modelPath: file.path,
      tier: reading.tier,
    );
    final loaded = await runtime.load(config);
    expect(loaded.isOk, isTrue, reason: '${loaded.failureOrNull?.message}');
    final host = loaded.valueOrNull!;
    scheduler
      ..registerUnloader(ModelSlot.llm, runtime.unload)
      ..markResident(ModelSlot.llm, config.memoryEstimate());
    print('MODEL ${spec.id} on ${host.activeBackend.name}');

    final tallies = <String, CleanupTally>{};
    for (final MapEntry(key: name, value: instructions) in _prompts.entries) {
      final verdicts = <CleanupVerdict>[];
      for (final group in CleanupGroup.values) {
        final session = await host.createSession(
          system: instructions(
            group == CleanupGroup.hints ? cleanupHints : const [],
          ),
        );
        var first = true;
        for (final item in cleanupCases.where((c) => c.group == group)) {
          final cleaned = await scheduler.withLlm(
            () => cleanLine(session, item.raw),
          );
          // What the engine read for a session's first turn is the instructions
          // and that line, so between two prompts only the instructions differ.
          if (first) {
            print(
              'READ $name ${group.name} '
              '${session.lastTiming?.promptTokens} tokens',
            );
            first = false;
          }
          final verdict = scoreCleanup(item, cleaned);
          verdicts.add(verdict);
          print(
            'CASE ${jsonEncode({
              'prompt': name,
              'id': item.id,
              'output': verdict.output,
              'wer': verdict.wer,
              'failures': verdict.failures,
            })}',
          );
        }
        await session.dispose();
      }
      tallies[name] = CleanupTally(verdicts);
    }

    for (final MapEntry(key: name, value: tally) in tallies.entries) {
      final block = _prompts[name]!(const []);
      print('TABLE $name instructions ${block.length} characters');
      for (final group in CleanupGroup.values) {
        print('TABLE $name ${group.name}: ${tally.of(group)}');
      }
      print('TABLE $name overall: $tally');
    }
    print('DONE');
  }, timeout: const Timeout(Duration(minutes: 30)));
}
