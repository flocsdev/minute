import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/fts_query.dart';

/// What the Archive's search field hands to `MATCH`. That each of these also
/// *runs* is in `archive_search_test.dart`; the agent's query, which shares
/// [ftsPhrase], is pinned in `tools_test.dart`.
void main() {
  test('every word is needed, and the last may still be growing', () {
    expect(ftsAsTyped('kitchen wa'), '"kitchen" AND "wa"*');
    expect(ftsAsTyped('  kitchen   wall '), startsWith('"kitchen" AND '));
    expect(ftsAsTyped('wa'), '"wa"*');
  });

  test('an ending that was started is also looked up finished', () {
    // The index has `meet` for "meeting", which "meetin" is not the start of.
    expect(ftsAsTyped('meetin'), contains('"meeting"'));
    expect(ftsAsTyped('meetin'), startsWith('("meetin"* OR '));
  });

  test('an operator is a word', () {
    expect(ftsAsTyped('NOT wall'), startsWith('"NOT" AND '));
    expect(ftsAsTyped('a OR b'), '"a" AND "OR" AND "b"*');
  });

  test('nothing typed is no query', () {
    for (final nothing in ['', '  ', '"', '- : *', '()']) {
      expect(ftsAsTyped(nothing), isNull, reason: nothing);
    }
  });
}
