// Framework: Flutter
// Screen: Minute detail → ⋯

/// Everything that can be done to a recording and is not reading it: what its
/// row in a list offers too ([watchRecordingActions]), the jobs that can be
/// run again, and the two ways to throw something away.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/logging.dart';
import '../../../core/result.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../speakers/redetect_controller.dart';
import '../recording.dart';
import 'detail_actions.dart';
import 'detail_sections.dart';
import 'redetect_sheet.dart';

class DetailMenu extends ConsumerWidget {
  const DetailMenu({
    required this.recording,
    required this.summary,
    required this.summaryActive,
    required this.cleaning,
    required this.transcriptSettled,
    required this.retranscribing,
    super.key,
  });

  final Recording recording;

  /// The summary as it stands, or null before there is one.
  final Note? summary;

  /// While a job is running its own action is left out rather than offered
  /// as a second tap that would only join it.
  final bool summaryActive;
  final bool cleaning;

  /// Nothing to summarize or clean while the transcript is still owed.
  final bool transcriptSettled;

  /// While *Transcribe again* reads the audio, nothing may change it.
  final bool retranscribing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final phoneCan = ref.watch(llmReadinessProvider) == LlmReadiness.ready;
    final rewritesAt = watchRewritePlace(ref);
    // Offered only when the separation model is downloaded *and* this
    // recording kept its audio. Who was talking only ever existed in the
    // waveform, so a discarded-audio recording cannot be re-detected and the
    // action should not be there to disappoint.
    final canRedetect =
        ref.watch(diarizationServiceProvider).value != null &&
        recording.audioRetained;
    // Nor over the first half of one that is still being recorded.
    final canRework =
        transcriptSettled && !watchBeingRecorded(ref, recording);
    final navigator = Navigator.of(context);
    final shared = watchRecordingActions(
      context,
      ref,
      recording,
      hasSummary: summary != null,
      summaryActive: summaryActive,
      transcriptSettled: transcriptSettled,
      onDeleted: navigator.pop,
    );

    final actions = [
      ...shared.where((action) => !action.destructive),
      if (rewritesAt != null && canRework && !summaryActive)
        MenuAction(
          'Summarize as…',
          () => unawaited(
            chooseSummaryShape(
              context,
              ref,
              recording,
              hasSummary: summary != null,
              rewritesAt: rewritesAt,
            ),
          ),
        ),
      // The recovery path: after a failed cleanup, after changing the
      // correction hints, and for anything recorded before a model was
      // downloaded. Named for what it does to *this* transcript, which
      // the heading now says has or has not been cleaned.
      // Never online.
      //
      // The outcome shows in the TRANSCRIPT heading — progress, then the
      // CLEANED state or the reason it stopped — so there is nothing to
      // report from here.
      if (phoneCan && canRework && !cleaning)
        MenuAction(
          recording.isModelCleaned ? 'Clean up again' : 'Clean up transcript',
          () => unawaited(
            ref
                .read(cleanupControllerProvider.notifier)
                .reclean(recording.id),
          ),
        ),
      // Only over a transcript at rest: a recording still transcribing or
      // cleaning would have its rows swapped under the job writing them.
      if (recording.audioRetained &&
          transcriptSettled &&
          !cleaning &&
          recording.state == RecordingLifecycle.ready)
        MenuAction(
          'Transcribe again…',
          () => unawaited(transcribeAgain(context, ref, recording)),
        ),
      if (canRedetect && !retranscribing)
        MenuAction(
          'Re-detect speakers',
          () => unawaited(_redetect(context, ref)),
        ),
      // DESTRUCTIVE: with *Delete*, last, and in `alert`. Discarding cannot be
      // undone, so it asks first; deleting can, so it does not ask and offers
      // Undo.
      if (recording.audioRetained && !retranscribing)
        MenuAction(
          'Discard audio',
          () => unawaited(_discardAudio(context, ref)),
          destructive: true,
        ),
      ...shared.where((action) => action.destructive),
    ];

    return PopupMenuButton<VoidCallback>(
      tooltip: 'More',
      color: colors.panel,
      icon: Icon(Icons.more_horiz, color: colors.mute),
      onSelected: (act) => act(),
      itemBuilder: (context) => menuItems(actions, colors),
    );
  }

  Future<void> _redetect(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final choice = await showRedetectSheet(
      context,
      recording: recording,
      voicesNow:
          ref.read(speakersInProvider(recording.id)).value?.length ?? 0,
    );
    if (choice == null || !context.mounted) return;
    final speakers = ref.read(redetectProvider.notifier);
    // Said while it runs: a long meeting is a minute or two of listening,
    // and an action with no visible effect for that long reads as a tap
    // that missed.
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Listening for who spoke…'),
        // Until the outcome replaces it: an hour of audio is about eight
        // minutes on the S23.
        duration: Duration(hours: 1),
      ),
    );
    final result = await speakers.redetect(
      recording.id,
      expectedSpeakers: choice.expectedSpeakers,
    );
    messenger.hideCurrentSnackBar();
    if (result == null || !context.mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(switch (result) {
          Ok(:final value) when value.segmentsAttributed == 0 =>
            "Couldn't tell the voices apart in this recording. "
                'Nothing was changed.',
          Ok(:final value) =>
            'Found '
                '${formatCount(value.speakersFound, "voice", "voices")} '
                'across ${value.segmentsAttributed} lines.',
          Err(:final failure) => failure.message,
        }),
      ),
    );
  }

  Future<void> _discardAudio(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await _confirmDiscard(context) != true || !context.mounted) return;
    final repository = ref.read(recordingRepositoryProvider);
    await stopPlayback(ref, recording);
    try {
      await repository.discardAudio(recording.id);
    } on Object catch (error, stack) {
      logError('library', 'could not discard audio', error, stack);
      messenger.showSnackBar(
        const SnackBar(
          content: Text("Couldn't discard the audio. It is still here."),
        ),
      );
    }
  }

  Future<bool?> _confirmDiscard(BuildContext context) {
    final bytes = recording.audioBytes ?? 0;
    return showDialog<bool>(
      context: context,
      builder: (context) {
        final colors = MinuteTheme.colorsOf(context);
        return AlertDialog(
          backgroundColor: colors.panel,
          // Names what goes. A confirmation that says "are you sure?" is one
          // the user learns to dismiss without reading.
          title: Text(
            bytes > 0
                ? 'Discard ${formatBytes(bytes)} of audio?'
                : "Discard this recording's audio?",
            style: MinuteType.body.copyWith(color: colors.text),
          ),
          content: Text(
            'The transcript and summary stay. Playback, Transcribe again and '
            "Re-detect speakers stop working for this recording. This can't be "
            'undone.',
            style: MinuteType.secondary.copyWith(color: colors.mute),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text('Keep', style: TextStyle(color: colors.mute)),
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
}
