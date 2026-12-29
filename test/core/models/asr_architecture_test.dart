/// The catalog describes loadable models, or it does not ship.
///
/// Every failure here is a build-time mistake that would otherwise surface as a
/// user watching a 639 MB download finish and then fail to load. The catalog is
/// const data, so all of it is checkable without a device, a network, or a
/// single byte on disk.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/models/model_catalog.dart';

/// Lowercase hex, 64 chars — what the streaming verifier compares against.
final _sha256 = RegExp(r'^[0-9a-f]{64}$');

void main() {
  group('every ASR entry can be loaded', () {
    test('declares an architecture', () {
      for (final spec in modelCatalog) {
        if (spec.kind != ModelKind.asr &&
            spec.kind != ModelKind.asrStreaming) {
          continue;
        }
        expect(spec.architecture, isNotNull, reason: spec.id);
      }
    });

    test('satisfies its architecture\'s required roles, exactly once', () {
      for (final spec in asrCatalog) {
        final required = requiredAsrAssets[spec.architecture!]!;
        final roles = spec.assets.map((a) => a.role).toList();

        for (final role in required) {
          expect(
            roles.where((r) => r == role),
            hasLength(1),
            reason: '${spec.id} must declare exactly one ${role.name}',
          );
        }
        // No spare files. An asset with no role is downloaded, counted toward
        // the size the user is quoted, and then never passed to anything.
        expect(
          roles.whereType<AsrAssetRole>().toSet(),
          required,
          reason: '${spec.id} declares roles its architecture does not use',
        );
        expect(
          roles.contains(null),
          isFalse,
          reason: '${spec.id} has an asset with no role',
        );
      }
    });

    test('every architecture in the enum has a required-role set', () {
      // Adding an architecture without its role set makes the lookup in the
      // test above throw rather than fail, which reads as a broken test rather
      // than an incomplete catalog.
      for (final architecture in AsrArchitecture.values) {
        expect(requiredAsrAssets[architecture], isNotNull,
            reason: architecture.name);
      }
    });

    test('non-ASR assets carry no role', () {
      for (final spec in modelCatalog) {
        if (spec.kind == ModelKind.asr || spec.kind == ModelKind.asrStreaming) {
          continue;
        }
        for (final asset in spec.assets) {
          expect(asset.role, isNull, reason: '${spec.id}/${asset.fileName}');
        }
        expect(spec.architecture, isNull, reason: spec.id);
      }
    });
  });

  group('every entry can be verified', () {
    test('real byte counts and real hashes, never a placeholder', () {
      for (final spec in modelCatalog) {
        for (final asset in spec.assets) {
          final where = '${spec.id}/${asset.fileName}';
          expect(asset.expectedBytes, greaterThan(1024), reason: where);
          expect(asset.expectedSha256, matches(_sha256), reason: where);
          // The shapes a hand-written placeholder takes.
          expect(
            asset.expectedSha256,
            isNot(anyOf('0' * 64, 'deadbeef' * 8, 'f' * 64)),
            reason: where,
          );
          expect(asset.url, startsWith('https://'), reason: where);
          // Not `endsWith(fileName)`: pyannote's remote file is called
          // `model.int8.onnx` and is saved under a name that says which model
          // it is, because two entries would otherwise collide by filename.
          expect(
            asset.url,
            anyOf(
              endsWith('.onnx'),
              // Moonshine v2 ships ONNX Runtime's own format; Qwen3-ASR's
              // tokenizer is Hugging Face JSON.
              endsWith('.ort'),
              endsWith('.json'),
              endsWith('.txt'),
              endsWith('.gguf'),
              endsWith('.litertlm'),
            ),
            reason: where,
          );
        }
      }
    });

    test('every Hugging Face URL names a commit, never a branch', () {
      // `main` moves. An upstream re-upload changed a file by one byte, and
      // every download of that model failed its checksum from then on.
      final pinned = RegExp(
        r'^https://huggingface\.co/[^/]+/[^/]+/resolve/[0-9a-f]{40}/.+$',
      );
      for (final spec in modelCatalog) {
        for (final asset in spec.assets) {
          final where = '${spec.id}/${asset.fileName}';
          expect(asset.url, isNot(contains('/resolve/main/')), reason: where);
          if (Uri.parse(asset.url).host == 'huggingface.co') {
            expect(asset.url, matches(pinned), reason: where);
          }
        }
      }
    });

    test('no two entries share an id', () {
      final ids = modelCatalog.map((s) => s.id).toList();
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('no entry declares the same file twice', () {
      for (final spec in modelCatalog) {
        final names = spec.assets.map((a) => a.fileName).toList();
        expect(names.toSet(), hasLength(names.length), reason: spec.id);
      }
    });
  });

  group('the speech catalog spans what this app records', () {
    test('every speech model is in asrCatalog and in modelCatalog', () {
      for (final spec in asrCatalog) {
        expect(spec.kind, ModelKind.asr, reason: spec.id);
        expect(modelCatalog, contains(spec), reason: spec.id);
      }
      final asrInCatalog =
          modelCatalog.where((s) => s.kind == ModelKind.asr).toList();
      expect(asrCatalog, unorderedEquals(asrInCatalog));
    });

    test('smallest first, so the picker reads as a ladder', () {
      for (var i = 1; i < asrCatalog.length; i++) {
        expect(
          asrCatalog[i].totalBytes,
          greaterThan(asrCatalog[i - 1].totalBytes),
          reason: '${asrCatalog[i].id} vs ${asrCatalog[i - 1].id}',
        );
      }
    });

    test('SenseVoice is the CJK path', () {
      expect(
        senseVoiceSmallInt8.languages,
        containsAll(['zh', 'yue', 'ja', 'ko']),
      );
      expect(senseVoiceSmallInt8.useInverseTextNormalization, isTrue);
    });

    test('the export that garbled English is listed, and only to delete', () {
      // The id a phone has on disk and its recordings name. It may not change.
      expect(
        catalogSpecFor('sensevoice-small-int8-2025-09-09'),
        senseVoiceSmallInt8Sept2025,
      );
      expect(senseVoiceSmallInt8Sept2025.isRetired, isTrue);
      expect(senseVoiceSmallInt8.isRetired, isFalse);
      // Two rows on one screen: the names have to differ.
      expect(
        senseVoiceSmallInt8Sept2025.displayName,
        isNot(senseVoiceSmallInt8.displayName),
      );
    });

    test('the Parakeet that invented English is listed, and only to delete', () {
      expect(
        catalogSpecFor('parakeet-tdt-0.6b-v3-int8'),
        parakeetTdt06bV3Int8,
      );
      expect(parakeetTdt06bV3Int8.isRetired, isTrue);
      expect(parakeetTdt06bUltraInt8.isRetired, isFalse);
      expect(
        parakeetTdt06bV3Int8.displayName,
        isNot(parakeetTdt06bUltraInt8.displayName),
      );
    });

    test('Qwen3-ASR does not claim the languages it was measured to fail', () {
      expect(qwen3Asr06bInt8.covers('pl'), isFalse);
      expect(qwen3Asr06bInt8.covers('hu'), isFalse);
      expect(qwen3Asr06bInt8.covers('en'), isTrue);
      expect(
        qwen3Asr06bInt8.subtitle,
        startsWith('${qwen3Asr06bInt8.languages.length} languages'),
      );
    });

    test('Parakeet covers the European languages SenseVoice does not', () {
      // The reason this model was added. Hungarian is the specific case that
      // drove it; the rest of the list is what came with it.
      expect(parakeetTdt06bUltraInt8.languages, contains('hu'));
      expect(parakeetTdt06bUltraInt8.languages, contains('de'));
      expect(parakeetTdt06bUltraInt8.languages.length, greaterThanOrEqualTo(24));
      expect(senseVoiceSmallInt8.languages, isNot(contains('hu')));
      // It writes digits and punctuation without being asked, so there is no
      // switch to set.
      expect(parakeetTdt06bUltraInt8.useInverseTextNormalization, isFalse);
    });

    test('Moonshine is the option a 4 GB phone has', () {
      expect(moonshineTinyEnInt8.minRamBytes, isNull);
      expect(moonshineTinyEnInt8.totalBytes, lessThan(200 << 20));
    });

    test('Dolphin covers the Asian languages the others do not', () {
      expect(dolphinSmallCtcMultiLangInt8.languages, contains('vi'));
      expect(dolphinSmallCtcMultiLangInt8.languages, contains('th'));
      expect(
        dolphinSmallCtcMultiLangInt8.languages.length,
        greaterThanOrEqualTo(40),
      );
      expect(senseVoiceSmallInt8.languages, isNot(contains('vi')));
      expect(parakeetTdt06bUltraInt8.languages, isNot(contains('th')));
      // CTC only, no autoregressive decoder — no memory floor needed.
      expect(dolphinSmallCtcMultiLangInt8.minRamBytes, isNull);
    });

    test('Moonshine Base and Whisper small are accuracy tiers, not gaps', () {
      // Same tokenizer as the tier below — Moonshine and Whisper's vocab
      // does not change across model sizes.
      expect(
        moonshineBaseEnInt8.assetFor(AsrAssetRole.tokens).expectedSha256,
        moonshineTinyEnInt8.assetFor(AsrAssetRole.tokens).expectedSha256,
      );
      expect(
        whisperSmallInt8.assetFor(AsrAssetRole.tokens).expectedSha256,
        whisperBaseInt8.assetFor(AsrAssetRole.tokens).expectedSha256,
      );
      expect(moonshineBaseEnInt8.totalBytes,
          greaterThan(moonshineTinyEnInt8.totalBytes));
      expect(whisperSmallInt8.totalBytes,
          greaterThan(whisperBaseInt8.totalBytes));
    });
  });

  group('defaultAsrFor', () {
    const gb = 1 << 30;
    ModelSpec on(int ramGb, String? languageCode) =>
        defaultAsrFor(languageCode: languageCode, totalRamBytes: ramGb * gb);

    test('Parakeet for a European language on a phone that fits it', () {
      for (final code in ['hu', 'pl', 'en']) {
        expect(on(8, code), parakeetTdt06bUltraInt8, reason: code);
      }
    });

    test('SenseVoice for English below the Parakeet floor', () {
      expect(on(4, 'en'), senseVoiceSmallInt8);
    });

    test('SenseVoice for Chinese, Cantonese, Japanese and Korean', () {
      for (final code in ['zh', 'yue', 'ja', 'ko']) {
        expect(on(8, code), senseVoiceSmallInt8, reason: code);
        expect(on(4, code), senseVoiceSmallInt8, reason: code);
      }
    });

    test('Whisper for the rest, the size the phone has room for', () {
      for (final code in ['ar', 'hi']) {
        expect(on(8, code), whisperSmallInt8, reason: code);
        expect(on(4, code), whisperBaseInt8, reason: code);
        // Below Whisper's floors, the one with none that knows the language.
        expect(on(3, code), dolphinSmallCtcMultiLangInt8, reason: code);
      }
      // Nothing covers Swahili on a phone this small.
      expect(on(3, 'sw'), senseVoiceSmallInt8);
      // European, but only Whisper fits the phone.
      expect(on(4, 'hu'), whisperBaseInt8);
    });

    test('no language named is read as English', () {
      expect(on(8, null), on(8, 'en'));
      expect(on(4, null), on(4, 'en'));
    });

    test('is never a retired model', () {
      for (final code in ['en', 'zh', 'ar', 'hu', null]) {
        for (final ram in [3, 4, 6, 8, 12]) {
          expect(on(ram, code).isRetired, isFalse, reason: '$code on $ram GB');
        }
      }
    });
  });

  group('the catalog spans phones the app does not run on yet', () {
    const s23 = 7242452 * 1024; // what the reference phone reports

    test('the flagship models are gated off the reference phone', () {
      for (final spec in [gemma4E4b]) {
        expect(spec.minRamBytes, greaterThan(s23), reason: spec.id);
      }
    });

    test('everything below the flagships fits the reference phone', () {
      for (final spec in [
        lfm25_1_2b,
        gemma4E2b,
        moonshineV2TinyEn,
        moonshineV2BaseEn,
        qwen3Asr06bInt8,
      ]) {
        expect(spec.minRamBytes ?? 0, lessThanOrEqualTo(s23), reason: spec.id);
      }
    });

    test('Moonshine v2 Tiny and Base share one tokenizer', () {
      expect(
        moonshineV2BaseEn.assetFor(AsrAssetRole.tokens).expectedSha256,
        moonshineV2TinyEn.assetFor(AsrAssetRole.tokens).expectedSha256,
      );
    });
  });

  group('speaker models carry their own calibration', () {
    test('a threshold and a width, never borrowed', () {
      // A threshold carried across a model swap is worse than none: it looks
      // calibrated and is not. `speakerAttributorProvider` refuses to attribute
      // rather than substituting a number, so a null here disables the feature
      // silently — catch it at build time instead.
      for (final spec in modelCatalog) {
        if (spec.kind != ModelKind.speakerEmbedding) continue;
        expect(spec.embeddingDim, isNotNull, reason: spec.id);
        // A retired model has no threshold on purpose: nothing may attribute
        // with it.
        if (spec.isRetired) {
          expect(spec.matchDistanceThreshold, isNull, reason: spec.id);
          expect(spec.turnSplitThreshold, isNull, reason: spec.id);
          continue;
        }
        expect(spec.matchDistanceThreshold, isNotNull, reason: spec.id);
        expect(spec.clusterThreshold, isNotNull, reason: spec.id);
        expect(spec.embeddingDim, isNotNull, reason: spec.id);
        expect(spec.embeddingDim, greaterThan(0), reason: spec.id);
        // A voice change within one utterance is a finer question than who
        // spoke in a meeting, and the meeting's threshold misses it. Null
        // would be allowed: it means not measured, and nothing is cut.
        expect(spec.turnSplitThreshold, isNotNull, reason: spec.id);
        expect(
          spec.turnSplitThreshold,
          lessThan(spec.clusterThreshold!),
          reason: spec.id,
        );
        // Loaded beside the recogniser, so it has to be asked for.
        expect(spec.turnSplitResidentBytes, isNotNull, reason: spec.id);
      }
    });

    test('and bring the segmentation model with them, as nothing else does', () {
      for (final spec in modelCatalog) {
        expect(
          companionsOf(spec),
          spec.kind == ModelKind.speakerEmbedding
              ? [pyannoteSegmentation]
              : isEmpty,
          reason: spec.id,
        );
      }
    });
  });
}
