/// The piece of a transcript or a note that shows why it was found.
library;

/// A run of an excerpt. [matched] is what the search was for.
typedef ExcerptSpan = ({String text, bool matched});

/// What `findRecordingNotes` and `highlightSegments` in `search.drift` put
/// around every match.
const String matchStart = '\u{2}';
const String matchEnd = '\u{3}';

/// How much is kept in front of the first match, and in all, in characters.
///
/// Little in front, because the excerpt is two lines at most and a match past
/// the end of them explains nothing. The most is well over two lines on any
/// phone, so where it ends is the layout's to decide.
const int _lead = 24;
const int _longest = 240;

/// The line of [marked] that says the most about a match, or null when nothing
/// in it matched.
///
/// A list keeps one item to a line, so what comes back is one to-do and not
/// the end of one and the start of the next.
///
/// [heading] is the title the index holds in front of a note's words. It is a
/// label on the screen and not something anybody said, so it is not quoted, and
/// a note matched by nothing else was not found.
List<ExcerptSpan>? excerptOf(String marked, {String? heading}) {
  final (:text, :matches) = _read(marked);
  final from = heading != null && text.startsWith('$heading ')
      ? heading.length + 1
      : 0;

  ({int start, int end})? best;
  var most = 0;
  var start = from;
  for (final line in text.substring(from).split('\n')) {
    final end = start + line.length;
    final inLine = matches.where((m) => m.end > start && m.start < end).length;
    if (inLine > most) {
      most = inLine;
      best = (start: start, end: end);
    }
    start = end + 1;
  }
  if (best == null) return null;

  final within = [
    for (final match in matches)
      if (match.end > best.start && match.start < best.end)
        (
          start: match.start < best.start ? best.start : match.start,
          end: match.end > best.end ? best.end : match.end,
        ),
  ];
  return _cut(text, best, within);
}

/// Takes the marks out of [marked] and says where they were.
({String text, List<({int start, int end})> matches}) _read(String marked) {
  final text = StringBuffer();
  final matches = <({int start, int end})>[];
  int? open;

  void close() {
    final start = open;
    if (start != null && text.length > start) {
      matches.add((start: start, end: text.length));
    }
    open = null;
  }

  final tidy = marked.trim().replaceAll(RegExp(r'[^\S\n]+'), ' ');
  tidy.splitMapJoin(
    RegExp('[$matchStart$matchEnd]'),
    onMatch: (mark) {
      if (mark[0] == matchEnd) {
        close();
      } else {
        open ??= text.length;
      }
      return '';
    },
    onNonMatch: (run) {
      text.write(run);
      return '';
    },
  );
  close();
  return (text: text.toString(), matches: matches);
}

List<ExcerptSpan> _cut(
  String text,
  ({int start, int end}) line,
  List<({int start, int end})> matches,
) {
  final first = matches.first.start;
  var start = line.start;
  if (first - _lead > start) {
    final word = text.indexOf(' ', first - _lead) + 1;
    start = word > 0 && word < first ? word : first;
  }
  var end = line.end;
  if (end - start > _longest) {
    final word = text.lastIndexOf(' ', start + _longest);
    if (word > matches.first.end) end = word;
  }

  final spans = <ExcerptSpan>[];
  void add(String run, {required bool matched}) {
    if (run.isNotEmpty) spans.add((text: run, matched: matched));
  }

  var at = start;
  var before = start > line.start ? '…' : '';
  for (final match in matches) {
    if (match.start >= end) break;
    add('$before${text.substring(at, match.start)}', matched: false);
    before = '';
    at = match.end < end ? match.end : end;
    add(text.substring(match.start, at), matched: true);
  }
  add(
    '${text.substring(at, end)}${end < line.end ? '…' : ''}',
    matched: false,
  );
  return spans;
}
