/// Dependency wiring.
///
/// Every provider here is hand-written. `riverpod_generator` cannot co-resolve
/// with `drift_dev` — their `analyzer` constraints are disjoint — so the
/// generator is deliberately absent and Riverpod 3's manual API is used
/// directly (decision T2, `docs/eng/01-toolchain.md` §2).
///
/// Anything owning a resource registers `ref.onDispose`. Constructor injection
/// below this layer; no service locators, nothing reached into.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/db/connection.dart';
import '../core/db/database.dart';
import '../core/inference/inference_scheduler.dart';
import '../core/llm/local/litert_engine_host.dart';
import '../core/llm/local/local_llm_runtime.dart';
import '../core/logging.dart';
import '../core/memory_probe.dart';
import '../core/process_memory.dart';
import '../core/models/backup_exclusion.dart';
import '../core/models/model_catalog.dart';
import '../core/models/model_downloader.dart';
import '../core/models/model_registry.dart';
import '../core/models/model_selection.dart';
import '../core/models/model_transfers.dart';
import '../core/models/spoken_language.dart';
import '../core/models/transfer_engine.dart';
import '../core/result.dart';
import '../core/settings/preferences.dart';
import '../core/settings/preferences_store.dart';
import '../features/capture/asr/asr_engine.dart';
import '../features/capture/asr/deferred_transcriber.dart';
import '../features/capture/asr/ort_session_profile.dart';
import '../features/capture/asr/replay_memory_guard.dart';
import '../features/capture/asr/sherpa_asr_isolate.dart';
import '../features/capture/audio/audio_source.dart';
import '../features/capture/background/foreground_service_host.dart';
import '../features/capture/background/recording_keep_alive.dart';
import '../features/capture/transcript_follow_up.dart';
import '../features/agent/agent_providers.dart';
import '../features/cleanup/cleanup_service.dart';
import '../features/cleanup/online_summaries.dart';
import '../features/cleanup/rule_cleanup.dart';
import '../features/cleanup/summary_queue.dart';
import '../features/cleanup/summary_service.dart';
import '../features/cleanup/summary_shape.dart';
import '../features/library/audio_home.dart';
import '../features/library/recording.dart';
import '../features/library/recording_repository.dart';
import '../features/speakers/diarization_service.dart';
import '../features/speakers/speaker_attributor.dart';
import '../features/speakers/speaker_resolver.dart';
import '../features/speakers/voice_learning_service.dart';

// The agent's object graph lives in its own file — see the note there on why
// this composition root stopped growing at that point — re-exported so
// consumers still have one import.
export '../features/agent/agent_providers.dart';
export '../features/cleanup/online_summaries.dart';
export '../features/index/index_providers.dart';
export '../features/export/export_providers.dart';
export '../features/library/archive_providers.dart';
export '../features/search/search_providers.dart';
export '../features/todo/to_do_providers.dart';

// Every consumer of a provider here needs the role to ask for and the choice to
// write, so they travel with the graph rather than as a second import.
export '../core/models/model_selection.dart' show ModelRole, ModelSelection;
export '../core/settings/preferences.dart';
export '../core/settings/preferences_store.dart' show PreferencesStoreX;

// ── Data ────────────────────────────────────────────────────────────────────

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase(openConnection());
  ref.onDispose(db.close);
  return db;
});

final recordingRepositoryProvider = Provider<RecordingRepository>(
  (ref) => DriftRecordingRepository(ref.watch(appDatabaseProvider)),
);

final preferencesStoreProvider = Provider<PreferencesStore>(
  (ref) => DriftPreferencesStore(ref.watch(appDatabaseProvider)),
);

/// Every preference, re-emitted on any write.
///
/// A `StreamProvider` and not a value: nothing may block a launch on reading a
/// row, and every consumer already has a designed loading state. While it is
/// loading, `.value` is null and each reader falls back to Automatic — which is
/// the same answer an empty table gives, so a slow read looks like a fresh
/// install rather than like a wrong choice.
final preferencesProvider = StreamProvider<Preferences>(
  (ref) => ref.watch(preferencesStoreProvider).watch(),
);

/// The archive list. Never loads segment text.
/// The shape of one conversation, for the strip in its archive row.
///
/// A family, and autoDispose, because only the rows a `ListView.builder` has
/// actually built ever ask: scrolling past 5,000 entries costs eight of these
/// at a time, not five thousand.
///
/// Watched, not read once. A one-shot read keyed on the id kept the empty track
/// of a recording whose transcript landed later, and one keyed on the segment
/// count as well kept the colours of before: lines get their speaker after
/// they exist, when a new voice is confirmed, two are merged or Re-detect runs,
/// and none of those changes the count.
final utteranceBoundsProvider = StreamProvider.autoDispose
    .family<List<UtteranceBounds>, int>(
      (ref, recordingId) =>
          ref.watch(recordingRepositoryProvider).watchBounds(recordingId),
    );

final recordingsProvider = StreamProvider<List<RecordingSummary>>(
  (ref) => ref.watch(recordingRepositoryProvider).watchAll(),
);

/// One recording, kept current.
///
/// The detail screen used to show the `Recording` it was pushed with and never
/// read the row again, so a recording opened while `cleaning` said CLEANING UP
/// after cleanup had finished, and a rename left the old title on screen
/// (`docs/design/02-minute-detail-status.md` §1.1). Derived from the archive
/// stream, which is already open behind every route that pushes the screen,
/// rather than a second query per recording.
///
/// Null until the stream answers, and once the recording is deleted.
final recordingProvider = Provider.family<Recording?, int>((ref, id) {
  final all = ref.watch(recordingsProvider).value;
  if (all == null) return null;
  for (final summary in all) {
    if (summary.recording.id == id) return summary.recording;
  }
  return null;
});

final segmentsProvider = StreamProvider.family<List<TranscriptSegment>, int>(
  (ref, recordingId) =>
      ref.watch(recordingRepositoryProvider).watchSegments(recordingId),
);

