/// The phone's unlock and its window, under test control.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:minute/features/app_lock/app_lock.dart';
import 'package:minute/features/app_lock/app_window.dart';
import 'package:minute/features/app_lock/device_authenticator.dart';

class FakeAuthenticator implements DeviceAuthenticator {
  bool screenLock = true;

  /// Set to make the phone fail to answer.
  Object? failure;

  /// What it was asked for, once for every prompt.
  final List<String> prompts = [];

  Completer<AuthResult>? _prompt;

  /// The prompt that is up ends like this. Pump for the lock to hear it.
  void answer(AuthResult result) {
    final prompt = _prompt;
    if (prompt == null) throw StateError('nothing was asked');
    _prompt = null;
    prompt.complete(result);
  }

  @override
  Future<bool> hasScreenLock() async {
    if (failure case final failure?) throw failure;
    return screenLock;
  }

  @override
  Future<AuthResult> authenticate(String reason) {
    if (failure case final failure?) throw failure;
    prompts.add(reason);
    return (_prompt = Completer()).future;
  }
}

class FakeAppWindow implements AppWindow {
  final List<bool> concealed = [];
  int left = 0;

  /// Set to make the platform fail to answer.
  Object? failure;

  @override
  Future<void> conceal({required bool on}) async {
    if (failure case final failure?) throw failure;
    concealed.add(on);
  }

  @override
  Future<void> leave() async {
    if (failure case final failure?) throw failure;
    left++;
  }
}

/// A lock with everything around it in hand.
class LockFixture {
  LockFixture({bool veilsWhenInactive = false}) {
    lock = AppLock(
      authenticator: phone,
      window: window,
      clock: () => now,
      veilsWhenInactive: veilsWhenInactive,
    );
  }

  final phone = FakeAuthenticator();
  final window = FakeAppWindow();
  DateTime now = DateTime(2026, 12, 27, 9);
  late final AppLock lock;

  /// Out of sight for [away], and back in front, in the order the system says
  /// it. [say] is who hears it.
  void goAway(Duration away, {void Function(AppLifecycleState state)? say}) {
    final tell = say ?? lock.lifecycleChanged;
    leavingStates.forEach(tell);
    now = now.add(away);
    returningStates.forEach(tell);
  }

  static const leavingStates = [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ];
  static const returningStates = [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ];
}

/// For a test that is about something else: never on, and never asked.
AppLock unusedAppLock() => LockFixture().lock;
