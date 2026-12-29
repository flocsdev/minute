// Framework: Flutter
// Screen: Ask → one kept thread

/// A thread in the history, in the language of the archive's rows: what was
/// asked, the first thing the answer to it says, and what is known about it.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/llm/online_provider.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/readings.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../library/ui/archive_row.dart';
import '../ask_step_words.dart';
import '../ask_threads.dart';
import 'ask_controller.dart';
import 'ask_thread_actions.dart';

class KeptThreadRow extends ConsumerWidget {
  const KeptThreadRow({required this.thread, required this.onDelete, super.key});

  final AskThreadSummary thread;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final controller = ref.read(askControllerProvider.notifier);
    void open() => unawaited(controller.open(thread.id));
    void rename() => unawaited(
      renameThread(
        context,
        controller,
        threadId: thread.id,
        current: thread.title,
      ),
    );

    return Dismissible(
      key: ValueKey('ask-thread-${thread.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onDelete(),
      // The swipe states what it will do before the finger lifts. `alert`,
      // because this is the one thing on the row that destroys something —
      // and the word, because colour alone never carries a state.
      background: ColoredBox(
        color: colors.alert.withValues(alpha: 0.12),
        child: Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(right: MinuteSpace.gutter),
            child: Text(
              'Delete',
              style: MinuteType.bodyStrong.copyWith(color: colors.alert),
            ),
          ),
        ),
      ),
      child: Semantics(
        button: true,
        label: _announcement(),
        excludeSemantics: true,
        // Stated here rather than inherited: excluding the children's
        // semantics also excludes the tap their gesture detector would add.
        onTap: open,
        customSemanticsActions: {
          const CustomSemanticsAction(label: 'Rename'): rename,
          const CustomSemanticsAction(label: 'Delete'): onDelete,
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: () => unawaited(_showSheet(context, rename: rename)),
          child: Pressable(
            onTap: open,
            child: SizedBox(
              width: double.infinity,
              child: ListEntry(
                lead: Text(
                  thread.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: MinuteType.title.copyWith(color: colors.text),
                ),
                gist: thread.gist,
                readings: _MetaLine(thread: thread),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _announcement() => [
    thread.title,
    ?thread.gist,
    formatCount(thread.turnCount, 'question', 'questions'),
    for (final provider in _onlineWritersOf(thread))
      'partly written by '
          '${provider == OnlineProvider.ownServer ? 'another server' : provider.label}',
    if (wasStopped(thread.lastNotice)) 'the last answer was stopped',
    '${formatFullDate(thread.updatedAt)} at '
        '${formatTimeOfDay(thread.updatedAt)}',
  ].join(', ');

  Future<void> _showSheet(
    BuildContext context, {
    required VoidCallback rename,
  }) async {
    final colors = MinuteTheme.colorsOf(context);
    final chosen = await showModalBottomSheet<VoidCallback>(
      context: context,
      backgroundColor: colors.panel,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            MinuteSpace.gutter,
            MinuteSpace.lg,
            MinuteSpace.gutter,
            MinuteSpace.sm,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                thread.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: MinuteType.title.copyWith(color: colors.text),
              ),
              const SizedBox(height: MinuteSpace.sm),
              QuietAction(
                label: 'Rename',
                onTap: () => Navigator.of(context).pop(rename),
              ),
              // DESTRUCTIVE: last, and spaced off the action above it.
              const SizedBox(height: MinuteSpace.sm),
              QuietAction(
                label: 'Delete',
                destructive: true,
                onTap: () => Navigator.of(context).pop(onDelete),
              ),
            ],
          ),
        ),
      ),
    );
    if (context.mounted) chosen?.call();
  }
}

/// The providers that wrote in [thread], in the order Settings has them.
Iterable<OnlineProvider> _onlineWritersOf(AskThreadSummary thread) =>
    OnlineProvider.values.where(thread.onlineWriters.contains);

/// `18:02  3 questions`, and what is out of the ordinary: an answer that was
/// stopped, and one that was written off this phone, which is said before the
/// thread is opened.
class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.thread});

  final AskThreadSummary thread;

  @override
  Widget build(BuildContext context) {
    final style = MinuteType.reading_.copyWith(
      color: MinuteTheme.colorsOf(context).mute,
    );
    final time = formatTimeOfDay(thread.updatedAt);
    // One question is what a thread is; only more of them is worth a word.
    final count = thread.turnCount > 1
        ? formatCount(thread.turnCount, 'question', 'questions')
        : null;
    final tags = [
      if (wasStopped(thread.lastNotice)) 'STOPPED',
      for (final provider in _onlineWritersOf(thread))
        provider == OnlineProvider.ownServer
            ? 'ANOTHER SERVER'
            : provider.label.toUpperCase(),
    ];
    if (tags.isEmpty) return Readings([time, ?count], style: style);

    // On a second line when large text leaves no room for them all on one.
    return Wrap(
      spacing: MinuteSpace.sm,
      runSpacing: MinuteSpace.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(time, style: style),
        for (final tag in tags) Tag(tag),
        if (count != null) Text(count, style: style),
      ],
    );
  }
}
