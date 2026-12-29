/// What the lock needs of the window Minute is in, and only Android can do.
library;

import 'package:flutter/services.dart';

abstract interface class AppWindow {
  /// Keeps what is on screen out of the list of recent apps.
  Future<void> conceal({required bool on});

  /// Puts the app away without ending it: a recording goes on.
  Future<void> leave();
}

/// Where the cover does the hiding and there is no Back: iOS.
class NoAppWindow implements AppWindow {
  const NoAppWindow();

  @override
  Future<void> conceal({required bool on}) async {}

  @override
  Future<void> leave() async {}
}

class PlatformAppWindow implements AppWindow {
  const PlatformAppWindow({
    this.channel = const MethodChannel('dev.flocs.minute/app_lock'),
  });

  final MethodChannel channel;

  @override
  Future<void> conceal({required bool on}) =>
      channel.invokeMethod<void>('conceal', on);

  @override
  Future<void> leave() => channel.invokeMethod<void>('leave');
}
