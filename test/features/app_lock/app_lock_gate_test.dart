import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/minute_root.dart';
import 'package:minute/core/result.dart';
import 'package:minute/core/settings/preferences_store.dart';
import 'package:minute/features/app_lock/app_lock.dart';
import 'package:minute/features/app_lock/app_lock_controller.dart';
import 'package:minute/features/app_lock/device_authenticator.dart';
import 'package:minute/features/app_lock/ui/app_lock_gate.dart';
import 'package:minute/features/app_lock/ui/lock_cover.dart';
import 'package:minute/features/backup/archive_swap.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/capture/capture_session.dart';

import '../../support/app_lock.dart';

class _Recorder extends CaptureController {
  void becomes(CaptureStatus status, Duration elapsed) =>
      state = RecordCapturing(
        CaptureState(status: status, recordingId: 1, elapsed: elapsed),
      );

  void fails(AppFailure failure) => state = RecordFailed(failure);

  void rests() => state = const RecordIdle();

  void prepares() => state = const RecordPreparing();
}

/// A page with things on it nobody may reach, and a page over it.
class _Private extends StatelessWidget {
  const _Private({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        TextButton(onPressed: onTap, child: const Text('Kitchen renovation')),
        const TextField(),
        TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => const AlertDialog(content: Text('What Anna said')),
          ),
          child: const Text('Open'),
        ),
      ],
    ),
  );
}

