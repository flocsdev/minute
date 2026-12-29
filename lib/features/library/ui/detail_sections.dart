// Framework: Flutter
// Screen: Minute detail → the furniture its sections share

/// What the summary, the note and the transcript are built from: a heading that
/// carries a state word, a meter, a quiet action on the heading line, and the
/// cross-fade between two states of a section.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/readings.dart';
import '../../../shared/widgets/surfaces.dart';

/// The name, the state, how far along it is, and at most one quiet action at the
/// end of the line.
///
/// Plain mono, not a `Tag`. A tag means "a machine state, or a machine wrote
/// this", and a section heading is neither — using one here would dilute the
/// only marker the app has for machine authorship. The state word takes a hue
/// only when it is reporting a failure, and is always a word, so the state
/// survives greyscale.
class SectionHeading extends StatelessWidget {
  const SectionHeading({
    required this.label,
    this.state,
    this.progress,
    this.tone,
    this.trailing,
    super.key,
  });

  final String label;
  final String? state;

  /// `3 OF 14`: how far a state that is under way has come.
  final String? progress;
  final Color? tone;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final style = MinuteType.label.copyWith(color: colors.mute);

    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Wrap(
              spacing: Readings.gapOf(context),
              runSpacing: MinuteSpace.xs,
              children: [
                Text(label, style: style),
                if (state case final state?)
                  Text(state, style: style.copyWith(color: tone)),
                if (progress case final progress?) Text(progress, style: style),
              ],
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// A working state's meter: determinate when a total exists, a short fixed
/// mark when it does not.
///
/// A full-width empty track would read as "0%"; an indefinite animation would
/// be the lone-spinner trap. The short mark says "work is happening" without
/// inventing a percentage (`WorkMeter`).
class JobMeter extends StatelessWidget {
  const JobMeter({this.fraction, super.key});

  final double? fraction;

  @override
  Widget build(BuildContext context) => fraction == null
      ? const WorkMeter(fraction: null, width: 64)
      : WorkMeter(fraction: fraction);
}

/// Cross-fades a section between states.
///
/// Orientation, not decoration: the section changes in place, so the reader's
/// eye stays on it, and what is below does not move except by the height
/// difference. A plain fade under reduced motion is already what this
/// is — there is no travel to remove.
class StateFade extends StatelessWidget {
  const StateFade({required this.stateKey, required this.child, super.key});

  final Object stateKey;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: enterDuration(context),
    reverseDuration: MinuteMotion.exit,
    switchInCurve: MinuteMotion.enterCurve,
    switchOutCurve: MinuteMotion.exitCurve,
    layoutBuilder: (current, previous) =>
        Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
    child: KeyedSubtree(key: ValueKey(stateKey), child: child),
  );
}

/// One line of a list in the reading type, with its mark.
class ReadingItem extends StatelessWidget {
  const ReadingItem(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ItemMark(style: MinuteType.reading),
      const SizedBox(width: MinuteSpace.sm),
      Expanded(
        child: Text(
          text,
          style: MinuteType.reading.copyWith(
            color: MinuteTheme.colorsOf(context).text,
          ),
        ),
      ),
    ],
  );
}

/// What stands around a section of the page.
const detailSectionPadding = EdgeInsets.fromLTRB(
  MinuteSpace.gutter,
  MinuteSpace.lg,
  MinuteSpace.gutter,
  MinuteSpace.lg,
);

/// One line of a menu on this screen: the overflow menu's, and the one a long
/// press on the transcript opens.
PopupMenuItem<T> detailMenuItem<T>(
  T value,
  String label,
  MinuteColors colors, {
  bool destructive = false,
}) => PopupMenuItem<T>(
  value: value,
  height: MinuteMetrics.touchTarget,
  // Room above and below too, so that a label large text wraps stays apart from
  // the next one. A single line of ordinary text fits in the height as it is.
  padding: const EdgeInsets.symmetric(
    horizontal: MinuteSpace.md,
    vertical: MinuteSpace.sm,
  ),
  child: Text(
    label,
    style: MinuteType.body.copyWith(
      color: destructive ? colors.alert : colors.text,
    ),
  ),
);

/// One thing a menu offers.
class MenuAction {
  const MenuAction(this.label, this.act, {this.destructive = false});

  final String label;
  final VoidCallback act;
  final bool destructive;
}

/// A menu's lines. What is chosen is what it does.
List<PopupMenuEntry<VoidCallback>> menuItems(
  List<MenuAction> actions,
  MinuteColors colors,
) => [
  for (final MenuAction(:label, :act, :destructive) in actions)
    detailMenuItem(act, label, colors, destructive: destructive),
];

/// Opens the menu a long press asked for, where the finger is. What was chosen,
/// or null when it was closed without choosing.
Future<VoidCallback?> showMenuAt(
  BuildContext context,
  Offset global,
  List<MenuAction> actions,
) async {
  final overlay = Overlay.of(context).context.findRenderObject();
  if (overlay is! RenderBox) return null;
  final colors = MinuteTheme.colorsOf(context);
  unawaited(Feedback.forLongPress(context));
  return showMenu<VoidCallback>(
    context: context,
    color: colors.panel,
    position: RelativeRect.fromRect(
      overlay.globalToLocal(global) & Size.zero,
      Offset.zero & overlay.size,
    ),
    items: menuItems(actions, colors),
  );
}
