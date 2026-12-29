// Framework: Flutter
// Screen: Archive → what a search found

/// The people and topics that matched, then the recordings, each with the lines
/// that say why.
library;

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/readings.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../cleanup/summary_shape.dart';
import '../../index/index_words.dart';
import '../archive_search.dart';
import '../minute_status.dart';
import '../recording.dart';
import 'archive_row.dart';
import 'recording_menu.dart';

/// Opens a recording, on the view and at the line that was asked for.
typedef OpenRecording =
    void Function(Recording recording, {DetailView? view, int? segmentId});

class ArchiveResultsList extends StatelessWidget {
  const ArchiveResultsList({
    required this.query,
    required this.results,
    required this.searching,
    required this.onOpen,
    required this.onOpenEntry,
    required this.onSearchAll,
    super.key,
  });

  /// What [results] answers, which may not be what is in the field by now.
  final ArchiveQuery query;
  final ArchiveResults results;

  /// True while the next answer is taking long enough to say so.
  final bool searching;
  final OpenRecording onOpen;
  final ValueChanged<int> onOpenEntry;
  final VoidCallback onSearchAll;

  @override
  Widget build(BuildContext context) {
    final entries = results.entries;
    if (entries.isEmpty) return _recordings();
    return SliverMainAxisGroup(
      slivers: [
        SliverList.list(
          children: [
            const ListHeading('PEOPLE AND TOPICS'),
            for (final entry in entries)
              _FoundEntryRow(found: entry, onTap: () => onOpenEntry(entry.id)),
          ],
        ),
        _recordings(),
      ],
    );
  }

  Widget _recordings() {
    final found = results.recordings;
    if (found.isEmpty) {
      return SliverToBoxAdapter(
        child: switch (results.entries) {
          _ when searching => const ResultsHeading.searching(),
          [] => _NothingFound(query: query, onSearchAll: onSearchAll),
          _ => _NoRecordings(query: query, onSearchAll: onSearchAll),
        },
      );
    }
    return SliverList.builder(
      itemCount: found.length + 1,
      itemBuilder: (context, index) => switch (index) {
        0 when searching => const ResultsHeading.searching(),
        0 => ResultsHeading(shown: found.length, total: results.total),
        _ => _FoundRecordingRow(found: found[index - 1], onOpen: onOpen),
      },
    );
  }
}

/// How many there are, where the list has its dates. Said aloud when it
/// changes, because the change is under a keyboard and away from the focus.
class ResultsHeading extends StatelessWidget {
  const ResultsHeading({
    required int this.shown,
    required int this.total,
    super.key,
  });

  /// Before there is anything to count.
  const ResultsHeading.searching({super.key}) : shown = null, total = null;

  final int? shown;
  final int? total;

  @override
  Widget build(BuildContext context) {
    final text = switch ((shown, total)) {
      (final shown?, final total?) when shown < total =>
        'Best $shown of $total recordings',
      (_, final total?) => formatCount(total, 'recording', 'recordings'),
      _ => 'Searching…',
    };
    return ListHeading(text, live: true);
  }
}

/// Somebody or something was found, and no recording says it. Said where the
/// recordings would be, because a filter may be why.
class _NoRecordings extends StatelessWidget {
  const _NoRecordings({required this.query, required this.onSearchAll});

  final ArchiveQuery query;
  final VoidCallback onSearchAll;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ListHeading(
        'No ${query.kind?.plural?.toLowerCase() ?? 'recordings'}',
        live: true,
      ),
      if (query.kind != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.gutter),
          child: QuietAction(
            label: 'Search all recordings',
            onTap: onSearchAll,
          ),
        ),
    ],
  );
}

/// NO RESULTS: says what was looked for and where, and the way out of a filter
/// that may be why.
class _NothingFound extends StatelessWidget {
  const _NothingFound({required this.query, required this.onSearchAll});

  final ArchiveQuery query;
  final VoidCallback onSearchAll;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final where = query.kind?.plural?.toLowerCase() ?? 'recordings';
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        MinuteSpace.xl,
        MinuteSpace.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              'Nothing in your $where matches “${query.text}”.',
              style: MinuteType.reading.copyWith(color: colors.text),
            ),
          ),
          const SizedBox(height: MinuteSpace.sm),
          Text(
            'Search looks at titles, transcripts, summaries, and people and '
            'topics.',
            style: MinuteType.secondary.copyWith(color: colors.mute),
          ),
          if (query.kind != null)
            QuietAction(label: 'Search all recordings', onTap: onSearchAll),
        ],
      ),
    );
  }
}

