/// Renders a screen to a PNG, so a visual change can be looked at without a
/// phone.
///
/// Not a golden: nothing compares the pixels. `test/screens/` renders every
/// screen through here into `build/screens/`, and the only thing asserted is
/// that each one laid out without an exception.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/theme/theme.dart';

/// The reference phone: a Samsung S23.
const Size phone = Size(412, 915);
const double _devicePixelRatio = 2.625;

/// The status bar and the gesture bar, in logical pixels.
const double _statusBar = 30;
const double _gestureBar = 16;

/// Loads the fonts the app ships.
///
/// A widget test draws every glyph as a box until this runs. The families come
/// from the built font manifest, so they are the pubspec's list, icons included.
Future<void> loadAppFonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest.cast<Map<String, Object?>>()) {
    final loader = FontLoader(family['family']! as String);
    for (final font
        in (family['fonts']! as List).cast<Map<String, Object?>>()) {
      loader.addFont(rootBundle.load(font['asset']! as String));
    }
    await loader.load();
  }
}

/// [home] in the real theme, and nothing on top of it.
class ThemedApp extends StatelessWidget {
  const ThemedApp({required this.brightness, required this.home, super.key});

  final Brightness brightness;
  final Widget home;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: brightness == Brightness.dark
        ? MinuteTheme.dark()
        : MinuteTheme.light(),
    home: home,
  );
}

/// Pumps [home] in the real theme at phone size and writes
/// `build/screens/<theme>/<name>.png`.
///
/// [height] makes the page taller than the phone, for a screen worth seeing
/// whole, and [width] makes it another phone. [act] runs once the screen is up — a tap to reach another tab.
Future<void> renderScreen(
  WidgetTester tester,
  String name,
  Widget home, {
  required Brightness brightness,
  List<Override> overrides = const [],
  double textScale = 1,
  double? width,
  double? height,
  Future<void> Function()? act,
}) async {
  final view = tester.view
    ..devicePixelRatio = _devicePixelRatio
    ..physicalSize =
        Size(width ?? phone.width, height ?? phone.height) * _devicePixelRatio
    ..padding = const FakeViewPadding(
      top: _statusBar * _devicePixelRatio,
      bottom: _gestureBar * _devicePixelRatio,
    );
  addTearDown(view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  final page = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: page,
      child: ProviderScope(
        overrides: overrides,
        child: ThemedApp(brightness: brightness, home: home),
      ),
    ),
  );
  await _settle(tester);
  if (act != null) {
    await act();
    await _settle(tester);
  }

  final boundary =
      page.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  // Rasterising is real work on another thread, which a test's fake clock
  // never lets finish.
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _devicePixelRatio);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final file = File('build/screens/${brightness.name}/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(png!.buffer.asUint8List());
  });
}

/// Long enough for data to arrive and entrances to finish. Not
/// `pumpAndSettle`: the live strip pulses for as long as it is on screen.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}
