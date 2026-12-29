/// The design system, in executable form.
///
/// The derivation lives in `docs/design/00-system.md`. If the two disagree,
/// this file is what ships and the document is the bug.
///
/// ## The audit, in short
///
/// Minute records conversations and transcribes them on the device. The
/// domain's physical world is microphones, level meters, tally lights,
/// timecode, and the scrubber — but its *information* is not amplitude. Nobody
/// reading a conversation back wants to know how loud it was. They want to know
/// **who spoke, when, for how long, and where the silences were**.
///
/// So the core object is the **utterance**: a bounded block of speech with a
/// start, an end, a speaker, and words. That is not a metaphor borrowed for
/// looks — it is literally what the VAD emits, what the recognizer consumes,
/// what diarization labels, and what the agent retrieves. It is also how people
/// think: *the bit where she said the thing about Q3*.
///
/// The second unfakeable fact about this app is that the machine is **here**.
/// The models are physically on the phone, RAM is a real constraint, and a
/// scheduler swaps them in and out. A cloud transcription app cannot show you
/// any of that, because there is nothing to show.
///
/// ## Language: instrument · live · candid
///
/// * **instrument** — every reading is monospaced and nothing else is, the grid
///   is tight, radii are small, and nothing is decorated. Instruments are not blobby.
/// * **live** — motion is reserved for things that are actually happening now.
///   If it moves, it is because the microphone is open or a model is working.
/// * **candid** — the machine shows its own state: which model is loaded, how
///   much memory is left, how sure it is. Honesty as an aesthetic.
///
/// ## The one unusual rule
///
/// **Hue is reserved for machine state and speaker identity. Interaction is
/// carried by luminance.**
///
/// A mixing desk is grey; the only coloured things on it are the meters. So
/// buttons here are not blue — the primary action is simply the brightest thing
/// on the screen, and every hue on screen means something is true about the
/// machine or about who is talking. This is what keeps a colour from ever
/// becoming decoration, and it is the rule most likely to be broken by
/// accident: if you reach for a hue to make something look important, use
/// luminance instead.
///
/// Its corollary: **chroma encodes category.** State colours are highly
/// saturated; speaker colours are deliberately muted. That is what stops a
/// speaker's colour from ever being mistaken for a warning.
library;

import 'package:flutter/widgets.dart';

/// Colour.
///
/// Four tokens carry contracts that are bugs when broken:
///
/// * [MinuteColors.live] means *the microphone is open, right now*. Nothing
///   else, ever. A user must be able to tell from across a table whether the
///   phone is listening, and that only works if the colour means one thing.
/// * [MinuteColors.warn] means *approaching a limit* — memory pressure, low
///   storage, a clipping input. Never "mildly interesting".
/// * [MinuteColors.alert] means *this failed, or this destroys something*.
/// * [MinuteColors.speakers] identify people. Muted on purpose, so a speaker is
///   never mistaken for a state.
@immutable
class MinuteColors {
  const MinuteColors({
    required this.void_,
    required this.panel,
    required this.ridge,
    required this.line,
    required this.text,
    required this.mute,
    required this.bright,
    required this.onBright,
    required this.live,
    required this.warn,
    required this.alert,
    required this.speakers,
  });

  /// The page. Never pure black — saturated colour vibrates against #000, and
  /// OLED smears it on scroll.
  final Color void_;

  /// One step up. Grouped content, sheets, the transport bar.
  final Color panel;

  /// Two steps up. Fields, pressed states, the thing you are editing.
  final Color ridge;

  /// A rule. Functional only — separating things that would otherwise be
  /// ambiguous, never decorating every row.
  final Color line;

  /// Primary text.
  final Color text;

  /// Secondary text, labels, inactive controls.
  final Color mute;

  /// The primary action, and only the primary action.
  ///
  /// Not a hue. Interaction is the brightest thing on the screen, which is why
  /// this app has no accent colour and cannot develop one by accident.
  final Color bright;

  /// Text and glyphs sitting on [bright].
  final Color onBright;

  /// The microphone is open. Green, following the signal-present convention of
  /// every audio interface ever built — and deliberately not the red that every
  /// other recorder uses, because red here is reserved for failure.
  final Color live;

  /// Approaching a limit.
  final Color warn;

  /// Failed, or destroys something.
  final Color alert;

