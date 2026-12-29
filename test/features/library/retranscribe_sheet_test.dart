/// The *Transcribe again* sheet says what made the transcript that is there,
/// starts from the right language, and never offers a run that cannot start.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/ui/retranscribe_sheet.dart';
import 'package:minute/features/settings/ui/spoken_language_row.dart';

Recording recording({String? language}) => Recording(
  id: 1,
  uuid: 'r1',
  title: 'Planungsrunde',
  startedAt: DateTime(2026, 10, 1),
  endedAt: DateTime(2026, 10, 1, 0, 40),
  duration: const Duration(minutes: 40),
  kind: RecordingKind.meeting,
  audioPath: '/audio/r1',
  audioRetained: true,
  asrModelId: language == null
      ? 'qwen3-asr-0.6b-int8-2026-03-25'
      : 'whisper-small-int8',
  asrLanguage: language,
  effectiveSampleRate: 16000,
  state: RecordingLifecycle.ready,
  errorMessage: null,
);

const paths = AsrModelPaths(
  modelId: 'whisper-small-int8',
  architecture: AsrArchitecture.whisper,
  assetPaths: {},
  vadModelPath: '/models/silero_vad.onnx',
);

void main() {
  Future<List<LanguageChoice?>> open(
    WidgetTester tester, {
    required Recording of,
    String? settingsLanguage,
    bool modelOnPhone = true,
    int correctedLines = 0,
  }) async {
    final results = <LanguageChoice?>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          asrModelSpecProvider.overrideWith((ref) async => whisperSmallInt8),
          asrModelPathsProvider.overrideWith(
            (ref) async => modelOnPhone ? paths : null,
          ),
          preferencesProvider.overrideWith(
            (ref) => Stream.value(
              Preferences({PreferenceKey.spokenLanguage: ?settingsLanguage}),
            ),
          ),
        ],
        child: MaterialApp(
          theme: MinuteTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => results.add(
                await showRetranscribeSheet(
                  context,
                  recording: of,
                  correctedLines: correctedLines,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return results;
  }

  testWidgets('says what made the transcript that is there now', (
    tester,
  ) async {
    await open(tester, of: recording());
    expect(
      find.text('Transcribed with Qwen3-ASR, which detected the language.'),
      findsOneWidget,
    );
    expect(find.text('Whisper small'), findsOneWidget);
  });

  testWidgets('starts from the language the recording was told', (
    tester,
  ) async {
    final results = await open(
      tester,
      of: recording(language: 'de'),
      settingsLanguage: 'en',
    );
    expect(find.text('German'), findsOneWidget);

    await tester.tap(find.text('Transcribe again').last);
    await tester.pumpAndSettle();
    expect(results.single?.code, 'de');
  });

  testWidgets('otherwise from Settings', (tester) async {
    await open(tester, of: recording(), settingsLanguage: 'en');
    expect(find.text('English'), findsOneWidget);
  });

  testWidgets('states what is replaced and what is kept', (tester) async {
    await open(tester, of: recording());
    expect(
      find.text('The current transcript stays until the new one is finished.'),
      findsOneWidget,
    );
    expect(find.text('REPLACED'), findsOneWidget);
    expect(find.text('KEPT'), findsOneWidget);
  });

  testWidgets('says how many corrected lines go with it', (tester) async {
    for (final (count, line) in const [
      (1, '1 corrected line will be replaced.'),
      (3, '3 corrected lines will be replaced.'),
    ]) {
      await open(tester, of: recording(), correctedLines: count);
      expect(find.text(line), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }

    await open(tester, of: recording());
    expect(find.textContaining('corrected line'), findsNothing);
  });

  testWidgets('no model on the phone, no button that would fail', (
    tester,
  ) async {
    final results = await open(tester, of: recording(), modelOnPhone: false);
    expect(
      find.text('Not on this phone. Download it in Settings.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Transcribe again').last);
    await tester.pumpAndSettle();
    expect(results, isEmpty, reason: 'the sheet is still open');
  });
}
