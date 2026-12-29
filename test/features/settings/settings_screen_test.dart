/// The Settings index and the Models ledger.
///
/// The promises under test come from `docs/design/00-system.md` and the revamp
/// in `docs/design/01-settings-revamp.md`:
///
/// - **Sizes are real numbers, and say what they measure.** `702 MB on phone`,
///   `702 MB to download` — never a bare figure that could mean either.
/// - **Every state is a word.** `IN USE`, `ON PHONE`, `TOO LARGE`.
/// - **Gating is a fact about *this* device**, never a generic warning.
/// - **Delete asks**, names the file and the amount, and says what replaces it.
/// - **The index leads with the model**, in pipeline order, and a fresh phone
///   is given exactly one primary action.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/theme/tokens.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_downloader.dart';
import 'package:minute/core/models/model_transfers.dart';
import 'package:minute/core/settings/preferences.dart';
import 'package:minute/core/settings/preferences_store.dart';
import 'package:minute/features/cleanup/summary_shape.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/settings/settings_controller.dart';
import 'package:minute/features/settings/ui/models_screen.dart';
import 'package:minute/features/settings/ui/privacy_screen.dart';
import 'package:minute/features/settings/ui/storage_screen.dart';
import 'package:minute/features/settings/ui/summary_shape_row.dart';
import 'package:minute/shared/formatters.dart';
import 'package:minute/shared/widgets/surfaces.dart';

import '../../support/readings.dart';
import 'settings_fixtures.dart';

