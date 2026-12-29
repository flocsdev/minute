// Framework: Flutter
// Screen: Minute detail → Summary | Transcript

/// The two halves of a recording, and which one is on screen.
library;

import 'package:flutter/widgets.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/widgets/segmented_switch.dart';
import '../minute_status.dart';

/// The switch, on a strip of the page that stays at the top once it gets there.
class DetailViewSwitch extends StatelessWidget {
  const DetailViewSwitch({
    required this.selected,
    required this.onSelect,
    this.pinned = false,
    super.key,
  });

  final DetailView selected;

  /// True while the page is passing under it, which draws the edge it passes
  /// under. The player at the other end of the page has the same one.
  final bool pinned;
  final ValueChanged<DetailView> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return DecoratedBox(
      // Opaque: the page scrolls under it once it is pinned.
      decoration: BoxDecoration(
        color: colors.void_,
        border: Border(
          bottom: BorderSide(color: pinned ? colors.line : colors.void_),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: MinuteSpace.gutter,
          vertical: MinuteSpace.sm,
        ),
        child: SegmentedSwitch(
          segments: const {
            DetailView.summary: 'Summary',
            DetailView.transcript: 'Transcript',
          },
          selected: selected,
          onSelect: onSelect,
        ),
      ),
    );
  }
}
