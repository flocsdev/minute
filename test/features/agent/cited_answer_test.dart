import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/agent/cited_answer.dart';

/// Paths out of an answer, marks in.
///
/// The shapes are the ones the two prompts ask for, the ones the tools print,
/// and what models do with both.
void main() {
  const kitchen = 'recordings/2026-07-21/kitchen-renovation.md';
  const sync = 'recordings/2026-07-22/platform-sync-4.md';
  const summary = 'notes/summary-summary-12.md';
  const maya = 'wiki/people/maya-okonkwo.md';

  /// The answer as it reads, marks and all.
  String shown(String written, {bool unfinished = false}) => [
    for (final span
        in CitedAnswer.of(written, unfinished: unfinished).spans)
      switch (span) {
        WordsSpan(:final text) => text,
        MarkSpan(:final citation) => '[${citation + 1}]',
      },
  ].join();

  List<Citation> cited(String written) => CitedAnswer.of(written).citations;

  group('a path becomes a mark', () {
    test('in brackets, whose brackets go with it', () {
      expect(shown('Two weeks ($kitchen:21).'), 'Two weeks [1].');
      expect(shown('Two weeks [$kitchen:21].'), 'Two weeks [1].');
      expect(shown('Two weeks (`$kitchen:21`).'), 'Two weeks [1].');
      expect(shown('Two weeks (/$kitchen:21).'), 'Two weeks [1].');
      expect(cited('Two weeks (/$kitchen:21).'), [
        const Citation(kitchen, line: 21),
      ]);
    });

    test('in the middle of a sentence', () {
      expect(
        shown('As $kitchen:21 says, two weeks.'),
        'As [1] says, two weeks.',
      );
      expect(shown('Two weeks (see $kitchen:21).'), 'Two weeks (see [1]).');
      expect(shown('Two weeks $kitchen:21.'), 'Two weeks [1].');
      expect(shown('Two weeks($kitchen:21)'), 'Two weeks [1]');
    });

    test('followed by any punctuation', () {
      for (final mark in ['.', ',', ';', '!', '?', ':']) {
        expect(shown('Oak, $kitchen:21$mark yes'), 'Oak, [1]$mark yes');
      }
    });

    test('without a line', () {
      expect(shown('In /$summary.'), 'In [1].');
      expect(cited('In /$summary.'), [const Citation(summary)]);
    });

    test('several at once', () {
      expect(
        shown('Two weeks ($kitchen:21, $sync:4; $maya:3).'),
        'Two weeks [1] [2] [3].',
      );
      expect(shown('Two weeks ($kitchen:21) ($sync:4).'), 'Two weeks [1] [2].');
      expect(shown('Both $kitchen:21 and $sync:4.'), 'Both [1] and [2].');
    });

    test('with a range, a moment or the label search prints', () {
      expect(cited('Oak ($kitchen:21-24).'), [
        const Citation(kitchen, line: 21),
      ]);
      expect(shown('Oak ($kitchen:21-24).'), 'Oak [1].');
      expect(shown('Oak ($kitchen:21,24).'), 'Oak [1].');
      expect(cited('Oak ($kitchen:00:05:52).'), [
        const Citation(kitchen, at: Duration(minutes: 5, seconds: 52)),
      ]);
      expect(shown('Oak ($kitchen:00:05:52).'), 'Oak [1].');
      expect(shown('Oak ($summary:summary).'), 'Oak [1].');
    });

    test('as the target of a link', () {
      expect(
        shown('It is in [the kitchen talk]($kitchen:21).'),
        'It is in the kitchen talk [1].',
      );
    });
  });

  test('the same place has one number, another line another', () {
    const written =
        'Oak ($kitchen:21). Two weeks (/$kitchen:21). '
        'He called ($kitchen:30).';
    expect(shown(written), 'Oak [1]. Two weeks [1]. He called [2].');
    expect(cited(written), const [
      Citation(kitchen, line: 21),
      Citation(kitchen, line: 30),
    ]);
    expect(shown('Oak ($kitchen:21, /$kitchen:21).'), 'Oak [1].');
  });

  group('at the end, on its own line', () {
    test('it leaves the text and stays a source', () {
      const written = 'Two weeks.\n\n$kitchen:21';
      expect(shown(written), 'Two weeks.');
      expect(cited(written), [const Citation(kitchen, line: 21)]);
    });

    test('so does a list of them, and what stood over it', () {
      expect(
        shown('Two weeks.\n\nSources:\n- $kitchen:21\n- /$sync:4\n'),
        'Two weeks.',
      );
      expect(shown('Zwei Wochen.\n\n**Quellen**\n1. $kitchen:21'), 'Zwei Wochen.');
      expect(shown('Two weeks.\nSource: $kitchen:21.'), 'Two weeks.');
      expect(shown('Two weeks.\n($kitchen:21)'), 'Two weeks.');
    });

    test('a last line with something to say stays', () {
      expect(
        shown('He said:\n- Two weeks $kitchen:21'),
        'He said:\n- Two weeks [1]',
      );
      expect(shown('14 ($kitchen:21)'), '14 [1]');
      expect(shown('Two things.\nSources:'), 'Two things.\nSources:');
    });

    test('an answer that is nothing else has no words', () {
      expect(CitedAnswer.of('$kitchen:21').words, isEmpty);
      expect(cited('$kitchen:21'), hasLength(1));
    });
  });

  test('one between two paragraphs joins the one above', () {
    expect(
      shown('Two weeks.\n\n$kitchen:21\n\nOak.\n$sync:4\nThen paint.'),
      'Two weeks. [1]\n\nOak. [2]\nThen paint.',
    );
  });

  test('text without a path is not touched', () {
    const written =
        'Two weeks [sic] (or three).\n\n- Oak, not pine\n- 21:30 at the '
        'latest\n\nSources: none.';
    expect(shown(written), written);
    expect(cited(written), isEmpty);
  });

  test('what only looks like one is left alone', () {
    for (final other in [
      'src/notes/list.md:4',
      './notes/list.md',
      'https://example.test/wiki/page.md',
      'notes/list.txt',
      'lib/main.dart:12',
      'the recordings/notes of the day',
    ]) {
      expect(shown('See $other today'), 'See $other today');
      expect(cited('See $other today'), isEmpty);
    }
  });

  group('while it is being written', () {
    test('a path never shows, however much of it is there', () {
      const written = 'Two weeks ($kitchen:21). Then paint.';
      for (var length = 0; length <= written.length; length++) {
        final soFar = shown(written.substring(0, length), unfinished: true);
        expect(soFar, isNot(contains('2026')), reason: 'at $length');
        expect(soFar, isNot(contains('.md')), reason: 'at $length');
        expect(soFar, isNot(contains('([')), reason: 'at $length');
        expect(
          'Two weeks [1]. Then paint.',
          startsWith(soFar.replaceFirst(RegExp(r'[(/].*$'), '')),
          reason: 'at $length',
        );
      }
    });

    test('nor does the first of two', () {
      expect(
        shown('Two weeks ($kitchen:21; recordings/2026', unfinished: true),
        'Two weeks',
      );
    });
  });

  test('the words are there without the marks', () {
    expect(
      CitedAnswer.of('Two weeks ($kitchen:21). Oak ($sync:4).').words,
      'Two weeks. Oak.',
    );
  });
}
