// Framework: Flutter
// Screen: Minute detail → Transcript → its heading

/// TRANSCRIPT, what the phone has done to it, with the block that goes with a
/// state that needs one. The words themselves are `transcript_turn_row.dart`.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../../shared/widgets/surfaces.dart';
import '../minute_status.dart';
import '../recording.dart';
import '../retranscribe_controller.dart';
import 'detail_actions.dart';
import 'detail_sections.dart';

/// TRANSCRIPT, what the phone has done to it, and the block that goes with
/// a state that needs one.
///
/// The transcript's own state lives here rather than above the summary: a
/// cleanup in progress is a fact about these lines, so it is named next to
/// them.
class TranscriptHeading extends ConsumerWidget {
  const TranscriptHeading({
    required this.recording,
    required this.status,
    required this.canClean,
    super.key,
  });

  final Recording recording;
  final TranscriptStatus status;
  final bool canClean;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);

    void reclean() =>
        ref.read(cleanupControllerProvider.notifier).reclean(recording.id);

    final (String? state, Color? tone, Widget? trailing) = switch (status) {
      TranscriptTranscribing() => ('TRANSCRIBING', null, null),
      TranscriptStalled() => ('NOT TRANSCRIBED', null, null),
      TranscriptRetranscribing() => ('TRANSCRIBING AGAIN', null, null),
      // Stopped for a recording is not a fault — the word says so, and no
      // hue claims otherwise.
      TranscriptNotReplaced(:final stoppedForRecording) => (
        'NOT REPLACED',
        stoppedForRecording ? null : colors.alert,
        null,
      ),
      TranscriptFailed() => ('STOPPED', colors.alert, null),
      TranscriptCleaning() => ('CLEANING UP', null, null),
      TranscriptCleanupFailed() => ('CLEANUP STOPPED', colors.alert, null),
      TranscriptCleaned() => ('CLEANED ON THIS DEVICE', null, null),
      // Only the rule pass has run. The model pass is minutes of work on a
      // phone CPU, so it is offered rather than assumed — and named, so a
      // reader knows the fillers they can see are not an oversight.
      TranscriptAsTranscribed() => (
        canClean ? 'AS TRANSCRIBED' : null,
        null,
        canClean ? InlineAction(label: 'Clean up', onTap: reclean) : null,
      ),
    };

    final progress = switch (status) {
      TranscriptTranscribing(:final segments) when segments > 0 =>
        formatCount(segments, 'segment', 'segments').toUpperCase(),
      TranscriptRetranscribing(:final done, :final total) when total > 0 =>
        '$done OF $total',
      TranscriptCleaning(:final done?, :final total?) => '$done OF $total',
      _ => null,
    };

    return StateFade(
      stateKey: status.runtimeType,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              MinuteSpace.gutter,
              MinuteSpace.xl,
              // The inline action brings its own right padding.
              trailing == null ? MinuteSpace.gutter : 0,
              MinuteSpace.md,
            ),
            child: SectionHeading(
              label: 'TRANSCRIPT',
              state: state,
              progress: progress,
              tone: tone,
              trailing: trailing,
            ),
          ),
          ...switch (status) {
            TranscriptTranscribing() || TranscriptCleaning(total: null) => [
              const Padding(
                padding: EdgeInsets.fromLTRB(
                  MinuteSpace.gutter,
                  0,
                  MinuteSpace.gutter,
                  MinuteSpace.lg,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: JobMeter(),
                ),
              ),
            ],
            TranscriptCleaning(:final done?, :final total?) => [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  MinuteSpace.gutter,
                  0,
                  MinuteSpace.gutter,
                  MinuteSpace.lg,
                ),
                child: JobMeter(fraction: total == 0 ? null : done / total),
              ),
            ],
            TranscriptStalled() => [
              _TranscriptionStalled(recording: recording),
            ],
            // The old transcript stays below, readable, until the new one
            // replaces it.
            TranscriptRetranscribing(:final done, :final total) => [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  MinuteSpace.gutter,
                  0,
                  MinuteSpace.gutter,
                  MinuteSpace.lg,
                ),
                child: JobMeter(fraction: total == 0 ? null : done / total),
              ),
            ],
            TranscriptNotReplaced(:final message) => [
              _NotReplaced(recording: recording, message: message),
            ],
            TranscriptFailed(:final message) => [
              _FailureBand(recording: recording, message: message),
              const SizedBox(height: MinuteSpace.lg),
            ],
            TranscriptCleanupFailed(:final message) => [
              _CleanupFailed(message: message, onRetry: reclean),
            ],
            _ => const <Widget>[],
          },
        ],
      ),
    );
  }
}

