import 'package:flutter/material.dart';

import 'tokens.dart';

/// Assembles [ThemeData] from [MinuteColors] and [MinuteType].
///
/// Minute is a *branded world*: one identity on both platforms rather than
/// Cupertino on iOS and Material on Android. Material widgets are used as
/// machinery, not as a look — which is why almost everything Material would give
/// for free is overridden here.
///
/// Three Material defaults are switched off deliberately:
///
/// * **Elevation.** Depth is carried by surface tint steps (`void` → `panel` →
///   `ridge`), never by shadow. Shadows appear only on modal sheets, which
///   genuinely float above the page.
/// * **Surface tint.** Material 3 tints raised surfaces with the primary
///   colour. This design has no accent hue to tint with, and letting one appear
///   would break the rule that every hue on screen means something.
/// * **Ripples.** An expanding ink circle is Material's voice, not this app's.
///   Feedback here is an instant luminance step, which is what a physical
///   control does.
abstract final class MinuteTheme {
  static ThemeData light() => _build(MinuteColors.light, Brightness.light);
  static ThemeData dark() => _build(MinuteColors.dark, Brightness.dark);

  /// The token set for the current context.
  ///
  /// Widgets read colour from here rather than from
  /// `Theme.of(context).colorScheme`, because the semantic names (`live`,
  /// `warn`, `alert`, `speakers`) carry contracts that
  /// `primary`/`secondary`/`error` do not.
  static MinuteColors colorsOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? MinuteColors.dark
      : MinuteColors.light;

  static ThemeData _build(MinuteColors c, Brightness brightness) {
    final scheme = ColorScheme(
      brightness: brightness,
      // "Primary" in this system is a luminance, not a hue. Material needs
      // something in the slot; it gets the same value the primary action uses.
      primary: c.bright,
      onPrimary: c.onBright,
      secondary: c.mute,
      onSecondary: c.void_,
      error: c.alert,
      onError: c.onBright,
      surface: c.panel,
      onSurface: c.text,
    );

    final text = TextTheme(
      displayLarge: MinuteType.display.copyWith(color: c.text),
      titleLarge: MinuteType.display.copyWith(color: c.text),
      bodyLarge: MinuteType.reading.copyWith(color: c.text),
      bodyMedium: MinuteType.body.copyWith(color: c.text),
      // What Material draws a dialog's buttons and a SnackBar's action in.
      labelLarge: MinuteType.body.copyWith(color: c.text),
      bodySmall: MinuteType.secondary.copyWith(color: c.mute),
      labelSmall: MinuteType.label.copyWith(color: c.mute),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.void_,
      canvasColor: c.void_,
      textTheme: text,
      dividerTheme: DividerThemeData(
        color: c.line,
        thickness: MinuteMetrics.hairline,
        space: MinuteMetrics.hairline,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.void_,
        surfaceTintColor: Colors.transparent,
        foregroundColor: c.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: MinuteType.display.copyWith(color: c.text),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.panel,
        surfaceTintColor: Colors.transparent,
        // Sheets are the one thing that genuinely floats, so they are the one
        // thing allowed a shadow.
        elevation: 8,
        shape: const RoundedRectangleBorder(borderRadius: MinuteRadius.sheet),
      ),
      cardTheme: const CardThemeData(
        // There are no cards in this design. If one appears it is a mistake,
        // and it should at least not cast a shadow while being one.
        elevation: 0,
        margin: EdgeInsets.zero,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.text,
        // Not `ridge`: that is what a field is filled with, and selected text
        // in one looked the same as the rest.
        selectionColor: c.line,
        selectionHandleColor: c.mute,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.ridge,
        hintStyle: MinuteType.body.copyWith(color: c.mute),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: MinuteSpace.md,
          vertical: MinuteSpace.md,
        ),
        border: const OutlineInputBorder(
          borderRadius: MinuteRadius.control,
          borderSide: BorderSide.none,
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: MinuteRadius.control,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: MinuteRadius.control,
          borderSide: BorderSide(color: c.text, width: 1.5),
        ),
      ),
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
    );
  }
}
