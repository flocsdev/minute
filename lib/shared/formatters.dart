/// Turning values into the strings the design specifies.
///
/// The voice is calm and factual, and labels earn their space:
/// `42 min` and `3 actions`, never `Duration: 42 minutes`
/// (`docs/design/00-system.md`).
library;

/// `42 min`, `1 h 51 min`, `6 min`, `< 1 min`.
///
/// Never zero-padded and never `0:42:00` — this reads in a scanning column, and
/// a clock format there asks the eye to parse rather than glance.
String formatDuration(Duration d) {
  if (d.inSeconds < 60) return '< 1 min';
  final hours = d.inHours;
  final minutes = d.inMinutes % 60;
  if (hours == 0) return '$minutes min';
  return '$hours h $minutes min';
}

/// `2 min`, `12 s`: a length whose seconds matter while there is no minute.
/// Never `0 s`, because something was there.
String formatShortLength(Duration d) => d.inSeconds < 60
    ? '${d.inSeconds < 1 ? 1 : d.inSeconds} s'
    : formatDuration(d);

/// `interrupted for 2 min`, `interrupted for 12 s`: a gap in a recording. Under
/// a minute the seconds are said, because `for < 1 min` is not a phrase.
String formatInterruption(Duration gap) =>
    'interrupted for ${formatShortLength(gap)}';

/// `04:12` while recording, `1:51:04` past an hour.
///
/// Grows a column rather than showing a leading `00:` the user has to ignore.
String formatClock(Duration d) {
  final hours = d.inHours;
  final minutes = d.inMinutes % 60;
  final seconds = d.inSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  return hours == 0 ? '$mm:$ss' : '$hours:$mm:$ss';
}

/// `4:12`, `12:05`, `1:02:05` — a moment in a recording, for reading and for the
/// player.
///
/// No leading zero on the first field and no hours until there are some: beside
/// a paragraph it is a place to look up, not a column to line up.
String formatTimecodeShort(Duration d) {
  final hours = d.inHours;
  final minutes = d.inMinutes % 60;
  final ss = (d.inSeconds % 60).toString().padLeft(2, '0');
  return hours == 0
      ? '$minutes:$ss'
      : '$hours:${minutes.toString().padLeft(2, '0')}:$ss';
}

/// `00:04:12` — full width, for exports and the agent's documents, where every
/// line starts with one.
String formatTimecode(Duration d) {
  final hh = d.inHours.toString().padLeft(2, '0');
  final mm = (d.inMinutes % 60).toString().padLeft(2, '0');
  final ss = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$hh:$mm:$ss';
}

/// `TUESDAY 21 JULY`, or `TODAY` / `YESTERDAY`.
///
/// Relative labels only for the two days a user actually thinks of that way.
/// Beyond that the date is more useful than the arithmetic.
String formatDateHeader(DateTime when, {DateTime? now}) {
  final today = _dateOnly(now ?? DateTime.now());
  final day = _dateOnly(when);
  final difference = today.difference(day).inDays;

  if (difference == 0) return 'TODAY';
  if (difference == 1) return 'YESTERDAY';

  final weekday = _weekdays[when.weekday - 1];
  final month = _months[when.month - 1];
  final year = when.year == today.year ? '' : ' ${when.year}';
  return '$weekday ${when.day} $month$year'.toUpperCase();
}

/// `14:32` — the time of day a recording started, for the ruled margin.
///
/// Always 24-hour and always five characters, because the margin is a column
/// and a column with `9:05 am` in it is not a column. This is the one place the
/// app overrides the locale's clock preference, and it buys alignment down the
/// entire archive for it.
String formatTimeOfDay(DateTime when) =>
    '${when.hour.toString().padLeft(2, '0')}:'
    '${when.minute.toString().padLeft(2, '0')}';

/// `Tuesday 21 July` — the detail screen's subtitle, in sentence case.
String formatFullDate(DateTime when) {
  final weekday = _weekdays[when.weekday - 1];
  final month = _months[when.month - 1];
  return '$weekday ${when.day} $month';
}

/// `Tuesday 21 July`, and `Tuesday 21 July 2025` in any other year. For a list
/// that is not in date order, where nothing around it says which year.
String formatDay(DateTime when, {DateTime? now}) {
  final year = (now ?? DateTime.now()).year;
  return when.year == year
      ? formatFullDate(when)
      : '${formatFullDate(when)} ${when.year}';
}

/// `21 Jul`, and `21 Jul 2025` in any other year. For the end of a row, where a
/// weekday would not fit and says nothing.
String formatShortDay(DateTime when, {DateTime? now}) {
  final month = _months[when.month - 1].substring(0, 3);
  final year = (now ?? DateTime.now()).year;
  return '${when.day} $month${when.year == year ? '' : ' ${when.year}'}';
}

/// `Tuesday 21 July 2026, 14:05` — for a place that says exactly when.
String formatDateAndTime(DateTime when) =>
    '${formatFullDate(when)} ${when.year}, ${formatTimeOfDay(when)}';

/// `16 kHz`, `44.1 kHz`.
String formatSampleRate(int hertz) {
  final kilohertz = hertz / 1000;
  final whole = kilohertz == kilohertz.roundToDouble();
  return '${kilohertz.toStringAsFixed(whole ? 0 : 1)} kHz';
}

/// `3 actions`, `1 action`, `no actions`. The plural is part of the sentence,
/// so it is decided here rather than with a trailing `(s)`.
String formatCount(int n, String singular, String plural) {
  if (n == 0) return 'no $plural';
  return '$n ${n == 1 ? singular : plural}';
}

/// `226 MB`, `1.7 MB`. One decimal below 10 MB, none above — precision the
/// reader can use, and no more.
String formatBytes(int bytes) {
  const mib = 1024 * 1024;
  if (bytes < mib) return '${(bytes / 1024).round()} KB';
  final value = bytes / mib;
  if (value < 1024) {
    return '${value.toStringAsFixed(value < 10 ? 1 : 0)} MB';
  }
  return '${(value / 1024).toStringAsFixed(1)} GB';
}

/// [text] when it is no longer than [limit] characters, or as many of its whole
/// words as fit, with no comma or dash left hanging.
String cutAtWord(String text, int limit) {
  final runes = text.runes;
  if (runes.length <= limit) return text;
  // One more than fits, so a word that ends exactly at the limit is kept.
  final space = String.fromCharCodes(runes.take(limit + 1)).lastIndexOf(' ');
  final cut = space > 0
      ? text.substring(0, space)
      // Japanese has no spaces to cut at.
      : String.fromCharCodes(runes.take(limit));
  return cut.replaceFirst(RegExp(r'[\s,;:–—-]+$'), '');
}

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

const List<String> _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

const List<String> _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
