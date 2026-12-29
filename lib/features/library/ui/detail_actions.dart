// Framework: Flutter
// Screen: Minute detail · Recordings → actions offered from more than one place

/// What can be done to a recording from its row in a list as well as from its
/// own screen ([watchRecordingActions]): what each action is called, when it is
/// offered, and what it does. Both menus are built from it.
///
/// Then *Summarize as…* and *Transcribe again…*, which are in the overflow menu
/// and also beside the thing they are about.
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
import '../../../shared/widgets/undo_bar.dart';
import '../../capture/capture_controller.dart';
import '../../cleanup/summary_service.dart';
import '../../playback/playback_controller.dart';
import '../recording.dart';
import '../retranscribe_controller.dart';
import 'detail_sections.dart';
import 'details_sheet.dart';
import 'retranscribe_sheet.dart';
import 'summary_shape_sheet.dart';

/// What can be done to [recording], in the order a menu has it. What a menu adds
/// of its own goes before the one that deletes it.
///
/// [transcriptSettled] is `isTranscriptSettled`. [onDeleted] is for the screen
/// of the recording, which has nothing left to show. [sayFailedSummary] is for
/// everywhere else: that screen says why there is no summary where the summary
/// would be, and a list has no such place.
List<MenuAction> watchRecordingActions(
  BuildContext context,
  WidgetRef ref,
  Recording recording, {
  required bool hasSummary,
  required bool summaryActive,
  required bool transcriptSettled,
  VoidCallback? onDeleted,
  bool sayFailedSummary = false,
}) {
  // Two ways to a summary, whatever *Online summaries* says: a choice made for
  // this recording does not depend on one made in Settings. Each label says
  // where the transcript goes, which is why nothing asks a second time.
  final online = ref.watch(onlineSetupProvider);
  final phoneCan = ref.watch(llmReadinessProvider) == LlmReadiness.ready;
  final beingRecorded = watchBeingRecorded(ref, recording);
  // While one is being written, asking again would only join it.
  final canSummarize = transcriptSettled && !summaryActive && !beingRecorded;

  void summarize(SummaryPlace place) => unawaited(
    sayFailedSummary
        ? _summarizeFromList(
            context,
            recording,
            place: place,
            hasSummary: hasSummary,
          )
        : ref
              .read(summaryControllerProvider.notifier)
              .summarize(recording.id, place: place),
  );

  return [
    MenuAction('Rename', () => unawaited(_rename(context, ref, recording))),
    MenuAction(
      'Details',
      () => unawaited(_showDetails(context, ref, recording)),
    ),
    MenuAction(
      'Export as Markdown',
      () => unawaited(_exportMarkdown(context, ref, recording)),
    ),
    if (recording.audioRetained)
      MenuAction(
        'Export audio',
        () => unawaited(exportRecordingAudio(context, ref, recording)),
      ),
    if (canSummarize && phoneCan)
      MenuAction(
        [
          hasSummary ? 'Rewrite summary' : 'Write summary',
          // There is nowhere else before an online model is set up.
          if (online.isComplete) 'on this phone',
        ].join(' '),
        () => summarize(SummaryPlace.phone),
      ),
    if (canSummarize && online.isComplete)
      MenuAction(
        'Summarize with ${online.recipient}',
        () => summarize(SummaryPlace.online),
      ),
    // DESTRUCTIVE: last, and in `alert`. It can be undone, so it does not ask.
    //
    // Not while it is being made. The microphone would stay open with no row to
    // say so, and what it hears would be erased at the next launch. *Discard*,
    // on the recording screen, ends it first.
    if (!beingRecorded)
      MenuAction(
        'Delete',
        () => unawaited(_delete(context, ref, recording, onDeleted: onDeleted)),
        destructive: true,
      ),
  ];
}

/// Whether the microphone is open for [recording]. Then there is no whole
/// transcript to work on yet.
bool watchBeingRecorded(WidgetRef ref, Recording recording) => ref.watch(
  captureControllerProvider.select((recorder) => recorder.isMaking(recording)),
);

/// Writes a summary, and says so if it could not be written: which recording it
/// was, because that is minutes later and on another part of the list, and then
/// what the recording's own screen says of it.
Future<void> _summarizeFromList(
  BuildContext context,
  Recording recording, {
  required SummaryPlace place,
  required bool hasSummary,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  // Not a `ref`, which ends with the row, and that ends when it is scrolled
  // away.
  final container = ProviderScope.containerOf(context, listen: false);
  SummaryState? job() => container.read(summaryStatusProvider(recording.id));

  final before = job();
  await container
      .read(summaryControllerProvider.notifier)
      .summarize(recording.id, place: place);
  final after = job();
  // One that did not start has left the job from before as it was, and this is
  // no answer to that one.
  if (after == null || identical(after, before)) return;
  final failure = after.failure;
  if (after.status != SummaryStatus.failed || failure == null) return;
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        '“${recording.title}” was not summarized${hasSummary ? ' again' : ''}. '
        '${failure.message}',
      ),
    ),
  );
}

