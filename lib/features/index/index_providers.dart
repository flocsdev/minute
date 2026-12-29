/// The index's object graph.
///
/// Split out of `bootstrap.dart` for the reason `agent_providers.dart` gives:
/// the composition root is already long, and a DI file that mixes five
/// features stops being the one place to look. `bootstrap.dart` re-exports
/// this, so consumers still have one import.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/llm/local/local_llm_runtime.dart';
import '../capture/capture_controller.dart';
import '../capture/transcript_follow_up.dart';
import '../import/import_providers.dart';
import '../library/recording.dart';
import 'index_repository.dart';
import 'index_service.dart';

final indexRepositoryProvider = Provider<IndexRepository>(
  (ref) => IndexRepository(ref.watch(appDatabaseProvider)),
);

/// Null when there is no model to read recordings with: none here, and none set
/// up online.
///
/// Uses the **summary** model, not a role of its own.
///
/// Writing a paragraph about a person from what was said about them is the same
/// job as writing a paragraph about a meeting, and asking the user to configure
/// it twice would be asking them to hold a distinction the app does not make.
final indexServiceProvider = FutureProvider<IndexService?>((ref) async {
  final selection = await ref.watch(selectedModel(ModelRole.summary));
  final spec = selection.spec;
  final path = await ref.watch(modelPathProvider(ModelRole.summary).future);
  final isHere = spec != null && path != null;
  // As for `summaryServiceProvider`.
  if (!isHere &&
      !await ref.watch(
        settledOnlineSetupProvider.selectAsync((setup) => setup.isComplete),
      )) {
    return null;
  }

  final scheduler = await ref.watch(inferenceReadyProvider.future);
  final service = IndexService(
    index: ref.watch(indexRepositoryProvider),
    library: ref.watch(recordingRepositoryProvider),
    runtime: ref.watch(localLlmRuntimeProvider),
    scheduler: scheduler,
    modelConfig: isHere
        ? LlmModelConfig.forSpec(
            spec,
            modelPath: path,
            tier: scheduler.tier,
          )
        : null,
    findOnlineWriter: ref.watch(findOnlineWriterProvider),
    userRequested: selection.isUserPinned,
    mayRead: () =>
        ref.read(summaryReadinessProvider) == LlmReadiness.ready &&
        mayWorkUnasked(ref),
    mayCatchUp: () => mayCatchUpNow(ref),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Live progress, so the Building state is bound to the job rather than polled.
final indexStateProvider = StreamProvider<IndexState>((ref) async* {
  final service = await ref.watch(indexServiceProvider.future);
  if (service == null) return;
  yield* service.states;
});

/// What the index stands behind when the model is wanted by several.
enum IndexWait { recording, transcription, importing, summary, reading }

/// What has the phone right now that the index gives way to, or null.
///
/// Never [IndexWait.reading], which is not something the index waits for. One
/// entry does ([entryProseProvider]).
final indexWaitProvider = Provider<IndexWait?>((ref) {
  final capturing = ref.watch(
    captureControllerProvider.select(
      (state) => state is! RecordIdle && state is! RecordFailed,
    ),
  );
  if (capturing) return IndexWait.recording;

  // Watched for its events only: every replay that starts or ends is one.
  ref.watch(transcriptionProgressProvider);
  if (ref.watch(deferredTranscriberProvider).value?.isBusy ?? false) {
    return IndexWait.transcription;
  }
  if (ref.watch(importingProvider)) return IndexWait.importing;
  final summarizing = ref.watch(
    summaryControllerProvider.select(
      (jobs) => jobs.values.any((job) => job.isActive),
    ),
  );
  return summarizing ? IndexWait.summary : null;
});

/// The lists the index is shown as.
///
/// Organisations are rare enough in a personal archive that they read fine
/// among the topics, and three names fit a phone where four do not.
enum IndexSection {
  people('People', {WikiKind.person}),
  projects('Projects', {WikiKind.project}),
  topics('Topics', {WikiKind.topic, WikiKind.org});

  const IndexSection(this.label, this.kinds);

  final String label;
  final Set<WikiKind> kinds;
}

final indexEntriesProvider =
    StreamProvider.family<List<WikiEntry>, IndexSection>(
      (ref, section) =>
          ref.watch(indexRepositoryProvider).watchEntries(section.kinds),
    );

/// The people one recording names, by name, with what else they are called.
final peopleInProvider = StreamProvider.autoDispose
    .family<List<EntryWithAliases>, int>(
      (ref, recordingId) =>
          ref.watch(indexRepositoryProvider).watchPeopleIn(recordingId),
    );

final indexHasEntriesProvider = StreamProvider<bool>(
  (ref) => ref.watch(indexRepositoryProvider).watchHasEntries(),
);

/// Whether the Archive leads to the index: there is something in it, or there
/// is about to be.
final indexReachableProvider = Provider<bool>((ref) {
  final building = ref.watch(
    indexStateProvider.select((state) => state.value?.isRunning ?? false),
  );
  return building || (ref.watch(indexHasEntriesProvider).value ?? false);
});

/// How many questions are waiting. Drives the banner on the index list.
final pendingSuggestionCountProvider = StreamProvider<int>(
  (ref) => ref.watch(indexRepositoryProvider).watchPendingSuggestionCount(),
);

final pendingSuggestionsProvider = FutureProvider<List<MergeSuggestion>>((ref) {
  // Rebuilds when the count changes, which is what makes answering one
  // question refresh the list without a manual invalidate.
  ref.watch(pendingSuggestionCountProvider);
  return ref.watch(indexRepositoryProvider).pendingSuggestions();
});

/// One entry, kept current: an accepted merge, a rewrite or a deleted
/// recording changes the screen it is open on.
final indexEntryDetailProvider = StreamProvider.autoDispose
    .family<IndexEntryDetail?, int>(
      (ref, entryId) =>
          ref.watch(indexRepositoryProvider).watchDetail(entryId),
    );
