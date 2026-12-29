/// The contrast audit, as a test rather than a spreadsheet.
///
/// A palette tweak that quietly drops a token under its floor is exactly the
/// regression a one-off audit cannot catch, so the floors are checked on every
/// commit.
///
/// The floors are WCAG 2.1 AA:
///
/// - **4.5:1** for body text.
/// - **3:1** for large text (≥18.66px bold or ≥24px), and for non-text marks
///   like icons and meaningful graphical objects.
///
/// This file also pins the two rules that make the palette a *system* rather
/// than a set of nice colours, both of which are otherwise easy to erode:
///
/// 1. **Interaction is luminance, not hue.** `bright` must be the highest-
///    contrast thing available against the page in both themes. The moment an
///    accent hue outshines it, the app has an accent colour and the rule is
///    dead.
/// 2. **Chroma encodes category.** State colours are saturated; speaker
///    colours are muted. If a speaker colour ever gets as vivid as `warn`,
///    someone will read an identity as an alarm.
library;

import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/theme/tokens.dart';

/// WCAG relative luminance.
double _luminance(Color color) {
  double channel(double component) => component <= 0.03928
      ? component / 12.92
      : math.pow((component + 0.055) / 1.055, 2.4).toDouble();

  return 0.2126 * channel(color.r) +
      0.7152 * channel(color.g) +
      0.0722 * channel(color.b);
}

