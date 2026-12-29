/// What the settings screen reads and does.
///
/// Downloads are not tied to this screen — *"survives leaving the screen"* is
/// in the spec (`docs/design/00-system.md`) — and since they moved to the OS
/// they are not tied to the app being in front either. [ModelTransfers] owns
/// them. This controller only asks for one, and re-reads the model list when a
/// download changes phase.
///
/// It does **not** re-read on progress. It used to, once per network chunk:
/// a memory probe over a platform channel, a database query, a preferences read
/// and a stat of every catalog file, hundreds of times a second. That, more
/// than the network, is what made a download heat the phone. Byte counts now
/// go straight to the one row that shows them (`modelDownloadsProvider`).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/db/tables/models.dart';
import '../../core/logging.dart';
import '../../core/memory_probe.dart';
import '../../core/models/model_catalog.dart';
import '../../core/models/model_downloader.dart';
import '../../core/models/model_registry.dart';
import '../../core/models/model_selection.dart';
import '../../core/models/model_transfers.dart';
import '../../core/models/spoken_language.dart';
import 'model_removal.dart';

/// A model's row on the settings screen.
class ModelTile {
  const ModelTile({
    required this.status,
    this.download,
    this.errorMessage,
    this.verifying = false,
    this.waiting = false,
  });

  /// [tile] with a live download laid over it.
  factory ModelTile.overlay(ModelTile tile, ModelDownload? live) {
    if (live == null) return tile;
    final moving =
        live.phase == DownloadPhase.downloading ||
        live.phase == DownloadPhase.waiting;
    return ModelTile(
      status: tile.status,
      download: moving ? live.progress : null,
      errorMessage: live.phase == DownloadPhase.failed
          ? live.message
          : tile.errorMessage,
      verifying: live.phase == DownloadPhase.verifying,
      waiting: live.phase == DownloadPhase.waiting,
    );
  }

  final ModelStatus status;

  /// Live byte counts while the file is coming down.
  final DownloadProgress? download;

  /// Set when the last attempt failed. Partial bytes are kept and resumed.
  final String? errorMessage;

  /// The SHA-256 pass, which takes a few seconds on a gigabyte.
  final bool verifying;

  /// The connection dropped and the OS will pick the download up on its own.
  final bool waiting;

  ModelSpec get spec => status.spec;

  bool get isDownloading => download != null;
}

/// The jobs Settings shows a model for. [ModelRole.asrStreaming] has no
/// catalog entry yet, so it has nothing to pick and no row.
const List<ModelRole> shownRoles = [
  ModelRole.asr,
  ModelRole.speakerEmbedding,
  ModelRole.cleanup,
  ModelRole.summary,
  ModelRole.agent,
  ModelRole.search,
];

class SettingsState {
  const SettingsState({
    this.tiles = const [],
    this.selections = const {},
    this.choices = const {},
    this.reading,
    this.languageCode,
    this.audioBytes = 0,
    this.loading = true,
  });

  final List<ModelTile> tiles;

  /// What each role currently resolves to, warnings included.
  ///
  /// The picker's trailing text is this, not the stored preference: a user who
  /// chose Automatic is owed the *answer* — "Automatic, now Qwen3 1.7B on
  /// this device" — rather than the word Automatic and a shrug.
  final Map<ModelRole, ModelSelection> selections;

  /// What is actually written down, which is what the sheet ticks.
  final Map<ModelRole, ModelChoice> choices;

  /// Null until the device has answered. The gating lines say *"this device
  /// has 6 GB"*, and a number is not something to guess at.
  final MemoryReading? reading;

  /// The language a speech model is chosen for (`expectedLanguage`).
  final String? languageCode;

  final int audioBytes;
  final bool loading;

  Iterable<ModelTile> get speechModels => tiles.where(
    (t) => t.spec.kind == ModelKind.asr || t.spec.kind == ModelKind.vad,
  );

  /// The speaker models.
  ///
  /// These were in the catalog, counted toward [modelBytes], and listed in no
  /// section at all — so pyannote had no reachable download affordance and the
  /// diarization it enables could never be turned on. Splitting them out is a
  /// bug fix wearing a getter.
  Iterable<ModelTile> get voiceModels => tiles.where(
    (t) =>
        t.spec.kind == ModelKind.speakerEmbedding ||
        t.spec.kind == ModelKind.speakerSegmentation,
  );

  Iterable<ModelTile> get languageModels =>
      tiles.where((t) => t.spec.kind == ModelKind.llm);

  /// Every catalog entry of [role]'s kind — downloaded or not, runnable or
  /// not. The picker narrows this with [usableFor] and [obtainableFor].
  Iterable<ModelTile> candidatesFor(ModelRole role) =>
      tiles.where((t) => t.spec.kind == role.kind);

