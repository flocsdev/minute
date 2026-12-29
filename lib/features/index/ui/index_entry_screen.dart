// DESIGN BRIEF: everything the archive knows about one subject, with every
// claim traceable back to the moment someone said it.
// LANGUAGE: instrument · live · candid → a reference page. Generated prose
// is tagged, its sources are listed, and staleness is stated.

// Framework: Flutter
// Screen: Index entry

/// One person, project or topic across the whole archive.
///
/// **Job:** say who or what this is, and lead to where it was said.
/// **Hero:** the summary's prose, or the recordings while there is none.
///
/// Laid out as a recording is, and what a model wrote is marked as it is there:
/// one idea, drawn one way, so a reader learns "a model wrote this" once rather
/// than per screen. When it is written is decided in `entry_prose.dart`.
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
import '../../../shared/widgets/readings.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../library/recording.dart';
import '../../library/ui/detail_sections.dart';
import '../../library/ui/minute_detail_screen.dart';
import '../../library/ui/selectable_lines.dart';
import '../../library/ui/summary_view.dart';
import '../entry_prose.dart';
import '../index_repository.dart';
import '../index_words.dart';

/// The Edge state: a person in 400 recordings shows the 50 most recent, then
/// offers the rest rather than building all of them.
const int _initialMentions = 50;

class IndexEntryScreen extends ConsumerStatefulWidget {
  const IndexEntryScreen({required this.entryId, super.key});

  final int entryId;

  @override
  ConsumerState<IndexEntryScreen> createState() => _IndexEntryScreenState();
}

class _IndexEntryScreenState extends ConsumerState<IndexEntryScreen> {
  bool _showAll = false;

  /// The entry as it last was with something in it.
  IndexEntryDetail? _known;
  bool _leaving = false;

  Future<void> _export() async {
    final result = await ref
        .read(exportServiceProvider)
        .exportWikiEntry(widget.entryId);
    if (result case Err(:final failure) when mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  /// The last recording that mentions it was deleted, from the page this one
  /// opened. There is nothing left to come back to, so the way back goes on to
  /// where the entry was opened from.
  void _leave() {
    if (_leaving) return;
    _leaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final detail = ref.watch(indexEntryDetailProvider(widget.entryId));

    final now = detail.value;
    if (now != null && now.mentions.isNotEmpty) {
      _known = now;
    } else if (detail.hasValue &&
        _known != null &&
        (ModalRoute.isCurrentOf(context) ?? false)) {
      _leave();
    }
    final shown = _known ?? now;

    return Scaffold(
      backgroundColor: colors.void_,
      appBar: AppBar(
        backgroundColor: colors.void_,
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back, size: 22),
          color: colors.text,
          tooltip: 'Back',
        ),
        actions: [
          if (shown != null)
            IconButton(
              onPressed: () => unawaited(_export()),
              iconSize: 22,
              color: colors.mute,
              constraints: const BoxConstraints(
                minWidth: MinuteMetrics.touchTarget,
                minHeight: MinuteMetrics.touchTarget,
              ),
              tooltip: 'Export as Markdown',
              icon: const Icon(Icons.ios_share),
            ),
          const SizedBox(width: MinuteSpace.xs),
        ],
      ),
      body: SafeArea(
        top: false,
        child: switch (detail) {
          _ when shown != null => _Body(
            detail: shown,
            showAll: _showAll,
            onShowAll: () => setState(() => _showAll = true),
          ),
          AsyncError() => const _Missing(
            "This entry couldn't be read. Your recordings are unaffected.",
          ),
          AsyncData() => const _Missing(
            'This entry is no longer in the index. It may have been merged '
            'into another one.',
          ),
          _ => const SizedBox.shrink(),
        },
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.detail,
    required this.showAll,
    required this.onShowAll,
  });

  final IndexEntryDetail detail;
  final bool showAll;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final all = detail.mentions;
    final mentions = showAll ? all : all.take(_initialMentions).toList();

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _Masthead(detail: detail)),
        SliverToBoxAdapter(child: _ProseSection(detail: detail)),
        if (mentions.isNotEmpty) ...[
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                MinuteSpace.gutter,
                MinuteSpace.lg,
                MinuteSpace.gutter,
                MinuteSpace.xs,
              ),
              child: SectionHeading(label: 'MENTIONED IN'),
            ),
          ),
          SliverList.builder(
            itemCount: mentions.length,
            itemBuilder: (context, index) =>
                _MentionRow(mention: mentions[index]),
          ),
          if (mentions.length < all.length)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: MinuteSpace.gutter,
                ),
                child: QuietAction(
                  label: 'Show all ${all.length}',
                  onTap: onShowAll,
                ),
              ),
            ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: MinuteSpace.xxl)),
      ],
    );
  }
}

