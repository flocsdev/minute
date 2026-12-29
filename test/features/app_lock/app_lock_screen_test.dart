import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/core/settings/preferences_store.dart';
import 'package:minute/features/app_lock/app_lock_controller.dart';
import 'package:minute/features/app_lock/device_authenticator.dart';
import 'package:minute/features/app_lock/ui/app_lock_screen.dart';

import '../../support/app_lock.dart';
import '../../support/log_capture.dart';

void main() {
  late LockFixture fixture;
  late _Store store;
  setUp(() {
    fixture = LockFixture()..lock.lifecycleChanged(AppLifecycleState.resumed);
    store = _Store();
  });

  /// With the lock already passed, when it is [on].
  Future<void> open(
    WidgetTester tester, {
    bool on = false,
    Widget home = const AppLockScreen(),
  }) async {
    tester.view
      ..physicalSize = const Size(400, 1200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await store.put(PreferenceKey.appLock, storedFlag(value: on));
    fixture.lock.follow(on: false);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appLockProvider.overrideWithValue(fixture.lock),
          preferencesStoreProvider.overrideWithValue(store),
          preferencesProvider.overrideWith((ref) => store.watch()),
        ],
        child: MaterialApp(theme: MinuteTheme.light(), home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> answer(WidgetTester tester, AuthResult result) async {
    fixture.phone.answer(result);
    await tester.pumpAndSettle();
  }

  Future<bool> stored() async => (await store.read()).appLock;

  testWidgets('is honest about what it is not', (tester) async {
    await open(tester);
    expect(
      find.text(
        'It keeps someone holding your unlocked phone out of Minute. It does '
        'not encrypt what is stored.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('more than a minute'), findsOneWidget);
  });

  testWidgets('goes on once the unlock was passed, and not before', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();
    expect(fixture.phone.prompts, ['Turn on app lock']);
    expect(await stored(), isFalse);
    expect(find.text('Off'), findsOneWidget);

    await answer(tester, const AuthPassed());
    expect(await stored(), isTrue);
    expect(find.text('On'), findsOneWidget);
    // It guards from now on, and not against whoever just turned it on.
    expect(fixture.lock.isCovered, isFalse);
    fixture.goAway(const Duration(minutes: 5));
    expect(fixture.lock.isCovered, isTrue);
  });

  testWidgets('goes off once the unlock was passed, and not before', (
    tester,
  ) async {
    await open(tester, on: true);
    await tester.tap(find.text('On'));
    await tester.pumpAndSettle();
    expect(fixture.phone.prompts, ['Turn off app lock']);
    await answer(tester, const AuthCancelled());
    expect(await stored(), isTrue);

    await tester.tap(find.text('On'));
    await tester.pumpAndSettle();
    await answer(tester, const AuthPassed());
    expect(await stored(), isFalse);
    fixture.goAway(const Duration(minutes: 5));
    expect(fixture.lock.isCovered, isFalse);
  });

  testWidgets('says why it did not change, until the next try', (tester) async {
    await open(tester);
    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();
    await answer(tester, const AuthFailed('Too many tries.'));
    expect(find.text('Too many tries.'), findsOneWidget);
    expect(await stored(), isFalse);

    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();
    expect(find.text('Too many tries.'), findsNothing);
  });

  testWidgets('a setting that could not be saved is not followed', (
    tester,
  ) async {
    await open(tester);
    store.broken = true;
    final lines = await printedBy(() async {
      await tester.tap(find.text('Off'));
      await tester.pumpAndSettle();
      await answer(tester, const AuthPassed());
    });
    expect(lines.join('\n'), contains('could not save the setting'));
    expect(find.text("Couldn't save that. Try again."), findsOneWidget);
    fixture.goAway(const Duration(minutes: 5));
    expect(fixture.lock.isCovered, isFalse);
  });

  testWidgets('cannot be turned on without a screen lock, until there is one', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    fixture.phone.screenLock = false;
    await open(tester);
    final line = find.text('Set a screen lock on this phone first.');
    expect(line, findsOneWidget);
    expect(
      tester.getSemantics(find.text('Off')),
      isSemantics(
        label: 'App lock',
        hasToggledState: true,
        isToggled: false,
        hasEnabledState: true,
        isEnabled: false,
      ),
    );
    await tester.tap(find.text('Off'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(fixture.phone.prompts, isEmpty);

    // Off to the phone's settings, and back.
    fixture.phone.screenLock = true;
    fixture.goAway(
      const Duration(seconds: 30),
      say: tester.binding.handleAppLifecycleStateChanged,
    );
    await tester.pumpAndSettle();
    expect(line, findsNothing);
    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();
    expect(fixture.phone.prompts, hasLength(1));
    semantics.dispose();
  });

  group('on, and the phone has no screen lock left', () {
    setUp(() => fixture.phone.screenLock = false);
    final why = find.textContaining('so Minute is not locked');

    testWidgets('it says so, and can be turned off without a pass', (
      tester,
    ) async {
      await open(tester, on: true);
      expect(why, findsOneWidget);

      await tester.tap(find.text('On'));
      await tester.pumpAndSettle();
      expect(fixture.phone.prompts, isEmpty);
      expect(await stored(), isFalse);
      expect(why, findsNothing);
      // And not on again, until there is one.
      expect(
        find.text('Set a screen lock on this phone first.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Off'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(await stored(), isFalse);
    });

    testWidgets('it takes the pass if there is one again by then', (
      tester,
    ) async {
      await open(tester, on: true);
      fixture.phone.screenLock = true;
      await tester.tap(find.text('On'));
      await tester.pumpAndSettle();
      expect(fixture.phone.prompts, ['Turn off app lock']);
      expect(await stored(), isTrue);
      await answer(tester, const AuthCancelled());
      expect(await stored(), isTrue);
    });
  });

  testWidgets('a phone that does not answer is not one without a screen lock', (
    tester,
  ) async {
    await printedBy(() async {
      fixture.phone.failure = StateError('no activity');
      await open(tester, on: true);
      await tester.tap(find.text('On'));
      await tester.pumpAndSettle();
    });
    expect(await stored(), isTrue);
    expect(find.textContaining("unlock didn't open"), findsOneWidget);
  });

  testWidgets('its row in Settings says how it stands', (tester) async {
    await open(tester, home: const Scaffold(body: AppLockRow()));
    expect(find.text('Off'), findsOneWidget);
    await store.put(PreferenceKey.appLock, storedFlag(value: true));
    await tester.pumpAndSettle();
    expect(find.text('On'), findsOneWidget);
    await tester.tap(find.text('App lock'));
    await tester.pumpAndSettle();
    expect(find.byType(AppLockScreen), findsOneWidget);
  });
}

class _Store extends InMemoryPreferencesStore {
  bool broken = false;

  @override
  Future<void> put(String key, String value) =>
      broken ? Future.error(StateError('disk')) : super.put(key, value);
}
