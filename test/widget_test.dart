import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/minute_app.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/app/theme/tokens.dart';
import 'package:minute/core/settings/preferences_store.dart';
import 'package:minute/features/app_lock/app_lock_controller.dart';
import 'package:minute/features/library/recording.dart';
import 'support/app_lock.dart';
import 'support/fakes.dart';
import 'support/index.dart';

/// The app shell and the theme. Screen behaviour is covered per screen —
/// `test/features/library/minutes_screen_test.dart` and friends.
///
/// Every destination's stream is overridden rather than backed by a real
/// database: `path_provider` has no implementation in a widget test, and
/// drift's query streams schedule a zero-duration timer when cancelled at
/// unmount that `flutter_test` reports as a pending timer no amount of pumping
/// clears.
///
/// The shell builds both subtrees eagerly — that is what `IndexedStack`
/// is for — so adding a destination means adding its overrides here too.
Widget _app({
  List<RecordingSummary> recordings = const [],
}) => ProviderScope(
  overrides: [
    fakeModelTransfers(),
    appLockProvider.overrideWithValue(unusedAppLock()),
    // Not a first launch. That one is `test/app/home_test.dart`.
    preferencesStoreProvider.overrideWithValue(
      InMemoryPreferencesStore({PreferenceKey.onboardingSeen: 'true'}),
    ),
    recordingsProvider.overrideWith((ref) => Stream.value(recordings)),
    askThreadsProvider.overrideWith((ref) => Stream.value(const [])),
    ...indexOverrides(),
  ],
  child: const MinuteApp(),
);

void main() {
  testWidgets('the app boots to the recordings with the record bar', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('Recordings'), findsWidgets);
    expect(find.text('Record'), findsOneWidget);
  });

  testWidgets('dark mode resolves without exception', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(platformBrightness: Brightness.dark),
        child: _app(),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('theme uses the token palette rather than Material defaults', () {
    final light = MinuteTheme.light();
    final dark = MinuteTheme.dark();

    expect(light.scaffoldBackgroundColor, MinuteColors.light.void_);
    expect(dark.scaffoldBackgroundColor, MinuteColors.dark.void_);
    expect(light.colorScheme.primary, MinuteColors.light.bright);
  });

  test('depth strategy is rules, not elevation', () {
    // The design has no cards; a stray one should at least not look like one.
    // Sheets are the only thing allowed to float.
    final light = MinuteTheme.light();
    expect(light.cardTheme.elevation, 0);
    expect(light.appBarTheme.elevation, 0);
    expect(light.appBarTheme.scrolledUnderElevation, 0);
  });
}
