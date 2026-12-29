/// The recording screen names the right microphone.
library;

import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/capture/audio/input_route.dart';
import 'package:minute/features/capture/capture_session.dart';
import 'package:minute/features/capture/ui/recording_screen.dart';

void main() {
  group('Android', () {
    ({InputKind kind, String name}) input(InputKind kind, [String name = '']) =>
        (kind: kind, name: name);

    test('the built-in microphone when nothing is plugged in', () {
      expect(
        androidRouteFrom([input(InputKind.builtIn, 'SM-S911B')]),
        const InputRoute(InputKind.builtIn),
      );
    });

    test('a wired headset takes over from the built-in microphone', () {
      expect(
        androidRouteFrom([
          input(InputKind.builtIn),
          input(InputKind.wired, 'Headset'),
        ])?.kind,
        InputKind.wired,
      );
    });

    test('USB wins over wired, and keeps its product name', () {
      final route = androidRouteFrom([
        input(InputKind.builtIn),
        input(InputKind.wired),
        input(InputKind.usb, 'Lavalier USB'),
      ]);
      expect(route, const InputRoute(InputKind.usb, name: 'Lavalier USB'));
    });

    test('a Bluetooth headset is never assumed — SCO is no longer started', () {
      expect(
        androidRouteFrom([
          input(InputKind.builtIn),
          input(InputKind.bluetooth, 'Buds'),
        ])?.kind,
        InputKind.builtIn,
      );
    });

    test('nothing to say when no microphone is listed', () {
      expect(androidRouteFrom(const []), isNull);
    });

    test('tuners and the telephony uplink are not microphones', () {
      expect(androidInputKind(AndroidAudioDeviceType.fmTuner), isNull);
      expect(androidInputKind(AndroidAudioDeviceType.telephony), isNull);
      expect(
        androidInputKind(AndroidAudioDeviceType.usbHeadset),
        InputKind.usb,
      );
    });
  });

  test('iOS ports map to the kind the label states', () {
    expect(iosInputKind(AVAudioSessionPort.builtInMic), InputKind.builtIn);
    expect(iosInputKind(AVAudioSessionPort.headsetMic), InputKind.wired);
    expect(iosInputKind(AVAudioSessionPort.bluetoothHfp), InputKind.bluetooth);
    expect(iosInputKind(AVAudioSessionPort.usbAudio), InputKind.usb);
  });

  group('the line under the meter', () {
    test('nothing until the platform has answered', () {
      expect(inputLine(const CaptureState()), isEmpty);
    });

    test('the microphone alone when the rate was honoured', () {
      expect(
        inputLine(
          const CaptureState(inputRoute: InputRoute(InputKind.builtIn)),
        ),
        ['PHONE MIC'],
      );
    });

    test('the rate, when the resampler is doing something', () {
      expect(
        inputLine(
          const CaptureState(
            inputRoute: InputRoute(InputKind.usb, name: 'Lavalier USB'),
            effectiveSampleRate: 44100,
            resamplerEngaged: true,
          ),
        ),
        ['USB MIC', 'Lavalier USB', '44.1 kHz → 16 kHz'],
      );
    });
  });
}