/// The name, the other names, and what there is of it.
class _Masthead extends StatelessWidget {
  const _Masthead({required this.detail});

  final IndexEntryDetail detail;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final entry = detail.entry;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        0,
        MinuteSpace.gutter,
        MinuteSpace.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.4,
              child: Text(
                entry.canonicalName,
                style: MinuteType.display.copyWith(color: colors.text),
              ),
            ),
          ),
          const SizedBox(height: MinuteSpace.sm),
          Readings(
            [
              entry.kind.noun,
              if (detail.recordingCount > 0)
                'in ${formatCount(
                  detail.recordingCount,
                  'recording',
                  'recordings',
                )}',
              // The date of the earliest *mention*, not of the row: an entry
              // written today from a March recording was not first seen today.
              if (detail.firstSeenAt case final first?
                  when detail.recordingCount > 1)
                'first ${formatDay(first)}',
            ],
            style: MinuteType.reading_.copyWith(color: colors.mute),
          ),
          if (detail.aliases.isNotEmpty) ...[
            const SizedBox(height: MinuteSpace.xs),
            Text(
              'Also called ${detail.aliases.join(', ')}',
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
          ],
        ],
      ),
    );
  }
}

/// What a model wrote about it, what is happening to that, or why there is
/// none.
///
/// The rules of a recording's `SummarySection` hold here: a working word only
/// while there is a job, the old prose until there is new, and never an empty
/// tagged panel.
class _ProseSection extends ConsumerWidget {
  const _ProseSection({required this.detail});

  final IndexEntryDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prose = ref.watch(entryProseProvider(detail.entry.id));
    final readiness = ref.watch(llmReadinessProvider);
    void retry() =>
        ref.read(entryProseProvider(detail.entry.id).notifier).rewrite();

    final status = detail.hasProse
        ? _overProse(context, prose, readiness, retry)
        : _inPlaceOfProse(prose, readiness, retry);
    final stateKey = switch (prose) {
      ProseWriting(:final step) => 'writing-${step.name}',
      final other => other.runtimeType,
    };

