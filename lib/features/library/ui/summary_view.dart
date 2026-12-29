// DESIGN BRIEF: someone who wants what came out of a conversation, without
// reading the conversation.
// LANGUAGE: instrument · live · candid → what a machine wrote is tagged, what a
// person wrote is not, and a summary that is not there says why.

// Framework: Flutter
// Screen: Minute detail → Summary

/// **Job:** say what this was, and hold what the reader wants to add to it.
/// **Hero:** the summary's prose.
///
/// One branch per [SummarySlot]; which one it is, is decided in
/// `minute_status.dart`.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../agent/ask_step_words.dart';
import '../../cleanup/summary_service.dart';
import '../../cleanup/summary_shape.dart';
import '../../settings/device_fit.dart';
import '../../settings/ui/models_screen.dart';
import '../../todo/to_do.dart';
import '../../todo/ui/to_do_box.dart';
import '../../todo/ui/to_do_screen.dart';
import '../minute_status.dart';
import '../recording.dart';
import 'detail_sections.dart';
import 'selectable_lines.dart';

/// The machine's half of this view.
///
/// One branch per [SummarySlot], and every one is designed rather than a
/// fallback. Two rules hold across all of them:
///
/// - a working word appears only while a job is active, and says which step it
///   is on — waiting, loading, writing part 2 of 5;
/// - a missing summary is a button where the summary will go, never an empty
///   tagged panel, because a tag claims a machine wrote something.
class SummarySection extends StatelessWidget {
  const SummarySection({
    required this.recording,
    required this.slot,
    required this.onChangeShape,
    super.key,
  });

  final Recording recording;
  final SummarySlot slot;

  /// Opens *Summarize as*, or null while that is not on offer.
  final VoidCallback? onChangeShape;

  @override
  Widget build(BuildContext context) {
    final stateKey = switch (slot) {
      SummaryWorking(:final job) => 'working-${job.status.name}',
      final other => other.runtimeType,
    };
    return StateFade(stateKey: stateKey, child: _body());
  }

  Widget _body() => switch (slot) {
    SummaryWritten(
      :final summary,
      :final points,
      :final actions,
      :final job,
      :final failure,
    ) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // REWRITING: the old summary stays readable until the new one lands.
          // Replacing it with a band for a minute would take away the thing the
          // user came for, to show them something they asked for.
          if (job != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                MinuteSpace.gutter,
                MinuteSpace.lg,
                MinuteSpace.gutter,
                0,
              ),
              child: _SummaryJob(
                job: job,
                rewriting: true,
                detail: 'The current summary stays until the new one is ready.',
              ),
            )
          // NOT REWRITTEN: without this, a rewrite that failed looks like one
          // that was never asked for.
          else if (failure != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                MinuteSpace.gutter,
                MinuteSpace.lg,
                MinuteSpace.gutter,
                0,
              ),
              child: SummaryNote(
                state: 'NOT REWRITTEN',
                failed: true,
                headline: failure,
                detail: 'The summary below is the one from before.',
              ),
            ),
          _SummaryBlock(
            recordingId: recording.id,
            shape: recording.summaryShape,
            summary: summary,
            points: points,
            actions: actions,
            onChangeShape: onChangeShape,
          ),
        ],
      ),
    SummaryWorking(:final job) => Padding(
      padding: detailSectionPadding,
      child: _SummaryJob(
        job: job,
        detail: 'The transcript is readable meanwhile.',
      ),
    ),
    SummaryAbsent(:final queued, :final failure, :final place) =>
      _NoSummary(
        recording: recording,
        queued: queued,
        failureMessage: failure,
        place: place,
        onChangeShape: onChangeShape,
      ),
    SummaryBlocked(:final reason) => Padding(
      padding: detailSectionPadding,
      child: SummaryNote(
        state: switch (reason) {
          SummaryBlock.transcript => 'AFTER TRANSCRIPTION',
          SummaryBlock.cleanup => 'AFTER CLEANUP',
          SummaryBlock.nothingToSummarize => 'NOTHING TO SUMMARIZE',
        },
        detail: switch (reason) {
          SummaryBlock.transcript => 'Written once the transcript is finished.',
          SummaryBlock.cleanup => 'Written once cleanup finishes.',
          SummaryBlock.nothingToSummarize => null,
        },
      ),
    ),
    SummaryUnavailable(:final readiness) => Padding(
      padding: detailSectionPadding,
      child: NoSummaryModel(readiness: readiness),
    ),
    // Still probing the device. The heading holds the section's place so
    // nothing jumps when the answer lands; a state word could be false.
    SummaryChecking() => const Padding(
      padding: detailSectionPadding,
      child: SectionHeading(label: 'SUMMARY'),
    ),
  };
}

