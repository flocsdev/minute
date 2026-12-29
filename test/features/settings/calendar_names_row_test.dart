/// *Names from calendar*: the one setting that is not Minute's alone to give.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/settings/preferences.dart';
import 'package:minute/core/settings/preferences_store.dart';
import 'package:minute/features/calendar/calendar_port.dart';
import 'package:minute/features/settings/ui/calendar_names_row.dart';

import '../../support/fakes.dart';
import 'settings_fixtures.dart';

void main() {
  late InMemoryPreferencesStore store;
  late FakeCalendarPort calendar;

  Future<void> pump(WidgetTester tester, {bool on = false}) async {
    store = InMemoryPreferencesStore({
      if (on) PreferenceKey.namesFromCalendar: 'true',
    });
    addTearDown(store.dispose);
    await pumpSettings(
      tester,
      settingsState(),
      store: store,
      calendar: calendar,
    );
  }

  Finder inRow(String text) => find.descendant(
    of: find.byType(CalendarNamesRow),
    matching: find.textContaining(text),
  );

  Future<bool> stored() async => (await store.read()).namesFromCalendar;

  Future<void> choose(WidgetTester tester, String option) async {
    await tester.tap(find.text('Names from calendar'));
    await tester.pumpAndSettle();
    await tester.tap(inSheet(find.text(option)));
    await tester.pumpAndSettle();
  }

  /// The user goes to another app, or to the phone's settings, and returns.
  Future<void> comeBack(WidgetTester tester) async {
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
  }

  setUp(() => calendar = FakeCalendarPort());

  testWidgets('is off, and the phone is not asked about it', (tester) async {
    await pump(tester);
    expect(inRow('Off'), findsOneWidget);
    expect(inRow('no access'), findsNothing);
    await comeBack(tester);
    expect(calendar.looks + calendar.requests, 0);
  });

  testWidgets('turning it on asks, and once allowed it is on', (tester) async {
    await pump(tester);
    await choose(tester, 'On');
    expect(calendar.requests, 1);
    expect(await stored(), isTrue);
    expect(inRow('On'), findsOneWidget);
    expect(inRow('no access'), findsNothing);

    await choose(tester, 'Off');
    expect(await stored(), isFalse);
    expect(inRow('Off'), findsOneWidget);
  });

  testWidgets('refused, it stays off and says why', (tester) async {
    calendar.answer = CalendarAccess.denied;
    await pump(tester);
    await choose(tester, 'On');
    expect(await stored(), isFalse);
    expect(inRow('Off'), findsOneWidget);
    expect(inRow('no access to the calendar, so this stays off'), findsOne);
    expect(inRow('Open phone settings'), findsNothing);

    // Off was a choice this time, and needs no reason.
    await choose(tester, 'Off');
    expect(inRow('no access'), findsNothing);
  });

  testWidgets('a phone that cannot be asked counts as a refusal', (
    tester,
  ) async {
    await pump(tester);
    calendar.failure = PlatformException(code: 'busy');
    await choose(tester, 'On');
    expect(await stored(), isFalse);
    expect(inRow('so this stays off'), findsOne);
  });

  testWidgets('refused for good, it leads to the phone settings, and is on '
      'when allowed there', (tester) async {
    const permissions = MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    final opened = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(permissions, (call) async {
        opened.add(call.method);
        return true;
      });
    addTearDown(() => messenger.setMockMethodCallHandler(permissions, null));

    calendar.answer = CalendarAccess.blocked;
    await pump(tester);
    await choose(tester, 'On');
    expect(await stored(), isFalse);
    expect(inRow("Allow it in the phone's settings"), findsOne);

    await tester.tap(find.text('Open phone settings'));
    await tester.pumpAndSettle();
    expect(opened, ['openAppSettings']);

    // Back without having allowed it. Android only says "denied" here.
    calendar.allowed = CalendarAccess.denied;
    await comeBack(tester);
    expect(inRow('Open phone settings'), findsOne);
    expect(await stored(), isFalse);

    calendar.allowed = CalendarAccess.granted;
    await comeBack(tester);
    expect(await stored(), isTrue);
    expect(inRow('On'), findsOneWidget);
    expect(inRow('Open phone settings'), findsNothing);
  });

  testWidgets('withdrawn, it says what that costs and asks again', (
    tester,
  ) async {
    await pump(tester, on: true);
    expect(inRow('On'), findsOneWidget);
    expect(inRow('named by their time'), findsOne);
    expect(calendar.requests, 0, reason: 'nobody is asked for looking');

    // Android has stopped asking: the way back is in its settings.
    calendar.answer = CalendarAccess.blocked;
    await tester.tap(find.text('Allow the calendar'));
    await tester.pumpAndSettle();
    expect(find.text('Allow the calendar'), findsNothing);
    expect(inRow('Open phone settings'), findsOne);
    expect(await stored(), isTrue, reason: 'it was not turned off');

    calendar.allowed = CalendarAccess.granted;
    await comeBack(tester);
    expect(inRow('no access'), findsNothing);
    expect(inRow('Open phone settings'), findsNothing);
  });

  testWidgets('withdrawn while Settings is open, it says so on return', (
    tester,
  ) async {
    calendar.allowed = CalendarAccess.granted;
    await pump(tester, on: true);
    expect(inRow('no access'), findsNothing);
    calendar.allowed = CalendarAccess.denied;
    await comeBack(tester);
    expect(inRow('no access'), findsOne);
  });
}
