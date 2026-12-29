/// Comparing names people actually say.
///
/// Pure Dart — no drift, no Flutter, no isolate assumptions. The precedent is
/// `speaker_resolver.dart`, which keeps `cosineDistance` in the same shape and
/// for the same reason: the interesting decisions in this feature are all
/// threshold decisions, and a threshold you cannot exercise in a unit test is a
/// threshold nobody will ever re-tune.
///
/// A transcript calls one person "Maya", "Maya Okonkwo", "M.O." and — because a
/// recognizer heard it — "Maia". The index has to decide which of those are the
/// same person, and it has to be *wrong quietly*: a miss creates a duplicate
/// entry someone can merge, a false merge poisons a record and compounds
/// (risk 7 in `docs/eng/09-risks.md`). Everything here is tuned to prefer the
/// duplicate.
library;

import '../../core/db/fts_query.dart';

/// Titles that are never part of a name.
///
/// Deliberately short. Every entry is a word that could otherwise be somebody's
/// actual name in some language, so this list buys accuracy on the common case
/// and pays for it on the rare one — which is the right trade only while it
/// stays this size.
const Set<String> _honorifics = {
  'mr',
  'mrs',
  'ms',
  'miss',
  'dr',
  'prof',
  'sir',
};

/// Folds a surface name to its comparison form.
///
/// Lowercased, diacritics folded, honorifics and possessives dropped,
/// everything non-alphanumeric collapsed to single spaces.
///
/// The diacritic folding is deliberate and matches `remove_diacritics 2` in
/// `search.drift`, so a name that is *findable* by search is also *matchable*
/// by the resolver. That is the opposite of what `slugify` does, and both are
/// right: a slug is an address, where a collision corrupts an entry; a
/// normalized name is a lookup key, where a collision is a question worth
/// asking.
String normalizeName(String raw) {
  final folded = foldDiacritics(raw.toLowerCase());

  // Possessives before punctuation stripping, or `maya's` becomes `maya s`
  // and picks up a token that is not part of anyone's name.
  final withoutPossessive = folded.replaceAll(RegExp(r"['’]s\b"), '');

  final collapsed = withoutPossessive
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();

  final tokens = collapsed
      .split(' ')
      .where((t) => t.isNotEmpty && !_honorifics.contains(t))
      .toList();

  return tokens.join(' ');
}

List<String> nameTokens(String normalized) =>
    normalized.split(' ').where((t) => t.isNotEmpty).toList();

/// `maya okonkwo` → `mo`. What "M.O." normalizes toward.
String initialsOf(String normalized) =>
    nameTokens(normalized).map((t) => t[0]).join();

/// Jaro–Winkler similarity in `[0, 1]`, 1.0 being identical.
///
/// Chosen over Levenshtein because names differ at the **end** far more often
/// than at the start — `Devrim`/`Devrims`, `Okonkwo`/`Okonkw`, every clipped or
/// mis-heard surname — and Winkler's prefix bonus is exactly that prior. It is
/// also bounded and scale-free, so one threshold works for a 3-letter name and
/// a 20-letter one, which an edit *distance* cannot do.
double jaroWinkler(String a, String b) {
  final jaro = _jaro(a, b);
  if (jaro == 0) return 0;

  // Winkler's bonus, capped at 4 characters and applied at the standard 0.1
  // scaling factor.
  var prefix = 0;
  final limit = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < limit && i < 4; i++) {
    if (a[i] != b[i]) break;
    prefix++;
  }

  return jaro + prefix * 0.1 * (1 - jaro);
}

