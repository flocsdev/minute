/// The search model, used: loaded through the scheduler, run on its queue.
///
/// Both of search by meaning's callers come through here — the queue that
/// embeds the archive and the question Ask embeds — so the residency rules
/// live in one place: reserve before load, run inside `withLlm` so nothing
/// overlaps a recogniser decode or a generation, and let go after an idle
/// spell rather than holding a few hundred megabytes for the session.
library;

import 'dart:typed_data';

import '../../core/inference/inference_scheduler.dart';
import '../../core/llm/local/embedding_runtime.dart';
import '../../core/logging.dart';
import '../../core/models/model_catalog.dart';
import '../../core/result.dart';
import 'semantic_search.dart';
import 'vector_math.dart';

/// Turns passages into stored vectors. What the queue needs.
abstract interface class DocumentEmbedder {
  String get modelId;
  EmbeddingFormat get format;

  /// [texts] already carry the document prompt. Returns stored vectors —
  /// truncated and re-normalised — in order.
  Future<Result<List<Float32List>>> embedDocuments(List<String> texts);
}

class EmbeddingService implements QueryEmbedder, DocumentEmbedder {
  EmbeddingService({
    required this.spec,
    required this.modelPath,
    required this.runtime,
    required this.scheduler,
    this.idleRelease = const Duration(minutes: 5),
  }) : assert(spec.embeddingFormat != null, '${spec.id} is not an embedder');

  final ModelSpec spec;
  final String modelPath;
  final EmbeddingRuntime runtime;
  final InferenceScheduler scheduler;

  /// How long the model stays loaded after its last use. A few questions in a
  /// row, or one drain, should pay for one load.
  final Duration idleRelease;

  /// The vector space, not just the catalog id: see
  /// [EmbeddingFormat.revision].
  @override
  String get modelId => spec.embeddingSpace!;

  @override
  EmbeddingFormat get format => spec.embeddingFormat!;

  @override
  String get key => spec.embeddingKey!;

  EmbedderConfig get _config => EmbedderConfig(
    modelId: spec.id,
    modelPath: modelPath,
    displayName: spec.displayName,
    contextTokens: format.contextTokens,
  );

  @override
  Future<Result<Float32List>> embedQuery(String question) async {
    final result = await _embed([format.query(question)]);
    return switch (result) {
      Ok(:final value) => Ok(value.single),
      Err(:final failure) => Err(failure),
    };
  }

  @override
  Future<Result<List<Float32List>>> embedDocuments(List<String> texts) =>
      _embed(texts);

  Future<Result<List<Float32List>>> _embed(List<String> texts) async {
    if (texts.isEmpty) return const Ok([]);
    try {
      return await scheduler.withLlm(() async {
        switch (await _host()) {
          case Err(:final failure):
            return Err(failure);
          case Ok(value: final host):
            final vectors = await host.embedAll(texts);
            return Ok([
              for (final v in vectors) toStoredVector(v, format.storedDim),
            ]);
        }
      });
    } on Object catch (error, stack) {
      logError('embed', 'embedding ${texts.length} texts failed', error, stack);
      return Err(
        AppFailure(
          FailureKind.engineFailed,
          'The search model failed.',
          cause: error,
        ),
      );
    } finally {
      scheduler.releaseWhenIdle(ModelSlot.embedding, idleRelease);
    }
  }

  /// The loaded model, reserving memory first when it is not loaded yet.
  Future<Result<EmbedderHost>> _host() => scheduler.loadInto(
    ModelSlot.embedding,
    _config.memoryEstimate(spec.primary.expectedBytes),
    () => runtime.load(_config),
    loaded: runtime.isLoaded && runtime.loadedModelId == spec.id,
  );
}
