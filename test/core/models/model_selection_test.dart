/// Which model fills which job, and whether the user's answer wins.
///
/// The behaviour under test is a reversal, and the reversal is the point.
/// Selection used to be entirely implicit: the largest downloaded model whose
/// RAM floor the device cleared. That is still the *default*, and the first
/// group here pins it byte-for-byte — a refactor that changed it silently would
/// change what every existing install transcribes and summarises with.
///
/// What is new is that a user can say otherwise, including saying something the
/// RAM floor would not have chosen. The floor is a recommendation about a
/// phone, not a permission; `InferenceScheduler.reserve` is the thing that
/// actually refuses, and it re-probes free memory rather than trusting a
/// constant.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_registry.dart';
import 'package:minute/core/models/model_selection.dart';
import 'package:minute/core/settings/preferences.dart';

const int gb = 1 << 30;

/// A catalog entry as the registry would report it.
ModelStatus present(ModelSpec spec, {int? deviceRamBytes}) => ModelStatus(
  spec: spec,
  state: ModelState.verified,
  bytesOnDisk: spec.totalBytes,
  availableOnThisDevice:
      spec.minRamBytes == null ||
      deviceRamBytes == null ||
      deviceRamBytes >= spec.minRamBytes!,
);

ModelStatus absent(ModelSpec spec) =>
    ModelStatus(spec: spec, state: ModelState.absent, bytesOnDisk: 0);

