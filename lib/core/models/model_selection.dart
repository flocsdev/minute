/// Which model fills which job, and why that one.
///
/// A pure function over the catalog, the filesystem, and one preference. No
/// Riverpod, no drift, no `dart:io` — everything this needs has already been
/// read by the time it is called, which is what makes the interesting cases
/// (a pin to a deleted model, a deliberate pick above the device's tier)
/// testable without a device.
library;

import '../settings/preferences.dart';
import 'model_catalog.dart';
import 'model_registry.dart';

/// A job a model does.
///
/// Roles, not kinds. [ModelKind] describes what a file *is* — the settings
/// screen groups by it and the downloader orders by it. This describes what it
/// is *for*, and the two are not one-to-one: [cleanup], [summary] and [agent]
/// are all `ModelKind.llm`, and a phone with two of them on it may reasonably
/// want the small one cleaning segments and the large one answering questions.
enum ModelRole {
  asr(ModelKind.asr, PreferenceKey.asrModel),
  asrStreaming(ModelKind.asrStreaming, PreferenceKey.asrStreamingModel),
  speakerEmbedding(ModelKind.speakerEmbedding, PreferenceKey.speakerModel),
  cleanup(ModelKind.llm, PreferenceKey.cleanupModel),
  summary(ModelKind.llm, PreferenceKey.summaryModel),
  agent(ModelKind.llm, PreferenceKey.agentModel),

  /// Search by meaning: embeds passages of the archive and Ask's questions.
  search(ModelKind.embedding, PreferenceKey.searchModel);

  const ModelRole(this.kind, this.preferenceKey);

  /// Which catalog entries are candidates for this role.
  final ModelKind kind;

  final String preferenceKey;
}

/// How the answer was arrived at.
enum SelectionOrigin {
  /// Nobody chose; capability and the filesystem decided.
  automatic,

  /// The user named this model and got it.
  pinned,

  /// The user named a model that is not here. Automatic answered instead, and
  /// the user is told — a pin that silently stops applying is worse than one
  /// that fails, because it looks like the app ignored them.
  fellBackFromMissingPin,
}

/// Something true about this selection that the user should be told.
enum SelectionWarning {
  /// Heavier than [ModelSpec.minRamBytes] suggests for this device. Allowed:
  /// the floor is a recommendation, and a user who deliberately picks past it
  /// has asked to find out. `InferenceScheduler.reserve` still refuses a load
  /// that will not fit, so the worst case is an honest failure.
  aboveTier,

  /// The pinned model is not on disk. See [SelectionOrigin.fellBackFromMissingPin].
  pinnedModelMissing,

  /// The pinned model is on disk but retired ([ModelSpec.retiredBecause]).
  /// Automatic answered instead, and the reason is said — the same rule as a
  /// missing pin, with a different sentence.
  pinnedModelRetired,
}

/// What fills a role, and how that was decided.
class ModelSelection {
  const ModelSelection({
    required this.role,
    required this.spec,
    required this.origin,
    this.warning,
  });

  const ModelSelection.none(this.role)
    : spec = null,
      origin = SelectionOrigin.automatic,
      warning = null;

  final ModelRole role;

  /// Null means nothing fills this role — no candidate is downloaded, or none
  /// is runnable here. An ordinary outcome, not an error.
  final ModelSpec? spec;

  final SelectionOrigin origin;
  final SelectionWarning? warning;

  /// True when the user named this model rather than inheriting it.
  ///
  /// Read by the callers that pass `userRequested:` to the scheduler: a
  /// deliberate pick clears the policy tier gate, an inherited default does not.
  bool get isUserPinned => origin == SelectionOrigin.pinned;

  /// By what was decided, so a re-resolution that reaches the same answer is
  /// not a change. Selection is re-run whenever a model is downloaded or
  /// deleted, and the services built on it — cleanup in the middle of a
  /// recording's segments — must not be torn down and rebuilt because an
  /// unrelated file arrived.
  @override
  bool operator ==(Object other) =>
      other is ModelSelection &&
      other.role == role &&
      other.spec?.id == spec?.id &&
      other.origin == origin &&
      other.warning == warning;

  @override
  int get hashCode => Object.hash(role, spec?.id, origin, warning);

  @override
  String toString() =>
      'ModelSelection(${role.name}, ${spec?.id}, ${origin.name}'
      '${warning == null ? '' : ', ${warning!.name}'})';
}

