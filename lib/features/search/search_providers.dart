/// Search by meaning's object graph.
///
/// Split out of `bootstrap.dart` for the reason `agent_providers.dart` gives,
/// and re-exported from it, so consumers still have one import.
library;

import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/inference/inference_scheduler.dart';
import '../../core/llm/local/embedding_runtime.dart';
import '../../core/models/model_downloader.dart';
import '../../core/power_probe.dart';
import '../capture/transcript_follow_up.dart';
import 'embedding_queue.dart';
import 'embedding_repository.dart';
import 'embedding_service.dart';
import 'semantic_search.dart';
import 'vector_index.dart';

export 'embedding_repository.dart' show EmbeddingCoverage;

final embeddingRepositoryProvider = Provider<EmbeddingRepository>(
  (ref) => EmbeddingRepository(ref.watch(appDatabaseProvider)),
);

/// The search model's engine. One for the life of the app; the scheduler
/// decides when it is loaded.
final embeddingRuntimeProvider = Provider<EmbeddingRuntime>((ref) {
  final runtime = EmbeddingRuntime();
  final scheduler = ref.watch(inferenceSchedulerProvider);
  scheduler.registerUnloader(ModelSlot.embedding, () async {
    await runtime.unload();
    scheduler.markFreed(ModelSlot.embedding);
  });
  ref.onDispose(runtime.unload);
  return runtime;
});

final powerProbeProvider = Provider<PowerProbe>(
  (ref) => const PlatformPowerProbe(),
);

/// The search model, loaded on demand — or null when none is on the phone.
///
/// Null is an ordinary state: Ask then searches by keyword alone, exactly as it
/// did before this existed.
final embeddingServiceProvider = FutureProvider<EmbeddingService?>((ref) async {
  final selection = await ref.watch(selectedModel(ModelRole.search));
  final spec = selection.spec;
  if (spec == null || spec.embeddingFormat == null) return null;
  final file = await ModelDownloader.fileFor(spec, spec.primary);
  if (!file.existsSync()) return null;

  return EmbeddingService(
    spec: spec,
    modelPath: file.path,
    runtime: ref.watch(embeddingRuntimeProvider),
    scheduler: await ref.watch(inferenceReadyProvider.future),
  );
});

/// The archive's vectors, in their worker isolate. Built on first search.
final passageIndexProvider = Provider<IsolatePassageIndex>((ref) {
  final index = IsolatePassageIndex(ref.watch(embeddingRepositoryProvider));
  ref.onDispose(index.dispose);
  return index;
});

/// What `ArchiveAnswerer` searches by meaning with, or null without a model.
final semanticRetrieverProvider = FutureProvider<SemanticRetriever?>((
  ref,
) async {
  final service = await ref.watch(embeddingServiceProvider.future);
  if (service == null) return null;
  return ArchiveSemanticRetriever(
    embedder: service,
    index: ref.watch(passageIndexProvider),
    archive: ref.watch(archiveRepositoryProvider),
  );
});

/// The recordings still owed passages, and the loop that embeds them.
///
/// Null without a model — nothing is owed to a search that cannot run.
final embeddingQueueProvider = FutureProvider<EmbeddingQueue?>((ref) async {
  final service = await ref.watch(embeddingServiceProvider.future);
  if (service == null) return null;
  final scheduler = await ref.watch(inferenceReadyProvider.future);

  return EmbeddingQueue(
    repository: ref.watch(embeddingRepositoryProvider),
    embedder: service,
    onPreemptRequested: scheduler.onPreemptRequested,
    canRun: () => mayWorkUnasked(ref),
    backfillAllowed: () => backfillAllowed(
      policy:
          ref.read(preferencesProvider).value?.searchBackfill ??
          SearchBackfill.anytime,
      power: ref.read(powerProbeProvider),
      inForeground: _inForeground,
    ),
  );
});

bool get _inForeground =>
    WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

/// Whether the backfill may take another older recording right now.
///
/// Only while the app is open — older recordings are nobody's emergency, and
/// a foreground service for them would be the app working behind the user's
/// back. Then the user's setting: *Any time* pauses below 20% unless charging;
/// *Only while charging* waits for the charger. A phone that will not report
/// its battery is treated as on battery at an unknown level: *Any time* runs,
/// *Only while charging* waits.
Future<bool> backfillAllowed({
  required SearchBackfill policy,
  required PowerProbe power,
  required bool inForeground,
}) async {
  if (!inForeground) return false;
  final reading = await power.read();
  return switch (policy) {
    SearchBackfill.charging => reading?.charging ?? false,
    SearchBackfill.anytime =>
      reading == null || reading.charging || reading.level >= backfillFloor,
  };
}

/// Below this, on battery, *Any time* pauses.
const int backfillFloor = 20;

/// How much of the archive is searchable by meaning. Drives the coverage line.
final embeddingCoverageProvider = StreamProvider<EmbeddingCoverage>(
  (ref) => ref.watch(embeddingRepositoryProvider).watchCoverage(),
);

/// What deleting the search model does to its index, behind one seam.
///
/// The delete confirm needs the index's size before it opens and has to stop
/// the queue and the engine before the file goes; a provider so the settings
/// tests can answer without a database or a model.
class SearchIndexActions {
  SearchIndexActions(this._ref);

  final Ref _ref;

  Future<int> indexBytes() =>
      _ref.read(embeddingRepositoryProvider).indexBytes();

  /// Stops everything reading the model file, then deletes the index if asked.
  ///
  /// Kept by default: the vectors are small, and a re-download of the same
  /// model searches immediately. A *different* model cannot use them — its
  /// first drain drops them (`EmbeddingRepository.purgeOtherSpaces`).
  Future<void> releaseModel({required bool deleteIndex}) async {
    (await _ref.read(embeddingQueueProvider.future))?.cancel();
    final scheduler = _ref.read(inferenceSchedulerProvider);
    await scheduler.withLlm(() => scheduler.unload(ModelSlot.embedding));
    if (deleteIndex) await _ref.read(embeddingRepositoryProvider).deleteIndex();
  }
}

final searchIndexActionsProvider = Provider<SearchIndexActions>(
  SearchIndexActions.new,
);
