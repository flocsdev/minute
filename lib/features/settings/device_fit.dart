/// Whether a catalog model can run on this phone, said once and said the same
/// way everywhere.
///
/// The downloads list and the model picker both gate on [ModelSpec.minRamBytes]
/// and used to word it separately — "needs 7 GB RAM" in one, "needs 7 GB" in
/// the other, and both from rounding a floor that no phone is sold with. One
/// sentence, built here, is what keeps them from drifting again.
library;

import '../../core/memory_probe.dart';
import '../../core/models/model_catalog.dart';
import '../../shared/formatters.dart';

/// True when this device is below the model's floor.
///
/// An unknown device total is not a reason to gate: a probe that has not
/// answered yet must not flash every large model as incompatible.
bool isIncompatible(ModelSpec spec, int? totalRamBytes) {
  final floor = spec.minRamBytes;
  return floor != null && totalRamBytes != null && totalRamBytes < floor;
}

/// `Not compatible with this device. It needs a phone with 12 GB, this one has
/// 8 GB.` — a fact about this phone, never a generic warning.
String incompatibleLine(ModelSpec spec, MemoryReading? reading) {
  const head = 'Not compatible with this device';
  final fit = fitLine(spec, reading);
  return fit == null ? head : '$head. It $fit.';
}

/// `needs a phone with 12 GB, this one has 8 GB` — the fact without the
/// verdict, for places where a `TOO LARGE` tag has already given it.
String? fitLine(ModelSpec spec, MemoryReading? reading) {
  final floor = spec.minRamBytes;
  if (floor == null) return null;
  final needs = 'needs a phone with ${nominalFloorGb(floor)} GB';
  if (reading == null) return needs;
  return '$needs, this one has ${nominalRamGb(reading.totalBytes)} GB';
}

/// A phone below the floor of every language model, and what it still does.
const String summariesDoNotFit =
    'Summaries need more memory than this device has.';
const String worksWithoutSummaries =
    'Recording and transcription work as normal.';

/// `2.6 GB measured on Galaxy S23, 2026-12-24` — what a language model takes
/// once loaded, and whether anyone has checked. Null for every other kind.
String? loadedMemoryLine(ModelSpec spec) {
  final footprint = spec.llmFootprint;
  if (footprint == null) return null;
  final size = formatBytes(footprint.residentBytes + footprint.outsideBytes);
  return switch (footprint.measuredOn) {
    final where? => '$size measured on $where',
    null => 'About $size, not measured yet',
  };
}
