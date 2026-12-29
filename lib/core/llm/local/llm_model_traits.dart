/// What the catalog states about a language model file, and the engine needs to
/// load it.
///
/// A file of its own so `model_catalog.dart` can use it: the catalog is plain
/// Dart that isolates and command-line tools import, and the seam beside this
/// file is not.
library;

/// Where a model runs.
enum LlmBackend { gpu, cpu }

/// How the engine must treat a model file.
///
/// [gemma4] has its own turn and thinking markers. [general] is every model
/// whose chat template inside the file says all there is to say.
enum LlmFamily { gemma4, general }

/// What a loaded model costs, for its preferred backend.
///
/// Per model and measured, never derived. A model's file size says little about
/// it: the same 2.6 GB Gemma file costs 2.6 GB on a phone's GPU and 1.5 GB on
/// its CPU.
class LlmFootprint {
  const LlmFootprint({
    required this.residentBytes,
    required this.outsideBytes,
    this.measuredOn,
  });

  /// What the process itself grows by and cannot give back. The scheduler's
  /// live check applies to this.
  final int residentBytes;

  /// GPU memory and file-backed weight caches. Bounded by a share of the
  /// phone's total RAM instead.
  final int outsideBytes;

  /// The phone and the day the figures come from, such as
  /// `Galaxy S23, 2026-12-24`. Null when they are an estimate.
  final String? measuredOn;
}
