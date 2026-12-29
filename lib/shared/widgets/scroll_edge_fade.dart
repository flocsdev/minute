/// The end of a list that runs under something.
///
/// A list that goes on past a header or a control has to say so. A line there
/// says that two things meet, all the time, whether or not there is anything
/// beyond it. This says it only while there is: the last 16 dp of the list sink
/// into the page, on the side where more of it is hidden.
library;

import 'package:flutter/widgets.dart';

import '../../app/theme/theme.dart';
import '../../app/theme/tokens.dart';

/// Fades the top and the bottom of [child], a vertical scroll view that stands
/// on the `void` of the page.
///
/// The page's colour is painted over the edges, rather than the list being
/// masked at them. On one flat colour the two look the same, and a `ShaderMask`
/// draws the whole list off screen first, in every frame of a scroll. This
/// costs two gradients, and repaints without building or laying out anything.
class ScrollEdgeFade extends StatefulWidget {
  const ScrollEdgeFade({required this.child, super.key});

  final Widget child;

  /// How far a fade reaches into the list.
  static const double extent = MinuteSpace.lg;

  @override
  State<ScrollEdgeFade> createState() => _ScrollEdgeFadeState();
}

/// How far each fade has come, from 0 to 1.
typedef _Strength = ({double top, double bottom});

class _ScrollEdgeFadeState extends State<ScrollEdgeFade> {
  final _strength = ValueNotifier<_Strength>((top: 0, bottom: 0));

  @override
  void dispose() {
    _strength.dispose();
    super.dispose();
  }

  bool _onNotification(Notification notification) {
    final metrics = switch (notification) {
      // The first layout, and content that grew or shrank under a list nobody
      // is scrolling.
      ScrollMetricsNotification(depth: 0, :final metrics) => metrics,
      ScrollNotification(depth: 0, :final metrics) => metrics,
      // Something that scrolls inside the list.
      _ => null,
    };
    if (metrics != null) {
      // It comes with the content that goes under the edge, not all at once
      // with the first pixel of it.
      double of(double hidden) => (hidden / ScrollEdgeFade.extent).clamp(0, 1);
      _strength.value = (
        top: of(metrics.extentBefore),
        bottom: of(metrics.extentAfter),
      );
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<Notification>(
    onNotification: _onNotification,
    child: CustomPaint(
      foregroundPainter: _EdgePainter(
        strength: _strength,
        page: MinuteTheme.colorsOf(context).void_,
      ),
      child: widget.child,
    ),
  );
}

class _EdgePainter extends CustomPainter {
  _EdgePainter({required this.strength, required this.page})
    : super(repaint: strength);

  final ValueNotifier<_Strength> strength;
  final Color page;

  @override
  void paint(Canvas canvas, Size size) {
    final (:top, :bottom) = strength.value;
    const extent = ScrollEdgeFade.extent;
    _fade(
      canvas,
      Rect.fromLTWH(0, 0, size.width, extent),
      from: Alignment.topCenter,
      strength: top,
    );
    _fade(
      canvas,
      Rect.fromLTWH(0, size.height - extent, size.width, extent),
      from: Alignment.bottomCenter,
      strength: bottom,
    );
  }

  void _fade(
    Canvas canvas,
    Rect edge, {
    required Alignment from,
    required double strength,
  }) {
    if (strength == 0) return;
    canvas.drawRect(
      edge,
      Paint()
        ..shader = LinearGradient(
          begin: from,
          end: -from,
          colors: [
            page.withValues(alpha: strength),
            page.withValues(alpha: 0),
          ],
        ).createShader(edge),
    );
  }

  @override
  bool shouldRepaint(_EdgePainter old) =>
      old.strength != strength || old.page != page;
}