Future<void> _rename(
  BuildContext context,
  WidgetRef ref,
  Recording recording,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final repository = ref.read(recordingRepositoryProvider);
  final name = await _promptForName(context, recording.title);
  if (name == null || name.isEmpty) return;
  try {
    await repository.rename(recording.id, name);
  } on Object catch (error, stack) {
    logError('library', 'could not rename a recording', error, stack);
    messenger.showSnackBar(
      const SnackBar(content: Text("Couldn't rename it. Try again.")),
    );
  }
}

Future<String?> _promptForName(BuildContext context, String current) {
  final controller = TextEditingController(text: current);
  return showDialog<String>(
    context: context,
    builder: (context) {
      final colors = MinuteTheme.colorsOf(context);
      return AlertDialog(
        backgroundColor: colors.panel,
        title: Text(
          'Rename',
          style: MinuteType.body.copyWith(color: colors.text),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: MinuteType.reading.copyWith(color: colors.text),
          onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Cancel', style: TextStyle(color: colors.mute)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text('Save', style: TextStyle(color: colors.bright)),
          ),
        ],
      );
    },
  );
}

/// A list has neither the notes nor the lines of a recording, so they are read
/// when the sheet is asked for. On the recording's own screen they are there.
Future<void> _showDetails(
  BuildContext context,
  WidgetRef ref,
  Recording recording,
) async {
  final messenger = ScaffoldMessenger.of(context);
  // Listened to and not only read: a stream nobody listens to does not answer.
  final readNotes = ref.listenManual(
    notesProvider(recording.id).future,
    (_, _) {},
  );
  final readSegments = ref.listenManual(
    segmentsProvider(recording.id).future,
    (_, _) {},
  );
  final List<Note> notes;
  final List<TranscriptSegment> segments;
  try {
    (notes, segments) = await (readNotes.read(), readSegments.read()).wait;
  } on Object catch (error, stack) {
    logError('library', 'could not read the details', error, stack);
    messenger.showSnackBar(
      const SnackBar(content: Text("Couldn't read the details. Try again.")),
    );
    return;
  } finally {
    readNotes.close();
    readSegments.close();
  }
  if (!context.mounted) return;

  final summary = notes
      .where((note) => note.kind == NoteKind.summary)
      .firstOrNull;
  await showDetailsSheet(
    context,
    recording: recording,
    summary: summary,
    onlineModelName: switch (summary) {
      Note(generatedOn: _?, generatedBy: final id?) => ref.read(
        onlineModelNameProvider(id),
      ),
      _ => null,
    },
    correctedLines: correctedLines(segments),
  );
}

/// A file handed to the share sheet, not a preview to copy out of: the point of
/// an escape hatch is that it opens onto other tools.
Future<void> _exportMarkdown(
  BuildContext context,
  WidgetRef ref,
  Recording recording,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final result = await ref
      .read(exportServiceProvider)
      .exportRecording(recording.id);
  if (result case Err(:final failure)) {
    messenger.showSnackBar(SnackBar(content: Text(failure.message)));
  }
}

/// Hands one recording's audio to the share sheet, saying first what is
/// coming — an hour is 115 MB, and a share sheet that takes a few seconds to
/// appear should not be a mystery (`docs/eng/10-import-export.md`).
Future<void> exportRecordingAudio(
  BuildContext context,
  WidgetRef ref,
  Recording recording,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final result = await ref
      .read(exportServiceProvider)
      .exportAudio(
        recording.id,
        onPrepared: (size) => messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Preparing ${formatClock(size.duration)} of audio, which is '
              '${formatBytes(size.bytes)}',
            ),
          ),
        ),
      );
  messenger.hideCurrentSnackBar();
  if (result case Err(:final failure)) {
    messenger.showSnackBar(SnackBar(content: Text(failure.message)));
  }
}

