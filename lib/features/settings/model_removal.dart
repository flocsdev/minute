/// Deleting a model, and letting go of it first when it is the one in memory.
///
/// Deleting the files alone frees no memory. On the S23 a deleted Gemma 4 E2B
/// kept 2 GB of graphics memory until something else evicted it
/// (`docs/eng/16-litert-lm-plan.md` §5.4).
library;

import '../../core/inference/inference_scheduler.dart';
import '../../core/llm/local/embedding_runtime.dart';
import '../../core/llm/local/local_llm_runtime.dart';
import '../../core/models/model_catalog.dart';
import '../../core/models/model_registry.dart';
import '../capture/asr/asr_engine.dart';

/// Unloads [spec] if it is the model its runtime holds, then deletes its files.
///
/// A model that is not loaded is deleted at once and nothing is unloaded.
///
/// For the language model and the search model, the unload *and* the delete run
/// as one job on the scheduler's LLM queue. The unload therefore waits for the
/// work in progress, and the next queued job — a summary's next part — cannot
/// load the model again while its file is still there.
///
/// The recogniser has no such queue. It is unloaded only while nothing claims
/// it: a recording or a replay keeps the model it already has in memory, and
/// the slot is freed later the way it always was.
///
/// The voice detector and the speaker model are loaded with the recogniser,
/// which reports only its own id, so deleting one of those unloads nothing.
Future<void> removeModel(
  ModelSpec spec, {
  required ModelRegistry registry,
  required InferenceScheduler scheduler,
  required LocalLlmRuntime languageModel,
  required EmbeddingRuntime searchModel,
  required AsrEngine recogniser,
}) async {
  Future<void> removeQueued(
    ModelSlot slot,
    String? Function() loadedModelId,
  ) async {
    if (loadedModelId() != spec.id) return registry.remove(spec);
    await scheduler.withLlm(() async {
      // Asked again: the job this waited for may have loaded another model.
      if (loadedModelId() == spec.id) await scheduler.unload(slot);
      await registry.remove(spec);
    });
  }

  switch (spec.kind) {
    case ModelKind.llm:
      await removeQueued(ModelSlot.llm, () => languageModel.loadedModelId);
    case ModelKind.embedding:
      await removeQueued(ModelSlot.embedding, () => searchModel.loadedModelId);
    case ModelKind.asr:
      // The key is the model id, then `@` and a language when one is forced
      // (`AsrModelPaths.loadKey`).
      if (!scheduler.recognising &&
          recogniser.loadedKey?.split('@').first == spec.id) {
        await scheduler.unload(ModelSlot.asr);
      }
      await registry.remove(spec);
    case ModelKind.asrStreaming ||
        ModelKind.vad ||
        ModelKind.speakerEmbedding ||
        ModelKind.speakerSegmentation:
      await registry.remove(spec);
  }
}
