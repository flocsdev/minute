// Framework: Flutter
// Screen: Archive → one recording

/// A recording in the archive: its name, what it was about, its shape where that
/// says something, and what the phone measured, in that order.
///
/// All of it on the page's own edge. There used to be a column for the time of
/// day down the left, which gave the first and strongest place in every row to
/// the one thing nobody remembers about a conversation.
library;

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
import '../../cleanup/summary_shape.dart';
import '../recording.dart';
import '../speaker_order.dart';
import 'recording_menu.dart';

/// One entry. A single merged screen-reader announcement rather than its
/// fields read out one at a time.
class ArchiveRow extends ConsumerWidget {
  const ArchiveRow({required this.summary, required this.onTap, super.key});

  final RecordingSummary summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recording = summary.recording;
    // The same source the detail screen reads, so the two cannot disagree
    // about whether a summary is being written.
    final writing =
        ref.watch(summaryStatusProvider(recording.id))?.isActive ?? false;
    final state = _RowState.of(recording, writing: writing);

    return RecordingMenu(
      summary: summary,
      builder: (context, actions) => Semantics(
        button: true,
        label: _announcement(state),
        excludeSemantics: true,
        // Stated here: excluding the children's semantics also excludes the tap
        // their gesture detector would add.
        onTap: onTap,
        customSemanticsActions: actions,
        child: Pressable(
          onTap: onTap,
          child: ListEntry(
            lead: RecordingLead(summary),
            gist: summary.gistUnderLead,
            strip: summary.stripSaysSomething ? _Strip(summary: summary) : null,
            readings: _MetaLine(summary: summary, state: state),
          ),
        ),
      ),
    );
  }

  String _announcement(_RowState? state) {
    final recording = summary.recording;
    return [
      summary.lead,
      ?summary.gistUnderLead,
      // Not known until it is stopped.
      if (state != _RowState.recording) formatDuration(recording.duration),
      ?kindOf(recording),
      if (recording.isImported) 'imported',
      '${formatFullDate(recording.startedAt)} at '
          '${formatTimeOfDay(recording.startedAt)}',
      ?state?.spoken,
    ].join(', ');
  }
}

/// `voice note`, or null when nobody has said what kind it was. General is not
/// a kind.
String? kindOf(Recording recording) => switch (recording.summaryShape) {
  null || SummaryShape.general => null,
  final shape => shape.label.toLowerCase(),
};

/// How a row of the archive, and of Ask's history, is set: what it is called,
/// what it was about, its shape, and what is known about it.
///
/// What is between two rows is three times the widest gap inside one, so that a
/// list with nothing drawn between its rows still falls apart into them.
class ListEntry extends StatelessWidget {
  const ListEntry({
    required this.lead,
    required this.readings,
    this.gist,
    this.strip,
    super.key,
  });

  final Widget lead;
  final String? gist;
  final Widget? strip;
  final Widget readings;

  static const EdgeInsets padding = EdgeInsets.symmetric(
    horizontal: MinuteSpace.gutter,
    vertical: MinuteSpace.md,
  );

  /// Between two lines of text.
  static const double lineGap = MinuteSpace.xs;

  /// Above and below the strip, which is a block and needs more air than a
  /// line does.
  static const double stripGap = MinuteSpace.sm;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        lead,
        if (gist case final gist?) ...[
          const SizedBox(height: lineGap),
          Text(
            gist,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: MinuteType.secondary.copyWith(
              color: MinuteTheme.colorsOf(context).mute,
            ),
          ),
        ],
        if (strip case final strip?) ...[
          const SizedBox(height: stripGap),
          strip,
          const SizedBox(height: stripGap),
        ] else
          const SizedBox(height: lineGap),
        readings,
      ],
    ),
  );
}

/// What the rows under it have in common: a day, a count, a kind of thing.
class ListHeading extends StatelessWidget {
  const ListHeading(this.text, {this.live = false, super.key});

  final String text;

  /// Said aloud when it changes, for one that changes away from the focus.
  final bool live;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      MinuteSpace.gutter,
      MinuteSpace.lg,
      MinuteSpace.gutter,
      MinuteSpace.xs,
    ),
    child: Semantics(
      container: true,
      header: !live,
      liveRegion: live,
      child: Text(
        text,
        style: MinuteType.label.copyWith(
          color: MinuteTheme.colorsOf(context).mute,
        ),
      ),
    ),
  );
}

