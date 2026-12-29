/// The single reduced-motion gate.
///
/// One global helper feeding every animation, not per-animation special cases
/// (`docs/design/00-system.md`). The rule is: **movement is removed,
/// feedback and haptics are kept.** Haptics matter more under reduced motion,
/// not less — they are the non-visual confirm channel.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../app/theme/tokens.dart';

/// True when the user has asked the system to reduce motion.
bool reduceMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context);

/// An entrance duration, shortened to a plain cross-fade under reduced motion.
Duration enterDuration(BuildContext context, [Duration? d]) =>
    reduceMotion(context)
    ? MinuteMotion.exit
    : (d ?? MinuteMotion.local);

/// Travel that becomes zero under reduced motion, leaving only the fade.
Offset slideOffset(BuildContext context, Offset offset) =>
    reduceMotion(context) ? Offset.zero : offset;

/// Per-item stagger, collapsed to a single simultaneous fade under reduced
/// motion.
Duration staggerDelay(BuildContext context, int index) {
  if (reduceMotion(context)) return Duration.zero;
  final delay = MinuteMotion.stagger * index;
  return delay > MinuteMotion.staggerCap ? MinuteMotion.staggerCap : delay;
}

/// Takes the height of [child] over a moment when it changes: a panel arriving
/// is a panel expanding. At once under reduced motion.
class Unfolding extends StatelessWidget {
  const Unfolding({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => reduceMotion(context)
      // Not an `AnimatedSize` of no duration: that one finishes inside its own
      // layout, which Flutter reports as an error.
      ? child
      : AnimatedSize(
          duration: MinuteMotion.local,
          curve: MinuteMotion.enterCurve,
          alignment: Alignment.topCenter,
          child: child,
        );
}

/// Haptics paired with **state changes**, not touches.
///
/// A haptic on every tap is noise users learn to ignore — the same failure mode
/// as an overused accent colour. Android leans one step lighter than iOS across
/// the board; these helpers name the event so the platform difference lives in
/// one place.
abstract final class MinuteHaptics {
  static Future<void> recordingStarted() => HapticFeedback.mediumImpact();

  /// The success beat. Once.
  static Future<void> recordingSaved() => HapticFeedback.heavyImpact();

  static Future<void> pausedOrResumed() => HapticFeedback.lightImpact();

  /// A to-do ticked off, or opened again.
  static Future<void> ticked() => HapticFeedback.lightImpact();

  static Future<void> thresholdCrossed() => HapticFeedback.selectionClick();

  static Future<void> destructiveConfirmed() => HapticFeedback.mediumImpact();

  /// Once when an error appears. Never repeated.
  static Future<void> errorAppeared() => HapticFeedback.heavyImpact();
}

/// How something looks while it is pressed: 0.97 of its size, reached and left
/// over 140 ms.
class PressScale extends StatelessWidget {
  const PressScale({required this.pressed, required this.child, super.key});

  final bool pressed;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: pressed ? 0.97 : 1.0,
    duration: MinuteMotion.micro,
    curve: MinuteMotion.enterCurve,
    child: child,
  );
}

/// A tap target that confirms the press by scaling, and nothing else.
///
/// [PressScale], back on release. First feedback lands within ~100 ms even
/// when whatever it triggers takes longer — users judge responsiveness by the
/// first frame, not the last. Kept under reduced motion: it is small, essential
/// feedback rather than travel.
class Pressable extends StatefulWidget {
  const Pressable({
    required this.child,
    required this.onTap,
    this.semanticLabel,
    this.enabled = true,
    super.key,
  });

  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final bool enabled;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  bool get _live => widget.enabled && widget.onTap != null;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: _live,
      label: widget.semanticLabel,
      excludeSemantics: widget.semanticLabel != null,
      // Leaving out the child's semantics leaves out the tap its detector would
      // add, and a label without one is a button nobody can press.
      onTap: widget.semanticLabel != null && _live ? widget.onTap : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _live ? (_) => setState(() => _down = true) : null,
        onTapUp: _live ? (_) => setState(() => _down = false) : null,
        onTapCancel: _live ? () => setState(() => _down = false) : null,
        onTap: _live ? widget.onTap : null,
        child: PressScale(
          pressed: _down,
          child: Opacity(
            opacity: _live ? 1 : 0.45,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Fade-and-rise entrance for a list row, honouring reduced motion.
class RevealOnEnter extends StatefulWidget {
  const RevealOnEnter({
    required this.child,
    required this.index,
    super.key,
  });

  final Widget child;
  final int index;

  @override
  State<RevealOnEnter> createState() => _RevealOnEnterState();
}

class _RevealOnEnterState extends State<RevealOnEnter> {
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    // Scheduled rather than animated from a controller: the row may be built
    // and discarded by a builder-backed list many times, and a controller per
    // row would cost more than the reveal is worth.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final delay = staggerDelay(context, widget.index);
      if (delay == Duration.zero) {
        setState(() => _shown = true);
      } else {
        Future<void>.delayed(delay, () {
          if (mounted) setState(() => _shown = true);
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final travel = slideOffset(context, const Offset(0, 12));
    return AnimatedSlide(
      offset: _shown ? Offset.zero : Offset(0, travel.dy / 100),
      duration: enterDuration(context),
      curve: MinuteMotion.enterCurve,
      child: AnimatedOpacity(
        opacity: _shown ? 1 : 0,
        duration: enterDuration(context),
        curve: MinuteMotion.enterCurve,
        child: widget.child,
      ),
    );
  }
}
