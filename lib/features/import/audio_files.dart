/// Files arriving from outside the app: the system picker, and the share sheet.
///
/// Both platforms copy the file before answering, because neither lets the app
/// keep what it was handed. An Android `content://` grant lasts as long as the
/// activity that received it; an iOS security-scoped URL as long as the access
/// call. A copy in the app's own storage is the only thing that is still there
/// after the process has been killed — which is when the import queue needs it.
///
/// The copy lands as `<dest>/<id>/<original name>`, one directory per file,
/// and is written under a `.part` name and renamed when complete. A directory
/// holding only a `.part` is a copy that was interrupted, and staging discards
/// it rather than importing half a file.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// One file, copied into staging.
class IncomingAudio {
  const IncomingAudio({
    required this.path,
    required this.name,
    this.modifiedAt,
    this.failed = false,
  });

  factory IncomingAudio.fromMap(Map<Object?, Object?> map) {
    final modified = map['modifiedAtMs'] as int?;
    return IncomingAudio(
      path: map['path'] as String? ?? '',
      name: map['name'] as String? ?? 'A file',
      failed: map['failed'] == true,
      modifiedAt: modified == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(modified),
    );
  }

  final String path;

  /// As the user knew it: `Interview with Dana.m4a`.
  final String name;

  /// From the provider, when it says. A fallback for the recording's date when
  /// the container has none.
  final DateTime? modifiedAt;

  /// The platform could not copy it — no read permission, or the provider
  /// failed. [path] is empty; [name] is as much as is known.
  final bool failed;
}

abstract interface class AudioFilePort {
  /// The system document picker, audio and video, several at once. Empty when
  /// the user backs out.
  Future<List<IncomingAudio>> pick(Directory dest);

  /// Files handed to the app by another app since the last call.
  Future<List<IncomingAudio>> takeShared(Directory dest);

  /// Fires when another app hands over a file while this one is running.
  Stream<void> get sharedAvailable;
}

class PlatformAudioFilePort implements AudioFilePort {
  PlatformAudioFilePort({
    this.channel = const MethodChannel('dev.flocs.minute/audio_files'),
  }) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'sharedAvailable') _shared.add(null);
    });
  }

  final MethodChannel channel;
  final _shared = StreamController<void>.broadcast();

  @override
  Stream<void> get sharedAvailable => _shared.stream;

  @override
  Future<List<IncomingAudio>> pick(Directory dest) => _call('pick', dest);

  @override
  Future<List<IncomingAudio>> takeShared(Directory dest) =>
      _call('takeShared', dest);

  Future<List<IncomingAudio>> _call(String method, Directory dest) async {
    await dest.create(recursive: true);
    final reply = await channel.invokeListMethod<Object?>(method, {
      'destDir': dest.path,
    });
    return [
      for (final entry in reply ?? const <Object?>[])
        IncomingAudio.fromMap(entry! as Map<Object?, Object?>),
    ];
  }
}
