/// How much memory this device has, and how much of it is left.
///
/// Two native inference runtimes are a lot to ask of a phone. A recogniser and
/// a language model are both native allocations the Dart heap knows nothing
/// about, so neither the VM nor Flutter can warn anyone before the OS does, and
/// the OS's warning is a kill.
///
/// This is the input to that decision. `InferenceScheduler` reads it **before
/// every model load** and refuses the ones that would not fit. Refusing with a
/// clear message beats being killed: a killed process loses the recording in
/// progress (`docs/eng/03-ml-stack.md` §2.4).
library;

import 'dart:io';

import 'package:flutter/services.dart';

import 'logging.dart';

/// What the device can be asked to hold.
///
/// Derived from **total** RAM, not free RAM: it decides which features are
/// offered at all, and that answer must not change between two launches of the
/// same app on the same phone.
enum ResidencyTier {
  /// ≥8 GB. The recogniser and the LLM may stay resident together while
  /// idle, if they fit together ([MemoryReading.fitTogether]). They never
  /// *work* together on any tier (`InferenceScheduler.claimRecogniser`).
  coResident,

  /// 6 GB. One model resident at a time: each load unloads the other first.
  sequential,

  /// 4 GB and below. No local LLM. FTS5 keyword search and the online routes
  /// are what this device gets, and it is told so plainly.
  none,
}

/// What loading a model will cost, split by how the memory behaves.
///
/// One number could not express the difference that matters here. A gigabyte of
/// heap and a gigabyte of mapped weights are not the same gigabyte: the first
/// is malloc'd and unreclaimable, and running out of it gets the process
/// killed; the second is clean file-backed pages the kernel can drop and re-read
/// at will, and running out of it makes inference slow. Graphics memory is
/// neither, but it is not taken from what this process may allocate, so it is
/// counted with the second.
///
/// Collapsing them was a real bug. Every estimate was `fileBytes + a rounding
/// error`, charged 1.35× safety headroom, which refused a 3 GB model on an 8 GB
/// phone that could have run it.
class ModelMemoryEstimate {
  const ModelMemoryEstimate({
    required this.residentBytes,
    this.mappedBytes = 0,
  });

  /// Everything a model allocates that is not the weights file.
  ///
  /// For anything sherpa loads, this is the whole cost: ONNX Runtime reads its
  /// models into ordinary heap rather than mapping them.
  const ModelMemoryEstimate.resident(int bytes)
    : residentBytes = bytes,
      mappedBytes = 0;

  /// Caches and compute buffers. Malloc'd; the OS cannot take it back.
  final int residentBytes;

  /// What sits outside the process's own heap: weights mapped from a file,
  /// which are clean and evictable, and memory the GPU driver holds.
  final int mappedBytes;

  int get totalBytes => residentBytes + mappedBytes;

  @override
  String toString() =>
      'ModelMemoryEstimate(resident ${_mb(residentBytes)} MB, '
      'mapped ${_mb(mappedBytes)} MB)';

  static String _mb(int bytes) => (bytes / (1 << 20)).toStringAsFixed(0);
}

/// A memory reading, in bytes.
class MemoryReading {
  const MemoryReading({
    required this.totalBytes,
    required this.availableBytes,
    this.reclaimsCachedApps = false,
    this.isKnown = true,
  });

  /// Physical RAM installed in the device.
  final int totalBytes;

  /// What this process could still allocate. On iOS this is
  /// `os_proc_available_memory()`, which already accounts for the
  /// `increased-memory-limit` entitlement; on Android it is
  /// `ActivityManager.MemoryInfo.availMem`, which is system-wide.
  final int availableBytes;

  /// True when [availableBytes] leaves out memory the OS will hand this app
  /// anyway, by killing cached background apps. Android: `availMem` counts
  /// a cached app's pages as used, and the low-memory killer reclaims them the
  /// moment the foreground app allocates. iOS's `os_proc_available_memory` is
  /// already the per-process answer, so it stays false there.
  final bool reclaimsCachedApps;

  /// False when the device would not say and these figures are the
  /// conservative stand-in from [PlatformMemoryProbe]. An `availableBytes` of
  /// zero then means "unknown", not "none" — and only some callers can afford
  /// to read it the pessimistic way.
  final bool isKnown;

