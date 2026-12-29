/// What gets embedded: passages of a transcript, and the notes written about it.
///
/// A VAD segment is a few seconds of speech, too little to carry a topic, and
/// a whole recording is far too much — a vector for forty minutes of meeting
/// is a vector for "a meeting". A passage is a run of consecutive segments cut
/// on segment boundaries, overlapping its neighbour by one segment so that a
/// thought that straddles a cut is whole in at least one passage.
///
/// Pure: no I/O, no Flutter. The indexer and the retrieval eval run this same
/// function, so the eval measures the passages that ship
/// (`docs/eng/11-semantic-search-plan.md` §2, step 1).
library;

import '../library/recording.dart';

/// Where passages are cut.
///
/// The defaults are the retrieval eval's answer, not a guess
/// (`semantic_retrieval_test.dart`). Ask's context budget is 5,000
/// characters, a third of which goes to recency, so a passage long enough to
/// "carry a topic" in the abstract also crowds the keyword hits out of the
/// prompt: at 400–700 characters a multi-hop question keyword search answered
/// lost its answer to the budget. At 250–450 nothing keyword search finds is
/// lost, and paraphrase and cross-language questions gain as much as at any
/// size (`docs/eng/11-semantic-search-plan.md` §7).
class PassageTuning {
  const PassageTuning({
    this.targetChars = 250,
    this.maxChars = 450,
    this.maxDuration = const Duration(seconds: 30),
    this.minTailChars = 80,
  });

  /// A passage is closed once it reaches this much text.
  final int targetChars;

  /// A segment that would take the passage past this starts the next one
  /// instead. A single segment longer than this is a passage on its own,
  /// never split: a cut mid-utterance would be a cut mid-sentence.
  final int maxChars;

  /// The same cap in time, so a slow speaker's passage still ends.
  final Duration maxDuration;

  /// A trailing passage with less new text than this joins the one before it.
  /// "OK, thanks, bye" embeds close to everything and finds nothing.
  final int minTailChars;
}

/// One thing to embed.
class Passage {
  const Passage({
    required this.recordingId,
    required this.body,
    this.fromSegmentId,
    this.toSegmentId,
    this.start = Duration.zero,
    this.end = Duration.zero,
    this.noteId,
  });

  final int recordingId;

  /// What is embedded, before the model's document prompt is applied. Never
  /// stored: a hit is shown by re-rendering its segments, so there is one copy
  /// of every word.
  final String body;

  /// The first and last segment, inclusive. Null for a note.
  final int? fromSegmentId;
  final int? toSegmentId;

  final Duration start;
  final Duration end;

  /// Set when this passage is a note rather than transcript.
  final int? noteId;

  bool get isNote => noteId != null;

  @override
  String toString() => isNote
      ? 'Passage(note $noteId, ${body.length} chars)'
      : 'Passage($recordingId/$fromSegmentId..$toSegmentId, '
            '${body.length} chars)';
}

/// The passages of one recording: its transcript, then its notes.
///
/// [segments] may arrive in any order; they are cut in `idx` order.
List<Passage> passagesFor({
  required int recordingId,
  required List<TranscriptSegment> segments,
  List<Note> notes = const [],
  PassageTuning tuning = const PassageTuning(),
}) => [
  ...transcriptPassages(recordingId, segments, tuning),
  for (final note in notes)
    if (_embedsNote(note) && note.body.trim().isNotEmpty)
      Passage(
        recordingId: recordingId,
        noteId: note.id,
        body: _clean(note.body),
      ),
];

/// Summaries, action items and the user's own notes are what a recording is
/// *about*, which makes them the densest passages there are. A `cleanup` note
/// is the transcript again, and would only make every hit in it count twice.
bool _embedsNote(Note note) => note.kind != NoteKind.cleanup;

List<Passage> transcriptPassages(
  int recordingId,
  List<TranscriptSegment> segments,
  PassageTuning tuning,
) {
  final ordered = [...segments]..sort((a, b) => a.idx.compareTo(b.idx));
  final passages = <Passage>[];

  // Gaps are hard boundaries: an interruption is not a pause, and a passage
  // that runs across one joins two conversations that the recording kept
  // apart. Each run between gaps is cut on its own.
  var run = <_Utterance>[];
  for (final segment in ordered) {
    if (segment.isGap) {
      passages.addAll(_cutRun(recordingId, run, tuning));
      run = [];
      continue;
    }
    final text = _clean(segment.cleanedText ?? segment.text);
    if (text.isEmpty) continue;
    run.add(_Utterance(segment, text));
  }
  passages.addAll(_cutRun(recordingId, run, tuning));
  return passages;
}

List<Passage> _cutRun(
  int recordingId,
  List<_Utterance> run,
  PassageTuning tuning,
) {
  if (run.isEmpty) return const [];

  // Windows as index ranges into [run], inclusive.
  final windows = <(int, int)>[];
  var from = 0;
  var to = 0;

  int chars(int a, int b) {
    var n = b - a; // the joining spaces
    for (var i = a; i <= b; i++) {
      n += run[i].text.length;
    }
    return n;
  }

  Duration span(int a, int b) => run[b].segment.end - run[a].segment.start;

  while (to < run.length) {
    // Grow until the target is met, or the next utterance would break a cap.
    while (to + 1 < run.length &&
        chars(from, to) < tuning.targetChars &&
        chars(from, to + 1) <= tuning.maxChars &&
        span(from, to + 1) <= tuning.maxDuration) {
      to++;
    }
    windows.add((from, to));
    final next = to + 1;
    if (next >= run.length) break;
    // Overlap by one utterance — but every window must bring something new,
    // so the overlap is dropped when the window was a single utterance (it
    // would never advance) or when it and the next would already break a cap
    // (the window would be the overlap alone, a copy of the last one).
    if (to > from &&
        chars(to, next) <= tuning.maxChars &&
        span(to, next) <= tuning.maxDuration) {
      from = to;
      to = next;
    } else {
      from = next;
      to = next;
    }
  }

  // A tail with little *new* text joins the window before it. The overlap
  // utterance is not new; counting it would keep a two-word goodbye alive as
  // a passage of its own.
  if (windows.length > 1) {
    final (lastFrom, lastTo) = windows.last;
    final (prevFrom, prevTo) = windows[windows.length - 2];
    final newFrom = lastFrom <= prevTo ? prevTo + 1 : lastFrom;
    final fresh = newFrom > lastTo ? 0 : chars(newFrom, lastTo);
    // Only when the joined passage still keeps the caps: a passage that runs
    // past them is worse than a short one.
    if (fresh < tuning.minTailChars &&
        chars(prevFrom, lastTo) <= tuning.maxChars + tuning.minTailChars &&
        span(prevFrom, lastTo) <= tuning.maxDuration) {
      windows
        ..removeLast()
        ..[windows.length - 1] = (prevFrom, lastTo);
    }
  }

  return [
    for (final (a, b) in windows)
      Passage(
        recordingId: recordingId,
        fromSegmentId: run[a].segment.id,
        toSegmentId: run[b].segment.id,
        start: run[a].segment.start,
        end: run[b].segment.end,
        body: [for (var i = a; i <= b; i++) run[i].text].join(' '),
      ),
  ];
}

class _Utterance {
  const _Utterance(this.segment, this.text);

  final TranscriptSegment segment;
  final String text;
}

String _clean(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();
