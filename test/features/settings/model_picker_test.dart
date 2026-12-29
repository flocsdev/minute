/// The picker's job: say what this phone is doing for each job, and change it
/// from what the phone can actually use.
///
/// The claims under test (`docs/design/01-settings-revamp.md` §3.2–3.3):
///
/// - **The row leads with the model**, and says who picked it.
/// - **A heavier-than-rated pick is kept and stated.** The RAM floor is a
///   recommendation about a device, not a permission; what refuses a load is
///   `InferenceScheduler.reserve`.
/// - **The sheet offers what is on this phone, then what to get.** A model
///   this phone cannot run is counted, not listed. A model not downloaded is
///   fetched from the sheet, and is never selected behind the user's back.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/theme/tokens.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_selection.dart';
import 'package:minute/core/settings/preferences.dart';
import 'package:minute/features/settings/ui/models_screen.dart';
import 'package:minute/shared/formatters.dart';
import 'package:minute/shared/widgets/surfaces.dart';

import '../../support/readings.dart';
import 'settings_fixtures.dart';

/// The row for cleanup and summaries, while they agree.
Finder get _sharedRow => find.text('Cleanup and summaries');

Future<void> _openShared(WidgetTester tester) async {
  await tester.tap(_sharedRow);
  await tester.pumpAndSettle();
}