  /// The least a recogniser load, or the next chunk of a replay, must leave
  /// available on a [reclaimsCachedApps] device.
  ///
  /// Below this the low-memory killer has run out of cached apps to take and
  /// the foreground app is next.
  ///
  /// **Calibrated on the S23** (`docs/eng/12-native-asr-runtime-plan.md` §7),
  /// with Qwen3-ASR replaying beside a resident MiniCPM5 2B. The run that got
  /// killed hovered at 320–460 MB available while it thrashed into 3 GB of
  /// swap; the runs that survived — the same pair with the arena off, Parakeet
  /// beside the same LLM — never dropped below 700 MB. Combined with the
  /// guard's growth projection, 300 MB stops the first at its first chunk and
  /// none of the others.
  static const int recognizerFloorBytes = 300 << 20;

  /// The share of [totalBytes] a model's weights and buffers may take on a
  /// [reclaimsCachedApps] device. The OS and the system services keep the
  /// rest; on a Galaxy S23 that is roughly 2.5 of its 6.9 GB.
  static const double modelShareOfTotal = 0.6;

  ResidencyTier get tier => tierFor(totalBytes);

  /// True when [estimate] would fit, given what each part of it costs.
  ///
  /// **The two halves fail differently, and that is the whole point.**
  ///
  /// [ModelMemoryEstimate.residentBytes] is malloc'd — caches and compute
  /// buffers. The OS cannot reclaim it. Being wrong about it means
  /// being killed, so it carries the full [headroom]: between the check and the
  /// end of the load those buffers are still being allocated, and the OS is
  /// meanwhile free to hand memory to whatever is in the foreground. Loading
  /// right up to the reported limit is how you get killed at 98%.
  ///
  /// [ModelMemoryEstimate.mappedBytes] is mapped weights and graphics memory.
  /// The OS can evict mapped pages under pressure instead of killing the
  /// process, so charging them the same 1.35× headroom refused a 3 GB model on
  /// a phone with room for it. They are still counted at face value, because
  /// every weight is touched on every token and a model that does not broadly
  /// fit thrashes rather than runs — but the failure there is slowness, not
  /// death, so it does not get a safety multiplier on top.
  ///
  /// **On Android the weights are not held to [availableBytes] at all.** A
  /// Galaxy S23 with a few apps in the background reports about 1 GB available
  /// out of 6.9 — measured, at rest, with nothing of ours loaded — so a 1.5 GB
  /// model could never pass, on the reference phone, however much it could
  /// really have. Most of the gap is cached apps the low-memory killer frees
  /// for the foreground app on demand; an app cannot free them itself
  /// (`killBackgroundProcesses` reaches only its own processes since Android
  /// 14), and does not need to. So on such a device the weights are bounded by
  /// the phone's size instead ([modelShareOfTotal]).
  ///
  /// **And on Android the resident half is not multiplied.** The channel
  /// already reports `availMem − threshold` (`MainActivity.kt`): what is free
  /// *above* the point where the low-memory killer starts on cached apps, and
  /// that point is well short of the foreground app. The 1.35× on top of it
  /// charged the same margin twice, and with it a model needing 480 MB of heap
  /// was refused whenever the phone had a few apps open, on the phone it is
  /// floored for. The resident half still has to fit, whole, in what
  /// is free right now, and never below [recognizerFloorBytes]: a reading
  /// under that says the cached apps are already gone and the foreground app
  /// is next.
  bool fits(ModelMemoryEstimate estimate, {double headroom = 1.35}) {
    final whole = estimate.residentBytes + estimate.mappedBytes;
    if (reclaimsCachedApps) {
      final floor = estimate.residentBytes > recognizerFloorBytes
          ? estimate.residentBytes
          : recognizerFloorBytes;
      return availableBytes >= floor && whole <= totalBytes * modelShareOfTotal;
    }
    if (availableBytes <= estimate.residentBytes * headroom) return false;
    return availableBytes >= whole;
  }

  /// True when a recogniser of [estimate] can be loaded now.
  ///
  /// **Not [fits], and the difference is Android's.** Everything sherpa loads
  /// is ordinary heap, so [fits] would hold all of it to [availableBytes] with
  /// 1.35× headroom. On an S23 with a few apps in the background that figure
  /// is about 1 GB at rest — and Parakeet, which needs well over that and
  /// imports fine on the same phone, would be refused every time. The memory
  /// is there: [availableBytes] leaves out cached apps the low-memory killer
  /// frees for the foreground app on demand, whatever kind of allocation
  /// asks.
  ///
  /// So on such a device the recogniser is held to the phone's size, the way
  /// [fits] holds mapped weights, and to a live floor that says the cached
  /// apps are not already gone. What it grows to *after* the load is watched
  /// chunk by chunk by the replay's guard, which is where the field kills
  /// actually happened.
  ///
  /// A reading the device would not give does not refuse: the recogniser
  /// loaded unchecked until now, and a broken channel must not become a phone
  /// that cannot transcribe.
  bool fitsRecognizer(ModelMemoryEstimate estimate) {
    if (!isKnown) return true;
    if (!reclaimsCachedApps) return fits(estimate);
    return estimate.totalBytes <= totalBytes * modelShareOfTotal &&
        availableBytes >= recognizerFloorBytes;
  }

