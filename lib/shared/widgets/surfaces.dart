// DESIGN BRIEF: the depth grammar and the controls, in one place.
// LANGUAGE: instrument · live · candid → depth is a tint step, never a shadow;
// the primary action is the brightest thing on screen, never a hue.
// Framework: Flutter

/// Surfaces, rules, and the two buttons.
///
/// ## The depth grammar
///
/// Exactly one: **surface tint steps**. `void` → `panel` → `ridge`, three
/// levels, no shadows outside modal sheets and no borders except functional
/// ones. Mixing tints, borders, and shadows on one screen is three grouping
/// languages at once, which is none.
///
/// [Rule] still exists but is deliberately rare. In the previous system a
/// hairline separated every row, which meant the rules carried no information —
/// a separator that appears between all things says nothing about any of them.
/// Here, grouping is done by [Panel] and by spacing, and a rule appears only
/// where two things would otherwise be ambiguous.
///
/// ## The buttons
///
/// Two, and the distinction is luminance rather than hue:
///
/// * [ActionButton] — the one primary action on a screen. Filled with `bright`.
///   If a screen has two, one of them is not primary.
/// * [QuietAction] — everything else. Text only.
///
/// There is no third "secondary filled" button, because the moment one exists
/// the primary stops reading as primary.
library;

import 'package:flutter/material.dart';

import '../../app/theme/theme.dart';
import '../../app/theme/tokens.dart';
import '../motion.dart';

/// A functional separator. Use sparingly — see the library doc.
class Rule extends StatelessWidget {
  const Rule({this.indent = 0, this.endIndent = 0, super.key});

  final double indent;
  final double endIndent;

  /// Inset to the page gutter on both sides.
  const Rule.inset({super.key})
    : indent = MinuteSpace.gutter,
      endIndent = MinuteSpace.gutter;

  @override
  Widget build(BuildContext context) => Divider(
    height: MinuteMetrics.hairline,
    thickness: MinuteMetrics.hairline,
    color: MinuteTheme.colorsOf(context).line,
    indent: indent,
    endIndent: endIndent,
  );
}

/// A group of related content, raised one tint step off the page.
///
/// This replaces the rule-bounded band of the old system. A tint step groups
/// without drawing anything, which means a screen of five groups has five
/// legible regions rather than eleven lines.
class Panel extends StatelessWidget {
  const Panel({
    required this.child,
    this.padding = const EdgeInsets.all(MinuteSpace.lg),
    this.raised = false,
    this.accent,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Two steps up instead of one — for the thing being edited or focused.
  final bool raised;

  /// A 2px bar down the leading edge.
  ///
  /// The one place a panel is allowed colour, and it must mean something: a
  /// speaker's colour, or `live`/`warn`/`alert`. Never decoration.
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final bar = accent;

    return Container(
      decoration: BoxDecoration(
        color: raised ? colors.ridge : colors.panel,
        borderRadius: MinuteRadius.surface,
        border: bar == null
            ? null
            : Border(left: BorderSide(color: bar, width: 2)),
      ),
      padding: padding,
      child: child,
    );
  }
}

/// A determinate progress rule: a machine is working, and this is how far.
///
/// Always determinate. The old system used this for downloads and model work,
/// and the rule it enforced is worth keeping: if the total is known, show it.
/// An indeterminate shimmer where a real fraction exists is the interface
/// pretending not to know something it knows, which is the opposite of
/// *candid*.
///
/// [fraction] null is the one honest exception — work whose length genuinely
/// cannot be predicted, drawn as a full-width track with no fill rather than a
/// spinner.
class WorkMeter extends StatelessWidget {
  const WorkMeter({required this.fraction, this.width, super.key});

  final double? fraction;

  /// A fixed width instead of filling the parent.
  ///
  /// Required when the meter sits somewhere horizontally unbounded — a `Row`
  /// without an `Expanded` — and used deliberately for the short mark that
  /// means "work is happening, length unknown".
  final double? width;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final value = fraction;

