import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/minute_app.dart';
import 'package:minute/app/shell.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/result.dart';
import 'package:minute/core/settings/preferences_store.dart';
import 'package:minute/features/app_lock/app_lock.dart';
import 'package:minute/features/app_lock/app_lock_controller.dart';
import 'package:minute/features/app_lock/device_authenticator.dart';
import 'package:minute/features/app_lock/ui/lock_cover.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/capture/quick_start.dart';
import 'package:minute/features/import/import_providers.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/onboarding/ui/onboarding_screen.dart';
import 'package:minute/features/settings/model_bundle.dart';

import '../support/app_lock.dart';
import '../support/fakes.dart';
import '../support/index.dart';

/// What the app opens on, over a real database. The shell's own streams are
/// overridden, as in `widget_test.dart`: drift's leave a timer behind.
class _NoImports extends ImportController {
  @override
  Future<void> start() async {}
}

/// Preferences that take their time.
class _Slow extends InMemoryPreferencesStore {
  final answer = Completer<void>();

  @override
  Future<Preferences> read() async {
    await answer.future;
    return super.read();
  }
}

/// Counts what it is asked to start, and starts nothing.
class _Recorder extends CaptureController {
  int starts = 0;

  /// Set to make every start end like this.
  AppFailure? failure;

  @override
  Future<void> start() async {
    starts++;
    if (failure case final failure?) state = RecordFailed(failure);
  }
}

