// DESIGN BRIEF: someone in a room while a conversation they can't repeat is
// happening — they need total confidence it is capturing, and a sense of what
// it is hearing.
// LANGUAGE: instrument · live · candid → a transport readout. The elapsed time
// is the largest thing on screen, the meter reads like hardware, and every
// non-ideal state is named in words rather than implied by a colour.
// SIGNATURE: the utterance strip, growing in real time, newest block breathing.
// Framework: Flutter
// Screen: Recording

/// **Job:** total confidence that this is capturing, and a sense of what it's
/// hearing.
/// **Hero:** the elapsed readout and the strip beneath it.
///
/// Full-screen, no tab bar. Every state is rendered — starting, no speech yet,
/// deferred, paused, interrupted, level too low, clipping — because the
/// non-ideal states *are* the design here. A recorder that looks broken while
/// it is working is a recorder people stop trusting, and that is the only
/// failure this product cannot come back from.
///
/// ## What changed from the old screen
///
/// The hero used to be a scrolling amplitude waveform. That was the audit's
/// "translate the property, not the object" failure in miniature: a waveform is
/// what audio software *looks like*, not what this user needs. It has been
/// split into the two things it was pretending to be at once —
///
/// * a [LevelMeter], because *is the microphone hearing me* is a real question
///   and it is genuinely a question about amplitude, and
/// * the [UtteranceStrip], because *what has it captured so far* is the other
///   question, and amplitude never answered it.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/readings.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../../shared/widgets/utterance_strip.dart';
import '../../library/recording.dart';
import '../../library/speaker_order.dart';
import '../../library/ui/minute_detail_screen.dart';
import '../audio/input_level_monitor.dart';
import '../capture_controller.dart';
import '../capture_session.dart';
import 'level_meter.dart';

class RecordingScreen extends ConsumerStatefulWidget {
  const RecordingScreen({super.key});

  @override
  ConsumerState<RecordingScreen> createState() => _RecordingScreenState();
}

class _RecordingScreenState extends ConsumerState<RecordingScreen> {
  /// The recording as this screen last had it, so that what is seen leaving is
  /// the recording that was saved, and not a clock back at 00:00.
  CaptureState _capture = const CaptureState();

  /// True from *Stop and save* until there is somewhere to go.
  bool _saving = false;

  /// Saves, and puts the recording in this screen's place. Going back from it
  /// leads to where the person was before they pressed Record.
  Future<void> _stopAndSave() async {
    if (_saving) return;
    _saving = true;
    final route = ModalRoute.of(context);
    // Felt at the tap. The microphone does not stay open for it.
    unawaited(MinuteHaptics.recordingSaved());
    final recording = await ref.read(captureControllerProvider.notifier).stop();
    _saving = false;
    // Somebody who left while it was being saved has gone somewhere already.
    if (!mounted || route == null || !route.isActive) return;
    if (recording == null) {
      _close(route);
      return;
    }
    unawaited(
      Navigator.of(context).pushReplacement<void, void>(
        MaterialPageRoute<void>(
          builder: (_) => MinuteDetailScreen(recording: recording),
        ),
      ),
    );
  }

  /// Closes this screen and nothing else: a recording can end on its own while
  /// *Discard* is being asked about, and the question goes with it.
  void _close(ModalRoute<Object?> route) {
    if (!route.isActive || route.isFirst) return;
    Navigator.of(context)
      ..popUntil((above) => above == route)
      ..pop();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(captureControllerProvider);
    final controller = ref.read(captureControllerProvider.notifier);
    final colors = MinuteTheme.colorsOf(context);

    if (state case RecordCapturing(
      :final capture,
    ) when capture.status != CaptureStatus.done) {
      _capture = capture;
    }
    final capture = _capture;

    // The screen closes itself when the recording is over, rather than the
    // controller reaching into navigation. After *Stop and save* it is about to
    // be replaced instead.
    final route = ModalRoute.of(context);
    ref.listen<RecordUiState>(captureControllerProvider, (previous, next) {
      final finished = next is! RecordCapturing || !next.capture.isActive;
      if (finished && !_saving && route != null) _close(route);
    });

    return Scaffold(
      backgroundColor: colors.void_,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Readout(capture: capture, level: controller.level),
            if (capture.interruptionReason != null)
              _Notice(text: capture.interruptionReason!, tone: NoticeTone.warn),
            // Below the interruption, and never at the same time as one: a
            // microphone that was taken away is the bigger fact, and stacking
            // two notices turns both into wallpaper. A level problem is
            // otherwise invisible — the recogniser reports no error for audio
            // that is simply too quiet to read.
            if (capture.interruptionReason == null)
              ?_levelNotice(capture.inputLevel),
            Expanded(child: _LiveTranscript(capture: capture)),
            _Controls(capture: capture, onStop: _stopAndSave),
          ],
        ),
      ),
    );
  }
}

