/// Which meeting in the calendar a recording is of, and what it is then called.
library;

import '../../shared/formatters.dart';

/// One event in the phone's calendar, as much of it as naming needs.
class CalendarEvent {
  const CalendarEvent({
    required this.title,
    required this.begin,
    required this.end,
    this.allDay = false,
    this.declined = false,
    this.cancelled = false,
  });

  /// As the calendar has it, which can be empty.
  final String title;
  final DateTime begin;
  final DateTime end;
  final bool allDay;

  /// The phone's owner said they would not come.
  final bool declined;
  final bool cancelled;
}

/// How long before a meeting a recording can start and still be of it.
const Duration earliestBeforeMeeting = Duration(minutes: 10);

/// Longer than a name a model writes, because a person chose these words.
const int maxMeetingNameLength = 80;

/// The name for a recording that began at [start], or null when [events] do not
/// say which meeting it is.
///
/// Only when there is exactly one it can be. A wrong meeting's name is worse
/// than a time: it is believed. One that is in two calendars, somebody's own and
/// a shared one, is still one: the same title at the same times.
String? meetingNameAt(DateTime start, Iterable<CalendarEvent> events) {
  final meetings = <(String, DateTime, DateTime), String>{};
  for (final event in events) {
    if (!_couldBeAt(start, event)) continue;
    final title = _onOneLine(event.title);
    if (title.isEmpty) continue;
    meetings.putIfAbsent((
      title.toLowerCase(),
      event.begin,
      event.end,
    ), () => title);
  }
  return meetings.length == 1
      ? cutAtWord(meetings.values.single, maxMeetingNameLength)
      : null;
}

bool _couldBeAt(DateTime start, CalendarEvent event) {
  if (event.allDay || event.declined || event.cancelled) return false;
  if (event.begin.isAfter(start)) {
    return !event.begin.isAfter(start.add(earliestBeforeMeeting));
  }
  // Over at its end: the next one begins there.
  return event.end.isAfter(start);
}

String _onOneLine(String title) => title.replaceAll(RegExp(r'\s+'), ' ').trim();
