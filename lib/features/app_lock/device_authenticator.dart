/// The phone's own unlock: fingerprint, face, or the PIN, pattern or passcode
/// behind them.
library;

import 'dart:io';

import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';

import '../../core/logging.dart';

/// How asking for it ended.
sealed class AuthResult {
  const AuthResult();
}

final class AuthPassed extends AuthResult {
  const AuthPassed();
}

/// Backed out of, by whoever holds the phone or by the system. There is nothing
/// to say about it.
final class AuthCancelled extends AuthResult {
  const AuthCancelled();
}

/// The phone has no screen lock.
final class AuthUnavailable extends AuthResult {
  const AuthUnavailable();
}

final class AuthFailed extends AuthResult {
  const AuthFailed(this.message);

  /// What happened, and what to do.
  final String message;
}

abstract interface class DeviceAuthenticator {
  /// Whether the phone has a PIN, a pattern, a password or anything enrolled on
  /// top of one.
  ///
  /// On Android the answer is `false` until the plugin has its activity, which
  /// it does by the time the app is in front. Nothing asks before that.
  Future<bool> hasScreenLock();

  /// Raises the system's prompt. [reason] is what passing it will do.
  Future<AuthResult> authenticate(String reason);
}

class PlatformDeviceAuthenticator implements DeviceAuthenticator {
  PlatformDeviceAuthenticator({LocalAuthentication? plugin})
    : _plugin = plugin ?? LocalAuthentication();

  final LocalAuthentication _plugin;

  @override
  Future<bool> hasScreenLock() => _plugin.isDeviceSupported();

  @override
  Future<AuthResult> authenticate(String reason) async {
    try {
      final passed = await _plugin.authenticate(
        // iOS shows this line and writes the rest itself. Android has a title,
        // which says what for, so its line says how.
        localizedReason: Platform.isAndroid
            ? 'The same way you unlock this phone'
            : reason,
        authMessages: [
          AndroidAuthMessages(signInTitle: reason, signInHint: ''),
        ],
        // Looking at the phone is enough to open it, and enough to open this.
        sensitiveTransaction: false,
      );
      return passed ? const AuthPassed() : const AuthFailed(_noMatch);
    } on LocalAuthException catch (error) {
      final result = resultOf(error.code);
      if (result is AuthFailed) logWarning('app lock', 'not unlocked', error);
      return result;
    }
  }

  static const _noMatch = "That didn't match. Try again.";

  /// Only a phone that says it has no screen lock is taken at its word. The
  /// codes about fingerprint and face are not that: there is still the PIN.
  static AuthResult resultOf(LocalAuthExceptionCode code) => switch (code) {
    LocalAuthExceptionCode.userCanceled ||
    LocalAuthExceptionCode.systemCanceled ||
    LocalAuthExceptionCode.timeout ||
    LocalAuthExceptionCode.authInProgress => const AuthCancelled(),
    LocalAuthExceptionCode.noCredentialsSet => const AuthUnavailable(),
    LocalAuthExceptionCode.temporaryLockout => const AuthFailed(
      'Too many tries. Wait a minute, then try again.',
    ),
    LocalAuthExceptionCode.biometricLockout => const AuthFailed(
      'Too many tries. Lock this phone, open it with its PIN, pattern or '
      'passcode, then try again.',
    ),
    _ => const AuthFailed(
      "This phone's unlock didn't open. Try again. If it keeps happening, "
      'restart the phone.',
    ),
  };
}
