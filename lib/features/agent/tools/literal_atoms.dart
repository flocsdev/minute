/// Turns a regular expression into an FTS5 prefilter, or admits it cannot.
///
/// `grep` is an FTS5 prefilter followed by a real `RegExp` pass
/// (`docs/eng/05-data-layer.md` §4). The prefilter needs terms that *must*
/// appear in any string the pattern matches. Getting that wrong is silent: the
/// tool returns "no matches" for a pattern that would have hit, and nothing
/// distinguishes that from a genuine absence.
///
/// **The fallback is what makes conservatism free.** When no atom can be
/// extracted safely, `grep` scans exhaustively instead. So a missed
/// optimization costs time, while a wrong atom costs correctness — and the
/// asymmetry means this extractor should refuse in every case it is not certain
/// about, which is most of them.
///
/// What it refuses, and why:
///
/// * **Anything containing `|` or `(`.** Reasoning about which branch of an
///   alternation must appear, through nesting and optional groups, is where a
///   subtly wrong extractor comes from.
/// * **Mid-word runs.** `.udit.` yields `udit`, which as an FTS5 term never
///   matches "audit" — FTS5 indexes whole tokens, so a fragment starting inside
///   a word matches nothing. The run has to begin at a word boundary.
/// * **Runs shorter than four characters.** Too common to narrow anything, and
///   the cost of a useless AND term is a query that returns nothing useful.
library;

/// The literal terms a match must contain, or an empty list when none is safe.
///
/// Returns bare terms; [buildMatchQuery] assembles the FTS5 expression.
List<String> extractLiteralAtoms(String pattern) {
  // An alternation or a group anywhere means any run might be optional.
  if (pattern.contains('|') || pattern.contains('(')) return const [];

  final atoms = <String>[];
  var index = 0;
  // Whether the position about to be read begins a word, as far as the pattern
  // can promise. True at the pattern start and after an explicit `\b`.
  var atWordStart = true;

  while (index < pattern.length) {
    final char = pattern[index];

    if (char == r'\') {
      if (index + 1 >= pattern.length) break;
      final escaped = pattern[index + 1];
      index += 2;

      // A guarantee only holds if the thing guaranteeing it must actually be
      // there. `\s+closes` promises a boundary before "closes"; `\s*closes`
      // promises nothing, because zero whitespace is allowed and the text may
      // read "auditcloses" as one token.
      final optional =
          index < pattern.length && _isOptionalQuantifier(pattern[index]);
      atWordStart = !optional && _escapeGuaranteesBoundary(escaped);

      // The quantifier belongs to the escape, not to what follows it. Reading it
      // as a separate character would reset the boundary flag that `\s+` just
      // established.
      index = _skipQuantifier(pattern, index);
      continue;
    }

    if (char == '^') {
      atWordStart = true;
      index++;
      continue;
    }

    if (_isWordChar(char)) {
      final start = index;
      while (index < pattern.length && _isWordChar(pattern[index])) {
        index++;
      }
      var run = pattern.substring(start, index);

      // A quantifier applies to the character immediately before it, so that
      // character may be absent or repeated and cannot be part of the atom.
      // `audit?` promises only `audi`; `audit*` and `audit{2}` the same.
      if (index < pattern.length && _isQuantifier(pattern[index])) {
        run = run.substring(0, run.length - 1);
      }
      index = _skipQuantifier(pattern, index);

      if (atWordStart && run.length >= 4) atoms.add(run.toLowerCase());

      // Whatever follows a word run is not a word start unless something later
      // says so — a `.` or `\w` could match a word character and continue the
      // token, which is what makes the next run mid-word.
      atWordStart = false;
      continue;
    }

    // A separator in the pattern (space, `-`, `,`) does start a new token in the
    // text. Anything that could match a word character does not.
    final startsToken = _startsNewToken(char);
    index++;
    final quantified = index < pattern.length && _isOptionalQuantifier(pattern[index]);
    atWordStart = startsToken && !quantified;
    index = _skipQuantifier(pattern, index);
  }

  return atoms;
}

