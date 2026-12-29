// Framework: Flutter
// Screen: Archive → filter by kind

/// Narrows the archive, and a search of it, to one kind of conversation.
library;

import 'package:flutter/widgets.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/motion.dart';
import '../../cleanup/summary_shape.dart';

class ArchiveKindBar extends StatelessWidget {
  const ArchiveKindBar({
    required this.kinds,
    required this.selected,
    required this.onSelect,
    super.key,
  });

  final List<SummaryShape> kinds;

  /// Null for all of them.
  final SummaryShape? selected;
  final ValueChanged<SummaryShape?> onSelect;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.gutter),
    child: Row(
      spacing: MinuteSpace.sm,
      children: [
        for (final kind in [null, ...kinds])
          _Chip(
            label: kind?.plural ?? 'All',
            selected: kind == selected,
            onTap: () => onSelect(kind),
          ),
      ],
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        // Drawn 32 high and tapped 48: the rest is invisible.
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: MinuteMetrics.touchTarget,
          ),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: AnimatedContainer(
              duration: MinuteMotion.micro,
              curve: MinuteMotion.enterCurve,
              constraints: const BoxConstraints(
                minWidth: MinuteMetrics.touchTarget,
                minHeight: MinuteSpace.xxl,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: MinuteSpace.md,
                vertical: MinuteSpace.xs,
              ),
              decoration: BoxDecoration(
                color: selected ? colors.ridge : colors.void_,
                border: Border.all(
                  color: selected ? colors.ridge : colors.line,
                ),
                borderRadius: MinuteRadius.control,
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  label,
                  // One weight for both, so choosing one does not move the
                  // rest.
                  style: MinuteType.body.copyWith(
                    color: selected ? colors.text : colors.mute,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