  /// True when models of these [costs] may all stay loaded at once.
  ///
  /// [fits] and [fitsRecognizer] hold one model to [modelShareOfTotal] of the
  /// phone, so each of two passes alone however much they take together. This
  /// holds their sum to the same share, less [recognizerFloorBytes]: a sum that
  /// only just fits leaves nothing for what a recogniser grows by while it
  /// works, nor for the app itself. On the S23 that is the whole difference for
  /// the default models, 4,198 MB of a 4,243 MB share (decision M41).
  ///
  /// Always true without [reclaimsCachedApps]. There [availableBytes] is what
  /// this process may still allocate, so everything loaded is already out of
  /// it, and the check for the next model is the check for the sum.
  bool fitTogether(Iterable<ModelMemoryEstimate> costs) {
    if (!reclaimsCachedApps) return true;
    final sum = costs.fold(0, (sum, cost) => sum + cost.totalBytes);
    return sum + recognizerFloorBytes <= totalBytes * modelShareOfTotal;
  }

  @override
  String toString() =>
      'MemoryReading(total ${_gb(totalBytes)} GB, '
      'available ${_gb(availableBytes)} GB, tier ${tier.name})';

  static String _gb(int bytes) => (bytes / (1 << 30)).toStringAsFixed(1);
}

/// The phone this app is built for.
///
/// A Galaxy S23 or an iPhone 15 Pro — 8 GB nominal, which an actual S23 reports
/// as **6.91 GB** once the kernel and the GPU have taken their carve-outs. That
/// figure is measured; the 7.3 this comment used to claim was not, and the
/// difference silently demoted the reference device. Everything below is out of
/// support: the app still runs and still degrades honestly,
/// but no measurement is taken there and no model is chosen for it.
///
/// Stating a floor is what lets the rest of the app stop hedging. The tiers
/// below still exist and still describe what to do with less memory, because a
/// probe that fails reports zero and a phone under pressure is a real thing —
/// but [ResidencyTier.coResident] is now the supported configuration rather
/// than the lucky one.
///
/// The same number [tierFor] uses for its top boundary, and deliberately so:
/// the supported floor and the co-resident tier are one decision stated twice,
/// and letting them drift would mean claiming support for a device the
/// scheduler quietly demotes.
const double supportedDeviceFloorGb = 8 - deviceCarveOutGb;

/// What a device keeps back from its advertised RAM, in GB.
///
/// **Measured, and the measurement was a surprise.** This file used to say an
/// 8 GB phone "reports as roughly 7.3 GB". A Galaxy S23 — the device named in
/// that very sentence as the reference hardware — reports:
///
///     MemTotal:  7242452 kB   →  6.91 GiB
///
/// a carve-out of 1.09 GB, not 0.7. With the floor at 7.2 the reference device
/// failed its own supported-device check: `tierFor` quietly demoted it from
/// `coResident` to `sequential`, and every catalog model with a 7 GB floor —
/// both 4Bs, Ministral, Gemma 4 — became unselectable on the one phone the app
/// is built for. Nothing logged it, because "below the floor" is a policy
/// answer rather than an error.
///
/// 1.2 rather than the measured 1.09, so a device that carves out slightly more
/// than this S23 is not demoted by a few tens of megabytes. Erring this way
/// costs an honest `fits()` refusal later; erring the other way costs the
/// feature outright, with no message.
const double deviceCarveOutGb = 1.2;

/// The RAM sizes phones are sold with, in GB.
const List<int> _nominalRamClassesGb = [2, 3, 4, 6, 8, 12, 16, 24, 32];

/// What a device would say on its box, from what it reports.
///
/// The smallest sold size at or above the reported total, so an S23 reporting
/// 6.91 GiB reads as the 8 GB phone its owner bought rather than "7 GB" —
/// a number that appears nowhere on the device and reads as a fault.
int nominalRamGb(int reportedBytes) {
  final gb = reportedBytes / (1 << 30);
  for (final size in _nominalRamClassesGb) {
    if (size >= gb) return size;
  }
  return gb.ceil();
}

