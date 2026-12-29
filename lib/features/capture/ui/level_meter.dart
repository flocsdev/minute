// DESIGN BRIEF: is the microphone actually hearing me, right now.
// LANGUAGE: instrument · live · candid → a segmented meter with calibrated
// zones, not a scrolling waveform. It reads like hardware because the question
// it answers is a hardware question.
// Framework: Flutter

/// The input meter.
///
/// ## Why a meter and not the old scrolling waveform
///
/// The audit's rule is that amplitude is the wrong thing to draw, because
/// nobody reading a conversation back cares how loud it was. That rule is about
/// **playback**. Live, the question flips: *is this thing hearing me at all* is
/// the only question that matters in the first ten seconds of a recording, and
/// it is precisely a question about level.
///
/// So amplitude survives here and nowhere else — and it is drawn as an
/// instrument reads it rather than as a decoration. Segmented, not continuous;
/// calibrated zones, not a gradient; peak held, because a meter you have to
/// stare at is a meter that has not told you anything.
///
/// The colour follows the audio-interface convention the whole palette is built
/// on: `live` for signal present, `warn` approaching the ceiling, `alert` for
/// clipping. Those are the same three tokens the rest of the app uses for the
/// same three ideas, which is what makes them learnable in one sitting.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';

/// How many segments the meter is divided into.
///
/// Twenty is enough that speech visibly modulates it and few enough that each
/// segment is a legible mark rather than a pixel.
const int _segments = 20;

/// Where the amber zone starts, as a fraction of full scale.
const double _warnFrom = 0.75;

/// Where the red zone starts.
const double _clipFrom = 0.92;

class LevelMeter extends StatefulWidget {
  const LevelMeter({required this.level, required this.live, super.key});

  /// 0..1, updated per audio buffer.
  final ValueListenable<double> level;

  /// False when paused or interrupted: the meter drops to zero and desaturates
  /// rather than disappearing, so the screen does not restructure.
  final bool live;

  @override
  State<LevelMeter> createState() => _LevelMeterState();
}

class _LevelMeterState extends State<LevelMeter>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;

  /// Smoothed toward the incoming level, so an irregular buffer rate does not
  /// show up as a stutter.
  double _current = 0;

  /// The peak, held then decayed. This is what makes a glance sufficient: a
  /// transient that came and went still leaves a mark to read.
  double _peak = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  void _tick(Duration _) {
    final target = widget.live ? widget.level.value.clamp(0.0, 1.0) : 0.0;

    // Fast attack, slow release — the standard meter ballistics, and the reason
    // is legibility rather than tradition: a meter that falls as fast as it
    // rises spends most of its time near zero and reads as broken.
    final next = target > _current
        ? _current + (target - _current) * 0.5
        : _current + (target - _current) * 0.12;

    final peak = next > _peak ? next : math.max(0.0, _peak - 0.006);

    if ((next - _current).abs() > 0.002 || (peak - _peak).abs() > 0.002) {
      setState(() {
        _current = next;
        _peak = peak;
      });
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final lit = (_current * _segments).round();
    final peakSegment = (_peak * _segments).round();

    return Semantics(
      // The number, not the picture. A meter described as "a meter" tells a
      // screen-reader user nothing they can act on.
      label: widget.live
          ? 'Input level ${(_current * 100).round()} percent'
          : 'Input level, paused',
      excludeSemantics: true,
      child: SizedBox(
        height: 20,
        child: Row(
          children: [
            for (var i = 0; i < _segments; i++) ...[
              Expanded(
                child: _Segment(
                  on: widget.live && i < lit,
                  peak: widget.live && i == peakSegment && peakSegment > lit,
                  color: _zoneColor(i / _segments, colors),
                  idle: colors.line,
                ),
              ),
              if (i != _segments - 1) const SizedBox(width: 2),
            ],
          ],
        ),
      ),
    );
  }

  static Color _zoneColor(double position, MinuteColors colors) {
    if (position >= _clipFrom) return colors.alert;
    if (position >= _warnFrom) return colors.warn;
    return colors.live;
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.on,
    required this.peak,
    required this.color,
    required this.idle,
  });

  final bool on;

  /// The held peak, drawn even when the segment below it has fallen away.
  final bool peak;

  final Color color;
  final Color idle;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      // The unlit segment is drawn rather than absent: the full scale is part
      // of the reading. A meter that shows only what is lit gives no sense of
      // how much headroom is left.
      color: on
          ? color
          : (peak ? color.withValues(alpha: 0.55) : idle),
      borderRadius: MinuteRadius.chip,
    ),
    child: const SizedBox.expand(),
  );
}
