/// The scorer the recogniser comparisons rest on, checked against cases
/// worked by hand.
library;

import 'package:flutter_test/flutter_test.dart';

import 'wer.dart';

void main() {
  List<String> w(String s) => normalizeWords(s);

  test('identical text has no errors', () {
    final result = wordErrorRate(w('the cat sat'), w('the cat sat'));
    expect(result.errors, 0);
    expect(result.wer, 0);
  });

  test('one substitution in four words is 25%', () {
    final result = wordErrorRate(w('the cat sat down'), w('the bat sat down'));
    expect(result.substitutions, 1);
    expect(result.wer, 0.25);
  });

  test('a dropped word is a deletion, an extra one an insertion', () {
    final dropped = wordErrorRate(w('the cat sat down'), w('the cat down'));
    expect(dropped.deletions, 1);
    expect(dropped.errors, 1);

    final extra = wordErrorRate(w('the cat sat'), w('the big cat sat'));
    expect(extra.insertions, 1);
    expect(extra.errors, 1);
  });

  test('the worked example: S1 D1 I1 over six words is 50%', () {
    // ref: a b c d e f · hyp: a x c e f g
    // b→x (S), d dropped (D), g added (I).
    final result = wordErrorRate(w('a b c d e f'), w('a x c e f g'));
    expect(result.substitutions, 1);
    expect(result.deletions, 1);
    expect(result.insertions, 1);
    expect(result.wer, closeTo(0.5, 1e-9));
  });

  test('case and punctuation are not errors', () {
    final result = wordErrorRate(
      w('HE SAID, "WELL... THAT\'S IT."'),
      w("He said well that’s it"),
    );
    expect(result.errors, 0);
  });

  test('an empty hypothesis deletes everything', () {
    final result = wordErrorRate(w('one two three'), const []);
    expect(result.deletions, 3);
    expect(result.wer, 1);
  });

  test('normalisation keeps apostrophes inside words only', () {
    expect(w("'tis the dogs' bone, isn't it"), [
      'tis',
      'the',
      'dogs',
      'bone',
      "isn't",
      'it',
    ]);
  });
}
