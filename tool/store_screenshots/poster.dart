/// One image of a set: a colour, a headline set as large as it goes, the app on
/// a device, and the strip running behind it into the next image.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:minute/app/theme/tokens.dart';

import 'listing.dart';
import 'strip.dart';

const MinuteColors _colors = MinuteColors.dark;

/// What a poster says. The headline is broken into lines by hand, and in a wide
/// image, whose column of words is narrow, it may be [stacked] higher.
class Copy {
  const Copy(this.headline, this.under, {String? stacked})
    : stacked = stacked ?? headline;

  final String headline;
  final String stacked;
  final String under;
}

/// Where everything in a poster goes.
///
/// Tall images have the words over the device, wide ones beside it. Every
/// measure comes from the image's size, so a set shares one margin, one strip
/// and one top edge.
class Layout {
  Layout(this.slot, this.image)
    : _size = slot.shotFor(image).pixels,
      device = slot.shotFor(image).device;

  final Slot slot;
  final int image;
  final Size _size;
  final Device device;

  bool get isTall => _size.aspectRatio < 1.1;

  /// What type and space are measured against. A tall image is measured by its
  /// width until it is too short to hold the words and the app at that size.
  double get _unit =>
      isTall ? math.min(_size.width, _size.height / 1.85) : _size.height;

  double get _margin => isTall ? _size.width * 0.07 : _size.height * 0.085;

  /// The last of a wide set says its piece across the whole width, with the
  /// device under it.
  bool get _isClosing => !isTall && image == fields.length - 1;

  /// Whether the words have a narrow column to stand in, beside the device.
  bool get isStacked => !isTall && !_isClosing;

  Rect get headline => isTall
      ? Rect.fromLTWH(
          _margin,
          _unit * 0.09,
          _size.width - _margin * 2,
          _unit * 0.43,
        )
      : Rect.fromLTWH(
          _margin,
          _margin,
          _isClosing ? _size.width - _margin * 2 : underWidth,
          _unit * (_isClosing ? 0.44 : 0.46),
        );

  double get underWidth =>
      isTall ? _size.width - _margin * 2 : _size.width * 0.44 - _margin;

  double get underSize => _unit * (isTall ? 0.043 : 0.037);

  /// Under two lines of the smaller words.
  double get _stripTop => headline.bottom + underSize * 4.2;

  Rect get strip => Rect.fromLTWH(
    0,
    switch (slot.stripTop) {
      final share? => _size.height * share,
      null when isTall => _stripTop,
      null => _size.height * 0.745,
    },
    _size.width,
    slot.stripTop == null && isTall ? _unit * 0.25 : _size.height * 0.17,
  );

  /// Every second device runs off the right edge, by its bezel and the app's
  /// own margin and nothing that can be read.
  bool get _breaksEdge => image.isOdd;

  /// The outside of the device, all the way down, past the edge of the image.
  Rect get outline {
    // Where the strip is not above the device, it has to show beside it.
    final stripBeside = !isTall || slot.stripTop != null;
    final width =
        _size.width *
        (!isTall
            ? 0.48
            : stripBeside
            ? 0.7
            : 0.84);
    final scale = width / device.width;
    final height = (device.screen.height + device.bezel * 2) * scale;
    final left = _breaksEdge
        ? _size.width - width + (device.bezel + 5) * scale
        : stripBeside
        ? _size.width - width - _margin * 0.6
        : _margin;
    final top = isTall
        ? _stripTop + _unit * (slot.stripTop == null ? 0.125 : 0)
        : _isClosing
        ? headline.bottom + underSize * 1.3
        // A short device still reaches the bottom edge, and goes past it.
        : math.max(_margin * 1.15, _size.height - height * 0.96);
    return Rect.fromLTWH(left, top, width, height);
  }
}

class Poster extends StatelessWidget {
  const Poster({
    required this.layout,
    required this.copy,
    required this.app,
    super.key,
  });

  final Layout layout;
  final Copy copy;
  final Widget app;