/// The words a person asked to have changed in every new transcript.
final correctionsProvider = StreamProvider<List<Correction>>(
  (ref) => ref.watch(recordingRepositoryProvider).watchCorrections(),
);

final notesProvider = StreamProvider.family<List<Note>, int>(
  (ref, recordingId) =>
      ref.watch(recordingRepositoryProvider).watchNotes(recordingId),
);

// ── Inference ───────────────────────────────────────────────────────────────

final memoryProbeProvider = Provider<MemoryProbe>(
  (ref) => const PlatformMemoryProbe(),
);

/// Device memory, read once at startup.
///
/// A `FutureProvider` rather than a value: the platform channel is not
/// available until the engine is up, and every consumer of it — the settings
/// screen's *"this device has 6 GB"*, the model gating — has a designed
/// loading state anyway.
final memoryReadingProvider = FutureProvider<MemoryReading>(
  (ref) => ref.watch(memoryProbeProvider).read(),
);

/// Arbitrates ASR and LLM residency. One for the life of the app.
final inferenceSchedulerProvider = Provider<InferenceScheduler>((ref) {
  final scheduler = InferenceScheduler(
    memoryProbe: ref.watch(memoryProbeProvider),
  );
  ref.onDispose(scheduler.dispose);
  return scheduler;
});

/// Brings the scheduler up and points it at the recognizer's decode signal.
///
/// Separate from [inferenceSchedulerProvider] because construction is
/// synchronous and the memory probe is not; screens await this, the pipeline
/// reads the scheduler.
final inferenceReadyProvider = FutureProvider<InferenceScheduler>((ref) async {
  final scheduler = ref.watch(inferenceSchedulerProvider);
  final engine = ref.watch(asrEngineProvider);
  if (!scheduler.isReady) {
    await scheduler.start(asrDecoding: engine.decoding);
    // `unload`, not `dispose`: a disposed engine has closed the streams every
    // capture session listens to, and the next recording would have no
    // transcript. This was `dispose` while the slot never read as resident,
    // so it never ran.
    scheduler
      ..registerUnloader(ModelSlot.asr, engine.unload)
      ..trackRecogniser(
        () => engine.loadedKey == null
            ? null
            : ModelMemoryEstimate.resident(engine.loadedResidentBytes ?? 0),
      );
  }
  return scheduler;
});

final localLlmRuntimeProvider = Provider<LocalLlmRuntime>((ref) {
  final loader = LiteRtLoader(
    // The engine's package collects the downloader's stored updates as it
    // starts, and one it collected first would never reach [ModelTransfers].
    beforeInitialize: () => ref.read(modelTransfersProvider).start(),
  );
  final runtime = LocalLlmRuntime(
    loader: (config) async {
      final host = await loader.load(config);
      if (catalogSpecFor(config.modelId) case final spec?) {
        await const BackupExclusion().excludeEngineCachesOf(spec);
      }
      return host;
    },
  );
  final scheduler = ref.watch(inferenceSchedulerProvider);
  scheduler.registerUnloader(ModelSlot.llm, () async {
    await runtime.unload();
    scheduler.markFreed(ModelSlot.llm);
  });
  ref.onDispose(runtime.unload);
  return runtime;
});

/// The best model this device *could* run, downloaded or not.
///
/// What the settings screen suggests fetching. Says nothing about whether the
/// file exists — see [activeLlmSpecProvider] for that.
final preferredLlmSpecProvider = Provider<ModelSpec?>((ref) {
  final reading = ref.watch(memoryReadingProvider).value;
  if (reading == null || reading.tier == ResidencyTier.none) return null;
  return defaultLlmFor(reading.totalBytes);
});

/// The phone's own language, as a code, or null when it reports none.
///
/// Read once: a phone whose language is changed while Minute is running is
/// heard at the next launch. It stays on the phone.
final deviceLanguageProvider = Provider<String?>((ref) {
  final code = PlatformDispatcher.instance.locale.languageCode;
  // BCP 47 for "undetermined", which is what an empty locale list reads as.
  return code == 'und' ? null : code;
});

/// The language to choose a speech model for. See [expectedLanguage].
final expectedLanguageProvider = Provider<String?>(
  (ref) => expectedLanguage(
    preference: ref.watch(
      preferencesProvider.select((p) => p.value?.spokenLanguage),
    ),
    deviceLanguage: ref.watch(deviceLanguageProvider),
  ),
);

/// What fills [role], and how that was decided.
///
/// The one place a user's choice and the device's capability meet. Everything
/// interesting about the decision lives in `selectModel`, which is a pure
/// function; this provider only assembles its inputs.
///
/// A `family`, so a device with two models on it can clean with the small one
/// and answer questions with the large one. Every role resolves to Automatic
/// until somebody picks otherwise, which is what makes this refactor invisible
/// on an existing install.
final modelSelectionProvider = FutureProvider.family<ModelSelection, ModelRole>(
  (ref, role) async {
    // Re-asked whenever a model arrives or is deleted. Without this the answer
    // was the one from launch, for the life of the process.
    ref.watch(modelInventoryProvider);
    final reading = await ref.watch(memoryReadingProvider.future);
    // The 4 GB tier has no local LLM at all, and that is a statement about
    // the device rather than about any one model. Speech is unaffected.
    if (role.kind == ModelKind.llm &&
        reading.tier == ResidencyTier.none &&
        ref.watch(preferencesProvider).value?.choiceFor(role.preferenceKey)
            is! PinnedChoice) {
      return ModelSelection.none(role);
    }

    final statuses = await ref
        .watch(modelRegistryProvider)
        .statuses(deviceRamBytes: reading.totalBytes);

    final prefs = ref.watch(preferencesProvider).value;
    return selectModel(
      role: role,
      choice: prefs?.choiceFor(role.preferenceKey) ?? const AutomaticChoice(),
      statuses: statuses,
      totalRamBytes: reading.totalBytes,
      languageCode: ref.watch(expectedLanguageProvider),
    );
  },
);

