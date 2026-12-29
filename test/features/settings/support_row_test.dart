/// *Buy me a coffee*: the one row in Settings that leaves the app.
library;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/settings/ui/support_row.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../support/fake_browser.dart';
import 'settings_fixtures.dart';

void main() {
  late FakeBrowser browser;

  setUp(() => browser = FakeBrowser.install());

  Future<void> tapRow(WidgetTester tester) async {
    await pumpSettings(tester, settingsState());
    await tester.tap(find.text('Buy me a coffee'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'stands under Licences, on Android and on iOS',
    (tester) async {
      await pumpSettings(tester, settingsState());

      final row = find.byType(SupportRow);
      expect(
        find.descendant(of: row, matching: find.text('Buy me a coffee')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('Free, no ads')),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(row).dy,
        greaterThan(tester.getTopLeft(find.text('Licences')).dy),
      );
      expect(browser.opened, isEmpty);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('opens the page in the browser, not in the app', (tester) async {
    await tapRow(tester);

    expect(browser.opened, [
      (
        'https://buymeacoffee.com/flocsdev',
        PreferredLaunchMode.externalApplication,
      ),
    ]);
    expect(find.textContaining("Couldn't open"), findsNothing);
  });

  testWidgets('says where it leads to a screen reader, which can open it', (
    tester,
  ) async {
    await pumpSettings(tester, settingsState());

    final row = tester.getSemantics(
      find.bySemanticsLabel(
        'Buy me a coffee, Free, no ads, opens in your browser',
      ),
    );
    expect(row.flagsCollection.isButton, isTrue);
    row.owner!.performAction(row.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(browser.opened, hasLength(1));
  });

  for (final (name, refusal) in [
    ('no browser takes it', () => false),
    ('the phone reports an error', () => throw PlatformException(code: 'x')),
  ]) {
    testWidgets('gives the address when $name', (tester) async {
      browser.answer = refusal;
      await tapRow(tester);

      expect(
        find.text(
          "Couldn't open your browser. The page is at "
          'buymeacoffee.com/flocsdev',
        ),
        findsOneWidget,
      );
    });
  }
}
