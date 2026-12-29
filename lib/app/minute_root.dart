/// What holds the whole app, so that a restore can take it down and put it up
/// again on another archive.
///
/// Everything the app knows hangs from one `ProviderScope`: the database, the
/// models in memory, the queues. A restore removes that scope, waits for the
/// database to be closed, moves the files, and mounts a new scope, which starts
/// the way a launch does. Nothing that read the old archive is left to write to
/// the new one.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/db/database.dart';
import '../core/logging.dart';
import '../features/app_lock/app_lock.dart';
import '../features/app_lock/app_lock_controller.dart';
import '../features/backup/archive_swap.dart';
import '../features/backup/backup_format.dart';
import '../features/backup/ui/restore_screens.dart';
import 'minute_app.dart';

/// Replaces the archive with the one that is staged. [database] is the open one.
///
/// The scope the caller lives in is gone by the time this completes, so there is
/// nothing to do after it.
typedef ArchiveReplacer =
    Future<void> Function({
      required AppDatabase database,
      required BackupManifest restored,
    });

/// Provided by [MinuteRoot], the only thing that outlives the scope.
final archiveReplacerProvider = Provider<ArchiveReplacer>(
  (ref) => throw StateError('there is no MinuteRoot above this scope'),
);

/// What is on screen in place of the app, or null for the app.
sealed class RestoreStage {
  const RestoreStage();
}

/// The files are being moved.
final class RestorePlacing extends RestoreStage {
  const RestorePlacing();
}

final class RestoreDone extends RestoreStage {
  const RestoreDone(this.manifest);

  /// Null when only that it was restored is known.
  final BackupManifest? manifest;
}

/// It did not work, and the archive that was here still is.
final class RestoreUndone extends RestoreStage {
  const RestoreUndone();
}

/// It did not work and could not be undone. Everything is on the disk and
/// nothing may open the database.
final class RestoreStuck extends RestoreStage {
  const RestoreStuck();
}

/// Runs [settle] and says what the app has to start with: the end of a restore
/// that an earlier run began, or null for the app, which is every other launch.
Future<RestoreStage?> settleRestore(
  Future<SwapOutcome> Function() settle,
) async {
  try {
    return switch (await settle()) {
      NothingToSwap() => null,
      ArchiveRestored(:final manifest) => RestoreDone(manifest),
      ArchivePutBack() => const RestoreUndone(),
    };
  } on Object catch (error, stack) {
    logError('restore', 'the archive is not settled', error, stack);
    return const RestoreStuck();
  }
}

class MinuteRoot extends StatefulWidget {
  const MinuteRoot({
    required this.settle,
    required this.replace,
    required this.lock,
    this.initial,
    this.app = const MinuteApp(),
    super.key,
  });

  /// From [settleRestore], at launch.
  final RestoreStage? initial;

  /// Finishes a swap that was begun. The database is not open.
  final Future<SwapOutcome> Function() settle;

  /// Begins the swap and finishes it. The database is not open.
  final Future<SwapOutcome> Function(BackupManifest manifest) replace;

  /// Whether the app may be seen. Here because it outlives a restore: whoever
  /// unlocked before one is still the person holding the phone after it.
  final AppLock lock;

  final Widget app;

  @override
  State<MinuteRoot> createState() => _MinuteRootState();
}

class _MinuteRootState extends State<MinuteRoot> with WidgetsBindingObserver {
  late RestoreStage? _stage = widget.initial;

  /// New for every scope, or Flutter would keep the old one and its container.
  Key _scope = UniqueKey();

  @override
  void initState() {
    super.initState();
    // Before the app underneath does it, which is the order they are asked in
    // about Back.
    final binding = WidgetsBinding.instance..addObserver(this);
    if (binding.lifecycleState case final state?) {
      widget.lock.lifecycleChanged(state);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      widget.lock.lifecycleChanged(state);

  /// Back on the lock's cover would otherwise close the page underneath it.
  @override
  Future<bool> didPopRoute() async {
    if (!widget.lock.isCovered) return false;
    await widget.lock.leave();
    return true;
  }

  Future<void> _replace({
    required AppDatabase database,
    required BackupManifest restored,
  }) async {
    setState(() => _stage = const RestorePlacing());
    // The old scope is unmounted, and its container disposed, by the end of
    // this frame. Everything in it has been told to stop.
    await WidgetsBinding.instance.endOfFrame;
    RestoreStage? ended;
    try {
      // The same close the container began. SQLite deletes its log by name when
      // the last connection goes, so no file may move before that is over.
      await database.close();
      ended = await settleRestore(() => widget.replace(restored));
    } on Object catch (error, stack) {
      logError('restore', 'the database did not close', error, stack);
    }
    // Never begun: this clears it away. Begun: one more try.
    if (ended == null || ended is RestoreStuck) {
      ended = await settleRestore(widget.settle) ?? const RestoreUndone();
    }
    if (mounted) setState(() => _stage = ended);
  }

  Future<void> _tryAgain() async {
    setState(() => _stage = const RestorePlacing());
    final stage = await settleRestore(widget.settle);
    if (mounted) setState(() => _stage = stage);
  }

  void _open() => setState(() {
    _stage = null;
    _scope = UniqueKey();
  });

  @override
  Widget build(BuildContext context) => switch (_stage) {
    null => ProviderScope(
      key: _scope,
      overrides: [
        archiveReplacerProvider.overrideWithValue(_replace),
        appLockProvider.overrideWithValue(widget.lock),
      ],
      child: widget.app,
    ),
    RestorePlacing() => const MinuteApp.withoutArchive(
      RestoreProgressScreen(progress: null),
    ),
    RestoreDone(:final manifest) => MinuteApp.withoutArchive(
      RestoreEndScreen.done(manifest, onContinue: _open),
    ),
    RestoreUndone() => MinuteApp.withoutArchive(
      RestoreEndScreen.undone(onContinue: _open),
    ),
    RestoreStuck() => MinuteApp.withoutArchive(
      RestoreEndScreen.stuck(onContinue: () => unawaited(_tryAgain())),
    ),
  };
}