  /// Speaker identity, assigned by index: eight people, then the
  /// unknown/unassigned speaker last. Muted so identity never reads as state.
  final List<Color> speakers;

  /// Born dark. Recording happens in dim rooms and reading back happens at
  /// night, so this is the designed state rather than the alternate one.
  static const MinuteColors dark = MinuteColors(
    void_: Color(0xFF0A0C0E),
    panel: Color(0xFF151A1E),
    ridge: Color(0xFF212930),
    line: Color(0xFF37424A),
    text: Color(0xFFE6EBEE),
    mute: Color(0xFF8B959C),
    bright: Color(0xFFFFFFFF),
    onBright: Color(0xFF0A0C0E),
    live: Color(0xFF00D97E),
    warn: Color(0xFFFFB224),
    alert: Color(0xFFFF6B55),
    // The luminance alternates on purpose: consecutive speakers in a
    // conversation land next to each other in the strip, and two blocks of
    // equal lightness merge into one in greyscale and for a colour-blind
    // reader. Alternating light/dark makes the boundary survive both.
    speakers: [
      Color(0xFFBFE0F4),
      Color(0xFFB4A4EE),
      Color(0xFFF0D2A8),
      Color(0xFF6FB4D8),
      Color(0xFFF0BAD2),
      Color(0xFF7F8EDC),
      Color(0xFFDCE0A0),
      Color(0xFFA884C8),
      Color(0xFF7A868F),
    ],
  );

  /// Daylight. A designed state, not an inversion.
  ///
  /// Cool grey rather than warm paper: this is an instrument in a room, not a
  /// document on a desk. The state hues darken substantially — the same green
  /// that reads as "live" on near-black fails the contrast floor on near-white,
  /// so they are re-picked rather than reused.
  static const MinuteColors light = MinuteColors(
    void_: Color(0xFFF1F4F6),
    panel: Color(0xFFFFFFFF),
    ridge: Color(0xFFE7ECEF),
    line: Color(0xFFC6D0D7),
    text: Color(0xFF0D1114),
    mute: Color(0xFF5A646B),
    // Inverted with the mode: the brightest thing in a light room is the
    // darkest ink on the page. The rule is "the primary action has the most
    // luminance contrast against its ground", not "the primary action is
    // white".
    bright: Color(0xFF0D1114),
    onBright: Color(0xFFFFFFFF),
    live: Color(0xFF00794A),
    warn: Color(0xFF8A5200),
    alert: Color(0xFFC0342A),
    // The same hues and the same light/dark alternation as the dark list, held
    // well above `text` in lightness: a speaker as dark as the ink stops being
    // a colour.
    speakers: [
      Color(0xFF4C92BC),
      Color(0xFF7D5ECD),
      Color(0xFFB4822D),
      Color(0xFF226F8E),
      Color(0xFFC86A96),
      Color(0xFF404C9F),
      Color(0xFF818534),
      Color(0xFF7C4696),
      Color(0xFF6B757C),
    ],
  );

  /// The colour for a speaker, stable across every screen.
  ///
  /// Index rather than hash: a conversation's speakers are numbered in the
  /// order they first talk, so the same person is the same colour in the strip,
  /// the transcript, and the speaker sheet. Hashing a name would repaint
  /// everyone the moment one of them was renamed.
  Color speaker(int? index) =>
      index == null ? speakers.last : speakers[index % (speakers.length - 1)];
}

/// Type.
///
/// Two families, and the division is functional rather than decorative:
///
/// * [mono] carries **everything the machine measured or stamped** — timecodes,
///   durations, byte counts, memory readings, the recording readout, and the
///   small labels and tags that say what state something is in.
/// * [sans] carries **everything a person wrote, names or operates** — titles,
///   speaker names, transcript body, controls.
///
/// Headings used to be mono too. A title is not a measurement: at display size
/// the face read as a developer tool, set a recording's name nearly a third
/// wider, and left the timecodes beside it nothing of their own. Keeping mono
/// to readings is what makes it mean *the machine measured this*.
///
/// A third family would be a ransom note. Hierarchy comes from scale and weight
/// inside [sans], not from another face.
abstract final class MinuteFonts {
  /// Readings, timecodes, numerals, and the small machine labels.
  static const String mono = 'JetBrainsMono';

  /// Titles, names, transcript body, controls.
  static const String sans = 'InstrumentSans';