/// WCAG contrast ratio, 1.0–21.0.
double contrastRatio(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

const double bodyFloor = 4.5;
const double markFloor = 3.0;

void main() {
  final themes = {'light': MinuteColors.light, 'dark': MinuteColors.dark};

  group('text clears the body floor', () {
    themes.forEach((name, c) {
      test('text on void ($name)', () {
        expect(contrastRatio(c.text, c.void_), greaterThanOrEqualTo(bodyFloor));
      });

      test('mute on void ($name)', () {
        // `mute` carries real content — meta lines, explanations, every
        // secondary reading — so it is held to the body floor rather than the
        // mark floor. A "secondary" colour that fails 4.5:1 is a colour that
        // makes half the interface unreadable in sunlight.
        expect(contrastRatio(c.mute, c.void_), greaterThanOrEqualTo(bodyFloor));
      });

      test('text and mute on panel and ridge ($name)', () {
        // Panels are a tint step off the page, and text sits on all three
        // levels: `mute` on `ridge` is every hint in every field. The depth
        // grammar is only usable if it does not cost legibility at any step.
        for (final surface in [c.panel, c.ridge]) {
          expect(contrastRatio(c.text, surface), greaterThanOrEqualTo(bodyFloor));
          expect(contrastRatio(c.mute, surface), greaterThanOrEqualTo(bodyFloor));
        }
      });

      test('onBright on bright ($name)', () {
        expect(
          contrastRatio(c.onBright, c.bright),
          greaterThanOrEqualTo(bodyFloor),
        );
      });
    });
  });

  group('state colours clear the body floor', () {
    // They are held to the body floor rather than the mark floor because every
    // one of them labels itself in words — `RECORDING`, `TRANSCRIPTION FAILED`
    // — and state is never communicated by colour alone in this app.
    themes.forEach((name, c) {
      test('live, warn and alert on void ($name)', () {
        expect(
          contrastRatio(c.live, c.void_),
          greaterThanOrEqualTo(bodyFloor),
          reason: 'live',
        );
        expect(
          contrastRatio(c.warn, c.void_),
          greaterThanOrEqualTo(bodyFloor),
          reason: 'warn',
        );
        expect(
          contrastRatio(c.alert, c.void_),
          greaterThanOrEqualTo(bodyFloor),
          reason: 'alert',
        );
      });
    });
  });

  group('speaker colours are legible and distinguishable', () {
    themes.forEach((name, c) {
      test('every speaker clears the mark floor on void ($name)', () {
        // Mark floor, not body: these are blocks in the strip and a chip
        // beside a name, never prose.
        for (var i = 0; i < c.speakers.length; i++) {
          expect(
            contrastRatio(c.speakers[i], c.void_),
            greaterThanOrEqualTo(markFloor),
            reason: 'speaker $i in $name',
          );
        }
      });

      test('adjacent speakers separate from each other ($name)', () {
        // Two blocks that sit side by side in the strip must not read as one,
        // including a last speaker beside somebody nobody could identify.
        for (var i = 1; i < c.speakers.length; i++) {
          expect(
            contrastRatio(c.speakers[i], c.speakers[i - 1]),
            greaterThan(1.15),
            reason: 'speakers ${i - 1} and $i in $name',
          );
        }
      });

      test('eight speakers get eight colours ($name)', () {
        final eight = [for (var i = 0; i < 8; i++) c.speaker(i)];
        expect(eight.toSet(), hasLength(8));
        // Nobody who was identified looks like somebody who was not.
        expect(eight, isNot(contains(c.speaker(null))));
        expect(c.speaker(8), c.speaker(0), reason: 'the ninth starts over');
      });

      test('neighbours alternate light and dark ($name)', () {
        // What keeps two people apart in greyscale and for a colour-blind
        // reader, where hue says nothing. The ninth speaker wraps to the
        // first colour, so that pair is held to it too.
        for (var i = 0; i < 8; i++) {
          final (lighter, darker) = i.isEven ? (i, i + 1) : (i + 1, i);
          expect(
            _luminance(c.speaker(lighter)),
            greaterThan(_luminance(c.speaker(darker))),
            reason: 'speakers $i and ${i + 1} in $name',
          );
          expect(
            contrastRatio(c.speaker(i), c.speaker(i + 1)),
            greaterThan(1.35),
            reason: 'speakers $i and ${i + 1} in $name',
          );
        }
      });
    });
  });

  group('the palette rules that make it a system', () {
    themes.forEach((name, c) {
      test('interaction outshines every hue ($name)', () {
        // Rule 1. `bright` is the primary action, and it is a luminance rather
        // than a hue precisely so it cannot be out-competed. If any state or
        // speaker colour ever contrasts harder against the page, the eye will
        // go there first and the button stops being the button.
        final action = contrastRatio(c.bright, c.void_);
        for (final hue in [c.live, c.warn, c.alert, ...c.speakers]) {
          expect(
            contrastRatio(hue, c.void_),
            lessThan(action),
            reason: 'a hue outshines the primary action in $name',
          );
        }
      });

      test('state is more saturated than identity ($name)', () {
        // Rule 2. Chroma is the channel that separates "the machine is telling
        // you something" from "this is who was talking".
        double chroma(Color x) =>
            HSLColor.fromColor(x).saturation;

        final quietestState = [
          c.live,
          c.warn,
          c.alert,
        ].map(chroma).reduce(math.min);
        final loudestSpeaker = c.speakers.map(chroma).reduce(math.max);

        expect(
          loudestSpeaker,
          lessThan(quietestState),
          reason: 'a speaker colour is louder than a state colour in $name',
        );
      });
    });
  });

  group('rules are visible without becoming furniture', () {
    themes.forEach((name, c) {
      test('line separates from void ($name)', () {
        // Depth here is tint steps, so a rule is a functional separator rather
        // than the depth system itself. Deliberately not held to 3:1 — a rule
        // at 3:1 reads as a border, and this design draws boundaries with
        // surface changes.
        final ratio = contrastRatio(c.line, c.void_);
        expect(ratio, greaterThan(1.2), reason: name);
        expect(ratio, lessThan(3), reason: '$name: a rule this loud is a box');
      });

      test('the tint steps are distinguishable ($name)', () {
        // The whole depth grammar rests on these being separable. If panel and
        // void look the same, every group on every screen disappears.
        expect(contrastRatio(c.panel, c.void_), greaterThan(1.05), reason: name);
        expect(contrastRatio(c.ridge, c.panel), greaterThan(1.05), reason: name);
      });
    });
  });
}