void main() {
  group('the row', () {
    testWidgets('names the model it resolved to, and that Minute picked it', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [present(lfm25_1_2b), absent(gemma4E2b)]),
      );

      // Cleanup and summaries agree, so they are one row.
      expect(_sharedRow, findsOneWidget);
      // Twice: Ask runs on the same file, and says so under its own name.
      expect(find.text('LFM2.5 1.2B'), findsNWidgets(2));
      expect(findReadings(['Ask', 'same model as cleanup']), findsOneWidget);
      expect(find.text('AUTO'), findsWidgets);
    });

    testWidgets('a pin on one job splits the shared row', (tester) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [present(lfm25_1_2b), present(gemma4E2b)],
          choices: {ModelRole.cleanup: const PinnedChoice('lfm2.5-1.2b-instruct-int4-litert')},
        ),
      );

      expect(findReadings(['Cleanup', '702 MB']), findsOneWidget);
      expect(
        findReadings(['Summaries', formatBytes(gemma4E2b.totalBytes)]),
        findsOneWidget,
      );
      expect(find.text('CHOSEN'), findsOneWidget);
    });

    testWidgets('a heavier-than-rated pick is kept and stated, as a limit', (
      tester,
    ) async {
      // The row must show both: holding the choice without saying what it
      // costs is dishonest, and refusing it is the block this work removed.
      await pumpSettings(
        tester,
        settingsState(
          statuses: [present(lfm25_1_2b), present(gemma4E2b)],
          totalRamBytes: 6 * gb,
          choices: {
            ModelRole.cleanup: const PinnedChoice(
              'gemma-4-e2b-it-litert',
            ),
          },
        ),
      );

      final line = find.textContaining('Minute will try anyway');
      expect(line, findsOneWidget);
      expect(find.textContaining('this one has 6 GB'), findsWidgets);
      // `warn` is "approaching a limit" — and it comes with words, never alone.
      expect(tester.widget<Text>(line).style?.color, MinuteColors.light.warn);
    });

    testWidgets('a pin to a deleted model says it fell back', (tester) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [present(lfm25_1_2b), absent(gemma4E2b)],
          choices: {
            ModelRole.summary: const PinnedChoice(
              'gemma-4-e2b-it-litert',
            ),
          },
        ),
      );

      // A pin that silently stops applying reads as the app ignoring the user.
      final line = find.textContaining('is not on this device');
      expect(line, findsOneWidget);
      // A fact already handled, not a limit approaching.
      expect(tester.widget<Text>(line).style?.color, MinuteColors.light.mute);
    });
  });

  group('the sheet', () {
    testWidgets('leads with Automatic and what it picks', (tester) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [present(lfm25_1_2b), present(gemma4E2b)]),
      );
      await _openShared(tester);

      expect(inSheet(find.text('ON THIS PHONE')), findsOneWidget);
      expect(inSheet(find.text('Automatic')), findsOneWidget);
      expect(
        inSheet(find.text('Picks Gemma 4 E2B for this phone')),
        findsOneWidget,
      );
    });

    testWidgets('what is not downloaded is offered to get, not disabled', (
      tester,
    ) async {
      final controller = await pumpSettings(
        tester,
        settingsState(statuses: [present(lfm25_1_2b), absent(gemma4E2b)]),
      );
      await _openShared(tester);

      expect(inSheet(find.text('GET ANOTHER')), findsOneWidget);
      expect(inSheet(find.text('Gemma 4 E2B')), findsOneWidget);

      await tester.tap(inSheet(find.text('Download')));
      await tester.pumpAndSettle();

      expect(controller.downloaded, [gemma4E2b.id]);
      // Fetching is not choosing. The job keeps its model until the user
      // picks the new one.
      expect(controller.chosen, isEmpty);
    });

    testWidgets('a model this phone cannot run is counted, not listed', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [
            present(lfm25_1_2b),
            absent(gemma4E2b, available: false),
          ],
          totalRamBytes: 6 * gb,
        ),
      );
      await _openShared(tester);

      expect(inSheet(find.text('Gemma 4 E2B')), findsNothing);
      expect(
        inSheet(find.text('All language models, including 1 too large for this phone')),
        findsOneWidget,
      );
    });

    testWidgets('the full list is one tap away, already filtered', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [present(lfm25_1_2b), absent(senseVoiceSmallInt8)],
        ),
      );
      await _openShared(tester);
      await tester.tap(inSheet(find.text('All language models')));
      await tester.pumpAndSettle();

      expect(find.byType(ModelsScreen), findsOneWidget);
      // Language only: the speech model is not on this list.
      expect(find.text('SenseVoice'), findsNothing);
    });

    testWidgets('choosing on the shared row writes both jobs', (tester) async {
      final controller = await pumpSettings(
        tester,
        settingsState(statuses: [present(lfm25_1_2b), present(gemma4E2b)]),
      );
      await _openShared(tester);
      await tester.tap(inSheet(find.text('LFM2.5 1.2B')));
      await tester.pumpAndSettle();

      expect(controller.chosen, [
        (ModelRole.cleanup, const PinnedChoice('lfm2.5-1.2b-instruct-int4-litert')),
        (ModelRole.summary, const PinnedChoice('lfm2.5-1.2b-instruct-int4-litert')),
      ]);
    });

    testWidgets('choosing Automatic again writes Automatic, not a hole', (
      tester,
    ) async {
      final controller = await pumpSettings(
        tester,
        settingsState(
          statuses: [present(lfm25_1_2b)],
          choices: {ModelRole.cleanup: const PinnedChoice('lfm2.5-1.2b-instruct-int4-litert')},
        ),
      );
      await tester.tap(findReadings(['Cleanup', '702 MB']));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('Automatic')));
      await tester.pumpAndSettle();

      expect(controller.chosen, [(ModelRole.cleanup, const AutomaticChoice())]);
    });

    testWidgets('the selected row is marked by luminance and a word', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [present(lfm25_1_2b)],
          choices: {ModelRole.cleanup: const PinnedChoice('lfm2.5-1.2b-instruct-int4-litert')},
        ),
      );
      await tester.tap(findReadings(['Cleanup', '702 MB']));
      await tester.pumpAndSettle();

      final tick = tester.widget<Text>(inSheet(find.text('✓')));
      expect(tick.semanticsLabel, 'selected');
      expect(tick.style?.color, MinuteColors.light.text);
    });

    testWidgets('summaries can be given their own model', (tester) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [present(lfm25_1_2b), present(gemma4E2b)]),
      );
      await _openShared(tester);
      await tester.tap(
        inSheet(find.text('Use a different model for summaries')),
      );
      await tester.pumpAndSettle();

      expect(inSheet(find.text('Summaries')), findsOneWidget);
      expect(
        inSheet(find.text('Writes the summary at the end of a recording.')),
        findsOneWidget,
      );
    });

    testWidgets('with nothing on the phone, the download is the primary', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [absent(senseVoiceSmallInt8), absent(moonshineV2BaseEn)],
        ),
      );
      await tester.tap(find.text('No speech model yet'));
      await tester.pumpAndSettle();

      expect(inSheet(find.text('Nothing on this phone yet')), findsOneWidget);
      expect(inSheet(find.byType(ActionButton)), findsOneWidget);
    });
  });

  group('ask', () {
    testWidgets('a phone that asks online does not offer a local model', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [present(lfm25_1_2b)]),
        preferences: Preferences({
          PreferenceKey.agentBackend: AgentBackend.online.stored,
          PreferenceKey.anthropicModel: 'claude-sonnet-5',
          PreferenceKey.onlineModelName('claude-sonnet-5'): 'Claude Sonnet 5',
        }),
        hasKey: true,
      );

      expect(find.text('Online model'), findsOneWidget);
      expect(find.text('Claude Sonnet 5, Anthropic'), findsOneWidget);
      expect(findReadings(['Ask', 'same model as cleanup']), findsNothing);
    });
  });
}
