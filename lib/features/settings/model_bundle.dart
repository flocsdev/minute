/// The files one job needs, as one download.
///
/// Settings lists files. Someone setting up the phone, or looking at an empty
/// archive, asks about a job instead: can this phone transcribe yet? Speech is
/// two files, the recogniser and the voice detector, and it is ready only when
/// both are here.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/db/tables/models.dart';
import '../../core/llm/native_runtime.dart';
import '../../core/models/model_catalog.dart';
import '../../core/models/model_downloader.dart';
import '../../core/models/model_registry.dart';
import '../../core/models/model_transfers.dart';
import '../../shared/formatters.dart';
import 'model_state_line.dart';
import 'settings_controller.dart';

/// Where a [ModelBundle] stands.
enum BundlePhase { absent, downloading, verifying, failed, ready }

class ModelBundle {
  /// [tiles] are never empty, and already carry their live downloads
  /// ([ModelTile.overlay]).
  const ModelBundle(this.tiles);

  final List<ModelTile> tiles;

  /// The model the job is named after: the largest file. The rest are parts
  /// nobody chooses.
  ModelSpec get main => tiles
      .map((t) => t.spec)
      .reduce((a, b) => b.totalBytes > a.totalBytes ? b : a);

  int get totalBytes => tiles.fold(0, (sum, t) => sum + t.spec.totalBytes);

  /// What is still to be fetched.
  int get missingBytes => tiles
      .where((t) => !t.status.isPresent)
      .fold(0, (sum, t) => sum + t.spec.totalBytes);

  /// Something still arriving comes before something that failed: there is
  /// nothing to try again until it is done.
  BundlePhase get phase {
    if (tiles.any((t) => t.isDownloading)) return BundlePhase.downloading;
    if (tiles.any((t) => t.verifying)) return BundlePhase.verifying;
    if (tiles.any(_failed)) return BundlePhase.failed;
    if (tiles.every((t) => t.status.isPresent)) return BundlePhase.ready;
    return BundlePhase.absent;
  }

  /// Not here, and not on its way without someone asking.
  bool get needsDownload =>
      phase == BundlePhase.absent || phase == BundlePhase.failed;

  /// Asked for, and neither here nor stopped.
  bool get isUnderWay =>
      phase == BundlePhase.downloading || phase == BundlePhase.verifying;

  DownloadProgress get progress => DownloadProgress(
    modelName: main.displayName,
    fileName: main.primary.fileName,
    receivedBytes: tiles.fold(0, (sum, t) => sum + _received(t)),
    totalBytes: totalBytes,
  );

  /// The state in words, from the vocabulary every model row uses.
  ModelStateLine get line => switch (phase) {
    BundlePhase.absent => ModelStateLine(
      detail:
          '${_speaking.spec.displayName} is a ${formatBytes(missingBytes)} '
          'download',
    ),
    BundlePhase.ready => ModelStateLine(
      tag: 'READY',
      tone: ModelTone.inUse,
      detail: '${main.displayName}, using ${formatBytes(totalBytes)} on phone',
    ),
    BundlePhase.downloading ||
    BundlePhase.verifying ||
    BundlePhase.failed => describeModel(_speaking),
  };

  /// What asking for it is called now.
  String get actionLabel => fetchLabel(_speaking);

  /// The file whose state is the bundle's: the first that is in [phase], the
  /// largest of them where several are.
  ModelTile get _speaking {
    final inPhase = tiles.where(
      (t) => switch (phase) {
        BundlePhase.downloading => t.isDownloading,
        BundlePhase.verifying => t.verifying,
        BundlePhase.failed => _failed(t),
        BundlePhase.absent => !t.status.isPresent,
        BundlePhase.ready => true,
      },
    );
    return inPhase.reduce(
      (a, b) => b.spec.totalBytes > a.spec.totalBytes ? b : a,
    );
  }

  static bool _failed(ModelTile tile) =>
      tile.errorMessage != null || tile.status.state == ModelState.corrupt;

  static int _received(ModelTile tile) {
    if (tile.status.isPresent || tile.verifying) return tile.spec.totalBytes;
    return tile.download?.receivedBytes ?? 0;
  }
}