/// [modelSelectionProvider], for something built on the answer.
///
/// Notifies only when the answer changes. Selection is re-run on every download
/// and delete, and a cleanup service — or the one a live recording is holding —
/// must not be disposed and rebuilt because some other model's file arrived.
ProviderListenable<Future<ModelSelection>> selectedModel(ModelRole role) =>
    modelSelectionProvider(role).selectAsync((selection) => selection);

/// Keeps every selection answered while something listens to this, which
/// `AppHome` does for as long as the app runs.
///
/// [selectedModel] is only as fresh as its source, and a source nobody listens
/// to is not re-run until somebody reads it. Then the answer comes too late for
/// that first reader: a speaker model fetched by the first run was on the phone
/// and the recording made right after it had no speakers. Only the second one
/// did.
final currentSelectionsProvider = Provider<void>((ref) {
  for (final role in ModelRole.values) {
    ref.listen(
      modelSelectionProvider(role),
      (_, _) {},
      // Whoever builds on the selection gets the error, and says it.
      onError: (_, _) {},
    );
  }
});

/// A tick per change to the models on disk. See [ModelRegistry.changes].
final modelInventoryProvider = NotifierProvider<ModelInventory, int>(
  ModelInventory.new,
);

/// Counts changes to the models on disk, for providers to watch.
///
/// A notifier holding a plain subscription, not a `StreamProvider` over the
/// registry. A `StreamProvider` nobody is listening to does not listen to its
/// stream either, and nobody is listening in the ordinary case — Record reads
/// what it needs at the tap — so a model deleted between two recordings went
/// unheard and the second one fetched it again. Measured, in
/// `test/app/required_models_test.dart`.
class ModelInventory extends Notifier<int> {
  @override
  int build() {
    final subscription = ref
        .watch(modelRegistryProvider)
        .changes
        .listen((_) => state++);
    ref.onDispose(subscription.cancel);
    return 0;
  }
}

/// Where [role]'s model file lives, or null when nothing fills the role.
final modelPathProvider = FutureProvider.family<String?, ModelRole>((
  ref,
  role,
) async {
  final spec = (await ref.watch(selectedModel(role))).spec;
  if (spec == null) return null;
  final file = await ModelDownloader.fileFor(spec, spec.primary);
  return file.path;
});

/// The model cleanup will actually load.
///
/// The best model that is **on disk** and runnable here — not the best this
/// device could theoretically run. Those are different questions, and answering
/// the second one when the first was asked is why a downloaded small model once
/// did nothing on an 8 GB phone: the loader looked for a larger one that was
/// never fetched, and `modelMissing` is a silent no-op on the cleanup path by
/// design.
///
/// Kept as its own name because three tests override it by value and because
/// "the cleanup model" reads better at the call site than a family lookup.
final activeLlmSpecProvider = FutureProvider<ModelSpec?>(
  (ref) async =>
      (await ref.watch(selectedModel(ModelRole.cleanup))).spec,
);

/// Why summaries are or are not on offer.
///
/// Four answers, not two. Collapsing them into a bool is what made a device
/// that was *still being probed* claim it did not have enough memory.
enum LlmReadiness {
  /// The device has not answered yet. Say nothing rather than something wrong.
  checking,

  /// A model is on disk and this device can run it.
  ready,

  /// This device can run one; nobody has downloaded it.
  notDownloaded,

  /// Not enough memory, whatever is downloaded.
  unsupportedDevice,

  /// A model is downloaded and this build's engine cannot parse it.
  ///
  /// The fifth case, and it exists for the same reason the other four do: it
  /// is the only one the user fixes by updating the app rather than by
  /// downloading something, freeing memory, or waiting.
  unsupportedModel,
}

final llmReadinessProvider = Provider<LlmReadiness>(
  (ref) => _readinessFor(ModelRole.summary, ref),
);

/// The same for the model that answers questions, which can be another one.
final askReadinessProvider = Provider<LlmReadiness>(
  (ref) => _readinessFor(ModelRole.agent, ref),
);

LlmReadiness _readinessFor(ModelRole role, Ref ref) {
  final reading = ref.watch(memoryReadingProvider).value;
  if (reading == null) return LlmReadiness.checking;

  final active = ref.watch(modelSelectionProvider(role));
  if (active.isLoading) return LlmReadiness.checking;

  // The tier check reads *after* the selection, not before it. A user who
  // deliberately pinned a model on a 4 GB phone has asked to find out whether
  // it runs, and telling them the device is unsupported while holding their
  // choice would be answering a question nobody asked. What actually refuses
  // is `InferenceScheduler.reserve`, from a live probe.
  if (active.value?.isUserPinned ?? false) return LlmReadiness.ready;

  if (reading.tier == ResidencyTier.none) {
    return LlmReadiness.unsupportedDevice;
  }
  return active.value?.spec == null
      ? LlmReadiness.notDownloaded
      : LlmReadiness.ready;
}

/// Where the cleanup model lives.
final llmModelPathProvider = FutureProvider<String?>(
  (ref) => ref.watch(modelPathProvider(ModelRole.cleanup).future),
);

// ── Capture ─────────────────────────────────────────────────────────────────

final audioSourceProvider = Provider<AudioSource>((ref) {
  final source = RecordAudioSource();
  ref.onDispose(source.dispose);
  return source;
});

/// The ASR isolate.
///
/// One instance for the life of the app. Model load costs seconds and must not
/// repeat per recording, which is why this is a plain `Provider` rather than
/// anything auto-disposing.
final asrEngineProvider = Provider<AsrEngine>((ref) {
  final engine = SherpaAsrIsolate();
  ref.onDispose(engine.dispose);
  return engine;
});

/// The onnxruntime memory settings a recogniser loads with.
///
/// The catalog's choice for that model ([ModelSpec.ortProfile]), or
/// [shippingOrtProfile] where it makes none. `--dart-define=MINUTE_ORT_PROFILE`
/// overrides both for every model, which is how the profiles are measured
/// against each other on a phone (`docs/eng/12-native-asr-runtime-plan.md`
/// §2, step 2).
OrtSessionProfile ortProfileFor(ModelSpec spec) {
  const forced = String.fromEnvironment('MINUTE_ORT_PROFILE');
  if (forced.isNotEmpty) return OrtSessionProfile.fromName(forced);
  return spec.ortProfile ?? shippingOrtProfile;
}