    // Deliberately not a `LayoutBuilder`. Reading `constraints.maxWidth` to
    // size the fill asserts the moment this lands somewhere horizontally
    // unbounded — inside a `Row` without an `Expanded`, which is exactly where
    // its predecessor was used. `FractionallySizedBox` expresses the same
    // proportion without ever measuring the parent.
    return SizedBox(
      height: 2,
      width: width,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          ColoredBox(color: colors.line),
          if (value != null)
            Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: value.clamp(0.0, 1.0),
                // Without it the fill is offered up to 2 px and, having no
                // child, takes none.
                heightFactor: 1,
                child: ColoredBox(color: colors.mute),
              ),
            ),
        ],
      ),
    );
  }
}

/// A small mono label: a unit, a model name, a state word.
///
/// This is how "a machine wrote this" is marked now. The old system tinted such
/// text; this one labels it, which survives greyscale, survives a screenshot,
/// and does not spend a hue on something that is not a machine *state*.
class Tag extends StatelessWidget {
  const Tag(this.text, {this.tone, super.key});

  final String text;

  /// Defaults to `mute`. Pass `live`/`warn`/`alert` only when the tag is
  /// genuinely reporting one of those states.
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final color = tone ?? colors.mute;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: MinuteSpace.sm,
        vertical: MinuteSpace.xs,
      ),
      decoration: BoxDecoration(
        // 12% of the tone rather than a fixed grey: the chip reads as belonging
        // to its label at every tone without a second token per state.
        color: color.withValues(alpha: 0.12),
        borderRadius: MinuteRadius.chip,
      ),
      child: Text(text, style: MinuteType.label.copyWith(color: color)),
    );
  }
}

/// The mark in front of a list item. A mark and not a box: a box says that the
/// item can be ticked off, and only a to-do can (`ToDoBox`).
class ItemMark extends StatelessWidget {
  const ItemMark({required this.style, super.key});

  /// The item's own type, which decides where the middle of its first line is.
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      // An empty line of the item's type, so the mark sits at the middle of the
      // first line at every text size.
      SelectionContainer.disabled(
        child: ExcludeSemantics(child: Text('', style: style)),
      ),
      Container(
        width: 4,
        height: 4,
        decoration: BoxDecoration(
          color: MinuteTheme.colorsOf(context).mute,
          borderRadius: MinuteRadius.chip,
        ),
      ),
    ],
  );
}

/// The one primary action on a screen.
class ActionButton extends StatelessWidget {
  const ActionButton({
    required this.label,
    required this.onTap,
    this.destructive = false,
    this.icon,
    super.key,
  });

  final String label;
  final VoidCallback? onTap;

  /// Filled with `alert` instead of `bright`. The only case where the primary
  /// action takes a hue, because destruction is a machine state worth shouting.
  final bool destructive;

  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final enabled = onTap != null;
    final fill = destructive ? colors.alert : colors.bright;

