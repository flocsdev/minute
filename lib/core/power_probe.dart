/// Whether the phone is charging, and how full it is.
///
/// Read before the search backfill takes another recording
/// (`docs/eng/11-semantic-search-plan.md` §0.9). One more field read on the
/// existing `dev.flocs.minute/memory` channel: no plugin, no permission.
library;

import 'package:flutter/services.dart';

import 'logging.dart';

class PowerReading {
  const PowerReading({required this.level, required this.charging});

  /// 0–100.
  final int level;

  /// Plugged in, charging or full.
  final bool charging;

  @override
  String toString() =>
      'PowerReading($level%, ${charging ? 'charging' : 'on battery'})';
}

abstract interface class PowerProbe {
  /// Null when the platform will not say.
  Future<PowerReading?> read();
}

class PlatformPowerProbe implements PowerProbe {
  const PlatformPowerProbe({
    this.channel = const MethodChannel('dev.flocs.minute/memory'),
  });

  final MethodChannel channel;

  @override
  Future<PowerReading?> read() async {
    try {
      final result = await channel.invokeMapMethod<String, Object?>('power');
      final level = (result?['level'] as num?)?.toInt();
      final charging = result?['charging'] as bool?;
      if (level == null || level < 0 || charging == null) return null;
      return PowerReading(level: level.clamp(0, 100), charging: charging);
    } on Object catch (error) {
      // A desktop test host, or a native side that has not been rebuilt.
      logWarning('power', 'power state unavailable', NoUserText(error));
      return null;
    }
  }
}
