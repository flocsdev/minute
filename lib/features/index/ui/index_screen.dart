// DESIGN BRIEF: someone who remembers a person or a project but not which
// meeting it came up in, and wants everything about it in one place.
// LANGUAGE: instrument · live · candid → a reference section. Segmented list,
// no avatars, and the indexer's own progress stated as a real count rather
// than hidden. The index of a book, not a contacts app.
// Framework: Flutter
// Screen: Archive → People and topics

/// The index: everybody and everything the recordings mention.
///
/// **Job:** see a person, project, or topic across everything.
/// **Hero:** the entry list.
///
/// It fills itself as recordings are made (`IndexService.readOwed`) and reads
/// the older ones while the app is open (`IndexService.catchUp`), so there is
/// nothing to press before it is of use. *Update* reads and writes all that is
/// left now, for somebody who would rather not wait for that.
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
import '../../../shared/widgets/segmented_switch.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../agent/online_route.dart';
import '../../library/recording.dart';
import '../../library/ui/detail_sections.dart';
import '../../settings/device_fit.dart';
import '../../settings/ui/models_screen.dart';
import '../index_service.dart';
import '../index_words.dart';
import 'index_entry_screen.dart';
import 'merge_suggestion_sheet.dart';

class IndexScreen extends ConsumerStatefulWidget {
  const IndexScreen({super.key});

  @override
  ConsumerState<IndexScreen> createState() => _IndexScreenState();
}

class _IndexScreenState extends ConsumerState<IndexScreen> {
  IndexSection _section = IndexSection.people;

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(indexEntriesProvider(_section));

