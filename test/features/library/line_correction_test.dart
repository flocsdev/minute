/// Which edits to a line are worth offering as a standing correction.
///
/// The offer rewrites every future transcript, so the rule is strict: one
/// stretch of a few words in place of another, and nothing that only looks
/// like it.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/library/line_correction.dart';

void main() {
  /// [heard] is the line itself unless a test is about the difference.
  (String, String)? change(String before, String after, {String? heard}) =>
      switch (replacedWords(before, after, heard: heard ?? before)) {
        null => null,
        (:final wrong, :final right) => (wrong, right),
      };

  group('one stretch replaced', () {
    test('a word', () {
      expect(change('so ask shaheen about it', 'so ask Şahin about it'), (
        'shaheen',
        'Şahin',
      ));
    });

    test('several words, and a different number of them', () {
      expect(change('ask dev rim shaheen today', 'ask Devrim Şahin today'), (
        'dev rim shaheen',
        'Devrim Şahin',
      ));
      expect(change('in the note book', 'in the notebook'), (
        'note book',
        'notebook',
      ));
    });

    test('letter case is a change: names are misheard that way', () {
      expect(change('so ask william now', 'so ask William now'), (
        'william',
        'William',
      ));
    });

    test('four words are the most, on either side', () {
      expect(change('x a b c d y', 'x e y'), ('a b c d', 'e'));
      expect(change('x a b c d f y', 'x e y'), isNull);
      expect(change('x a y', 'x b c d e f y'), isNull);
    });
  });

  group('a short word is never a rule by itself', () {
    test('it takes the word after it', () {
      expect(change('it is for hundred euros', 'it is four hundred euros'), (
        'for hundred',
        'four hundred',
      ));
    });

    test('at the end of a sentence, the word before it', () {
      expect(change('it is one hundred for', 'it is one hundred four'), (
        'hundred for',
        'hundred four',
      ));
      expect(
        change('it is hundred for. We agreed', 'it is hundred four. We agreed'),
        ('hundred for', 'hundred four'),
      );
    });

    test('and is not offered with no word beside it', () {
      expect(change('for', 'four'), isNull);
      expect(change('So. for. We agreed', 'So. four. We agreed'), isNull);
    });

    test('nor with one that begins the sentence, and has its capital', () {
      expect(change('Ask dev.', 'Ask Dee.'), isNull);
      expect(change('We agreed. Ask dev.', 'We agreed. Ask Dee.'), isNull);
    });

    test('five letters are short, six are not', () {
      expect(change('so ask shawn now', 'so ask Sean now'), (
        'shawn now',
        'Sean now',
      ));
      expect(change('so ask shaune now', 'so ask Sean now'), (
        'shaune',
        'Sean',
      ));
    });

    test('several words are long enough, however short each is', () {
      expect(change('so ask a b now', 'so ask Abe now'), ('a b', 'Abe'));
    });
  });

  group('the start of a sentence', () {
    test('is no place to learn a capital from', () {
      expect(change('Shaheen agreed', 'Şahin agreed'), isNull);
      expect(change('For hundred euros', 'Four hundred euros'), isNull);
      expect(change('dev rim', 'Devrim'), isNull);
      for (final end in ['.', '?', '!', '…', '.”']) {
        expect(
          change('we agreed$end Shaheen left', 'we agreed$end Şahin left'),
          isNull,
          reason: end,
        );
      }
    });

    test('but after a comma it is still the same one', () {
      expect(change('we agreed, shaheen left', 'we agreed, Şahin left'), (
        'shaheen',
        'Şahin',
      ));
    });
  });

  group('what was recognised', () {
    test('has to have the words, in any case', () {
      expect(
        change(
          'It costs for hundred euros.',
          'It costs four hundred euros.',
          heard: 'UM IT COSTS  FOR HUNDRED EUROS',
        ),
        ('for hundred', 'four hundred'),
      );
    });

    test('and not only the short one, or part of a longer one', () {
      const now = 'It costs four hundred euros.';
      const was = 'It costs for hundred euros.';
      expect(change(was, now, heard: 'it costs for a hundred euros'), isNull);
      expect(change(was, now, heard: 'it costs for hundreds'), isNull);
      expect(change(was, now, heard: ''), isNull);
    });
  });

  group('punctuation', () {
    test('at the ends of the stretch is left out of it', () {
      expect(change('Yes, shaheen.', 'Yes, Şahin.'), ('shaheen', 'Şahin'));
      expect(change('ask “shaheen”, then', 'ask “Şahin”, then'), (
        'shaheen',
        'Şahin',
      ));
    });

    test('added on the way neither hides a change nor joins it', () {
      expect(change('ask shaheen today', 'ask Şahin, today'), (
        'shaheen',
        'Şahin',
      ));
      expect(change('so for hundred', 'so four, hundred'), (
        'for hundred',
        'four hundred',
      ));
      expect(change('so ask shaheen', 'So, ask Şahin.'), isNull);
    });

    test('alone is not a change of words', () {
      expect(change('we agreed', 'we agreed.'), isNull);
      expect(change('we agreed then left', 'we agreed – then left'), isNull);
    });

    test('inside a word, or part of it, is kept', () {
      expect(change('it is load baring', 'it is load-bearing'), (
        'load baring',
        'load-bearing',
      ));
      expect(change('it is in see plus plus', 'it is in C++'), (
        'see plus plus',
        'C++',
      ));
    });
  });

  group('no offer', () {
    test('nothing changed, or only the spaces did', () {
      expect(change('we agreed', 'we agreed'), isNull);
      expect(change('we agreed', ' we  agreed\n'), isNull);
      expect(change('', ''), isNull);
    });

    test('words only added, or only removed', () {
      expect(change('we agreed', 'we all agreed'), isNull);
      expect(change('we all agreed', 'we agreed'), isNull);
      expect(change('we agreed', ''), isNull);
      expect(change('', 'we agreed'), isNull);
    });

    test('two separate edits', () {
      expect(change('so dev and may left', 'so Dee and Maya left'), isNull);
      expect(change('ask dev and may', 'ask Dee and Maya'), isNull);
    });

    test('a language written without spaces, where a sentence is one word', () {
      expect(change('ええ、 明日は会議です', 'ええ、 明後日は会議です'), isNull);
      expect(change('ครับ พรุ่งนี้ประชุม', 'ครับ วันนี้ประชุม'), isNull);
    });
  });

  test('other alphabets and accents are words like any other', () {
    expect(change('bitte frag Müllar morgen', 'bitte frag Müller morgen'), (
      'Müllar',
      'Müller',
    ));
    expect(change('тогда спроси Олю завтра', 'тогда спроси Юлю завтра'), (
      'Олю завтра',
      'Юлю завтра',
    ));
    expect(change('우리 내일 해의 하자', '우리 내일 회의 하자'), ('해의 하자', '회의 하자'));
  });

  test('a line is one line', () {
    expect(
      asOneLine('  the audit\n closes \t Thursday '),
      'the audit closes Thursday',
    );
  });
}
