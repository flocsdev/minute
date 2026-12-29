/// *Correct this line*: what it saves, when it offers to make the change every
/// time, and that nothing typed is lost when the save fails.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/app/theme/tokens.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/library/ui/correct_line_sheet.dart';
import 'package:minute/shared/widgets/surfaces.dart';

import '../../support/render_screen.dart';

class _Archive extends Fake implements RecordingRepository {
  final List<String> events = [];
  Object? error;

  void _write(String event) {
    if (error case final error?) throw error;
    events.add(event);
  }

  @override
  Future<void> correctSegment({
    required int recordingId,
    required int segmentId,
    required String text,
  }) async => _write('line $recordingId/$segmentId "$text"');

  @override
  Future<void> upsertCorrection({
    required String wrong,
    required String right,
  }) async => _write('always "$wrong" → "$right"');
}

const _line = TranscriptSegment(
  id: 7,
  recordingId: 1,
  idx: 0,
  start: Duration.zero,
  end: Duration(seconds: 4),
  text: 'UM ASK DEV RIM ABOUT IT',
  cleanedText: 'Ask dev rim about it.',
  confidence: null,
  isGap: false,
  source: SegmentSource.offline,
  speakerId: null,
);

void main() {
  // The last test is about width, and the stand-in font is twice as wide.
  setUpAll(loadAppFonts);

  late _Archive archive;
  setUp(() => archive = _Archive());

  Future<void> open(
    WidgetTester tester, {
    double textScale = 1,
    bool reduceMotion = false,
    TranscriptSegment line = _line,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [recordingRepositoryProvider.overrideWithValue(archive)],
        child: MaterialApp(
          theme: MinuteTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: reduceMotion,
            ),
            child: child ?? const SizedBox(),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showCorrectLineSheet(context, segment: line),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder always() => find.textContaining('Always change');
  bool canSave(WidgetTester tester) =>
      tester
          .widget<ActionButton>(find.widgetWithText(ActionButton, 'Save'))
          .onTap !=
      null;

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pumpAndSettle();
  }

  testWidgets('opens on the line as it is shown, ready to type at its end', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Correct this line'), findsOneWidget);

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller?.text, 'Ask dev rim about it.');
    expect(
      field.controller?.selection,
      const TextSelection.collapsed(offset: 21),
    );
    expect(tester.testTextInput.isVisible, isTrue);
    expect(always(), findsNothing);
  });

  testWidgets('Save waits for a change that says something', (tester) async {
    await open(tester);
    expect(canSave(tester), isFalse);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);

    await type(tester, '   ');
    expect(canSave(tester), isFalse);
    await type(tester, 'Ask dev rim  about it. ');
    expect(canSave(tester), isFalse, reason: 'only spaces changed');
    await type(tester, 'Ask Devrim about it.');
    expect(canSave(tester), isTrue);
    expect(archive.events, isEmpty);
  });

  testWidgets('Save changes that line and nothing else', (tester) async {
    await open(tester);
    await type(tester, 'Ask Devrim about it.');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(archive.events, ['line 1/7 "Ask Devrim about it."']);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('Cancel changes nothing', (tester) async {
    await open(tester);
    await type(tester, 'Ask Devrim about it.');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(archive.events, isEmpty);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a change of a few words can be made every time', (tester) async {
    await open(tester);
    await type(tester, 'Ask Devrim about it.');
    expect(find.text('Always change “dev rim” to “Devrim”'), findsOneWidget);
    expect(
      find.text(
        'From now on, in new transcripts. Remove it in Settings.',
      ),
      findsOneWidget,
    );
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);

    await tester.tap(always());
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(archive.events, [
      'line 1/7 "Ask Devrim about it."',
      'always "dev rim" → "Devrim"',
    ]);
  });

  testWidgets('the offer comes and goes at once under reduced motion', (
    tester,
  ) async {
    await open(tester, reduceMotion: true);
    await type(tester, 'Ask Devrim about it.');
    expect(tester.takeException(), isNull);
    expect(always(), findsOneWidget);

    await type(tester, 'Ask dev rim about it.');
    expect(tester.takeException(), isNull);
    expect(always(), findsNothing);
  });

  testWidgets('a tick is for the change it was given to', (tester) async {
    await open(tester);
    await type(tester, 'Ask Devrim about it.');
    await tester.tap(always());
    await type(tester, 'Ask Devin about it.');

    expect(find.text('Always change “dev rim” to “Devin”'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(archive.events, ['line 1/7 "Ask Devin about it."']);
  });

  testWidgets('a short word is offered with the word beside it', (
    tester,
  ) async {
    await open(tester);
    await type(tester, 'Ask dev rim about him.');
    expect(
      find.text('Always change “about it” to “about him”'),
      findsOneWidget,
    );
  });

  testWidgets('words the recogniser did not write are not offered', (
    tester,
  ) async {
    // "consult" is the cleanup model's word. The recogniser wrote "ask".
    await open(
      tester,
      line: const TranscriptSegment(
        id: 7,
        recordingId: 1,
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 4),
        text: 'UM ASK DEV RIM ABOUT IT',
        cleanedText: 'We should consult him about it.',
        confidence: null,
        isGap: false,
        source: SegmentSource.offline,
        speakerId: null,
      ),
    );
    await type(tester, 'We should question him about it.');
    expect(always(), findsNothing);
    expect(canSave(tester), isTrue);
  });

  testWidgets('a rewritten line is not offered', (tester) async {
    await open(tester);
    await type(tester, 'Talk to Devrim about that.');
    expect(always(), findsNothing);
    expect(canSave(tester), isTrue);
  });

  testWidgets('a failure is said in the sheet, and the words stay', (
    tester,
  ) async {
    archive.error = StateError('disk full');
    await open(tester);
    await type(tester, 'Ask Devrim about it.');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.textContaining("Couldn't save the change."), findsOneWidget);
    expect(find.text('Ask Devrim about it.'), findsOneWidget);

    archive.error = null;
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(archive.events, ['line 1/7 "Ask Devrim about it."']);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('reads aloud as a named field and a named checkbox', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await type(tester, 'Ask Devrim about it.');

    expect(
      tester.getSemantics(find.byType(EditableText)),
      isSemantics(
        label: 'What was said',
        value: 'Ask Devrim about it.',
        isTextField: true,
      ),
    );
    final row = find.bySemanticsLabel(RegExp('^Always change'));
    expect(
      tester.getSemantics(row),
      isSemantics(hasCheckedState: true, isChecked: false, hasTapAction: true),
    );
    expect(
      tester.getSize(row).height,
      greaterThanOrEqualTo(MinuteMetrics.touchTarget),
    );
    semantics.dispose();
  });

  testWidgets('a long line at large text over a keyboard keeps Save in '
      'reach', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 740)
      ..devicePixelRatio = 1
      ..viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);
    await open(
      tester,
      textScale: 2,
      line: TranscriptSegment(
        id: 7,
        recordingId: 1,
        idx: 0,
        start: Duration.zero,
        end: const Duration(seconds: 16),
        text: 'the audit closes on Thursday and dev rim confirms it ' * 6,
        cleanedText: null,
        confidence: null,
        isGap: false,
        source: SegmentSource.offline,
        speakerId: null,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getBottomLeft(find.text('Save')).dy, lessThan(440));
  });
}
