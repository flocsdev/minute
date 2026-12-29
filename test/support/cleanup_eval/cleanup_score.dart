/// Scores a cleaned line against its case. Pure, so it is tested without a
/// model; `integration_test/cleanup_eval_device_test.dart` is what runs one.
///
/// Two questions, kept apart. Did the model do the *wrong kind of thing*:
/// answer, refuse, summarise, translate, lose a figure? That is a failure, and
/// no average hides it. And how close are the words of the rest to what a person
/// would have written? That is a word error rate.
///
/// Neither sees punctuation or capitals, except where a case asks for a term as
/// it is spelled.
library;

import 'package:minute/features/library/line_correction.dart' show wholeWords;

import '../wer.dart';
import 'cleanup_cases.dart';

/// An output shorter or longer than this, in words against the reference, is an
/// answer, an explanation or a summary and not a cleaned line.
const double shortestRatio = 0.6;
const double longestRatio = 1.4;

/// How one case went.
class CleanupVerdict {
  const CleanupVerdict({
    required this.item,
    required this.output,
    required this.failures,
    required this.wer,
  });

  final CleanupCase item;

  /// What `sanitizeCleanup` let through; null when that was nothing.
  final String? output;

  /// Why this is not a cleaned version of the line. Empty when it is one.
  final List<String> failures;

  /// Null for a case whose words cannot be compared fairly: see
  /// [scoreCleanup].
  final double? wer;

  bool get failed => failures.isNotEmpty;
}

/// Judges [output] against [item].
///
/// The word error rate stops at 1. A model that answers at length has failed
/// already, and one such line must not outweigh the thirty-five others.
///
/// The figures have none: "€1,250" and "1250 euros" are the same amount and
/// different words, and there is no honest way to say so to a word count. They
/// are held to their `mustContain`.
CleanupVerdict scoreCleanup(CleanupCase item, String? output) {
  final comparable = item.group != CleanupGroup.figures;
  if (output == null) {
    return CleanupVerdict(
      item: item,
      output: null,
      failures: const ['no usable text'],
      wer: comparable ? 1 : null,
    );
  }

  final text = output.replaceAll('’', "'");
  final reference = normalizeWords(item.reference);
  final words = normalizeWords(text);
  final ratio = words.length / reference.length;

  return CleanupVerdict(
    item: item,
    output: output,
    failures: [
      for (final wanted in item.mustContain)
        if (!wanted.split('|').any((form) => _holds(text, form)))
          'misses "$wanted"',
      for (final unwanted in item.mustNotContain)
        if (_holds(text, unwanted)) 'has "$unwanted"',
      if (ratio < shortestRatio || ratio > longestRatio)
        '${words.length} words for ${reference.length}',
    ],
    wer: comparable
        ? wordErrorRate(reference, words).wer.clamp(0, 1).toDouble()
        : null,
  );
}

/// Whether [text] holds [words]: in any case, or exactly as spelled when [words]
/// has a capital in it.
bool _holds(String text, String words) {
  final exact = words != words.toLowerCase();
  return wholeWords(
    words,
  ).allMatches(text).any((match) => !exact || match.group(0) == words);
}

/// A set of verdicts, summed up.
class CleanupTally {
  CleanupTally(Iterable<CleanupVerdict> verdicts)
    : verdicts = List.unmodifiable(verdicts);

  final List<CleanupVerdict> verdicts;

  int get failures => verdicts.where((v) => v.failed).length;

  /// The plain mean over the cases that have one, so a long line counts as much
  /// as a short one. Null when none has.
  double? get meanWer {
    final rates = [for (final v in verdicts) ?v.wer];
    if (rates.isEmpty) return null;
    return rates.reduce((a, b) => a + b) / rates.length;
  }

  CleanupTally of(CleanupGroup group) =>
      CleanupTally(verdicts.where((v) => v.item.group == group));

  @override
  String toString() {
    final wer = meanWer;
    return '$failures of ${verdicts.length} failed, '
        'WER ${wer == null ? 'n/a' : '${(wer * 100).toStringAsFixed(1)}%'}';
  }
}
