import 'package:flutter/material.dart';

import '../features/app_lock/ui/app_lock_gate.dart';
import 'home.dart';
import 'theme/theme.dart';

/// Root of the app.
///
/// Two destinations, Recordings and Ask (`app/shell.dart`).
class MinuteApp extends StatelessWidget {
  const MinuteApp({super.key}) : _page = null;

  /// The same app around a restore's [_page], while there is no archive: nothing
  /// to lock, and no scope to read the lock from.
  const MinuteApp.withoutArchive(Widget this._page, {super.key});

  final Widget? _page;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Minute',
      theme: MinuteTheme.light(),
      darkTheme: MinuteTheme.dark(),
      home: _page ?? const AppHome(),
      // Above the navigator, and nothing goes above it: whatever does can be
      // seen while the app is locked.
      builder: _page == null
          ? (context, child) =>
                AppLockGate(child: child ?? const SizedBox.shrink())
          : null,
    );
  }
}