/// The input-level advisory, or nothing when there is nothing to say.
Widget? _levelNotice(InputLevel level) {
  final advice = InputLevelMonitor.adviceFor(level);
  if (advice == null) return null;
  return _Notice(
    text: advice,
    tone: level == InputLevel.clipping ? NoticeTone.alert : NoticeTone.warn,
  );
}

/// Status, elapsed time, meter, and the strip — the instrument panel.
class _Readout extends ConsumerWidget {
  const _Readout({required this.capture, required this.level});

  final CaptureState capture;
  final ValueListenable<double> level;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final recording = capture.status == CaptureStatus.recording;

    // STARTING: the elapsed reads 00:00 and the label says STARTING. Never a
    // spinner — the user needs to see the UI is already the recording UI.
    // One word, whatever the mode: that a deferred recording is transcribed
    // after it ends is said where the transcript would be.
    final (label, tone) = switch (capture.status) {
      CaptureStatus.starting => ('STARTING', colors.mute),
      CaptureStatus.recording => ('RECORDING', colors.live),
      CaptureStatus.paused || CaptureStatus.interrupted => (
        'PAUSED',
        colors.warn,
      ),
      CaptureStatus.finishing => ('SAVING', colors.mute),
      CaptureStatus.discarding => ('DISCARDING', colors.mute),
      _ => ('STOPPED', colors.mute),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          // The icons bring their own space, so the drawing is at the gutter
          // and the target runs past it.
          padding: const EdgeInsets.fromLTRB(
            MinuteSpace.xs,
            MinuteSpace.xs,
            MinuteSpace.xs,
            MinuteSpace.sm,
          ),
          child: Row(
            children: [
              // Where every other page has its way back, and the width of the
              // screen from the one that throws the recording away.
              _TopAction(
                icon: Icons.keyboard_arrow_down,
                tooltip: _hideLabel(capture.status),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              // State is never communicated by colour alone: the word is
              // always there, and here it is the whole mark.
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Tag(label, tone: tone),
                ),
              ),
              _TopAction(
                icon: Icons.delete_outline,
                tooltip: 'Discard recording',
                // Not before there is one, and not while it is being saved.
                onPressed: capture.isActive &&
                        capture.status != CaptureStatus.starting
                    ? () => unawaited(_discard(context, ref, capture.elapsed))
                    : null,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            MinuteSpace.gutter,
            0,
            MinuteSpace.gutter,
            MinuteSpace.lg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                liveRegion: recording,
                label: 'Elapsed ${formatClock(capture.elapsed)}',
                excludeSemantics: true,
                // The one big reading on the screen. Capped at 1.4x rather than
                // scaling without limit: 52pt at 3x fits on no phone, and the
                // layout is designed to survive the cap.
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.4,
                  child: Text(
                    formatClock(capture.elapsed),
                    style: MinuteType.readout.copyWith(color: colors.text),
                  ),
                ),
              ),
              const SizedBox(height: MinuteSpace.lg),
              LevelMeter(level: level, live: recording),
              if (inputLine(capture) case final line when line.isNotEmpty) ...[
                const SizedBox(height: MinuteSpace.sm),
                Readings(
                  line,
                  style: MinuteType.reading_.copyWith(color: colors.mute),
                ),
              ],
              const SizedBox(height: MinuteSpace.lg),
              _LiveStrip(capture: capture),
            ],
          ),
        ),
      ],
    );
  }

  /// Asks, and throws the recording away. It goes on recording while it asks:
  /// a pause nobody pressed would be a hole in a conversation they then keep.
  static Future<void> _discard(
    BuildContext context,
    WidgetRef ref,
    Duration elapsed,
  ) async {
    final controller = ref.read(captureControllerProvider.notifier);
    if (await _confirmDiscard(context, elapsed) != true) return;
    await controller.discard();
  }

  static Future<bool?> _confirmDiscard(BuildContext context, Duration elapsed) =>
      showDialog<bool>(
        context: context,
        builder: (context) {
          final colors = MinuteTheme.colorsOf(context);
          return AlertDialog(
            backgroundColor: colors.panel,
            title: Text(
              discardQuestion(elapsed),
              style: MinuteType.body.copyWith(color: colors.text),
            ),
            content: Text(
              'Nothing from it is kept.',
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(
                  'Keep recording',
                  style: TextStyle(color: colors.mute),
                ),
              ),
              TextButton(
                onPressed: () {
                  MinuteHaptics.destructiveConfirmed();
                  Navigator.of(context).pop(true);
                },
                child: Text('Discard', style: TextStyle(color: colors.alert)),
              ),
            ],
          );
        },
      );
}

