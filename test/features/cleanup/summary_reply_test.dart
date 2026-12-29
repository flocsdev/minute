/// Taking a summary apart, from the well-formed to what small models send.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/cleanup/summary_reply.dart';
import 'package:minute/features/cleanup/summary_shape.dart';

void main() {
  group('a well-formed reply', () {
    test('as a meeting', () {
      final reply = parseSummary('''
TITLE
Audit readiness with the vendor

SUMMARY
The audit closes on the 23rd. Devrim is confirming with the vendor.

DECIDED
Close the audit on the 23rd
Keep the current vendor

TODO
Devrim — confirm the close date (Thu)
Maya — brief the team
''', SummaryShape.meeting);

      expect(reply.title, 'Audit readiness with the vendor');
      expect(
        reply.prose,
        'The audit closes on the 23rd. Devrim is confirming with the vendor.',
      );
      expect(reply.listItems, [
        'Close the audit on the 23rd',
        'Keep the current vendor',
      ]);
      expect(reply.toDos, [
        'Devrim — confirm the close date (Thu)',
        'Maya — brief the team',
      ]);
    });

    test('as a general conversation', () {
      final reply = parseSummary(
        'TITLE\nMoving house\n\nSUMMARY\nThe flat is too small.\n\n'
        'POINTS\nTwo rooms are enough\n\nTODO\nCall the landlord',
        SummaryShape.general,
      );
      expect(reply.title, 'Moving house');
      expect(reply.listItems, ['Two rooms are enough']);
      expect(reply.toDos, ['Call the landlord']);
    });

    test('as an interview', () {
      final reply = parseSummary(
        'TITLE\nAmaranta on the harbour archive\n\nSUMMARY\nShe runs it.\n\n'
        'ANSWERS\nHow many are undated? — About four hundred',
        SummaryShape.interview,
      );
      expect(reply.listItems, ['How many are undated? — About four hundred']);
      expect(reply.toDos, isEmpty);
    });

    test('as a talk, in the order given', () {
      final reply = parseSummary(
        'TITLE\nRoman roads\n\nSUMMARY\nRoads came first.\n\n'
        'POINTS\n1. Straight lines\n2. Drainage\n3. Milestones',
        SummaryShape.talk,
      );
      expect(reply.listItems, ['Straight lines', 'Drainage', 'Milestones']);
    });

    test('as a voice note', () {
      final reply = parseSummary(
        'TITLE\nPricing idea\n\nSUMMARY\nI should charge per seat.\n\n'
        'TODO\nAsk Marek on Friday',
        SummaryShape.voiceNote,
      );
      expect(reply.prose, 'I should charge per seat.');
      expect(reply.listItems, isEmpty);
      expect(reply.toDos, ['Ask Marek on Friday']);
    });
  });

  group('what small models send', () {
    for (final shape in SummaryShape.values) {
      test('${shape.name}: no headings at all is all prose', () {
        final reply = parseSummary('We agreed to ship on Thursday.', shape);
        expect(reply.prose, 'We agreed to ship on Thursday.');
        expect(reply.title, isNull);
        expect(reply.listItems, isEmpty);
        expect(reply.toDos, isEmpty);
      });
    }

    test('ACTIONS is still read as the to-dos', () {
      final reply = parseSummary(
        'SUMMARY\nShipped.\n\nACTIONS\nMaya — post the notes',
        SummaryShape.meeting,
      );
      expect(reply.prose, 'Shipped.');
      expect(reply.toDos, ['Maya — post the notes']);
    });

    test('headings with a colon, in another case, or in Markdown', () {
      final reply = parseSummary(
        'Title:\nKitchen quote\n\n**SUMMARY**\nShipped.\n\n'
        '## Decided\nThe wide one\n\nTo do:\nMeasure it',
        SummaryShape.meeting,
      );
      expect(reply.title, 'Kitchen quote');
      expect(reply.prose, 'Shipped.');
      expect(reply.listItems, ['The wide one']);
      expect(reply.toDos, ['Measure it']);
    });

    test('text on the same line as its heading', () {
      final reply = parseSummary(
        '**TITLE:** Kitchen quote\nSUMMARY: The wall comes out.\n'
        'TODO: Order the window',
        SummaryShape.voiceNote,
      );
      expect(reply.title, 'Kitchen quote');
      expect(reply.prose, 'The wall comes out.');
      expect(reply.toDos, ['Order the window']);
    });

    test('a sentence that starts like a heading is still a sentence', () {
      final reply = parseSummary(
        'SUMMARY\nTwo windows were priced.\nDecided: the wide one.',
        SummaryShape.meeting,
      );
      expect(reply.prose, 'Two windows were priced.\nDecided: the wide one.');
      expect(reply.listItems, isEmpty);
    });

    test('a title with the summary straight under it', () {
      final reply = parseSummary(
        'TITLE\nKitchen quote\n\nThe wall comes out first.\n\nTODO\nNone',
        SummaryShape.general,
      );
      expect(reply.title, 'Kitchen quote');
      expect(reply.prose, 'The wall comes out first.');
    });

    test('None is an empty list, however it is dressed', () {
      for (final none in ['None', 'none.', '- None', '"None"', '(None)']) {
        final reply = parseSummary(
          'SUMMARY\nWe talked.\n\nDECIDED\n$none\n\nTODO\n$none',
          SummaryShape.meeting,
        );
        expect(reply.listItems, isEmpty, reason: none);
        expect(reply.toDos, isEmpty, reason: none);
      }
    });

    test('list marks go, and what they marked stays', () {
      final reply = parseSummary(
        'SUMMARY\nx\n\nPOINTS\n- one\n• two\n* three\n4. four\n5) five',
        SummaryShape.talk,
      );
      expect(reply.listItems, ['one', 'two', 'three', 'four', 'five']);
    });

    test('a date is not a list number', () {
      final reply = parseSummary(
        'SUMMARY\nx\n\nTODO\n14. Juli — Fenster bestellen\n3 windows to clean',
        SummaryShape.voiceNote,
      );
      expect(reply.toDos, [
        '14. Juli — Fenster bestellen',
        '3 windows to clean',
      ]);
    });

    test('to-dos a talk was not asked for do not join its key points', () {
      final reply = parseSummary(
        'SUMMARY\nx\n\nPOINTS\nDrainage\n\nTODO\nRead chapter two',
        SummaryShape.talk,
      );
      expect(reply.listItems, ['Drainage']);
      expect(reply.toDos, isEmpty);
    });

    test('a note that is only to-dos is summed up by its name', () {
      for (final empty in ['', 'None\n']) {
        final reply = parseSummary(
          'TITLE\nShopping for Saturday\n\nSUMMARY\n$empty\nTODO\nMilk\nBread',
          SummaryShape.voiceNote,
        );
        expect(reply.prose, 'Shopping for Saturday');
        expect(reply.toDos, ['Milk', 'Bread']);
      }
    });

    test('headings with nothing under them are nothing to use', () {
      final reply = parseSummary(
        'TITLE\n\nSUMMARY\n\nTODO\n',
        SummaryShape.general,
      );
      expect(reply.prose, isEmpty);
      expect(reply.title, isNull);
    });
  });

  group('parseTitle', () {
    for (final (raw, title) in [
      ('Kitchen quote', 'Kitchen quote'),
      ('\n"Kitchen quote."\n', 'Kitchen quote'),
      ('TITLE\nKitchen quote', 'Kitchen quote'),
      ('**Title:** Kitchen quote', 'Kitchen quote'),
      ('Title: Kitchen quote', 'Kitchen quote'),
      ('Here is a name for this recording:\n\nKitchen quote', 'Kitchen quote'),
      ('Kitchen quote\nIt was about a quote.', 'Kitchen quote'),
      ('Kitchen: the quote', 'Kitchen: the quote'),
      ('Title deeds of the house', 'Title deeds of the house'),
      ('Recording', null),
      ('TITLE', null),
      ('', null),
    ]) {
      test('"${raw.replaceAll('\n', r'\n')}" is $title', () {
        expect(parseTitle(raw), title);
      });
    }
  });

  group('cleanTitle', () {
    for (final (raw, clean) in [
      ('  Kitchen   quote with Marek ', 'Kitchen quote with Marek'),
      ('"Kitchen quote with Marek"', 'Kitchen quote with Marek'),
      ('„Küchenangebot von Marek“', 'Küchenangebot von Marek'),
      ('«Devis de cuisine»', 'Devis de cuisine'),
      ('**Kitchen quote**', 'Kitchen quote'),
      ('Kitchen quote.', 'Kitchen quote'),
      ('"Kitchen quote."', 'Kitchen quote'),
      ('"Kitchen quote".', 'Kitchen quote'),
      ("What's next for the harbour?", "What's next for the harbour?"),
      ('Roman roads, lecture 4', 'Roman roads, lecture 4'),
      ('Meeting with Marek', 'Meeting with Marek'),
      ('台所の見積もり', '台所の見積もり'),
    ]) {
      test('$raw becomes $clean', () => expect(cleanTitle(raw), clean));
    }

    test('a long one is cut between words, with nothing left hanging', () {
      expect(
        cleanTitle(
          'The renovation of the kitchen, the hall and the bathroom, '
          'including the shed',
        ),
        'The renovation of the kitchen, the hall and the bathroom',
      );
    });

    test('a word that ends at the limit is kept', () {
      final exact = '${'a' * 29} ${'b' * 30}';
      expect(exact, hasLength(maxTitleLength));
      expect(cleanTitle(exact), exact);
      expect(cleanTitle('$exact more'), exact);
    });

    test('a script with no spaces is cut at the limit', () {
      expect(cleanTitle('台' * 80), '台' * maxTitleLength);
    });

    for (final raw in [
      '',
      '   ',
      '""',
      '.',
      '---',
      '2026-07-21 14:05',
      'Meeting',
      'meeting.',
      '"Recording"',
      'Conversation',
      'Voice note',
      'Meeting summary',
      'The interview',
      'Untitled',
      'None',
    ]) {
      test('"$raw" names nothing', () => expect(cleanTitle(raw), isNull));
    }
  });
}