    return Scaffold(
      backgroundColor: MinuteTheme.colorsOf(context).void_,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Masthead(),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                MinuteSpace.gutter,
                0,
                MinuteSpace.gutter,
                MinuteSpace.sm,
              ),
              child: SegmentedSwitch(
                segments: {
                  for (final section in IndexSection.values)
                    section: section.label,
                },
                selected: _section,
                onSelect: (section) => setState(() => _section = section),
              ),
            ),
            Expanded(
              child: CustomScrollView(
                // Each list starts at its top.
                key: ValueKey(_section),
                slivers: [
                  const SliverToBoxAdapter(child: _Progress()),
                  const SliverToBoxAdapter(child: _MergeBanner()),
                  switch (entries) {
                    AsyncData(:final value) when value.isEmpty =>
                      SliverToBoxAdapter(child: _Empty(section: _section)),
                    AsyncData(:final value) => _EntryList(entries: value),
                    AsyncError() => const SliverToBoxAdapter(
                      child: _ReadFailed(),
                    ),
                    _ => const SliverToBoxAdapter(child: _LoadingSkeleton()),
                  },
                  const SliverToBoxAdapter(
                    child: SizedBox(height: MinuteSpace.xxl),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Masthead extends ConsumerWidget {
  const _Masthead();

  /// What goes wrong is said by [_Progress], from the service's own state.
  static Future<void> _update(
    BuildContext context,
    WidgetRef ref,
    IndexService service,
  ) async {
    try {
      // One tap can send the whole archive, and turning Online summaries on was
      // mostly about what is recorded from then on.
      if (await _whoIsSentThem(ref) case final route?) {
        final unread = await ref
            .read(indexRepositoryProvider)
            .unindexedRecordingIds();
        if (!context.mounted) return;
        if (unread.isNotEmpty &&
            await _confirmSending(context, route, unread.length) != true) {
          return;
        }
      }
      await service.run();
    } on Object catch (error, stack) {
      logError('index', 'could not update', error, stack);
    }
  }

  /// Once it is known: before the settings and the key have been read, the
  /// answer is nobody, and that would send them without asking.
  static Future<OnlineRoute?> _whoIsSentThem(WidgetRef ref) async {
    try {
      final preferences = await ref.read(preferencesProvider.future);
      if (!preferences.onlineSummaries) return null;
      await ref.read(settledOnlineSetupProvider.future);
    } on Object {
      // Then nothing can be sent either (`findOnlineWriterProvider`).
      return null;
    }
    return ref.read(onlineSummaryRouteProvider);
  }

  static Future<bool?> _confirmSending(
    BuildContext context,
    OnlineRoute route,
    int count,
  ) => showDialog<bool>(
    context: context,
    builder: (context) {
      final colors = MinuteTheme.colorsOf(context);
      final body = MinuteType.secondary.copyWith(color: colors.mute);
      final recordings = formatCount(count, 'recording', 'recordings');
      return AlertDialog(
        backgroundColor: colors.panel,
        scrollable: true,
        title: Text(
          'Send $recordings to ${route.recipient}?',
          style: MinuteType.body.copyWith(color: colors.text),
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                count == 1
                    ? 'It has not been read for people and topics yet.'
                    : 'They have not been read for people and topics yet.',
                '${count == 1 ? 'Its whole transcript' : 'The whole transcript '
                          'of each'} is sent to ${route.recipientAndHost}, '
                    'with $sentWithTranscript. Audio never is.',
              ].join(' '),
              style: body,
            ),
            if (route.caveats.isNotEmpty) ...[
              const SizedBox(height: MinuteSpace.md),
              Text(route.caveats.join(' '), style: body),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('Cancel', style: TextStyle(color: colors.mute)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              'Send',
              semanticsLabel: 'Send $recordings to ${route.recipient}',
              style: TextStyle(color: colors.bright),
            ),
          ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(indexServiceProvider).value;
    final ready = ref.watch(summaryReadinessProvider) == LlmReadiness.ready;
    final busy = ref.watch(indexStateProvider).value?.mustBeWaitedFor ?? false;
    final waiting = ref.watch(indexWaitProvider) != null;
    // Held for the tap, which asks it who is sent what.
    ref.watch(onlineSummaryRouteProvider);

    return ScreenHeader(
      title: 'People and topics',
      onBack: () => Navigator.of(context).maybePop(),
      trailing: service == null || !ready || busy
          ? null
          : InlineAction(
              label: 'Update',
              semanticLabel: 'Update people and topics',
              endPadding: MinuteSpace.md,
              onTap: waiting
                  ? null
                  : () => unawaited(_update(context, ref, service)),
            ),
    );
  }
}

/// What the index is doing, why it is not, or how its last update ended.
/// Nothing at all while there is nothing to say.
class _Progress extends ConsumerWidget {
  const _Progress();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(indexStateProvider).value;
    final wait = ref.watch(indexWaitProvider);
    final ready = ref.watch(summaryReadinessProvider) == LlmReadiness.ready;
    final colors = MinuteTheme.colorsOf(context);

    final Widget said;
    if (state != null && state.isRunning) {
      said = _Building(state: state);
    } else if (ready && wait != null) {
      said = Text(
        'Update is available ${wait.until}.',
        style: MinuteType.secondary.copyWith(color: colors.mute),
      );
    } else if (state?.failure case final failure?) {
      final stopped = failure.kind == FailureKind.cancelled;
      said = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeading(
            label: 'UPDATE',
            state: stopped ? 'STOPPED' : 'FAILED',
            tone: stopped ? null : colors.alert,
          ),
          const SizedBox(height: MinuteSpace.sm),
          Text(
            failure.message,
            style: MinuteType.reading.copyWith(color: colors.text),
          ),
        ],
      );
    } else {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: MinuteSpace.gutter,
        vertical: MinuteSpace.sm,
      ),
      child: said,
    );
  }
}

/// BUILDING STATE: `writing 4 of 11 people`.
///
/// A determinate meter, because the count is real — the reading pass finishes
/// before any prose is written, so the denominator is known rather than
/// estimated. Showing it is *candid*: this is the one screen whose content the
/// machine authors wholesale, and a user watching it build is a user who
/// understands where the entries came from.
class _Building extends StatelessWidget {
  const _Building({required this.state});

  final IndexState state;

  @override
  Widget build(BuildContext context) {
    final IndexState(:done, :total, :unit) = state;
    final label = switch (state) {
      IndexState(loading: true) => 'loading the model',
      IndexState(phase: IndexPhase.reading) when total > 0 =>
        'reading $done of $total ${total == 1 ? 'recording' : 'recordings'}',
      IndexState(phase: IndexPhase.reading) => 'reading your recordings',
      _ when unit != null => 'writing $done of $total ${unit.plural}',
      _ => 'writing',
    };

    return Panel(
      padding: const EdgeInsets.all(MinuteSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // On a second line when large text leaves no room beside the tag.
          Wrap(
            spacing: MinuteSpace.sm,
            runSpacing: MinuteSpace.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Tag(state.catchingUp ? 'CATCHING UP' : 'UPDATING'),
              Text(
                label,
                style: MinuteType.reading_.copyWith(
                  color: MinuteTheme.colorsOf(context).mute,
                ),
              ),
            ],
          ),
          const SizedBox(height: MinuteSpace.md),
          WorkMeter(fraction: total == 0 ? 0 : done / total),
        ],
      ),
    );
  }
}

/// MERGE SUGGESTION: the count, and a way in. Never a silent merge.
class _MergeBanner extends ConsumerWidget {
  const _MergeBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(pendingSuggestionCountProvider).value ?? 0;
    if (count == 0) return const SizedBox.shrink();

    final colors = MinuteTheme.colorsOf(context);
    final label = count == 1
        ? '1 name to check'
        : '$count names to check';