void main() {
  late AppDatabase db;
  late bool keepsSelections;
  late FakeQuickStartPort outside;
  late _Recorder recorder;
  late LockFixture locked;
  setUp(() {
    db = AppDatabase.memory();
    keepsSelections = false;
    outside = FakeQuickStartPort();
    recorder = _Recorder();
    locked = LockFixture()..lock.lifecycleChanged(AppLifecycleState.resumed);
  });
  tearDown(() => db.close());

  Widget app({PreferencesStore? preferences}) => ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      appLockProvider.overrideWithValue(locked.lock),
      if (preferences != null)
        preferencesStoreProvider.overrideWithValue(preferences),
      fakeModelTransfers(),
      quickStartPortProvider.overrideWithValue(outside),
      captureControllerProvider.overrideWith(() => recorder),
      currentSelectionsProvider.overrideWith((ref) => keepsSelections = true),
      importControllerProvider.overrideWith(_NoImports.new),
      chunkDirectoryProvider.overrideWith((ref) async => Directory.systemTemp),
      embeddingQueueProvider.overrideWith((ref) async => null),
      llmReadinessProvider.overrideWithValue(LlmReadiness.notDownloaded),
      speechBundleProvider.overrideWith((ref) => const Stream.empty()),
      speechSetupBundleProvider.overrideWith((ref) => const Stream.empty()),
      summaryBundleProvider.overrideWith((ref) => Stream.value(null)),
      searchBundleProvider.overrideWith((ref) => Stream.value(null)),
      recordingsProvider.overrideWith((ref) => Stream.value(const [])),
      askThreadsProvider.overrideWith((ref) => Stream.value(const [])),
      ...indexOverrides(),
    ],
    child: const MinuteApp(),
  );

  /// Ends a test that got as far as the archive. It goes on watching the
  /// settings, and drift's stream leaves a timer when it is let go of.
  Future<void> letGo(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  testWidgets('a fresh database opens on the set-up, and finishing it on the '
      'archive', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingScreen), findsOneWidget);
    // In place of the shell: no tabs, nothing to record with.
    expect(find.byType(AppShell), findsNothing);
    expect(find.text('Record'), findsNothing);
    // What arrives from here on is used from the first recording.
    expect(keepsSelections, isTrue);

    for (final action in ['Set up', 'Continue', 'Start']) {
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }
    expect(find.byType(OnboardingScreen), findsNothing);
    expect(find.byType(AppShell), findsOneWidget);
    expect(find.text('Record'), findsOneWidget);

    final written = await DriftPreferencesStore(db).read();
    expect(written.onboardingSeen, isTrue);
    expect(written.retainAudio, isTrue);

    await letGo(tester);
  });

  testWidgets('a database with a recording in it opens on the archive', (
    tester,
  ) async {
    await DriftRecordingRepository(db).startRecording(
      uuid: 'r1',
      title: 'Kitchen renovation',
      startedAt: DateTime(2026, 7, 21),
      asrModelId: 'm',
      effectiveSampleRate: 16000,
    );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.byType(AppShell), findsOneWidget);
    expect(find.byType(OnboardingScreen), findsNothing);
    await letGo(tester);
  });

  testWidgets('neither is shown before it is known which', (tester) async {
    final preferences = _Slow();
    await tester.pumpWidget(app(preferences: preferences));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AppShell), findsNothing);
    expect(find.byType(OnboardingScreen), findsNothing);
    expect(tester.takeException(), isNull);

    preferences.answer.complete();
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingScreen), findsOneWidget);
  });

  group('Record, pressed outside the app', () {
    // A haptic comes first, and nothing here answers.
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    setUp(
      () => messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => null,
      ),
    );
    tearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    testWidgets('starts a recording as soon as there is a Record to press, and '
        'once', (tester) async {
      final preferences = _Slow();
      await preferences.put(
        PreferenceKey.onboardingSeen,
        storedFlag(value: true),
      );
      outside.request();
      await tester.pumpWidget(app(preferences: preferences));
      await tester.pump(const Duration(seconds: 1));
      expect(outside.waiting, isTrue);
      expect(recorder.starts, 0);

      preferences.answer.complete();
      await tester.pumpAndSettle();
      expect(find.byType(AppShell), findsOneWidget);
      expect(outside.waiting, isFalse);
      expect(recorder.starts, 1);
    });

    testWidgets('opens the set-up when that was never done, and is not made up '
        'for afterwards', (tester) async {
      outside.request();
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreen), findsOneWidget);
      // And once more, half way through it.
      await tester.tap(find.text('Set up'));
      await tester.pumpAndSettle();
      outside.request();
      await tester.pumpAndSettle();
      expect(outside.waiting, isFalse);

      for (final action in ['Continue', 'Start']) {
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
      }
      expect(find.byType(AppShell), findsOneWidget);
      expect(recorder.starts, 0);

      outside.request();
      await tester.pumpAndSettle();
      expect(recorder.starts, 1);
      await letGo(tester);
    });

    testWidgets('starts one recording while the app is locked, and leaves it '
        'locked', (tester) async {
      final preferences = InMemoryPreferencesStore({
        PreferenceKey.onboardingSeen: 'true',
        PreferenceKey.appLock: 'true',
      });
      await tester.pumpWidget(app(preferences: preferences));
      await tester.pumpAndSettle();
      expect(locked.lock.state, AppLockState.locked);

      outside.request();
      await tester.pumpAndSettle();
      expect(recorder.starts, 1);
      expect(find.byType(LockCover), findsOneWidget);
      expect(locked.lock.state, AppLockState.locked);

      locked.phone.answer(const AuthPassed());
      await tester.pumpAndSettle();
      expect(find.byType(LockCover), findsNothing);
      expect(recorder.starts, 1);
    });

    testWidgets('that starts nothing while the app is locked says so on the '
        'lock, and why after it', (tester) async {
      recorder.failure = const AppFailure(
        FailureKind.permissionDenied,
        'Minute may not use the microphone.',
      );
      await tester.pumpWidget(
        app(
          preferences: InMemoryPreferencesStore({
            PreferenceKey.onboardingSeen: 'true',
            PreferenceKey.appLock: 'true',
          }),
        ),
      );
      await tester.pumpAndSettle();
      outside.request();
      await tester.pumpAndSettle();
      final said = find.text('Not recording. Unlock to see why.');
      expect(recorder.starts, 1);
      expect(said, findsOneWidget);

      locked.phone.answer(const AuthPassed());
      await tester.pumpAndSettle();
      expect(said, findsNothing);
      expect(
        find.text('Minute may not use the microphone.').hitTestable(),
        findsOneWidget,
      );
    });
  });

  group('the app lock', () {
    PreferencesStore preferences({required bool on}) =>
        InMemoryPreferencesStore({
          PreferenceKey.onboardingSeen: 'true',
          PreferenceKey.appLock: storedFlag(value: on),
        });

    testWidgets('never covers the set-up', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.byType(LockCover), findsNothing);
      expect(locked.phone.prompts, isEmpty);
    });

    testWidgets('covers the archive from the first frame it could be seen in', (
      tester,
    ) async {
      await tester.pumpWidget(app(preferences: preferences(on: true)));
      expect(find.byType(LockCover), findsOneWidget);
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 1));
        expect(find.byType(LockCover), findsOneWidget);
      }
      expect(find.byType(AppShell), findsOneWidget);
      expect(find.text('Locked'), findsOneWidget);
    });

    testWidgets('that has nothing to lock with opens, and says why until it '
        'has been read', (tester) async {
      locked.phone.screenLock = false;
      await tester.pumpWidget(app(preferences: preferences(on: true)));
      await tester.pumpAndSettle();
      expect(find.byType(LockCover), findsNothing);
      final notice = find.text(
        'This phone no longer has a screen lock, so Minute is not locked.',
      );
      expect(notice, findsOneWidget);
      await tester.pump(const Duration(minutes: 1));
      expect(notice, findsOneWidget);

      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(notice, findsNothing);
      locked.goAway(const Duration(minutes: 5));
      await tester.pumpAndSettle();
      expect(notice, findsNothing);
    });
  });
}