  /// Both families are variable and default to `wght 400`, so weight is
  /// declared explicitly rather than left to the renderer to synthesise.
  static List<FontVariation> weight(double value) => [
    FontVariation('wght', value),
  ];
}

/// Text styles.
///
/// Sizes are logical pixels and scale with the user's font setting — never
/// disable `MediaQuery.textScaler`. Display styles cap their scaling curve at
/// 1.4x via [MinuteType.displayScaler]; body text scales without limit, so no
/// text container may have a fixed height.
abstract final class MinuteType {
  /// The screen title: the place you are, or the one thing the screen is about.
  static final TextStyle display = TextStyle(
    fontFamily: MinuteFonts.sans,
    fontSize: 28,
    height: 1.15,
    letterSpacing: -0.6,
    fontWeight: FontWeight.w600,
    fontVariations: MinuteFonts.weight(600),
  );

  /// A sheet title, a dialog title, a block heading inside a screen.
  ///
  /// The same face and weight as [display], two thirds of its size: a sheet is
  /// a thing that opened *over* a screen, and at the screen's own size every
  /// bottom sheet would shout as loudly as the place it covers.
  static final TextStyle heading = TextStyle(
    fontFamily: MinuteFonts.sans,
    fontSize: 19,
    height: 1.25,
    letterSpacing: -0.3,
    fontWeight: FontWeight.w600,
    fontVariations: MinuteFonts.weight(600),
  );

  /// The name of a thing in a list: a recording, a person, a thread, a file.
  ///
  /// The largest and heaviest text in its row, so a list is scanned by its
  /// names. Not for the label of a setting, which names a question rather than
  /// a thing.
  static final TextStyle title = TextStyle(
    fontFamily: MinuteFonts.sans,
    fontSize: 17,
    height: 1.3,
    letterSpacing: -0.2,
    fontWeight: FontWeight.w600,
    fontVariations: MinuteFonts.weight(600),
  );