/// Resolves [role] against a user's [choice].
///
/// The distinction this function exists to keep straight — and which cost a
/// release to learn — is between *"what could this device run"* and *"what is
/// on this device"*. They are different questions, and answering the second
/// when the first was asked is why a downloaded Qwen3 1.7B did nothing on an
/// 8 GB phone: the capability answer was 4B, the loader looked for a 4B file
/// that was never fetched, and `modelMissing` is a silent no-op on the cleanup
/// path by design.
///
/// [statuses] is the catalog joined to the filesystem — `ModelRegistry.statuses`.
/// [totalRamBytes] is the device's total, not its available: the floor is a
/// property of the phone, while what is free right now is the scheduler's
/// question and is re-probed at every load.
/// [languageCode] is the language recordings are expected in
/// (`expectedLanguage`), or null when nothing says. Only speech recognition
/// depends on it.
ModelSelection selectModel({
  required ModelRole role,
  required ModelChoice choice,
  required List<ModelStatus> statuses,
  required int totalRamBytes,
  required String? languageCode,
}) {
  final candidates = [
    for (final status in statuses)
      if (status.spec.kind == role.kind) status,
  ];
  ModelSpec? automatic() =>
      _automatic(role, candidates, totalRamBytes, languageCode);

  if (choice case PinnedChoice(:final modelId)) {
    for (final status in candidates) {
      if (status.spec.id != modelId) continue;
      if (status.spec.isRetired && status.isPresent) {
        return ModelSelection(
          role: role,
          spec: automatic(),
          origin: SelectionOrigin.fellBackFromMissingPin,
          warning: SelectionWarning.pinnedModelRetired,
        );
      }
      // `isPresent` rather than `isUsable`: every asset matches its expected
      // byte count, and the downloader already checked the hash when it
      // finished. A model fetched before the `models` table existed has no row
      // and would otherwise be invisible forever.
      if (!status.isPresent) break;
      return ModelSelection(
        role: role,
        spec: status.spec,
        origin: SelectionOrigin.pinned,
        // The floor does not veto a pin. It is stated, and the user decides.
        warning: status.spec.fitsFloor(totalRamBytes)
            ? null
            : SelectionWarning.aboveTier,
      );
    }

    // Either the id is not in this build's catalog, or the file is gone. Both
    // resolve the same way, and both are worth saying out loud.
    final fallback = automatic();
    return ModelSelection(
      role: role,
      spec: fallback,
      origin: SelectionOrigin.fellBackFromMissingPin,
      warning: SelectionWarning.pinnedModelMissing,
    );
  }

  return ModelSelection(
    role: role,
    spec: automatic(),
    origin: SelectionOrigin.automatic,
  );
}

/// Largest present candidate this device clears the floor for, or null.
///
/// Largest-first because if two are downloaded the user has already paid for
/// the better one, and leaving it unused is the least defensible outcome.
///
/// Except for speakers, which go by [speakerCatalog] order: every voice is
/// learned in one model's space, and a bigger file arriving is not a reason
/// for the archive to stop recognising everyone.
///
/// And except for speech, where size says nothing about the language: see
/// [_automaticAsr]. Retired models are never chosen.
ModelSpec? _automatic(
  ModelRole role,
  List<ModelStatus> candidates,
  int totalRamBytes,
  String? languageCode,
) {
  if (role == ModelRole.speakerEmbedding) {
    for (final spec in speakerCatalog) {
      if (spec.isRetired || !spec.fitsFloor(totalRamBytes)) continue;
      for (final status in candidates) {
        if (status.spec.id == spec.id && status.isPresent) return spec;
      }
    }
    return null;
  }

  final usable = [
    for (final status in candidates)
      if (status.isPresent &&
          !status.spec.isRetired &&
          status.spec.fitsFloor(totalRamBytes))
        status.spec,
  ];
  return role == ModelRole.asr
      ? _automaticAsr(usable, totalRamBytes, languageCode)
      : _largest(usable);
}

/// The best of [usable] for the language spoken.
///
/// Models that cover the language come first, whatever their size: an
/// English-only recogniser writes nonsense over Japanese however large it is.
/// Among those, the default for this phone and language if it is here, and the
/// largest otherwise. When none covers it, the largest of all, because a
/// recording has to be transcribed by something.
ModelSpec? _automaticAsr(
  List<ModelSpec> usable,
  int totalRamBytes,
  String? languageCode,
) {
  final language = languageCode ?? fallbackSpeechLanguage;
  final covering = [
    for (final spec in usable)
      if (spec.covers(language)) spec,
  ];
  if (covering.isEmpty) return _largest(usable);

  final preferred = defaultAsrFor(
    languageCode: language,
    totalRamBytes: totalRamBytes,
  );
  for (final spec in covering) {
    if (spec.id == preferred.id) return spec;
  }
  return _largest(covering);
}

ModelSpec? _largest(List<ModelSpec> specs) {
  ModelSpec? best;
  for (final spec in specs) {
    if (best == null || spec.totalBytes > best.totalBytes) best = spec;
  }
  return best;
}

/// The speech model to fetch when nothing on the phone can transcribe.
///
/// The one the user pinned, if this build still offers it — that is the one
/// they asked for — and the default for the phone and language otherwise. A pin
/// to a retired model is not honoured: it would fetch, or keep using, the very
/// file the update stopped trusting.
ModelSpec asrToFetch({
  required ModelChoice choice,
  required String? languageCode,
  required int totalRamBytes,
}) {
  if (choice case PinnedChoice(:final modelId)) {
    final pinned = catalogSpecFor(modelId);
    if (pinned != null && pinned.kind == ModelKind.asr && !pinned.isRetired) {
      return pinned;
    }
  }
  return defaultAsrFor(
    languageCode: languageCode,
    totalRamBytes: totalRamBytes,
  );
}
