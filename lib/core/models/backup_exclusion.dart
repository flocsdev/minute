/// Keeps what must not be there out of iCloud backup, which takes everything
/// in Application Support that is not marked.
///
/// Two things need it. Recordings' audio, because Minute sends no audio off
/// the phone (`audio_home.dart`). And the language engine's caches: 788 MB for
/// Gemma 4 E2B on a Galaxy S23, all of it made again by the next load. The
/// model files are marked by the downloader as they arrive
/// (`transfer_engine.dart`).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../logging.dart';
import 'model_catalog.dart';
import 'model_downloader.dart';

class BackupExclusion {
  const BackupExclusion({
    this.channel = const MethodChannel('dev.flocs.minute/backup'),
  });

  final MethodChannel channel;

  /// Marks files and directories, a directory with everything ever put in it.
  ///
  /// Does nothing off iOS, where Android's `allowBackup="false"` already covers
  /// everything. A failure is logged and stops nothing.
  Future<void> exclude(List<String> paths) async {
    if (defaultTargetPlatform != TargetPlatform.iOS || paths.isEmpty) return;
    try {
      await channel.invokeMethod<void>('exclude', paths);
    } on Object catch (error) {
      logWarning('backup', 'not excluded from backup', NoUserText(error));
    }
  }

  /// Run after every load, not once: the mark belongs to the file, and the
  /// engine replaces its files when the model or the engine changes. A failure
  /// never fails the load.
  Future<void> excludeEngineCachesOf(ModelSpec spec) async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      final caches = await ModelDownloader.engineCachesFor(spec);
      await exclude([for (final file in caches) file.path]);
    } on Object catch (error) {
      logWarning(
        'models',
        'engine caches not found to exclude from backup',
        NoUserText(error),
      );
    }
  }
}