    return Pressable(
      onTap: onTap,
      enabled: enabled,
      semanticLabel: label,
      child: Container(
        constraints: const BoxConstraints(
          minHeight: MinuteMetrics.touchTarget,
        ),
        decoration: BoxDecoration(
          color: enabled ? fill : colors.ridge,
          borderRadius: MinuteRadius.control,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: MinuteSpace.lg,
          vertical: MinuteSpace.md,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 18,
                color: enabled ? colors.onBright : colors.mute,
              ),
              const SizedBox(width: MinuteSpace.sm),
            ],
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: MinuteType.bodyStrong.copyWith(
                  color: enabled ? colors.onBright : colors.mute,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Everything that is not the primary action.
///
/// Text only, 48dp of target regardless of the label's height, no ripple.
class QuietAction extends StatelessWidget {
  const QuietAction({
    required this.label,
    required this.onTap,
    this.destructive = false,
    this.semanticLabel,
    super.key,
  });

  final String label;
  final VoidCallback? onTap;
  final bool destructive;

  /// For a label that only makes sense beside what it is next to.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final enabled = onTap != null;

    return Pressable(
      onTap: onTap,
      enabled: enabled,
      semanticLabel: semanticLabel ?? label,
      child: Container(
        constraints: const BoxConstraints(
          minHeight: MinuteMetrics.touchTarget,
        ),
        padding: const EdgeInsets.only(right: MinuteSpace.lg),
        alignment: Alignment.centerLeft,
        child: Text(
          label,
          style: MinuteType.body.copyWith(
            color: !enabled
                ? colors.mute
                : (destructive ? colors.alert : colors.text),
          ),
        ),
      ),
    );
  }
}

/// A [QuietAction] at the end of a line that names something: right-aligned text,
/// the full 48 dp of target, and padding to whatever edge it ends at.
class InlineAction extends StatelessWidget {
  const InlineAction({
    required this.label,
    required this.onTap,
    this.semanticLabel,
    this.endPadding = MinuteSpace.gutter,
    super.key,
  });

  final String label;

  /// For a label that only makes sense beside what it is next to.
  final String? semanticLabel;
  final double endPadding;

  /// Null while it is there and cannot be done.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Pressable(
      onTap: onTap,
      semanticLabel: semanticLabel ?? label,
      child: Container(
        constraints: const BoxConstraints(
          minHeight: MinuteMetrics.touchTarget,
          minWidth: MinuteMetrics.touchTarget,
        ),
        padding: EdgeInsets.only(left: MinuteSpace.md, right: endPadding),
        alignment: Alignment.centerRight,
        child: Text(label, style: MinuteType.body.copyWith(color: colors.text)),
      ),
    );
  }
}

/// A screen title, with an optional back affordance and trailing control.
class ScreenHeader extends StatelessWidget {
  const ScreenHeader({
    required this.title,
    this.onBack,
    this.trailing,
    super.key,
  }) : _named = false,
       _whole = true;

  /// For a screen about one thing, whose [title] is that thing's own name: as
  /// long as somebody made it, so in the size of a name, on two lines. [whole]
  /// is for one that stands nowhere else on the screen, and takes the lines it
  /// needs.
  const ScreenHeader.named({
    required this.title,
    required VoidCallback this.onBack,
    this._whole = false,
    this.trailing,
    super.key,
  }) : _named = true;

  final String title;
  final bool _named;
  final bool _whole;
  final VoidCallback? onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final text = Text(
      title,
      maxLines: _whole ? null : 2,
      overflow: _whole ? null : TextOverflow.ellipsis,
      style: (_named ? MinuteType.title : MinuteType.display).copyWith(
        color: colors.text,
      ),
    );

    return Padding(
      padding: EdgeInsets.only(
        left: onBack == null ? MinuteSpace.gutter : MinuteSpace.xs,
        right: MinuteSpace.sm,
        top: MinuteSpace.sm,
        bottom: MinuteSpace.md,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (onBack != null)
            IconButton(
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back, size: 22),
              color: colors.text,
              tooltip: 'Back',
              constraints: const BoxConstraints(
                minWidth: MinuteMetrics.touchTarget,
                minHeight: MinuteMetrics.touchTarget,
              ),
            ),
          Expanded(
            // Display type caps its scaling curve at 1.4x; the layout is
            // designed to survive the cap by wrapping rather than truncating.
            // A real heading, not just large text: screen-reader users
            // navigate by heading, and this is the only element on the screen
            // that names it.
            child: Semantics(
              header: true,
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.4,
                // One word has nowhere to wrap but inside itself. Beside four
                // buttons, on a narrow phone with large text, it gives up a
                // little size instead.
                child: _named || title.contains(' ')
                    ? text
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: text,
                      ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
