/// What a person changed when they corrected a line, and whether the change is
/// one worth making every time.
///
/// Plain Dart, no widgets.
library;

/// One stretch of words replaced by another.
typedef WordChange = ({String wrong, String right});

/// The longest stretch, on either side, that can become a standing correction.
/// Past this it is a sentence someone rewrote, and it will not be misheard the
/// same way twice.
const int _maxWords = 4;

/// The longest single word that is not a rule by itself. "for" was misheard
/// before "hundred", and is right almost everywhere else.
const int _shortWord = 5;

/// [text] as a transcript holds it: one line, one space between words.
String asOneLine(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Finds [words] in a text as `ruleClean` replaces them: whole words, in any
/// case, exactly as they are spelled.
RegExp wholeWords(String words) => RegExp(
  '(?<![\\p{L}\\p{N}])${RegExp.escape(words)}(?![\\p{L}\\p{N}])',
  caseSensitive: false,
  unicode: true,
);

/// The single stretch of 1 to 4 words that [after] has in place of another in
/// [before], as a change that is safe to make in every transcript, or null when
/// there is none.
///
/// None is: nothing changed, words were only added or only removed, it changed
/// in more than one place, it starts a sentence, or its wrong side is not in
/// [heard], the line as it was recognised. A short word takes an unchanged
/// neighbour with it: “for hundred” to “four hundred”, never “for” to “four”.
///
/// Punctuation at the ends of a word is not part of the word, so a comma added
/// on the way does not hide a change and never becomes part of one.
WordChange? replacedWords(
  String before,
  String after, {
  required String heard,
}) {
  final old = asOneLine(before);
  final now = asOneLine(after);
  final oldWords = _wordsOf(old);
  final newWords = _wordsOf(now);

  var start = 0;
  while (start < oldWords.length &&
      start < newWords.length &&
      oldWords[start].word == newWords[start].word) {
    start++;
  }
  var oldEnd = oldWords.length;
  var newEnd = newWords.length;
  while (oldEnd > start &&
      newEnd > start &&
      oldWords[oldEnd - 1].word == newWords[newEnd - 1].word) {
    oldEnd--;
    newEnd--;
  }

  final wrong = oldWords.sublist(start, oldEnd);
  final right = newWords.sublist(start, newEnd);
  if (wrong.isEmpty || right.isEmpty) return null;
  if (wrong.length > _maxWords || right.length > _maxWords) return null;

  // A word that survived in the middle means the edit was on both sides of it.
  final kept = {for (final w in wrong) w.word};
  if (right.any((w) => kept.contains(w.word))) return null;

  String stretch(String line, List<_Word> words) =>
      line.substring(words.first.start, words.last.end);
  var from = start;
  var change = (wrong: stretch(old, wrong), right: stretch(now, right));

  if (wrong.length == 1 && wrong.single.word.runes.length <= _shortWord) {
    // What stands between the two words is taken from the line as it was: a
    // comma added there is not part of the change.
    if (_sameSentence(old, oldWords, oldEnd)) {
      final next = old.substring(wrong.single.end, oldWords[oldEnd].end);
      change = (wrong: '${change.wrong}$next', right: '${change.right}$next');
    } else if (_sameSentence(old, oldWords, start)) {
      from = start - 1;
      final previous = old.substring(oldWords[from].start, wrong.single.start);
      change = (
        wrong: '$previous${change.wrong}',
        right: '$previous${change.right}',
      );
    } else {
      return null;
    }
  }

  // The capital there belongs to the place and not to the word, and the rule
  // would carry it into the middle of every other sentence.
  if (!_sameSentence(old, oldWords, from)) return null;

  // Written without spaces, a whole sentence counts as one word.
  if (_unspacedScript.hasMatch(change.wrong)) return null;

  // The line on screen may be a model's wording. A rule for words the
  // recogniser never wrote would never match.
  if (!wholeWords(change.wrong).hasMatch(asOneLine(heard))) return null;
  return change;
}

/// Whether word [index] of [line] goes on the sentence of the word before it.
/// False at both ends of the line, where one of the two is missing.
bool _sameSentence(String line, List<_Word> words, int index) =>
    index > 0 &&
    index < words.length &&
    !_sentenceEnd.hasMatch(
      line.substring(words[index - 1].end, words[index].start),
    );

/// A word, and where it stands in its line.
typedef _Word = ({String word, int start, int end});

List<_Word> _wordsOf(String line) {
  final words = <_Word>[];
  for (final match in RegExp(r'\S+').allMatches(line)) {
    final token = match.group(0) ?? '';
    final lead = _punctuationBefore.matchAsPrefix(token)?.end ?? 0;
    // Nothing but punctuation: a dash between two words.
    if (lead == token.length) continue;
    final tail = _punctuationAfter.firstMatch(token)?.start ?? token.length;
    words.add((
      word: token.substring(lead, tail),
      start: match.start + lead,
      end: match.start + tail,
    ));
  }
  return words;
}

/// Sentence punctuation, named rather than "anything that is not a letter":
/// the marks in `C++`, `C#` and `100%` belong to the word.
const String _punctuation = r'''[.,;:!?…"'“”„‘’‚«»‹›()\[\]{}¿¡\-–—。，、！？：；「」]''';
final RegExp _punctuationBefore = RegExp('$_punctuation+');
final RegExp _punctuationAfter = RegExp('$_punctuation+\$');

/// The marks of [_punctuation] that end a sentence.
final RegExp _sentenceEnd = RegExp('[.!?…。！？]');

final RegExp _unspacedScript = RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Thai}'
  r'\p{Script=Lao}\p{Script=Khmer}\p{Script=Myanmar}]',
  unicode: true,
);
