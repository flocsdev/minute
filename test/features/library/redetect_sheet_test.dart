/// The *Re-detect speakers* sheet asks how many people spoke, keeps *Not
/// sure* a real answer, and hands back exactly what was chosen.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/ui/redetect_sheet.dart';
import 'package:minute/shared/widgets/surfaces.dart';

final recording = Recording(
  id: 1,
  uuid: 'r1',
  title: 'Quarterly planning',
  startedAt: DateTime(2026, 10, 1),
  endedAt: DateTime(2026, 10, 1, 0, 52),
  duration: const Duration(minutes: 52),
  kind: RecordingKind.meeting,
  audioPath: '/audio/r1',
  audioRetained: true,
  asrModelId: 'parakeet-tdt-0.6b-v3-int8',
  asrLanguage: null,
  effectiveSampleRate: 16000,
  state: RecordingLifecycle.ready,
  errorMessage: null,
);

void main() {
  Future<List<RedetectChoice?>> open(
    WidgetTester tester, {
    int voicesNow = 2,
  }) async {
    final results = <RedetectChoice?>[];
    // A phone, portrait. The default test view is shorter than the sheet,
    // and a ListView does not build what it cannot show.
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          speakerModelSpecProvider.overrideWith((ref) async => camPlusPlusZhEn),
        ],
        child: MaterialApp(
          theme: MinuteTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => results.add(
                await showRedetectSheet(
                  context,
                  recording: recording,
                  voicesNow: voicesNow,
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

  /// Scrolls to the button first: the test font sets every glyph as a full
  /// square, so the sheet's sentences wrap much further than on a phone.
  Future<void> tapButton(WidgetTester tester) async {
    final button = find.widgetWithText(ActionButton, 'Re-detect speakers');
    await tester.scrollUntilVisible(
      button,
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(button);
  }

  testWidgets('says what is there now and which model will listen', (
    tester,
  ) async {
    await open(tester, voicesNow: 3);
    expect(find.text('This recording has 3 voices now.'), findsOneWidget);
    expect(find.text('CAM++'), findsOneWidget);
    expect(find.text('How many people spoke?'), findsOneWidget);
  });

  testWidgets('says that lines and voices can end up without each other', (
    tester,
  ) async {
    await open(tester);
    expect(find.textContaining('the line has no name'), findsOneWidget);
    expect(find.textContaining('voices you never named'), findsOneWidget);
    expect(find.textContaining('the names you gave voices'), findsOneWidget);
  });

  testWidgets('Not sure is the default, and what the sheet recommends', (
    tester,
  ) async {
    final results = await open(tester);
    expect(find.text(redetectNotSureNote), findsOneWidget);
    expect(find.textContaining('best choice to start with'), findsOneWidget);
    expect(find.textContaining('left without a name'), findsOneWidget);

    await tapButton(tester);
    await tester.pumpAndSettle();
    expect(results.single?.expectedSpeakers, isNull);
  });

  testWidgets('a number tapped is the number handed back', (tester) async {
    final results = await open(tester);
    await tester.tap(find.text('4'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('into exactly 4 groups'),
      findsOneWidget,
    );
    expect(find.textContaining('two people under one voice'), findsOneWidget);
    expect(find.text(redetectNotSureNote), findsNothing);

    await tapButton(tester);
    await tester.pumpAndSettle();
    expect(results.single?.expectedSpeakers, 4);
  });

  testWidgets('every count is a full touch target', (tester) async {
    await open(tester);
    for (final count in redetectCounts) {
      final size = tester.getSize(
        find.ancestor(
          of: find.text('$count'),
          matching: find.byType(AnimatedContainer),
        ),
      );
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('the counts sit in a row, not one per line', (tester) async {
    // An aligned Container fills the width it is offered; in a Wrap that put
    // every chip on its own line, and on the phone the sheet became a column.
    await open(tester);
    final one = tester.getRect(find.text('1'));
    final two = tester.getRect(find.text('2'));
    expect(two.center.dy, one.center.dy);
    expect(two.left, greaterThan(one.right));
  });
}
