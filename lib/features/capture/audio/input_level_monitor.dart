/// Judges whether the microphone is being given a usable signal.
///
/// The recognisers do not complain about level. A phone face-down on a table at
/// the far end of a meeting hands sherpa audio peaking around −40 dBFS, and what
/// comes back is not an error — it is a transcript, with words missing and words
/// wrong, and nothing anywhere says the input was the problem. That silence is
/// the bug this class exists to break.
///
/// It deliberately does **not** apply gain. The engine does, in the one way
/// that leaves a voice as it was (`speech_gain.dart`): platform AGC stays off,
/// because it rescales the signal from moment to moment and the speaker
/// embedder ends up describing that instead of the voice. No gain brings back
/// what the room buried, so a phone that is too far away is still worth saying
/// out loud.
///
/// Pure and clock-free: fed sample buffers, asked for a verdict. That is what
/// lets the thresholds be argued about in a test rather than on a device.
library;

import 'dart:typed_data';

/// What the input level is doing, in the terms a user can act on.
enum InputLevel {
  /// Nothing conclusive yet, or the signal is fine.
  fine,

  /// Speech is present but far too quiet to transcribe well.
  tooQuiet,

  /// The signal is hitting the ceiling and the peaks are being flattened.
  clipping,
}

/// Watches the input and reports when it is not worth transcribing.
class InputLevelMonitor {
  InputLevelMonitor({
    this.windowSamples = 16000 * 10,
    this.quietPeak = 0.05,
    this.speechPeak = 0.01,
    this.clipThreshold = 0.99,
    this.clipFraction = 0.005,
  });

  /// How much audio a verdict is drawn from, in samples.
  ///
  /// Ten seconds at 16 kHz. Long enough that a pause between sentences cannot
  /// read as a quiet room, short enough that a user who moves the phone gets
  /// told they fixed it.
  final int windowSamples;

  /// Peak below which speech is judged too quiet, in `[0, 1]`.
  ///
  /// 0.05 is about −26 dBFS. Conversational speech at arm's length peaks well
  /// above this; a phone across a meeting table often does not. Set against
  /// *peak* rather than RMS because RMS over a window that is mostly silence
  /// says more about how much anyone talked than about how loud they were.
  final double quietPeak;

  /// Peak above which the window is judged to contain speech at all.
  ///
  /// Without this floor a silent room reports "too quiet", which is true and
  /// useless — there is nothing to be quiet about, and telling someone their
  /// microphone is bad while nobody is speaking is how a real warning gets
  /// ignored.
  final double speechPeak;

  /// Amplitude counted as clipped.
  final double clipThreshold;

  /// Fraction of clipped samples that makes a window clipping.
  ///
  /// Half a percent. A handful of clipped samples is a door slam; sustained
  /// clipping is a microphone being shouted into or a gain stage set wrong.
  final double clipFraction;

  int _samples = 0;
  int _clipped = 0;
  double _peak = 0;

  InputLevel _verdict = InputLevel.fine;

  /// The current verdict, updated once per completed window.
  InputLevel get level => _verdict;

  /// Highest amplitude seen in the window in progress. For diagnostics.
  double get windowPeak => _peak;

  /// Folds one buffer in. Returns true when the verdict changed.
  ///
  /// Cheap enough for the audio callback: one pass for the peak and one
  /// comparison per sample for the clip count, on a buffer of about 2,000
  /// samples every 128 ms.
  bool add(Float32List samples) {
    if (samples.isEmpty) return false;

    for (final sample in samples) {
      final amplitude = sample.abs();
      if (amplitude > _peak) _peak = amplitude;
      if (amplitude >= clipThreshold) _clipped++;
    }
    _samples += samples.length;
    if (_samples < windowSamples) return false;

    final next = _assess();
    _samples = 0;
    _clipped = 0;
    _peak = 0;

    if (next == _verdict) return false;
    _verdict = next;
    return true;
  }

  InputLevel _assess() {
    if (_clipped / _samples >= clipFraction) return InputLevel.clipping;
    // Silence is not a complaint. Only a window that held speech can be too
    // quiet to transcribe.
    if (_peak < speechPeak) return InputLevel.fine;
    if (_peak < quietPeak) return InputLevel.tooQuiet;
    return InputLevel.fine;
  }

  /// The sentence shown to the user, or null when there is nothing to say.
  ///
  /// Phrased as an observation and a remedy, never as an error: the recording
  /// is still happening and still being kept, and copy that reads like a
  /// failure would make people stop a recording that is working.
  static String? adviceFor(InputLevel level) => switch (level) {
    InputLevel.fine => null,
    InputLevel.tooQuiet =>
      'The microphone is picking up very little — move the phone closer.',
    InputLevel.clipping =>
      'The input is peaking — move the phone further away.',
  };

  void reset() {
    _samples = 0;
    _clipped = 0;
    _peak = 0;
    _verdict = InputLevel.fine;
  }
}