  @override
  Widget build(BuildContext context) {
    final field = fields[layout.image];
    final onVoid = field == ink;
    final words = onVoid ? _colors.text : ink;
    final headline = layout.headline;
    return ColoredBox(
      color: field,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned.fromRect(
            rect: layout.strip,
            child: CustomPaint(painter: StripPainter(from: layout.image * 100)),
          ),
          Positioned.fromRect(
            rect: layout.outline,
            child: FittedBox(
              child: _Outlined(
                device: layout.device,
                color: words,
                clearance:
                    clearanceAt(layout.strip.height) *
                    layout.device.width /
                    layout.outline.width,
                field: field,
                child: app,
              ),
            ),
          ),
          Positioned(
            left: headline.left,
            top: headline.top,
            width: headline.width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Headline(
                  layout.isStacked ? copy.stacked : copy.headline,
                  within: headline.size,
                  color: words,
                ),
                SizedBox(height: layout.underSize * 0.7),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: layout.underWidth),
                  child: _Balanced(
                    copy.under,
                    style: _sans(layout.underSize, 500, color: words).copyWith(
                      height: 1.28,
                      letterSpacing: layout.underSize * -0.012,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

TextStyle _sans(double size, double weight, {required Color color}) =>
    TextStyle(
      fontFamily: MinuteFonts.sans,
      fontSize: size,
      fontVariations: MinuteFonts.weight(weight),
      color: color,
    );

/// As large as the lines it is given fit [within].
class _Headline extends StatelessWidget {
  const _Headline(this.words, {required this.within, required this.color});

  final String words;
  final Size within;
  final Color color;

  static const double _leading = 0.95;

  TextStyle _at(double size) => _sans(
    size,
    650,
    color: color,
  ).copyWith(height: _leading, letterSpacing: size * -0.038);

  @override
  Widget build(BuildContext context) {
    final measured = TextPainter(
      text: TextSpan(text: words, style: _at(100)),
      textDirection: TextDirection.ltr,
    )..layout();
    final double size =
        math.min(
          within.width / measured.width,
          within.height / measured.height,
        ) *
        100;
    measured.dispose();
    return Text(
      words,
      softWrap: false,
      overflow: TextOverflow.visible,
      style: _at(size),
    );
  }
}

/// Words whose lines are about as long as each other, and never one word on the
/// last of them.
class _Balanced extends StatelessWidget {
  const _Balanced(this.words, {required this.style});

  final String words;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final painter = TextPainter(
        text: TextSpan(text: words, style: style),
        textDirection: TextDirection.ltr,
      );
      int linesAt(double width) {
        painter.layout(maxWidth: width);
        return painter.computeLineMetrics().length;
      }

      var width = constraints.maxWidth;
      final lines = linesAt(width);
      final step = width / 100;
      while (width > step && linesAt(width - step) == lines) {
        width -= step;
      }
      painter.dispose();
      return SizedBox(
        width: width,
        child: Text(words, style: style),
      );
    },
  );
}

/// A device as a drawing of one: its outline, and the screen in it. The [field]
/// shows for a little way around it, where the strip passes behind.
class _Outlined extends StatelessWidget {
  const _Outlined({
    required this.device,
    required this.color,
    required this.clearance,
    required this.field,
    required this.child,
  });

  final Device device;
  final Color color;
  final double clearance;
  final Color field;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(device.bezel),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(device.corner + device.bezel),
      // Spread and not a border: a border leaves a hairline of the strip.
      boxShadow: [BoxShadow(color: field, spreadRadius: clearance)],
    ),
    child: Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(device.corner),
      ),
      // The screen and the ink around it are one colour, so it is set off the
      // way the app sets one surface off another.
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(device.corner),
        border: Border.all(color: _colors.line),
      ),
      width: device.screen.width,
      height: device.screen.height,
      child: child,
    ),
  );
}

/// Play's feature graphic: the icon, the name and what it means, and the strip.
class FeatureGraphic extends StatelessWidget {
  const FeatureGraphic({required this.icon, super.key});

  static const Size pixels = Size(1024, 500);

  final ui.Image icon;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: ice,
    child: Stack(
      children: [
        const Positioned(
          left: 0,
          right: 0,
          top: 350,
          height: 92,
          // Set so that no ink passes behind the icon, which is ink itself.
          child: CustomPaint(painter: StripPainter(from: 21, span: 85)),
        ),
        Positioned(
          left: 88,
          top: 88,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: ice,
              borderRadius: BorderRadius.circular(74),
            ),
            padding: const EdgeInsets.all(8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(66),
              child: RawImage(
                image: icon,
                width: 296,
                height: 296,
                filterQuality: FilterQuality.medium,
              ),
            ),
          ),
        ),
        Positioned(
          left: 436,
          top: 80,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Minute',
                style: _sans(
                  148,
                  650,
                  color: ink,
                ).copyWith(height: 1, letterSpacing: -5.6),
              ),
              const SizedBox(height: 6),
              Text(
                'Meeting minutes.\nAnd minute: small, exact.',
                style: _sans(
                  34,
                  500,
                  color: ink,
                ).copyWith(height: 1.22, letterSpacing: -0.4),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// A set as it lies in the store, to judge it by.
class ContactSheet extends StatelessWidget {
  const ContactSheet(this.images, {super.key});

  static const double _gap = 20;

  final List<ui.Image> images;

  /// All of a set at one height, in about the same width for every set.
  static Size _sizeOf(ui.Image image, List<ui.Image> images) {
    final height =
        4800 / images.fold(0, (sum, image) => sum + image.width / image.height);
    return Size(
      (height * image.width / image.height).roundToDouble(),
      height.roundToDouble(),
    );
  }

  static Size sizeOf(List<ui.Image> images) => Size(
    images.fold(
      _gap,
      (sum, image) => sum + _sizeOf(image, images).width + _gap,
    ),
    _sizeOf(images.first, images).height + _gap * 2,
  );

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFFFFFFFF),
    child: Padding(
      padding: const EdgeInsets.all(_gap),
      child: Row(
        spacing: _gap,
        children: [
          for (final image in images)
            RawImage(
              image: image,
              width: _sizeOf(image, images).width,
              height: _sizeOf(image, images).height,
              filterQuality: FilterQuality.medium,
            ),
        ],
      ),
    ),
  );
}
