/// The compile-time switch between Android's microphone modes.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/capture/audio/audio_source.dart';
import 'package:record/record.dart';

import '../../support/log_capture.dart';

void main() {
  test('the default is voiceRecognition, and the log line stays as it was', () {
    expect(androidAudioSourceFrom(''), AndroidAudioSource.voiceRecognition);
    expect(androidAudioSource, AndroidAudioSource.voiceRecognition);
    expect(androidAudioSourceNote(androidAudioSource), '');
  });

  test('each source to be compared can be named, and the log says which', () {
    for (final source in [
      AndroidAudioSource.camcorder,
      AndroidAudioSource.unprocessed,
      AndroidAudioSource.mic,
    ]) {
      expect(androidAudioSourceFrom(source.name), source);
      expect(androidAudioSourceNote(source), ' (source ${source.name})');
    }
    expect(
      androidAudioSourceFrom('voiceRecognition'),
      AndroidAudioSource.voiceRecognition,
    );
  });

  test('anything else is the default, and says so', () async {
    // `voiceCall` is a real Android source, and not one for this app.
    for (final name in ['camera', 'Camcorder', 'voiceCall']) {
      late AndroidAudioSource source;
      final log = await printedBy(() => source = androidAudioSourceFrom(name));
      expect(source, AndroidAudioSource.voiceRecognition, reason: name);
      expect(log.single, contains(name));
      expect(log.single, contains('using voiceRecognition'));
    }
  });
}