/// SUMMARY  WRITING PART 2 OF 5, a meter, and what the reader can do
/// meanwhile.
class _SummaryJob extends StatelessWidget {
  const _SummaryJob({
    required this.job,
    required this.detail,
    this.rewriting = false,
  });

  final SummaryState job;
  final String detail;
  final bool rewriting;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeading(
          label: 'SUMMARY',
          state: summaryJobWord(job, rewriting: rewriting),
        ),
        const SizedBox(height: MinuteSpace.sm),
        JobMeter(fraction: summaryJobFraction(job)),
        const SizedBox(height: MinuteSpace.sm),
        Text(detail, style: MinuteType.secondary.copyWith(color: colors.mute)),
      ],
    );
  }
}

/// A heading and an optional line of explanation, with no action.
class SummaryNote extends StatelessWidget {
  const SummaryNote({
    required this.state,
    this.detail,
    this.headline,
    this.failed = false,
    super.key,
  });

  final String state;
  final bool failed;
  final String? headline;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeading(
          label: 'SUMMARY',
          state: state,
          tone: failed ? colors.alert : null,
        ),
        if (headline != null) ...[
          const SizedBox(height: MinuteSpace.sm),
          Text(
            headline!,
            style: MinuteType.reading.copyWith(color: colors.text),
          ),
        ],
        if (detail != null) ...[
          const SizedBox(height: MinuteSpace.xs),
          Text(
            detail!,
            style: MinuteType.secondary.copyWith(color: colors.mute),
          ),
        ],
      ],
    );
  }
}

/// MEETING SUMMARY: the prose, the shape's own list, and the to-dos, whichever
/// of them there are, and at the foot where it was written.
class _SummaryBlock extends StatelessWidget {
  const _SummaryBlock({
    required this.recordingId,
    required this.shape,
    required this.summary,
    required this.points,
    required this.actions,
    required this.onChangeShape,
  });

  final int recordingId;
  final SummaryShape? shape;
  final Note summary;
  final Note? points;
  final Note? actions;
  final VoidCallback? onChangeShape;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final shape = this.shape;
    final points = this.points;
    final onChangeShape = this.onChangeShape;
    final tag = Tag(
      // General is the absence of a kind, and is not worth a word.
      shape == null || shape == SummaryShape.general
          ? 'SUMMARY'
          : '${shape.label.toUpperCase()} SUMMARY',
    );

    return Padding(
      padding: detailSectionPadding,
      // A panel, which is the depth grammar everywhere else in the app. The
      // machine-authorship mark is a line of words rather than a tint: it
      // survives greyscale, it does not spend a hue on something that is not a
      // machine *state*, and inside the panel it is in every screenshot of it.
      child: Panel(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (onChangeShape == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  MinuteSpace.lg,
                  MinuteSpace.lg,
                  MinuteSpace.lg,
                  MinuteSpace.md,
                ),
                child: tag,
              )
            else
              // The action's 48 dp of target holds the space around the tag, so
              // the tag and the prose sit where they do without it.
              Padding(
                padding: const EdgeInsets.only(
                  left: MinuteSpace.lg,
                  top: MinuteSpace.xs,
                ),
                child: Row(
                  children: [
                    // Its own padding is for the lines it takes at large text,
                    // which would otherwise touch the edge and the prose.
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: MinuteSpace.md,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: tag,
                        ),
                      ),
                    ),
                    InlineAction(
                      label: 'Change',
                      semanticLabel: 'Change what this is summarized as',
                      endPadding: MinuteSpace.lg,
                      onTap: onChangeShape,
                    ),
                  ],
                ),
              ),
            // Around what was written and nothing else: a copy of all of it is
            // the prose and the lists, without the button.
            SelectableLines(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: _sides,
                    child: Text(
                      summary.body,
                      style: MinuteType.reading.copyWith(color: colors.text),
                    ),
                  ),
                  if (points != null)
                    Padding(
                      padding: _sides,
                      child: _SummaryItems(
                        title: points.title.toUpperCase(),
                        items: points.lines,
                      ),
                    ),
                  if (actions case final actions? when actions.lines.isNotEmpty)
                    _ToDoItems(recordingId: recordingId, items: actions.lines),
                ],
              ),
            ),
            if (summary.isGenerated)
              Padding(
                padding: _sides.copyWith(top: MinuteSpace.lg),
                child: Consumer(
                  builder: (context, ref, _) => Text(
                    summaryWrittenBy(
                      summary,
                      nameOf: (id) => ref.watch(onlineModelNameProvider(id)),
                    ),
                    style: MinuteType.label.copyWith(color: colors.mute),
                  ),
                ),
              ),
            const SizedBox(height: MinuteSpace.lg),
          ],
        ),
      ),
    );
  }

  /// Around everything in the panel but the to-dos, whose boxes need the room
  /// beside them to be pressed.
  static const _sides = EdgeInsets.symmetric(horizontal: MinuteSpace.lg);
}

