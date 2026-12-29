import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/library/search_excerpt.dart';

/// Written with asterisks here, because the real marks cannot be seen.
List<ExcerptSpan>? _excerpt(String line, {String? heading}) {
  var open = false;
  return excerptOf(
    line.replaceAllMapped('*', (_) => (open = !open) ? matchStart : matchEnd),
    heading: heading,
  );
}

/// And back, so that an expectation reads like the line.
String? _shown(List<ExcerptSpan>? spans) => spans
    ?.map((span) => span.matched ? '*${span.text}*' : span.text)
    .join();

void main() {
  test('marks become spans, in order', () {
    expect(_excerpt('The *kitchen* *wall* first'), [
      (text: 'The ', matched: false),
      (text: 'kitchen', matched: true),
      (text: ' ', matched: false),
      (text: 'wall', matched: true),
      (text: ' first', matched: false),
    ]);
    expect(_excerpt('*wall*'), [(text: 'wall', matched: true)]);
  });

  test('marks without a partner are survived', () {
    expect(_shown(excerptOf('The ${matchStart}wall')), 'The *wall*');
    expect(excerptOf('The wall$matchEnd'), isNull);
    expect(excerptOf('The $matchStart${matchEnd}wall'), isNull);
    expect(
      _shown(excerptOf('$matchStart${matchStart}wall$matchEnd$matchEnd')),
      '*wall*',
    );
    expect(excerptOf(''), isNull);
  });

  test('is the line that matched best, and none of its neighbours', () {
    const list = 'Send the plan\n'
        'Order the *window*\n'
        'Measure the *kitchen* *window* again\n'
        'Pay';
    expect(_shown(_excerpt(list)), 'Measure the *kitchen* *window* again');
  });

  test('a match that crosses a line break stays in its own line', () {
    expect(_shown(_excerpt('the *kitchen\nwall* comes')), 'the *kitchen*');
  });

  test('a note is not found by its heading, nor quoted with it', () {
    expect(_excerpt('*Summary* The wall', heading: 'Summary'), isNull);
    expect(
      _shown(_excerpt('*To do* Order *to* size', heading: 'To do')),
      // A heading somebody marked is still the heading.
      'Order *to* size',
    );
    expect(
      _shown(_excerpt('Summary The *wall*', heading: 'Summary')),
      'The *wall*',
    );
  });

  test('starts near the first match, at a word', () {
    final shown = _shown(
      _excerpt('${'long before that and ' * 8}the *wall* came down'),
    )!;
    expect(shown, startsWith('…'));
    expect(shown, endsWith('*wall* came down'));
    expect(shown.indexOf('*'), lessThanOrEqualTo(26));
    expect('${'long before that and ' * 8}the ', contains(
      ' ${shown.substring(1, shown.indexOf('*'))}',
    ));
  });

  test('ends at a word when there is far too much of it', () {
    final shown = _shown(_excerpt('The *wall* ${'and the floor ' * 60}'))!;
    expect(shown, endsWith('…'));
    expect(shown.length, lessThan(260));
    expect(shown, matches(RegExp(r'(and|the|floor)…$')));
  });

  test('one word longer than all of it is still shown', () {
    expect(_shown(_excerpt('*${'x' * 400}*')), startsWith('*xxx'));
  });

  test('runs of space are one', () {
    expect(_shown(_excerpt('the\t  *wall*  down')), 'the *wall* down');
  });
}
