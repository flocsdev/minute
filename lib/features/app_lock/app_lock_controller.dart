/// The lock and its setting, wired.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/logging.dart';
import '../capture/capture_controller.dart';
import 'app_lock.dart';
import 'app_window.dart';
import 'device_authenticator.dart';

/// Provided by `MinuteRoot`, which outlives the scope and hears what the system
/// says about the app.
final appLockProvider = Provider<AppLock>(
  (ref) => throw StateError('there is no MinuteRoot above this scope'),
);

/// The lock as it is on this phone. One for the life of the process.
AppLock appLockForThisPhone() => AppLock(
  authenticator: PlatformDeviceAuthenticator(),
  window: Platform.isAndroid ? const PlatformAppWindow() : const NoAppWindow(),
  veilsWhenInactive: Platform.isIOS,
);

/// Whether the phone has a screen lock. Asked again whenever the screen that
/// shows it comes back, because Settings is where one is set.
final screenLockProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(appLockProvider).hasScreenLock(),
);

/// Reads the setting for the lock, and changes it. Its state is why the last
/// change did not happen, or null.
class AppLockController extends Notifier<String?> {
  @override
  String? build() {
    unawaited(_read());
    return null;
  }

  Future<void> _read() async {
    final lock = ref.read(appLockProvider);
    var on = false;
    try {
      on = (await ref.read(preferencesStoreProvider).read()).appLock;
    } on Object catch (error, stack) {
      // As with everything else asked at launch: nobody is kept out of their
      // recordings by a question that could not be asked.
      logError('app lock', 'could not read the setting', error, stack);
    }
    if (ref.mounted) lock.follow(on: on);
  }

  /// Turns the lock on or off. Either takes the unlock first: on, because a
  /// lock nobody can open is worse than none, and off, because it would not be
  /// one if whoever holds the phone could just turn it off.
  ///
  /// Except off on a phone that has no screen lock left: Minute is open to
  /// anyone there already, and the switch would be stuck.
  ///
  /// Says how that ended, for a caller that has more to do. [AuthPassed] is the
  /// only answer that means the lock is as asked.
  Future<AuthResult> turn({required bool on}) async {
    state = null;
    final result = await ref
        .read(appLockProvider)
        .authenticate(on ? 'Turn on app lock' : 'Turn off app lock');
    if (!ref.mounted) return result;
    if (result is AuthUnavailable) ref.invalidate(screenLockProvider);
    final ended = switch (result) {
      AuthPassed() => await _write(on: on),
      AuthUnavailable() when !on => await _write(on: false),
      AuthUnavailable() || AuthFailed() || AuthCancelled() => result,
    };
    if (ended case AuthFailed(:final message) when ref.mounted) state = message;
    return ended;
  }

  /// The reason was given where the change was asked for. The App lock screen
  /// is not to bring it up again.
  void failureShown() => state = null;

  Future<AuthResult> _write({required bool on}) async {
    final lock = ref.read(appLockProvider);
    try {
      await ref
          .read(preferencesStoreProvider)
          .put(PreferenceKey.appLock, storedFlag(value: on));
      lock.follow(on: on);
      return const AuthPassed();
    } on Object catch (error, stack) {
      logError('app lock', 'could not save the setting', error, stack);
      return const AuthFailed("Couldn't save that. Try again.");
    }
  }
}

final appLockControllerProvider = NotifierProvider<AppLockController, String?>(
  AppLockController.new,
);

/// What became of a recording while nobody could see it.
enum MissedRecording {
  /// Nothing they do not know.
  none,

  /// One was asked for, on the tile say, and did not begin.
  notBegun,

  /// One was running and is over, and nobody ended it.
  ended,
}

/// What the cover has to say about a recording there is not.
///
/// The page underneath says it, and why, where nobody can read it. Whoever
/// pressed the tile would put the phone down and think it records, and whoever
/// left a recording running would find a lock that does not mention it. What
/// happened before they left has been on that page all along and is not
/// repeated.
class MissedRecordingNotifier extends Notifier<MissedRecording> {
  @override
  MissedRecording build() {
    final lock = ref.watch(appLockProvider);
    void lockChanged() {
      if (!lock.hidesWhatHappens) state = MissedRecording.none;
    }

    lock.addListener(lockChanged);
    ref
      ..onDispose(() => lock.removeListener(lockChanged))
      ..listen(captureControllerProvider, (previous, next) {
        if (lock.hidesWhatHappens) state = _after(previous, next);
      });
    return MissedRecording.none;
  }

  MissedRecording _after(RecordUiState? previous, RecordUiState next) =>
      switch (next) {
        RecordFailed(recordingEnded: false) => MissedRecording.notBegun,
        RecordFailed() => MissedRecording.ended,
        // Stop is under the cover, so it ended by itself. A recording that was
        // already being saved when they left is one they had stopped.
        RecordCapturing(:final capture) when !capture.isActive =>
          _isRunning(previous) ? MissedRecording.ended : state,
        RecordIdle() => _isRunning(previous) ? MissedRecording.ended : state,
        // A new start.
        RecordDownloadingModel() ||
        RecordPreparing() ||
        RecordCapturing() => MissedRecording.none,
      };

  static bool _isRunning(RecordUiState? state) =>
      state is RecordCapturing && state.capture.isActive;
}

final missedRecordingProvider =
    NotifierProvider<MissedRecordingNotifier, MissedRecording>(
      MissedRecordingNotifier.new,
    );