/// The smallest phone, as sold, that clears a RAM floor written in reported
/// bytes.
///
/// The inverse of how the catalog writes its floors (`nominal −
/// [deviceCarveOutGb]`), so a 12 GB-class floor of 10.8 reads as "12 GB" and
/// not as the "11 GB" that rounding it produced.
int nominalFloorGb(int floorBytes) {
  final gb = floorBytes / (1 << 30);
  for (final size in _nominalRamClassesGb) {
    // A hair of tolerance: the floors are integer-divided consts and land a
    // few bytes under the exact figure.
    if (size - deviceCarveOutGb >= gb - 1e-6) return size;
  }
  return (gb + deviceCarveOutGb).ceil();
}

/// Total-RAM thresholds from `docs/eng/03-ml-stack.md` §2.4.
///
/// The boundaries sit below the nominal figures on purpose, by exactly
/// [deviceCarveOutGb]: a device that advertises 8 GB must not be demoted to the
/// sequential tier by a firmware reservation it has no say over. That is not
/// hypothetical — it is what an actual S23 was doing until the carve-out was
/// measured rather than guessed.
ResidencyTier tierFor(int totalBytes) {
  const gb = 1 << 30;
  if (totalBytes >= supportedDeviceFloorGb * gb) {
    return ResidencyTier.coResident;
  }
  // Nominal 6 GB, same carve-out.
  if (totalBytes >= (6 - deviceCarveOutGb) * gb) {
    return ResidencyTier.sequential;
  }
  return ResidencyTier.none;
}

/// Reads device memory over a platform channel.
abstract interface class MemoryProbe {
  Future<MemoryReading> read();
}

/// The real one.
///
/// Both native implementations are O(1) field reads, so they stay on the
/// platform thread rather than a background task queue
/// (`docs/eng/02-architecture.md` §4 rule 6).
class PlatformMemoryProbe implements MemoryProbe {
  const PlatformMemoryProbe({
    this.channel = const MethodChannel('dev.flocs.minute/memory'),
  });

  final MethodChannel channel;

  @override
  Future<MemoryReading> read() async {
    try {
      final result = await channel.invokeMapMethod<String, Object?>('read');
      if (result == null) return _unknown('channel returned null');

      final total = (result['totalBytes'] as num?)?.toInt();
      final available = (result['availableBytes'] as num?)?.toInt();
      if (total == null || available == null || total <= 0) {
        return _unknown('channel returned $result');
      }

      return MemoryReading(
        totalBytes: total,
        availableBytes: available,
        reclaimsCachedApps: Platform.isAndroid,
      );
    } on Object catch (error) {
      // A missing channel is a desktop test host or a platform build that has
      // not been rebuilt. Neither is a reason to crash a recording.
      return _unknown('$error');
    }
  }

  /// What to assume when the device will not say.
  ///
  /// The conservative answer, deliberately: no local LLM. Guessing high here
  /// trades a clear "not on this device" for a jetsam kill mid-recording, and
  /// only one of those loses data.
  static MemoryReading _unknown(String why) {
    logWarning('memory', 'probe unavailable ($why); assuming the 4 GB tier');
    return const MemoryReading(
      totalBytes: 4 * (1 << 30),
      availableBytes: 0,
      isKnown: false,
    );
  }
}

/// Reads the graphics memory this process holds.
///
/// A model on the GPU keeps its weights there, where no reading of `/proc`
/// sees them.
abstract interface class GraphicsMemoryReader {
  /// Bytes, or null where the platform does not say.
  Future<int?> read();
}

/// Android's own accounting (`summary.graphics`). There is no equivalent on
/// iOS, which answers null.
///
/// Slow for a probe: the system walks the process's memory map, tens of
/// milliseconds. Not for a loop.
class PlatformGraphicsMemoryReader implements GraphicsMemoryReader {
  const PlatformGraphicsMemoryReader({
    this.channel = const MethodChannel('dev.flocs.minute/memory'),
  });

  final MethodChannel channel;

  @override
  Future<int?> read() async {
    try {
      return await channel.invokeMethod<int>('graphics');
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      logWarning(
        'memory',
        'graphics memory could not be read',
        NoUserText(error),
      );
      return null;
    }
  }
}
