// DESIGN BRIEF: someone about to hand their phone to somebody else, or who just
// did and thought of this app.
// LANGUAGE: instrument · live · candid → one switch, when it takes effect, and
// what it does not protect, in the same voice.
// Framework: Flutter
// Screen: Settings → App lock

/// **Job:** turn the lock on, knowing what it is.
/// **Hero:** the switch.
///
/// STATES: off, on. No screen lock on this phone — the switch cannot be turned
/// on, and the line under it says what to do first. On without one — it is not
/// locking, which the line says, and turning it off takes nothing. Not changed — why, under the switch;
/// backing out of the prompt says nothing, because nothing happened. Until the
/// phone has said whether it has a screen lock the switch is as it always is: a
/// tap asks again.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../settings/ui/settings_parts.dart';
import '../app_lock_controller.dart';

/// What the lock does, wherever it is offered.
const appLockPromise =
    'Minute asks for your fingerprint, your face or the PIN of this phone '
    'before it shows anything.';

/// Why it cannot be turned on, and what to do about that.
const appLockNeedsScreenLock = 'Set a screen lock on this phone first.';

/// `App lock   Off ›`, in Settings.
class AppLockRow extends ConsumerWidget {
  const AppLockRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(
      preferencesProvider.select((p) => p.value?.appLock ?? false),
    );
    return SettingsNavRow(
      label: 'App lock',
      answer: on ? 'On' : 'Off',
      builder: (_) => const AppLockScreen(),
    );
  }
}

class AppLockScreen extends ConsumerStatefulWidget {
  const AppLockScreen({super.key});

  @override
  ConsumerState<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends ConsumerState<AppLockScreen> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Whoever is sent away to set a screen lock comes back with one.
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.invalidate(screenLockProvider),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final on = ref.watch(
      preferencesProvider.select((p) => p.value?.appLock ?? false),
    );
    final hasScreenLock = ref.watch(screenLockProvider).value;
    final failure = ref.watch(appLockControllerProvider);
    final reading = MinuteType.reading.copyWith(color: colors.text);
    final aside = MinuteType.secondary.copyWith(color: colors.mute);

    return SettingsSubScreen(
      title: 'App lock',
      children: [
        _Passage(
          children: [
            Text(appLockPromise, style: reading),
          ],
        ),
        SettingsGroup(
          children: [
            SwitchRow(
              label: 'App lock',
              value: on,
              onChanged: hasScreenLock == false && !on
                  ? null
                  : (next) => unawaited(
                      ref
                          .read(appLockControllerProvider.notifier)
                          .turn(on: next),
                    ),
            ),
          ],
        ),
        if (hasScreenLock == false)
          _Under(
            child: Text(
              on
                  ? 'This phone no longer has a screen lock, so Minute is not '
                        'locked. Set one and it locks again, or turn this off.'
                  : appLockNeedsScreenLock,
              style: MinuteType.secondary.copyWith(color: colors.text),
            ),
          ),
        if (failure != null)
          _Under(
            child: Semantics(
              liveRegion: true,
              child: Text(
                failure,
                style: MinuteType.secondary.copyWith(color: colors.alert),
              ),
            ),
          ),
        const SectionHeader(label: 'WHEN IT LOCKS'),
        _Passage(
          children: [
            Text(
              'When you open Minute, and when you come back to it after more '
              'than a minute away.',
              style: reading,
            ),
            const SizedBox(height: MinuteSpace.sm),
            Text(
              'A recording goes on while Minute is locked, and the lock says '
              'so. Stopping it takes the unlock.',
              style: aside,
            ),
          ],
        ),
        const SectionHeader(label: 'WHAT IT PROTECTS'),
        _Passage(
          children: [
            Text(
              'It keeps someone holding your unlocked phone out of Minute. It '
              'does not encrypt what is stored.',
              style: reading,
            ),
            const SizedBox(height: MinuteSpace.sm),
            Text(
              'Whoever can unlock this phone can unlock Minute.',
              style: aside,
            ),
          ],
        ),
      ],
    );
  }
}

class _Passage extends StatelessWidget {
  const _Passage({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: MinuteSpace.gutter,
      vertical: MinuteSpace.md,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

/// A line under the panel, in line with the text inside it.
class _Under extends StatelessWidget {
  const _Under({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      MinuteSpace.gutter + MinuteSpace.lg,
      MinuteSpace.sm,
      MinuteSpace.gutter + MinuteSpace.lg,
      0,
    ),
    child: child,
  );
}
