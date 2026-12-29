/// Which images the stores take. How one is composed is in `poster.dart`.
///
/// The sizes were read from the stores' own pages on 2026-12-29:
///
/// * https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications
/// * https://support.google.com/googleplay/android-developer/answer/9866151
library;

import 'dart:ui';

/// What the app runs on in an image, in its own logical pixels.
class Device {
  const Device(this.screen, {this.corner = 44, this.bezel = 9});
  const Device.tablet(Size screen) : this(screen, corner: 18, bezel: 14);

  /// What the app lays itself out at.
  final Size screen;
  final double corner;
  final double bezel;

  double get width => screen.width + bezel * 2;
}

/// The pixels a store takes, and the device in them.
typedef Shot = ({Size pixels, Device device});

/// One place in a store's listing that wants its own images.
class Slot {
  const Slot(
    this.folder,
    this.shots, {
    this.owned = 'phone',
    this.poster = true,
    this.stripTop,
  });

  final String folder;

  /// One for every image, or one for each of them in turn.
  final List<Shot> shots;

  /// What its owner calls the device.
  final String owned;

  /// A poster, or nothing but the app from edge to edge.
  final bool poster;

  /// Where the strip runs, as a share of the height, in a set whose images are
  /// not all of one shape. It has to be the same in each for the strip to go on
  /// from one to the next.
  final double? stripTop;

  Shot shotFor(int image) => shots[image % shots.length];
}

/// A phone's width is a real one. Its bottom is always past the edge of the
/// image, so its height is not: a shorter one leaves a page further to scroll.
const double _phoneHeight = 860;

const _iPhone63 = Device(Size(402, _phoneHeight));
const _iPhone69 = Device(Size(440, _phoneHeight));
const _duoOuter = Device(Size(466, 678), corner: 36);
const _duoInner = Device(Size(669, 951), corner: 30);
const _iPad = Device.tablet(Size(744, 1133));
const _androidPhone = Device(Size(412, _phoneHeight), corner: 36);
const _tablet7 = Device.tablet(Size(600, 960));
const _tablet10 = Device.tablet(Size(800, 1280));
const _foldableOuter = Device(Size(412, 659), corner: 30);
const _foldableSquare = Device(Size(720, 720), corner: 26);
const _foldableWide = Device(Size(640, 853), corner: 26);

/// Play wants at least one wide, one square and one folded.
const List<Shot> _foldable = [
  (pixels: Size(2560, 1920), device: _foldableWide),
  (pixels: Size(2160, 2160), device: _foldableSquare),
  (pixels: Size(2560, 1920), device: _foldableWide),
  (pixels: Size(2560, 1920), device: _foldableWide),
  (pixels: Size(1600, 2560), device: _foldableOuter),
  (pixels: Size(2560, 1920), device: _foldableWide),
];

const List<Slot> slots = [
  Slot('app-store/iphone-6.3', [(pixels: Size(1206, 2622), device: _iPhone63)]),
  Slot('app-store/iphone-6.9', [(pixels: Size(1320, 2868), device: _iPhone69)]),
  Slot('app-store/iphone-duo-outer', [
    (pixels: Size(1398, 2034), device: _duoOuter),
  ]),
  Slot('app-store/iphone-duo-inner', [
    (pixels: Size(2853, 2007), device: _duoInner),
  ]),
  Slot('app-store/ipad-13', [
    (pixels: Size(2752, 2064), device: _iPad),
  ], owned: 'iPad'),
  Slot('google-play/phone', [
    (pixels: Size(1440, 2560), device: _androidPhone),
  ]),
  Slot('google-play/tablet-7', [
    (pixels: Size(2560, 1440), device: _tablet7),
  ], owned: 'tablet'),
  Slot('google-play/tablet-10', [
    (pixels: Size(3200, 1800), device: _tablet10),
  ], owned: 'tablet'),
  Slot('google-play/foldable', _foldable, stripTop: 0.7),

  // Play asks for no text but the app's own in the images of a tablet, and for
  // no bars around it in those of a foldable.
  Slot('google-play/app-only/tablet-7', [
    (pixels: Size(1440, 2560), device: Device.tablet(Size(600, 1066.67))),
  ], poster: false),
  Slot('google-play/app-only/tablet-10', [
    (pixels: Size(1800, 3200), device: Device.tablet(Size(800, 1422.22))),
  ], poster: false),
  Slot('google-play/app-only/foldable', [
    (pixels: Size(1600, 2560), device: Device(Size(412, 659.2))),
    (pixels: Size(2160, 2160), device: Device(Size(720, 720))),
    (pixels: Size(2560, 1920), device: Device(Size(853.33, 640))),
  ], poster: false),
];
