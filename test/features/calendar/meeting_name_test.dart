import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/calendar/meeting_name.dart';

void main() {
  final start = DateTime(2026, 7, 21, 14, 5);

  CalendarEvent event({
    String title = 'Harbour project',
    int begins = 0,
    int lasts = 30,
    bool allDay = false,
    bool declined = false,
    bool cancelled = false,
  }) {
    final begin = start.add(Duration(minutes: begins));
    return CalendarEvent(
      title: title,
      begin: begin,
      end: begin.add(Duration(minutes: lasts)),
      allDay: allDay,
      declined: declined,
      cancelled: cancelled,
    );
  }

  String? nameFor(List<CalendarEvent> events) => meetingNameAt(start, events);

  group('names a recording', () {
    test('of the meeting in progress', () {
      expect(nameFor([event(begins: -10)]), 'Harbour project');
    });

    test('from the minute the meeting begins', () {
      expect(nameFor([event()]), 'Harbour project');
    });

    test('that starts a little before the meeting', () {
      expect(nameFor([event(begins: 9)]), 'Harbour project');
      expect(nameFor([event(begins: 10)]), 'Harbour project');
    });

    test('of the later one, where one ends and the next begins', () {
      expect(
        nameFor([
          event(title: 'Standup', begins: -30),
          event(title: 'Budget review'),
        ]),
        'Budget review',
      );
    });

    test('of the only one that counts', () {
      expect(
        nameFor([
          event(title: 'Holiday', begins: -845, lasts: 1440, allDay: true),
          event(title: 'Called off', cancelled: true),
          event(title: 'Not for me', declined: true),
          event(title: ' '),
          event(),
        ]),
        'Harbour project',
      );
    });
  });

  group('a meeting that is in several calendars', () {
    test('is one, and names the recording', () {
      expect(
        nameFor([event(begins: -5), event(begins: -5)]),
        'Harbour project',
      );
    });

    test('is one however each calendar writes its title', () {
      expect(
        nameFor([
          event(begins: 5),
          event(title: ' harbour  PROJECT ', begins: 5),
        ]),
        'Harbour project',
      );
    });

    test('is one in three of them', () {
      expect(nameFor([event(), event(), event()]), 'Harbour project');
    });

    test('names nothing when there is another meeting beside it', () {
      expect(
        nameFor([event(), event(), event(title: 'Budget review')]),
        isNull,
      );
    });
  });

  group('names nothing', () {
    for (final (why, events) in [
      ('with no events', <CalendarEvent>[]),
      ('eleven minutes before a meeting', [event(begins: 11)]),
      ('a minute after one', [event(begins: -31)]),
      ('at the moment one ends', [event(begins: -30)]),
      ('for an event of the whole day', [event(allDay: true)]),
      ('for one that was declined', [event(declined: true)]),
      ('for one that was cancelled', [event(cancelled: true)]),
      ('for one without a title', [event(title: ' \n ')]),
      (
        'with two at once',
        [event(begins: -5), event(title: 'Budget review', begins: -20)],
      ),
      (
        'with two titles at the same times',
        [event(), event(title: 'Budget review')],
      ),
      (
        'with one title that begins at two times',
        [event(begins: -10, lasts: 40), event()],
      ),
      ('with one title that ends at two times', [event(), event(lasts: 60)]),
      (
        'with two long titles that differ only after the cut',
        [
          event(title: '${'Harbour project ' * 6}north'),
          event(title: '${'Harbour project ' * 6}south'),
        ],
      ),
      (
        'late in one, with the next about to begin',
        [event(begins: -25), event(title: 'Budget review', begins: 5)],
      ),
    ]) {
      test(why, () => expect(nameFor(events), isNull));
    }
  });

  group('the name', () {
    test('is on one line, with single spaces', () {
      expect(
        nameFor([event(title: '  Harbour \n project\t weekly ')]),
        'Harbour project weekly',
      );
    });

    test('is cut after a word when it is long', () {
      final name = nameFor([
        event(
          title:
              'Quarterly review of the harbour archive project with the '
              'families, the council and the museum',
        ),
      ]);
      expect(
        name,
        'Quarterly review of the harbour archive project with the families, '
        'the council',
      );
      expect(name?.length, lessThanOrEqualTo(maxMeetingNameLength));
    });
  });
}
