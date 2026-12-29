// Framework: Flutter
// Screen: Minute detail → masthead

/// The recording's name, when it was and how long, and the shape of the
/// conversation, which is also the scrubber when the audio is on the phone.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/readings.dart';
import '../../../shared/widgets/utterance_strip.dart';
import '../../playback/playback_controller.dart';
import '../recording.dart';
import 'speaker_sheet.dart';

class DetailMasthead extends StatelessWidget {
  const DetailMasthead({
    required this.recording,
    required this.segments,
    required this.speakers,
    required this.speakerOrder,
    required this.beingRecorded,
    super.key,
  });

  final Recording recording;
  final List<TranscriptSegment> segments;
  final Map<int, Speaker> speakers;
  final Map<int, int> speakerOrder;

  /// It has no length and no audio of its own until it is stopped, and neither
  /// is something to say about it.
  final bool beingRecorded;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final meta = <String>[
      formatFullDate(recording.startedAt),
      if (!beingRecorded) ...[
        formatDuration(recording.duration),
        // Here and not only in Details: it is why there is no player.
        if (!recording.audioRetained) 'audio removed',
      ],
    ];

    final hasLegend = segments.isNotEmpty && speakerOrder.isNotEmpty;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        0,
        MinuteSpace.gutter,
        // The names in the legend are targets, and bring their own space.
        hasLegend ? 0 : MinuteSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Hero(
            // The title is the object; it travelled from the archive row.
            tag: 'minute-title-${recording.id}',
            child: Material(
              type: MaterialType.transparency,
              child: Semantics(
                header: true,
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.4,
                  child: Text(
                    recording.title,
                    style: MinuteType.display.copyWith(color: colors.text),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: MinuteSpace.sm),
          Readings(
            meta,
            style: MinuteType.reading_.copyWith(color: colors.mute),
          ),
          if (segments.isNotEmpty) ...[
            const SizedBox(height: MinuteSpace.lg),
            // The shape of the conversation, full size. This is the same object
            // as the sparkline in the archive row the user just tapped, which
            // is what makes arriving here feel like zooming in rather than
            // jumping somewhere new.
            _PlayableStrip(
              recording: recording,
              utterances: [
                for (final s in segments)
                  if (!s.isGap)
                    Utterance(
                      start: s.start,
                      duration: s.length,
                      speaker: speakerOrder[s.speakerId],
                    ),
              ],
            ),
            if (hasLegend)
              _SpeakerLegend(
                recordingId: recording.id,
                speakers: speakers,
                order: speakerOrder,
              ),
          ],
        ],
      ),
    );
  }
}

/// The strip, and — when the audio is on the phone — the playhead it scrubs.
///
/// Its own consumer so the playhead's few updates a second rebuild the strip
/// and not the masthead around it. Without audio it is
/// the picture it always was: no playhead, no seeking, and the meta line above
/// already says *audio removed*.
class _PlayableStrip extends ConsumerWidget {
  const _PlayableStrip({required this.recording, required this.utterances});

  final Recording recording;
  final List<Utterance> utterances;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total = stripTotal(recording.duration, utterances);

    if (!recording.audioRetained) {
      return UtteranceStrip(utterances: utterances, total: total);
    }

    final playhead = ref.watch(
      playbackControllerProvider(recording.id).select((s) => s.playhead),
    );
    final controller = ref.read(
      playbackControllerProvider(recording.id).notifier,
    );

    return UtteranceStrip(
      utterances: utterances,
      total: total,
      position: playhead,
      onSeek: (at) => unawaited(controller.seek(at)),
    );
  }
}

/// Who each colour in the strip is.
///
/// Without this the strip is a pretty pattern; with it, it is readable. It is
/// deliberately a legend rather than labels on the strip itself — blocks are
/// often two pixels wide, and a legend costs one line for any number of
/// speakers.
///
/// Each name opens the sheet that corrects it, as the names in the transcript
/// do. Nothing marks it as a target: it is the same name, and does the same.
class _SpeakerLegend extends ConsumerWidget {
  const _SpeakerLegend({
    required this.recordingId,
    required this.speakers,
    required this.order,
  });

  final int recordingId;
  final Map<int, Speaker> speakers;
  final Map<int, int> order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = order.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));

    return Wrap(
      spacing: MinuteSpace.md,
      children: [
        for (final MapEntry(key: id, value: index) in entries)
          if (speakers[id] case final speaker?)
            Pressable(
              onTap: () => unawaited(
                showSpeakerSheet(
                  context,
                  ref,
                  speaker,
                  recordingId: recordingId,
                ),
              ),
              semanticLabel: speaker.isNamed
                  ? 'Rename ${speaker.label}'
                  : 'Name ${speaker.label}',
              child: _LegendEntry(index: index, name: speaker.label),
            )
          else
            // Not read yet, so there is nobody to open the sheet for.
            _LegendEntry(index: index, name: 'Speaker ${index + 1}'),
      ],
    );
  }
}

class _LegendEntry extends StatelessWidget {
  const _LegendEntry({required this.index, required this.name});

  final int index;
  final String name;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: MinuteMetrics.touchTarget,
        minHeight: MinuteMetrics.touchTarget,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: colors.speaker(index),
              borderRadius: MinuteRadius.chip,
            ),
          ),
          const SizedBox(width: MinuteSpace.sm),
          Flexible(
            child: Text(
              name,
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
          ),
        ],
      ),
    );
  }
}
