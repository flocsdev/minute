/// The strip that runs through a set of posters: one conversation, as the app
/// draws one, from the left edge of the first image to the last words in the
/// sixth.
library;

import 'package:flutter/widgets.dart';
import 'package:minute/app/theme/tokens.dart';

const MinuteColors _colors = MinuteColors.dark;

final Color ice = _colors.speakers[0];
final Color lilac = _colors.speakers[1];
final Color sand = _colors.speakers[2];
final Color sky = _colors.speakers[3];
final Color rose = _colors.speakers[4];
final Color ink = _colors.void_;

/// The field each image is, in their order.
final List<Color> fields = [ice, lilac, sand, sky, rose, ink];

/// Who speaks until when, and null for a silence. An image is 100 wide, and a
/// turn that goes on past a hundred is cut by the edge and picked up by the next
/// image, so its colour has to stand out on both fields.
final List<(double, Color?)> _conversation = [
  (7, null),
  (23, lilac),
  (29, ink),
  (43, sand),
  (47, rose),
  (59, null),
  (74, sky),
  (80, ink),
  (91, lilac),
  (110, sand), // ice to lilac

  (116, ink),
  (133, ice),
  (138, sand),
  (147, null),
  (163, rose),
  (169, ink),
  (183, sand),
  (189, ice),
  (210, sky), // lilac to sand

  (215, ink),
  (232, lilac),
  (238, ice),
  (248.5, null),
  (263, sky),
  (268, ink),
  (284, ice),
  (290, sky),
  (310, lilac), // sand to sky

  (316, ink),
  (333, rose),
  (338, ice),
  (347, null),
  (364, sand),
  (370, lilac),
  (385, ice),
  (391, rose),
  (409, ink), // sky to rose

  (425, sky),
  (431, lilac),
  (440, null),
  (456, ice),
  (461, ink),
  (477, lilac),
  (483, ink),
  (490, ice),
  (511, sky), // rose to void

  (517, rose),
  (534, lilac),
  (540, sand),
  (553, null),
  (567, ice),
  (572, lilac),
  (583, rose),
];

/// The space around whatever stands in front of a strip of [height]: what the
/// strip leaves around each turn, so that ink never runs into ink.
double clearanceAt(double height) => height * StripPainter._breath * 1.2;

/// The [span] of the strip that starts at [from]: by default, one image of it.
class StripPainter extends CustomPainter {
  const StripPainter({required this.from, this.span = 100});

  final double from;
  final double span;

  /// The corners and the breath between two turns, as shares of the height:
  /// what 3 and 2.5 are of the 44 the app draws it at.
  static const double _corner = 3 / 44;
  static const double _breath = 2.5 / 44;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / span;
    final inset = size.height * _breath / 2;
    final corner = Radius.circular(size.height * _corner);
    canvas.clipRect(Offset.zero & size);
    var start = 0.0;
    for (final (end, color) in _conversation) {
      if (color != null) {
        canvas.drawRRect(
          RRect.fromLTRBR(
            (start - from) * unit + inset,
            0,
            (end - from) * unit - inset,
            size.height,
            corner,
          ),
          Paint()..color = color,
        );
      }
      start = end;
    }
  }

  @override
  bool shouldRepaint(StripPainter old) => old.from != from || old.span != span;
}
