/// What the system draws before or outside Flutter (the launch screen, the widget
/// and the launcher shortcut) comes from native resources, which repeat the
/// palette. A change to `tokens.dart` has to reach them.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/theme/tokens.dart';

void main() {
  for (final (folder, palette) in [
    ('values', MinuteColors.light),
    ('values-night', MinuteColors.dark),
  ]) {
    test('$folder/colors.xml is the palette', () {
      final xml = File(
        'android/app/src/main/res/$folder/colors.xml',
      ).readAsStringSync();
      final colors = {
        for (final match in RegExp(
          '<color name="([a-z_]+)">#([0-9A-F]{6})</color>',
        ).allMatches(xml))
          match.group(1): Color(
            0xFF000000 | int.parse(match.group(2) ?? '', radix: 16),
          ),
      };
      expect(colors, {
        'minute_void': palette.void_,
        'minute_panel': palette.panel,
        'minute_ridge': palette.ridge,
        'minute_text': palette.text,
        'minute_bright': palette.bright,
        'minute_on_bright': palette.onBright,
        'minute_live': palette.live,
      });
    });
  }

  test('the iOS launch screen is the page colour, light and dark', () {
    final set =
        jsonDecode(
              File(
                'ios/Runner/Assets.xcassets/LaunchBackground.colorset/'
                'Contents.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    final colors = {
      for (final entry in (set['colors'] as List).cast<Map<String, dynamic>>())
        entry.containsKey('appearances') ? 'dark' : 'light': _color(entry),
    };
    expect(colors, {
      'light': MinuteColors.light.void_,
      'dark': MinuteColors.dark.void_,
    });

    final storyboard = File(
      'ios/Runner/Base.lproj/LaunchScreen.storyboard',
    ).readAsStringSync();
    expect(
      storyboard,
      contains('<color key="backgroundColor" name="LaunchBackground"/>'),
    );
  });
}

/// One colour of an asset catalog, its channels written as `0xF1`.
Color _color(Map<String, dynamic> entry) {
  final parts =
      (entry['color'] as Map<String, dynamic>)['components']
          as Map<String, dynamic>;
  int channel(String name) => int.parse(parts[name] as String);
  return Color.fromARGB(255, channel('red'), channel('green'), channel('blue'));
}
