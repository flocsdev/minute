// DESIGN BRIEF: someone checking a recording by ear — did the microphone
// hear the far end of the table, is that word really what was said.
// LANGUAGE: instrument · live · candid → a tape transport: three controls and
// a mono reading of where you are, in the same place whatever is being read.

// Framework: Flutter
// Screen: Minute detail → transport

/// **Job:** play, pause, and step back to hear something again.
///
/// A bar pinned to the bottom of the screen, one tint step up from the page.
/// The strip in the header is the scrubber and the transcript's words are the
/// fast way in; this is the plain controls every player has, so neither
/// gesture is the only path (`UtteranceStrip`'s note on accelerators).
///
/// No hue anywhere: the icons are `text`, the reading is `mute`. The playhead
/// on the strip is `bright` — position is the interactive fact on this
/// screen, and nothing about playing back is a machine state worth a colour.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../playback_controller.dart';

/// How far the step buttons move. Ten, because that is what the icons say.
const Duration transportStep = Duration(seconds: 10);

class Transport extends ConsumerWidget {
  const Transport({required this.recordingId, required this.length, super.key});

  final int recordingId;

  /// The recording's length, shown before the file is open.
  final Duration length;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final state = ref.watch(playbackControllerProvider(recordingId));
    final controller = ref.read(
      playbackControllerProvider(recordingId).notifier,
    );

    final playing = state is PlaybackReady && state.playing;
    final ready = state is PlaybackReady;

    final reading = switch (state) {
      PlaybackPreparing() => 'PREPARING AUDIO',
      PlaybackReady(:final position, :final duration) =>
        '${formatTimecodeShort(position)} / ${formatTimecodeShort(duration)}',
      _ => '${formatTimecodeShort(Duration.zero)} / ${formatTimecodeShort(length)}',
    };

    Widget button({
      required IconData icon,
      required String tooltip,
      required VoidCallback? onPressed,
    }) => IconButton(
      onPressed: onPressed,
      iconSize: 24,
      color: colors.text,
      disabledColor: colors.line,
      constraints: const BoxConstraints(
        minWidth: MinuteMetrics.touchTarget,
        minHeight: MinuteMetrics.touchTarget,
      ),
      tooltip: tooltip,
      icon: Icon(icon),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.panel,
        border: Border(top: BorderSide(color: colors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            // The buttons' own 12 brings their icons to the gutter.
            MinuteSpace.xs,
            MinuteSpace.xs,
            MinuteSpace.gutter,
            MinuteSpace.xs,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  button(
                    icon: playing ? Icons.pause : Icons.play_arrow,
                    tooltip: playing ? 'Pause' : 'Play',
                    onPressed: state is PlaybackPreparing
                        ? null
                        : () => unawaited(controller.toggle()),
                  ),
                  button(
                    icon: Icons.replay_10,
                    tooltip: 'Back 10 seconds',
                    onPressed: ready
                        ? () => unawaited(controller.skip(-transportStep))
                        : null,
                  ),
                  button(
                    icon: Icons.forward_10,
                    tooltip: 'Forward 10 seconds',
                    onPressed: ready
                        ? () => unawaited(controller.skip(transportStep))
                        : null,
                  ),
                  const SizedBox(width: MinuteSpace.sm),
                  Expanded(
                    child: Text(
                      reading,
                      textAlign: TextAlign.end,
                      style: MinuteType.reading_.copyWith(color: colors.mute),
                    ),
                  ),
                ],
              ),
              if (state case PlaybackFailed(:final message))
                Padding(
                  padding: const EdgeInsets.only(
                    left: MinuteSpace.md,
                    bottom: MinuteSpace.sm,
                  ),
                  child: Text(
                    message,
                    style: MinuteType.secondary.copyWith(color: colors.text),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
