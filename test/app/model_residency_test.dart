/// The scheduler and the recogniser, wired as the app wires them.
///
/// The rule for two models is tested beside the scheduler. What can break
/// without an error is the wiring: a recogniser that reports no cost fits
/// beside anything.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';

import '../support/fakes.dart';
import '../support/llm_fakes.dart';

void main() {
  test('the loaded recogniser counts with what it was reserved for', () async {
    final engine = FakeAsrEngine();
    final container = ProviderContainer(
      overrides: [
        memoryProbeProvider.overrideWithValue(
          FakeMemoryProbe(totalBytes: s23TotalBytes, availableBytes: 1 << 30)
            ..reclaimsCachedApps = true,
        ),
        asrEngineProvider.overrideWithValue(engine),
      ],
    );
    addTearDown(container.dispose);
    final scheduler = await container.read(inferenceReadyProvider.future);
    expect(scheduler.tier, ResidencyTier.coResident);
    expect(scheduler.residentSlots, isEmpty);

    await engine.load(
      AsrModelPaths(
        modelId: 'parakeet',
        architecture: AsrArchitecture.transducer,
        assetPaths: const {},
        vadModelPath: '/models/silero_vad.onnx',
        residentEstimateBytes: parakeetUltra.totalBytes,
      ),
    );
    expect(scheduler.residentSlots, {ModelSlot.asr});

    final room = await scheduler.reserve(ModelSlot.llm, gemmaOnGpu);

    expect(room.isOk, isTrue);
    expect(engine.unloadCalls, 1);
    expect(scheduler.residentSlots, isEmpty);
  });
}