/// One of a summary's lists under its tag. Nothing at all when it is empty.
class _SummaryItems extends StatelessWidget {
  const _SummaryItems({required this.title, required this.items});

  final String title;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: MinuteSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Tag(title),
          const SizedBox(height: MinuteSpace.sm),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(top: MinuteSpace.xs),
              child: ReadingItem(item),
            ),
        ],
      ),
    );
  }
}

/// The to-dos, each with the box that is on the list of all of them. A tick in
/// one is a tick in the other.
class _ToDoItems extends ConsumerWidget {
  const _ToDoItems({required this.recordingId, required this.items});

  final int recordingId;
  final List<String> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ticks = ref.watch(doneToDosProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The action's 48 dp of target holds the space around the tag, as in
        // the panel's first line.
        Padding(
          padding: const EdgeInsets.only(left: MinuteSpace.lg),
          child: Row(
            children: [
              const Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Tag('TO DO'),
                ),
              ),
              SelectionContainer.disabled(
                child: InlineAction(
                  label: 'All to-dos',
                  semanticLabel: 'The to-dos of all recordings',
                  endPadding: MinuteSpace.lg,
                  onTap: () => openToDos(context),
                ),
              ),
            ],
          ),
        ),
        for (final item in items)
          _ToDoItem(
            id: toDoId(recordingId, item),
            text: item,
            ticks: ticks,
          ),
      ],
    );
  }
}

class _ToDoItem extends ConsumerWidget {
  const _ToDoItem({required this.id, required this.text, required this.ticks});

  final ToDoId id;
  final String text;
  final AsyncValue<Map<ToDoId, DateTime>> ticks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final style = MinuteType.reading;
    final done = ticks.value?.containsKey(id);
    final inset = EdgeInsets.symmetric(
      vertical: ToDoBox.insetFor(context, style),
    );
    final words = Padding(
      padding: inset.copyWith(right: MinuteSpace.lg),
      child: Text(
        text,
        style: style.copyWith(
          color: done ?? false ? colors.mute : colors.text,
        ),
      ),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (done != null)
          ToDoBox(
            done: done,
            label: text,
            style: style,
            onTap: () => unawaited(saveToDo(context, ref, id, done: !done)),
          )
        else
          // Not read yet, which takes a frame, or not to be read. Then it is
          // the line it was before there were boxes, and not one to tick that
          // may be ticked already.
          Container(
            width: ToDoBox.width,
            padding: inset,
            alignment: Alignment.topCenter,
            child: ticks.hasError ? ItemMark(style: style) : null,
          ),
        Expanded(
          // With a box, the box says it to a screen reader.
          child: ExcludeSemantics(excluding: done != null, child: words),
        ),
      ],
    );
  }
}

/// NO SUMMARY YET: a button where the summary will appear.
///
/// The screen's one primary action in this state — nothing else on it is a
/// thing to do. It sits where the summary will land rather than in the thumb
/// zone, deliberately: tapping it and watching that same place change is what
/// makes the result legible as the answer to the tap.
///
/// Deliberately not an empty tagged panel. A tag says a machine wrote something
/// here; before it has, that would be a lie in the design system's own grammar.
class _NoSummary extends ConsumerWidget {
  const _NoSummary({
    required this.recording,
    required this.onChangeShape,
    this.queued = false,
    this.failureMessage,
    this.place = SummaryPlace.automatic,
  });

  final Recording recording;
  final bool queued;
  final String? failureMessage;
  final SummaryPlace place;
  final VoidCallback? onChangeShape;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final failed = failureMessage != null;
    final online = ref.watch(onlineSummaryRouteProvider);