/// Who or what it is, and how much there is about it.
class _FoundEntryRow extends StatelessWidget {
  const _FoundEntryRow({required this.found, required this.onTap});

  final FoundEntry found;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final facts = [
      found.kind.noun,
      'in ${formatCount(found.recordings, 'recording', 'recordings')}',
      if (found.alias case final alias?) 'also called $alias',
    ];
    return _Target(
      label: [found.name, ...facts].join(', '),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: MinuteSpace.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              found.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: MinuteType.title.copyWith(color: colors.text),
            ),
            const SizedBox(height: MinuteSpace.xs),
            Readings(
              facts,
              style: MinuteType.reading_.copyWith(color: colors.mute),
              elideLast: found.alias != null,
            ),
          ],
        ),
      ),
    );
  }
}

class _FoundRecordingRow extends StatelessWidget {
  const _FoundRecordingRow({required this.found, required this.onOpen});

  final FoundRecording found;
  final OpenRecording onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final recording = found.recording;
    final when = [
      formatDay(recording.startedAt),
      formatDuration(recording.duration),
    ];

    // Held anywhere: the lines under its name are the same recording.
    return RecordingMenu(
      summary: found.summary,
      builder: (context, actions) => Padding(
        padding: const EdgeInsets.symmetric(vertical: MinuteSpace.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Target(
              label: [found.summary.lead, ...when].join(', '),
              onTap: () => onOpen(recording),
              actions: actions,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RecordingLead(found.summary),
                  const SizedBox(height: MinuteSpace.xs),
                  Readings(
                    when,
                    style: MinuteType.reading_.copyWith(color: colors.mute),
                  ),
                ],
              ),
            ),
            for (final excerpt in found.excerpts)
              _ExcerptLine(
                excerpt: excerpt,
                onTap: () => switch (excerpt) {
                  SaidExcerpt(:final segmentId) => onOpen(
                    recording,
                    segmentId: segmentId,
                  ),
                  // Where notes are, also on a phone that opens on the words
                  // because it cannot write a summary.
                  WrittenExcerpt() => onOpen(
                    recording,
                    view: DetailView.summary,
                  ),
                },
              ),
            if (found.more > 0)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: MinuteSpace.gutter,
                  vertical: MinuteSpace.xs,
                ),
                child: Text(
                  '+ ${found.more} more in this recording',
                  style: MinuteType.label.copyWith(color: colors.mute),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Where a line is from, and the line. The words that were searched for are
/// brighter and heavier than the rest: luminance, because hue is for people and
/// states.
class _ExcerptLine extends StatelessWidget {
  const _ExcerptLine({required this.excerpt, required this.onTap});

  final FoundExcerpt excerpt;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final words = excerpt.spans.map((span) => span.text).join();
    return _Target(
      label: '${excerpt.source}, $words',
      onTap: onTap,
      child: Text.rich(
        TextSpan(
          style: MinuteType.secondary.copyWith(color: colors.mute),
          children: [
            TextSpan(
              text: '${excerpt.source.replaceAll(' ', '\u{a0}')}  ',
              style: MinuteType.label.copyWith(color: colors.mute),
            ),
            for (final (:text, :matched) in excerpt.spans)
              TextSpan(
                text: text,
                style: matched
                    ? MinuteType.secondaryStrong.copyWith(color: colors.text)
                    : null,
              ),
          ],
        ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// The whole width of the page, and a finger high however little is in it.
class _Target extends StatelessWidget {
  const _Target({
    required this.label,
    required this.onTap,
    required this.child,
    this.actions = const {},
  });

  final String label;
  final VoidCallback onTap;

  /// What else can be done with it, for a screen reader.
  final Map<CustomSemanticsAction, VoidCallback> actions;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    onTap: onTap,
    customSemanticsActions: actions,
    excludeSemantics: true,
    child: Pressable(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(
          minHeight: MinuteMetrics.touchTarget,
        ),
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsets.symmetric(
          horizontal: MinuteSpace.gutter,
          vertical: MinuteSpace.xs,
        ),
        child: child,
      ),
    ),
  );
}
