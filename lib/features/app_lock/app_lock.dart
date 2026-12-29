/// Whether what Minute holds may be seen right now (`docs/decisions.md` P12).
///
/// A cover and not encryption: it keeps someone who is handed the unlocked
/// phone out of the app, and nothing on the disk changes. The phone's own
/// unlock is the key, so there is no second PIN to forget.
///
/// One object for the life of the process. A restore takes the whole provider
/// tree down and puts it up again (`lib/app/minute_root.dart`), and somebody who
/// had already unlocked must not be asked a second time for that.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;

import '../../core/logging.dart';
import 'app_window.dart';
import 'device_authenticator.dart';

enum AppLockState {
  /// The setting has not been read yet. Nothing may be shown on a guess.
  undecided,

  /// The lock is off, or was passed.
  unlocked,

  /// Nothing is shown until the phone's unlock is passed.
  locked,

  /// The lock is on, and the phone has no screen lock left to pass. Open:
  /// nobody is kept out of their own recordings by a lock without a key.
  unavailable,
}

/// What stands over the app.
enum LockCoverKind {
  /// Nothing.
  none,

  /// An empty page, for the moment it takes to read the setting.
  blank,

  /// The name of the app. It is on its way out of sight, or back, and not
  /// locked.
  veil,

  /// The lock.
  locked,
}

class AppLock extends ChangeNotifier {
  AppLock({
    required this._authenticator,
    required this._window,
    this.veilsWhenInactive = false,
    this.clock = DateTime.now,
  });

  /// How long the app may be out of sight without locking.
  ///
  /// Not a setting. The file picker, the share sheet and a permission dialog
  /// all take the app out of the foreground, and a lock that fell on each of
  /// them would be turned off by the end of the day.
  static const grace = Duration(seconds: 60);

  final DeviceAuthenticator _authenticator;
  final AppWindow _window;

  /// iOS photographs the app for its switcher once it has left, so it has to be
  /// covered before it does. Android is told not to take the picture.
  final bool veilsWhenInactive;

  /// The time of day, and not a stopwatch: that one stands still while the
  /// phone sleeps, which is most of the time somebody is away.
  final DateTime Function() clock;

  AppLockState _state = AppLockState.undecided;
  bool _on = false;
  AppLifecycleState? _lifecycle;

  /// When the app went out of sight, until it is back.
  DateTime? _leftAt;

  /// The system's prompt was up when it did. Some phones show theirs as a
  /// screen of its own, which looks like leaving.
  bool _leftAsking = false;

  /// The app is on its way out of sight, out of it, or not yet back.
  bool _leaving = false;

  /// The system's prompt is up.
  bool _asking = false;

  /// This cover has not raised the prompt yet.
  bool _promptOwed = false;

  String? _failure;
  bool _noticeOwed = false;
  bool _noticeGiven = false;

  AppLockState get state => _state;

  /// Why the last try did not unlock, when that needs saying.
  String? get failure => _failure;

  LockCoverKind get cover => switch (_state) {
    AppLockState.undecided => LockCoverKind.blank,
    AppLockState.locked => LockCoverKind.locked,
    AppLockState.unlocked || AppLockState.unavailable =>
      _on && veilsWhenInactive && _leaving
          ? LockCoverKind.veil
          : LockCoverKind.none,
  };

  bool get isCovered => cover != LockCoverKind.none;

  /// Whether what happens in the app now is missed by whoever relies on it: they
  /// are away, or in front of the cover. Away counts before the lock falls,
  /// which it does on the way back.
  bool get hidesWhatHappens => switch (_state) {
    AppLockState.undecided || AppLockState.locked => true,
    AppLockState.unlocked || AppLockState.unavailable => _on && _leftAt != null,
  };

  /// Somebody has to be told that the lock is on and does not lock.
  bool get owesNotice => _noticeOwed;

  /// It was said. Once is enough for as long as the app runs.
  void noticeGiven() {
    _noticeOwed = false;
    _noticeGiven = true;
  }

  /// What the setting says: at launch, after a restore, and when it changes.
  ///
  /// Only the first answer can lock. Whoever changes it afterwards is in the
  /// app already.
  void follow({required bool on}) {
    if (on != _on) unawaited(_conceal(on));
    _on = on;
    if (!on) {
      _state = AppLockState.unlocked;
      _promptOwed = false;
    } else if (_state == AppLockState.undecided) {
      _lock();
    }
    notifyListeners();
  }