    return Padding(
      padding: detailSectionPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeading(
            label: 'SUMMARY',
            state: failed ? 'FAILED' : (queued ? 'QUEUED' : 'NOT WRITTEN'),
            tone: failed ? colors.alert : null,
          ),
          const SizedBox(height: MinuteSpace.sm),
          if (failed) ...[
            Text(
              failureMessage!,
              style: MinuteType.reading.copyWith(color: colors.text),
            ),
            const SizedBox(height: MinuteSpace.xs),
            Text(
              [
                'The transcript is unchanged.',
                // Still owed: what failed is not the recording's fault.
                if (queued && place != SummaryPlace.online)
                  'Minute tries again by itself the next time it opens.',
              ].join(' '),
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
          ] else
            Text(
              // The queue drains at launch and whenever the app comes back to
              // the front — not while the user sits here. Saying "it will
              // start" would invite them to wait for something that is not
              // about to happen.
              switch ((queued, online?.recipient)) {
                (true, null) =>
                  'Queued. It runs on its own the next time Minute opens, '
                      'or you can start it now.',
                (true, final recipient?) =>
                  'Queued. The transcript is sent to $recipient the next time '
                      'Minute opens, or you can start it now.',
                (false, null) => 'Written on this phone from the transcript.',
                (false, final recipient?) =>
                  '$recipient writes it, and is sent the whole transcript.',
              },
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
          _ShapeLine(recordingId: recording.id, onChange: onChangeShape),
          ActionButton(
            label: failed
                ? 'Try again'
                : (queued ? 'Write summary now' : 'Write summary'),
            onTap: () => ref
                .read(summaryControllerProvider.notifier)
                .summarize(recording.id, place: place),
          ),
        ],
      ),
    );
  }
}

/// `As: Voice note, picked automatically`, and the way to say otherwise.
///
/// Here rather than after the fact, because a summary in the wrong shape is a
/// minute of the phone's work to do again. Automatic is named when it chose, so
/// a wrong pick reads as a guess to correct and not as a setting gone astray.
class _ShapeLine extends ConsumerWidget {
  const _ShapeLine({required this.recordingId, required this.onChange});

  final int recordingId;
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final pick = ref.watch(summaryShapeProvider(recordingId));
    final onChange = this.onChange;

    // The row keeps its height until the pick is known, so the button below it
    // does not move under a thumb.
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: MinuteMetrics.touchTarget),
      child: Row(
        children: [
          Expanded(
            child: pick == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: MinuteSpace.sm,
                    ),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: 'As: '),
                          TextSpan(
                            text: pick.shape.label,
                            style: TextStyle(color: colors.text),
                          ),
                          if (pick.automatic)
                            const TextSpan(text: ', picked automatically'),
                        ],
                      ),
                      style: MinuteType.secondary.copyWith(color: colors.mute),
                    ),
                  ),
          ),
          if (onChange != null)
            InlineAction(
              label: 'Change',
              semanticLabel: 'Change what this is summarized as',
              endPadding: 0,
              onTap: onChange,
            ),
        ],
      ),
    );
  }
}

/// No summary, and the reason is the device or the model rather than what there
/// would be a summary of: a recording here, a person or a topic on an index
/// page. Each says what is true and, where there is one, the way forward.
class NoSummaryModel extends ConsumerWidget {
  const NoSummaryModel({required this.readiness, super.key});

  final LlmReadiness readiness;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void openModels() => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) =>
            const ModelsScreen(initialFilter: ModelFilter.language),
      ),
    );

    switch (readiness) {
      // The state that was invisible before: the device is capable and
      // nothing has been downloaded. Name the model and its size, and go
      // straight to the screen that fetches it.
      case LlmReadiness.notDownloaded:
        final spec = ref.watch(preferredLlmSpecProvider);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SummaryNote(
              state: 'MODEL NOT DOWNLOADED',
              headline: 'Summaries are written by a model on this phone.',
              detail: spec == null
                  ? 'Download one to write summaries here.'
                  : '${spec.displayName} is a ${formatBytes(spec.totalBytes)} '
                        'download.',
            ),
            const SizedBox(height: MinuteSpace.md),
            ActionButton(label: 'Download a model', onTap: openModels),
          ],
        );

      // Rendered as nothing before — the one case the user fixes by updating
      // the app or choosing another model, and the screen did not say so.
      case LlmReadiness.unsupportedModel:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SummaryNote(
              state: 'MODEL NOT SUPPORTED',
              headline:
                  "This version of Minute can't read the downloaded "
                  'model.',
              detail: 'Choose another model, or update the app.',
            ),
            const SizedBox(height: MinuteSpace.xs),
            QuietAction(label: 'Choose a model', onTap: openModels),
          ],
        );

      case LlmReadiness.unsupportedDevice ||
          LlmReadiness.checking ||
          LlmReadiness.ready:
        return const SummaryNote(
          state: 'NOT ON THIS DEVICE',
          headline: summariesDoNotFit,
          detail: worksWithoutSummaries,
        );
    }
  }
}