  /// What the picker offers under *On this phone*: present, and runnable here.
  ///
  /// A model this phone is below the floor for is left out — with one
  /// exception. A pin made before the device was gated is still the user's
  /// choice, and a picker that cannot show the ticked option is lying about
  /// what is selected.
  List<ModelTile> usableFor(ModelRole role) {
    final pinned = switch (choices[role]) {
      PinnedChoice(:final modelId) => modelId,
      _ => null,
    };
    return [
      for (final tile in candidatesFor(role))
        // A retired model is not something to choose, even when the file is
        // still here; the Models screen is where it is deleted.
        if (tile.status.isPresent &&
            !tile.spec.isRetired &&
            (tile.status.availableOnThisDevice || tile.spec.id == pinned))
          tile,
    ];
  }

  /// What the picker offers under *Get another*: runnable here and not yet
  /// downloaded, best first.
  ///
  /// "Best" is the default this phone would be given — the catalog's own
  /// choice for its memory, and for speech its language — then whatever Automatic is allowed to suggest,
  /// then the largest, because that is the order `selectModel` would prefer
  /// them in once they arrive.
  List<ModelTile> obtainableFor(ModelRole role) {
    final totalRam = reading?.totalBytes;
    final preferred = switch (role.kind) {
      ModelKind.llm => totalRam == null ? null : defaultLlmFor(totalRam),
      ModelKind.speakerEmbedding => defaultSpeakerModel,
      ModelKind.embedding => defaultSearchModel,
      ModelKind.asr =>
        totalRam == null
            ? null
            : defaultAsrFor(
                languageCode: languageCode,
                totalRamBytes: totalRam,
              ),
      _ => null,
    };
    int rank(ModelTile t) =>
        t.spec.id == preferred?.id ? 0 : (t.spec.offeredByDefault ? 1 : 2);

    return [
      for (final tile in candidatesFor(role))
        if (!tile.status.isPresent &&
            !tile.spec.isRetired &&
            tile.status.state != ModelState.unsupported &&
            tile.status.availableOnThisDevice)
          tile,
    ]..sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0
          ? byRank
          : b.spec.totalBytes.compareTo(a.spec.totalBytes);
    });
  }

  /// How many of [role]'s models this phone is below the floor for.
  int tooLargeFor(ModelRole role) =>
      candidatesFor(role).where((t) => !t.status.availableOnThisDevice).length;

  /// The jobs [spec] is doing right now.
  ///
  /// [asksOnDevice] is false when questions go to an online route, in which
  /// case the agent model is downloaded but idle, and saying "in use" would be
  /// a small lie on the one screen that exists to be exact about files.
  List<ModelRole> rolesUsing(ModelSpec spec, {bool asksOnDevice = true}) => [
    for (final role in shownRoles)
      if (selections[role]?.spec?.id == spec.id &&
          // Search by meaning serves the local Ask route only, like the agent
          // model.
          ((role != ModelRole.agent && role != ModelRole.search) ||
              asksOnDevice))
        role,
  ];

  /// What each job [spec] is doing would fall back to if it were deleted.
  ///
  /// The same pure resolution the app runs on launch, over the same statuses
  /// with this one file gone — so the delete confirm can say *"Transcription
  /// will switch to Parakeet"* and be right.
  Map<ModelRole, ModelSpec?> afterDeleting(ModelSpec spec) {
    final totalRam = reading?.totalBytes;
    final remaining = [
      for (final tile in tiles)
        tile.spec.id == spec.id
            ? ModelStatus(
                spec: tile.spec,
                state: ModelState.absent,
                bytesOnDisk: 0,
                availableOnThisDevice: tile.status.availableOnThisDevice,
              )
            : tile.status,
    ];
    return {
      for (final role in rolesUsing(spec))
        role: totalRam == null
            ? null
            : selectModel(
                role: role,
                choice: choices[role] ?? const AutomaticChoice(),
                statuses: remaining,
                totalRamBytes: totalRam,
                languageCode: languageCode,
              ).spec,
    };
  }

  /// What Record will download first when no speech model is left, or null
  /// before the phone has answered. The rule `asrModelSpecProvider` applies.
  ModelSpec? get asrRecordFetches {
    final totalRam = reading?.totalBytes;
    return totalRam == null
        ? null
        : asrToFetch(
            choice: choices[ModelRole.asr] ?? const AutomaticChoice(),
            languageCode: languageCode,
            totalRamBytes: totalRam,
          );
  }

  /// True while cleanup and summaries are set the same way, so Settings can
  /// show them as one row. Compared on the stored choice, not the resolved
  /// model: two Automatics agree even before anything is downloaded.
  bool get cleanupMatchesSummary =>
      (choices[ModelRole.cleanup] ?? const AutomaticChoice()) ==
      (choices[ModelRole.summary] ?? const AutomaticChoice());

  int get modelBytes =>
      tiles.fold<int>(0, (sum, t) => sum + t.status.bytesOnDisk);
}