    void open() => unawaited(showMergeSuggestionSheet(context));
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: open,
      child: Pressable(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: MinuteSpace.gutter,
            vertical: MinuteSpace.md,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: MinuteType.body.copyWith(color: colors.text),
                ),
              ),
              Icon(Icons.chevron_right, size: 20, color: colors.mute),
            ],
          ),
        ),
      ),
    );
  }
}

/// EMPTY STATE: says how it fills, and when it cannot, why and what to do about
/// it. An index nobody has earned yet is not a failure.
class _Empty extends ConsumerWidget {
  const _Empty({required this.section});

  final IndexSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasOthers = ref.watch(indexHasEntriesProvider);
    if (!hasOthers.hasValue) return const SizedBox.shrink();
    if (hasOthers.requireValue) {
      return _EmptyText('No ${section.label.toLowerCase()} yet.');
    }

    void openModels() => unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) =>
              const ModelsScreen(initialFilter: ModelFilter.language),
        ),
      ),
    );

    return switch (ref.watch(summaryReadinessProvider)) {
      // Not known yet, and any of the others could be false.
      LlmReadiness.checking => const SizedBox.shrink(),
      LlmReadiness.unsupportedDevice => const _EmptyText(
        summariesDoNotFit,
        detail:
            'People and topics are found by the same model. '
            '$worksWithoutSummaries',
      ),
      LlmReadiness.notDownloaded => _EmptyText(
        'Summaries need a model that is not on this phone yet.',
        detail: 'People and topics are found by the same model.',
        action: ActionButton(label: 'Open Models', onTap: openModels),
      ),
      LlmReadiness.unsupportedModel => _EmptyText(
        "This version of Minute can't read the downloaded model.",
        detail: 'Choose another model, or update the app.',
        action: ActionButton(label: 'Open Models', onTap: openModels),
      ),
      // What it is waiting for, when it is, is said above ([_Progress]).
      LlmReadiness.ready => const _EmptyText(
        'People and topics from your recordings appear here as you record.',
      ),
    };
  }
}

class _EmptyText extends StatelessWidget {
  const _EmptyText(this.headline, {this.detail, this.action});

  final String headline;
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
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
          Text(
            headline,
            style: MinuteType.reading.copyWith(color: colors.text),
          ),
          if (detail case final detail?) ...[
            const SizedBox(height: MinuteSpace.sm),
            Text(
              detail,
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
          ],
          if (action case final action?) ...[
            const SizedBox(height: MinuteSpace.lg),
            action,
          ],
        ],
      ),
    );
  }
}

class _EntryList extends StatelessWidget {
  const _EntryList({required this.entries});

  final List<WikiEntry> entries;

  @override
  Widget build(BuildContext context) => SliverList.separated(
    // builder, not a mapped Column: an archive of 400 people has to scroll
    // without building 400 rows.
    itemCount: entries.length,
    // Spacing, not a rule between every row: a separator that appears between
    // all things says nothing about any of them.
    separatorBuilder: (_, _) => const SizedBox(height: MinuteSpace.xs),
    itemBuilder: (context, position) => _EntryRow(
      // Its own, so that one read in above it does not make them all enter
      // again.
      key: ValueKey(entries[position].id),
      entry: entries[position],
      position: position,
    ),
  );
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.position, super.key});

  final WikiEntry entry;
  final int position;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final summary = entry.summary ?? '';
    void open() => unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => IndexEntryScreen(entryId: entry.id),
        ),
      ),
    );

    return RevealOnEnter(
      index: position,
      child: Semantics(
        button: true,
        // One merged announcement. A row read as three separate nodes makes
        // the list unusable with a screen reader.
        label: summary.isEmpty
            ? entry.canonicalName
            : '${entry.canonicalName}. $summary',
        excludeSemantics: true,
        onTap: open,
        child: Pressable(
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: MinuteSpace.gutter,
              vertical: MinuteSpace.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  entry.canonicalName,
                  style: MinuteType.title.copyWith(color: colors.text),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (summary.isNotEmpty) ...[
                  const SizedBox(height: MinuteSpace.xs),
                  Text(
                    summary,
                    style: MinuteType.secondary.copyWith(color: colors.mute),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// LOADING: the row rhythm, not a centered spinner.
class _LoadingSkeleton extends StatelessWidget {
  const _LoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < 3; i++) ...[
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: MinuteSpace.gutter,
              vertical: MinuteSpace.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(height: 14, width: 160, color: colors.line),
                const SizedBox(height: MinuteSpace.xs),
                Container(height: 12, width: 220, color: colors.line),
              ],
            ),
          ),
          const Rule.inset(),
        ],
      ],
    );
  }
}

class _ReadFailed extends StatelessWidget {
  const _ReadFailed();

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.all(MinuteSpace.gutter),
      child: Text(
        "Couldn't read the index. Your recordings are unaffected.",
        style: MinuteType.reading.copyWith(color: colors.text),
      ),
    );
  }
}