void main() {
  late LockFixture fixture;
  late _Recorder recorder;
  late int taps;
  late List<bool> backIsOurs;
  setUp(() {
    fixture = LockFixture();
    recorder = _Recorder();
    taps = 0;
    backIsOurs = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
            backIsOurs.add(call.arguments as bool);
          }
          return null;
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );

  /// The app, in a container of its own: a scope inside [MinuteRoot]'s would
  /// share everything it does not override, the real database with it.
  Widget app({required bool on}) {
    final container = ProviderContainer(
      overrides: [
        appLockProvider.overrideWithValue(fixture.lock),
        captureControllerProvider.overrideWith(() => recorder),
        preferencesStoreProvider.overrideWithValue(
          InMemoryPreferencesStore({
            PreferenceKey.appLock: storedFlag(value: on),
          }),
        ),
      ],
    );
    addTearDown(container.dispose);
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: _Private(onTap: () => taps++),
        builder: (context, child) =>
            AppLockGate(child: child ?? const SizedBox.shrink()),
      ),
    );
  }

  Future<void> open(WidgetTester tester, {required bool on}) async {
    await tester.pumpWidget(
      MinuteRoot(
        settle: () async => const NothingToSwap(),
        replace: (_) async => const NothingToSwap(),
        lock: fixture.lock,
        app: app(on: on),
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  }

  Future<void> answer(WidgetTester tester, AuthResult result) async {
    fixture.phone.answer(result);
    await tester.pumpAndSettle();
  }

  void goAway(WidgetTester tester) => fixture.goAway(
    const Duration(minutes: 5),
    say: tester.binding.handleAppLifecycleStateChanged,
  );

  /// In what a screen reader is given. Not `find.bySemanticsLabel`: that one
  /// asks the widget, which remembers a node after it has left the tree.
  SemanticsFinder inTheTree(String label) =>
      find.semantics.byLabel(RegExp(label));

  testWidgets('off, the app is as it was', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester, on: false);
    expect(find.byType(LockCover), findsNothing);
    expect(inTheTree('Kitchen renovation'), findsOneWidget);
    await tester.tap(find.text('Kitchen renovation'));
    expect(taps, 1);
    semantics.dispose();
  });

  testWidgets('locked, nothing underneath can be read or pressed', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester, on: true);
    expect(find.text('Locked'), findsOneWidget);
    expect(inTheTree('Kitchen renovation'), findsNothing);
    expect(inTheTree('Unlock'), findsOneWidget);
    await tester.tap(find.text('Kitchen renovation'), warnIfMissed: false);
    expect(taps, 0);

    await answer(tester, const AuthPassed());
    expect(find.byType(LockCover), findsNothing);
    expect(inTheTree('Kitchen renovation'), findsOneWidget);
    await tester.tap(find.text('Kitchen renovation'));
    expect(taps, 1);
    semantics.dispose();
  });

  testWidgets('a dialog is under the cover too', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester, on: true);
    await answer(tester, const AuthPassed());
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(inTheTree('What Anna said'), findsOneWidget);

    goAway(tester);
    await tester.pumpAndSettle();
    expect(find.byType(LockCover), findsOneWidget);
    expect(inTheTree('What Anna said'), findsNothing);
    semantics.dispose();
  });

  testWidgets('a keyboard reaches nothing underneath', (tester) async {
    await open(tester, on: true);
    await answer(tester, const AuthPassed());
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);

    goAway(tester);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    // Neither does one that is plugged in.
    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
    }
    expect(taps, 0);
    expect(find.text('What Anna said'), findsNothing);
  });

  testWidgets('a snack bar for the page does not appear on the cover', (
    tester,
  ) async {
    await open(tester, on: true);
    ScaffoldMessenger.of(tester.element(find.byType(_Private))).showSnackBar(
      const SnackBar(content: Text('Deleted “Kitchen renovation”')),
    );
    await tester.pump();
    expect(find.text('Deleted “Kitchen renovation”'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(LockCover),
        matching: find.text('Deleted “Kitchen renovation”'),
      ),
      findsNothing,
    );
  });

  testWidgets('Back leaves the app, and the page underneath stays', (
    tester,
  ) async {
    await open(tester, on: true);
    await answer(tester, const AuthPassed());
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(backIsOurs.last, isTrue);

    goAway(tester);
    await tester.pumpAndSettle();
    expect(backIsOurs.last, isFalse, reason: 'the gesture is the system’s');
    // An older Android asks all the same.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(fixture.window.left, 1);
    expect(find.text('What Anna said'), findsOneWidget);

    await answer(tester, const AuthPassed());
    expect(backIsOurs.last, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(fixture.window.left, 1);
    expect(find.text('What Anna said'), findsNothing);
  });

  testWidgets('asks by itself once, and after that when it is told to', (
    tester,
  ) async {
    await open(tester, on: true);
    expect(fixture.phone.prompts, hasLength(1));
    await answer(tester, const AuthFailed('Too many tries. Wait a minute.'));
    await tester.pump(const Duration(minutes: 1));
    expect(fixture.phone.prompts, hasLength(1));
    expect(find.text('Too many tries. Wait a minute.'), findsOneWidget);

    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(fixture.phone.prompts, hasLength(2));
    expect(find.text('Too many tries. Wait a minute.'), findsNothing);
  });

  testWidgets('says that the microphone is open, and stops nothing', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester, on: true);
    expect(find.text('RECORDING'), findsNothing);

    recorder.becomes(CaptureStatus.recording, const Duration(seconds: 252));
    await tester.pump();
    expect(find.text('RECORDING'), findsOneWidget);
    expect(find.text('04:12'), findsOneWidget);
    expect(inTheTree('Recording, 04:12'), findsOneWidget);
    expect(find.textContaining('Stop'), findsNothing);

    recorder.becomes(CaptureStatus.paused, const Duration(seconds: 253));
    await tester.pump();
    expect(find.text('RECORDING'), findsNothing);
    expect(inTheTree('Paused, 04:13'), findsOneWidget);
    semantics.dispose();
  });

  group('Record that was pressed under the cover and began nothing', () {
    const failure = AppFailure(
      FailureKind.permissionDenied,
      'Minute may not use the microphone.',
    );
    final line = find.text('Not recording. Unlock to see why.');

    testWidgets('is said, without the reason, until the unlock', (
      tester,
    ) async {
      await open(tester, on: true);
      expect(line, findsNothing);
      recorder.fails(failure);
      await tester.pump();
      expect(line, findsOneWidget);
      expect(find.textContaining('microphone'), findsNothing);
      expect(find.text('RECORDING'), findsNothing);

      await answer(tester, const AuthPassed());
      goAway(tester);
      await tester.pumpAndSettle();
      expect(find.text('Locked'), findsOneWidget);
      expect(line, findsNothing, reason: 'they have been on the page since');
    });

    testWidgets('is not said any more once one begins', (tester) async {
      await open(tester, on: true);
      recorder.fails(failure);
      await tester.pump();
      expect(line, findsOneWidget);

      recorder.prepares();
      await tester.pump();
      expect(line, findsNothing);
      recorder.becomes(CaptureStatus.recording, Duration.zero);
      await tester.pump();
      expect(line, findsNothing);
      expect(find.text('RECORDING'), findsOneWidget);
    });

    testWidgets('is not one that failed before the lock fell', (tester) async {
      await open(tester, on: true);
      await answer(tester, const AuthPassed());
      recorder.fails(failure);
      await tester.pump();
      goAway(tester);
      await tester.pumpAndSettle();
      expect(find.text('Locked'), findsOneWidget);
      expect(line, findsNothing);
    });
  });

  group('a recording that ended by itself', () {
    const ended = RecordingEnded(
      FailureKind.storageFull,
      'The recording of Anna ended: this phone is full.',
    );
    final line = find.text('The recording has ended. Unlock to see it.');

    testWidgets('is said where the recording was, until the unlock', (
      tester,
    ) async {
      await open(tester, on: true);
      recorder.becomes(CaptureStatus.recording, const Duration(minutes: 4));
      await tester.pump();
      expect(find.text('RECORDING'), findsOneWidget);

      recorder.fails(ended);
      await tester.pump();
      expect(find.text('RECORDING'), findsNothing);
      expect(line, findsOneWidget);
      expect(find.textContaining('Not recording'), findsNothing);
      expect(find.textContaining('Anna'), findsNothing);

      await answer(tester, const AuthPassed());
      goAway(tester);
      await tester.pumpAndSettle();
      expect(find.text('Locked'), findsOneWidget);
      expect(line, findsNothing);
    });

    testWidgets('is said as well when the session finished without a failure', (
      tester,
    ) async {
      await open(tester, on: true);
      const length = Duration(minutes: 4);
      recorder.becomes(CaptureStatus.interrupted, length);
      await tester.pump();
      for (final status in [CaptureStatus.finishing, CaptureStatus.done]) {
        recorder.becomes(status, length);
        await tester.pump();
        expect(line, findsOneWidget);
      }
      recorder.rests();
      await tester.pump();
      expect(line, findsOneWidget);
    });

    testWidgets('gives way to a new one', (tester) async {
      await open(tester, on: true);
      recorder
        ..becomes(CaptureStatus.recording, Duration.zero)
        ..fails(ended);
      await tester.pump();
      expect(line, findsOneWidget);
      recorder.prepares();
      await tester.pump();
      expect(line, findsNothing);
    });

    testWidgets('while they were away is said when they are back', (
      tester,
    ) async {
      await open(tester, on: true);
      await answer(tester, const AuthPassed());
      recorder.becomes(CaptureStatus.recording, const Duration(minutes: 4));
      final tell = tester.binding.handleAppLifecycleStateChanged;
      LockFixture.leavingStates.forEach(tell);
      recorder.fails(ended);
      fixture.now = fixture.now.add(const Duration(minutes: 5));
      LockFixture.returningStates.forEach(tell);
      await tester.pumpAndSettle();
      expect(find.text('Locked'), findsOneWidget);
      expect(line, findsOneWidget);
    });

    testWidgets('and was seen to, without a lock, is not said later', (
      tester,
    ) async {
      await open(tester, on: true);
      await answer(tester, const AuthPassed());
      recorder.becomes(CaptureStatus.recording, const Duration(minutes: 4));
      final tell = tester.binding.handleAppLifecycleStateChanged;
      LockFixture.leavingStates.forEach(tell);
      recorder.fails(ended);
      // Back within the minute: the page says it.
      LockFixture.returningStates.forEach(tell);
      await tester.pumpAndSettle();
      expect(find.byType(LockCover), findsNothing);

      goAway(tester);
      await tester.pumpAndSettle();
      expect(find.text('Locked'), findsOneWidget);
      expect(line, findsNothing);
    });

    testWidgets('is not one they stopped, saved while they were away', (
      tester,
    ) async {
      await open(tester, on: true);
      await answer(tester, const AuthPassed());
      const length = Duration(minutes: 4);
      recorder
        ..becomes(CaptureStatus.recording, length)
        ..becomes(CaptureStatus.finishing, length);
      await tester.pump();
      final tell = tester.binding.handleAppLifecycleStateChanged;
      LockFixture.leavingStates.forEach(tell);
      recorder
        ..becomes(CaptureStatus.done, length)
        ..rests();
      fixture.now = fixture.now.add(const Duration(minutes: 5));
      LockFixture.returningStates.forEach(tell);
      await tester.pumpAndSettle();
      expect(find.text('Locked'), findsOneWidget);
      expect(line, findsNothing);
    });
  });

  testWidgets('a setting that cannot be read keeps nobody out', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appLockProvider.overrideWithValue(fixture.lock),
          preferencesStoreProvider.overrideWithValue(_Broken()),
        ],
        child: MaterialApp(
          home: const Text('page'),
          builder: (context, child) =>
              AppLockGate(child: child ?? const SizedBox.shrink()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(fixture.lock.state, AppLockState.unlocked);
  });
}

class _Broken extends InMemoryPreferencesStore {
  @override
  Future<Preferences> read() => Future.error(StateError('disk'));
}