/// What the first press of Record needs ([requiredModelsProvider]).
final speechBundleProvider = StreamProvider.autoDispose<ModelBundle>((
  ref,
) async* {
  final registry = ref.watch(modelRegistryProvider);
  final transfers = ref.watch(modelTransfersProvider);
  // Re-read when a model arrives or is deleted, by way of what Record needs.
  final specs = await ref.watch(requiredModelsProvider.future);
  yield* watchBundle(specs, registry: registry, transfers: transfers);
});

/// What the first run fetches for speech: what Record needs, and what tells
/// speakers apart.
///
/// Only the first run asks for both at once. Record goes by
/// [speechBundleProvider], and never waits for a speaker model or fetches one
/// that was deleted.
final speechSetupBundleProvider = StreamProvider.autoDispose<ModelBundle>((
  ref,
) async* {
  final registry = ref.watch(modelRegistryProvider);
  final transfers = ref.watch(modelTransfersProvider);
  final required = await ref.watch(requiredModelsProvider.future);
  final memory = await ref.watch(memoryReadingProvider.future);
  final specs = [
    ...required,
    // The one Models suggests, under the floor Models applies.
    if (defaultSpeakerModel.fitsFloor(memory.totalBytes)) ...[
      defaultSpeakerModel,
      ...companionsOf(defaultSpeakerModel),
    ],
    // Smallest first, so the speaker models are here before the recogniser that
    // makes a recording possible.
  ]..sort((a, b) => a.totalBytes.compareTo(b.totalBytes));
  yield* watchBundle(specs, registry: registry, transfers: transfers);
});

/// The language model this phone is offered, or null when it has too little
/// memory for any.
final summaryBundleProvider = StreamProvider.autoDispose<ModelBundle?>(
  (ref) => _optionalBundle(ref, () => ref.watch(preferredLlmSpecProvider)),
);

/// Whether this phone's processor can run the search model at all.
final searchModelRunsHereProvider = Provider<bool>(
  (ref) => cpuSupportsNativeLlama(),
);

/// The search model, or null on a phone it would do nothing for.
///
/// Search by meaning feeds the answers written here and no others, so where no
/// language model fits it is a download that does nothing. Settings offers it
/// by the same rule.
final searchBundleProvider = StreamProvider.autoDispose<ModelBundle?>(
  (ref) => _optionalBundle(ref, () {
    final answersHere = ref.watch(preferredLlmSpecProvider) != null;
    return answersHere && ref.watch(searchModelRunsHereProvider)
        ? defaultSearchModel
        : null;
  }),
);

/// The bundle of one model that not every phone gets, or null on a phone that
/// does not. [choose] is asked once the phone has said how much memory it has.
Stream<ModelBundle?> _optionalBundle(Ref ref, ModelSpec? Function() choose) {
  ref.watch(modelInventoryProvider);
  final memory = ref.watch(memoryReadingProvider);
  // `preferredLlmSpecProvider` answers null for "not yet" and for "none".
  if (memory case AsyncError(:final error, :final stackTrace)) {
    return Stream.error(error, stackTrace);
  }
  if (!memory.hasValue) return const Stream.empty();

  final spec = choose();
  if (spec == null) return Stream.value(null);
  return watchBundle(
    [spec],
    registry: ref.watch(modelRegistryProvider),
    transfers: ref.watch(modelTransfersProvider),
  );
}

/// [specs] as they are now, and at every change to their downloads.
///
/// The disk is read again before a change of phase is passed on, not after: a
/// download that has just finished would otherwise be offered once more until
/// the read came back.
Stream<ModelBundle> watchBundle(
  List<ModelSpec> specs, {
  required ModelRegistry registry,
  required ModelTransfers transfers,
}) {
  var statuses = const <ModelStatus>[];
  List<DownloadPhase?>? phases;
  // `asyncMap` and not `async*`: a generator that is waiting for the next
  // download holds its subscription after everyone has stopped listening.
  return transfers.watch().asyncMap((downloads) async {
    final now = [for (final spec in specs) downloads[spec.id]?.phase];
    if (!listEquals(phases, now)) {
      statuses = [for (final spec in specs) await registry.statusOf(spec)];
      phases = now;
    }
    return ModelBundle([
      for (final status in statuses)
        ModelTile.overlay(
          ModelTile(status: status),
          downloads[status.spec.id],
        ),
    ]);
  });
}