/// The FTS5 MATCH expression for [atoms], or null when there is nothing safe.
///
/// Terms are ANDed because every atom must appear, and made prefixes because the
/// pattern may continue past the run — `audit` in `\baudits?\b` should still
/// find "audits". A prefix term is always at least as permissive as the exact
/// one, which is the direction that keeps the prefilter safe.
String? buildMatchQuery(List<String> atoms) {
  if (atoms.isEmpty) return null;
  // Duplicates are harmless but pointless, and order is stable so the eval
  // harness can compare queries across runs.
  final unique = <String>{...atoms}.toList();
  return unique.map((atom) => '"$atom"*').join(' AND ');
}

/// Whether [pattern] risks catastrophic backtracking badly enough to refuse.
///
/// A nested quantifier — `(a+)+`, `(a*)*` — is the classic shape, and the model
/// writes the pattern here, so this is reachable. Segments are short (a couple
/// of hundred characters), which bounds the damage in practice rather than in
/// theory; this catches the case where it would not.
///
/// Patterns containing `(` are already refused a prefilter above, so this is
/// about refusing to *run* them at all.
bool looksCatastrophic(String pattern) =>
    _nestedQuantifier.hasMatch(pattern);

final RegExp _nestedQuantifier = RegExp(r'\([^()]*[+*][^()]*\)\s*[+*]');

bool _isWordChar(String char) {
  final code = char.codeUnitAt(0);
  return (code >= 0x30 && code <= 0x39) || // 0-9
      (code >= 0x41 && code <= 0x5A) || // A-Z
      (code >= 0x61 && code <= 0x7A); // a-z
}

bool _isQuantifier(String char) =>
    char == '?' || char == '*' || char == '{';

/// Advances past a quantifier at [index], if there is one.
///
/// Handles `+`, `*`, `?`, `{m,n}` and a trailing lazy/possessive `?` or `+`. The
/// quantifier belongs to the element before it, so consuming it here is what
/// stops the main loop from reading it as a character in its own right — which
/// would reset a boundary the preceding `\s+` had just established.
int _skipQuantifier(String pattern, int index) {
  if (index >= pattern.length) return index;

  var next = index;
  final char = pattern[next];
  if (char == '+' || char == '*' || char == '?') {
    next++;
  } else if (char == '{') {
    final close = pattern.indexOf('}', next);
    if (close == -1) return index;
    next = close + 1;
  } else {
    return index;
  }

  // `a+?` (lazy) and `a++` (possessive) — the extra character is still part of
  // the quantifier.
  if (next < pattern.length &&
      (pattern[next] == '?' || pattern[next] == '+')) {
    next++;
  }
  return next;
}

/// A quantifier that permits *zero* occurrences, so nothing before it is
/// guaranteed. `{` is treated as optional without reading the bounds — `{2,}`
/// does guarantee two, but parsing that to save one prefilter is not worth a
/// class of silent bug.
bool _isOptionalQuantifier(String char) =>
    char == '?' || char == '*' || char == '{';

/// Whether `\<escaped>` guarantees a token boundary in the matched text.
///
/// The tokenizer is `unicode61` (`search.drift`), which splits on anything that
/// is not a letter or a digit. So whitespace and any literal punctuation are
/// boundaries; `\d`, `\w` and `\S` are not, because each can match a character
/// that continues the token.
bool _escapeGuaranteesBoundary(String escaped) {
  // Zero-width, and its entire meaning is "a word boundary is here".
  if (escaped == 'b') return true;
  // Classes that can only match separators.
  if (const {'s', 'W', 'n', 't', 'r', 'f', 'v'}.contains(escaped)) return true;
  // An escaped non-alphanumeric is that literal character — `\.`, `\-`, `\/`.
  return !_isWordChar(escaped);
}

/// Characters that, appearing literally in the pattern, guarantee the text has a
/// token boundary there.
///
/// Two deliberate absences. `.` matches *any* character, word characters
/// included, so `audit.closes` may match `auditXcloses` as one token and
/// `closes` would not be at a token start. `?` is a metacharacter rather than a
/// literal — reaching here with one means the pattern is malformed, and guessing
/// "boundary" would be the permissive direction in a file whose entire
/// discipline is to guess the conservative one.
bool _startsNewToken(String char) => const {
  ' ', '\t', '\n', '-', ',', ';', ':', '!', '/', '"', "'", '<', '>', '=', '~',
}.contains(char);