    return StateFade(
      stateKey: (detail.hasProse, stateKey),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (status != null)
            Padding(
              padding: detail.hasProse
                  ? const EdgeInsets.fromLTRB(
                      MinuteSpace.gutter,
                      MinuteSpace.lg,
                      MinuteSpace.gutter,
                      0,
                    )
                  : detailSectionPadding,
              child: status,
            ),
          if (detail.hasProse) _ProseBlock(entry: detail.entry),
        ],
      ),
    );
  }

  /// The line over prose that is there, or null when it is simply current.
  Widget? _overProse(
    BuildContext context,
    EntryProse prose,
    LlmReadiness readiness,
    VoidCallback retry,
  ) => switch (prose) {
    ProseWaiting(:final wait) => SummaryNote(
      state: wait.state,
      detail:
          '${_unwritten(detail.newMentionCount)}. It is rewritten '
          '${wait.until}.',
    ),
    ProseWriting(:final step) => _WritingNote(
      state: step.state(rewriting: true),
      detail: 'The current summary stays until the new one is ready.',
    ),
    ProseFailed(:final reason) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SummaryNote(
          state: 'NOT REWRITTEN',
          failed: true,
          headline: reason,
          detail: 'The summary below is the one from before.',
        ),
        QuietAction(label: 'Try again', onTap: retry),
      ],
    ),
    ProseUnknown() || ProseSettled() when detail.isStale => _StaleLine(
      count: detail.newMentionCount,
      onUpdate: prose is ProseSettled && readiness == LlmReadiness.ready
          ? () => unawaited(_update(context, retry))
          : null,
    ),
    ProseUnknown() || ProseSettled() => null,
  };

  Widget? _inPlaceOfProse(
    EntryProse prose,
    LlmReadiness readiness,
    VoidCallback retry,
  ) => switch (prose) {
    ProseWaiting(:final wait) => SummaryNote(
      state: wait.state,
      detail: 'It is written ${wait.until}.',
    ),
    ProseWriting(:final step) => _WritingNote(
      state: step.state(rewriting: false),
      detail: detail.recordingCount == 1
          ? 'The recording it is drawn from is below.'
          : 'The recordings it is drawn from are below.',
    ),
    ProseFailed(:final reason) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SummaryNote(state: 'FAILED', failed: true, headline: reason),
        const SizedBox(height: MinuteSpace.md),
        ActionButton(label: 'Try again', onTap: retry),
      ],
    ),
    // The heading holds the place, so nothing jumps when the answer lands.
    ProseUnknown() => const SectionHeading(label: 'SUMMARY'),
    ProseSettled() => switch (readiness) {
      LlmReadiness.checking || LlmReadiness.ready => null,
      _ => NoSummaryModel(readiness: readiness),
    },
  };

  static String _unwritten(int count) => count == 1
      ? '1 new mention since this was written'
      : '$count new mentions since this was written';

  /// Rewriting a hand-written entry destroys somebody's words, so it is never
  /// something a tap does on its own.
  Future<void> _update(BuildContext context, VoidCallback rewrite) async {
    if (!detail.entry.autoGenerated) {
      final confirmed = await _confirmRewrite(context);
      if (confirmed != true || !context.mounted) return;
    }
    rewrite();
  }

  Future<bool?> _confirmRewrite(BuildContext context) => showDialog<bool>(
    context: context,
    builder: (context) {
      final colors = MinuteTheme.colorsOf(context);
      return AlertDialog(
        backgroundColor: colors.panel,
        title: Text(
          'Rewrite this entry?',
          style: MinuteType.body.copyWith(color: colors.text),
        ),
        content: Text(
          'This entry was edited by hand. Rewriting replaces your words with '
          "what the model writes. This can't be undone.",
          style: MinuteType.secondary.copyWith(color: colors.mute),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('Keep mine', style: TextStyle(color: colors.mute)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Rewrite', style: TextStyle(color: colors.alert)),
          ),
        ],
      );
    },
  );
}

/// SUMMARY  WRITING, and what can be read meanwhile.
class _WritingNote extends StatelessWidget {
  const _WritingNote({required this.state, required this.detail});

  final String state;
  final String detail;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SectionHeading(label: 'SUMMARY', state: state),
      const SizedBox(height: MinuteSpace.sm),
      // One pass, and no telling how long: the short mark.
      const JobMeter(),
      const SizedBox(height: MinuteSpace.sm),
      Text(
        detail,
        style: MinuteType.secondary.copyWith(
          color: MinuteTheme.colorsOf(context).mute,
        ),
      ),
    ],
  );
}

/// STALE STATE: a count, not a hedge. For prose that is not rewritten by
/// itself: somebody's own, or on a phone that cannot write any.
class _StaleLine extends StatelessWidget {
  const _StaleLine({required this.count, required this.onUpdate});

  final int count;
  final VoidCallback? onUpdate;

  @override
  Widget build(BuildContext context) {
    final onUpdate = this.onUpdate;
    return Row(
      children: [
        Expanded(
          child: Text(
            _ProseSection._unwritten(count),
            style: MinuteType.secondary.copyWith(
              color: MinuteTheme.colorsOf(context).text,
            ),
          ),
        ),
        if (onUpdate != null)
          InlineAction(
            label: 'Update',
            semanticLabel: 'Update this summary',
            endPadding: 0,
            onTap: onUpdate,
          ),
      ],
    );
  }
}

