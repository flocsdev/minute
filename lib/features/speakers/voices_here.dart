/// The voices of one recording side by side, for saying that two of them are
/// one person.
///
/// Pure, like the resolver. It judges nothing: which voices are the same is
/// what the person looking at them says.
library;

import '../library/recording.dart';
import '../library/speaker_order.dart';

/// One voice as it is heard in one recording.
class VoiceHere {
  const VoiceHere({
    required this.speaker,
    required this.colour,
    required this.said,
  });

  final Speaker speaker;

  /// Its place in [speakerOrder], which is its colour everywhere the recording
  /// is drawn.
  final int colour;

  /// How much of the recording is under it.
  final Duration said;
}

/// Every voice with a line among [segments], in the order they first spoke.
List<VoiceHere> voicesHere(
  List<TranscriptSegment> segments,
  List<Speaker> speakers,
) {
  final said = <int, Duration>{};
  for (final segment in segments) {
    final id = segment.speakerId;
    if (segment.isGap || id == null) continue;
    said[id] = (said[id] ?? Duration.zero) + segment.length;
  }
  final known = {for (final speaker in speakers) speaker.id: speaker};
  return [
    for (final MapEntry(key: id, value: colour) in speakerOrder(
      segments.map((s) => s.speakerId),
    ).entries)
      if ((known[id], said[id]) case (final speaker?, final said?))
        VoiceHere(speaker: speaker, colour: colour, said: said),
  ];
}

/// Which of two voices is left when they are one person: the one a person has
/// answered for, or where that does not decide, the one that says more here.
///
/// Where nothing does it is [other], the one that was picked as who this is.
/// So it is when both have a name: picking one is saying which is right.
({Speaker gone, Speaker kept}) mergeOf(VoiceHere voice, VoiceHere other) {
  final isKept = switch ((
    voice.speaker.isVouchedFor,
    other.speaker.isVouchedFor,
  )) {
    (true, false) => true,
    (false, false) => voice.said > other.said,
    _ => false,
  };
  return isKept
      ? (gone: other.speaker, kept: voice.speaker)
      : (gone: voice.speaker, kept: other.speaker);
}