/// The profile for a recogniser whose catalog entry names none. Decision M16:
/// stock until a model is measured to gain from anything else.
const OrtSessionProfile shippingOrtProfile = OrtSessionProfile.stock;

/// The settings file for a profile, written once, or null for sherpa's
/// defaults.
///
/// Debug builds add sherpa's `DEBUG=1`, so logcat shows the keys it read —
/// the one proof on a device that the file was honoured. A failure to write
/// it costs the setting, never the recording: the recogniser loads with
/// defaults.
final ortConfigPathProvider = FutureProvider.family<String?, OrtSessionProfile>((
  ref,
  profile,
) async {
  try {
    final support = await getApplicationSupportDirectory();
    final path = await writeOrtConfig(
      Directory(p.join(support.path, 'asr')),
      profile,
      debug: kDebugMode,
    );
    logInfo('asr', 'onnxruntime profile ${profile.name} (${path ?? 'no file'})');
    return path;
  } on Object catch (error) {
    logWarning(
      'asr',
      'could not write the onnxruntime settings',
      NoUserText(error),
    );
    return null;
  }
});

/// Every file the selected recogniser needs, assembled from the asset roles.
///
/// A provider rather than a block inside `CaptureController.start`, because a
/// second caller needs exactly the same thing: re-transcribing a recording
/// whose deferred replay never finished. Two assemblies of this would be two
/// chances to disagree about which file fills which role — and the roles are
/// the whole reason a transducer and a Whisper can share one code path.
final asrModelPathsProvider = FutureProvider<AsrModelPaths?>((ref) async {
  // The existence checks below are only true until a model is deleted.
  ref.watch(modelInventoryProvider);
  final spec = await ref.watch(asrModelSpecProvider.future);
  final vadSpec = ref.watch(vadModelSpecProvider);
  // Only the language, not every preference: this is read at the tap by
  // three callers, and none of them should see a rebuild because an unrelated
  // row changed.
  final language = languagePinFor(
    spec,
    ref.watch(preferencesProvider.select((p) => p.value?.spokenLanguage)),
  );

  final assetPaths = <AsrAssetRole, String>{};
  for (final asset in spec.assets) {
    final role = asset.role;
    if (role == null) continue;
    final file = await ModelDownloader.fileFor(spec, asset);
    // Absent rather than throwing: a model that was deleted to free space is
    // an ordinary state, and the caller's job is to say so, not to crash.
    if (!file.existsSync()) return null;
    assetPaths[role] = file.path;
  }

  final vadFile = await ModelDownloader.fileFor(vadSpec, vadSpec.primary);
  if (!vadFile.existsSync()) return null;

  final speaker = await _speakerModelNow(ref);
  final segmentationPath = await _pathIfPresent(
    ref.watch(segmentationModelSpecProvider),
  );
  // Loaded beside the recogniser, so asked for with it.
  final splitterBytes = segmentationPath == null
      ? 0
      : speaker?.spec.turnSplitResidentBytes ?? 0;

  return AsrModelPaths(
    modelId: spec.id,
    architecture: spec.architecture ?? AsrArchitecture.senseVoice,
    assetPaths: assetPaths,
    useInverseTextNormalization: spec.useInverseTextNormalization,
    forcedLanguage: language.forcedLanguage,
    vadModelPath: vadFile.path,
    speakerModelPath: speaker?.path,
    segmentationModelPath: segmentationPath,
    turnSplitThreshold: speaker?.spec.turnSplitThreshold,
    comparesHalves: speaker?.spec.ignoresMixedPieces ?? false,
    providerConfigPath: await ref.watch(
      ortConfigPathProvider(ortProfileFor(spec)).future,
    ),
    residentEstimateBytes: spec.asrFootprintEstimateBytes + splitterBytes,
  );
});

/// The speaker model and its path as of now, for the ASR isolate.
///
/// Not [speakerModelPathProvider]: that one feeds the deferred transcriber,
/// and re-checking it on every model change would rebuild — and dispose — a
/// transcriber in the middle of a job. Here it is read at the tap, so a speaker
/// model deleted since launch is never handed to the recogniser.
Future<({ModelSpec spec, String path})?> _speakerModelNow(Ref ref) async {
  final selection = await ref.watch(
    modelSelectionProvider(ModelRole.speakerEmbedding).future,
  );
  final spec = selection.spec;
  if (spec == null) return null;
  final path = await _pathIfPresent(spec);
  return path == null ? null : (spec: spec, path: path);
}

/// Where [spec]'s file is, or null when it is not on the phone.
Future<String?> _pathIfPresent(ModelSpec spec) async {
  final file = await ModelDownloader.fileFor(spec, spec.primary);
  return file.existsSync() ? file.path : null;
}

/// Whether a deferred transcription is in flight for a recording.
///
/// Watches the progress stream so it re-evaluates as the job moves. After an
/// app restart nothing is running, which is exactly the case the detail screen
/// needs to distinguish: a recording stuck in `transcribing` with no job behind
/// it is one the user has to be able to restart.
final transcriptionRunningProvider = Provider.family<bool, int>((ref, id) {
  ref.watch(transcriptionProgressProvider);
  final transcriber = ref.watch(deferredTranscriberProvider).value;
  return transcriber?.isRunningFor(id) ?? false;
});

/// The model-free cleanup every new segment gets.
final ruleCleanupProvider = Provider<RuleCleanup>(
  (ref) => RuleCleanup(ref.watch(recordingRepositoryProvider)),
);