void main() {
  group('the models ledger', () {
    testWidgets('sizes say what they measure', (tester) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [present(lfm25_1_2b), absent(senseVoiceSmallInt8)],
        ),
        home: const ModelsScreen(),
      );

      // 736,015,744 bytes → 702 MB. A real figure, and the words beside it
      // say whether it is taking space or would cost space.
      expect(find.textContaining('702 MB on phone'), findsOneWidget);
      expect(
        find.text('${formatBytes(senseVoiceSmallInt8.totalBytes)} to download'),
        findsOneWidget,
      );
    });

    testWidgets('sorts by what is true of each file, not by catalog', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [present(lfm25_1_2b), absent(senseVoiceSmallInt8)],
        ),
        home: const ModelsScreen(),
      );

      expect(findReadings(['ON THIS PHONE', '1']), findsOneWidget);
      expect(findReadings(['AVAILABLE', '1']), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('LFM2.5 1.2B')).dy,
        lessThan(tester.getTopLeft(find.text('SenseVoice')).dy),
      );
    });

    testWidgets('a file doing a job says which job', (tester) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [present(lfm25_1_2b)]),
        home: const ModelsScreen(),
      );

      expect(find.text('IN USE'), findsOneWidget);
      expect(
        find.text('702 MB on phone for cleanup, summaries and Ask'),
        findsOneWidget,
      );
    });

    testWidgets('Ask is not claimed while questions go online', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [present(lfm25_1_2b)]),
        home: const ModelsScreen(),
        preferences: Preferences({
          PreferenceKey.agentBackend: AgentBackend.online.stored,
        }),
        hasKey: true,
      );

      expect(
        find.text('702 MB on phone for cleanup and summaries'),
        findsOneWidget,
      );
    });

    testWidgets('filters by kind', (tester) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [absent(senseVoiceSmallInt8), absent(lfm25_1_2b)],
        ),
        home: const ModelsScreen(),
      );

      await tester.tap(find.text('Speech'));
      await tester.pumpAndSettle();

      expect(find.text('SenseVoice'), findsOneWidget);
      expect(find.text('LFM2.5 1.2B'), findsNothing);
    });

    testWidgets('speaker models are listed under Voices', (tester) async {
      // Both speaker kinds were once filtered out of every list, so pyannote
      // had no reachable download at all. This guards that it still has one.
      await pumpSettings(
        tester,
        settingsState(
          statuses: [present(camPlusPlusZhEn), absent(pyannoteSegmentation)],
        ),
        home: const ModelsScreen(initialFilter: ModelFilter.voices),
      );

      expect(find.text(camPlusPlusZhEn.displayName), findsOneWidget);
      expect(find.text(pyannoteSegmentation.displayName), findsOneWidget);
    });
  });

  group('device gating', () {
    testWidgets('too-large models are collapsed and counted, not hidden', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(
          totalRamBytes: 6 * gb,
          statuses: [absent(gemma4E2b, available: false)],
        ),
        home: const ModelsScreen(),
      );

      expect(findReadings(['NOT FOR THIS PHONE', '1']), findsOneWidget);
      expect(find.text('Gemma 4 E2B'), findsNothing);

      await tester.tap(find.text('Show'));
      await tester.pumpAndSettle();

      expect(find.text('Gemma 4 E2B'), findsOneWidget);
      expect(find.text('TOO LARGE'), findsOneWidget);
      // A fact about this phone, not a generic warning.
      expect(
        find.textContaining('Needs a phone with 8 GB, this one has 6 GB'),
        findsOneWidget,
      );
      // Listed so the user knows it exists — and offered no download.
      expect(find.text('Download'), findsNothing);
    });

    testWidgets('the sheet states the same fact', (tester) async {
      await pumpSettings(
        tester,
        settingsState(
          totalRamBytes: 6 * gb,
          statuses: [absent(gemma4E2b, available: false)],
        ),
        home: const ModelsScreen(),
      );
      await tester.tap(find.text('Show'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gemma 4 E2B'));
      await tester.pumpAndSettle();

      expect(
        inSheet(find.text('needs a phone with 8 GB, this one has 6 GB')),
        findsOneWidget,
      );
      expect(inSheet(find.text('Download')), findsNothing);
    });
  });

  group('download states', () {
    testWidgets('downloading shows real byte counts once, and a way out', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(
          tiles: [
            ModelTile(
              status: absent(senseVoiceSmallInt8),
              download: const DownloadProgress(
                modelName: 'SenseVoice',
                fileName: 'model.int8.onnx',
                receivedBytes: 112 * 1024 * 1024,
                totalBytes: 166 * 1024 * 1024,
              ),
            ),
          ],
        ),
        home: const ModelsScreen(),
      );

      expect(findReadings(['DOWNLOADING', '1']), findsOneWidget);
      expect(find.text('112 MB of 166 MB'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
    });

    testWidgets('a live download reaches its row, and says when it waits', (
      tester,
    ) async {
      // The tile itself knows nothing: progress goes straight to the row.
      await pumpSettings(
        tester,
        settingsState(statuses: [absent(senseVoiceSmallInt8)]),
        home: const ModelsScreen(),
        downloads: {
          senseVoiceSmallInt8.id: const ModelDownload(
            spec: senseVoiceSmallInt8,
            phase: DownloadPhase.waiting,
            receivedBytes: 112 * 1024 * 1024,
          ),
        },
      );

      expect(findReadings(['DOWNLOADING', '1']), findsOneWidget);
      expect(find.textContaining('112 MB of'), findsOneWidget);
      expect(find.text('WAITING'), findsOneWidget);
      expect(
        find.text('Carries on by itself once there is a connection'),
        findsOneWidget,
      );
      expect(find.text('Cancel'), findsOneWidget);
    });

    testWidgets('a failed download says what was kept, as a failure', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(
          tiles: [
            ModelTile(
              status: absent(lfm25_1_2b, bytesOnDisk: 112 * 1024 * 1024),
              errorMessage: 'Download interrupted.',
            ),
          ],
        ),
        home: const ModelsScreen(),
      );

      // Resumable by design, and the line says so rather than implying the
      // gigabyte has to start again.
      expect(find.text('FAILED'), findsOneWidget);
      expect(
        find.textContaining('112 MB kept — it will resume.'),
        findsOneWidget,
      );
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('verifying says what is happening', (tester) async {
      await pumpSettings(
        tester,
        settingsState(
          tiles: [
            ModelTile(
              status: absent(
                lfm25_1_2b,
                state: ModelState.downloaded,
                bytesOnDisk: lfm25_1_2b.totalBytes,
              ),
              verifying: true,
            ),
          ],
        ),
        home: const ModelsScreen(),
      );

      // The SHA-256 pass over a gigabyte takes seconds. Unexplained, it reads
      // as a freeze.
      expect(find.text('CHECKING'), findsOneWidget);
      expect(
        find.text(
          'Reading all ${formatBytes(lfm25_1_2b.totalBytes)} to check it',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Delete'), findsNothing);
    });

    testWidgets('a corrupt file explains itself and offers a retry', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(
          tiles: [
            ModelTile(
              status: absent(lfm25_1_2b, state: ModelState.corrupt),
              errorMessage:
                  "This file didn't match its checksum and was removed.",
            ),
          ],
        ),
        home: const ModelsScreen(),
      );

      expect(find.text('DAMAGED'), findsOneWidget);
      expect(find.textContaining("didn't match its checksum"), findsOneWidget);
      expect(find.text('Download again'), findsOneWidget);
    });

    testWidgets('Download asks the controller for that file', (tester) async {
      final controller = await pumpSettings(
        tester,
        settingsState(statuses: [absent(senseVoiceSmallInt8)]),
        home: const ModelsScreen(),
      );

      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();

      expect(controller.downloaded, [senseVoiceSmallInt8.id]);
    });
  });

  group('delete', () {
    Future<StubController> openDelete(WidgetTester tester) async {
      final controller = await pumpSettings(
        tester,
        settingsState(
          statuses: [
            present(parakeetTdt06bUltraInt8),
            present(senseVoiceSmallInt8),
          ],
        ),
        home: const ModelsScreen(),
      );
      await tester.tap(find.text('Parakeet'));
      await tester.pumpAndSettle();
      await tester.tap(
        inSheet(
          find.text('Delete ${formatBytes(parakeetTdt06bUltraInt8.totalBytes)}'),
        ),
      );
      await tester.pumpAndSettle();
      return controller;
    }

    testWidgets('names the file, the amount, and what replaces it', (
      tester,
    ) async {
      final controller = await openDelete(tester);

      expect(
        find.text(
          'Delete Parakeet and free ${formatBytes(parakeetTdt06bUltraInt8.totalBytes)}?',
        ),
        findsOneWidget,
      );
      // Computed with the same resolution the app runs, not reassurance.
      expect(
        find.textContaining('Transcription will switch to SenseVoice.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Transcripts are never deleted.'),
        findsOneWidget,
      );
      // Nothing is gone until the user says so.
      expect(controller.removed, isEmpty);
    });

    testWidgets('Keep keeps it', (tester) async {
      final controller = await openDelete(tester);
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(controller.removed, isEmpty);
    });

    testWidgets('confirming deletes that file', (tester) async {
      final controller = await openDelete(tester);
      await tester.tap(
        find
            .widgetWithText(
              ActionButton,
              'Delete ${formatBytes(parakeetTdt06bUltraInt8.totalBytes)}',
            )
            .last,
      );
      await tester.pumpAndSettle();
      expect(controller.removed, [parakeetTdt06bUltraInt8.id]);
    });

    Future<void> openDeleteOfTheLast(
      WidgetTester tester, {
      required String languageCode,
    }) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [present(senseVoiceSmallInt8)],
          languageCode: languageCode,
        ),
        home: const ModelsScreen(),
      );
      await tester.tap(find.text('SenseVoice'));
      await tester.pumpAndSettle();
      await tester.tap(
        inSheet(
          find.text('Delete ${formatBytes(senseVoiceSmallInt8.totalBytes)}'),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the last recogniser says Record will fetch one again', (
      tester,
    ) async {
      await openDeleteOfTheLast(tester, languageCode: 'ja');
      expect(
        find.textContaining(
          'Record will download SenseVoice again before the next recording.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('and names the other model when the default is another', (
      tester,
    ) async {
      await openDeleteOfTheLast(tester, languageCode: 'en');
      expect(
        find.textContaining(
          'Record will download Parakeet before the next recording.',
        ),
        findsOneWidget,
      );
    });
  });

  group('storage', () {
    testWidgets('breaks the total down into models and audio', (tester) async {
      await pumpSettings(
        tester,
        settingsState(audioBytes: 2 * gb, statuses: [present(lfm25_1_2b)]),
        home: const StorageScreen(),
      );

      expect(find.text('Used by Minute'), findsOneWidget);
      // The breakdown says what losing each part would cost, because that is
      // the decision the user is actually here to make.
      expect(
        findReadings(['Models', 'downloadable again']),
        findsOneWidget,
      );
      expect(
        findReadings(['Audio', 'cannot be recovered']),
        findsOneWidget,
      );
      expect(find.text('702 MB'), findsOneWidget);
      expect(find.text('2.0 GB'), findsOneWidget);
      expect(find.text('Delete audio, keep transcripts'), findsOneWidget);
    });

    testWidgets('freeing space is disabled when there is no audio to free', (
      tester,
    ) async {
      await pumpSettings(tester, settingsState(), home: const StorageScreen());

      final label = tester.widget<Text>(
        find.text('Delete audio, keep transcripts'),
      );
      expect(label.style?.color, MinuteColors.light.mute);
    });

    testWidgets('the confirmation names the amount and what survives', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(audioBytes: 2 * gb),
        home: const StorageScreen(),
      );

      await tester.tap(find.text('Delete audio, keep transcripts'));
      await tester.pumpAndSettle();

      expect(find.text('Delete 2.0 GB of audio?'), findsOneWidget);
      expect(
        find.textContaining('transcript and summary is kept'),
        findsOneWidget,
      );
    });
  });

  group('privacy', () {
    testWidgets('states the claim and names the one exception with its state', (
      tester,
    ) async {
      await pumpSettings(tester, settingsState(), home: const PrivacyScreen());

      expect(find.textContaining('stay on this phone'), findsOneWidget);
      expect(find.text('Online model'), findsOneWidget);
      expect(find.textContaining('Off. When on, your questions'), findsOneWidget);
      // The app has no platform recogniser; a row for one was a false claim.
      expect(find.textContaining('speech recognition'), findsNothing);
    });

    testWidgets('says what is read of the calendar, and that it is not sent', (
      tester,
    ) async {
      await pumpSettings(tester, settingsState(), home: const PrivacyScreen());
      expect(find.textContaining('Off. When on, Minute reads'), findsOneWidget);
      expect(find.text('THE EXCEPTION'), findsOneWidget, reason: 'still one');
    });

    testWidgets('names from the calendar are said to be on, and who else sees '
        'them only when somebody does', (tester) async {
      final on = Preferences({
        PreferenceKey.namesFromCalendar: 'true',
        PreferenceKey.agentBackend: AgentBackend.online.stored,
      });
      Future<void> pump({required bool hasKey}) => pumpSettings(
        tester,
        settingsState(),
        home: const PrivacyScreen(),
        preferences: on,
        hasKey: hasKey,
      );

      await pump(hasKey: false);
      expect(
        find.textContaining('On. When a recording starts, Minute reads'),
        findsOneWidget,
      );
      expect(find.textContaining('Claude sees that name'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await pump(hasKey: true);
      expect(find.textContaining('Claude sees that name'), findsOneWidget);
    });
  });

  group('the design grammar', () {
    testWidgets('there are no cards and no shadows', (tester) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [present(lfm25_1_2b)]),
        home: const ModelsScreen(),
      );

      expect(find.byType(Card), findsNothing);
      for (final material in tester.widgetList<Material>(
        find.byType(Material),
      )) {
        expect(material.elevation, 0);
      }
    });

    testWidgets('groups are panels; a rule only separates rows inside one', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [present(lfm25_1_2b), present(senseVoiceSmallInt8)],
        ),
        home: const ModelsScreen(),
      );

      expect(find.byType(Panel), findsOneWidget);
      // Two rows in one panel: one rule between them, none around them.
      expect(find.byType(Divider), findsOneWidget);
    });
  });

  group('accessibility', () {
    testWidgets('the ledger survives 2.0x text scale', (tester) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [
            absent(lfm25_1_2b),
            present(qwen3Asr06bInt8),
            absent(gemma4E2b, available: false),
          ],
        ),
        home: const ModelsScreen(),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the index survives 2.0x text scale', (tester) async {
      await pumpSettings(
        tester,
        settingsState(
          audioBytes: 2 * gb,
          statuses: [present(senseVoiceSmallInt8), absent(lfm25_1_2b)],
        ),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('actions clear the 48dp touch floor', (tester) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [absent(lfm25_1_2b)]),
        home: const ModelsScreen(),
      );

      final size = tester.getSize(
        find
            .ancestor(
              of: find.text('Download'),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(size.height, greaterThanOrEqualTo(MinuteMetrics.touchTarget));
    });
  });

  group('the settings index', () {
    testWidgets('panels follow a recording through the pipeline', (
      tester,
    ) async {
      await pumpSettings(tester, settingsState());

      final labels = [
        'TRANSCRIPTION',
        'SPEAKERS',
        'CLEANUP & SUMMARIES',
        'ASK',
        'THIS PHONE',
      ];
      final ys = [for (final l in labels) tester.getTopLeft(find.text(l)).dy];
      expect(ys, orderedEquals([...ys]..sort()));
    });

    testWidgets('what happens as you speak names the real menu item', (
      tester,
    ) async {
      await pumpSettings(tester, settingsState());
      await tester.tap(find.text('Rewrite transcripts'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'Hesitations and your corrections are fixed as you speak',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('“Clean up transcript”'), findsOneWidget);
    });

    testWidgets('a model row leads with the model, and says who picked it', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [present(senseVoiceSmallInt8)]),
      );

      final name = tester.widget<Text>(find.text('SenseVoice'));
      expect(name.style?.color, MinuteColors.light.text);
      expect(find.text('AUTO'), findsOneWidget);
      expect(
        findReadings([
          'Transcription',
          formatBytes(senseVoiceSmallInt8.totalBytes),
        ]),
        findsOneWidget,
      );
    });

    testWidgets('when-rows are verbs, apart from the model rows', (
      tester,
    ) async {
      await pumpSettings(tester, settingsState());

      expect(find.text('Runs'), findsOneWidget);
      expect(find.text('While recording'), findsOneWidget);
      expect(find.text('Rewrite transcripts'), findsOneWidget);
      expect(find.text('Answers from'), findsOneWidget);
    });

    testWidgets('summaries are Automatic until told otherwise, and back', (
      tester,
    ) async {
      final store = InMemoryPreferencesStore();
      addTearDown(store.dispose);
      await pumpSettings(tester, settingsState(), store: store);
      Finder answer(String text) => find.descendant(
        of: find.byType(SummaryShapeRow),
        matching: find.text(text),
      );
      Future<void> choose(String label) async {
        await tester.tap(find.byType(SummaryShapeRow));
        await tester.pumpAndSettle();
        await tester.tap(inSheet(find.text(label)));
        await tester.pumpAndSettle();
      }

      expect(answer('Automatic'), findsOneWidget);

      await tester.tap(find.byType(SummaryShapeRow));
      await tester.pumpAndSettle();
      expect(
        inSheet(
          find.text('Picked from how many people spoke and for how long'),
        ),
        findsOneWidget,
      );
      for (final shape in SummaryShape.values) {
        expect(inSheet(find.text(shape.label)), findsOneWidget);
        expect(inSheet(find.text(shape.description)), findsOneWidget);
      }
      await tester.tap(inSheet(find.text('Interview')));
      await tester.pumpAndSettle();
      expect(answer('Interview'), findsOneWidget);
      expect((await store.watch().first).summaryShape, SummaryShape.interview);

      await choose('Automatic');
      expect(answer('Automatic'), findsOneWidget);
      expect((await store.watch().first).summaryShape, isNull);
    });

    testWidgets('a fresh phone is given exactly one primary action', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [
            absent(senseVoiceSmallInt8),
            absent(camPlusPlusZhEn),
            absent(lfm25_1_2b),
          ],
        ),
      );

      expect(find.text('No speech model yet'), findsOneWidget);
      expect(find.byType(ActionButton), findsOneWidget);
      expect(
        find.text(
          'Download SenseVoice '
          '(${formatBytes(senseVoiceSmallInt8.totalBytes)})',
        ),
        findsOneWidget,
      );
      // Speakers and cleanup offer theirs quietly. Ask draws on cleanup's
      // model, so it does not offer the same file a second time.
      expect(find.text('Download'), findsNWidgets(2));
      expect(
        find.text('Uses the cleanup model once one is downloaded'),
        findsOneWidget,
      );
    });

    testWidgets('the doors state their answers before they are opened', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(
          audioBytes: 2 * gb,
          statuses: [present(lfm25_1_2b), absent(gemma4E2b)],
        ),
      );

      expect(find.text('2.7 GB'), findsOneWidget);
      expect(find.text('1 on phone using 702 MB'), findsOneWidget);
      // The claim the whole product rests on, tracking the one exception a
      // user can switch on.
      expect(find.text('Nothing is uploaded'), findsOneWidget);
    });

    testWidgets('the readout states the phone and what it holds', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(audioBytes: 2 * gb, statuses: [present(lfm25_1_2b)]),
      );

      expect(
        findReadings([
          '8 GB phone',
          '702 MB of models',
          '2.0 GB of audio',
        ]),
        findsOneWidget,
      );
    });

    testWidgets('Models opens the ledger', (tester) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [absent(lfm25_1_2b)]),
      );

      await tester.tap(find.text('Models'));
      await tester.pumpAndSettle();

      expect(find.text('Model files on this phone'), findsOneWidget);
      expect(findReadings(['AVAILABLE', '1']), findsOneWidget);
    });

    testWidgets('loading draws the panels, not a blank page', (tester) async {
      tester.view.physicalSize = const Size(400, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pumpSettings(
        tester,
        settingsState(),
        controller: PendingController.new,
      );

      expect(find.byType(Panel), findsWidgets);
    });
  });

  group('ask', () {
    testWidgets('on the device, it shows the on-device model only', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [present(lfm25_1_2b)]),
      );

      expect(findReadings(['Ask', 'same model as cleanup']), findsOneWidget);
      expect(find.text('Online model'), findsNothing);
    });

    testWidgets('online, the row its note points at is really below', (
      tester,
    ) async {
      // The note once said "Add one below" with nothing below that took a key.
      await pumpSettings(
        tester,
        settingsState(statuses: [present(lfm25_1_2b)]),
        preferences: Preferences({
          PreferenceKey.agentBackend: AgentBackend.online.stored,
        }),
      );

      final note = find.textContaining('The online model below is not set up');
      expect(note, findsOneWidget);
      expect(find.text('Anthropic, not set up'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Online model')).dy,
        greaterThan(tester.getTopLeft(note).dy),
      );
      expect(findReadings(['Ask', 'same model as cleanup']), findsNothing);
    });
  });

  group('the retired speech model', () {
    final state = settingsState(
      statuses: [
        present(senseVoiceSmallInt8Sept2025),
        absent(senseVoiceSmallInt8),
        absent(parakeetTdt06bUltraInt8),
      ],
    );

    testWidgets('the Transcription row says so and offers the default', (
      tester,
    ) async {
      final controller = await pumpSettings(tester, state);
      expect(find.text('Speech model retired'), findsOneWidget);
      expect(find.text('No speech model yet'), findsNothing);
      expect(
        find.text(
          'Garbled English, so a better version replaced it. Recordings '
          "can't be transcribed until you download it.",
        ),
        findsOneWidget,
      );

      await tester.tap(
        find.text(
          'Download Parakeet (${formatBytes(parakeetTdt06bUltraInt8.totalBytes)})',
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.downloaded, [parakeetTdt06bUltraInt8.id]);
    });

    testWidgets('each one gives its own reason', (tester) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [
            present(parakeetTdt06bV3Int8),
            absent(parakeetTdt06bUltraInt8),
          ],
        ),
      );
      expect(find.textContaining('Invented English, so '), findsOneWidget);
      expect(find.textContaining('arbled'), findsNothing);
    });

    testWidgets('two of them are named beside their reasons', (tester) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [
            present(senseVoiceSmallInt8Sept2025),
            present(parakeetTdt06bV3Int8),
            absent(parakeetTdt06bUltraInt8),
          ],
        ),
      );
      for (final spec in [senseVoiceSmallInt8Sept2025, parakeetTdt06bV3Int8]) {
        expect(
          find.textContaining('${spec.displayName}: ${spec.retiredBecause}'),
          findsOneWidget,
        );
      }
    });

    testWidgets('the Models screen lists it as retired and deletes it', (
      tester,
    ) async {
      final controller = await pumpSettings(
        tester,
        state,
        home: const ModelsScreen(),
      );
      expect(find.text('RETIRED'), findsOneWidget);
      expect(find.textContaining('Garbled English'), findsOneWidget);

      final size = formatBytes(senseVoiceSmallInt8Sept2025.totalBytes);
      await tester.tap(find.text(senseVoiceSmallInt8Sept2025.displayName));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('Delete $size')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionButton, 'Delete $size').last);
      await tester.pumpAndSettle();
      expect(controller.removed, [senseVoiceSmallInt8Sept2025.id]);
    });
  });

  group('the retired speaker model', () {
    testWidgets('the Speakers row says it was retired, and offers the '
        'replacement', (tester) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [
            present(senseVoiceSmallInt8),
            present(camPlusPlusVoxCeleb),
            absent(camPlusPlusZhEn),
            absent(titaNetSmall),
          ],
        ),
      );

      expect(find.text('Speaker model retired'), findsOneWidget);
      expect(find.text('No speaker model yet'), findsNothing);
      // The replacement is the default, not the larger TitaNet.
      expect(find.textContaining(camPlusPlusZhEn.subtitle), findsOneWidget);
    });

    testWidgets('on the Models screen while its file is here, and only then',
        (tester) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [present(camPlusPlusVoxCeleb)]),
        home: const ModelsScreen(initialFilter: ModelFilter.voices),
      );
      expect(find.text(camPlusPlusVoxCeleb.displayName), findsOneWidget);
      expect(find.text('RETIRED'), findsOneWidget);
    });

    testWidgets('never offered for download', (tester) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [absent(camPlusPlusVoxCeleb)]),
        home: const ModelsScreen(initialFilter: ModelFilter.voices),
      );
      expect(find.text(camPlusPlusVoxCeleb.displayName), findsNothing);
    });
  });

  group('a retired language model', () {
    final gguf = retiredLlmCatalog.first;

    testWidgets('is listed while its file is here, and can be deleted but not '
        'measured', (tester) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [present(gguf)]),
        home: const ModelsScreen(initialFilter: ModelFilter.language),
      );
      expect(find.text('RETIRED'), findsOneWidget);

      await tester.tap(find.text(gguf.displayName));
      await tester.pumpAndSettle();
      expect(find.textContaining('Delete'), findsWidgets);
      expect(find.text('Measure on this phone'), findsNothing);
    });

    testWidgets('one this build runs can be measured', (tester) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [present(lfm25_1_2b)]),
        home: const ModelsScreen(initialFilter: ModelFilter.language),
      );
      await tester.tap(find.text(lfm25_1_2b.displayName));
      await tester.pumpAndSettle();
      expect(find.text('Measure on this phone'), findsOneWidget);
    });

    testWidgets('is not offered once its file is gone', (tester) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [absent(gguf)]),
        home: const ModelsScreen(initialFilter: ModelFilter.language),
      );
      expect(find.text(gguf.displayName), findsNothing);
    });
  });

  group('Voices', () {
    testWidgets('says how many voices the model does not know, and offers to '
        'learn them', (tester) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [present(senseVoiceSmallInt8), present(camPlusPlusZhEn)],
        ),
        voices: const VoiceCoverage(
          total: 5,
          named: 3,
          unknown: 4,
          unknownNamed: 2,
        ),
      );

      expect(
        find.text("4 voices CAM++ doesn't know yet, 2 named by you"),
        findsOneWidget,
      );
      expect(find.text('Learn them from kept audio'), findsOneWidget);
    });

    testWidgets('all known is one quiet line and no action', (tester) async {
      await pumpSettings(
        tester,
        settingsState(
          statuses: [present(senseVoiceSmallInt8), present(camPlusPlusZhEn)],
        ),
        voices: const VoiceCoverage(total: 5, named: 3),
      );

      expect(find.text('5 voices known to CAM++, 3 named'), findsOneWidget);
      expect(find.text('Learn them from kept audio'), findsNothing);
    });

    testWidgets('hidden with no speaker model, rather than an empty row',
        (tester) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [present(senseVoiceSmallInt8)]),
      );
      expect(find.text('Voices'), findsNothing);
    });
  });
}
