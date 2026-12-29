/// Word error rate, for scoring a recogniser against a reference transcript.
///
/// Corpus-level, not per segment: the VAD cuts where it hears silence, not
/// where the reference's utterances end, so the only alignment that means
/// anything is the whole hypothesis against the whole reference.
///
/// Used on the host, against transcripts pulled from the phone
/// (`tool/score_wer.dart`). No model runs here.
library;

/// The outcome of one alignment.
class WerResult {
  const WerResult({
    required this.substitutions,
    required this.deletions,
    required this.insertions,
    required this.referenceWords,
  });

  final int substitutions;
  final int deletions;
  final int insertions;
  final int referenceWords;

  int get errors => substitutions + deletions + insertions;

  /// Errors over reference words. Can exceed 1 when the hypothesis inserts
  /// more than the reference holds; 0 for an empty reference with an empty
  /// hypothesis.
  double get wer => referenceWords == 0
      ? (insertions == 0 ? 0 : double.infinity)
      : errors / referenceWords;

  @override
  String toString() =>
      'WER ${(wer * 100).toStringAsFixed(2)}% '
      '(S $substitutions · D $deletions · I $insertions · '
      'N $referenceWords)';
}

/// Lower-cases, folds curly apostrophes, and strips everything that is not a
/// letter, a digit or an apostrophe inside a word.
///
/// Deliberately does **not** normalise numbers. LibriSpeech spells them out
/// and the recognisers here write digits, so "2026" costs the same errors in
/// every run — fine for comparing two settings of one recogniser, wrong for
/// quoting an absolute WER against a published one. Say which when reporting.
List<String> normalizeWords(String text) {
  final folded = text
      .toLowerCase()
      .replaceAll(RegExp('[‘’ʼ]'), "'")
      .replaceAll(RegExp(r"[^\p{L}\p{N}']+", unicode: true), ' ');
  return [
    for (final word in folded.split(' '))
      if (_trimApostrophes(word) case final w when w.isNotEmpty) w,
  ];
}

String _trimApostrophes(String word) => word.replaceAll(RegExp(r"^'+|'+$"), '');

/// Aligns [hypothesis] against [reference], both already normalised.
///
/// Levenshtein over words, two rows at a time, tracking the operation counts
/// alongside the cost so the breakdown comes out of the same pass. A
/// 15-minute set is a few thousand words a side — a few million cells.
WerResult wordErrorRate(List<String> reference, List<String> hypothesis) {
  final n = reference.length;
  final m = hypothesis.length;

  // Each cell: (cost, substitutions, deletions, insertions).
  var previous = List<_Cell>.generate(m + 1, (j) => _Cell(j, 0, 0, j));
  for (var i = 1; i <= n; i++) {
    final current = List<_Cell>.filled(m + 1, const _Cell(0, 0, 0, 0));
    current[0] = _Cell(i, 0, i, 0);
    for (var j = 1; j <= m; j++) {
      final same = reference[i - 1] == hypothesis[j - 1];
      final diagonal = previous[j - 1];
      final up = previous[j];
      final left = current[j - 1];

      var best = _Cell(
        diagonal.cost + (same ? 0 : 1),
        diagonal.substitutions + (same ? 0 : 1),
        diagonal.deletions,
        diagonal.insertions,
      );
      if (up.cost + 1 < best.cost) {
        best = _Cell(
          up.cost + 1,
          up.substitutions,
          up.deletions + 1,
          up.insertions,
        );
      }
      if (left.cost + 1 < best.cost) {
        best = _Cell(
          left.cost + 1,
          left.substitutions,
          left.deletions,
          left.insertions + 1,
        );
      }
      current[j] = best;
    }
    previous = current;
  }

  final end = previous[m];
  return WerResult(
    substitutions: end.substitutions,
    deletions: end.deletions,
    insertions: end.insertions,
    referenceWords: n,
  );
}

class _Cell {
  const _Cell(this.cost, this.substitutions, this.deletions, this.insertions);
  final int cost;
  final int substitutions;
  final int deletions;
  final int insertions;
}
