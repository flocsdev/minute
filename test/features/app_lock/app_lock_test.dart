import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:minute/features/app_lock/app_lock.dart';
import 'package:minute/features/app_lock/device_authenticator.dart';

import '../../support/app_lock.dart';
import '../../support/log_capture.dart';

void main() {
  late LockFixture fixture;
  late AppLock lock;
  setUp(() {
    fixture = LockFixture();
    lock = fixture.lock;
    // The gate's part: the cover says that it is up whenever something changed.
    lock.addListener(lock.coverShown);
  });

  const minute = Duration(minutes: 1);

  Future<void> start({required bool on}) async {
    lock
      ..lifecycleChanged(AppLifecycleState.resumed)
      ..follow(on: on);
    await pumpEventQueue();
  }

  Future<void> answer(AuthResult result) async {
    fixture.phone.answer(result);
    await pumpEventQueue();
  }

  /// On, and past the lock of the cold start.
  Future<void> startUnlocked() async {
    await start(on: true);
    await answer(const AuthPassed());
    expect(lock.state, AppLockState.unlocked);
    fixture.phone.prompts.clear();
  }

  group('a cold start', () {
    test('shows nothing until the setting is known', () {
      lock.lifecycleChanged(AppLifecycleState.resumed);
      expect(lock.state, AppLockState.undecided);
      expect(lock.cover, LockCoverKind.blank);
      expect(fixture.phone.prompts, isEmpty);
    });

    test('is locked when the lock is on, and asks once', () async {
      await start(on: true);
      expect(lock.state, AppLockState.locked);
      expect(lock.cover, LockCoverKind.locked);
      expect(fixture.phone.prompts, ['Unlock Minute']);
    });

    test('is open when it is off', () async {
      await start(on: false);
      expect(lock.state, AppLockState.unlocked);
      expect(lock.isCovered, isFalse);
      expect(fixture.phone.prompts, isEmpty);
      expect(fixture.window.concealed, isEmpty);
    });

    test('asks once the app is in front, and not before', () async {
      lock
        ..lifecycleChanged(AppLifecycleState.inactive)
        ..follow(on: true);
      await pumpEventQueue();
      expect(lock.state, AppLockState.locked);
      expect(fixture.phone.prompts, isEmpty);

      lock.lifecycleChanged(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(fixture.phone.prompts, hasLength(1));
    });
  });

  group('the prompt', () {
    test('opens the app when it is passed', () async {
      await start(on: true);
      await answer(const AuthPassed());
      expect(lock.state, AppLockState.unlocked);
    });

    test(
      'leaves it locked when it is backed out of, and says nothing',
      () async {
        await start(on: true);
        await answer(const AuthCancelled());
        expect(lock.state, AppLockState.locked);
        expect(lock.failure, isNull);
      },
    );

    test(
      'leaves it locked when it fails, and says why until the next try',
      () async {
        await start(on: true);
        await answer(const AuthFailed('Too many tries.'));
        expect(lock.state, AppLockState.locked);
        expect(lock.failure, 'Too many tries.');

        final again = lock.unlock();
        await pumpEventQueue();
        expect(lock.failure, isNull);
        await answer(const AuthPassed());
        await again;
        expect(lock.state, AppLockState.unlocked);
      },
    );

    test('does not come back by itself', () async {
      await start(on: true);
      for (var i = 0; i < 3; i++) {
        // What the phone does around its own prompt.
        lock.lifecycleChanged(AppLifecycleState.inactive);
        if (i == 0) await answer(const AuthCancelled());
        lock.lifecycleChanged(AppLifecycleState.resumed);
        await pumpEventQueue();
      }
      expect(fixture.phone.prompts, hasLength(1));
    });

    test('does not come back when it was a screen of its own and took a '
        'while', () async {
      await start(on: true);
      LockFixture.leavingStates.forEach(lock.lifecycleChanged);
      fixture.now = fixture.now.add(minute * 5);
      LockFixture.returningStates.forEach(lock.lifecycleChanged);
      await answer(const AuthCancelled());
      await pumpEventQueue();
      expect(lock.state, AppLockState.locked);
      expect(fixture.phone.prompts, hasLength(1));
    });

    test('that took a while and was passed is not asked for again', () async {
      await start(on: true);
      LockFixture.leavingStates.forEach(lock.lifecycleChanged);
      fixture.now = fixture.now.add(minute * 5);
      await answer(const AuthPassed());
      LockFixture.returningStates.forEach(lock.lifecycleChanged);
      expect(lock.state, AppLockState.unlocked);
    });

    test('is raised once, however often Unlock is tapped', () async {
      await start(on: true);
      await lock.unlock();
      await lock.unlock();
      expect(fixture.phone.prompts, hasLength(1));
    });

    test('that cannot be raised leaves it locked, in words', () async {
      fixture.phone.failure = StateError('no activity');
      final lines = await printedBy(() => start(on: true));
      expect(lines.join('\n'), contains('the unlock prompt failed'));
      expect(lock.state, AppLockState.locked);
      expect(lock.failure, contains('Try again'));
    });
  });

  group('coming back', () {
    test('within a minute does not lock', () async {
      await startUnlocked();
      fixture.goAway(minute);
      expect(lock.state, AppLockState.unlocked);
    });

    test('after more than a minute locks, and asks once', () async {
      await startUnlocked();
      fixture.goAway(minute + const Duration(seconds: 1));
      await pumpEventQueue();
      expect(lock.state, AppLockState.locked);
      expect(fixture.phone.prompts, hasLength(1));
    });

    test('is covered before the app is back in front', () async {
      await startUnlocked();
      LockFixture.leavingStates.forEach(lock.lifecycleChanged);
      fixture.now = fixture.now.add(minute * 2);
      lock
        ..lifecycleChanged(AppLifecycleState.hidden)
        ..lifecycleChanged(AppLifecycleState.inactive);
      expect(lock.isCovered, isTrue);
    });

    test('from under a dialog of the system never locks', () async {
      await startUnlocked();
      lock.lifecycleChanged(AppLifecycleState.inactive);
      fixture.now = fixture.now.add(minute * 30);
      lock.lifecycleChanged(AppLifecycleState.resumed);
      expect(lock.state, AppLockState.unlocked);
    });

    test('with the clock set back locks', () async {
      await startUnlocked();
      fixture.goAway(-minute);
      expect(lock.state, AppLockState.locked);
    });

    test('never locks while the lock is off', () async {
      await start(on: false);
      fixture.goAway(minute * 60);
      expect(lock.state, AppLockState.unlocked);
    });

    test('to a lock that was not passed asks again, once', () async {
      await start(on: true);
      await answer(const AuthFailed('Too many tries.'));
      fixture.goAway(minute * 2);
      await pumpEventQueue();
      expect(fixture.phone.prompts, hasLength(2));
      expect(lock.failure, isNull);
    });

    test('two short absences do not add up', () async {
      await startUnlocked();
      fixture
        ..goAway(const Duration(seconds: 40))
        ..goAway(const Duration(seconds: 40));
      expect(lock.state, AppLockState.unlocked);
    });
  });

  group('a phone without a screen lock', () {
    test('opens, and says so once', () async {
      fixture.phone.screenLock = false;
      await start(on: true);
      expect(lock.state, AppLockState.unavailable);
      expect(lock.isCovered, isFalse);
      expect(lock.owesNotice, isTrue);
      expect(fixture.phone.prompts, isEmpty);

      lock.noticeGiven();
      fixture.goAway(minute * 2);
      await pumpEventQueue();
      expect(lock.state, AppLockState.unavailable);
      expect(lock.owesNotice, isFalse);
    });

    test('opens as well when only the prompt says so', () async {
      await start(on: true);
      await answer(const AuthUnavailable());
      expect(lock.state, AppLockState.unavailable);
    });

    test('that gets one locks again', () async {
      fixture.phone.screenLock = false;
      await start(on: true);
      fixture.phone.screenLock = true;
      fixture.goAway(minute * 2);
      await pumpEventQueue();
      expect(lock.state, AppLockState.locked);
      expect(fixture.phone.prompts, hasLength(1));
    });
  });

  group('the setting', () {
    test('turned on does not lock whoever turned it on', () async {
      await start(on: false);
      lock.follow(on: true);
      expect(lock.state, AppLockState.unlocked);
      fixture.goAway(minute * 2);
      expect(lock.state, AppLockState.locked);
    });

    test('read again after a restore does not lock an open session', () async {
      await startUnlocked();
      lock.follow(on: true);
      expect(lock.state, AppLockState.unlocked);
    });

    test('keeps the app out of the list of recent apps', () async {
      await start(on: false);
      lock
        ..follow(on: true)
        ..follow(on: true)
        ..follow(on: false);
      expect(fixture.window.concealed, [true, false]);
    });

    test('works on a phone whose window will not be hidden', () async {
      fixture.window.failure = StateError('gone');
      final lines = await printedBy(() => start(on: true));
      expect(lines.join('\n'), contains('could not hide'));
      expect(lock.state, AppLockState.locked);
    });
  });

  group('where the switcher photographs the app', () {
    setUp(() {
      fixture = LockFixture(veilsWhenInactive: true);
      lock = fixture.lock..addListener(fixture.lock.coverShown);
    });

    test('it is veiled as soon as it is inactive, and not locked', () async {
      await startUnlocked();
      lock.lifecycleChanged(AppLifecycleState.inactive);
      expect(lock.cover, LockCoverKind.veil);
      expect(lock.state, AppLockState.unlocked);
      lock.lifecycleChanged(AppLifecycleState.resumed);
      expect(lock.cover, LockCoverKind.none);
    });

    test('it stays veiled on the way back', () async {
      await startUnlocked();
      LockFixture.leavingStates.forEach(lock.lifecycleChanged);
      lock
        ..lifecycleChanged(AppLifecycleState.hidden)
        ..lifecycleChanged(AppLifecycleState.inactive);
      expect(lock.cover, LockCoverKind.veil);
    });

    test('it is not veiled under its own prompt', () async {
      await start(on: false);
      final asked = lock.authenticate('Turn on app lock');
      await pumpEventQueue();
      lock
        ..follow(on: true)
        ..lifecycleChanged(AppLifecycleState.inactive);
      expect(lock.isCovered, isFalse);
      await answer(const AuthPassed());
      await asked;
      expect(lock.isCovered, isFalse);
    });

    test('it is not veiled while the lock is off', () async {
      await start(on: false);
      LockFixture.leavingStates.forEach(lock.lifecycleChanged);
      expect(lock.isCovered, isFalse);
    });
  });

  group('what the phone says', () {
    test('only "no screen lock" opens the app', () {
      expect(
        [
          for (final code in LocalAuthExceptionCode.values)
            if (PlatformDeviceAuthenticator.resultOf(code) is AuthUnavailable)
              code,
        ],
        [LocalAuthExceptionCode.noCredentialsSet],
      );
    });

    test('nothing opens it as if it had been passed', () {
      for (final code in LocalAuthExceptionCode.values) {
        expect(
          PlatformDeviceAuthenticator.resultOf(code),
          isNot(isA<AuthPassed>()),
        );
      }
    });

    test('backing out is not a failure', () {
      expect(
        PlatformDeviceAuthenticator.resultOf(
          LocalAuthExceptionCode.userCanceled,
        ),
        isA<AuthCancelled>(),
      );
    });
  });
}
