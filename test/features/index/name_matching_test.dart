import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/index/name_matching.dart';

void main() {
  group('normalizeName', () {
    test('lowercases and collapses punctuation', () {
      expect(normalizeName('Maya  Okonkwo'), 'maya okonkwo');
      expect(normalizeName('M.O.'), 'm o');
      expect(normalizeName('  Devrim—Şahin  '), 'devrim sahin');
    });

    test('folds diacritics the way the FTS tokenizer does', () {
      // `remove_diacritics 2` in search.drift makes `Şahin` findable by
      // someone typing `Sahin`. If this diverged, a name could be searchable
      // and unmatchable at the same time.
      expect(normalizeName('Şahin'), normalizeName('Sahin'));
      expect(normalizeName('Amaranta Villalobos'), 'amaranta villalobos');
      expect(normalizeName('Zoë'), 'zoe');
      expect(normalizeName('Straße'), 'strasse');
    });

    test('drops honorifics', () {
      expect(normalizeName('Dr. Okonkwo'), 'okonkwo');
      expect(normalizeName('Ms Maya Okonkwo'), 'maya okonkwo');
    });

    test('drops possessives without leaving a stray token', () {
      expect(normalizeName("Maya's"), 'maya');
      expect(normalizeName('Maya’s'), 'maya');
    });

    test('a name of pure punctuation normalizes to empty', () {
      expect(normalizeName('---'), '');
    });
  });

  group('initialsOf', () {
    test('takes the first letter of each token', () {
      expect(initialsOf('maya okonkwo'), 'mo');
      expect(initialsOf('amaranta villalobos toda'), 'avt');
    });

    test('a single name is its own initial', () {
      expect(initialsOf('maya'), 'm');
    });
  });

  group('jaroWinkler', () {
    test('identical strings score 1', () {
      expect(jaroWinkler('okonkwo', 'okonkwo'), 1.0);
    });

    test('is symmetric', () {
      expect(
        jaroWinkler('devrim', 'devrims'),
        closeTo(jaroWinkler('devrims', 'devrim'), 1e-12),
      );
    });

    test('rewards a shared prefix, which is where names agree', () {
      // The reason this is Jaro-Winkler and not Levenshtein: both pairs are one
      // edit apart, but names differ at the end far more often than the start.
      final suffixDiff = jaroWinkler('okonkwo', 'okonkw');
      final prefixDiff = jaroWinkler('okonkwo', 'konkwo');
      expect(suffixDiff, greaterThan(prefixDiff));
    });

    test('a one-character slip clears the auto threshold', () {
      // What AliasResolver.autoThreshold (0.97) is calibrated against.
      expect(jaroWinkler('sahin', 'shain'), lessThan(0.97));
      expect(jaroWinkler('okonkwo', 'okonkwo'), greaterThanOrEqualTo(0.97));
    });

    test('unrelated names score low', () {
      expect(jaroWinkler('maya', 'devrim'), lessThan(0.6));
    });

    test('an empty string scores 0 against anything', () {
      expect(jaroWinkler('', 'maya'), 0.0);
    });
  });

  group('matchQueryForNames', () {
    test('quotes every name as a phrase', () {
      expect(matchQueryForNames(['Maya Okonkwo']), '"Maya Okonkwo"');
    });

    test('joins alternatives with OR', () {
      expect(
        matchQueryForNames(['Maya Okonkwo', 'Maya']),
        '"Maya Okonkwo" OR "Maya"',
      );
    });

    test('strips punctuation that is FTS5 syntax', () {
      // A bare `M.O.` is a *syntax error* in FTS5, not a search for M.O. —
      // migration_test.dart pins that behaviour against real SQLite. Names are
      // data and must never reach MATCH as syntax.
      final query = matchQueryForNames(['M.O.']);
      expect(query, '"M O"');
      expect(query, isNot(contains('.')));
    });

    test('a name containing a quote cannot break out of the phrase', () {
      // The quote is stripped rather than escaped. Either would be safe; this
      // one is safe by construction, because no `"` survives to be balanced
      // against the ones the query builder wrote.
      final query = matchQueryForNames(['the "audit"']);
      expect(query, '"the audit"');
      expect('"'.allMatches(query).length, 2);
    });

    test('never emits a bare OR operator from a name', () {
      // "Maya OR Devrim" as one name must search for that phrase, not become
      // a disjunction — quoting is what guarantees it.
      expect(matchQueryForNames(['Maya OR Devrim']), '"Maya OR Devrim"');
    });

    test('keeps names in any script', () {
      expect(matchQueryForNames(['Анна Петрова']), '"Анна Петрова"');
      expect(matchQueryForNames(['Ελένη']), '"Ελένη"');
      expect(matchQueryForNames(['王伟']), '"王伟"');
      expect(matchQueryForNames(['Nguyễn Văn An']), '"Nguyễn Văn An"');
      // The same name with its accents as separate code points.
      expect(
        matchQueryForNames(['Nguye\u0302\u0303n']),
        '"Nguye\u0302\u0303n"',
      );
    });

    test('deduplicates', () {
      expect(matchQueryForNames(['Maya', 'Maya']), '"Maya"');
    });

    test('a name with nothing quotable yields an empty query', () {
      // Callers must read this as "do not run the query" — an empty MATCH
      // would be a syntax error, and a `*` would match the whole archive.
      expect(matchQueryForNames(['...']), isEmpty);
      expect(matchQueryForNames([]), isEmpty);
    });
  });
}
