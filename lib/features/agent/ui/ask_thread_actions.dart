// Framework: Flutter
// Screen: Ask → renaming and deleting what is kept

/// What can be done to a kept thread, from its row and from inside it.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/logging.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/undo_bar.dart';
import '../ask_threads.dart';
import 'ask_controller.dart';

/// Deletes a thread and offers the way back, in a bar that names what went.
///
/// False when it could not be deleted, which has been said then too.
Future<bool> deleteThread(
  ScaffoldMessengerState messenger,
  AskController controller,
  int threadId, {
  VoidCallback? onRestored,
}) async {
  final AskThreadSnapshot? snapshot;
  try {
    snapshot = await controller.delete(threadId);
  } on Object catch (error) {
    logWarning('ask', 'could not delete thread $threadId', error);
    messenger.showSnackBar(
      const SnackBar(content: Text("Couldn't delete it. Try again.")),
    );
    return false;
  }
  // Gone already.
  if (snapshot == null) return true;
  final deleted = snapshot;
  unawaited(MinuteHaptics.destructiveConfirmed());
  showUndoBar(
    messenger,
    said: 'Deleted “${deleted.title}”',
    failed: "Couldn't bring the question back.",
    undo: () async {
      await controller.restore(deleted);
      onRestored?.call();
    },
  );
  return true;
}

/// Asks for a name and gives it to the thread.
Future<void> renameThread(
  BuildContext context,
  AskController controller, {
  required int threadId,
  required String current,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final name = await showDialog<String>(
    context: context,
    builder: (context) => _RenameDialog(current: current),
  );
  if (name == null || name.isEmpty) return;
  try {
    await controller.renameThread(threadId, name);
  } on Object catch (error) {
    logWarning('ask', 'could not rename thread $threadId', error);
    messenger.showSnackBar(
      const SnackBar(content: Text("Couldn't rename it. Try again.")),
    );
  }
}

/// Owns its text controller, so the controller outlives the dialog's exit
/// animation — disposing it when the future completes would pull it out from
/// under a field that is still on screen.
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.current});

  final String current;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _controller = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return AlertDialog(
      backgroundColor: colors.panel,
      title: Text(
        'Rename',
        style: MinuteType.body.copyWith(color: colors.text),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 3,
        minLines: 1,
        textInputAction: TextInputAction.done,
        style: MinuteType.reading.copyWith(color: colors.text),
        onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Cancel', style: TextStyle(color: colors.mute)),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text('Save', style: TextStyle(color: colors.bright)),
        ),
      ],
    );
  }
}

/// Deleting every thread: confirmed, because there is no row to undo onto.
Future<void> confirmDeleteAllThreads(
  BuildContext context,
  WidgetRef ref,
) async {
  final count = ref.read(askThreadsProvider).value?.length ?? 0;
  if (count == 0) return;
  final messenger = ScaffoldMessenger.of(context);
  final controller = ref.read(askControllerProvider.notifier);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      final colors = MinuteTheme.colorsOf(context);
      return AlertDialog(
        backgroundColor: colors.panel,
        // Names the object and the count. "Are you sure?" is the confirmation
        // people learn to dismiss without reading.
        title: Text(
          count == 1
              ? 'Delete the one kept question?'
              : 'Delete all $count kept threads?',
          style: MinuteType.body.copyWith(color: colors.text),
        ),
        content: Text(
          'Every question and answer here goes. Your recordings are not '
          'touched.',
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
            child: Text('Delete all', style: TextStyle(color: colors.alert)),
          ),
        ],
      );
    },
  );
  if (confirmed != true) return;
  try {
    await controller.deleteAll();
  } on Object catch (error) {
    logWarning('ask', 'could not delete every thread', error);
    messenger.showSnackBar(
      const SnackBar(content: Text("Couldn't delete them. Try again.")),
    );
  }
}
