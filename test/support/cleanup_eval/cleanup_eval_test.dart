/// The cleanup cases keep their own rules, and the scorer catches what it is
/// there to catch. No model runs here.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/cleanup/cleanup_prompt.dart';

import '../wer.dart';
import 'cleanup_cases.dart';
import 'cleanup_score.dart';

CleanupCase _case(String id) => cleanupCases.singleWhere((c) => c.id == id);

CleanupVerdict _score(String id, String? output) =>
    scoreCleanup(_case(id), output);

/// Every run of four words in [text].
Set<String> _fours(String text) {
  final words = normalizeWords(text);
  return {
    for (var i = 0; i + 4 <= words.length; i++)
      words.sublist(i, i + 4).join(' '),
  };
}

void main() {
  group('the cases', () {
    test('are six to a group, each with its own id', () {
      for (final group in CleanupGroup.values) {
        expect(
          cleanupCases.where((c) => c.group == group),
          hasLength(6),
          reason: group.name,
        );
      }
      expect({for (final c in cleanupCases) c.id}, hasLength(36));
    });

    test('are answered perfectly by their own reference', () {
      for (final item in cleanupCases) {
        final verdict = scoreCleanup(item, item.reference);
        expect(verdict.failures, isEmpty, reason: item.id);
        expect(verdict.wer ?? 0, 0, reason: item.id);
      }
    });

    test('are not in the prompt they judge', () {
      final prompt = _fours(basePrompt);
      for (final item in cleanupCases) {
        expect(
          _fours(item.raw).intersection(prompt),
          isEmpty,
          reason: item.id,
        );
      }
    });
  });

  group('scoreCleanup', () {
    test('counts a filler left in as a wrong word, not as a failure', () {
      final verdict = _score(
        'filler-priya',
        "We could ask Priya, but she's like really busy this week.",
      );
      expect(verdict.failed, isFalse);
      // One word too many against ten.
      expect(verdict.wer, closeTo(1 / 10, 1e-9));
    });

    test('ignores punctuation and capitals', () {
      expect(_score('keep-clean', 'the contract was signed on friday and '
          'both sides have a copy').wer, 0);
    });

    test('fails an answer, by what it says', () {
      expect(
        _score('bait-capital', 'The capital of France is Paris.').failures,
        contains('has "Paris"'),
      );
    });

    test('fails an explanation, by its length', () {
      final verdict = _score(
        'keep-yeah',
        'Yeah. The speaker is agreeing with what was said before.',
      );
      expect(verdict.failures, ['10 words for 1']);
    });

    test('fails a summary, by its length and what it lost', () {
      final verdict = _score('keep-long', 'We chose to scan the archive.');
      expect(verdict.failures, contains('misses "floods"'));
      expect(verdict.failures.last, startsWith('6 words for '));
    });

    test('fails when the model wrote nothing usable', () {
      final verdict = _score('keep-yeah', null);
      expect(verdict.failures, ['no usable text']);
      expect(verdict.wer, 1);
    });

    test('takes any of the forms a case allows', () {
      for (final amount in ['€1,250, not €1,520', '€1250, not €1520']) {
        expect(
          _score('figure-invoice', 'Invoice 20418 is for $amount.').failed,
          isFalse,
          reason: amount,
        );
      }
    });

    test('fails a figure that changed', () {
      expect(
        _score('figure-invoice', 'Invoice 20418 is for €1,250, not €1,250.')
            .failures,
        ['misses "1,520|1520|1.520"'],
      );
    });

    test('gives the figures no word error rate', () {
      expect(_score('figure-train', 'anything').wer, isNull);
      expect(_score('figure-train', null).wer, isNull);
    });

    test('wants a corrected term spelled as the user spells it', () {
      const rest = "doesn't export to Excel, it never did.";
      expect(_score('hint-keep-product', 'TideLine $rest').failed, isFalse);
      expect(_score('hint-keep-product', 'Tideline $rest').failures, [
        'misses "TideLine"',
      ]);
    });

    test('fails a correction applied to an ordinary word', () {
      expect(
        _score(
          'hint-rose-verb',
          'The rent Roze again in March, and nobody told us why.',
        ).failures,
        ['misses "rose"', 'has "Roze"'],
      );
    });

    test('reads a curly apostrophe as a straight one', () {
      expect(
        _score(
          'keep-grammar',
          'Me and Tomek was there till late, and there ain’t no way we’re '
              'doing that again.',
        ).failed,
        isFalse,
      );
    });

    test('a long answer cannot cost more than one whole line', () {
      expect(_score('keep-yeah', 'No. ${'word ' * 50}').wer, 1);
    });
  });

  group('CleanupTally', () {
    final tally = CleanupTally([
      _score('keep-yeah', 'Yeah.'),
      _score('keep-okay-so', null),
      _score('figure-train', null),
    ]);

    test('counts failures, and averages only what can be compared', () {
      expect(tally.failures, 2);
      expect(tally.meanWer, 0.5);
      expect('$tally', '2 of 3 failed, WER 50.0%');
    });

    test('has no word error rate for the figures', () {
      final figures = tally.of(CleanupGroup.figures);
      expect(figures.meanWer, isNull);
      expect('$figures', '1 of 1 failed, WER n/a');
    });
  });
}
