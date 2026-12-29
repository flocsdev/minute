// DESIGN BRIEF: a few views of one thing, and which of them is on screen.
// LANGUAGE: instrument · live · candid → a tint step, not a pill and not a hue.
// Framework: Flutter

/// The choice between two or three views of what a screen is about: the halves
/// of a recording, the lists of the index.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../app/theme/theme.dart';
import '../../app/theme/tokens.dart';
import '../motion.dart';

/// Segments on a panel, the chosen one a tint step up.
///
/// Luminance carries the choice, as it does for every interactive state here,
/// and the weight of the label says it again where a tint step is hard to see.
class SegmentedSwitch<T> extends StatelessWidget {
  const SegmentedSwitch({
    required this.segments,
    required this.selected,
    required this.onSelect,
    super.key,
  });

  /// Each value and its label, in order.
  final Map<T, String> segments;
  final T selected;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: MinuteTheme.colorsOf(context).panel,
      borderRadius: MinuteRadius.control,
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final fit = _fit(context, constraints.maxWidth / segments.length);
        return Row(
          children: [
            for (final MapEntry(key: value, value: label) in segments.entries)
              Expanded(
                child: _Segment(
                  label: label,
                  selected: value == selected,
                  fit: fit,
                  onTap: () => onSelect(value),
                ),
              ),
          ],
        );
      },
    ),
  );

  /// How much smaller every label has to be for the longest one to fit in
  /// [width], and 1 when it does.
  ///
  /// A label is one word, which would break in the middle where a third of a
  /// small screen is too narrow for it at large text. All of them and not only
  /// that one, or the choice would look like a difference in rank.
  double _fit(BuildContext context, double width) {
    final room = width - 2 * _labelPadding;
    var fit = 1.0;
    for (final label in segments.values) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: MinuteType.bodyStrong),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      // A pixel to spare, for what scaling a glyph rounds up.
      fit = math.min(fit, (room - 1) / painter.width);
      painter.dispose();
    }
    return fit;
  }
}

const double _labelPadding = MinuteSpace.sm;

class _Segment extends StatefulWidget {
  const _Segment({
    required this.label,
    required this.selected,
    required this.fit,
    required this.onTap,
  });

  final String label;
  final bool selected;

  /// See [SegmentedSwitch._fit].
  final double fit;
  final VoidCallback onTap;

  @override
  State<_Segment> createState() => _SegmentState();
}

class _SegmentState extends State<_Segment> {
  /// Reached with a keyboard or a switch, not a finger.
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final selected = widget.selected;
    final style = selected ? MinuteType.bodyStrong : MinuteType.body;

    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: widget.label,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: FocusableActionDetector(
        onShowFocusHighlight: (shown) => setState(() => _focused = shown),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => widget.onTap(),
          ),
        },
        child: Pressable(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: MinuteMotion.micro,
            curve: MinuteMotion.enterCurve,
            // A minimum, never a fixed height, for large text.
            constraints: const BoxConstraints(
              minHeight: MinuteMetrics.touchTarget,
            ),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(
              horizontal: _labelPadding,
              vertical: MinuteSpace.md,
            ),
            decoration: BoxDecoration(
              color: selected ? colors.ridge : colors.panel,
              borderRadius: MinuteRadius.control,
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: MinuteRadius.control,
              border: _focused
                  ? Border.all(color: colors.text, width: 1.5)
                  : null,
            ),
            child: Text(
              widget.label,
              maxLines: 1,
              softWrap: false,
              style: style.copyWith(
                color: selected ? colors.text : colors.mute,
                fontSize: (style.fontSize ?? 0) * widget.fit,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
