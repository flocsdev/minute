/// Which stored voices are strays: founded on too little speech to be a
/// person, and never named by one.
///
/// Until a new voice had to gather `ModelSpec.minimumEnrollEvidence` first
/// (`provisional_voices.dart`), one piece of two seconds founded one for good.
/// Those voices are still in archives made before
/// (`docs/eng/15-speaker-models-plan.md` §8.6).
///
/// Pure Dart. `VoiceTidier` gathers the evidence, and both the count a person
/// is shown and the removal they confirm are decided here.
library;

import '../library/recording.dart';

/// What the archive knows about one voice, as far as it bears on removing it.
class VoiceEvidence {
  const VoiceEvidence({
    required this.id,
    required this.displayName,
    required this.isSelf,
    required this.embeddingModelId,
    required this.heard,
    required this.isReferenced,
  });

  final int id;
  final String? displayName;
  final bool isSelf;

  /// The speaker model its profile is in.
  final String embeddingModelId;

  /// How much speech its samples hold, or null when it has none.
  ///
  /// The most that any one speaker model has. *Learn voices again* describes
  /// the same speech a second time in another model's space, so adding the
  /// spaces up would count it twice. The profile's own space alone can hold
  /// less than was heard: a voice another model listened to for an hour moves
  /// here with the few lines that kept their audio.
  final Duration? heard;

  /// Whether anything outside the transcripts holds it by id: an index entry,
  /// or a question about one.
  final bool isReferenced;
}

/// The floor [voice] is a stray under, or null when it stays.
///
/// [floors] is how much speech founds a voice, by speaker model. A model that
/// is not in it was never measured for this, and its voices stay.
Duration? strayFloorOf(VoiceEvidence voice, Map<String, Duration> floors) {
  if (voice.isSelf || voice.isReferenced) return null;
  if (Speaker.isChosenName(voice.displayName)) return null;
  final floor = floors[voice.embeddingModelId];
  final heard = voice.heard;
  if (floor == null || heard == null || heard >= floor) return null;
  return floor;
}

/// The strays of an archive.
class StrayVoices {
  const StrayVoices({required this.ids, required this.floor});

  factory StrayVoices.among(
    Iterable<VoiceEvidence> voices,
    Map<String, Duration> floors,
  ) {
    final ids = <int>{};
    final under = <Duration>{};
    for (final voice in voices) {
      final floor = strayFloorOf(voice, floors);
      if (floor == null) continue;
      ids.add(voice.id);
      under.add(floor);
    }
    return StrayVoices(
      ids: ids,
      floor: under.length == 1 ? under.single : null,
    );
  }

  final Set<int> ids;

  /// What each of them was heard for less than. Null when their models have
  /// different floors and there is no one number to name.
  final Duration? floor;

  int get count => ids.length;
}
