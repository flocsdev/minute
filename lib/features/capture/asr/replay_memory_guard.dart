/// Watches memory between the chunks of a replay, and says when to stop.
///
/// The load-time check in `InferenceScheduler` sees a recogniser before it has
/// done anything. The field kills on the S23 happened minutes *after* a load
/// that succeeded: Qwen3-ASR's footprint climbed chunk by chunk from ~2.5 GB to
/// ~3.6 GB until the low-memory killer took the app in the foreground
/// (`docs/eng/12-native-asr-runtime.md` §1). This is the check at each chunk
/// boundary — the one place a replay can stop cleanly, with everything written
/// so far kept and the rest still owed.
///
/// It only says that memory is low. `DeferredTranscriber` then unloads the
/// language models, if any are loaded, and looks again before it stops.
///
/// It also writes the per-chunk memory line, which is what tells "the arena
/// grows and plateaus" apart from "something leaks per segment", and what
/// every later change to the recogniser's memory is measured with.
///
/// Plain Dart over two injected readers, so the decision is testable without a
/// phone.
library;

import '../../../core/logging.dart';
import '../../../core/memory_probe.dart';
import '../../../core/process_memory.dart';

/// What the guard concluded after a reading.
sealed class MemoryVerdict {
  const MemoryVerdict();
}

final class MemoryOk extends MemoryVerdict {
  const MemoryOk();
}

/// The next chunk would not fit. [reason] is for the log, never the user.
final class MemoryLow extends MemoryVerdict {
  const MemoryLow(this.reason);
  final String reason;
}

/// Decides, between chunks, whether a replay may go on.
class ReplayMemoryGuard {
  ReplayMemoryGuard({
    required this.probe,
    this.process,
    this.floorBytes = MemoryReading.recognizerFloorBytes,
    this.footprintShare = MemoryReading.modelShareOfTotal,
    this.growthMargin = 1.5,
  });

  final MemoryProbe probe;

  /// Null where the platform cannot read its own footprint (iOS). The guard
  /// then decides on the device reading alone, which on iOS is already the
  /// per-process answer.
  final ProcessMemoryReader? process;

  /// The least the next chunk must leave available. See
  /// [MemoryReading.recognizerFloorBytes].
  final int floorBytes;

  /// The share of the phone this process may grow to, as for model weights.
  final double footprintShare;

  /// How much worse than the worst recent chunk the next one is assumed to be.
  /// A segment longer than any so far grows the arena past anything measured,
  /// and that is exactly the chunk that kills.
  final double growthMargin;

  /// Footprints after load and after each chunk, newest last.
  final List<int> _footprints = [];

  /// How many recent chunks the growth projection looks back over.
  static const int _window = 3;

  /// Forgets the last replay. Called once its recogniser is loaded.
  void reset() => _footprints.clear();

  /// Reads both sides, logs the line, and decides. [label] says where in the
  /// replay this is (`loaded`, `chunk 3/28`).
  ///
  /// [afterFreeing] is a second look at the same place, once another model was
  /// unloaded. The footprint has dropped by that model's size, so the reading
  /// replaces the last one instead of following it: the next chunk's growth
  /// has to be measured from here, or the drop would hide it.
  Future<MemoryVerdict> check(String label, {bool afterFreeing = false}) async {
    final reading = await probe.read();
    final own = await process?.read();

    if (own != null) {
      if (afterFreeing && _footprints.isNotEmpty) {
        // Every earlier reading moves down by the drop too, so the growth
        // already measured still counts toward the projection.
        final drop = _footprints.removeLast() - own.footprintBytes;
        for (var i = 0; i < _footprints.length; i++) {
          _footprints[i] -= drop;
        }
      }
      _footprints.add(own.footprintBytes);
    }
    final projected = (_recentGrowth() * growthMargin).round();

    logInfo(
      'asr',
      'memory $label: ${own ?? 'process n/a'} '
          'avail ${_mb(reading.availableBytes)} MB'
          '${reading.isKnown ? '' : ' (unknown)'} '
          'next +${_mb(projected)} MB',
    );

    // A device that would not say is not a reason to stop: the replay ran
    // unguarded until now, and a broken channel must not end every one.
    if (reading.isKnown && reading.availableBytes - projected < floorBytes) {
      return MemoryLow(
        'available ${_mb(reading.availableBytes)} MB, next chunk '
        '+${_mb(projected)} MB, floor ${_mb(floorBytes)} MB',
      );
    }

    if (own != null && reading.isKnown) {
      final ceiling = (reading.totalBytes * footprintShare).round();
      if (own.footprintBytes + projected > ceiling) {
        return MemoryLow(
          'footprint ${_mb(own.footprintBytes)} MB + ${_mb(projected)} MB '
          'over ${_mb(ceiling)} MB',
        );
      }
    }
    return const MemoryOk();
  }

  /// The largest single-chunk growth among the last few, never negative.
  int _recentGrowth() {
    var worst = 0;
    final from = _footprints.length - _window - 1;
    for (var i = from < 1 ? 1 : from + 1; i < _footprints.length; i++) {
      final delta = _footprints[i] - _footprints[i - 1];
      if (delta > worst) worst = delta;
    }
    return worst;
  }

  static String _mb(int bytes) => (bytes >> 20).toString();
}
