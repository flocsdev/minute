/// Putting words people and models wrote into an FTS5 `MATCH` expression.
///
/// Outside a double-quoted string, FTS5 reads every ASCII character except a
/// letter, a digit, `_` and U+001A as an operator or as a syntax error
/// (https://sqlite.org/fts5.html, "FTS5 Strings"). `follow-up` is a column
/// filter and `it's` does not parse. So text never reaches `MATCH` bare: it is
/// reduced to the words the index would cut it into and quoted.
library;

/// What the index keeps of a text: letters and digits of any script, with
/// their marks. `unicode61` (`search.drift`) breaks words at everything else.
final RegExp _indexedRun = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true);

/// [text] as one quoted phrase, or null when it has no word in it.
///
/// A phrase, because that is what the index made of the same text: "follow-up"
/// is stored as `follow` then `up`, so the phrase finds "follow-up" and
/// "follow up" and not every line with an "up" in it. No quote can survive
/// inside, so there is nothing to escape.
String? ftsPhrase(String text) {
  final words = _indexedRun.allMatches(text).map((m) => m[0]).join(' ');
  return words.isEmpty ? null : '"$words"';
}

/// A `MATCH` expression that is valid and finds nothing. An empty one is a
/// syntax error.
const String ftsMatchNothing = '""';

/// [match] with every word replaced by `x`, for a log.
///
/// A query is made of somebody's question, which a log may not carry
/// (`logging.dart`). Its operators and quoting are what a syntax error is
/// about.
String ftsShape(String match) => match.replaceAllMapped(
  _indexedRun,
  (m) => switch (m[0]) {
    final word? when ftsOperators.contains(word) => word,
    _ => 'x',
  },
);

/// The operators FTS5 accepts between two phrases. Upper case only.
const Set<String> ftsOperators = {'AND', 'OR', 'NOT'};

/// What a person has typed so far, as a `MATCH` expression, or null when there
/// is no word in it.
///
/// Every word has to be there, so each one typed narrows the results. (The
/// agent's `buildFtsQuery` asks for any of them instead: its words are a
/// model's guesses, and it reads only the best few hits.) The last word may
/// still be growing, so it matches the beginning of one.
///
/// Nothing typed is an operator. Each word goes in as an [ftsPhrase], and
/// `NOT` is a word like any other.
String? ftsAsTyped(String text) {
  final words = [
    for (final word in text.split(RegExp(r'\s+')))
      if (ftsPhrase(word) case final phrase?) (word: word, phrase: phrase),
  ];
  if (words.isEmpty) return null;

  final last = words.removeLast();
  final growing = {
    '${last.phrase}*',
    // Two letters are the start of a word however it is stored.
    if (last.word.length > 2)
      for (final ending in _stemmedEndings)
        for (var typed = 1; typed < ending.length; typed++)
          if (last.word.toLowerCase().endsWith(ending.substring(0, typed)))
            ?ftsPhrase('${last.word}${ending.substring(typed)}'),
  };
  return [
    for (final word in words) word.phrase,
    growing.length == 1 ? growing.first : '(${growing.join(' OR ')})',
  ].join(' AND ');
}

/// Endings the index drops from a word (`porter`, in `search.drift`).
///
/// "meeting" is stored as `meet`, which does not begin with "meetin": without
/// these a result would vanish while its last letters are typed, and come back
/// with the last one. So an ending that has been started is also looked up
/// finished, and the index takes it off again by itself.
const List<String> _stemmedEndings = [
  'ing',
  'ed',
  'es',
  'ies',
  'ation',
  'ion',
  'ity',
  'ment',
  'ness',
  'able',
  'ance',
  'ence',
  'ive',
  'ize',
  'al',
  'er',
  'ly',
];
