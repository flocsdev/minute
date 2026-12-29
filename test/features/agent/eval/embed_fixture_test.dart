// A generator, not a check: it writes the committed vector fixture.
// ignore_for_file: avoid_print
@Tags(['model'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/llm/local/embedding_runtime.dart';

import '../../../support/agent_eval/corpus.dart';
import '../../../support/agent_eval/semantic_corpus.dart';
import '../../../support/agent_eval/vector_fixture.dart';

/// Embeds every string the semantic eval needs with the real model, and adds
/// whatever is missing to `test/support/agent_eval/vectors/`.
///
/// Skipped unless both are set — `tool/embed_eval_corpus.sh` sets them:
///
///     MINUTE_LLAMA_DYLIB  libllama.dylib built at the app's llama.cpp commit
///     MINUTE_EMBED_GGUF   the catalog's GGUF, verified by size and hash
///
/// It goes through `spawnEmbedder` and the `llama_cpp_dart` worker, exactly as
/// the phone does — not through a CLI — so a pooling or prompt mistake in the
/// app's own code shows up here, in the fixture, and in the eval.
void main() {
  final dylib = Platform.environment['MINUTE_LLAMA_DYLIB'];
  final gguf = Platform.environment['MINUTE_EMBED_GGUF'];
  final enabled = dylib != null && gguf != null;

  test(
    'embeds the eval corpus, the questions and the reference sentences',
    () async {
      final db = AppDatabase.memory();
      await seedCorpus(db, extra: semanticHaystack, extraSpeakers: evalSpeakers);

      final texts = <String>{
        for (final variant in documentVariants)
          for (final p in await archivePassages(db, variant)) p.text,
        ...evalQueryTexts,
        ...referenceTexts,
      };
      await db.close();

      final fixture =
          VectorFixture.load(evalEmbeddingModel.id) ??
          VectorFixture(evalEmbeddingModel.embeddingDim!);
      // Only what the eval asks for: a corpus or prompt edit leaves vectors
      // for strings that no longer exist, and they would only grow the file.
      final wanted = {for (final text in texts) fixtureKey(text)};
      fixture.vectors.removeWhere((key, _) => !wanted.contains(key));
      final missing = fixture.missing(texts);
      print('${texts.length} texts, ${missing.length} to embed');

      final host = await spawnEmbedder(
        EmbedderConfig(
          modelId: evalEmbeddingModel.id,
          modelPath: gguf!,
          contextTokens: evalFormat.contextTokens,
        ),
        libraryPath: dylib,
      );
      try {
        final started = DateTime.now();
        final vectors = await host.embedAll(missing);
        final elapsed = DateTime.now().difference(started);
        for (final (i, text) in missing.indexed) {
          fixture.put(text, vectors[i]);
        }
        print(
          'embedded ${missing.length} in ${elapsed.inMilliseconds} ms '
          '(${(missing.length / (elapsed.inMilliseconds / 1000 + 1e-9)).toStringAsFixed(1)} /s on this machine)',
        );

        // Normalised, as the runtime promises — the eval's dot products
        // assume it.
        for (final vector in vectors) {
          var sum = 0.0;
          for (final x in vector) {
            sum += x * x;
          }
          expect(sum, closeTo(1, 1e-3));
        }

        // For `tool/embedding_reference.py` to compare against.
        final reference = {
          for (final (i, sentence) in referenceSentences.indexed)
            sentence: fixture[referenceTexts[i]]!.toList(),
        };
        Directory('build').createSync(recursive: true);
        File(
          'build/embedding_reference_llama.json',
        ).writeAsStringSync(jsonEncode(reference));
      } finally {
        await host.dispose();
      }

      fixture.save(evalEmbeddingModel.id);
      print('wrote ${vectorFixtureFile(evalEmbeddingModel.id).path}');
    },
    skip: enabled ? false : 'set MINUTE_LLAMA_DYLIB and MINUTE_EMBED_GGUF',
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