  /// What the system says about the app being in sight.
  void lifecycleChanged(AppLifecycleState next) {
    _lifecycle = next;
    switch (next) {
      case AppLifecycleState.hidden ||
          AppLifecycleState.paused ||
          AppLifecycleState.detached:
        // `hidden` comes again on the way back, and is not when they left.
        if (_leftAt == null) {
          _leftAt = clock();
          _leftAsking = _asking;
        }
        _leaving = true;
      case AppLifecycleState.inactive:
        _returned();
        // The system's prompt makes the app inactive too, and what it stands
        // over then is the switch that raised it.
        if (!_asking) _leaving = true;
      case AppLifecycleState.resumed:
        _returned();
        _leaving = false;
    }
    notifyListeners();
  }

  void _returned() {
    final left = _leftAt;
    _leftAt = null;
    if (left == null || !_on || _state == AppLockState.undecided) return;
    final away = clock().difference(left);
    // Negative when the clock was set back, which is no way in.
    if (away <= grace && !away.isNegative) return;
    _lock(raisePrompt: !_leftAsking);
  }

  void _lock({bool raisePrompt = true}) {
    _state = AppLockState.locked;
    _promptOwed = raisePrompt;
    _failure = null;
  }

  /// The cover is on screen. Raises the system's prompt, once for each time the
  /// lock falls and not before the app is in front. After that it takes a tap on
  /// Unlock: a prompt that came back by itself could not be got rid of.
  Future<void> coverShown() async {
    if (_state != AppLockState.locked ||
        !_promptOwed ||
        _asking ||
        _lifecycle != AppLifecycleState.resumed) {
      return;
    }
    await unlock();
  }

  Future<void> unlock() async {
    if (_state != AppLockState.locked) return;
    await authenticate('Unlock Minute');
  }

  /// Asks for the phone's unlock, and says how that went. [reason] is what
  /// passing it will do.
  ///
  /// A pass opens the cover whoever asked for it. It proves who is holding the
  /// phone, and now.
  Future<AuthResult> authenticate(String reason) async {
    if (_asking) return const AuthCancelled();
    _asking = true;
    _promptOwed = false;
    _failure = null;
    notifyListeners();

    final result = await _ask(reason);
    _asking = false;
    switch (result) {
      case AuthPassed():
        _leftAt = null;
        if (_state != AppLockState.undecided) _state = AppLockState.unlocked;
      case AuthUnavailable() when _state == AppLockState.locked:
        _state = AppLockState.unavailable;
        _noticeOwed = !_noticeGiven;
      case AuthFailed(:final message) when _state == AppLockState.locked:
        _failure = message;
      case AuthUnavailable() || AuthFailed() || AuthCancelled():
    }
    notifyListeners();
    return result;
  }

  Future<AuthResult> _ask(String reason) async {
    try {
      if (!await _authenticator.hasScreenLock()) return const AuthUnavailable();
      return await _authenticator.authenticate(reason);
    } on Object catch (error, stack) {
      logError('app lock', 'the unlock prompt failed', error, stack);
      return const AuthFailed(
        "This phone's unlock didn't open. Try again. If it keeps happening, "
        'restart the phone.',
      );
    }
  }

  /// Whether there is anything to lock with. Without an answer there is not:
  /// this decides if the lock can be turned on.
  Future<bool> hasScreenLock() async {
    try {
      return await _authenticator.hasScreenLock();
    } on Object catch (error, stack) {
      logError('app lock', 'could not ask for a screen lock', error, stack);
      return false;
    }
  }

  /// Back, pressed on the cover: out of the app, and not to the page before the
  /// one underneath.
  Future<void> leave() async {
    try {
      await _window.leave();
    } on Object catch (error, stack) {
      logError('app lock', 'could not leave the app', error, stack);
    }
  }

  Future<void> _conceal(bool on) async {
    try {
      await _window.conceal(on: on);
    } on Object catch (error, stack) {
      logError('app lock', 'could not hide from recent apps', error, stack);
    }
  }
}
