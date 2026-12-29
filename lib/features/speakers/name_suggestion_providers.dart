/// The names to offer for a voice, kept current while its sheet is open.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import 'name_suggestions.dart';

typedef VoiceInRecording = ({int recordingId, int speakerId});

/// Null until the recording has been looked at, which is a moment, and empty
/// when it offers no name. Watched, so the names come by themselves when the
/// Index has read the recording.
final nameSuggestionsProvider = Provider.autoDispose
    .family<List<NameSuggestion>?, VoiceInRecording>((ref, voice) {
      final people = ref.watch(peopleInProvider(voice.recordingId));
      final segments = ref.watch(segmentsProvider(voice.recordingId));
      final speakers = ref.watch(speakersInProvider(voice.recordingId));
      if ((people.value, segments.value, speakers.value) case (
        final people?,
        final segments?,
        final speakers?,
      )) {
        return suggestNames(
          speakerId: voice.speakerId,
          segments: segments,
          people: people,
          speakers: speakers,
        );
      }
      // Without the speakers a name that is already somebody else's here would
      // be offered, so one that cannot be read means no names.
      final failed = people.hasError || segments.hasError || speakers.hasError;
      return failed ? const [] : null;
    });
