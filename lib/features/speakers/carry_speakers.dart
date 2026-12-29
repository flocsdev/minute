/// Who said each line of a new transcript of the same audio.
///
/// *Transcribe again* produces new segments over audio whose speakers are
/// already known. Running the attributor again would update every matched
/// voice profile a second time with the same audio and could enrol duplicate
/// placeholders, so instead each new segment takes the speaker it overlaps
/// most in the old transcript (`docs/eng/14-retranscribe-plan.md` §3). Names
/// and merges live on speakers, so they survive untouched.
///
/// Pure: two lists of time spans in, a map out.
library;

import '../library/recording.dart';

/// How much of a new line one speaker's old lines have to cover together, or
/// how much of one of those old lines has to lie in it, before the new line is
/// theirs.
///
/// A choice, not a measurement. The same words cut twice share nearly all of
/// themselves. Two lines that only touch, because one cut landed a moment
/// earlier than the other, share a sliver of somebody else.
const double carriedOverlapShare = 0.5;

/// New segment index → speaker id, for every new segment that takes one.
///
/// A new segment takes the speaker whose old segments overlap it most, if
/// together they cover at least half of it or at least half of one of them lies
/// in it ([carriedOverlapShare]).
///
/// The overlap is summed per speaker, so a new segment that joined three short
/// turns of one person and one longer turn of another goes to whoever spoke
/// longer inside it. A tie goes to the speaker heard first. Gaps neither
/// give nor take a speaker, and a new segment that shares too little with
/// anything attributed stays unattributed rather than borrowing a neighbour's.
Map<int, int> carrySpeakers({
  required List<TranscriptSegment> from,
  required List<NewSegment> to,
}) {
  final attributed = [
    for (final segment in from)
      if (!segment.isGap && segment.speakerId != null) segment,
  ]..sort((a, b) => a.start.compareTo(b.start));
  if (attributed.isEmpty) return const {};

  final carried = <int, int>{};
  var first = 0;
  for (final segment in to) {
    if (segment.isGap) continue;

    // Old segments that end before this one starts can never overlap a later
    // new one either, since both lists run forwards in time.
    while (first < attributed.length &&
        attributed[first].end <= segment.start) {
      first++;
    }

    final length = segment.end - segment.start;
    final overlap = <int, Duration>{};
    final order = <int>[];
    // Whoever has a line of their own that is mostly in this one.
    final within = <int>{};
    for (var i = first; i < attributed.length; i++) {
      final old = attributed[i];
      if (old.start >= segment.end) break;
      final from = old.start > segment.start ? old.start : segment.start;
      final until = old.end < segment.end ? old.end : segment.end;
      if (until <= from) continue;
      final shared = until - from;
      final speaker = old.speakerId;
      if (speaker == null) continue;
      if (!overlap.containsKey(speaker)) order.add(speaker);
      overlap[speaker] = (overlap[speaker] ?? Duration.zero) + shared;
      if (shared >= old.length * carriedOverlapShare) within.add(speaker);
    }

    // In first-heard order, and only a strictly longer overlap takes the
    // lead — which is what makes a tie go to the speaker heard first.
    int? best;
    var longest = Duration.zero;
    for (final speaker in order) {
      final heard = overlap[speaker] ?? Duration.zero;
      if (heard > longest) {
        best = speaker;
        longest = heard;
      }
    }
    if (best == null) continue;
    if (longest >= length * carriedOverlapShare || within.contains(best)) {
      carried[segment.idx] = best;
    }
  }
  return carried;
}
