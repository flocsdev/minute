import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/llm/local/embedding_runtime.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/search/embedding_service.dart';
import 'package:minute/features/search/vector_math.dart';

import '../../support/llm_fakes.dart';

/// The service is where residency rules meet the model: reserve before load,
/// refuse cleanly, and hand back vectors fit to store.
void main() {
  late FakeMemoryProbe probe;
  late InferenceScheduler scheduler;
  late _FakeHost host;
  late int loads;
  late EmbeddingService service;
  late File model;

  setUp(() async {
    probe = FakeMemoryProbe();
    scheduler = InferenceScheduler(memoryProbe: probe);
    await scheduler.start();
    host = _FakeHost();
    loads = 0;
    final dir = await Directory.systemTemp.createTemp('embed');
    model = File('${dir.path}/model.gguf')..writeAsBytesSync([0]);
    addTearDown(() => dir.delete(recursive: true));
    service = EmbeddingService(
      spec: embeddingGemma300mQ8,
      modelPath: model.path,
      runtime: EmbeddingRuntime(
        loader: (_) async {
          loads++;
          return host;
        },
        cpuSupported: () => true,
      ),
      scheduler: scheduler,
    );
  });

  tearDown(() => scheduler.dispose());

  test(
    'a question comes back prompted, cut to the stored width, normalised',
    () async {
      final result = await service.embedQuery('who owns the vendor window');

      final vector = result.valueOrNull!;
      expect(
        vector,
        hasLength(embeddingGemma300mQ8.embeddingFormat!.storedDim),
      );
      expect(dot(vector, vector), closeTo(1, 1e-5));
      expect(
        host.seen.single,
        'task: search result | query: who owns the vendor window',
      );
      expect(scheduler.residentSlots, contains(ModelSlot.embedding));
    },
  );

  test('loads once for many calls', () async {
    await service.embedQuery('one');
    await service.embedDocuments(['two', 'three']);
    expect(loads, 1);
  });

  test('no memory: refused before anything loads, and said so', () async {
    probe.availableBytes = 10 << 20;

    final result = await service.embedQuery('anything');

    expect(result.failureOrNull?.kind, FailureKind.outOfMemory);
    expect(loads, 0);
  });

  test('a native failure is a failure, not a crash', () async {
    host.fail = true;
    final result = await service.embedDocuments(['x']);
    expect(result.failureOrNull?.kind, FailureKind.engineFailed);
  });

  test('vectors are tagged with the vector space, revision included', () {
    expect(service.modelId, 'embeddinggemma-300m-q8-0~r1');
    expect(service.key, 'embeddinggemma-300m-q8-0~r1@256');
  });
}

class _FakeHost implements EmbedderHost {
  final List<String> seen = [];
  bool fail = false;

  @override
  Future<List<Float32List>> embedAll(List<String> texts) async {
    if (fail) throw StateError('decode failed');
    seen.addAll(texts);
    return [
      for (final text in texts)
        toStoredVector(
          Float32List.fromList([
            for (var i = 0; i < 768; i++)
              ((text.hashCode >> (i % 24)) & 7) + 1.0,
          ]),
          768,
        ),
    ];
  }

  @override
  Future<void> dispose() async {}
}
