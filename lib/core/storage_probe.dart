/// How much room is left on the phone, asked before writing something large.
library;

import 'package:flutter/services.dart';

import 'logging.dart';

abstract interface class StorageProbe {
  /// Bytes this app could still write, or null when the platform does not say.
  /// Then the write is tried, and a full disk is reported when it is met.
  Future<int?> freeBytes();
}

class PlatformStorageProbe implements StorageProbe {
  const PlatformStorageProbe({
    this.channel = const MethodChannel('dev.flocs.minute/memory'),
  });

  final MethodChannel channel;

  @override
  Future<int?> freeBytes() async {
    try {
      return await channel.invokeMethod<int>('storage');
    } on Object catch (error) {
      logWarning('storage', 'free space unknown', error);
      return null;
    }
  }
}