/// What hiding the screen does to the recording, which is nothing.
String _hideLabel(CaptureStatus status) => switch (status) {
  CaptureStatus.starting ||
  CaptureStatus.recording => 'Hide — recording continues',
  CaptureStatus.paused ||
  CaptureStatus.interrupted => 'Hide — recording stays paused',
  // It is over, and on its way to the archive or out of it.
  _ => 'Hide',
};

/// Names what goes, and how much of it. Under a minute the archive's own words
/// for a length, `< 1 min`, do not make a sentence, so the seconds are said.
@visibleForTesting
String discardQuestion(Duration elapsed) {
  final length = elapsed < const Duration(minutes: 1)
      ? '${math.max(1, elapsed.inSeconds)} second'
      : formatDuration(elapsed);
  return 'Discard this $length recording?';
}

/// One of the two quiet controls at the top. Neither ends a recording by
/// itself, and both stay out of the row that does.
class _TopAction extends StatelessWidget {
  const _TopAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return IconButton(
      onPressed: onPressed,
      iconSize: 22,
      color: colors.mute,
      disabledColor: colors.line,
      tooltip: tooltip,
      constraints: const BoxConstraints(
        minWidth: MinuteMetrics.touchTarget,
        minHeight: MinuteMetrics.touchTarget,
      ),
      icon: Icon(icon),
    );
  }
}

/// `PHONE MIC  48 kHz → 16 kHz`: where the audio comes from, and whether it
/// arrived at the rate the recogniser needs.
///
/// The rate is only said when the resampler is doing something, which is the
/// case worth knowing about — a headset route or a phone that ignores the
/// requested rate. Empty when there is nothing to say yet.
@visibleForTesting
List<String> inputLine(CaptureState capture) {
  final route = capture.inputRoute;
  return [
    ?route?.label,
    ?route?.name,
    if (capture.resamplerEngaged)
      '${_khz(capture.effectiveSampleRate)} kHz → 16 kHz',
  ];
}

String _khz(int hz) =>
    hz % 1000 == 0 ? '${hz ~/ 1000}' : (hz / 1000).toStringAsFixed(1);

/// The conversation taking shape, live.
///
/// This is the payoff for having a signature element rather than a decoration:
/// the same object the archive row and the detail header use, drawn from the
/// same data, and here it is genuinely reassuring — it is visible proof that
/// turns are being captured, which a level meter can never be. A meter moves
/// when a lorry goes past.
class _LiveStrip extends ConsumerWidget {
  const _LiveStrip({required this.capture});

  final CaptureState capture;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final recordingId = capture.recordingId;
    final elapsed = capture.elapsed;

    // DEFERRED: nothing is decoded until the recording stops, so there are no
    // turns to draw and there never will be during capture. An empty track
    // would read as "heard nothing".
    if (recordingId == null || capture.isDeferred) {
      return const SizedBox.shrink();
    }

