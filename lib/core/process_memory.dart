/// How much memory *this process* is holding, as the kernel counts it.
///
/// The other half of `memory_probe.dart`. That file answers "how much is left
/// on the device"; this one answers "how much of it is ours", which is the
/// number that grows during a replay and the one the low-memory killer
/// weighs. Without it, a recogniser whose footprint climbs chunk by chunk is
/// invisible until the kill — which is exactly how the Qwen3-ASR failures on
/// the S23 were first seen (`docs/eng/12-native-asr-runtime.md` §1).
///
/// Plain `dart:io` over `/proc/self`: no platform channel, so it reads the same
/// from the root isolate or a worker, and the ASR isolate is in the same
/// process, so its native heap is in these figures.
library;

import 'dart:io';

/// One reading of the process's memory, in bytes.
class ProcessMemory {
  const ProcessMemory({
    required this.rssBytes,
    required this.swapBytes,
    required this.pssBytes,
    required this.swapPssBytes,
    required this.peakRssBytes,
  });

  /// Resident pages, shared ones counted in full.
  final int rssBytes;

  /// Pages pushed to zram. **Uncompressed** size, so on a phone this
  /// overstates the physical cost two to three times — reported because the
  /// field figures in doc 12 were taken as `VmRSS + VmSwap`, and later numbers
  /// have to be comparable with them.
  final int swapBytes;

  /// Resident pages, shared ones divided among their users.
  final int pssBytes;

  /// [swapBytes], divided the same way. What each swapped page really costs
  /// this process.
  final int swapPssBytes;

  /// `VmHWM`: the highest [rssBytes] has been since the process started.
  final int peakRssBytes;

  /// The figure to decide on: what this process is charged, in RAM and zram.
  int get footprintBytes => pssBytes + swapPssBytes;

  /// The figure doc 12's measurements used, for comparison with them.
  int get rssPlusSwapBytes => rssBytes + swapBytes;

  @override
  String toString() =>
      'pss ${_mb(pssBytes)} MB swapPss ${_mb(swapPssBytes)} MB '
      'rss ${_mb(rssBytes)} MB swap ${_mb(swapBytes)} MB '
      'hwm ${_mb(peakRssBytes)} MB';

  static String _mb(int bytes) => (bytes >> 20).toString();
}

/// Parses `/proc/self/smaps_rollup` and `/proc/self/status`.
///
/// Pure, so the parsing is testable against a reading captured on a real
/// phone. Null when a field the decision depends on is missing — a kernel too
/// old for `smaps_rollup` (pre-4.14) is out of support, and a guess here would
/// be a guard that decides on zeros.
ProcessMemory? parseProcMemory({
  required String smapsRollup,
  required String status,
}) {
  final rollup = _kilobyteFields(smapsRollup);
  final proc = _kilobyteFields(status);

  final pss = rollup['Pss'];
  final rss = rollup['Rss'] ?? proc['VmRSS'];
  if (pss == null || rss == null) return null;

  return ProcessMemory(
    rssBytes: rss,
    pssBytes: pss,
    swapBytes: rollup['Swap'] ?? proc['VmSwap'] ?? 0,
    swapPssBytes: rollup['SwapPss'] ?? 0,
    peakRssBytes: proc['VmHWM'] ?? rss,
  );
}

/// `Name:   1234 kB` lines, converted to bytes. Anything else is skipped,
/// including the `[rollup]` address line that heads `smaps_rollup`.
Map<String, int> _kilobyteFields(String text) {
  final fields = <String, int>{};
  for (final line in text.split('\n')) {
    final match = _field.firstMatch(line);
    if (match == null) continue;
    final kb = int.tryParse(match.group(2)!);
    if (kb == null) continue;
    fields[match.group(1)!] = kb * 1024;
  }
  return fields;
}

final RegExp _field = RegExp(r'^(\w+):\s+(\d+)\s+kB\s*$');

/// Reads this process's memory.
abstract interface class ProcessMemoryReader {
  /// Null where the platform cannot say — iOS has no `/proc`. Callers treat
  /// null as "unknown", never as zero.
  Future<ProcessMemory?> read();
}

/// The real one, for Android.
class ProcSelfMemoryReader implements ProcessMemoryReader {
  const ProcSelfMemoryReader();

  static const String _rollupPath = '/proc/self/smaps_rollup';
  static const String _statusPath = '/proc/self/status';

  @override
  Future<ProcessMemory?> read() async {
    try {
      final rollup = File(_rollupPath);
      if (!rollup.existsSync()) return null;
      return parseProcMemory(
        smapsRollup: await rollup.readAsString(),
        status: await File(_statusPath).readAsString(),
      );
    } on FileSystemException {
      // A sandbox that hides `/proc` is a missing reading, not a failed
      // transcription.
      return null;
    }
  }
}
