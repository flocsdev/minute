/// `14:05   1 h 14 min   interview`: small facts about one thing, on one line
/// for as long as they fit.
library;

import 'package:flutter/widgets.dart';

import '../../app/theme/tokens.dart';

/// Space alone tells one from the next: a mark between them would say nothing
/// that the gap does not. Where there is no room for them all, the line breaks
/// between two, and one is only broken when it is longer than the line by
/// itself, between its words.
class Readings extends StatelessWidget {
  const Readings(
    this.parts, {
    required this.style,
    this.elideLast = false,
    super.key,
  });

  final List<String> parts;
  final TextStyle style;

  /// Cuts the last one short where it does not fit on a line of its own. For a
  /// name of any length, never for a measurement.
  final bool elideLast;

  /// Wide enough that `21 July` and `9 min` are two things and not a date.
  static const double _gap = 20;

  /// The space between two readings. It grows with the text, or at large sizes
  /// it would be no wider than the space inside `42 min`.
  static double gapOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(_gap);

  @override
  Widget build(BuildContext context) => Semantics(
    label: parts.join(', '),
    excludeSemantics: true,
    child: Wrap(
      spacing: gapOf(context),
      runSpacing: MinuteSpace.xs,
      children: [
        for (final (index, part) in parts.indexed)
          if (elideLast && index == parts.length - 1)
            Text(
              part,
              style: style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            )
          else
            Text(part, style: style),
      ],
    ),
  );
}