    final segments = ref.watch(segmentsProvider(recordingId)).value ?? const [];
    final order = speakerOrder(segments.map((s) => s.speakerId));
    final utterances = [
      for (final s in segments)
        if (!s.isGap)
          Utterance(
            start: s.start,
            duration: s.length,
            speaker: order[s.speakerId],
          ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UtteranceStrip.live(
          utterances: utterances,
          // Floored so the strip is drawable in the first second, before the
          // clock has ticked past zero.
          total: elapsed.inMilliseconds > 500
              ? elapsed
              : const Duration(milliseconds: 500),
        ),
        const SizedBox(height: MinuteSpace.sm),
        Text(
          utterances.isEmpty
              ? 'No turns captured yet'
              : formatCount(utterances.length, 'turn captured', 'turns captured'),
          style: MinuteType.reading_.copyWith(color: colors.mute),
        ),
      ],
    );
  }
}

enum NoticeTone { warn, alert }

/// A stated fact about the machine, on a panel.
///
/// Never filled with `live` — that colour means the microphone is open, and a
/// warning that borrowed it would break the glance test the whole contract
/// exists for. The accent bar carries the tone; the words carry the meaning.
class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.tone});

  final String text;
  final NoticeTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        0,
        MinuteSpace.gutter,
        MinuteSpace.md,
      ),
      child: Panel(
        accent: tone == NoticeTone.alert ? colors.alert : colors.warn,
        padding: const EdgeInsets.all(MinuteSpace.md),
        child: Text(
          text,
          style: MinuteType.secondary.copyWith(color: colors.text),
        ),
      ),
    );
  }
}

/// Segments as they land.
///
/// Deliberately not animated: they arrive every few seconds during a recording,
/// and a 300 ms flourish on something that happens two hundred times per
/// meeting is theft.
class _LiveTranscript extends ConsumerWidget {
  const _LiveTranscript({required this.capture});

  final CaptureState capture;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final recordingId = capture.recordingId;

    if (recordingId == null) return const SizedBox.shrink();

    final segments = ref.watch(segmentsProvider(recordingId));
    final rows = segments.value ?? const <TranscriptSegment>[];

    // NOTHING TO READ YET: the meter may be moving above an empty pane, so the
    // screen says when words come rather than looking broken. A deferred
    // recording has no rows until it has ended.
    if (rows.isEmpty) {
      final note = transcriptNote(capture);
      return note == null ? const SizedBox.shrink() : _Placeholder(text: note);
    }

    // The newest line has the longest time, so the column is as wide as that
    // one and every line starts at the same place.
    final widestTime = formatTimecodeShort(rows.last.start);

    return ShaderMask(
      // The transcript scrolls under the readout above it. A hard edge there
      // reads as a clipping bug; a short fade reads as depth, and costs no
      // layout.
      shaderCallback: (rect) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [colors.void_, colors.void_.withValues(alpha: 0)],
        stops: const [0, 0.06],
      ).createShader(rect),
      blendMode: BlendMode.dstOut,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(
          horizontal: MinuteSpace.gutter,
          vertical: MinuteSpace.md,
        ),
        reverse: true,
        itemCount: rows.length,
        itemBuilder: (context, index) {
          // Newest at the bottom, which is where the eye already is.
          final segment = rows[rows.length - 1 - index];
          return _TranscriptLine(segment: segment, widestTime: widestTime);
        },
      ),
    );
  }
}

/// When the transcript comes, for as long as there is none to read. The state
/// is the tag's to say and is not said again here.
///
/// Null once nothing more will arrive on this screen.
@visibleForTesting
String? transcriptNote(CaptureState capture) => switch (capture.status) {
  CaptureStatus.starting ||
  CaptureStatus.recording ||
  CaptureStatus.paused ||
  CaptureStatus.interrupted ||
  CaptureStatus.finishing when capture.isDeferred =>
    // With the reason, or it reads as a fault, or as a setting nobody
    // remembers changing.
    capture.deferredForMemory
        ? "The transcript is written after you stop. There wasn't enough free "
              'memory for the speech model.'
        : 'The transcript is written after you stop. You chose this in '
              'Settings.',
  CaptureStatus.starting ||
  CaptureStatus.recording => 'The transcript appears here as people speak.',
  CaptureStatus.paused ||
  CaptureStatus.interrupted => 'The transcript appears here after you resume.',
  _ => null,
};

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: MinuteSpace.gutter,
        vertical: MinuteSpace.md,
      ),
      child: Text(
        text,
        style: MinuteType.secondary.copyWith(color: colors.mute),
      ),
    );
  }
}

