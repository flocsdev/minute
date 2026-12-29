/// What a model's condition is, said once and said the same way everywhere.
///
/// The Settings index, the picker sheet and the Models screen all describe the
/// same files. They used to do it three ways — a grey `✓` in one place, a
/// disabled title in another, a button label standing in for state in the
/// third — and a user could not tell from any of them whether a model was on
/// the phone. This builds the one answer all three render.
///
/// Two rules, both from `docs/design/01-settings-revamp.md` §3.4:
///
/// - **Every state is a word.** The tag survives greyscale, a screenshot and a
///   screen reader; a tint alone survives none of them.
/// - **A byte count says what it measures.** `640 MB on phone`,
///   `1.1 GB to download`, `412 MB of 1.1 GB` — never a bare figure that could
///   mean either "taking up" or "would cost".
library;

import '../../core/db/tables/models.dart';
import '../../core/memory_probe.dart';
import '../../core/models/model_selection.dart';
import '../../shared/formatters.dart';
import 'device_fit.dart';
import 'settings_controller.dart';

/// How loudly a state line speaks. Mapped to colour by the widget, so this
/// file stays free of Flutter and testable as plain Dart.
enum ModelTone {
  /// Doing a job right now. Luminance, not hue: `text` against `mute`.
  inUse,

  /// A fact with nothing to do about it.
  quiet,

  /// It failed, or the file is damaged. `alert`, and always with a word.
  failed,
}

/// Which section of the Models screen a file belongs in.
enum ModelShelf { onPhone, downloading, available, notForThisPhone }

class ModelStateLine {
  const ModelStateLine({
    required this.detail,
    this.tag,
    this.tone = ModelTone.quiet,
  });

  /// `IN USE`, `ON PHONE`, `FAILED` … or null when the detail says it all.
  final String? tag;

  final String detail;
  final ModelTone tone;
}

/// The job, in the user's words. "Transcription", not "asr".
String roleLabel(ModelRole role) => switch (role) {
  ModelRole.asr => 'Transcription',
  ModelRole.asrStreaming => 'Live preview',
  ModelRole.speakerEmbedding => 'Speaker recognition',
  ModelRole.cleanup => 'Cleanup',
  ModelRole.summary => 'Summaries',
  ModelRole.agent => 'Ask',
  ModelRole.search => 'Search by meaning',
};

/// `transcription`, `cleanup, summaries and Ask`: the jobs inside a sentence.
/// Ask is the name of a screen and keeps its capital.
String rolesLabel(Iterable<ModelRole> roles) {
  final jobs = [
    for (final role in roles)
      role == ModelRole.agent ? roleLabel(role) : roleLabel(role).toLowerCase(),
  ];
  if (jobs.length < 2) return jobs.join();
  return '${jobs.take(jobs.length - 1).join(', ')} and ${jobs.last}';
}

/// What kind of model, as a plural noun for a sentence.
String kindNoun(ModelKind kind) => switch (kind) {
  ModelKind.asr || ModelKind.asrStreaming || ModelKind.vad => 'speech',
  ModelKind.speakerEmbedding || ModelKind.speakerSegmentation => 'voice',
  ModelKind.llm => 'language',
  ModelKind.embedding => 'search',
};

/// What fetching [tile] is called, given what is already here.
///
/// Partial bytes are kept, so a second attempt resumes — and is named for what
/// it will actually do.
String fetchLabel(ModelTile tile) => switch (tile) {
  _ when tile.status.state == ModelState.corrupt => 'Download again',
  _ when tile.errorMessage != null => 'Try again',
  _ when tile.status.bytesOnDisk > 0 => 'Resume',
  _ => 'Download',
};

ModelShelf shelfFor(ModelTile tile) {
  if (tile.isDownloading || tile.verifying) return ModelShelf.downloading;
  final status = tile.status;
  if (status.isPresent || status.state == ModelState.unsupported) {
    return ModelShelf.onPhone;
  }
  if (!status.availableOnThisDevice) return ModelShelf.notForThisPhone;
  return ModelShelf.available;
}

