import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/logging.dart';
import 'package:minute/features/capture/asr/sherpa_asr_isolate.dart';

/// An error crosses from the recogniser's isolate as text, and its type stays
/// behind. What a log may carry of it is therefore decided on the far side.
void main() {
  test('an error from the isolate still says what it was', () async {
    final asr = SherpaAsrIsolate();
    addTearDown(asr.dispose);

    // Nothing is loaded, so this fails before it touches a native library.
    Object? thrown;
    try {
      await asr.feedFile('/recordings/a/chunk_00000.wav');
    } on Object catch (error) {
      thrown = error;
    }

    expect('$thrown', contains('ASR engine used before load()'));
    expect(
      describeError(thrown ?? 'nothing was thrown'),
      matches(
        RegExp(r'^AsrIsolateException: StateError\(\d+ characters withheld\)$'),
      ),
    );
  });
}