double _jaro(String a, String b) {
  if (a == b) return 1;
  if (a.isEmpty || b.isEmpty) return 0;

  final window = (a.length > b.length ? a.length : b.length) ~/ 2 - 1;
  final matchWindow = window < 0 ? 0 : window;

  final aMatched = List<bool>.filled(a.length, false);
  final bMatched = List<bool>.filled(b.length, false);

  var matches = 0;
  for (var i = 0; i < a.length; i++) {
    final start = i - matchWindow < 0 ? 0 : i - matchWindow;
    final end = i + matchWindow + 1 > b.length ? b.length : i + matchWindow + 1;
    for (var j = start; j < end; j++) {
      if (bMatched[j] || a[i] != b[j]) continue;
      aMatched[i] = true;
      bMatched[j] = true;
      matches++;
      break;
    }
  }
  if (matches == 0) return 0;

  // Transpositions: matched characters that arrive in a different order.
  var transpositions = 0;
  var k = 0;
  for (var i = 0; i < a.length; i++) {
    if (!aMatched[i]) continue;
    while (!bMatched[k]) {
      k++;
    }
    if (a[i] != b[k]) transpositions++;
    k++;
  }

  final m = matches.toDouble();
  return (m / a.length + m / b.length + (m - transpositions / 2) / m) / 3;
}

/// An FTS5 query matching any of [names] as a phrase.
///
/// Every name is quoted, and that is not cosmetic: FTS5's query language treats
/// `.`, `-`, `*`, `:`, `^`, `(` and `"` as syntax, so an unquoted `M.O.` is a
/// **syntax error** and an unquoted `Maya OR Devrim` is an operator. Names are
/// data. Passing one to `MATCH` unquoted is the same class of mistake as
/// building SQL by concatenation, and it fails the same way — loudly on the
/// punctuated names, silently on the ones that happen to parse.
///
/// Returns an empty string when nothing survives, which callers must treat as
/// "do not run the query" rather than "match everything".
String matchQueryForNames(Iterable<String> names) =>
    {for (final name in names) ?ftsPhrase(name)}.join(' OR ');

/// Latin-1/Latin Extended-A folding, matching `remove_diacritics 2`.
///
/// A table rather than a package: `intl` does not expose this, and the
/// alternative is a dependency for one function whose behaviour has to stay
/// pinned to whatever SQLite's tokenizer does anyway.
String foldDiacritics(String input) {
  final buffer = StringBuffer();
  for (final rune in input.runes) {
    final char = String.fromCharCode(rune);
    buffer.write(_foldMap[char] ?? char);
  }
  return buffer.toString();
}

const Map<String, String> _foldMap = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ā': 'a',
  'ă': 'a', 'ą': 'a',
  'ç': 'c', 'ć': 'c', 'ĉ': 'c', 'ċ': 'c', 'č': 'c',
  'ď': 'd', 'đ': 'd',
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ĕ': 'e', 'ė': 'e',
  'ę': 'e', 'ě': 'e',
  'ĝ': 'g', 'ğ': 'g', 'ġ': 'g', 'ģ': 'g',
  'ĥ': 'h', 'ħ': 'h',
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ĩ': 'i', 'ī': 'i', 'ĭ': 'i',
  'į': 'i', 'ı': 'i',
  'ĵ': 'j', 'ķ': 'k',
  'ĺ': 'l', 'ļ': 'l', 'ľ': 'l', 'ł': 'l',
  'ñ': 'n', 'ń': 'n', 'ņ': 'n', 'ň': 'n',
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o', 'ō': 'o',
  'ŏ': 'o', 'ő': 'o',
  'ŕ': 'r', 'ŗ': 'r', 'ř': 'r',
  'ś': 's', 'ŝ': 's', 'ş': 's', 'š': 's',
  'ţ': 't', 'ť': 't', 'ŧ': 't',
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ũ': 'u', 'ū': 'u', 'ŭ': 'u',
  'ů': 'u', 'ű': 'u', 'ų': 'u',
  'ŵ': 'w', 'ý': 'y', 'ÿ': 'y', 'ŷ': 'y',
  'ź': 'z', 'ż': 'z', 'ž': 'z',
  'æ': 'ae', 'œ': 'oe', 'ß': 'ss', 'þ': 'th', 'ð': 'd',
};
