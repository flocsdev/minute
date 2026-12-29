/// What the picker offers and what a delete would do, as plain functions over
/// the settings state.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_selection.dart';
import 'package:minute/core/settings/preferences.dart';
import 'package:minute/features/settings/settings_controller.dart';

import 'settings_fixtures.dart';

List<String> _ids(Iterable<ModelTile> tiles) => [
  for (final t in tiles) t.spec.id,
];

void main() {
  group('usableFor', () {
    test('is what is on the phone and runnable here', () {
      final state = settingsState(
        totalRamBytes: 6 * gb,
        statuses: [
          present(lfm25_1_2b),
          absent(lfm25_1_2b),
          present(gemma4E2b, available: false),
        ],
      );
      expect(_ids(state.usableFor(ModelRole.cleanup)), [lfm25_1_2b.id]);
    });

    test('keeps a too-large model the user already pinned', () {
      // A picker that cannot show the ticked option is lying about what is
      // selected.
      final state = settingsState(
        totalRamBytes: 6 * gb,
        statuses: [present(gemma4E2b, available: false)],
        choices: {ModelRole.cleanup: PinnedChoice(gemma4E2b.id)},
      );
      expect(_ids(state.usableFor(ModelRole.cleanup)), [gemma4E2b.id]);
    });
  });

  group('obtainableFor', () {
    test("leads with this phone's default, and leaves out what cannot run", () {
      final preferred = defaultLlmFor(6 * gb);
      expect(preferred, isNotNull);
      final state = settingsState(
        totalRamBytes: 6 * gb,
        statuses: [
          absent(lfm25_1_2b),
          if (preferred != null) absent(preferred),
          absent(gemma4E2b, available: false),
        ],
      );
      final offered = _ids(state.obtainableFor(ModelRole.cleanup));
      expect(offered.first, preferred?.id);
      expect(offered, isNot(contains(gemma4E2b.id)));
      expect(state.tooLargeFor(ModelRole.cleanup), 1);
    });

    test('leads with the speech model for the language', () {
      List<String> offered(String languageCode) => _ids(
        settingsState(
          languageCode: languageCode,
          statuses: [
            absent(whisperSmallInt8),
            absent(senseVoiceSmallInt8),
            absent(parakeetTdt06bUltraInt8),
            absent(qwen3Asr06bInt8),
          ],
        ).obtainableFor(ModelRole.asr),
      );
      expect(offered('en').first, parakeetTdt06bUltraInt8.id);
      expect(offered('ja').first, senseVoiceSmallInt8.id);
      expect(offered('ar').first, whisperSmallInt8.id);
    });

    test('never offers the retired SenseVoice, for download or for use', () {
      expect(
        settingsState(
          statuses: [absent(senseVoiceSmallInt8Sept2025)],
        ).obtainableFor(ModelRole.asr),
        isEmpty,
      );
      expect(
        settingsState(
          statuses: [present(senseVoiceSmallInt8Sept2025)],
        ).usableFor(ModelRole.asr),
        isEmpty,
      );
    });
  });

  group('asrRecordFetches', () {
    test('is the default for the language, or a pin still offered', () {
      expect(settingsState().asrRecordFetches, parakeetTdt06bUltraInt8);
      expect(
        settingsState(languageCode: 'ko').asrRecordFetches,
        senseVoiceSmallInt8,
      );
      expect(
        settingsState(
          choices: {ModelRole.asr: PinnedChoice(whisperBaseInt8.id)},
        ).asrRecordFetches,
        whisperBaseInt8,
      );
    });
  });

  group('afterDeleting', () {
    test('names what each job falls back to', () {
      final state = settingsState(
        statuses: [present(parakeetTdt06bUltraInt8), present(senseVoiceSmallInt8)],
      );
      expect(state.afterDeleting(parakeetTdt06bUltraInt8), {
        ModelRole.asr: senseVoiceSmallInt8,
      });
    });

    test('is null for a job nothing else can do', () {
      final state = settingsState(statuses: [present(lfm25_1_2b)]);
      final after = state.afterDeleting(lfm25_1_2b);
      expect(after.keys, containsAll([ModelRole.cleanup, ModelRole.summary]));
      expect(after.values, everyElement(isNull));
    });
  });

  test('rolesUsing leaves Ask out when it answers elsewhere', () {
    final state = settingsState(statuses: [present(lfm25_1_2b)]);
    expect(state.rolesUsing(lfm25_1_2b), contains(ModelRole.agent));
    expect(
      state.rolesUsing(lfm25_1_2b, asksOnDevice: false),
      isNot(contains(ModelRole.agent)),
    );
  });

  test('cleanup and summaries agree until one is pinned apart', () {
    expect(settingsState().cleanupMatchesSummary, isTrue);
    expect(
      settingsState(
        choices: {ModelRole.summary: PinnedChoice(gemma4E2b.id)},
      ).cleanupMatchesSummary,
      isFalse,
    );
  });
}
