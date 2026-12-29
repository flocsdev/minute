import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/agent/tools/literal_atoms.dart';

/// The extractor, and every case where it must refuse.
///
/// A wrong atom is silent: `grep` reports "no matches" for a pattern that would
/// have hit, and nothing distinguishes that from a genuine absence. Because the
/// exhaustive fallback is always correct, refusing costs only time — so the
/// refusals below are the point of the file, not its edge cases.
void main() {
  group('extracts what must appear', () {
    test('a plain word', () {
      expect(extractLiteralAtoms('audit'), ['audit']);
    });

    test('lowercases, since FTS5 terms are case-folded', () {
      expect(extractLiteralAtoms('Audit'), ['audit']);
    });

    test('two words separated by a real separator', () {
      expect(
        extractLiteralAtoms(r'audit\s+closes'),
        ['audit', 'closes'],
      );
      expect(extractLiteralAtoms('audit closes'), ['audit', 'closes']);
      expect(extractLiteralAtoms('audit-closes'), ['audit', 'closes']);
    });

    test('an anchored word', () {
      expect(extractLiteralAtoms(r'^audit'), ['audit']);
      expect(extractLiteralAtoms(r'\baudit\b'), ['audit']);
    });

    test('a word followed by a class', () {
      expect(extractLiteralAtoms(r'audit\d+'), ['audit']);
    });

    test('a word after a word-boundary escape', () {
      expect(
        extractLiteralAtoms(r'\bmigration\b.*\bblocked\b'),
        ['migration', 'blocked'],
      );
    });
  });

  group('drops a quantified final character', () {
    test('optional', () {
      // `audits?` matches "audit", so the `s` cannot be required.
      expect(extractLiteralAtoms('audits?'), ['audit']);
    });

    test('star', () {
      expect(extractLiteralAtoms('audits*'), ['audit']);
    });

    test('a counted repetition', () {
      expect(extractLiteralAtoms('audit{2}'), ['audi']);
    });

    test('and the run falling under four characters drops entirely', () {
      // `\bcats?\b` promises only `cat`, which is too short to narrow anything.
      expect(extractLiteralAtoms(r'\bcats?\b'), isEmpty);
    });
  });

  group('refuses when it cannot be certain', () {
    test('an alternation, anywhere', () {
      // Reasoning about which branch must appear is where a subtly wrong
      // extractor comes from.
      expect(extractLiteralAtoms('audit|review'), isEmpty);
      expect(extractLiteralAtoms(r'\baudit\b|\bcompliance\b'), isEmpty);
    });

    test('a group, even without an alternation', () {
      expect(extractLiteralAtoms('(audit)'), isEmpty);
      expect(extractLiteralAtoms('the (audit) closes'), isEmpty);
    });

    test('a mid-word run', () {
      // `udit` as an FTS5 term never matches "audit" — the index holds whole
      // tokens, so a fragment starting inside a word matches nothing. This is
      // the refusal that would otherwise return a confident falsehood.
      expect(extractLiteralAtoms('.udit.'), isEmpty);
      expect(extractLiteralAtoms(r'\w+audit'), isEmpty);
    });

    test('a run after a dot, because a dot matches word characters too', () {
      // `audit.closes` may match `auditXcloses`, one token, in which case
      // `closes` is not at a token start.
      expect(extractLiteralAtoms('audit.closes'), ['audit']);
    });

    test('a pure character class', () {
      expect(extractLiteralAtoms(r'\d{4}'), isEmpty);
      expect(extractLiteralAtoms(r'[A-Z]{2,}'), isEmpty);
      expect(extractLiteralAtoms(r'\s+'), isEmpty);
    });

    test('runs shorter than four characters', () {
      expect(extractLiteralAtoms('the'), isEmpty);
      expect(extractLiteralAtoms('a b c'), isEmpty);
    });

    test('a trailing backslash does not walk off the end', () {
      expect(() => extractLiteralAtoms('audit\\'), returnsNormally);
      expect(extractLiteralAtoms('audit\\'), ['audit']);
    });

    test('an empty pattern', () {
      expect(extractLiteralAtoms(''), isEmpty);
    });
  });

  group('buildMatchQuery', () {
    test('is null when there is nothing safe, which is the fallback signal', () {
      expect(buildMatchQuery(const []), isNull);
    });

    test('ANDs the atoms, because every one must appear', () {
      expect(
        buildMatchQuery(const ['audit', 'closes']),
        '"audit"* AND "closes"*',
      );
    });

    test('makes terms prefixes so the pattern may continue past the run', () {
      // `\baudits?\b` yields `audit`, and the text may say "audits". An exact
      // term would miss it; a prefix term is always at least as permissive,
      // which is the direction that keeps the prefilter safe.
      expect(buildMatchQuery(const ['audit']), '"audit"*');
    });

    test('drops duplicates but keeps order stable', () {
      expect(
        buildMatchQuery(const ['audit', 'closes', 'audit']),
        '"audit"* AND "closes"*',
      );
    });
  });

  group('end to end, pattern to query', () {
    test('a realistic pattern narrows', () {
      final atoms = extractLiteralAtoms(r'\baudit\b.*\bclos\w+');
      expect(buildMatchQuery(atoms), '"audit"* AND "clos"*');
    });

    test('a numeric pattern falls through to the exhaustive scan', () {
      expect(buildMatchQuery(extractLiteralAtoms(r'\d{4}-\d{2}')), isNull);
    });
  });

  group('looksCatastrophic', () {
    test('catches a nested quantifier', () {
      // The model writes these patterns, so this is reachable rather than
      // theoretical.
      expect(looksCatastrophic('(a+)+'), isTrue);
      expect(looksCatastrophic('(a*)*'), isTrue);
      expect(looksCatastrophic(r'(\w+\s?)+'), isTrue);
    });

    test('leaves an ordinary quantified group alone', () {
      expect(looksCatastrophic('(audit)'), isFalse);
      expect(looksCatastrophic(r'audit\s+closes'), isFalse);
      expect(looksCatastrophic(r'\baudit\b'), isFalse);
    });

    test('a single quantifier outside a group is fine', () {
      expect(looksCatastrophic(r'\w+'), isFalse);
      expect(looksCatastrophic('audits?'), isFalse);
    });
  });
}
