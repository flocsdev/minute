// Framework: Flutter
// Screen: Ask → header

/// The place's name over the history, and the thread's own name over a thread.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../library/ui/detail_sections.dart';
import 'ask_controller.dart';
import 'ask_thread_actions.dart';

class AskHeader extends ConsumerWidget {
  const AskHeader({
    required this.state,
    required this.onNewQuestion,
    super.key,
  });

  final AskState state;
  final VoidCallback onNewQuestion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (state case AskInThread(
      :final title,
      :final threadId,
      :final titleIsFirstQuestion,
    )) {
      return ScreenHeader.named(
        title: title ?? 'Ask',
        // Nothing below repeats it, so nothing of it is left out here.
        whole: titleIsFirstQuestion,
        onBack: () =>
            unawaited(ref.read(askControllerProvider.notifier).close()),
        trailing: _ThreadMenu(
          threadId: threadId,
          title: title ?? '',
          onNewQuestion: onNewQuestion,
        ),
      );
    }

    final colors = MinuteTheme.colorsOf(context);
    final anyKept = ref.watch(askThreadsProvider).value?.isNotEmpty ?? false;
    return ScreenHeader(
      title: 'Ask',
      trailing: !anyKept
          ? null
          : PopupMenuButton<void>(
              tooltip: 'More',
              color: colors.panel,
              icon: Icon(Icons.more_horiz, color: colors.mute),
              itemBuilder: (context) => [
                PopupMenuItem<void>(
                  height: MinuteMetrics.touchTarget,
                  onTap: () => unawaited(confirmDeleteAllThreads(context, ref)),
                  child: Text(
                    'Delete all threads',
                    style: MinuteType.body.copyWith(color: colors.alert),
                  ),
                ),
              ],
            ),
    );
  }
}

enum _ThreadAction { ask, rename, delete }

/// What can be done with the open thread.
class _ThreadMenu extends ConsumerWidget {
  const _ThreadMenu({
    required this.threadId,
    required this.title,
    required this.onNewQuestion,
  });

  /// Null before the first answer is kept, when there is nothing to rename or
  /// delete yet.
  final int? threadId;
  final String title;
  final VoidCallback onNewQuestion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final threadId = this.threadId;

    return PopupMenuButton<_ThreadAction>(
      tooltip: 'More',
      color: colors.panel,
      icon: Icon(Icons.more_horiz, color: colors.mute),
      onSelected: (action) => unawaited(_do(context, ref, action)),
      itemBuilder: (context) => [
        detailMenuItem(_ThreadAction.ask, 'New question', colors),
        if (threadId != null) ...[
          detailMenuItem(_ThreadAction.rename, 'Rename', colors),
          // DESTRUCTIVE: last. No confirmation — the Undo bar that follows is
          // the safer design, and it names the thread.
          detailMenuItem(
            _ThreadAction.delete,
            'Delete thread',
            colors,
            destructive: true,
          ),
        ],
      ],
    );
  }

  Future<void> _do(
    BuildContext context,
    WidgetRef ref,
    _ThreadAction action,
  ) async {
    final threadId = this.threadId;
    final controller = ref.read(askControllerProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    switch (action) {
      case _ThreadAction.ask:
        onNewQuestion();
      case _ThreadAction.rename when threadId != null:
        await renameThread(
          context,
          controller,
          threadId: threadId,
          current: title,
        );
      case _ThreadAction.delete when threadId != null:
        await deleteThread(messenger, controller, threadId);
      case _ThreadAction.rename || _ThreadAction.delete:
        break;
    }
  }
}
