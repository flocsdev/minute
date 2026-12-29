/// The one sentence a summary is recognised by in the archive.
library;

/// How much of a summary the archive list reads for each row, in characters.
const int summaryOpeningLength = 200;

/// The first sentence of [opening], or null when there is nothing in it.
///
/// [opening] is the first [summaryOpeningLength] characters of a summary. When
/// no sentence ends in there it comes back whole, cut after a word if the
/// summary went on.
String? gistOf(String? opening) {
  final text = opening?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
  if (text.isEmpty) return null;

  for (final end in _sentenceEnd.allMatches(text)) {
    if (_closesSentence(text, end)) return text.substring(0, end.end);
  }

  // Counted as SQLite counts them, so an emoji is one.
  final goesOn = (opening?.runes.length ?? 0) >= summaryOpeningLength;
  if (!goesOn) return text;
  final lastWord = text.lastIndexOf(' ');
  final cut = lastWord < 0 ? text : text.substring(0, lastWord);
  return '${cut.replaceFirst(_danglingPunctuation, '')}…';
}

/// A mark that can end a sentence, with any quote or bracket that closes after
/// it. The full-width ones need no space behind them: the scripts that use them
/// do not write one.
final RegExp _sentenceEnd = RegExp(
  '(?:[.!?…]+["\'”’»)\\]]*(?= |\$))|(?:[。！？．]+[”’」』）]*)',
);

final RegExp _danglingPunctuation = RegExp(r'[\s,;:–—-]+$');

/// Whether the full stop at [end] is the end of a sentence and not of a short
/// form: "Dr. Okonkwo", "J. Marek", "approx. two days".
bool _closesSentence(String text, Match end) {
  if (end[0] != '.' || end.end == text.length) return true;

  final next = text.substring(end.end).trimLeft();
  final startsLower =
      next.isNotEmpty &&
      next[0] == next[0].toLowerCase() &&
      next[0] != next[0].toUpperCase();
  if (startsLower) return false;

  final before = text.substring(0, end.start);
  final word = before.substring(before.lastIndexOf(RegExp(r'[ (]')) + 1);
  return word.length > 1 && !_titles.contains(word);
}

const Set<String> _titles = {'Dr', 'Mr', 'Mrs', 'Ms', 'Prof', 'St'};
