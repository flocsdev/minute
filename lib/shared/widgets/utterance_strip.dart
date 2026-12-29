// DESIGN BRIEF: the shape of a conversation, at a glance, on every screen.
// LANGUAGE: instrument · live · candid → time-proportional, colour-coded by
// speaker, and honest about silence.
// SIGNATURE: this is it. The whole boldness budget is spent here.
// Framework: Flutter

/// The utterance strip — the one element this app is recognisable by.
///
/// ## Why this and not a waveform
///
/// Every audio app draws a waveform, so a waveform is not identity. Worse, it
/// is not even useful here: a waveform encodes **amplitude**, and nobody
/// reading a conversation back wants to know how loud it was.
///
/// What they want to know is the **structure**: who spoke, when, for how long,
/// and where the silences were. Was this a monologue or a four-way argument?
/// Did she talk for twenty minutes straight, or was it back-and-forth? Where
/// did it go quiet? That is the domain's real information, and it is what this
/// strip draws.
///
/// It is also free. The app already computes every input: the VAD emits the
/// bounds, diarization assigns the speaker. Nothing is invented to draw it.
///
/// ## The scales
///
/// One idea, three sizes, so it reads as the same object everywhere:
///
/// * [UtteranceStrip.spark] — a row in the archive. Answers "what shape was
///   this?" without opening it.
/// * [UtteranceStrip] — the header of a minute. Doubles as the scrubber, so
///   the picture of the conversation is also the way you move through it.
/// * [UtteranceStrip.live] — growing in real time while recording, newest block
///   pulsing. This is the only looping motion in the app.
///
/// ## The rules it must not break
///
/// * **Time is the x-axis, always.** Blocks are proportional to duration, gaps
///   are proportional to silence. A strip that evened out the blocks would be a
///   decoration of the data rather than a picture of it, which is the exact
///   failure the audit's "translate the property, not the object" guard exists
///   to catch.
/// * **Colour is identity, never state.** Speaker colours are muted; the
///   saturated hues belong to `live`/`warn`/`alert` and must never appear here
///   except on the block that is being recorded right now.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../app/theme/theme.dart';
import '../../app/theme/tokens.dart';

/// One block of speech: when it started, how long it ran, and who was talking.
@immutable
class Utterance {
  const Utterance({
    required this.start,
    required this.duration,
    this.speaker,
  });

  final Duration start;
  final Duration duration;

  /// Speaker index in first-spoke order, or null when diarization has not run
  /// or could not decide. Null is drawn in the neutral colour rather than
  /// hidden — an unattributed turn still happened.
  final int? speaker;

  Duration get end => start + duration;

  @override
  bool operator ==(Object other) =>
      other is Utterance &&
      other.start == start &&
      other.duration == duration &&
      other.speaker == speaker;

  @override
  int get hashCode => Object.hash(start, duration, speaker);
}

/// What the strip of a stored recording is laid out against: its [length], or
/// the end of what was said in it when that is later.
///
/// EDGE: a recording has no length of its own until it is stopped, so it is as
/// long as what was said in it so far. One second floors that into a drawable,
/// honest empty track.
Duration stripTotal(Duration length, List<Utterance> utterances) => [
  const Duration(seconds: 1),
  length,
  if (utterances.isNotEmpty) utterances.last.end,
].reduce((a, b) => a > b ? a : b);

/// How much of the boldness budget this instance spends.
enum StripScale {
  /// A list row. Reads as texture at this size, which is the point — you are
  /// meant to recognise the shape, not audit it.
  spark,

  /// A minute's header, and its scrubber.
  full,
}

class UtteranceStrip extends StatelessWidget {
  const UtteranceStrip({
    required this.utterances,
    required this.total,
    this.scale = StripScale.full,
    this.position,
    this.onSeek,
    this.recording = false,
    super.key,
  });

  /// A sparkline for a list row: no seeking, no position, just the shape.
  const UtteranceStrip.spark({
    required this.utterances,
    required this.total,
    super.key,
  }) : scale = StripScale.spark,
       position = null,
       onSeek = null,
       recording = false;

  /// The live form: the last block is the one being spoken now.
  const UtteranceStrip.live({
    required this.utterances,
    required this.total,
    super.key,
  }) : scale = StripScale.full,
       position = null,
       onSeek = null,
       recording = true;

  final List<Utterance> utterances;

  /// The conversation's full length. Blocks are laid out against this, so a
  /// 40-minute meeting and a 40-second note are drawn at the same width and
  /// read at different densities — which is itself information.
  final Duration total;

  final StripScale scale;

  /// Playback position, drawn as a playhead. Null when nothing is playing.
  final Duration? position;

  /// Seeking by tap and drag. Null makes the strip a picture rather than a
  /// control, which is what a list row wants.
  final ValueChanged<Duration>? onSeek;

  final bool recording;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final height = scale == StripScale.spark
        ? MinuteMetrics.sparkHeight
        : MinuteMetrics.stripHeight;

    // Reduced motion stops the live pulse. The block is still drawn in `live`
    // and the strip still grows as speech arrives — the information survives,
    // only the animation goes.
    final animate =
        recording && !MediaQuery.disableAnimationsOf(context);

    final painter = CustomPaint(
      painter: _StripPainter(
        utterances: utterances,
        total: total,
        colors: colors,
        scale: scale,
        position: position,
        recording: recording,
      ),
      size: Size.infinite,
    );

