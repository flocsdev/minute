/// Where a finished backup goes.
///
/// Android can be asked for a place before there is a backup, so backing out
/// costs nothing, and the app writes there itself, so it knows that the whole
/// file arrived. iOS gets the share sheet, whose *Save to Files* does the same
/// job at the end.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/logging.dart';
import 'backup_format.dart';
import 'backup_job.dart';

/// Where the backup is now, as far as anyone can tell.
class SavedBackup {
  const SavedBackup({this.name, this.onThisPhone = false});

  /// What the file is called there. Null when nobody said, and then it is not
  /// known to have arrived either: the share sheet took it.
  final String? name;

  /// Whether losing the phone loses the backup.
  final bool onThisPhone;
}

abstract interface class BackupOutlet {
  /// Asks where to keep a file called [name]. Null when the user backs out.
  Future<BackupPlace?> choose(String name);
}

abstract interface class BackupPlace {
  /// Whether what is kept there takes room on this phone.
  bool get onThisPhone;

  /// Puts all of [file] there. Null when the user kept it nowhere after all.
  Future<SavedBackup?> keep(
    File file, {
    void Function(int bytes)? onProgress,
    CancelSignal? cancel,
  });

  /// Removes what was begun and is no backup. False when it is still there.
  Future<bool> discard();
}

/// The share sheet, which is asked at the end.
class ShareSheetOutlet implements BackupOutlet {
  const ShareSheetOutlet();

  @override
  Future<BackupPlace?> choose(String name) async => const _ShareSheet();
}

class _ShareSheet implements BackupPlace {
  const _ShareSheet();

  /// It may be, and nobody says.
  @override
  bool get onThisPhone => false;

  @override
  Future<SavedBackup?> keep(
    File file, {
    void Function(int bytes)? onProgress,
    CancelSignal? cancel,
  }) async {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/octet-stream')],
      ),
    );
    return result.status == ShareResultStatus.dismissed
        ? null
        : const SavedBackup();
  }

  @override
  Future<bool> discard() async => true;
}

/// Android's own *Save to* screen (`BackupFiles.kt`).
class DocumentOutlet implements BackupOutlet {
  const DocumentOutlet({
    this.channel = const MethodChannel('dev.flocs.minute/backup_files'),
  });

  final MethodChannel channel;

  @override
  Future<BackupPlace?> choose(String name) async {
    final reply = await channel.invokeMapMethod<String, Object?>('create', {
      'name': name,
    });
    return switch (reply) {
      null => null,
      {'uri': final String uri} => _Document(
        channel,
        uri,
        name: reply['name'] as String? ?? name,
        onThisPhone: reply['onThisPhone'] == true,
      ),
      _ => throw const BackupException(BackupProblem.notKept, 'no document'),
    };
  }
}

class _Document implements BackupPlace {
  const _Document(
    this._channel,
    this._uri, {
    required this._name,
    required this.onThisPhone,
  });

  final MethodChannel _channel;
  final String _uri;
  final String _name;

  @override
  final bool onThisPhone;

  @override
  Future<SavedBackup?> keep(
    File file, {
    void Function(int bytes)? onProgress,
    CancelSignal? cancel,
  }) async {
    if (cancel?.isRequested ?? false) {
      throw const BackupException(BackupProblem.cancelled);
    }
    _channel.setMethodCallHandler((call) async {
      if ((call.method, call.arguments) case ('written', final int bytes)) {
        onProgress?.call(bytes);
      }
    });
    var writing = true;
    unawaited(
      cancel?.requested.then((_) async {
        if (!writing) return;
        try {
          await _channel.invokeMethod<void>('cancel');
        } on PlatformException catch (error) {
          // It goes on to the end, and is a whole backup then.
          logWarning('backup', 'writing could not be stopped', error);
        }
      }),
    );
    try {
      final name = await _channel.invokeMethod<String>('write', {
        'uri': _uri,
        'path': file.path,
      });
      return SavedBackup(name: name ?? _name, onThisPhone: onThisPhone);
    } on PlatformException catch (error) {
      throw BackupException(switch (error.code) {
        'cancelled' => BackupProblem.cancelled,
        'full' => BackupProblem.placeFull,
        _ => BackupProblem.notKept,
      }, error.code);
    } finally {
      writing = false;
      _channel.setMethodCallHandler(null);
    }
  }

  @override
  Future<bool> discard() async =>
      await _channel.invokeMethod<bool>('discard', {'uri': _uri}) ?? false;
}