/// What a list calls a recording ([RecordingSummary.lead]).
///
/// A name travels to the detail screen, and nothing else does: what stands in
/// for one is not what that screen is headed with, and a flight between two
/// different texts is a jump.
class RecordingLead extends StatelessWidget {
  const RecordingLead(this.summary, {super.key});

  final RecordingSummary summary;

  @override
  Widget build(BuildContext context) {
    final Recording(:id, titleIsAuto: isUnnamed) = summary.recording;
    final text = Text(
      summary.lead,
      // Wraps, then ellipsizes. Never truncated at one line: this is how the
      // user recognizes the conversation, and a sentence takes one more line
      // than a name does.
      maxLines: isUnnamed ? 3 : 2,
      overflow: TextOverflow.ellipsis,
      // A sentence standing in for a name is set as a sentence: in the title's
      // weight a list of them reads as a wall of headlines.
      style: (isUnnamed ? MinuteType.body : MinuteType.title).copyWith(
        color: MinuteTheme.colorsOf(context).text,
      ),
    );
    if (isUnnamed) return text;
    return Hero(
      tag: 'minute-title-$id',
      child: Material(type: MaterialType.transparency, child: text),
    );
  }
}

/// The strip for one row, fetched lazily and kept current.
///
/// While the bounds are in flight the row draws the empty track rather than
/// nothing, so the layout does not jump when they land — the same rule the
/// loading skeleton follows, applied one level down.
class _Strip extends ConsumerWidget {
  const _Strip({required this.summary});

  final RecordingSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recording = summary.recording;
    final bounds = ref.watch(utteranceBoundsProvider(recording.id));

    // EDGE: a failed bounds read draws an empty track. The row is still
    // usable and still opens; a strip is not worth an error state of its own.
    final turns = switch (bounds) {
      AsyncData(:final value) => value,
      _ => const <UtteranceBounds>[],
    };
    final order = speakerOrder(turns.map((turn) => turn.speakerId));

    final utterances = [
      for (final turn in turns)
        Utterance(
          start: turn.start,
          duration: turn.duration,
          speaker: order[turn.speakerId],
        ),
    ];

    return UtteranceStrip.spark(
      utterances: utterances,
      total: stripTotal(recording.duration, utterances),
    );
  }
}

/// What a recording is going through, when it is not simply done.
enum _RowState {
  recording('RECORDING', 'recording now'),
  transcribing('TRANSCRIBING', 'transcribing'),
  // The model pass over the transcript. It used to read SUMMARISING, which
  // sent people into a recording to find a summary that nothing was writing.
  cleaning('CLEANING UP', 'cleaning up'),
  writing('WRITING SUMMARY', 'writing summary'),
  // It says what survived: a recording is never silently discarded.
  failed('TRANSCRIPTION FAILED', 'transcription failed, audio kept');

  const _RowState(this.tag, this.spoken);

  final String tag;
  final String spoken;

  static _RowState? of(Recording recording, {required bool writing}) =>
      switch (recording.state) {
        RecordingLifecycle.recording => _RowState.recording,
        RecordingLifecycle.transcribing => transcribing,
        RecordingLifecycle.cleaning => cleaning,
        RecordingLifecycle.failed => failed,
        RecordingLifecycle.ready => writing ? _RowState.writing : null,
      };
}

/// The row's readings, and its state.
class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.summary, required this.state});

  final RecordingSummary summary;
  final _RowState? state;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final reading = MinuteType.reading_.copyWith(color: colors.mute);
    final recording = summary.recording;
    final time = formatTimeOfDay(recording.startedAt);
    final facts = [
      formatDuration(recording.duration),
      ?kindOf(recording),
      // Where it came from is a fact about it.
      if (recording.isImported) 'imported',
    ];

    final state = this.state;
    if (state == null) return Readings([time, ...facts], style: reading);

    // On a second line when large text leaves no room for them all on one.
    return Wrap(
      spacing: MinuteSpace.sm,
      runSpacing: MinuteSpace.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(time, style: reading),
        Tag(
          state.tag,
          tone: switch (state) {
            _RowState.recording => colors.live,
            _RowState.failed => colors.alert,
            _ => null,
          },
        ),
        switch (state) {
          _RowState.failed => Text(
            'audio kept',
            style: MinuteType.secondary.copyWith(color: colors.mute),
          ),
          _RowState.writing => Readings(facts, style: reading),
          // A real count, because "processing…" tells nobody anything.
          _RowState.recording ||
          _RowState.transcribing ||
          _RowState.cleaning => Text(
            formatCount(summary.segmentCount, 'turn', 'turns'),
            style: reading,
          ),
        },
      ],
    );
  }
}
