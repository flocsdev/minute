/// Search by meaning on the phone: speed, memory, and whether the phone's
/// vectors are the host's vectors.
///
/// Step 7 of `docs/eng/11-semantic-search-plan.md`. Everything the retrieval
/// eval concluded rests on vectors computed on a dev machine; this is where
/// the phone's own build — dotprod kernels, Q8_0, the app's runtime — is
/// checked against them, and where the costs the plan estimated are measured.
///
/// **Run it with `flutter run`, never `flutter drive`** — `flutter drive`
/// uninstalls the app when it finishes, and Android deletes the app's data
/// with it (2026-10-06). Keep the screen on: a locked phone throttles a
/// foreground app 2–4× and makes every timing below meaningless.
///
/// ```sh
/// # On the dev machine: the host's vectors for the reference sentences.
/// tool/embed_eval_corpus.sh
/// adb push build/embedding_reference_llama.json \
///   /sdcard/Android/data/dev.flocs.minute/files/
/// flutter run --profile --no-resident -d <device> \
///   -t integration_test/semantic_device_test.dart
/// adb logcat -s flutter | grep -E '(MEM|TIME|PARITY|RESULT|SKIP)'
/// ```
///
/// No user data is read: the passages are the eval's invented corpus, and an
/// "hour of transcript" is made by repeating it.
// The measured numbers are the deliverable.
// ignore_for_file: avoid_print
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/llm/local/embedding_runtime.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_downloader.dart';
import 'package:minute/core/process_memory.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/search/embedding_service.dart';
import 'package:minute/features/search/semantic_search.dart';
import 'package:minute/features/search/vector_math.dart';
import 'package:path_provider/path_provider.dart';

import '../test/support/agent_eval/corpus.dart';
import '../test/support/agent_eval/haystack.dart';
import '../test/support/agent_eval/semantic_corpus.dart';
import 'support/device_models.dart';

/// Characters of speech in an hour of meeting: ~150 words a minute, ~6
/// characters a word. The basis for "embedding an hour takes under a minute".
const int _charsPerHour = 150 * 60 * 6;

