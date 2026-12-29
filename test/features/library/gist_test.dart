import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/library/gist.dart';

void main() {
  test('is the first sentence, with the mark that ends it', () {
    for (final (opening, gist) in const [
      ('The wall comes out first. Then the floor.', 'The wall comes out first.'),
      ('Who orders the window? Maya does.', 'Who orders the window?'),
      ('Ship it! No more changes.', 'Ship it!'),
      ('They stopped there… and went on later.', 'They stopped there…'),
      ('Really?! Yes.', 'Really?!'),
      ('He said “not before Friday.” Maya agreed.',
          'He said “not before Friday.”'),
      ('One sentence and no more.', 'One sentence and no more.'),
      ('No mark at all', 'No mark at all'),
    ]) {
      expect(gistOf(opening), gist);
    }
  });

  test('a full-width mark ends one without a space behind it', () {
    expect(gistOf('壁を先に壊します。次に床です。'), '壁を先に壊します。');
    expect(gistOf('谁来订窗户？玛雅。'), '谁来订窗户？');
  });

  test('a full stop inside a sentence does not end it', () {
    for (final opening in const [
      'Dr. Okonkwo asked for 3.5 days more. Agreed.',
      'J. Marek sends v2.1 to example.com today. Then we wait.',
      'It takes approx. two days with the valve closed. Or three.',
    ]) {
      expect(gistOf(opening), opening.substring(0, opening.indexOf('. ', 20) + 1));
    }
  });

  test('is one line, however the summary was broken up', () {
    expect(gistOf('  The wall\n\ncomes  out. Next.'), 'The wall comes out.');
  });

  test('without an end in reach it is cut after a word, and says so', () {
    final long = 'windows and doors, ' * 20;
    final gist = gistOf(long.substring(0, summaryOpeningLength));
    expect(gist, endsWith('…'));
    expect(gist, isNot(endsWith(',…')));
    expect(long, startsWith(gist!.substring(0, gist.length - 1)));
    expect(gist.length, lessThanOrEqualTo(summaryOpeningLength + 1));

    final unbroken = 'x' * summaryOpeningLength;
    expect(gistOf(unbroken), '$unbroken…');
  });

  test('nothing written is no gist', () {
    for (final nothing in [null, '', ' \n ']) {
      expect(gistOf(nothing), isNull);
    }
  });
}
