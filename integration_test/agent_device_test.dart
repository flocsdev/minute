/// How well the local model answers from excerpts, on the phone.
///
/// The arms are the two retrieval baselines, naive and with a rewritten query.
/// The tool loop is not among them: a local model is not offered tools
/// (`docs/eng/16-litert-lm-plan.md` D3).
///
/// ```sh
/// flutter drive --driver=test_driver/integration_test.dart \
///   --target=integration_test/agent_device_test.dart --profile -d <device>
///
/// # a smoke run, five questions, one arm
/// flutter drive … --dart-define=EVAL_LIMIT=5 --dart-define=EVAL_ARMS=rag-rewrite
/// ```
///
/// **Physical device, profile mode.** A debug build runs the JIT and the
/// simulator has a desktop CPU with no thermal ceiling; both report numbers
/// that are not true.
///
/// Two things about how this is structured, each of which cost a real
/// measurement somewhere:
///
/// * **Arms interleave per question.** A model on a phone for an hour thermally
///   throttles, so running arm-by-arm gives the second arm a hotter device and
///   the comparison silently measures temperature. Per-question wall clock is
///   emitted so throttling is visible in the data instead of hidden by it.
/// * **Results are written after every question**, into `binding.reportData`.
///   A run that dies at question 31 keeps thirty. The driver is configured with
///   `writeResponseOnFailure: true` for exactly this.
// The measured numbers are the deliverable and must survive a profile build
// where the logger is not attached.
// ignore_for_file: avoid_print
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/llm/local/litert_engine_host.dart';
import 'package:minute/core/llm/local/local_llm_provider.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_downloader.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/agent/archive_document.dart';
import 'package:minute/features/agent/archive_paths.dart';
import 'package:minute/features/agent/archive_repository.dart';

import '../test/support/agent_eval/corpus.dart';
import '../test/support/agent_eval/grading.dart';
import '../test/support/agent_eval/questions.dart';
import '../test/support/agent_eval/rag_baseline.dart';
import 'support/device_models.dart';

/// Which arms to run. Comma-separated; default is everything local.
const String _armsFlag = String.fromEnvironment(
  'EVAL_ARMS',
  defaultValue: 'rag-naive,rag-rewrite',
);

/// How many questions. The full set is forty; a smoke run wants five.
const int _limit = int.fromEnvironment('EVAL_LIMIT', defaultValue: 40);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('agent quality', (tester) async {
    final arms = _armsFlag.split(',').map((a) => a.trim()).toSet();
    final questions = evalQuestions.take(_limit).toList();

    final db = AppDatabase.memory();
    addTearDown(db.close);
    final seeded = await seedCorpus(db);
    final archive = ArchiveRepository(db);

    final grader = Grader(
      seeded: seeded,
      documents: await _allDocuments(archive),
    );

    final reading = await const PlatformMemoryProbe().read();
    print('device: $reading');

    final spec = defaultLlmFor(reading.totalBytes);
    if (spec == null) {
      print('no local model for this device — nothing to measure');
      return;
    }

    final downloaded = await deviceModels.download(spec);
    if (downloaded case Err(:final failure)) {
      fail('model unavailable: ${failure.message}');
    }
    final path = (await ModelDownloader.fileFor(spec, spec.primary)).path;

    final runtime = LocalLlmRuntime(
      loader: LiteRtLoader(beforeInitialize: deviceModels.start).load,
    );
    addTearDown(runtime.unload);
    final host = await runtime.load(
      LlmModelConfig.forSpec(spec, modelPath: path, tier: reading.tier),
    );
    if (host case Err(:final failure)) fail('load failed: ${failure.message}');

    final engine = (host as Ok<LlmEngineHost>).value;
    final results = <Map<String, Object?>>[];

    for (final question in questions) {
      // Interleaved: every arm sees the same question before any arm sees the
      // next one, so a warming device affects all arms equally.
      for (final arm in arms) {
        final started = DateTime.now();
        final outcome = await _runArm(
          arm: arm,
          question: question,
          engine: engine,
          spec: spec,
          archive: archive,
          db: db,
          seeded: seeded,
        );
        if (outcome == null) continue;

        final score = grader.score(outcome);
        final row = {
          'question': question.id,
          'stratum': question.stratum.name,
          'arm': arm,
          'passed': score.passed,
          'answeredCorrectly': score.answeredCorrectly,
          'validCitations': score.validCitations,
          'correctButUncited': score.correctButUncited,
          'citedWrongly': score.citedWrongly,
          'abstained': score.abstained,
          'wallClockMs': DateTime.now().difference(started).inMilliseconds,
          'ttftMs': outcome.timeToFirstToken?.inMilliseconds,
        };
        results.add(row);

        // After every question, not at the end. A run that dies keeps what it
        // had, and the driver writes the data out even on failure.
        binding.reportData = {'agentEval': results};
        print(jsonEncode(row));
      }
    }

    _printSummary(results);
  }, timeout: const Timeout(Duration(hours: 2)));
}

Future<AnswerUnderTest?> _runArm({
  required String arm,
  required EvalQuestion question,
  required LlmEngineHost engine,
  required ModelSpec spec,
  required ArchiveRepository archive,
  required AppDatabase db,
  required SeededCorpus seeded,
}) async {
  switch (arm) {
    case 'rag-naive' || 'rag-rewrite':
      final rag = RagBaseline(
        provider: LocalLlmProvider(modelId: spec.id, host: engine),
        archive: archive,
        db: db,
        seeded: seeded,
      );
      final result = await rag.answer(
        question,
        variant: arm == 'rag-naive' ? RagVariant.naive : RagVariant.rewrite,
      );
      return AnswerUnderTest(
        question: question,
        answer: result.answer,
        wallClock: result.wallClock,
        timeToFirstToken: result.timeToFirstToken,
      );

    default:
      return null;
  }
}

/// Every recording document, so a citation resolves by lookup.
Future<Map<String, ArchiveDocument>> _allDocuments(
  ArchiveRepository archive,
) async {
  final documents = <String, ArchiveDocument>{};
  for (final entry in corpus) {
    final day = dayDirectory(entry.startedAt);
    for (final listed in await archive.list(
      parseArchivePath('/recordings/$day'),
    )) {
      final path = '/recordings/$day/${listed.name}';
      final document = await archive.document(parseArchivePath(path));
      if (document != null) documents[path] = document;
    }
  }
  return documents;
}

void _printSummary(List<Map<String, Object?>> results) {
  print('');
  print('── summary ────────────────────────────────────────────');
  final arms = {for (final r in results) r['arm']! as String};
  for (final arm in arms) {
    for (final stratum in Stratum.values) {
      final rows = results.where(
        (r) => r['arm'] == arm && r['stratum'] == stratum.name,
      );
      if (rows.isEmpty) continue;
      final passed = rows.where((r) => r['passed'] == true).length;
      print('${arm.padRight(12)} ${stratum.name.padRight(13)} '
          '$passed/${rows.length}');
    }
  }
}
