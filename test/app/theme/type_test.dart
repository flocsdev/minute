/// The two rules of type that nothing on screen reports when they break.
library;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/app/theme/tokens.dart';

void main() {
  final sans = {
    'display': MinuteType.display,
    'heading': MinuteType.heading,
    'title': MinuteType.title,
    'reading': MinuteType.reading,
    'readingItalic': MinuteType.readingItalic,
    'body': MinuteType.body,
    'bodyStrong': MinuteType.bodyStrong,
    'secondary': MinuteType.secondary,
    'secondaryStrong': MinuteType.secondaryStrong,
  };
  final mono = {
    'readout': MinuteType.readout,
    'reading_': MinuteType.reading_,
    'label': MinuteType.label,
  };

  test('mono is for what the machine measured, and for nothing else', () {
    for (final MapEntry(key: name, value: style) in sans.entries) {
      expect(style.fontFamily, MinuteFonts.sans, reason: name);
    }
    for (final MapEntry(key: name, value: style) in mono.entries) {
      expect(style.fontFamily, MinuteFonts.mono, reason: name);
    }
  });

  test("a dialog's buttons are in the app's face, not the phone's", () {
    for (final theme in [MinuteTheme.light(), MinuteTheme.dark()]) {
      expect(theme.textTheme.labelLarge?.fontFamily, MinuteFonts.sans);
    }
  });

  test('every style declares its weight on the variable axis', () {
    // Both families default to 400. `fontWeight` alone draws a heading at the
    // body weight, and nothing raises an error.
    for (final MapEntry(key: name, value: style) in {
      ...sans,
      ...mono,
    }.entries) {
      expect(
        style.fontVariations,
        MinuteFonts.weight((style.fontWeight ?? FontWeight.w400).value * 1.0),
        reason: name,
      );
    }
  });
}