  /// The one big reading on a screen — elapsed time while recording.
  static final TextStyle readout = TextStyle(
    fontFamily: MinuteFonts.mono,
    fontSize: 52,
    height: 1.0,
    letterSpacing: -3,
    fontWeight: FontWeight.w300,
    // Light rather than heavy: at this size the strokes carry on their own, and
    // a thin readout looks measured where a fat one looks like a scoreboard.
    fontVariations: MinuteFonts.weight(300),
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// Transcript body and any long-form reading.
  static final TextStyle reading = TextStyle(
    fontFamily: MinuteFonts.sans,
    fontSize: 16,
    height: 1.55,
    letterSpacing: -0.1,
    fontVariations: MinuteFonts.weight(400),
  );

  /// Gap markers and asides inside a transcript.
  static final TextStyle readingItalic = TextStyle(
    fontFamily: MinuteFonts.sans,
    fontSize: 16,
    height: 1.55,
    fontStyle: FontStyle.italic,
    fontVariations: MinuteFonts.weight(400),
  );

  /// Controls, row labels, everything operated.
  static final TextStyle body = TextStyle(
    fontFamily: MinuteFonts.sans,
    fontSize: 15,
    height: 1.35,
    letterSpacing: -0.1,
    fontVariations: MinuteFonts.weight(400),
  );

  /// The same, when it is the thing being named rather than described.
  static final TextStyle bodyStrong = TextStyle(
    fontFamily: MinuteFonts.sans,
    fontSize: 15,
    height: 1.35,
    letterSpacing: -0.1,
    fontWeight: FontWeight.w600,
    fontVariations: MinuteFonts.weight(600),
  );

  /// Secondary text: sub-labels, explanations, meta lines.
  static final TextStyle secondary = TextStyle(
    fontFamily: MinuteFonts.sans,
    fontSize: 13,
    height: 1.4,
    fontVariations: MinuteFonts.weight(400),
  );

  /// The same size, when it is a name: who is speaking, above what they said.
  ///
  /// Set as the person's name is written, never in caps — a name is not a
  /// machine label.
  static final TextStyle secondaryStrong = TextStyle(
    fontFamily: MinuteFonts.sans,
    fontSize: 13,
    height: 1.4,
    fontWeight: FontWeight.w600,
    fontVariations: MinuteFonts.weight(600),
  );

  /// A machine reading of any size: durations, byte counts, timecodes, counts.
  ///
  /// Tabular so columns stay columns and digits do not shuffle as values
  /// change. Every number the app knows is set in this or [readout].
  static final TextStyle reading_ = TextStyle(
    fontFamily: MinuteFonts.mono,
    fontSize: 13,
    height: 1.35,
    letterSpacing: -0.2,
    fontVariations: MinuteFonts.weight(400),
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// A small machine label: section names, state words, tab names, units.
  ///
  /// Mono at small size with slight tracking. Not tracked caps — that is the
  /// "premium template" eyebrow, and this app has enough of a voice without it.
  static final TextStyle label = TextStyle(
    fontFamily: MinuteFonts.mono,
    fontSize: 12,
    height: 1.2,
    letterSpacing: 0.2,
    fontWeight: FontWeight.w500,
    fontVariations: MinuteFonts.weight(500),
  );

  /// Caps the scaling curve for display type at 1.4x.
  ///
  /// Body text scales without limit; a 52pt readout at 3x does not fit on any
  /// phone, and clipping it would be worse than capping it. The layouts are
  /// designed to survive the cap — the readout wraps its hours column rather
  /// than truncating.
  static TextScaler displayScaler(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return scaler.clamp(minScaleFactor: 1, maxScaleFactor: 1.4);
  }
}

/// Spacing, on a 4pt grid.
///
/// Space *between* groups must be visibly larger than space *within* a group —
/// the eye reads spacing as structure before it reads a word. Uniform gaps mean
/// no structure.
abstract final class MinuteSpace {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;

  /// Horizontal page gutter. Tighter than the old system's 20: this is a dense
  /// instrument, and practitioners read density as candour.
  static const double gutter = 16;
}

/// Shape. Instruments are sharp; three radii, applied by component size.
abstract final class MinuteRadius {
  /// Chips, ticks, the blocks in the utterance strip.
  static const Radius tight = Radius.circular(2);

  /// Buttons, fields, rows.
  static const Radius standard = Radius.circular(6);

  /// Panels and sheets.
  static const Radius panel = Radius.circular(12);

  static const BorderRadius chip = BorderRadius.all(tight);
  static const BorderRadius control = BorderRadius.all(standard);
  static const BorderRadius surface = BorderRadius.all(panel);

  /// Sheets are radiused at the top only — they slide up from the edge, and a
  /// rounded bottom would imply they are floating rather than anchored.
  static const BorderRadius sheet = BorderRadius.vertical(top: panel);
}

/// Ergonomics. Floors, not suggestions.
abstract final class MinuteMetrics {
  /// Minimum touch target, including invisible padding.
  static const double touchTarget = 48;

  /// The transport bar and the primary control on the recording screen.
  static const double transportHeight = 56;

  /// Hairline width.
  static const double hairline = 1;

  /// Height of the utterance strip in its full form.
  static const double stripHeight = 44;

  /// Height of the utterance strip as a sparkline in a list row.
  static const double sparkHeight = 14;
}

/// Motion.
///
/// The character is set by the language: **fast and damped, nothing
/// overshoots.** Overshoot implies play, play implies imprecision, and
/// imprecision is the wrong feeling for something whose job is keeping a
/// faithful record.
///
/// *live* is the constraint that matters most here: if something on screen is
/// moving, it is because the microphone is open or a model is working. There is
/// no ambient motion anywhere in this app.
abstract final class MinuteMotion {
  /// Press states, toggles, label cross-fades.
  static const Duration micro = Duration(milliseconds: 120);

  /// A panel expanding, a block appearing in the strip.
  static const Duration local = Duration(milliseconds: 200);

  /// Push, pop, sheet presentation.
  static const Duration screen = Duration(milliseconds: 280);

  /// Exits run faster than entrances: arriving content is new information that
  /// needs parsing, departing content is already understood.
  static const Duration exit = Duration(milliseconds: 160);

  /// Per-item delay in a staggered list entrance.
  static const Duration stagger = Duration(milliseconds: 28);

  /// Total stagger budget. Beyond it, later items enter together — a long tail
  /// punishes the user for scrolling.
  static const Duration staggerCap = Duration(milliseconds: 160);

  static const Curve enterCurve = Curves.easeOutCubic;
  static const Curve exitCurve = Curves.easeInCubic;
}
