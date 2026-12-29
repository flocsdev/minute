/// Takes a model's summary apart into the parts the app stores.
///
/// Forgiving by design. Small models drop a heading, add a colon to it, number
/// a list nobody asked them to number, or ignore the format altogether, and a
/// summary with its lists stuck on the end still beats no summary.
library;

import '../../shared/formatters.dart';
import 'summary_shape.dart';

/// The parts of one summary. Any but [prose] may be missing, and an empty
/// [prose] means there was nothing to use.
class SummaryReply {
  const SummaryReply({
    required this.title,
    required this.prose,
    required this.listItems,
    required this.toDos,
  });

  /// A name for the recording, or null when the model gave none worth using.
  final String? title;
  final String prose;
  final List<String> listItems;
  final List<String> toDos;
}

enum _Section { title, prose, list, toDos }

/// Reads [text] as an answer to [shape]'s prompt.
SummaryReply parseSummary(String text, SummaryShape shape) {
  final headings = {
    'TITLE': _Section.title,
    'SUMMARY': _Section.prose,
    ?shape.list?.heading: _Section.list,
    'TODO': _Section.toDos,
    'TO DO': _Section.toDos,
    'TO-DO': _Section.toDos,
    // What this app asked for until shapes, and what a model still reaches for.
    'ACTIONS': _Section.toDos,
  };

  // Whatever comes before the first heading is prose. With no headings at all,
  // that is everything.
  var section = _Section.prose;
  final lines = {for (final section in _Section.values) section: <String>[]};
  for (final line in text.split('\n')) {
    if (_headingIn(line, headings) case (:final starts, :final rest)?) {
      section = starts;
      if (rest.isNotEmpty) lines[section]?.add(rest);
      continue;
    }
    lines[section]?.add(line);
  }

  // One line is the title. More under that heading means SUMMARY was left out.
  final named = (lines[_Section.title] ?? const [])
      .where((line) => line.trim().isNotEmpty)
      .toList();
  final title = named.isEmpty ? null : cleanTitle(named.first);

  final prose = [...named.skip(1), ...?lines[_Section.prose]].join('\n').trim();

  return SummaryReply(
    title: title,
    // A shopping list is all to-dos and leaves nothing to say in a sentence.
    // Its name is the sentence.
    prose: prose.isEmpty || _none.hasMatch(prose) ? title ?? '' : prose,
    listItems: _items(lines[_Section.list]),
    // A shape that asks for none has no place for them, and a model that writes
    // them anyway must not have them read as part of the list above.
    toDos: shape.hasToDos ? _items(lines[_Section.toDos]) : const [],
  );
}

/// The section [line] opens, and anything written on the same line after it.
///
/// A heading alone on its line counts in any case and with a colon or Markdown
/// around it. With text after it, only in capitals and with the colon: `Decided:
/// the wide one` is a sentence.
({_Section starts, String rest})? _headingIn(
  String line,
  Map<String, _Section> headings,
) {
  final bare = line.replaceAll(RegExp('[*#_:]'), '').trim().toUpperCase();
  if (headings[bare] case final section?) return (starts: section, rest: '');

  final colon = line.indexOf(':');
  if (colon < 0) return null;
  final before = line
      .substring(0, colon)
      .replaceAll(RegExp('[*#_]'), '')
      .trim();
  if (headings[before] case final section?) {
    final rest = line.substring(colon + 1).replaceFirst(RegExp(r'^\*+'), '');
    return (starts: section, rest: rest.trim());
  }
  return null;
}

final RegExp _none = RegExp(r'^\W*none\W*$', caseSensitive: false);
final RegExp _bullet = RegExp(r'^[-*•–—]\s+');
final RegExp _number = RegExp(r'^(\d{1,2})[.)]\s+');

/// One item per line, without the marks a model puts in front of them.
List<String> _items(List<String>? lines) {
  final items = <String>[];
  for (final line in lines ?? const <String>[]) {
    var item = line.trim().replaceFirst(_bullet, '');
    // Only a number that counts the list. `2. Juli — Fenster bestellen` as the
    // first item is a date.
    final number = _number.firstMatch(item);
    if (number != null && int.tryParse(number[1] ?? '') == items.length + 1) {
      item = item.substring(number.end);
    }
    if (item.isEmpty || _none.hasMatch(item)) continue;
    items.add(item);
  }
  return items;
}

/// Reads [text] as an answer to [namingPrompt], or null when it names nothing.
///
/// Asked for a line alone, a small model may still announce it, on the line
/// above or on the same one. A name is stored for good, so neither may become
/// part of it.
String? parseTitle(String text) {
  final line = text
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty && !_announcement.hasMatch(line))
      .firstOrNull;
  return line == null
      ? null
      : cleanTitle(line.replaceFirst(_titleHeading, ''));
}

/// `TITLE`, `**Title:**` or `Here is a name:` alone on a line.
final RegExp _announcement = RegExp(
  r'^\W*title\W*$|:[*_\s]*$',
  caseSensitive: false,
);
final RegExp _titleHeading = RegExp(
  r'^[*#_\s]*title[*_\s]*:[*_\s]*',
  caseSensitive: false,
);

/// Longer than eight words ever need to be, and still two lines on a phone.
const int maxTitleLength = 60;

/// [raw] as a title, or null when it names nothing.
String? cleanTitle(String raw) {
  var title = raw
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp('^[$_wrapping ]+|[$_wrapping ]+\$'), '')
      .replaceFirst(RegExp(r'\.+$'), '')
      // `"Kitchen quote."` ends in the quote, `"Kitchen quote".` in the stop.
      .replaceAll(RegExp('[$_wrapping ]+\$'), '');

  title = cutAtWord(title, maxTitleLength);

  final words = title.toLowerCase().split(RegExp('[^a-z]+'))
    ..removeWhere((word) => word.isEmpty);
  final saysNothing =
      !RegExp(r'\p{L}', unicode: true).hasMatch(title) ||
      (words.isNotEmpty &&
          words.every(_genericWords.contains) &&
          // Only when those words are all there is: `Meeting 会議室` is not.
          !RegExp(r'[^\x00-\x7F]|\d').hasMatch(title));
  return saysNothing ? null : title;
}

/// Quotation marks of any kind, and Markdown emphasis.
const String _wrapping = '"\'“”„‟«»‹›‘’‚「」『』*_#`';

/// A title made of nothing but these says less than the timestamp it would
/// replace: `Meeting`, `Meeting summary`, `The recording`.
const Set<String> _genericWords = {
  'a', 'an', 'the', 'of', 'title', 'untitled', 'none', //
  'meeting', 'recording', 'conversation', 'interview', 'talk', 'lecture',
  'voice', 'note', 'notes', 'summary', 'transcript',
};