/// SUMMARY: a sentence, what the notes say, and at the foot where it was
/// written and when.
class _ProseBlock extends StatelessWidget {
  const _ProseBlock({required this.entry});

  final WikiEntry entry;

  /// The model writes its list with dashes, and the page draws a mark.
  static final _dash = RegExp(r'^[-•*]\s+');

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final reading = MinuteType.reading.copyWith(color: colors.text);
    final summary = (entry.summary ?? '').trim();
    final lines = [
      for (final line in entry.body.split('\n'))
        if (line.trim() case final line when line.isNotEmpty) line,
    ];
    final by = entry.isGenerated
        ? 'Written on this device'
        : 'Written by hand';

    return Padding(
      padding: detailSectionPadding,
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Tag('SUMMARY'),
            const SizedBox(height: MinuteSpace.md),
            SelectableLines(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (summary.isNotEmpty) Text(summary, style: reading),
                  if (summary.isNotEmpty && lines.isNotEmpty)
                    const SizedBox(height: MinuteSpace.sm),
                  for (final line in lines)
                    Padding(
                      padding: const EdgeInsets.only(top: MinuteSpace.xs),
                      child: _dash.hasMatch(line)
                          ? ReadingItem(line.replaceFirst(_dash, ''))
                          : Text(line, style: reading),
                    ),
                ],
              ),
            ),
            const SizedBox(height: MinuteSpace.lg),
            Readings(
              [by, 'updated ${formatDay(entry.updatedAt)}'],
              style: MinuteType.label.copyWith(color: colors.mute),
            ),
          ],
        ),
      ),
    );
  }
}

/// One backlink. Tapping opens the transcript at the moment.
class _MentionRow extends ConsumerWidget {
  const _MentionRow({required this.mention});

  final WikiMention mention;

  /// Reads the recording, then pushes.
  ///
  /// `MinuteDetailScreen` takes the whole `Recording` rather than an id, so
  /// the read happens here on tap instead of eagerly for all fifty rows — the
  /// screen would otherwise fetch fifty recordings to render fifty titles it
  /// already has on the link.
  Future<void> _open(BuildContext context, WidgetRef ref, int id) async {
    final Recording? recording;
    try {
      recording = await ref.read(recordingRepositoryProvider).byId(id);
    } on Object catch (error, stack) {
      logError('index', 'could not open a mention', error, stack);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't open the recording.")),
        );
      }
      return;
    }
    if (recording == null || !context.mounted) return;
    final opened = recording;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MinuteDetailScreen(
          recording: opened,
          focusSegmentId: mention.segmentId,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final day = formatDay(mention.occurredAt);
    final onTap = switch (mention.recordingId) {
      final id? => () => unawaited(_open(context, ref, id)),
      null => null,
    };

    // Deliberately not staggered. `docs/design/00-system.md` scopes Reveal to
    // the archive list and the agent's tool cards; this is neither.
    return Semantics(
      button: onTap != null,
      // One merged announcement — title, date and quote as a sentence.
      label: '${mention.recordingTitle}, $day. ${mention.excerpt}',
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: MinuteSpace.gutter,
            vertical: MinuteSpace.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                mention.recordingTitle,
                style: MinuteType.title.copyWith(color: colors.text),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: MinuteSpace.xs),
              Text(
                day,
                style: MinuteType.reading_.copyWith(color: colors.mute),
              ),
              if (mention.excerpt.isNotEmpty) ...[
                const SizedBox(height: MinuteSpace.xs),
                Text(
                  mention.excerpt,
                  style: MinuteType.secondary.copyWith(color: colors.mute),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Missing extends StatelessWidget {
  const _Missing(this.what);

  final String what;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(MinuteSpace.gutter),
    child: Text(
      what,
      style: MinuteType.reading.copyWith(
        color: MinuteTheme.colorsOf(context).text,
      ),
    ),
  );
}