/// The engine settings under measurement, one combination per process —
/// allocators keep what they were given, so a second setting in the same
/// process starts from the first one's high-water mark.
/// The defaults are the shipping values (`EmbedderConfig`).
const bool _repack = bool.fromEnvironment('MINUTE_EMBED_REPACK');
const int _context = int.fromEnvironment(
  'MINUTE_EMBED_CTX',
  defaultValue: 1024,
);
const int _batch = int.fromEnvironment('MINUTE_EMBED_BATCH', defaultValue: 4);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('search by meaning on this phone', (tester) async {
    // A frame, so the activity's window takes focus. Without one, a touch on
    // the black screen during a long measurement has nowhere to go and
    // Android reports an ANR five seconds later — seen on the S23 on
    // 2026-10-15, with nothing wrong with the app.
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: Text('Measuring search by meaning…')),
      ),
    );
    const spec = embeddingGemma300mQ8;
    final ready = await deviceModels.ensureAll([spec]);
    if (!ready.isOk) {
      print(
        'SKIP the search model could not be downloaded: ${ready.failureOrNull}',
      );
      return;
    }
    final file = await ModelDownloader.fileFor(spec, spec.primary);

    const process = ProcSelfMemoryReader();
    const probe = PlatformMemoryProbe();
    var peak = 0;
    Future<void> sample(String label) async {
      final own = await process.read();
      final device = await probe.read();
      if (own != null && own.footprintBytes > peak) peak = own.footprintBytes;
      print(
        'MEM $label ${own ?? 'n/a'} avail ${device.availableBytes >> 20} MB',
      );
    }

    await sample('before');
    final scheduler = InferenceScheduler(memoryProbe: probe);
    await scheduler.start();
    print('CONFIG repack $_repack · context $_context · batch $_batch');
    final runtime = EmbeddingRuntime(
      loader: (config) => spawnEmbedder(
        EmbedderConfig(
          modelId: config.modelId,
          modelPath: config.modelPath,
          contextTokens: _context,
          maxBatch: _batch,
          repackWeights: _repack,
        ),
      ),
    );
    scheduler.registerUnloader(ModelSlot.embedding, runtime.unload);
    addTearDown(runtime.unload);
    addTearDown(scheduler.dispose);
    final service = EmbeddingService(
      spec: spec,
      modelPath: file.path,
      runtime: runtime,
      scheduler: scheduler,
    );

    // Load, through the scheduler's reservation, timed.
    final loadClock = Stopwatch()..start();
    final first = await service.embedQuery('warm up');
    loadClock.stop();
    if (first case Err(:final failure)) {
      print('SKIP the search model did not load: $failure');
      return;
    }
    print('TIME load + first query ${loadClock.elapsedMilliseconds} ms');
    await sample('loaded');

    // ── Parity with the host ────────────────────────────────────────────────
    final external = await getExternalStorageDirectory();
    final reference = File('${external?.path}/embedding_reference_llama.json');
    if (reference.existsSync()) {
      final host = (jsonDecode(reference.readAsStringSync()) as Map)
          .cast<String, List<dynamic>>();
      var worst = 1.0;
      for (final sentence in referenceSentences) {
        final hostFull = host[sentence];
        if (hostFull == null) continue;
        final result = await service.embedDocuments([
          evalFormat.document(sentence),
        ]);
        final phone = result.valueOrNull!.single;
        final hostStored = toStoredVector(
          Float32List.fromList([
            for (final x in hostFull) (x as num).toDouble(),
          ]),
          evalFormat.storedDim,
        );
        worst = math.min(worst, dot(phone, hostStored));
      }
      print(
        'PARITY worst cosine phone vs host ${worst.toStringAsFixed(4)} '
        '${worst >= 0.99 ? 'PASS' : 'FAIL'}',
      );
    } else {
      print('PARITY skipped: push build/embedding_reference_llama.json first');
    }

    // ── An hour of transcript ───────────────────────────────────────────────
    final db = AppDatabase.memory();
    await seedCorpus(db, extra: haystack, extraSpeakers: evalSpeakers);
    final shipping = documentVariants.firstWhere(
      (v) => v.name == 'short+title',
    );
    final corpusTexts = [
      for (final p in await archivePassages(db, shipping)) p.text,
    ];
    await db.close();
    final hour = <String>[];
    var chars = 0;
    for (var i = 0; chars < _charsPerHour; i++) {
      final text = corpusTexts[i % corpusTexts.length];
      // Distinct strings, so nothing is served twice by any cache.
      hour.add('$text ($i)');
      chars += text.length;
    }
    final hourClock = Stopwatch()..start();
    final hourResult = await service.embedDocuments(hour);
    hourClock.stop();
    await sample('after an hour of passages');
    print(
      'TIME one meeting-hour: ${hour.length} passages in '
      '${hourClock.elapsedMilliseconds} ms '
      '(${(hour.length / hourClock.elapsedMilliseconds * 1000).toStringAsFixed(1)} /s) '
      '${hourResult.isOk ? '' : 'FAILED ${hourResult.failureOrNull}'}',
    );

    // ── A question ──────────────────────────────────────────────────────────
    final questionTimes = <int>[];
    for (final question in semanticEvalQuestions.take(10)) {
      final clock = Stopwatch()..start();
      await service.embedQuery(question.question);
      questionTimes.add(clock.elapsedMilliseconds);
    }
    questionTimes.sort();
    print(
      'TIME question embed median ${questionTimes[questionTimes.length ~/ 2]} ms',
    );

    // ── Searching ten thousand passages ─────────────────────────────────────
    final random = math.Random(7);
    const rows = 10000;
    final dim = evalFormat.storedDim;
    final index = InMemoryPassageIndex.from(
      key: spec.embeddingKey!,
      dim: dim,
      rows: [
        for (var i = 0; i < rows; i++)
          (
            PassageRef(id: i, recordingId: i ~/ 60),
            toStoredVector(
              Float32List.fromList([
                for (var d = 0; d < dim; d++) random.nextDouble() - 0.5,
              ]),
              dim,
            ),
          ),
      ],
    );
    final query = (await service.embedQuery(
      'who is worried about the launch',
    )).valueOrNull!;
    final searchClock = Stopwatch()..start();
    for (var i = 0; i < 20; i++) {
      index.nearestNow(query, 8, key: spec.embeddingKey!);
    }
    print(
      'TIME search $rows passages ${searchClock.elapsedMilliseconds / 20} ms',
    );

    print('RESULT peak footprint ${peak >> 20} MB');
  });
}
