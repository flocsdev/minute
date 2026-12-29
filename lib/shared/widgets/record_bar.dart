// DESIGN BRIEF: someone in a room, about to start, mildly self-conscious about
// recording other humans — they need one tap and total certainty it worked.
// LANGUAGE: instrument · live · candid → a transport bar, not a FAB. It reports
// the machine's state in words and readings, never by colour alone.
// Framework: Flutter
// Screen: pinned above the tab bar

/// The transport bar.
///
/// Pinned over the recordings, which is where the app opens: the answer to "I
/// need to record this *now*" is the first thing on the first screen. Ask is for
/// asking, and has the bar only while there is a recording to report
/// ([RecordBar.compact]): an open microphone is visible wherever you are.
///
/// ## Why a bar and not a floating button
///
/// A 56dp bar is an easier one-handed target than a 56dp circle, and unlike a
/// circle it can carry a reading. That matters here more than usual: this
/// control has to say *what the machine is doing* — downloading, loading a
/// model, recording, and for how long — and a FAB has room for an icon and
/// nothing else. *candid* costs width.
///
/// ## The colour contract
///
/// Idle it is `bright`, because it is the primary action, and so is a paused
/// recording, which waits to be gone on with. Live it is `live`, because the
/// microphone is open. Busy stays quiet, since a bar that shouts while it is
/// *unavailable* trains people to ignore it.
library;

import 'package:flutter/widgets.dart';

import '../../app/theme/theme.dart';
import '../../app/theme/tokens.dart';
import '../motion.dart';

/// What the bar is currently offering to do.
enum RecordBarMode {
  /// Nothing is being recorded. The one primary action on the screen.
  idle,

  /// There is a recording, and the microphone is closed until it goes on.
  paused,

  /// Waiting on a download or a model load. Disabled, and says why.
  busy,

  /// The microphone is open. `live`, and never anything else.
  live,
}

class RecordBar extends StatelessWidget {
  const RecordBar({
    required this.mode,
    required this.label,
    required this.onTap,
    this.semanticLabel,
    this.compact = false,
    super.key,
  }) : assert(
         !compact || mode != RecordBarMode.idle,
         'Where recording is not the primary action, nothing offers it.',
       );

  final RecordBarMode mode;

  /// `Record`, `REC  04:12`, `Downloading 112 MB of 226 MB`.
  final String label;

  final VoidCallback? onTap;
  final String? semanticLabel;

  /// On a screen whose primary action is not to record, where the bar is there
  /// to report a recording and never to offer one. A paused one is lower, and on
  /// the `panel` step instead of `bright`. A microphone that is open, or a bar
  /// that is busy, looks the same everywhere.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final enabled = mode != RecordBarMode.busy && onTap != null;
    final quiet = compact && mode == RecordBarMode.paused;

    final (background, foreground) = switch (mode) {
      RecordBarMode.live => (colors.live, colors.onBright),
      RecordBarMode.paused when quiet => (colors.panel, colors.text),
      RecordBarMode.idle ||
      RecordBarMode.paused => (colors.bright, colors.onBright),
      // Busy sits at the `ridge` step: present, clearly not pressable.
      RecordBarMode.busy => (colors.ridge, colors.mute),
    };

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        MinuteSpace.sm,
        MinuteSpace.gutter,
        MinuteSpace.sm,
      ),
      child: Pressable(
        enabled: enabled,
        onTap: onTap,
        semanticLabel: semanticLabel ?? label,
        child: AnimatedContainer(
          // The bar morphs between states rather than swapping — it is the same
          // object changing state, and the motion says so.
          duration: enterDuration(context, MinuteMotion.local),
          curve: MinuteMotion.enterCurve,
          constraints: BoxConstraints(
            minHeight: quiet
                ? MinuteMetrics.touchTarget
                : MinuteMetrics.transportHeight,
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(
            horizontal: MinuteSpace.lg,
            vertical: MinuteSpace.md,
          ),
          decoration: BoxDecoration(
            color: background,
            borderRadius: MinuteRadius.control,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              // The same dot while recording: this bar opens the recording
              // screen and does not stop, so it must not carry a stop square.
              // State is never communicated by colour alone: the mark is
              // accompanied by the word and the elapsed reading.
              if (mode != RecordBarMode.busy) ...[
                _RecordMark(color: foreground),
                const SizedBox(width: MinuteSpace.md),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  // With the microphone closed it is a button and is set like
                  // one. Otherwise it is a reading, in the face whose digits do
                  // not shuffle as they tick.
                  style: switch (mode) {
                    RecordBarMode.idle ||
                    RecordBarMode.paused => MinuteType.bodyStrong,
                    RecordBarMode.live ||
                    RecordBarMode.busy => MinuteType.reading_,
                  }.copyWith(color: foreground),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The universal record glyph, drawn rather than iconised so it sits on the
/// same optical baseline as the label beside it.
class _RecordMark extends StatelessWidget {
  const _RecordMark({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 10,
    height: 10,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}
