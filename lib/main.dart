import 'dart:async';
import 'dart:isolate';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'app/minute_root.dart';
import 'core/logging.dart';
import 'features/app_lock/app_lock_controller.dart';
import 'features/backup/archive_swap.dart';
import 'features/backup/backup_service.dart';
import 'features/capture/background/recording_keep_alive.dart';
import 'features/settings/licences.dart';

void main() {
  // Everything that escapes the widget tree lands here rather than vanishing.
  // In debug the zone rethrows so the error shows up where it happened.
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      // Registers the notification channel the foreground service needs. Cheap,
      // and it must happen before the service is ever started.
      PlatformKeepAlive.configure();
      FlutterError.onError = logFlutterError;
      registerBundledLicences();

      // Before anything can open the database: a restore that was cut short
      // has files left to move, and one of them is the database.
      final launch = await settleRestore(() async {
        return settleArchive(await getApplicationSupportDirectory());
      });
      unawaited(_sweepBackups());
      runApp(
        MinuteRoot(
          initial: launch,
          lock: appLockForThisPhone(),
          settle: () async =>
              settleArchive(await getApplicationSupportDirectory()),
          replace: (manifest) async =>
              replaceArchive(await getApplicationSupportDirectory(), manifest),
        ),
      );
    },
    (error, stack) => logError('app', 'uncaught', error, stack),
  );
}

/// Clears what a backup cut short left in the temporary directory. One of those
/// files is a readable copy of the database.
Future<void> _sweepBackups() async {
  try {
    final temporary = await getTemporaryDirectory();
    await Isolate.run(() => BackupService.sweep(temporary));
  } on Object catch (error) {
    logWarning('backup', 'leftovers were not swept', error);
  }
}