/// CLEANUP STOPPED: the transcript is intact and shown; the model is what went
/// wrong (`docs/design/00-system.md`). The message already says the
/// transcript is unchanged, so this adds only the way out.
class _CleanupFailed extends StatelessWidget {
  const _CleanupFailed({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message, style: MinuteType.reading.copyWith(color: colors.text)),
          QuietAction(label: 'Try again', onTap: onRetry),
        ],
      ),
    );
  }
}

/// NOT REPLACED: *Transcribe again* stopped, and the transcript below is the
/// one that was there before. Says why, and offers the run again.
class _NotReplaced extends ConsumerWidget {
  const _NotReplaced({required this.recording, required this.message});

  final Recording recording;
  final String message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final controller = ref.read(retranscribeProvider.notifier);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        0,
        MinuteSpace.gutter,
        MinuteSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message, style: MinuteType.reading.copyWith(color: colors.text)),
          Wrap(
            spacing: MinuteSpace.md,
            children: [
              QuietAction(
                label: 'Try again',
                onTap: () =>
                    unawaited(transcribeAgain(context, ref, recording)),
              ),
              QuietAction(
                label: 'Dismiss',
                onTap: () => controller.dismiss(recording.id),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// TRANSCRIPTION FAILED: the partial transcript is still shown below, and the
/// audio is safe. Errors blame the system and keep the user's work.
class _FailureBand extends ConsumerWidget {
  const _FailureBand({required this.recording, required this.message});

  final Recording recording;
  final String? message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    return Container(
      width: double.infinity,
      color: colors.panel,
      padding: const EdgeInsets.symmetric(
        horizontal: MinuteSpace.gutter,
        vertical: MinuteSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Transcription stopped. Your audio is safe.',
            style: MinuteType.reading.copyWith(color: colors.text),
          ),
          if (message != null) ...[
            const SizedBox(height: MinuteSpace.xxs),
            Text(
              message!,
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
          ],
          // "Your audio is safe" is a promise; this is the way to hold it.
          if (recording.audioRetained) ...[
            const SizedBox(height: MinuteSpace.sm),
            QuietAction(
              label: 'Export audio',
              onTap: () => exportRecordingAudio(context, ref, recording),
            ),
          ],
        ],
      ),
    );
  }
}

/// A recording whose transcription never finished.
///
/// Reachable two ways, and neither is a failure worth alarming about: the app
/// was killed between capture and replay, or the replay itself errored. Both
/// leave the audio on disk — deferred capture keeps it precisely so this is
/// recoverable — so the copy says what is true and offers the one action that
/// fixes it, rather than reporting a broken recording.
class _TranscriptionStalled extends ConsumerStatefulWidget {
  const _TranscriptionStalled({required this.recording});

  final Recording recording;

  @override
  ConsumerState<_TranscriptionStalled> createState() =>
      _TranscriptionStalledState();
}

class _TranscriptionStalledState extends ConsumerState<_TranscriptionStalled> {
  String? _failure;
  bool _starting = false;

  Future<void> _transcribe() async {
    setState(() {
      _starting = true;
      _failure = null;
    });

    final result = await ref
        .read(retranscribeProvider.notifier)
        .transcribeOwed(widget.recording.id);
    if (!mounted) return;
    setState(() {
      _starting = false;
      _failure = result.failureOrNull?.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        0,
        MinuteSpace.gutter,
        MinuteSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _failure ?? 'This recording has not been transcribed yet.',
            style: MinuteType.reading.copyWith(color: colors.text),
          ),
          const SizedBox(height: MinuteSpace.xs),
          Text(
            widget.recording.audioRetained
                ? 'The audio is on this device, so it can be transcribed now.'
                : 'The audio for this recording is no longer on the device.',
            style: MinuteType.secondary.copyWith(color: colors.mute),
          ),
          if (widget.recording.audioRetained) ...[
            const SizedBox(height: MinuteSpace.md),
            // The one primary action in this state: nothing else on the
            // screen matters until there are words to read.
            ActionButton(
              label: _starting ? 'Transcribing…' : 'Transcribe now',
              onTap: _starting ? null : _transcribe,
            ),
            QuietAction(
              label: 'Export audio',
              onTap: () => exportRecordingAudio(context, ref, widget.recording),
            ),
          ],
        ],
      ),
    );
  }
}
