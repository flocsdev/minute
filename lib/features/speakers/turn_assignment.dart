/// Mapping diarized turns onto transcript segments.
///
/// Pure Dart, and separate from the isolate for the usual reason: this is
/// where the judgement lives, and judgement needs tests. The isolate is
/// plumbing around one native call.
///
/// The problem: diarization returns turn boundaries from the *audio*, and the
/// transcript has its own boundaries from the *VAD*. They do not line up, and
/// they are not meant to — a VAD segment can span a hand-off mid-sentence.
/// Every segment has to be assigned exactly one voice, or left alone.
library;

/// A span of audio attributed to a cluster.
class SpeakerSpan {
  const SpeakerSpan({
    required this.start,
    required this.end,
    required this.speaker,
  });

  final Duration start;
  final Duration end;

  /// A cluster index within one recording, not an identity.
  final int speaker;
}

/// A transcript segment, as assignment sees it.
class AssignableSegment {
  const AssignableSegment({
    required this.id,
    required this.start,
    required this.end,
  });

  final int id;
  final Duration start;
  final Duration end;
}

/// How much of a segment must belong to one voice before it is attributed.
///
/// Below this the segment straddles a hand-off, and the honest answer is no
/// answer: an unattributed line reads as "we don't know", while a wrongly
/// attributed one reads as a fact and puts words in someone's mouth. Risk 7's
/// rule — auto-attribution is a suggestion, never truth — starts here.
const double defaultAssignmentConfidence = 0.6;

/// Assigns each segment the voice that covers most of it.
///
/// Returns segment id → cluster index, omitting every segment that no voice
/// covers confidently enough. Omission is a real answer and callers must treat
/// it as one rather than falling back to a nearest guess.
Map<int, int> assignTurns({
  required List<AssignableSegment> segments,
  required List<SpeakerSpan> spans,
  double minimumConfidence = defaultAssignmentConfidence,
}) {
  final assignments = <int, int>{};
  if (spans.isEmpty) return assignments;

  for (final segment in segments) {
    final length = segment.end.inMilliseconds - segment.start.inMilliseconds;
    // A zero-length or reversed segment cannot be apportioned. Skipping beats
    // dividing by zero, and beats attributing it to whichever span sorts first.
    if (length <= 0) continue;

    final overlapPerSpeaker = <int, int>{};
    for (final span in spans) {
      final overlap = _overlapMs(segment, span);
      if (overlap <= 0) continue;
      overlapPerSpeaker[span.speaker] =
          (overlapPerSpeaker[span.speaker] ?? 0) + overlap;
    }
    if (overlapPerSpeaker.isEmpty) continue;

    var bestSpeaker = -1;
    var bestOverlap = 0;
    for (final entry in overlapPerSpeaker.entries) {
      if (entry.value > bestOverlap) {
        bestOverlap = entry.value;
        bestSpeaker = entry.key;
      }
    }

    // Measured against the segment's own length, not against the total
    // overlap. A segment half of which is silence should not be attributed
    // confidently just because the speech in it was unambiguous.
    if (bestOverlap / length >= minimumConfidence) {
      assignments[segment.id] = bestSpeaker;
    }
  }

  return assignments;
}

int _overlapMs(AssignableSegment segment, SpeakerSpan span) {
  final start = segment.start.inMilliseconds > span.start.inMilliseconds
      ? segment.start.inMilliseconds
      : span.start.inMilliseconds;
  final end = segment.end.inMilliseconds < span.end.inMilliseconds
      ? segment.end.inMilliseconds
      : span.end.inMilliseconds;
  return end - start;
}

/// How many distinct voices the assignment actually used.
///
/// Not the same as the number of clusters diarization found: a cluster whose
/// every segment fell below the confidence floor contributed nothing, and
/// reporting it would overstate what the archive knows.
int distinctSpeakers(Map<int, int> assignments) =>
    assignments.values.toSet().length;
