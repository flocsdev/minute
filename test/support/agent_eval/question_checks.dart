/// What has to hold for a question's labels to mean anything, for every
/// question set (`questions_test.dart`, `retrieval_questions_test.dart`).
///
/// A wrong label is silent: a model that answers correctly gets marked wrong,
/// or one that misses gets marked right. Each check returns the problem in
/// words, or null.
library;

import 'package:minute/core/db/database.dart';

import 'corpus.dart';
import 'questions.dart';

/// The text of every gold row, by kind and id, plus who said it.
class GoldText {
  GoldText._(this._seeded, this._segments, this._notes, this._wiki);

  final SeededCorpus _seeded;
  final Map<int, TranscriptSegmentRow> _segments;
  final Map<int, NoteRow> _notes;
  final Map<int, WikiEntryRow> _wiki;

  static Future<GoldText> load(AppDatabase db, SeededCorpus seeded) async =>
      GoldText._(
        seeded,
        {for (final s in await db.select(db.transcriptSegments).get()) s.id: s},
        {for (final n in await db.select(db.notes).get()) n.id: n},
        {for (final w in await db.select(db.wikiEntries).get()) w.id: w},
      );

  /// The recordings [question]'s gold segments are in.
  Set<int> recordingsOf(EvalQuestion question) => {
    for (final (:kind, :id) in _resolved(question))
      if (kind == GoldKind.segment) _segments[id]!.recordingId,
  };

  /// Whether every accepted answer is really in the gold.
  ///
  /// Speaker attribution lives on the segment rather than in its text, so a
  /// question whose answer is a name is satisfied by the attribution — but only
  /// by the speaker of *its own* gold segments. Appending every speaker in the
  /// corpus would make any name-keyed question pass no matter which lines it
  /// labelled.
  String? missingAnswer(EvalQuestion question) {
    final speakerNames = {
      for (final MapEntry(:key, :value) in _seeded.speakerIds.entries)
        value: key,
    };
    final text = StringBuffer();
    for (final (:kind, :id) in _resolved(question)) {
      switch (kind) {
        case GoldKind.segment:
          final row = _segments[id]!;
          text
            ..writeln(row.cleanedText ?? row.rawText)
            ..writeln(speakerNames[row.speakerId] ?? '');
        case GoldKind.note:
          text.writeln(_notes[id]!.body);
        case GoldKind.wiki:
          final row = _wiki[id]!;
          text
            ..writeln(row.canonicalName)
            ..writeln(row.summary ?? '')
            ..writeln(row.body);
      }
    }
    final gold = text.toString().toLowerCase();

    // Each key is a set of accepted surface forms; the gold has to contain at
    // least one of them. Requiring *every* form would be wrong — the corpus
    // says "twenty third" and never "23rd", and the alternates exist for what
    // the model writes, not for what the transcript says.
    for (final alternates in question.requiredTerms) {
      if (alternates.any((form) => gold.contains(form.toLowerCase()))) continue;
      return '${question.id} requires one of $alternates but none of its gold '
          'locations contains any — the label or the answer key is wrong';
    }
    return null;
  }

  Iterable<({GoldKind kind, int id})> _resolved(EvalQuestion question) =>
      question.gold.map((ref) => ref.resolve(_seeded));
}

/// Grammatical function words only. An earlier version also listed topic words
/// — "compliance", "review", "platform" — which made P7 pass with no content
/// words left to check at all. If a topic word retrieves the gold, the question
/// really is lexically answerable and really should fail.
const Set<String> functionWords = {
  'what', 'when', 'who', 'which', 'whom', 'whose', 'how', 'why', //
  'is', 'are', 'was', 'were', 'did', 'does', 'do', 'has', 'have', 'had',
  'been', 'being', 'will', 'would', 'can', 'could', 'should', 'must',
  'the', 'a', 'an', 'and', 'or', 'but', 'for', 'to', 'of', 'in', 'on',
  'at', 'by', 'from', 'with', 'into', 'about', 'that', 'this', 'these',
  'there', 'here', 'they', 'them', 'their', 'it', 'its', 'any',
  'anything', 'everyone', 'else', 'more', 'most', 'some', 'such',
  'not', 'only', 'same', 'very', 'rest', 'thing', 'still',
};

/// The first word of [question] that finds one of its own gold rows by plain
/// search, or null when the question is worded differently from all of them.
///
/// [limit] is how deep to look. Ten asks "would a search have found it";
/// a limit past the size of the archive asks "is the word there at all", which
/// is the stricter rule.
Future<String?> wordSharedWithGold(
  AppDatabase db,
  SeededCorpus seeded,
  EvalQuestion question, {
  required int limit,
  Set<String> ignore = functionWords,
}) async {
  final segments = <int>{};
  final notes = <int>{};
  for (final ref in question.gold) {
    final (:kind, :id) = ref.resolve(seeded);
    if (kind == GoldKind.segment) segments.add(id);
    if (kind == GoldKind.note) notes.add(id);
  }

  final words = question.question
      .toLowerCase()
      .split(RegExp(r'[^\p{L}]+', unicode: true))
      .where((w) => w.length > 3 && !ignore.contains(w));
  for (final word in words) {
    final inSegments = await db.searchSegments('"$word"', limit).get();
    if (inSegments.any((hit) => segments.contains(hit.id))) return word;
    // Summaries count too: if a plain search of the notes already surfaces the
    // gold summary, single-shot retrieval answers this question and no
    // reformulation was needed.
    final inNotes = await db.searchNotes('"$word"', limit).get();
    if (inNotes.any((hit) => notes.contains(hit.id))) return word;
  }
  return null;
}
