/// Which microphone is recording, in words the recording screen can show.
///
/// The question it answers is the one nobody could answer before: a recording
/// that sounds thin may simply have come from somewhere other than the phone.
/// Pure — the plugin enums are mapped here and read in `audio_source.dart` —
/// so the rules are testable without a platform channel.
library;

import 'package:audio_session/audio_session.dart'
    show AVAudioSessionPort, AndroidAudioDeviceType;

enum InputKind { builtIn, wired, usb, bluetooth, other }

class InputRoute {
  const InputRoute(this.kind, {this.name});

  final InputKind kind;

  /// The platform's name for it, where it has a useful one — a USB interface
  /// is better called by its product name than "USB MIC".
  final String? name;

  /// Mono caps, like every other reading on the recording screen.
  String get label => switch (kind) {
    InputKind.builtIn => 'PHONE MIC',
    InputKind.wired => 'WIRED MIC',
    InputKind.usb => 'USB MIC',
    InputKind.bluetooth => 'BLUETOOTH MIC',
    InputKind.other => 'EXTERNAL MIC',
  };

  @override
  bool operator ==(Object other) =>
      other is InputRoute && other.kind == kind && other.name == name;

  @override
  int get hashCode => Object.hash(kind, name);

  @override
  String toString() => 'InputRoute($kind, $name)';
}

/// iOS reports the input actually in use (`currentRoute.inputs`), so this is
/// only a translation.
InputKind iosInputKind(AVAudioSessionPort port) => switch (port) {
  AVAudioSessionPort.builtInMic => InputKind.builtIn,
  AVAudioSessionPort.headsetMic || AVAudioSessionPort.lineIn => InputKind.wired,
  AVAudioSessionPort.usbAudio => InputKind.usb,
  AVAudioSessionPort.bluetoothHfp ||
  AVAudioSessionPort.bluetoothLe ||
  AVAudioSessionPort.bluetoothA2dp => InputKind.bluetooth,
  _ => InputKind.other,
};

/// Android input devices, or null for anything that is not a microphone a
/// recording could be coming from (an FM tuner, the telephony uplink).
InputKind? androidInputKind(AndroidAudioDeviceType type) => switch (type) {
  AndroidAudioDeviceType.builtInMic => InputKind.builtIn,
  AndroidAudioDeviceType.wiredHeadset ||
  AndroidAudioDeviceType.lineAnalog => InputKind.wired,
  AndroidAudioDeviceType.usbDevice ||
  AndroidAudioDeviceType.usbAccessory ||
  AndroidAudioDeviceType.usbHeadset => InputKind.usb,
  AndroidAudioDeviceType.bluetoothSco ||
  AndroidAudioDeviceType.hearingAid => InputKind.bluetooth,
  _ => null,
};

/// The input Android will record from, given what is attached.
///
/// Android reports what is *attached*, not what `AudioRecord` is routed to —
/// no plugin here exposes `getRoutedDevice`. Without an explicit preferred
/// device the audio policy picks USB, then a wired headset, then the built-in
/// microphone. Bluetooth is never picked on its own: it takes SCO, which
/// Minute no longer starts (`manageBluetooth: false`, decision M21).
InputRoute? androidRouteFrom(Iterable<({InputKind kind, String name})> inputs) {
  ({InputKind kind, String name})? pick(InputKind kind) {
    for (final input in inputs) {
      if (input.kind == kind) return input;
    }
    return null;
  }

  for (final kind in const [InputKind.usb, InputKind.wired]) {
    final found = pick(kind);
    if (found != null) return InputRoute(kind, name: found.name);
  }
  return pick(InputKind.builtIn) == null
      ? null
      : const InputRoute(InputKind.builtIn);
}