/// Transcribes recordings captured in deferred mode.
///
/// Null only when there is no cleanup service to hand it — never a reason not
/// to transcribe, so the null case is just "no cleanup afterwards".
final deferredTranscriberProvider = FutureProvider<DeferredTranscriber?>((
  ref,
) async {
  final llmCleanup =
      ref.watch(preferencesProvider).value?.llmCleanupAfterRecording ?? false;
  final transcriber = DeferredTranscriber(
    repository: ref.watch(recordingRepositoryProvider),
    engine: ref.watch(asrEngineProvider),
    // The model pass only when asked for; see
    // `PreferenceKey.llmCleanupAfterRecording`.
    cleanup: llmCleanup ? await ref.watch(cleanupServiceProvider.future) : null,
    ruleCleanup: ref.watch(ruleCleanupProvider),
    attributor: await ref.watch(speakerAttributorProvider.future),
    scheduler: ref.watch(inferenceSchedulerProvider),
    memoryGuard: ReplayMemoryGuard(
      probe: ref.watch(memoryProbeProvider),
      // `/proc/self` is Android's; iOS decides on the device reading, which
      // there is already per-process.
      process: Platform.isAndroid ? const ProcSelfMemoryReader() : null,
    ),
  );
  ref.onDispose(transcriber.dispose);
  return transcriber;
});

/// Live progress for a deferred transcription, so the library screen can show
/// the job rather than poll for it.
final transcriptionProgressProvider = StreamProvider<TranscriptionProgress>((
  ref,
) async* {
  final transcriber = await ref.watch(deferredTranscriberProvider.future);
  if (transcriber == null) return;
  yield* transcriber.progress;
});

final modelDownloaderProvider = Provider<ModelDownloader>(
  (ref) => ModelDownloader(),
);

/// The OS transfer service. Overridden with a fake in tests.
final transferEngineProvider = Provider<TransferEngine>(
  (ref) => BackgroundTransferEngine(),
);

/// The one owner of every model download, for settings and capture alike.
///
/// Started by `AppHome` at launch, not on first use: a transfer that finished
/// while the app was dead has to be found and verified whether or not anyone
/// opens Settings.
final modelTransfersProvider = Provider<ModelTransfers>((ref) {
  final transfers = ModelTransfers(
    engine: ref.watch(transferEngineProvider),
    registry: ref.watch(modelRegistryProvider),
  );
  ref.onDispose(transfers.dispose);
  return transfers;
});

/// Every model downloading, verifying, waiting or failed, keyed by model id.
///
/// Watch it with `select` on one id: it changes a few times a second while
/// bytes are arriving, and only the row for that model has to hear it.
final modelDownloadsProvider = StreamProvider<Map<String, ModelDownload>>(
  (ref) => ref.watch(modelTransfersProvider).watch(),
);

/// The one foreground service, shared by recording and post-processing.
final foregroundServiceHostProvider = Provider<ForegroundServiceHost>(
  (ref) => ForegroundServiceHost(
    const FlutterForegroundTaskControl(callback: keepAliveEntry),
  ),
);

/// Keeps the process recording when the app is not in front.
final keepAliveProvider = Provider<RecordingKeepAlive>(
  (ref) => PlatformKeepAlive(ref.watch(foregroundServiceHostProvider)),
);

/// Keeps the process running while a finished recording is processed.
final processingKeepAliveProvider = Provider<ProcessingKeepAlive>(
  (ref) => PlatformProcessingKeepAlive(ref.watch(foregroundServiceHostProvider)),
);

/// Everything that has to be on disk before a recording can start: the voice
/// activity detector and the recogniser that will transcribe it. Nothing else.
///
/// This used to be a constant — VAD, CAM++ and SenseVoice — so a phone whose
/// owner had deleted SenseVoice and chosen another recogniser downloaded it
/// again on the next press of Record. Worse, Automatic then preferred it,
/// being the larger file, and the recording was transcribed by the model the
/// user had just thrown away. The speaker model is not required either: an
/// unattributed transcript is a perfectly good transcript, and a deleted
/// speaker model is a choice to respect. Nor is the language model: a user must
/// be able to record before deciding whether to fetch gigabytes.
final requiredModelsProvider = FutureProvider<List<ModelSpec>>(
  (ref) async => [
    ref.watch(vadModelSpecProvider),
    await ref.watch(asrModelSpecProvider.future),
  ],
);

/// The recogniser that transcribes new recordings.
///
/// The selected one when it is on disk. When nothing is, the one to fetch: see
/// [asrToFetch].
final asrModelSpecProvider = FutureProvider<ModelSpec>((ref) async {
  // `.future`, not [selectedModel]: nothing stateful is built on this, and a
  // filtered watch is only as fresh as its source, which nobody re-reads
  // between two presses of Record.
  final selection = await ref.watch(
    modelSelectionProvider(ModelRole.asr).future,
  );
  if (selection.spec case final spec?) return spec;

  final prefs = ref.watch(preferencesProvider).value;
  final reading = await ref.watch(memoryReadingProvider.future);
  return asrToFetch(
    choice:
        prefs?.choiceFor(ModelRole.asr.preferenceKey) ??
        const AutomaticChoice(),
    languageCode: ref.watch(expectedLanguageProvider),
    totalRamBytes: reading.totalBytes,
  );
});

/// Required, and there is only one. Not a choice, so not a preference.
final vadModelSpecProvider = Provider<ModelSpec>((ref) => sileroVad);

final speakerModelSpecProvider = FutureProvider<ModelSpec>(
  (ref) async =>
      (await ref.watch(selectedModel(ModelRole.speakerEmbedding))).spec ??
      defaultSpeakerModel,
);

/// Where the speaker model lives, or null when it has not been downloaded.
///
/// Null is an ordinary outcome, not an error: a recording without it is an
/// unattributed transcript.
final speakerModelPathProvider = FutureProvider<String?>((ref) async {
  return _pathIfPresent(await ref.watch(speakerModelSpecProvider.future));
});