/// Out of the archive at once, with *Undo* where the user lands. The row and
/// the audio stay until the next launch (`purgeDeleted`).
Future<void> _delete(
  BuildContext context,
  WidgetRef ref,
  Recording recording, {
  required VoidCallback? onDeleted,
}) async {
  // Taken now: what this was tapped on is gone by the time they are needed.
  final messenger = ScaffoldMessenger.of(context);
  final repository = ref.read(recordingRepositoryProvider);

  await stopPlayback(ref, recording);
  try {
    await repository.softDelete(recording.id);
  } on Object catch (error, stack) {
    logError('library', 'could not delete a recording', error, stack);
    messenger.showSnackBar(
      const SnackBar(
        content: Text("Couldn't delete the recording. Nothing was removed."),
      ),
    );
    return;
  }
  unawaited(MinuteHaptics.destructiveConfirmed());
  if (context.mounted) onDeleted?.call();
  showUndoBar(
    messenger,
    said: 'Deleted “${recording.title}”',
    failed: "Couldn't bring the recording back.",
    undo: () => repository.restore(recording.id),
  );
}

/// The player lets go before the audio does. A player that will not stop is no
/// reason to keep what the user threw away.
Future<void> stopPlayback(WidgetRef ref, Recording recording) async {
  if (!recording.audioRetained) return;
  try {
    await ref.read(playbackControllerProvider(recording.id).notifier).stop();
  } on Object catch (error, stack) {
    logError('playback', 'could not stop before deleting', error, stack);
  }
}

/// Where a summary that is there is written again in another shape: on this
/// phone, as *Rewrite summary* does it, and by the online model only where the
/// phone cannot. Null where neither can, or before the phone has said.
SummaryPlace? watchRewritePlace(WidgetRef ref) {
  final isOnlineSetUp = ref.watch(
    onlineSetupProvider.select((setup) => setup.isComplete),
  );
  return switch (ref.watch(llmReadinessProvider)) {
    LlmReadiness.ready => SummaryPlace.phone,
    LlmReadiness.checking => null,
    _ => isOnlineSetUp ? SummaryPlace.online : null,
  };
}

/// Opens *Summarize as* and acts on the answer: a new shape for a summary that
/// exists rewrites it at [rewritesAt], and before there is one the choice is
/// kept for when it is written.
Future<void> chooseSummaryShape(
  BuildContext context,
  WidgetRef ref,
  Recording recording, {
  required bool hasSummary,
  required SummaryPlace? rewritesAt,
}) async {
  if (rewritesAt == null) return;
  final messenger = ScaffoldMessenger.of(context);
  final controller = ref.read(summaryControllerProvider.notifier);
  final repository = ref.read(recordingRepositoryProvider);

  // Over a summary, the shape it was written in. One from before shapes has
  // none, and nothing is marked rather than a guess.
  final current = hasSummary
      ? recording.summaryShape
      : ref.read(summaryShapeProvider(recording.id))?.shape;
  final chosen = await showSummaryShapeSheet(
    context,
    current: current,
    consequence: switch (rewritesAt) {
      _ when !hasSummary => null,
      SummaryPlace.online =>
        'Another choice has ${ref.read(onlineSetupProvider).recipient} write '
            'the summary again, and sends it the whole transcript.',
      _ => 'Another choice writes the summary again, on this phone.',
    },
  );
  if (chosen == null || !context.mounted) return;

  // The queue may have reached this recording while the sheet was open. The
  // job has its shape already, and would store that over this choice.
  if (ref.read(summaryStatusProvider(recording.id))?.isActive ?? false) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'A summary is being written now. You can change it when it is done.',
        ),
      ),
    );
    return;
  }

  if (hasSummary) {
    if (chosen == current) return;
    await controller.summarize(recording.id, as: chosen, place: rewritesAt);
    return;
  }
  try {
    await repository.setSummaryShape(recording.id, chosen);
  } on Object catch (error, stack) {
    logError('library', 'could not store the summary shape', error, stack);
    messenger.showSnackBar(
      const SnackBar(content: Text("Couldn't save that choice. Try again.")),
    );
  }
}

/// How many lines of [recording] a person corrected, as the screen has it.
int correctedLinesIn(WidgetRef ref, Recording recording) =>
    correctedLines(ref.read(segmentsProvider(recording.id)).value ?? const []);

/// Opens *Transcribe again* and, if the user goes ahead, starts it. The
/// outcome shows in the TRANSCRIPT heading, so there is nothing to await.
Future<void> transcribeAgain(
  BuildContext context,
  WidgetRef ref,
  Recording recording,
) async {
  final choice = await showRetranscribeSheet(
    context,
    recording: recording,
    correctedLines: correctedLinesIn(ref, recording),
  );
  if (choice == null) return;
  unawaited(
    ref
        .read(retranscribeProvider.notifier)
        .start(recording.id, language: choice.code),
  );
}
