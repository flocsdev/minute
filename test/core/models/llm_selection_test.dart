/// Which cleanup model the app actually loads.
///
/// The bug this pins: selection used to answer "the best model this device
/// could run" when the question was "the best model that is here". On an 8 GB
/// phone that returned the large model, so a user who had downloaded the small
/// one got a `modelMissing` failure — and because cleanup fails silently by design, the
/// app simply did nothing. Two different questions, and only one of them is
/// about the filesystem.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';

const int gb = 1 << 30;

void main() {
  group('defaultLlmFor', () {
    // What phones report, never the figure on the box: nominal minus what the
    // kernel and the GPU carve out. A Galaxy S23 is sold as 8 GB.
    const s23 = 7242452 * 1024;

    test('an 8 GB phone is offered Gemma 4 E2B', () {
      expect(defaultLlmFor(s23)?.id, gemma4E2b.id);
      expect(defaultLlmFor(8 * gb)?.id, gemma4E2b.id);
    });

    test('a 6 GB phone is offered LFM2.5 1.2B', () {
      expect(defaultLlmFor((5.4 * gb).round())?.id, lfm25_1_2b.id);
      expect(defaultLlmFor(6 * gb)?.id, lfm25_1_2b.id);
    });

    test('below that there is none', () {
      expect(defaultLlmFor((3.7 * gb).round()), isNull);
      expect(defaultLlmFor(3 * gb), isNull);
    });

    test('a 12 GB phone still gets the measured model', () {
      // E4B runs there and is listed; nobody has measured it, so nobody is
      // told to fetch it.
      final twelve = (11.2 * gb).round();
      expect(gemma4E4b.minRamBytes, lessThanOrEqualTo(twelve));
      expect(defaultLlmFor(twelve)?.id, gemma4E2b.id);
    });

    test('never suggests a model kept out of the ladder', () {
      final unoffered = {
        for (final spec in llmCatalog)
          if (!spec.offeredByDefault) spec.id,
      };
      expect(unoffered, isNotEmpty);
      for (var ram = 3 * gb; ram <= 32 * gb; ram += gb ~/ 4) {
        expect(
          unoffered,
          isNot(contains(defaultLlmFor(ram)?.id)),
          reason: '${ram / gb} GB',
        );
      }
    });

    test('is about capability, never about what is downloaded', () {
      // Deliberately stated as a test: this function has no filesystem access
      // and must never grow any. `activeLlmSpecProvider` is what asks the disk.
      expect(defaultLlmFor(8 * gb)?.id, isNot(lfm25_1_2b.id));
    });
  });

  group('catalog integrity', () {
    test('every LLM entry is one file with a real size, hash and pin', () {
      for (final spec in llmCatalog) {
        expect(spec.kind, ModelKind.llm, reason: spec.id);
        expect(spec.isRetired, isFalse, reason: spec.id);
        expect(spec.assets, hasLength(1), reason: spec.id);
        expect(spec.primary.fileName, endsWith('.litertlm'), reason: spec.id);
        expect(spec.primary.expectedBytes, greaterThan(500 << 20),
            reason: spec.id);
        // Lowercase hex, 64 chars — what the streaming verifier compares to.
        expect(
          spec.primary.expectedSha256,
          matches(RegExp(r'^[0-9a-f]{64}$')),
          reason: spec.id,
        );
        // A commit, not a branch: a branch moves and the hash does not.
        expect(
          spec.primary.url,
          matches(RegExp(r'/resolve/[0-9a-f]{40}/')),
          reason: spec.id,
        );
      }
    });

    test('every LLM entry says what the engine and the scheduler need', () {
      for (final spec in llmCatalog) {
        expect(spec.llmBackend, isNotNull, reason: spec.id);
        expect(spec.llmFamily, isNotNull, reason: spec.id);
        expect(spec.llmFootprint, isNotNull, reason: spec.id);
        expect(spec.minRamBytes, isNotNull, reason: spec.id);
      }
    });

    test('only a measured model is suggested', () {
      for (final spec in llmCatalog) {
        if (!spec.offeredByDefault) continue;
        expect(spec.llmFootprint?.measuredOn, isNotNull, reason: spec.id);
      }
      expect(gemma4E4b.llmFootprint?.measuredOn, isNull);
    });

    test('model ids and file names are unique, retired ones included', () {
      final ids = [for (final spec in modelCatalog) spec.id];
      expect(ids.toSet(), hasLength(ids.length));
      final files = [
        for (final spec in [...llmCatalog, ...retiredLlmCatalog])
          spec.primary.fileName,
      ];
      expect(files.toSet(), hasLength(files.length));
    });

    test('is ordered smallest first, which is what reversed selection assumes',
        () {
      for (var i = 1; i < llmCatalog.length; i++) {
        expect(
          llmCatalog[i].totalBytes,
          greaterThan(llmCatalog[i - 1].totalBytes),
        );
      }
    });
  });

  group('retired models', () {
    test('every GGUF is one: named, sized and resolvable, never runnable', () {
      expect(retiredLlmCatalog, hasLength(14));
      for (final spec in retiredLlmCatalog) {
        expect(spec.isRetired, isTrue, reason: spec.id);
        expect(spec.primary.fileName, endsWith('.gguf'), reason: spec.id);
        expect(spec.llmBackend, isNull, reason: spec.id);
        // A recording that names one still resolves, and so does its file.
        expect(catalogSpecFor(spec.id), same(spec));
        expect(modelCatalog, contains(spec));
        expect(llmCatalog, isNot(contains(spec)));
      }
    });
  });

  group('the RAM floors are stated in the units they are compared against', () {
    // `minRamBytes` is compared against what the memory probe *reports*, and a
    // phone sold as "8 GB" reports about 7.3 once the kernel and the GPU have
    // taken their carve-outs. A floor written as a flat `8 * gb` is therefore
    // satisfied by no 8 GB device that exists — it silently means "12 GB".
    //
    // Gemma 4 E2B shipped that way: Google's on-device model, gated off every
    // device in its target class, on a Galaxy S23 with room to spare. Nothing
    // failed and nothing logged; the model simply never appeared as selectable.

    /// What a real Galaxy S23 reports: `MemTotal: 7242452 kB`.
    ///
    /// Measured off the device rather than derived from "8 GB", because the
    /// gap between those two numbers is the bug this group exists for.
    const int supportedDeviceBytes = 7242452 * 1024;

    test('every model meant for the supported device is reachable on it', () {
      // The dead zone: a floor above what a nominal 8 GB phone reports but
      // below what a 12 GB one does. Anything landing here was written in
      // marketing gigabytes and excludes exactly the hardware it targets.
      const twelveGbReports = 108 * (1 << 30) ~/ 10;

      for (final spec in llmCatalog) {
        final floor = spec.minRamBytes;
        if (floor == null) continue;
        final inDeadZone =
            floor > supportedDeviceBytes && floor < twelveGbReports;
        expect(
          inDeadZone,
          isFalse,
          reason:
              '${spec.id} has a floor of $floor bytes, which no 8 GB device '
              'reports and every 12 GB device clears — almost certainly a '
              'nominal figure used where a reported one belongs',
        );
      }
    });

    test('the reference device clears its own supported floor', () {
      // It did not. `supportedDeviceFloorGb` was 7.2 against a real S23's
      // 6.91, so `tierFor` demoted the one phone the app is built for out of
      // the tier its own documentation calls the supported configuration.
      expect(tierFor(supportedDeviceBytes), ResidencyTier.coResident);
    });

    test('Gemma 4 E2B is selectable on a Galaxy S23', () {
      // The regression itself, named after the device it was reported on.
      expect(gemma4E2b.minRamBytes, lessThanOrEqualTo(supportedDeviceBytes));
    });

    test('Gemma 4 E4B is out of its reach, which is deliberate', () {
      expect(gemma4E4b.minRamBytes, greaterThan(supportedDeviceBytes));
    });
  });
}
