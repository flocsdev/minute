/// What the app opens on: the shell, or the first-run set-up in its place.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/app_lock/app_lock.dart';
import '../features/app_lock/app_lock_controller.dart';
import '../features/app_lock/ui/not_locked_notice.dart';
import '../features/capture/quick_start.dart';
import '../features/onboarding/launch_controller.dart';
import '../features/onboarding/ui/onboarding_screen.dart';
import '../shared/motion.dart';
import 'bootstrap.dart';
import 'shell.dart';
import 'theme/theme.dart';
import 'theme/tokens.dart';

class AppHome extends ConsumerStatefulWidget {
  const AppHome({super.key});

  @override
  ConsumerState<AppHome> createState() => _AppHomeState();
}

class _AppHomeState extends ConsumerState<AppHome> {
  late final AppLifecycleListener _lifecycle;
  late final ProviderSubscription<void> _selections;
  late final AppLock _lock;

  /// Whether the set-up was shown in this run, which is what the shell fades in
  /// over. On every other launch it is simply there.
  bool _wasSetUp = false;

  @override
  void initState() {
    super.initState();
    // Model downloads run in the OS, outside this process. Starting the
    // coordinator at launch is what finds the ones that finished, or were
    // lost, while the app was not running, whether or not Settings is ever
    // opened. Here and not in the shell, because the set-up starts downloads
    // too. Its failures are its own to log; nothing here can act on them.
    final transfers = ref.read(modelTransfersProvider);
    unawaited(transfers.start());
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(transfers.reconcile()),
    );
    // On the container and not on `ref`, which stops listening while another
    // route covers this one. Models is such a route.
    _selections = ProviderScope.containerOf(
      context,
      listen: false,
    ).listen(currentSelectionsProvider, (_, _) {});
    _lock = ref.read(appLockProvider)..addListener(_sayWhyOpen);
  }

  /// The lock is on and did not lock, which is said to whoever relies on it.
  /// Here because it takes a page to say it on, and it can be known before
  /// there is one.
  void _sayWhyOpen() {
    if (!_lock.owesNotice) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_lock.owesNotice) return;
      if (ref.read(launchControllerProvider).isLoading) return;
      _lock.noticeGiven();
      showNotLockedNotice(context);
    });
  }

  @override
  void dispose() {
    _lock.removeListener(_sayWhyOpen);
    _selections.close();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(launchControllerProvider, (previous, next) {
      _wasSetUp = previous?.value == LaunchDestination.setUp;
      // Record pressed on the home screen before the app was ever set up. It
      // must not go off when the set-up is finished, minutes later.
      if (next.value == LaunchDestination.setUp) {
        ref.read(quickStartProvider).refuse();
      }
      _sayWhyOpen();
    });
    final launch = ref.watch(launchControllerProvider);

    return AnimatedSwitcher(
      duration: _wasSetUp ? enterDuration(context) : Duration.zero,
      switchInCurve: MinuteMotion.enterCurve,
      // What it replaces is gone at once.
      layoutBuilder: (arriving, _) => arriving ?? const SizedBox.shrink(),
      child: switch (launch) {
        AsyncData(value: LaunchDestination.setUp) => const OnboardingScreen(),
        AsyncData() || AsyncError() => const AppShell(),
        // The page the system's launch screen gives way to, for the moment it
        // takes to read two values. Neither screen flashes past on the way to
        // the other.
        _ => SizedBox.expand(
          child: ColoredBox(color: MinuteTheme.colorsOf(context).void_),
        ),
      },
    );
  }
}