/// How to tell voices apart with [spec], or null when it has no match
/// threshold.
///
/// Null is a refusal to attribute, not a reason to substitute a number. The
/// threshold is a property of the **embedding space**, so the value calibrated
/// against CAM++ says nothing about any other extractor — and a borrowed one is
/// worse than none, because it looks calibrated. The old `?? 0.35` here handed
/// CAM++'s guess to whatever model happened to be selected, which is precisely
/// the failure `ModelSpec.matchDistanceThreshold` documents.
SpeakerTuning? _speakerTuningFor(ModelSpec spec) {
  final threshold = spec.matchDistanceThreshold;
  if (threshold == null) return null;
  return SpeakerTuning(
    matchDistanceThreshold: threshold,
    minimumEnrollEvidence: spec.minimumEnrollEvidence,
    minimumEnrollShare: spec.minimumEnrollShare,
    ignoresMixedPieces: spec.ignoresMixedPieces,
  );
}

/// Names voices as segments land.
///
/// Null when the model is not on disk, and null when it is on disk but carries
/// no calibrated threshold — an unattributed transcript is a worse record, and
/// a confidently mis-attributed one is a wrong record.
final speakerAttributorProvider = FutureProvider<SpeakerAttributor?>((
  ref,
) async {
  if (await ref.watch(speakerModelPathProvider.future) == null) return null;

  final spec = await ref.watch(speakerModelSpecProvider.future);
  final tuning = _speakerTuningFor(spec);
  if (tuning == null) {
    logWarning(
      'speakers',
      '${spec.id} has no calibrated match threshold — not attributing',
    );
    return null;
  }

  return SpeakerAttributor(
    repository: ref.watch(recordingRepositoryProvider),
    embeddingModelId: spec.id,
    tuning: tuning,
  );
});

/// Required alongside the embedder, and there is only one. Not a choice.
final segmentationModelSpecProvider = Provider<ModelSpec>(
  (ref) => pyannoteSegmentation,
);

/// Where the segmentation model lives, or null when it has not been downloaded.
///
/// Asked again whenever a model comes or goes: it arrives with the speaker
/// model, and Re-detect has to be offered then rather than after a restart.
final segmentationModelPathProvider = FutureProvider<String?>((ref) async {
  ref.watch(modelInventoryProvider);
  return _pathIfPresent(ref.watch(segmentationModelSpecProvider));
});

/// Speaker separation, or null when this device has not opted into it.
///
/// The model download is still the opt-in for this one: there is exactly one
/// segmentation model and no reason to choose between them, so the question the
/// Models section asks — "do you want this capability, here is what it costs" —
/// is the whole setting. What changed with the preferences store is that the
/// *embedder* is now a choice, which is why the threshold below is read from
/// whichever one is selected rather than assumed.
final diarizationServiceProvider = FutureProvider<DiarizationService?>((
  ref,
) async {
  final segmentationPath = await ref.watch(
    segmentationModelPathProvider.future,
  );
  final embeddingPath = await ref.watch(speakerModelPathProvider.future);
  // Segmentation alone separates turns it cannot name. Both, or neither.
  if (segmentationPath == null || embeddingPath == null) return null;

  final spec = await ref.watch(speakerModelSpecProvider.future);
  final tuning = _speakerTuningFor(spec);
  if (tuning == null) return null;

  return DiarizationService(
    repository: ref.watch(recordingRepositoryProvider),
    scheduler: await ref.watch(inferenceReadyProvider.future),
    segmentationModelPath: segmentationPath,
    embeddingModelPath: embeddingPath,
    embeddingModelId: spec.id,
    tuning: tuning,
    clusterThreshold: spec.clusterThreshold ?? 0.5,
  );
});

/// *Learn voices again* for the selected speaker model, or null when there is
/// no speaker model on the phone or it has no threshold to check with.
final voiceLearningServiceProvider = FutureProvider<VoiceLearningService?>((
  ref,
) async {
  final path = await ref.watch(speakerModelPathProvider.future);
  if (path == null) return null;
  final spec = await ref.watch(speakerModelSpecProvider.future);
  final threshold = spec.matchDistanceThreshold;
  if (threshold == null) return null;
  return VoiceLearningService(
    repository: ref.watch(recordingRepositoryProvider),
    scheduler: await ref.watch(inferenceReadyProvider.future),
    embeddingModelPath: path,
    embeddingModelId: spec.id,
    matchDistanceThreshold: threshold,
  );
});

/// How many of the archive's voices the selected speaker model knows, or
/// null when no speaker model is on the phone.
final voiceCoverageProvider = StreamProvider<VoiceCoverage?>((ref) async* {
  if (await ref.watch(speakerModelPathProvider.future) == null) {
    yield null;
    return;
  }
  final spec = await ref.watch(speakerModelSpecProvider.future);
  yield* ref.watch(recordingRepositoryProvider).watchVoiceCoverage(spec.id);
});

/// The speakers heard in one recording, in the order they first spoke.
final speakersInProvider = StreamProvider.family<List<Speaker>, int>(
  (ref, recordingId) =>
      ref.watch(recordingRepositoryProvider).watchSpeakersIn(recordingId),
);

final allSpeakersProvider = StreamProvider<List<Speaker>>(
  (ref) => ref.watch(recordingRepositoryProvider).watchSpeakers(),
);

/// Where chunk WAVs live, from the first one of a recording for as long as its
/// audio is kept ([AudioHome]).
///
/// Read once at launch by the shell, because opening it is also what brings in
/// the recordings an earlier version left in the temporary directory.
final chunkDirectoryProvider = FutureProvider<Directory>(
  (ref) async => AudioHome(
    database: ref.watch(appDatabaseProvider),
    support: await getApplicationSupportDirectory(),
    temporary: await getTemporaryDirectory(),
  ).open(),
);

// ── Cleanup and summaries ───────────────────────────────────────────────────

final modelRegistryProvider = Provider<ModelRegistry>((ref) {
  final registry = ModelRegistry(
    database: ref.watch(appDatabaseProvider),
    downloader: ref.watch(modelDownloaderProvider),
  );
  ref.onDispose(registry.dispose);
  return registry;
});

