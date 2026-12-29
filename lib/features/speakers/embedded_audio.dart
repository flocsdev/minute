/// How much of somebody's speech is read to describe their voice, and whether
/// it is one voice.
///
/// Pure, and shared by everything that makes an embedding: the live engine,
/// Re-detect, *Learn voices again* and the eval.
library;

import 'dart:typed_data';

import 'speaker_resolver.dart' show cosineDistance;

/// The longest stretch of speech any embedding is made from, in seconds.
///
/// More than a saving. TitaNet's file has a fixed table of 12,288 frames, and
/// handed over 122.9 s of audio it throws inside onnxruntime, where nothing
/// catches it: the process ends, and the recording with it. The voice
/// detector's 20 s limit does not prevent that, because it only makes a pause
/// easier to find; real meetings gave stretches of up to 131 s
/// (`docs/eng/15-speaker-models-plan.md` §6.6).
const double maxEmbeddedSeconds = 20;

/// Re-detect's turns shorter than this are clustered but not embedded: less
/// than a second of audio does not describe a voice
/// (`SpeakerTuning.minimumMatchDuration`). They are not stored as samples
/// either, and do not count towards founding a voice.
const Duration minimumEmbeddedTurn = Duration(seconds: 1);

/// At most [seconds] of [samples], taken from the middle.
///
/// An embedding of a two-minute monologue costs forty times one of three
/// seconds and describes the voice no better.
Float32List middleOf(
  Float32List samples,
  double seconds, {
  int sampleRate = 16000,
}) {
  final length = (seconds * sampleRate).round();
  if (samples.length <= length) return samples;
  final start = (samples.length - length) ~/ 2;
  return Float32List.sublistView(samples, start, start + length);
}

/// Speech at least this long is also listened to in two halves
/// ([halvesApart]). A half shorter than two seconds misses its own speaker too
/// often to say anything about the other one.
const Duration minimumHalvedSpeech = Duration(seconds: 4);

/// How far apart the voices in the two halves of [samples] are, or null when
/// that is not known: the speech is shorter than [minimumHalvedSpeech], or a
/// half could not be described.
///
/// Two people in one piece make an average that is neither of them, and such
/// averages agree with each other well enough to look like somebody new. The
/// turn splitter cuts where it hears the change; this is for what it missed.
/// Who reads the number, and against what, is `ProvisionalVoices`.
///
/// Costs one more pass of the speaker model over the piece, so it belongs
/// where the piece is embedded. [embed] never gets more than
/// [maxEmbeddedSeconds].
double? halvesApart(
  Float32List samples, {
  required Float32List? Function(Float32List half) embed,
  int sampleRate = 16000,
}) {
  if (samples.length < minimumHalvedSpeech.inSeconds * sampleRate) return null;
  final middle = samples.length ~/ 2;
  Float32List? voiceIn(int from, int to) => embed(
    middleOf(
      Float32List.sublistView(samples, from, to),
      maxEmbeddedSeconds,
      sampleRate: sampleRate,
    ),
  );
  final first = voiceIn(0, middle);
  if (first == null) return null;
  final second = voiceIn(middle, samples.length);
  return second == null ? null : cosineDistance(first, second);
}