class SettingsController extends AsyncNotifier<SettingsState> {
  @override
  Future<SettingsState> build() {
    // A phase change — started, verifying, finished, failed — can change a
    // model's state on disk, so the list is read again. Byte counts alone
    // cannot, and are left to the row.
    ref.listen(modelDownloadsProvider, (previous, next) {
      if (_phases(previous?.value) != _phases(next.value)) unawaited(refresh());
    });
    // The language decides which speech model Automatic uses and suggests.
    ref.listen(expectedLanguageProvider, (_, _) => unawaited(refresh()));
    return _read();
  }

  static String _phases(Map<String, ModelDownload>? downloads) => [
    for (final MapEntry(:key, :value) in (downloads ?? const {}).entries)
      '$key:${value.phase.name}',
  ].join(',');

  Future<SettingsState> _read() async {
    final registry = ref.read(modelRegistryProvider);
    final reading = await ref.read(memoryProbeProvider).read();
    final statuses = await registry.statuses(
      deviceRamBytes: reading.totalBytes,
    );

    final db = ref.read(appDatabaseProvider);
    final rows = await db.select(db.recordings).get();
    final audioBytes = rows.fold<int>(
      0,
      (sum, r) => sum + (r.audioRetained ? (r.audioBytes ?? 0) : 0),
    );

    final prefs = await ref.read(preferencesStoreProvider).read();
    final languageCode = expectedLanguage(
      preference: prefs.spokenLanguage,
      deviceLanguage: ref.read(deviceLanguageProvider),
    );
    // Resolved here rather than read off the providers: this screen already
    // holds a fresh `statuses` list, and going back through
    // `modelSelectionProvider` would re-probe memory and re-stat every file
    // once per role. Same pure function, same answer.
    final choices = {
      for (final role in ModelRole.values)
        role: prefs.choiceFor(role.preferenceKey),
    };
    final selections = {
      for (final role in ModelRole.values)
        role: selectModel(
          role: role,
          choice: choices[role]!,
          statuses: statuses,
          totalRamBytes: reading.totalBytes,
          languageCode: languageCode,
        ),
    };

    return SettingsState(
      tiles: [for (final status in statuses) ModelTile(status: status)],
      selections: selections,
      choices: choices,
      reading: reading,
      languageCode: languageCode,
      audioBytes: audioBytes,
      loading: false,
    );
  }

  /// Points [role] at [choice].
  ///
  /// Writes first, then rebuilds. The write is what
  /// `preferencesProvider` is watching, so every consumer of a selection —
  /// cleanup, summaries, the agent, the capture pipeline — reconfigures itself
  /// off the same stream rather than off this controller.
  Future<void> choose(ModelRole role, ModelChoice choice) async {
    await ref.read(preferencesStoreProvider).put(role.preferenceKey, choice.stored);
    logInfo('settings', '${role.name} → ${choice.stored}');
    await refresh();
  }

  Future<void> refresh() async {
    state = AsyncData(await _read());
  }

  /// Downloads, then verifies — through [ModelTransfers], which every caller
  /// shares. Tapping twice, or recording while it runs, joins this download
  /// rather than starting a second one into the same file.
  ///
  /// The row follows along on its own; a failure stays on it until the next
  /// attempt. Nothing to do here with the result but note it.
  ///
  /// Brings [companionsOf] the model along, each its own download with its own
  /// row. One that fails is still offered on the Models screen, and takes
  /// nothing else down with it.
  Future<void> download(ModelSpec spec) async {
    final transfers = ref.read(modelTransfersProvider);
    await Future.wait([
      for (final wanted in [spec, ...companionsOf(spec)])
        transfers.download(wanted).then((result) {
          if (result.failureOrNull case final failure?) {
            logWarning(
              'settings',
              'download of ${wanted.id}: ${failure.message}',
            );
          }
        }),
    ]);
  }

  Future<void> cancel(ModelSpec spec) =>
      ref.read(modelTransfersProvider).cancel(spec);

  Future<void> remove(ModelSpec spec) async {
    final transfers = ref.read(modelTransfersProvider);
    await transfers.cancel(spec);
    transfers.dismiss(spec);
    await removeModel(
      spec,
      registry: ref.read(modelRegistryProvider),
      scheduler: ref.read(inferenceSchedulerProvider),
      languageModel: ref.read(localLlmRuntimeProvider),
      searchModel: ref.read(embeddingRuntimeProvider),
      recogniser: ref.read(asrEngineProvider),
    );
    await refresh();
  }

  /// Deletes retained audio, keeping every transcript.
  Future<void> freeUpSpace() async {
    final db = ref.read(appDatabaseProvider);
    final repository = ref.read(recordingRepositoryProvider);
    final rows = await db.select(db.recordings).get();
    for (final row in rows) {
      if (row.audioRetained) await repository.discardAudio(row.id);
    }
    await refresh();
  }
}

final settingsControllerProvider =
    AsyncNotifierProvider<SettingsController, SettingsState>(
      SettingsController.new,
    );
