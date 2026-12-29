/// Restoring a backup, from wherever it is asked for: Settings, or the first run
/// on a new phone.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../backup_controller.dart';
import 'backup_sheets.dart';
import 'restore_screens.dart';

/// Pick, unlock, look, agree. Backing out of any of them leaves nothing.
Future<void> restoreFromBackup(BuildContext context) async {
  // Not a `ref`, which ends with its widget: a screen that went away meanwhile
  // still has a copied file to give up.
  final container = ProviderScope.containerOf(context, listen: false);
  final controller = container.read(backupControllerProvider.notifier);
  BackupState state() => container.read(backupControllerProvider);

  await controller.pick();
  if (state() is! RestoreLocked) return;
  if (!context.mounted) return controller.abandon();
  await askForPassphrase(context);
  final opened = state();
  if (opened is! RestoreOpened || !context.mounted) return controller.abandon();
  if (await confirmRestore(context, opened)) {
    await controller.restore();
  } else {
    await controller.abandon();
  }
}

/// [child], until a restore runs and takes the whole screen.
class RestoreCover extends ConsumerWidget {
  const RestoreCover({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(backupControllerProvider);
    if (state is! RestoreRunning) return child;
    return PopScope(
      canPop: false,
      child: RestoreProgressScreen(
        progress: state.progress,
        onCancel: ref.read(backupControllerProvider.notifier).cancel,
      ),
    );
  }
}