    final strip = SizedBox(
      height: height,
      width: double.infinity,
      child: animate ? _Pulse(child: painter) : painter,
    );

    if (onSeek == null) {
      return Semantics(
        label: _describe(),
        excludeSemantics: true,
        child: strip,
      );
    }

    // The gesture is an accelerator over a visible control, never the only
    // path: the transcript is fully navigable by scrolling, and the transport
    // bar has explicit skip controls. This is the fast way, not the
    // only way.
    return Semantics(
      label: _describe(),
      // A screen-reader user gets a slider rather than a picture, because the
      // seek is the useful part and the shape is not describable in speech.
      slider: true,
      value: _positionLabel(position ?? Duration.zero),
      // What a swipe up or down will say next. Required alongside the
      // actions; without them the semantics tree asserts on every read.
      increasedValue: _positionLabel(_nudged(const Duration(seconds: 15))),
      decreasedValue: _positionLabel(_nudged(const Duration(seconds: -15))),
      onIncrease: () => _nudge(const Duration(seconds: 15)),
      onDecrease: () => _nudge(const Duration(seconds: -15)),
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          void seek(Offset local) {
            final fraction = (local.dx / constraints.maxWidth).clamp(0.0, 1.0);
            onSeek!(total * fraction);
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => seek(d.localPosition),
            onHorizontalDragUpdate: (d) => seek(d.localPosition),
            child: Padding(
              // The strip is 44 tall but the target is the full 48: the extra
              // padding is invisible and sits outside the painted area.
              padding: const EdgeInsets.symmetric(vertical: MinuteSpace.xs),
              child: strip,
            ),
          );
        },
      ),
    );
  }

  void _nudge(Duration by) => onSeek!(_nudged(by));

  /// The position [by] from here, held inside the recording.
  Duration _nudged(Duration by) {
    final next = (position ?? Duration.zero) + by;
    return next < Duration.zero
        ? Duration.zero
        : (next > total ? total : next);
  }

  String _positionLabel(Duration p) =>
      '${p.inMinutes} minutes ${p.inSeconds % 60} seconds';

  /// What the shape says, in words, for anyone who cannot see it.
  String _describe() {
    if (utterances.isEmpty) return 'No speech detected';
    final speakers = utterances.map((u) => u.speaker).toSet().length;
    final speech = utterances.fold(
      Duration.zero,
      (sum, u) => sum + u.duration,
    );
    final silence = total - speech;
    return '${utterances.length} turns from $speakers speakers, '
        '${speech.inMinutes} minutes of speech, '
        '${silence.inMinutes} minutes of silence';
  }
}

/// The live block breathing.
///
/// Opacity only, and only while the microphone is open. This is the app's one
/// piece of looping motion, and it is load-bearing: it is the difference
/// between "recording" and "frozen while pretending to record", which is the
/// single worst thing this product could get wrong.
class _Pulse extends StatefulWidget {
  const _Pulse({required this.child});

  final Widget child;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    // Never to zero. A strip that blinks out entirely reads as a fault.
    opacity: Tween<double>(begin: 0.72, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    ),
    child: widget.child,
  );
}

class _StripPainter extends CustomPainter {
  _StripPainter({
    required this.utterances,
    required this.total,
    required this.colors,
    required this.scale,
    required this.position,
    required this.recording,
  });

  final List<Utterance> utterances;
  final Duration total;
  final MinuteColors colors;
  final StripScale scale;
  final Duration? position;
  final bool recording;

  @override
  void paint(Canvas canvas, Size size) {
    final micros = total.inMicroseconds;
    if (micros <= 0) return;

    // The silence bed. Drawn first and full-width so the gaps between blocks
    // are a positive mark rather than an absence — silence in a conversation is
    // information, and a strip that drew nothing there would read as missing
    // data instead of a pause.
    final bed = Paint()..color = colors.line;
    final radius = scale == StripScale.spark
        ? MinuteRadius.tight
        : const Radius.circular(3);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, radius),
      bed,
    );

    for (var i = 0; i < utterances.length; i++) {
      final u = utterances[i];
      final x = size.width * (u.start.inMicroseconds / micros);
      final w = size.width * (u.duration.inMicroseconds / micros);

      // EDGE: a 400ms interjection in a two-hour meeting is a sub-pixel block.
      // Floored to a visible width rather than dropped — "somebody said one
      // word here" is exactly the thing a reader is scanning for.
      final width = math.max(w, scale == StripScale.spark ? 1.0 : 2.0);
      final isLive = recording && i == utterances.length - 1;

      final paint = Paint()
        ..color = isLive ? colors.live : colors.speaker(u.speaker);

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 0, math.min(width, size.width - x), size.height),
          radius,
        ),
        paint,
      );
    }

    final at = position;
    if (at != null && scale == StripScale.full) {
      final x = size.width * (at.inMicroseconds / micros).clamp(0.0, 1.0);
      // The playhead is `bright` — it is where you are, and position is the
      // interactive fact on this screen. Hue would have made it a state.
      canvas.drawRect(
        Rect.fromLTWH(x - 1, -2, 2, size.height + 4),
        Paint()..color = colors.bright,
      );
    }
  }

  @override
  bool shouldRepaint(_StripPainter old) =>
      // The blocks and not how many: one can change speaker in place.
      !listEquals(old.utterances, utterances) ||
      old.total != total ||
      old.position != position ||
      old.recording != recording ||
      old.colors != colors;
}
