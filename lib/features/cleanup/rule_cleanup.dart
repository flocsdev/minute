/// Cleanup that needs no model.
///
/// The LLM cleanup pass rewrites the whole transcript one generated token at a
/// time, which makes it the most expensive thing this app does — on a phone
/// CPU, minutes for a meeting, before the summary could even start. Two of its
/// rules never needed a model: deleting the noises people make while thinking,
/// and applying the user's own correction list. This does exactly those, in
/// microseconds, as each segment is written, so a transcript reads cleaner the
/// moment it exists and the summary can start the moment Stop is pressed.
///
/// Deliberately timid. It deletes only sounds that never carry meaning — not
/// "like", "you know" or "sort of", which sometimes do — and it never touches
/// "mhm" or "mm-hmm", which mean *yes*. The model pass is still there, on
/// demand or after every recording if the user asks for it, for the rewriting
/// rules can't do.
library;

import '../../core/logging.dart';
import '../library/line_correction.dart' show wholeWords;
import '../library/recording.dart' show Correction, NewSegment;
import '../library/recording_repository.dart';

/// Hesitation sounds. Whole words only, any repetition of the letters.
///
/// Bounded by lookarounds rather than `\b`, which counts a hyphen as a
/// boundary — so `\bhmm\b` matched inside "mm-hmm" and turned a yes into
/// "mm-".
final RegExp _hesitation = RegExp(
  r'(?<![\p{L}\p{N}-])(?:u+m+|u+h+|uhm+|erm+|hmm+)(?![\p{L}\p{N}-])[,.…]*\s*',
  caseSensitive: false,
  unicode: true,
);

/// A word said twice in a row — the stutter, not the grammar.
final RegExp _doubled = RegExp(
  r"\b([\p{L}']+)(?:[\s,]+\1\b)+",
  caseSensitive: false,
  unicode: true,
);

/// Doubles that are grammatical: "I knew that that was wrong", "she had had
/// enough". Collapsing them would change what was said.
const Set<String> _legitimateDoubles = {'that', 'had', 'is', 'do'};

/// Applies the deterministic cleanup rules to one segment.
///
/// Returns null when nothing changed or nothing would be left — a segment that
/// was only "um" keeps its raw text rather than becoming blank, because cleanup
/// must never be able to lose the record.
String? ruleClean(String text, List<Correction> corrections) {
  var out = text.replaceAll(_hesitation, '');

  out = out.replaceAllMapped(_doubled, (match) {
    final word = match.group(1)!;
    return _legitimateDoubles.contains(word.toLowerCase())
        ? match.group(0)!
        : word;
  });

  for (final correction in corrections) {
    out = _applyCorrection(out, correction);
  }

  out = out
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'\s+([,.!?;:])'), r'$1')
      .replaceAll(RegExp(r'^[,.;:\s]+'), '')
      .trim();

  if (out.isEmpty) return null;

  // Deleting a leading "Um," leaves the sentence starting lowercase.
  final startedCapital = RegExp(r'^\s*\p{Lu}', unicode: true).hasMatch(text);
  if (startedCapital) out = out[0].toUpperCase() + out.substring(1);

  return out == text.trim() ? null : out;
}

String _applyCorrection(String text, Correction correction) {
  final right = correction.right.trim();
  if (right.isEmpty) return text;
  // A preferred spelling has no misheard form: it is matched as itself, in
  // any case, and written back the way the user spelled it.
  final from = correction.isPreferredSpelling ? right : correction.wrong.trim();
  if (from.isEmpty) return text;

  return text.replaceAll(wholeWords(from), right);
}

/// Writes rule-cleaned text for segments as they are stored.
///
/// Shared by live capture and deferred transcription — the two places segments
/// are written. Failures are logged and swallowed: the raw transcript is
/// already stored, and this only ever adds a cleaner copy beside it.
class RuleCleanup {
  RuleCleanup(this._repository);

  final RecordingRepository _repository;

  /// Read once per recording. A correction added mid-meeting applies from the
  /// next recording — the same rule the LLM prefix follows. One entry, because
  /// segments arrive for one recording at a time.
  int? _hintsFor;
  Future<List<Correction>>? _hints;

  Future<void> apply(int recordingId, List<NewSegment> rows) async {
    try {
      if (_hintsFor != recordingId || _hints == null) {
        _hintsFor = recordingId;
        _hints = _repository.corrections();
      }
      final hints = await _hints!;
      for (final row in rows) {
        if (row.isGap) continue;
        final cleaned = ruleClean(row.text, hints);
        if (cleaned == null) continue;
        await _repository.setCleanedText(recordingId, row.idx, cleaned);
      }
    } on Object catch (error) {
      // A hint read that failed must not stick for the rest of the recording.
      _hints = null;
      logWarning('cleanup', 'rule cleanup for $recordingId failed', error);
    }
  }
}
