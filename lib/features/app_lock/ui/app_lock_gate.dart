/// Puts the lock's cover over the app, and keeps everything under it out of
/// reach.
///
/// It stands in `MaterialApp.builder`, above the navigator, so that every page,
/// sheet, dialog and snack bar is under it. Under it, and still there: a
/// recording goes on, and Record pressed on the tile is still served.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_lock.dart';
import '../app_lock_controller.dart';
import 'lock_cover.dart';

class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate> {
  late final AppLock _lock = ref.read(appLockProvider);
  late bool _covered = _lock.isCovered;

  /// Whether a page underneath would take the Back gesture.
  bool _canGoBack = false;

  @override
  void initState() {
    super.initState();
    // Building it reads the setting, which is what the lock waits for.
    ref.read(appLockControllerProvider);
    _lock.addListener(_changed);
    _raisePrompt();
  }

  @override
  void dispose() {
    _lock.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    setState(() {});
    if (_covered != _lock.isCovered) {
      _covered = _lock.isCovered;
      _routeBack();
    }
    _raisePrompt();
  }

  /// Once the cover has been drawn. The lock decides whether there is one to
  /// raise.
  void _raisePrompt() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) unawaited(_lock.coverShown());
  });

  /// While there is a cover the Back gesture is the system's, which leaves the
  /// app. The page underneath would play it as its own, unseen. An older
  /// Android asks the app all the same: `MinuteRoot.didPopRoute`.
  void _routeBack() => unawaited(
    SystemNavigator.setFrameworkHandlesBack(!_covered && _canGoBack),
  );

  bool _onNavigation(NavigationNotification notification) {
    _canGoBack = notification.canHandlePop;
    // Not passed on while covered: the app would claim the gesture back.
    return _covered;
  }

  @override
  Widget build(BuildContext context) {
    // Watched from the start: it has to be there before there is one to miss.
    final missed = ref.watch(missedRecordingProvider);
    final cover = _lock.cover;
    final covered = cover != LockCoverKind.none;
    return Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<NavigationNotification>(
          onNotification: _onNavigation,
          child: ExcludeSemantics(
            excluding: covered,
            child: ExcludeFocus(
              // Not under the veil, which comes and goes in a moment and would
              // take the keyboard with it.
              excluding: covered && cover != LockCoverKind.veil,
              child: AbsorbPointer(absorbing: covered, child: widget.child),
            ),
          ),
        ),
        if (covered)
          LockCover(
            kind: cover,
            failure: _lock.failure,
            missed: missed,
            onUnlock: () => unawaited(_lock.unlock()),
          ),
      ],
    );
  }
}
