/// The shapes a summary can take: what each asks the model, and which one a
/// recording gets.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/cleanup/summary_shape.dart';

void main() {
  /// The headings [prompt] asks for: whole lines of capitals.
  List<String> headingsOf(String prompt) => [
    for (final line in prompt.split('\n'))
      if (RegExp(r'^[A-Z]+$').hasMatch(line)) line,
  ];

  group('the prompts', () {
    test('ask for exactly the sections each shape has', () {
      expect(
        {for (final s in SummaryShape.values) s: headingsOf(s.prompt)},
        {
          SummaryShape.general: ['TITLE', 'SUMMARY', 'POINTS', 'TODO'],
          SummaryShape.meeting: ['TITLE', 'SUMMARY', 'DECIDED', 'TODO'],
          SummaryShape.interview: ['TITLE', 'SUMMARY', 'ANSWERS'],
          SummaryShape.talk: ['TITLE', 'SUMMARY', 'POINTS'],
          SummaryShape.voiceNote: ['TITLE', 'SUMMARY', 'TODO'],
        },
      );
      for (final shape in SummaryShape.values) {
        final headings = headingsOf(shape.prompt);
        expect(headings.contains('TODO'), shape.hasToDos);
        final list = shape.list;
        if (list != null) expect(headings, contains(list.heading));
      }
    });

    for (final shape in SummaryShape.values) {
      test('${shape.name} carries the rules every summary keeps', () {
        for (final prompt in [shape.prompt, shape.notesPrompt]) {
          expect(prompt, contains('Write in the same language as the'));
          expect(prompt, contains('in English capitals'));
          expect(prompt, contains('Do not invent names, decisions, owners'));
          expect(prompt, contains('at most 8 words'));
          expect(prompt, contains('No preamble'));
          expect(prompt, contains('Start with the subject itself.'));
          expect(prompt, contains('Never open with "The discussion"'));
          expect(prompt, contains(titleRule));
        }
      });

      test('${shape.name} fits what a pass sets aside for instructions', () {
        // `singlePassChars` leaves 300 tokens, and English runs to about four
        // characters a token.
        expect(shape.prompt.length, lessThan(1200));
        expect(shape.notesPrompt.length, lessThan(1200));
      });

      test('${shape.name} says when it reads notes, and asks the same', () {
        expect(shape.prompt, isNot(contains('notes taken on')));
        expect(
          shape.notesPrompt,
          contains('from notes taken on consecutive parts of its transcript'),
        );
        expect(headingsOf(shape.notesPrompt), headingsOf(shape.prompt));
      });
    }

    test('a name asked for by itself follows the same rule', () {
      expect(namingPrompt, contains(titleRule));
      expect(namingPrompt, contains('from its summary'));
      expect(namingPrompt, contains('one line and nothing else'));
      expect(namingPrompt, contains('Write in the same language as the'));
      expect(headingsOf(namingPrompt), isEmpty);
    });

    test('only a meeting is called one', () {
      expect(SummaryShape.meeting.prompt, startsWith('You are summarizing a '));
      for (final shape in SummaryShape.values) {
        expect(
          shape.prompt.split('\n').first.contains('a meeting'),
          shape == SummaryShape.meeting,
        );
      }
      expect(chunkNotesPrompt, isNot(contains('meeting')));
      expect(chunkNotesPrompt, contains('"Nothing notable"'));
      // An interview's list is made of these, and only the notes reach it.
      expect(chunkNotesPrompt, contains('questions that were asked'));
    });
  });

  group('resolveShape', () {
    ShapePick pick(
      int speakers,
      Duration duration, {
      SummaryShape? chosen,
      SummaryShape? preferred,
    }) => resolveShape(
      chosen: chosen,
      preferred: preferred,
      speakers: speakers,
      duration: duration,
    );

    const second = Duration(seconds: 1);
    for (final (speakers, duration, expected) in [
      // One voice: short is a note, long is a talk, between is neither.
      (1, const Duration(minutes: 5) - second, SummaryShape.voiceNote),
      (1, const Duration(minutes: 5), SummaryShape.general),
      (1, const Duration(minutes: 10) - second, SummaryShape.general),
      (1, const Duration(minutes: 10), SummaryShape.talk),
      // Nobody told apart is not one person talking: never a talk.
      (0, const Duration(minutes: 3) - second, SummaryShape.voiceNote),
      (0, const Duration(minutes: 3), SummaryShape.general),
      (0, const Duration(hours: 2), SummaryShape.general),
      // A conversation, however short or long.
      (2, const Duration(seconds: 20), SummaryShape.general),
      (2, const Duration(hours: 1), SummaryShape.general),
      (7, const Duration(minutes: 40), SummaryShape.general),
    ]) {
      test('$speakers speakers for $duration is ${expected.name}', () {
        expect(pick(speakers, duration), (shape: expected, automatic: true));
      });
    }

    test("the recording's own shape comes first, then the default", () {
      const long = Duration(minutes: 40);
      expect(pick(1, long, chosen: SummaryShape.interview), (
        shape: SummaryShape.interview,
        automatic: false,
      ));
      expect(pick(1, long, preferred: SummaryShape.meeting), (
        shape: SummaryShape.meeting,
        automatic: false,
      ));
      expect(
        pick(
          1,
          long,
          chosen: SummaryShape.interview,
          preferred: SummaryShape.meeting,
        ),
        (shape: SummaryShape.interview, automatic: false),
      );
    });
  });
}