class _TranscriptLine extends StatelessWidget {
  const _TranscriptLine({required this.segment, required this.widestTime});

  final TranscriptSegment segment;

  /// The longest time in the list, which every line leaves room for.
  final String widestTime;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final timeStyle = MinuteType.reading_.copyWith(color: colors.mute);

    // An explicit gap, never a silent splice. A transcript that quietly joins
    // two sides of a two-minute hole is worse than no transcript, because it
    // reads as continuous.
    if (segment.isGap) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: MinuteSpace.md),
        child: Row(
          children: [
            const Expanded(child: Rule()),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MinuteSpace.md,
              ),
              child: Text(
                formatInterruption(segment.length),
                style: MinuteType.label.copyWith(color: colors.warn),
              ),
            ),
            const Expanded(child: Rule()),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Stack(
            children: [
              // Sized by a time and not by a number of pixels, so it holds at
              // any text size.
              Visibility.maintain(
                visible: false,
                child: Text(widestTime, style: timeStyle),
              ),
              Text(formatTimecodeShort(segment.start), style: timeStyle),
            ],
          ),
          const SizedBox(width: MinuteSpace.md),
          Expanded(
            child: Text(
              segment.displayText,
              style: MinuteType.reading.copyWith(color: colors.text),
            ),
          ),
        ],
      ),
    );
  }
}

class _Controls extends ConsumerWidget {
  const _Controls({required this.capture, required this.onStop});

  final CaptureState capture;
  final Future<void> Function() onStop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(captureControllerProvider.notifier);
    final colors = MinuteTheme.colorsOf(context);

    final paused =
        capture.status == CaptureStatus.paused ||
        capture.status == CaptureStatus.interrupted;
    final busy =
        capture.status == CaptureStatus.finishing ||
        capture.status == CaptureStatus.discarding ||
        capture.status == CaptureStatus.starting;

    return Container(
      decoration: BoxDecoration(
        color: colors.panel,
        border: Border(top: BorderSide(color: colors.line)),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(
          MinuteSpace.gutter,
          MinuteSpace.md,
          MinuteSpace.gutter,
          MinuteSpace.sm,
        ),
        child: Row(
          children: [
            Expanded(
              child: _SecondaryAction(
                label: paused ? 'Resume' : 'Pause',
                icon: paused ? Icons.play_arrow : Icons.pause,
                enabled: !busy,
                onTap: () async {
                  await MinuteHaptics.pausedOrResumed();
                  if (paused) {
                    await controller.resume();
                  } else {
                    await controller.pause();
                  }
                },
              ),
            ),
            const SizedBox(width: MinuteSpace.md),
            Expanded(
              // The one primary action on this screen. Pause is outlined so
              // there is never a question which of the two ends the recording.
              child: ActionButton(
                label: 'Stop and save',
                icon: Icons.stop,
                onTap: busy ? null : onStop,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// An outlined action. Local to this screen because it is the only place two
/// controls of equal size sit side by side and one of them must visibly not be
/// the primary.
class _SecondaryAction extends StatelessWidget {
  const _SecondaryAction({
    required this.label,
    required this.icon,
    required this.onTap,
    required this.enabled,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final foreground = enabled ? colors.text : colors.mute;

    return Pressable(
      enabled: enabled,
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        constraints: const BoxConstraints(
          minHeight: MinuteMetrics.touchTarget,
        ),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(
          horizontal: MinuteSpace.md,
          vertical: MinuteSpace.md,
        ),
        decoration: BoxDecoration(
          border: Border.all(color: colors.line),
          borderRadius: MinuteRadius.control,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: foreground),
            const SizedBox(width: MinuteSpace.sm),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MinuteType.bodyStrong.copyWith(color: foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