/// The state line for [tile].
///
/// [usedBy] is the jobs the file is doing now (`SettingsState.rolesUsing`).
/// Order matters: a transfer in flight outranks everything, because it is the
/// only state that is changing while the user looks.
ModelStateLine describeModel(
  ModelTile tile, {
  List<ModelRole> usedBy = const [],
  MemoryReading? reading,
}) {
  final spec = tile.spec;
  final status = tile.status;
  final size = formatBytes(spec.totalBytes);
  // What it takes up, which for a language model is more than the file: the
  // engine keeps caches beside it.
  final kept = formatBytes(status.bytesOnDisk);

  if (tile.isDownloading) {
    return tile.waiting
        ? const ModelStateLine(
            tag: 'WAITING',
            // Not an error: the OS is holding the transfer and will carry on
            // by itself. Said, so a bar that stopped moving is not a hang.
            detail: 'Carries on by itself once there is a connection',
          )
        : const ModelStateLine(
            tag: 'DOWNLOADING',
            // The byte counts sit under the progress rule beside this line;
            // saying them twice is noise. What the rule cannot say is that
            // the transfer belongs to the OS and survives leaving the screen.
            detail: 'Carries on if you leave this screen',
          );
  }

  if (tile.verifying) {
    // The SHA-256 pass takes seconds on a gigabyte. Unexplained, it reads as
    // a freeze.
    return ModelStateLine(
      tag: 'CHECKING',
      detail: 'Reading all $size to check it',
    );
  }

  if (tile.errorMessage case final error?) {
    return ModelStateLine(
      tag: status.state == ModelState.corrupt ? 'DAMAGED' : 'FAILED',
      tone: ModelTone.failed,
      // Resumable by design, and the line says so rather than implying the
      // gigabyte has to start again.
      detail: status.bytesOnDisk > 0
          ? '$error ${formatBytes(status.bytesOnDisk)} kept — it will resume.'
          : error,
    );
  }

  if (status.state == ModelState.corrupt) {
    return ModelStateLine(
      tag: 'DAMAGED',
      tone: ModelTone.failed,
      detail: "Didn't match its checksum, so it is $size to download again",
    );
  }

  if (status.state == ModelState.unsupported) {
    // `quiet`, not `failed`: the file is fine and there is nothing for the
    // user to fix. It is a fact about this build.
    return const ModelStateLine(
      tag: 'NOT YET',
      detail:
          "This version can't run this model yet. The file is kept for a "
          'later update.',
    );
  }

  if (status.isPresent && spec.retiredBecause != null) {
    // Nothing uses it any more, and the line says why rather than leaving a
    // file that looks like it still does a job.
    return ModelStateLine(
      tag: 'RETIRED',
      detail: '${spec.retiredBecause}. $kept on phone.',
    );
  }

  if (status.isPresent) {
    final onPhone = '$kept on phone';
    if (spec.kind == ModelKind.vad) {
      return ModelStateLine(
        tag: 'IN USE',
        tone: ModelTone.inUse,
        detail: '$onPhone for every recording',
      );
    }
    if (usedBy.isNotEmpty) {
      return ModelStateLine(
        tag: 'IN USE',
        tone: ModelTone.inUse,
        detail: '$onPhone for ${rolesLabel(usedBy)}',
      );
    }
    return ModelStateLine(tag: 'ON PHONE', detail: onPhone);
  }

  if (!status.availableOnThisDevice) {
    final fit = fitLine(spec, reading);
    return ModelStateLine(
      tag: 'TOO LARGE',
      detail: fit == null ? size : '${capitalised(fit)}. The file is $size.',
    );
  }

  return ModelStateLine(detail: '$size to download');
}

String capitalised(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
