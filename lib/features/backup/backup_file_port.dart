/// The system picker, for one backup file.
///
/// The import picker's channel and its contract (`audio_files.dart`): the file
/// is copied to `<dest>/<id>/<name>` before the answer, under a `.part` name
/// until it is complete. Only the kind of file differs, and that there is one.
library;

import 'dart:io';

import 'package:flutter/services.dart';

/// What came of choosing a file.
sealed class PickedBackup {
  const PickedBackup();
}

final class BackupPicked extends PickedBackup {
  const BackupPicked(this.file);
  final File file;
}

/// Chosen, and it could not be copied: no room for it, or the app that has it
/// would not hand it over.
final class BackupNotCopied extends PickedBackup {
  const BackupNotCopied();
}

abstract interface class BackupFilePort {
  /// Null when the user backs out.
  Future<PickedBackup?> pickBackup(Directory dest);
}

class PlatformBackupFilePort implements BackupFilePort {
  const PlatformBackupFilePort({
    this.channel = const MethodChannel('dev.flocs.minute/audio_files'),
  });

  final MethodChannel channel;

  @override
  Future<PickedBackup?> pickBackup(Directory dest) async {
    await dest.create(recursive: true);
    final reply = await channel.invokeListMethod<Map<Object?, Object?>>(
      'pickBackup',
      {'destDir': dest.path},
    );
    final first = reply?.firstOrNull;
    if (first == null) return null;
    return switch (first['path']) {
      final String path when first['failed'] != true => BackupPicked(
        File(path),
      ),
      _ => const BackupNotCopied(),
    };
  }
}
