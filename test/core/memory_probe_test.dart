/// The tiering rules, and what happens when the device will not answer.
///
/// The failure case is the one worth having a test for: an unavailable probe
/// must land on the *conservative* side, because guessing high trades a clear
/// "not on this device" for a jetsam kill in the middle of a recording.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/memory_probe.dart';

const int gb = 1 << 30;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('tierFor', () {
    test('a nominal 8 GB device co-resides both models', () {
      // Devices sold as 8 GB report ~7.4 after kernel and GPU carve-outs.
      expect(tierFor((7.4 * gb).round()), ResidencyTier.coResident);
      expect(tierFor(8 * gb), ResidencyTier.coResident);
      expect(tierFor(12 * gb), ResidencyTier.coResident);
    });

    test('a nominal 6 GB device runs one model at a time', () {
      expect(tierFor((5.6 * gb).round()), ResidencyTier.sequential);
      expect(tierFor(6 * gb), ResidencyTier.sequential);
    });

    test('a 4 GB device gets no local LLM at all', () {
      expect(tierFor(4 * gb), ResidencyTier.none);
      expect(tierFor(3 * gb), ResidencyTier.none);
    });

    test('the boundaries sit below the nominal figures', () {
      // A phone must not be demoted a tier by 200 MB of firmware reservation.
      expect(tierFor((7.2 * gb).round()), ResidencyTier.coResident);
      expect(tierFor((5.2 * gb).round()), ResidencyTier.sequential);
    });
  });

  group('fitTogether', () {
    const mb = 1 << 20;
    // 4,243 MB of it is the share for models.
    const s23 = MemoryReading(
      totalBytes: 7242452 * 1024,
      availableBytes: 1 * gb,
      reclaimsCachedApps: true,
    );
    bool together(MemoryReading reading, int first, int second) =>
        reading.fitTogether([
          ModelMemoryEstimate(residentBytes: 1 * mb, mappedBytes: first - mb),
          ModelMemoryEstimate.resident(second),
        ]);

    test('leaves the recogniser floor free in the share for models', () {
      expect(together(s23, 2000 * mb, 1943 * mb), isTrue);
      expect(together(s23, 2000 * mb, 1944 * mb), isFalse);
    });

    test('has nothing to add where the reading is for this process', () {
      // iOS: what is loaded is already out of `availableBytes`.
      const iphone = MemoryReading(
        totalBytes: 7242452 * 1024,
        availableBytes: 1 * gb,
      );
      expect(together(iphone, 2000 * mb, 4000 * mb), isTrue);
    });
  });

  group('fits', () {
    const reading = MemoryReading(
      totalBytes: 6 * gb,
      availableBytes: 2 * gb,
    );

    test('resident memory carries the full safety headroom', () {
      // Malloc'd and unreclaimable: being wrong here gets the process killed,
      // so 1.5 GB against 2 GB free is not a fit even though it "fits".
      expect(
        reading.fits(
          const ModelMemoryEstimate.resident(1610612736), // 1.5 GB
        ),
        isFalse,
      );
      expect(
        reading.fits(
          const ModelMemoryEstimate.resident(1181116006), // 1.1 GB
        ),
        isTrue,
      );
    });

    test('mapped weights are counted, but not multiplied', () {
      // The fix for a 3 GB model refused on a phone with room for it. Mapped
      // weights are clean, file-backed and evictable, so running short of them
      // is paging, not death. They still have to broadly fit, because the
      // engine touches every weight on every token.
      const estimate = ModelMemoryEstimate(
        residentBytes: 419430400, // 400 MB of KV + compute
        mappedBytes: 1503238553, // 1.4 GB of weights
      );

      // 400 MB * 1.35 = 540 MB resident, plus 1.4 GB mapped = 1.93 GB, under
      // the 2 GB available. Charging the weights 1.35x too would have made
      // this 2.46 GB and refused it.
      expect(reading.fits(estimate), isTrue);

      // The same total, all of it resident, is correctly refused.
      expect(
        reading.fits(const ModelMemoryEstimate.resident(1922668953)),
        isFalse,
      );
    });

    group('on Android, where cached apps are reclaimed for us', () {
      // A Galaxy S23 at rest with apps in the background, as it reported in
      // the field: 6.9 GB total, 949 MB "available".
      const s23 = MemoryReading(
        totalBytes: 7242452 * 1024,
        availableBytes: 949 << 20,
        reclaimsCachedApps: true,
      );

      test('a 1.5 GB model fits the phone it was chosen for', () {
        // Refused before, because 480 MB + 1488 MB is more than 949 MB —
        // although the low-memory killer frees cached apps for the foreground
        // app the moment it allocates.
        const minicpm2b = ModelMemoryEstimate(
          residentBytes: 480 << 20,
          mappedBytes: 1488 << 20,
        );
        expect(s23.fits(minicpm2b), isTrue);
      });

      test('the resident half still has to fit what is free now', () {
        // That is the part that gets the process killed, and no amount of
        // reclaimable cache makes the check optional.
        expect(s23.fits(const ModelMemoryEstimate.resident(1 * gb)), isFalse);
      });

      test('the resident half is not charged the killer threshold twice', () {
        // `availableBytes` is already reported above the low-memory killer's
        // threshold. A 4096-token context — 480 MB of KV and buffers — was
        // 648 MB after the 1.35x, and refused on an S23 with 600 MB free
        // although it fits outright.
        const busyS23 = MemoryReading(
          totalBytes: 7242452 * 1024,
          availableBytes: 600 << 20,
          reclaimsCachedApps: true,
        );
        const gemma4E2b = ModelMemoryEstimate(
          residentBytes: 480 << 20,
          mappedBytes: 3106738272,
        );
        expect(busyS23.fits(gemma4E2b), isTrue);
      });

      test('never below the floor that says the cached apps are gone', () {
        // A tiny resident half does not make 200 MB free a safe reading.
        const drained = MemoryReading(
          totalBytes: 7242452 * 1024,
          availableBytes: 200 << 20,
          reclaimsCachedApps: true,
        );
        expect(drained.fits(const ModelMemoryEstimate.resident(50 << 20)), isFalse);
      });

      test('a model too big for the phone is still refused', () {
        // 5.3 GB of Qwen3.5 9B on a 6.9 GB phone: the OS keeps the rest.
        const qwen9b = ModelMemoryEstimate(
          residentBytes: 480 << 20,
          mappedBytes: 5680522464,
        );
        expect(s23.fits(qwen9b), isFalse);
      });
    });

    test('weights larger than all free memory are still refused', () {
      // Evictable does not mean free. A model that cannot broadly fit thrashes
      // one page fault per weight per token, which is not a working feature.
      expect(
        reading.fits(
          const ModelMemoryEstimate(
            residentBytes: 104857600, // 100 MB
            mappedBytes: 3221225472, // 3 GB, against 2 GB available
          ),
        ),
        isFalse,
      );
    });

    test('a reading with nothing available never fits', () {
      const empty = MemoryReading(totalBytes: 4 * gb, availableBytes: 0);
      expect(empty.fits(const ModelMemoryEstimate.resident(1)), isFalse);
    });
  });

  group('PlatformMemoryProbe', () {
    const channel = MethodChannel('dev.flocs.minute/memory');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('reads what the platform reports', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'read');
        return <String, Object?>{
          'totalBytes': 8 * gb,
          'availableBytes': 3 * gb,
        };
      });

      final reading = await const PlatformMemoryProbe().read();
      expect(reading.totalBytes, 8 * gb);
      expect(reading.availableBytes, 3 * gb);
      expect(reading.tier, ResidencyTier.coResident);
    });

    test('a missing channel assumes the most restrictive tier', () async {
      // No handler registered — a desktop test host, or a platform build that
      // has not been rebuilt since the channel was added.
      final reading = await const PlatformMemoryProbe().read();
      expect(reading.tier, ResidencyTier.none);
      expect(reading.fits(const ModelMemoryEstimate.resident(1)), isFalse);
    });

    test('a throwing channel does not propagate into a recording', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'boom');
      });

      final reading = await const PlatformMemoryProbe().read();
      expect(reading.tier, ResidencyTier.none);
    });

    test('a malformed payload is treated as no answer', () async {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => <String, Object?>{'totalBytes': 0},
      );

      final reading = await const PlatformMemoryProbe().read();
      expect(reading.tier, ResidencyTier.none);
    });
  });

  group('PlatformGraphicsMemoryReader', () {
    const channel = MethodChannel('dev.flocs.minute/memory');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('reads what the GPU holds', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'graphics');
        return 2 * gb;
      });
      expect(await const PlatformGraphicsMemoryReader().read(), 2 * gb);
    });

    test('is unknown, not zero, where nothing answers', () async {
      expect(await const PlatformGraphicsMemoryReader().read(), isNull);

      messenger.setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: 'boom'),
      );
      expect(await const PlatformGraphicsMemoryReader().read(), isNull);
    });
  });

  group('the size on the box', () {
    test('a device reads as the phone its owner bought', () {
      // The reference S23, exactly as it reports itself. "7 GB" appears
      // nowhere on the phone and reads as something being wrong with it.
      expect(nominalRamGb(7242452 * 1024), 8);
      expect(nominalRamGb((11.2 * gb).round()), 12);
      expect(nominalRamGb((5.5 * gb).round()), 6);
      expect(nominalRamGb(6 * gb), 6);
    });

    test('a catalog floor reads as the phone that clears it', () {
      // The 12 GB floor is 10.8 GB reported; rounding it said "11 GB".
      expect(nominalFloorGb(68 * gb ~/ 10), 8);
      expect(nominalFloorGb(108 * gb ~/ 10), 12);
      expect(nominalFloorGb(148 * gb ~/ 10), 16);
      // The older flat floors, written in reported bytes.
      expect(nominalFloorGb(4 * gb), 6);
      expect(nominalFloorGb(5 * gb), 8);
    });
  });
}