void main() {
  group('Automatic reproduces the historical behaviour exactly', () {
    test('largest downloaded that clears the floor wins', () {
      final selection = selectModel(
        role: ModelRole.cleanup,
        choice: const AutomaticChoice(),
        statuses: [present(lfm25_1_2b), present(gemma4E2b)],
        totalRamBytes: 8 * gb,
        languageCode: 'en',
      );

      expect(selection.spec?.id, gemma4E2b.id);
      expect(selection.origin, SelectionOrigin.automatic);
      expect(selection.warning, isNull);
      expect(selection.isUserPinned, isFalse);
    });

    test('a model above the floor is skipped, not offered', () {
      // The 6 GB phone. Gemma 4 E2B is downloaded and unusable here; picking it would
      // be the pre-fix bug in reverse.
      final selection = selectModel(
        role: ModelRole.cleanup,
        choice: const AutomaticChoice(),
        statuses: [present(lfm25_1_2b), present(gemma4E2b)],
        totalRamBytes: 6 * gb,
        languageCode: 'en',
      );

      expect(selection.spec?.id, lfm25_1_2b.id);
      expect(selection.warning, isNull);
    });

    test('capability without the file is not an answer', () {
      // The bug `llm_selection_test.dart` was written for, restated at the
      // layer that now owns the decision: an 8 GB phone with only the small
      // model on disk gets that, never the one it could theoretically run.
      final selection = selectModel(
        role: ModelRole.cleanup,
        choice: const AutomaticChoice(),
        statuses: [present(lfm25_1_2b), absent(gemma4E2b)],
        totalRamBytes: 8 * gb,
        languageCode: 'en',
      );

      expect(selection.spec?.id, lfm25_1_2b.id);
    });

    test('nothing downloaded is null, not a throw', () {
      final selection = selectModel(
        role: ModelRole.cleanup,
        choice: const AutomaticChoice(),
        statuses: [absent(lfm25_1_2b), absent(gemma4E2b)],
        totalRamBytes: 8 * gb,
        languageCode: 'en',
      );

      expect(selection.spec, isNull);
      expect(selection.origin, SelectionOrigin.automatic);
    });

    test('a 4 GB phone gets no local LLM', () {
      final selection = selectModel(
        role: ModelRole.cleanup,
        choice: const AutomaticChoice(),
        statuses: [present(lfm25_1_2b), present(gemma4E2b)],
        totalRamBytes: 4 * gb,
        languageCode: 'en',
      );

      expect(selection.spec, isNull);
    });
  });

  group('A pin wins, including over the RAM floor', () {
    test('picking smaller than Automatic would is honoured silently', () {
      // The Galaxy S23 case. 8 GB clears the co-resident threshold, so
      // Automatic hands it a 2.5 GB model that contends with the recogniser.
      // Choosing the smaller one is not a workaround, it is the feature.
      final selection = selectModel(
        role: ModelRole.cleanup,
        choice: const PinnedChoice('lfm2.5-1.2b-instruct-int4-litert'),
        statuses: [present(lfm25_1_2b), present(gemma4E2b)],
        totalRamBytes: 8 * gb,
        languageCode: 'en',
      );

      expect(selection.spec?.id, lfm25_1_2b.id);
      expect(selection.origin, SelectionOrigin.pinned);
      expect(selection.warning, isNull, reason: 'nothing to warn about');
      expect(selection.isUserPinned, isTrue);
    });

    test('picking heavier than the floor is allowed, and said out loud', () {
      final selection = selectModel(
        role: ModelRole.cleanup,
        choice: const PinnedChoice('gemma-4-e2b-it-litert'),
        statuses: [present(lfm25_1_2b), present(gemma4E2b)],
        totalRamBytes: 6 * gb,
        languageCode: 'en',
      );

      // Both halves matter. Returning the spec without the warning would be
      // dishonest; returning the warning without the spec would be the hard
      // block this change exists to remove.
      expect(selection.spec?.id, gemma4E2b.id);
      expect(selection.origin, SelectionOrigin.pinned);
      expect(selection.warning, SelectionWarning.aboveTier);
      expect(selection.isUserPinned, isTrue);
    });

    test('a pin survives a device the tier would refuse outright', () {
      // 4 GB. Automatic returns null here and always will; the pin does not,
      // because the refusal that matters comes from a real memory probe at
      // load time rather than from a table of thresholds.
      final selection = selectModel(
        role: ModelRole.cleanup,
        choice: const PinnedChoice('lfm2.5-1.2b-instruct-int4-litert'),
        statuses: [present(lfm25_1_2b)],
        totalRamBytes: 4 * gb,
        languageCode: 'en',
      );

      expect(selection.spec?.id, lfm25_1_2b.id);
      expect(selection.warning, SelectionWarning.aboveTier);
    });
  });

  group('A pin that cannot be honoured says so', () {
    test('a deleted model falls back and reports the fallback', () {
      final selection = selectModel(
        role: ModelRole.cleanup,
        choice: const PinnedChoice('gemma-4-e2b-it-litert'),
        statuses: [present(lfm25_1_2b), absent(gemma4E2b)],
        totalRamBytes: 8 * gb,
        languageCode: 'en',
      );

      expect(selection.spec?.id, lfm25_1_2b.id);
      expect(selection.origin, SelectionOrigin.fellBackFromMissingPin);
      expect(selection.warning, SelectionWarning.pinnedModelMissing);
      // Not a user pin any more: the scheduler must not treat an inherited
      // fallback as a deliberate request to try something oversized.
      expect(selection.isUserPinned, isFalse);
    });

    test('a model dropped from a later build falls back the same way', () {
      final selection = selectModel(
        role: ModelRole.cleanup,
        choice: const PinnedChoice('a-model-this-build-never-heard-of'),
        statuses: [present(lfm25_1_2b)],
        totalRamBytes: 8 * gb,
        languageCode: 'en',
      );

      expect(selection.spec?.id, lfm25_1_2b.id);
      expect(selection.warning, SelectionWarning.pinnedModelMissing);
    });

    test('a partial download is not present enough to pin to', () {
      final selection = selectModel(
        role: ModelRole.cleanup,
        choice: const PinnedChoice('gemma-4-e2b-it-litert'),
        statuses: [
          present(lfm25_1_2b),
          const ModelStatus(
            spec: gemma4E2b,
            state: ModelState.downloading,
            bytesOnDisk: 900 << 20,
          ),
        ],
        totalRamBytes: 8 * gb,
        languageCode: 'en',
      );

      expect(selection.spec?.id, lfm25_1_2b.id);
      expect(selection.warning, SelectionWarning.pinnedModelMissing);
    });

    test('a fallback with nothing to fall back to is null, and still says why',
        () {
      final selection = selectModel(
        role: ModelRole.cleanup,
        choice: const PinnedChoice('gemma-4-e2b-it-litert'),
        statuses: [absent(lfm25_1_2b), absent(gemma4E2b)],
        totalRamBytes: 8 * gb,
        languageCode: 'en',
      );

      expect(selection.spec, isNull);
      expect(selection.warning, SelectionWarning.pinnedModelMissing);
    });
  });

  group('A phone that still has the old engine\'s files', () {
    test('Automatic never chooses one', () {
      final selection = selectModel(
        role: ModelRole.summary,
        choice: const AutomaticChoice(),
        statuses: [present(gemma4E2bQ4), present(lfm25_1_2b)],
        totalRamBytes: 8 * gb,
        languageCode: 'en',
      );
      // The retired file is the larger one, and size is how Automatic ranks.
      expect(gemma4E2bQ4.totalBytes, greaterThan(lfm25_1_2b.totalBytes));
      expect(selection.spec, lfm25_1_2b);
      expect(selection.warning, isNull);
    });

    test('with nothing else on the phone there is no model, and no error', () {
      final selection = selectModel(
        role: ModelRole.summary,
        choice: const AutomaticChoice(),
        statuses: [present(gemma4E2bQ4), absent(gemma4E2b)],
        totalRamBytes: 8 * gb,
        languageCode: 'en',
      );
      expect(selection.spec, isNull);
    });

    test('a pin to every one of them falls back and says why', () {
      for (final spec in retiredLlmCatalog) {
        final selection = selectModel(
          role: ModelRole.agent,
          choice: PinnedChoice(spec.id),
          statuses: [present(spec), present(gemma4E2b)],
          totalRamBytes: 8 * gb,
          languageCode: 'en',
        );
        expect(selection.spec, gemma4E2b, reason: spec.id);
        expect(selection.warning, SelectionWarning.pinnedModelRetired);
        expect(selection.isUserPinned, isFalse);
      }
    });
  });

  group('Roles only see their own kind', () {
    test('an LLM role never selects a speech model, or the reverse', () {
      final everything = [
        present(sileroVad),
        present(senseVoiceSmallInt8),
        present(camPlusPlusZhEn),
        present(lfm25_1_2b),
      ];

      expect(
        selectModel(
          role: ModelRole.cleanup,
          choice: const AutomaticChoice(),
          statuses: everything,
          totalRamBytes: 8 * gb,
          languageCode: 'en',
        ).spec?.id,
        lfm25_1_2b.id,
      );
      expect(
        selectModel(
          role: ModelRole.asr,
          choice: const AutomaticChoice(),
          statuses: everything,
          totalRamBytes: 8 * gb,
          languageCode: 'en',
        ).spec?.id,
        senseVoiceSmallInt8.id,
      );
      expect(
        selectModel(
          role: ModelRole.speakerEmbedding,
          choice: const AutomaticChoice(),
          statuses: everything,
          totalRamBytes: 8 * gb,
          languageCode: 'en',
        ).spec?.id,
        camPlusPlusZhEn.id,
      );
    });

    test('pinning across kinds is refused like any other missing model', () {
      // Not a crash and not a silent success: asking the cleanup role for a
      // speech model is the same shape of mistake as asking for a deleted one.
      final selection = selectModel(
        role: ModelRole.cleanup,
        choice: PinnedChoice(senseVoiceSmallInt8.id),
        statuses: [present(senseVoiceSmallInt8), present(lfm25_1_2b)],
        totalRamBytes: 8 * gb,
        languageCode: 'en',
      );

      expect(selection.spec?.id, lfm25_1_2b.id);
      expect(selection.warning, SelectionWarning.pinnedModelMissing);
    });

    test('every role maps to a distinct preference key', () {
      final keys = ModelRole.values.map((r) => r.preferenceKey).toList();
      expect(keys.toSet(), hasLength(keys.length));
      for (final key in keys) {
        expect(PreferenceKey.all, contains(key));
      }
    });
  });

  group('Speech goes by the language spoken', () {
    ModelSpec? automatic(
      List<ModelSpec> downloaded,
      String? languageCode, {
      int totalRamBytes = 8 * gb,
    }) => selectModel(
      role: ModelRole.asr,
      choice: const AutomaticChoice(),
      statuses: [for (final spec in downloaded) present(spec)],
      totalRamBytes: totalRamBytes,
      languageCode: languageCode,
    ).spec;

    test('of two downloaded, the one for the language', () {
      const both = [senseVoiceSmallInt8, parakeetTdt06bUltraInt8];
      expect(automatic(both, 'ja'), senseVoiceSmallInt8);
      expect(automatic(both, 'hu'), parakeetTdt06bUltraInt8);
      expect(automatic(both, null), parakeetTdt06bUltraInt8);
    });

    test('a larger model that does not know the language loses', () {
      // Largest-first gave a Japanese speaker the English-only model.
      expect(
        moonshineBaseEnInt8.totalBytes,
        greaterThan(senseVoiceSmallInt8.totalBytes),
      );
      expect(
        automatic([moonshineBaseEnInt8, senseVoiceSmallInt8], 'ja'),
        senseVoiceSmallInt8,
      );
    });

    test('the default wins over a larger model that also covers it', () {
      expect(
        automatic([qwen3Asr06bInt8, parakeetTdt06bUltraInt8], 'en'),
        parakeetTdt06bUltraInt8,
      );
    });

    test('without the default, the largest that covers the language', () {
      expect(
        automatic([
          moonshineBaseEnInt8,
          whisperBaseInt8,
          dolphinSmallCtcMultiLangInt8,
        ], 'vi'),
        dolphinSmallCtcMultiLangInt8,
      );
    });

    test('when none covers it, the largest: something has to transcribe', () {
      expect(
        automatic([moonshineTinyEnInt8, moonshineBaseEnInt8], 'ja'),
        moonshineBaseEnInt8,
      );
    });

    test('a model below its memory floor is not used for its language', () {
      expect(
        automatic(
          [senseVoiceSmallInt8, parakeetTdt06bUltraInt8],
          'hu',
          totalRamBytes: 4 * gb,
        ),
        senseVoiceSmallInt8,
      );
    });

    test('the retired SenseVoice is never picked, even alone', () {
      expect(automatic([senseVoiceSmallInt8Sept2025], 'en'), isNull);
      expect(automatic([senseVoiceSmallInt8Sept2025], 'zh'), isNull);
    });

    test('the retired Parakeet is never picked either', () {
      for (final code in ['en', 'pl', 'hu']) {
        expect(automatic([parakeetTdt06bV3Int8], code), isNull, reason: code);
        expect(
          automatic([parakeetTdt06bV3Int8, whisperBaseInt8], code),
          whisperBaseInt8,
          reason: code,
        );
        expect(
          automatic([parakeetTdt06bV3Int8, parakeetTdt06bUltraInt8], code),
          parakeetTdt06bUltraInt8,
          reason: code,
        );
      }
    });

    test('Polish and Hungarian do not go to Qwen3-ASR for its size', () {
      for (final code in ['pl', 'hu']) {
        expect(
          automatic([qwen3Asr06bInt8, whisperSmallInt8], code),
          whisperSmallInt8,
          reason: code,
        );
      }
    });

    test('a pin to a retired model falls back and says why', () {
      final selection = selectModel(
        role: ModelRole.asr,
        choice: PinnedChoice(senseVoiceSmallInt8Sept2025.id),
        statuses: [
          present(senseVoiceSmallInt8Sept2025),
          present(moonshineTinyEnInt8),
        ],
        totalRamBytes: 8 * gb,
        languageCode: 'en',
      );
      expect(selection.spec, moonshineTinyEnInt8);
      expect(selection.warning, SelectionWarning.pinnedModelRetired);
    });
  });

  group('asrToFetch', () {
    ModelSpec fetch(ModelChoice choice) =>
        asrToFetch(choice: choice, languageCode: 'en', totalRamBytes: 8 * gb);

    test('is the pin when this build still offers it', () {
      expect(fetch(PinnedChoice(whisperBaseInt8.id)), whisperBaseInt8);
    });

    test('is the default for a retired, unknown or non-speech pin', () {
      for (final id in [
        senseVoiceSmallInt8Sept2025.id,
        parakeetTdt06bV3Int8.id,
        'no-such-model',
        gemma4E2b.id,
      ]) {
        expect(fetch(PinnedChoice(id)), parakeetTdt06bUltraInt8, reason: id);
      }
      expect(fetch(const AutomaticChoice()), parakeetTdt06bUltraInt8);
    });
  });

  group('Speakers', () {
    test('Automatic keeps the default even when a bigger model arrives', () {
      // TitaNet is the larger file. Largest-first would move every voice to a
      // model that knows none of them because a download finished.
      expect(titaNetSmall.totalBytes, greaterThan(camPlusPlusZhEn.totalBytes));
      final selection = selectModel(
        role: ModelRole.speakerEmbedding,
        choice: const AutomaticChoice(),
        statuses: [present(camPlusPlusZhEn), present(titaNetSmall)],
        totalRamBytes: 8 * gb,
        languageCode: 'en',
      );
      expect(selection.spec, camPlusPlusZhEn);
    });

    test('Automatic uses the other model when it is the only one here', () {
      final selection = selectModel(
        role: ModelRole.speakerEmbedding,
        choice: const AutomaticChoice(),
        statuses: [absent(camPlusPlusZhEn), present(titaNetSmall)],
        totalRamBytes: 8 * gb,
        languageCode: 'en',
      );
      expect(selection.spec, titaNetSmall);
    });

    test('a retired model on the phone is never chosen by Automatic', () {
      final selection = selectModel(
        role: ModelRole.speakerEmbedding,
        choice: const AutomaticChoice(),
        statuses: [present(camPlusPlusVoxCeleb), absent(camPlusPlusZhEn)],
        totalRamBytes: 8 * gb,
        languageCode: 'en',
      );
      expect(selection.spec, isNull);
    });

    test('a pin to a retired model falls back and says why', () {
      final selection = selectModel(
        role: ModelRole.speakerEmbedding,
        choice: PinnedChoice(camPlusPlusVoxCeleb.id),
        statuses: [present(camPlusPlusVoxCeleb), present(camPlusPlusZhEn)],
        totalRamBytes: 8 * gb,
        languageCode: 'en',
      );
      expect(selection.spec, camPlusPlusZhEn);
      expect(selection.warning, SelectionWarning.pinnedModelRetired);
      expect(selection.isUserPinned, isFalse);
    });
  });
}