/// Cleans a finished recording's transcript with the language model.
///
/// Null until the device has been probed and a model chosen — the capture
/// pipeline treats that as "record without cleanup", which is the correct
/// behaviour on a 4 GB phone and on the first launch before anything is
/// downloaded.
final cleanupServiceProvider = FutureProvider<CleanupService?>((ref) async {
  final selection = await ref.watch(selectedModel(ModelRole.cleanup));
  final spec = selection.spec;
  final path = await ref.watch(modelPathProvider(ModelRole.cleanup).future);
  if (spec == null || path == null) return null;

  final scheduler = await ref.watch(inferenceReadyProvider.future);
  final service = CleanupService(
    repository: ref.watch(recordingRepositoryProvider),
    runtime: ref.watch(localLlmRuntimeProvider),
    scheduler: scheduler,
    modelConfig: LlmModelConfig.forSpec(
      spec,
      modelPath: path,
      tier: scheduler.tier,
    ),
    userRequested: selection.isUserPinned,
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Writes the summary a recording is remembered by.
///
/// A separate role from cleanup on purpose. Cleanup runs once per segment, so
/// a phone may reasonably want the small model there and the large one here,
/// where it runs once and can take its time.
///
/// Null when nothing can write one: no model here, and none set up online.
final summaryServiceProvider = FutureProvider<SummaryService?>((ref) async {
  final selection = await ref.watch(selectedModel(ModelRole.summary));
  final spec = selection.spec;
  final path = await ref.watch(modelPathProvider(ModelRole.summary).future);
  final isHere = spec != null && path != null;
  // On the set-up and not on the setting, which is asked for each summary: a
  // service that went with it would lose the one it is writing.
  if (!isHere &&
      !await ref.watch(
        settledOnlineSetupProvider.selectAsync((setup) => setup.isComplete),
      )) {
    return null;
  }

  final scheduler = await ref.watch(inferenceReadyProvider.future);
  final service = SummaryService(
    repository: ref.watch(recordingRepositoryProvider),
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
    onOnlineOutcome: (refusal) {
      // This service may have been replaced while it was writing.
      if (!ref.mounted) return;
      ref.read(onlineSummaryTroubleProvider.notifier).heard(refusal);
    },
    preferredShape: () async =>
        (await ref.read(preferencesStoreProvider).read()).summaryShape,
    userRequested: selection.isUserPinned,
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Cleanup progress and failures, per recording.
///
/// `CleanupService` has emitted this since it was written and nothing watched
/// it, so a cleanup that failed looked exactly like one that never ran — the
/// recording is marked `ready` either way, because the *transcript* is ready.
/// That is the same invisible-failure shape as the two bugs found in the field.
///
/// In memory rather than persisted, deliberately: the case that matters is the
/// recording you just made, and *Clean up transcript* is one tap away for anything
/// older.
class CleanupController extends Notifier<Map<int, CleanupProgress>> {
  StreamSubscription<CleanupProgress>? _progress;

  @override
  Map<int, CleanupProgress> build() {
    // Subscribed for the app's lifetime rather than around a single call: the
    // capture pipeline drives cleanup, not this notifier, so there is no call
    // to wrap. The old subscription is cancelled before a new one is made —
    // the service is rebuilt whenever the active model changes, and a listener
    // per rebuild would multiply every progress event.
    ref.listen<AsyncValue<CleanupService?>>(cleanupServiceProvider, (_, next) {
      _progress?.cancel();
      _progress = next.value?.progress.listen(
        (progress) => state = {...state, progress.recordingId: progress},
      );
    }, fireImmediately: true);

    ref.onDispose(() {
      _progress?.cancel();
      _progress = null;
    });
    return const {};
  }

  /// Recordings a re-clean is running for.
  ///
  /// Held here rather than read off the service: a re-clean never moves the
  /// recording to `cleaning`, and the service clears its own notion of the
  /// recording before its last progress event, so neither could say that the
  /// job had ended. Tapping *Clean up* used to change nothing visible.
  final Set<int> _recleaning = <int>{};

  bool isRecleaning(int recordingId) => _recleaning.contains(recordingId);

  /// Cleans a finished recording again, reporting how it went.
  ///
  /// The outcome lands in [state] as well as the return value, so a failure
  /// the service returns before it has emitted anything — no model, no
  /// transcript — still shows on the screen that asked.
  Future<Result<void>> reclean(int recordingId) async {
    if (_recleaning.contains(recordingId)) return const Ok(null);

    // A new run makes the last run's failure history.
    _recleaning.add(recordingId);
    state = {...state}..remove(recordingId);

    Result<void> result;
    try {
      final service = await ref.read(cleanupServiceProvider.future);
      result = service == null
          ? const Err(
              AppFailure(
                FailureKind.modelMissing,
                'The cleanup model has not been downloaded yet.',
              ),
            )
          : await service.recleanRecording(recordingId);
    } on Object catch (error, stack) {
      logError('cleanup', 're-clean of $recordingId failed', error, stack);
      result = Err(
        AppFailure(
          FailureKind.engineFailed,
          "Couldn't clean up this recording. The transcript is unchanged.",
          cause: error,
        ),
      );
    } finally {
      _recleaning.remove(recordingId);
    }

    final failure = result.failureOrNull;
    state = {
      ...state,
      if (failure != null && state[recordingId]?.failure == null)
        recordingId: CleanupProgress(
          recordingId: recordingId,
          done: state[recordingId]?.done ?? 0,
          total: state[recordingId]?.total ?? 0,
          failure: failure,
        ),
    };
    return result;
  }
}

final cleanupControllerProvider =
    NotifierProvider<CleanupController, Map<int, CleanupProgress>>(
      CleanupController.new,
    );

final cleanupStatusProvider = Provider.family<CleanupProgress?, int>(
  (ref, recordingId) => ref.watch(cleanupControllerProvider)[recordingId],
);

/// Whether a re-clean is running for a recording right now.
///
/// The post-capture pass is the `cleaning` lifecycle state instead; this is
/// the on-demand one, which has no lifecycle state of its own.
final cleanupRunningProvider = Provider.family<bool, int>((ref, recordingId) {
  ref.watch(cleanupControllerProvider);
  return ref.read(cleanupControllerProvider.notifier).isRecleaning(recordingId);
});

/// The state of the most recent summary job, per recording.
///
/// A plain map rather than a family of streams: at most one summary runs at a
/// time, and the detail screen only ever asks about the recording it is showing.
class SummaryController extends Notifier<Map<int, SummaryState>> {
  StreamSubscription<SummaryState>? _states;

  @override
  Map<int, SummaryState> build() {
    // The service stream carries *progress within* a job and nothing else.
    // Whether a job is running, and how it ended, is decided by [summarize]
    // from the call it is awaiting: the subscription is replaced every time
    // `summaryServiceProvider` rebuilds — a download finishing, a selection
    // changing — and a terminal event lost in that gap left WRITING SUMMARY on
    // screen for the rest of the session, over a summary that had been
    // written (`docs/design/02-minute-detail-status.md` §1.2).
    ref.listen<AsyncValue<SummaryService?>>(summaryServiceProvider, (_, next) {
      _states?.cancel();
      _states = next.value?.states.listen(_onProgress);
    }, fireImmediately: true);

    ref.onDispose(() {
      _states?.cancel();
      _states = null;
    });
    return const {};
  }

  /// Writes a summary, if this device or the online model can.
  ///
  /// The readiness guard lives here rather than at each call site: the capture
  /// pipeline fires this automatically after every recording and the `⋯` menu
  /// fires it on demand, and a policy duplicated in two places is one edit away
  /// from being two policies.
  ///
  /// Idempotent while a job is active: a second tap, or the queue reaching a
  /// recording the user already started, joins the one in flight.
  ///
  /// [as] rewrites it in a shape just chosen, and [place] is where.
  Future<void> summarize(
    int recordingId, {
    SummaryShape? as,
    SummaryPlace place = SummaryPlace.automatic,
  }) async {
    if (state[recordingId]?.isActive ?? false) return;
    final canStart = switch (place) {
      SummaryPlace.automatic =>
        ref.read(summaryReadinessProvider) == LlmReadiness.ready,
      SummaryPlace.phone => ref.read(llmReadinessProvider) == LlmReadiness.ready,
      // Needs nothing of this phone. What it does need, the service looks up,
      // and says when it is missing.
      SummaryPlace.online => true,
    };
    if (!canStart) return;

    _set(
      SummaryState(
        recordingId: recordingId,
        status: SummaryStatus.waiting,
        place: place,
      ),
    );

    Result<void> result;
    try {
      final service = await ref.read(summaryServiceProvider.future);
      // Readiness reads the selection; the service also needs the file. A
      // tap that silently did nothing in that gap was a dead button.
      result = service == null
          ? const Err(
              AppFailure(
                FailureKind.modelMissing,
                'The summary model is not on this device yet.',
              ),
            )
          : await service.summarize(recordingId, as: as, place: place);
    } on Object catch (error, stack) {
      logError('summary', 'recording $recordingId failed', error, stack);
      result = Err(
        AppFailure(
          FailureKind.engineFailed,
          "Couldn't write a summary. The transcript is unchanged.",
          cause: error,
        ),
      );
    }

    _set(
      SummaryState(
        recordingId: recordingId,
        status: result.isOk ? SummaryStatus.done : SummaryStatus.failed,
        failure: result.failureOrNull,
        place: place,
      ),
    );
  }

  /// A step inside a job this controller started. Terminal events from the
  /// stream are ignored — [summarize] sets those — and so is anything for a
  /// job that is not active, which is what a late event after the end is.
  void _onProgress(SummaryState progress) {
    if (!progress.isActive) return;
    if (!(state[progress.recordingId]?.isActive ?? false)) return;
    _set(progress);
  }

  void _set(SummaryState next) => state = {...state, next.recordingId: next};
}

final summaryControllerProvider =
    NotifierProvider<SummaryController, Map<int, SummaryState>>(
      SummaryController.new,
    );

/// The summaries this phone still owes, and the loop that writes them.
final summaryQueueProvider = Provider<SummaryQueue>(
  (ref) => SummaryQueue(
    repository: ref.watch(recordingRepositoryProvider),
    summarize: (id) =>
        ref.read(summaryControllerProvider.notifier).summarize(id),
    keepAlive: ref.watch(processingKeepAliveProvider),
    canRun: () {
      if (ref.read(summaryReadinessProvider) != LlmReadiness.ready) return false;
      if (transcriptsAreBeingMade(ref)) return false;
      // iOS gives a backgrounded app seconds and no GPU. Starting a summary
      // there spends an attempt failing; waiting for the app to return costs
      // nothing.
      if (!Platform.isIOS) return true;
      return WidgetsBinding.instance.lifecycleState ==
          AppLifecycleState.resumed;
    },
  ),
);

/// What a recording's next summary will be written as, and whether that is
/// Automatic's pick. The same rule `SummaryService` applies when it writes.
///
/// Null until everything the rule reads has arrived, so the screen never names
/// a shape and then changes its mind.
final summaryShapeProvider = Provider.family<ShapePick?, int>((
  ref,
  recordingId,
) {
  final recording = ref.watch(recordingProvider(recordingId));
  final preferences = ref.watch(preferencesProvider).value;
  final speakers = ref.watch(speakersInProvider(recordingId)).value;
  if (recording == null || preferences == null || speakers == null) return null;
  return resolveShape(
    chosen: recording.summaryShape,
    preferred: preferences.summaryShape,
    speakers: speakers.length,
    duration: recording.duration,
  );
});

final summaryStatusProvider = Provider.family<SummaryState?, int>(
  (ref, recordingId) => ref.watch(summaryControllerProvider)[recordingId],
);

// ── Utilities ───────────────────────────────────────────────────────────────

final _random = Random();

/// A stable identifier for a recording, independent of the integer row id.
///
/// Not RFC-4122 — `package:uuid` would be a dependency for one call site. This
/// is time-ordered, which makes chunk directories sort usefully, and carries 64
/// bits of randomness against collision.
String newRecordingId() {
  final now = DateTime.now().millisecondsSinceEpoch.toRadixString(16);
  final a = _random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0');
  final b = _random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0');
  return '$now-$a$b';
}
