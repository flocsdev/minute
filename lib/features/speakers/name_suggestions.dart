/// Who a voice nobody has named might be.
///
/// Pure Dart: no Riverpod, no database. What comes out is offered and never
/// applied. A wrong name is believed, and every later recording that matches
/// the voice inherits it, so the only thing that names a voice is a person's
/// tap.
library;

import '../library/recording.dart';

/// How many names are offered. More than this is a list to read, and typing
/// the name is faster.
const int maxNameSuggestions = 4;

/// How much of a sentence is quoted in front of an introduction, in characters.
/// The quote is one line on a phone, and one that ends before the name in it
/// explains nothing.
const int _lead = 24;

/// A name to offer for a voice.
class NameSuggestion {
  const NameSuggestion(this.name, {this.introduction});

  final String name;

  /// What this voice said that makes it likely, from where it said it: `Hi, I'm
  /// Dana from finance.` Null for a name that was only said by somebody.
  final String? introduction;
}

/// The names to offer for [speakerId], the likeliest first.
///
/// [people] is who the Index found in this recording, in its own order. Each is
/// looked for by every name it answers to, and offered by its own. First come
/// the people this voice introduced itself as, then the rest by how often they
/// were said, then those another voice introduced itself as. Left out are the
/// ones nobody said, and a name that already belongs to somebody else in the
/// recording.
///
/// Introductions are looked for in English only. In any other language nobody
/// has introduced themselves, and the names come by how often they were said.
List<NameSuggestion> suggestNames({
  required int speakerId,
  required List<TranscriptSegment> segments,
  required List<EntryWithAliases> people,
  required List<Speaker> speakers,
}) {
  if (people.isEmpty) return const [];

  final others = speakers.where((s) => s.id != speakerId);
  final otherIds = {for (final other in others) other.id};
  final takenNames = {
    for (final other in others)
      if (other.isNamed) other.label.toLowerCase(),
  };

  // Everybody is looked for, also who is left out below: "Dana Ng" is not a
  // mention of the Dana who answers to "Dana".
  final names = _SpokenNames(people);
  final heard = [for (final _ in people) _Heard()];
  for (final segment in segments) {
    final by = segment.speakerId;
    for (final (:people, :introduction) in names.mentionsIn(
      segment.displayText,
    )) {
      for (final person in people) {
        final of = heard[person]..times += 1;
        // A line nobody could be matched to may be this voice's or not.
        if (introduction == null || by == null) continue;
        if (by == speakerId) {
          of.introduction ??= introduction;
        } else {
          of.isSomebodyElse = true;
        }
      }
    }
  }

  final introduced = <NameSuggestion>[];
  final said = <({NameSuggestion suggestion, int times})>[];
  final introducedByOthers = <NameSuggestion>[];

  for (final (index, (:entry, :aliases)) in people.indexed) {
    final name = entry.canonicalName;
    // By any name: the "Dana" who is another voice here is Dana Whitfield.
    if ([name, ...aliases].any((n) => takenNames.contains(n.toLowerCase()))) {
      continue;
    }
    if (otherIds.contains(entry.speakerId)) continue;

    final _Heard(:times, :introduction, :isSomebodyElse) = heard[index];
    // The Index reads the summary too, and that may name somebody nobody said.
    if (times == 0) continue;

    if (introduction != null) {
      introduced.add(NameSuggestion(name, introduction: introduction));
    } else if (isSomebodyElse) {
      introducedByOthers.add(NameSuggestion(name));
    } else {
      // Kept in place among equals: `List.sort` does not promise to.
      final at = said.indexWhere((other) => other.times < times);
      said.insert(at < 0 ? said.length : at, (
        suggestion: NameSuggestion(name),
        times: times,
      ));
    }
  }

  return [
    ...introduced,
    for (final (:suggestion, times: _) in said) suggestion,
    ...introducedByOthers,
  ].take(maxNameSuggestions).toList();
}

/// The line to know [speakerId]'s voice by: the longest thing it said in one
/// go, or null when it said nothing that was written down.
TranscriptSegment? longestLineOf(
  int speakerId,
  List<TranscriptSegment> segments,
) {
  TranscriptSegment? longest;
  var most = 0;
  for (final segment in segments) {
    if (segment.isGap || segment.speakerId != speakerId) continue;
    final length = segment.displayText.trim().length;
    if (length > most) {
      most = length;
      longest = segment;
    }
  }
  return longest;
}

/// What was said of one person.
class _Heard {
  int times = 0;

  /// The first thing the voice said that gives this as its own name.
  String? introduction;

  /// Whether another voice gave this as its own name.
  bool isSomebodyElse = false;
}

/// A name in a line: whose it is, as places in the list of people, and where
/// whoever says it gives it as their own, that part of the line.
typedef _Mention = ({List<int> people, String? introduction});

/// Everything a list of people is called, and how to find it in what was said.
///
/// One pattern for all of them, the longest name first, so that a mention
/// belongs to the fullest name it is and is counted once.
class _SpokenNames {
  factory _SpokenNames(List<EntryWithAliases> people) {
    final owners = <String, List<int>>{};
    for (final (index, (:entry, :aliases)) in people.indexed) {
      for (final name in {
        for (final name in [entry.canonicalName, ...aliases]) _keyOf(name),
      }) {
        if (name.isNotEmpty) (owners[name] ??= []).add(index);
      }
    }
    final longestFirst = owners.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final any = longestFirst
        .map((name) => name.split(' ').map(RegExp.escape).join(r'\s+'))
        .join('|');
    return _SpokenNames._(
      owners,
      any.isEmpty ? null : _pattern('$_wordStart(?:$any)$_wordEnd'),
    );
  }

  _SpokenNames._(this._owners, this._any);

  final Map<String, List<int>> _owners;
  final RegExp? _any;

  Iterable<_Mention> mentionsIn(String text) sync* {
    for (final match in _any?.allMatches(text) ?? const <RegExpMatch>[]) {
      yield (
        people: _owners[_keyOf(match[0] ?? '')] ?? const [],
        introduction: _introductionIn(text, match.start, match.end),
      );
    }
  }

  static final RegExp _spaces = RegExp(r'\s+');

  /// The Index keeps a name as it was read, which may be "Dana's".
  static final RegExp _possessive = RegExp(r"['’]s$");

  static String _keyOf(String name) => name
      .trim()
      .toLowerCase()
      .replaceFirst(_possessive, '')
      .replaceAll(_spaces, ' ');

  /// A letter that runs on into the next word. Scripts written without spaces,
  /// and Korean, which joins its particles to the name, have no such thing: a
  /// name in them is found wherever it stands.
  static const String _letter =
      r'(?![\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}'
      r'\p{Script=Hangul}\p{Script=Thai}\p{Script=Lao}\p{Script=Khmer}'
      r'\p{Script=Myanmar}])[\p{L}\p{M}\p{N}]';
  static const String _wordStart = '(?<!$_letter)';
  static const String _wordEnd = '(?!$_letter)';
  static const String _notPossessive = r"(?!['’]\p{L})";

  static RegExp _pattern(String source) =>
      RegExp(source, caseSensitive: false, unicode: true);

  /// What stands before and after a name that is given as one's own.
  static final List<({RegExp before, RegExp after})> _introductions = [
    // I'm Dana. My name is Dana. Not "I'm Dana's brother".
    (
      before: _pattern(
        "$_wordStart(?:I['’]m|I\\s+am|my\\s+name(?:\\s+is|['’]s))\\s+\$",
      ),
      after: _pattern(_notPossessive),
    ),
    // This is Dana speaking. Not "this is Dana, our designer".
    (
      before: _pattern('${_wordStart}this\\s+is\\s+\$'),
      after: _pattern('\\s+speaking$_wordEnd'),
    ),
    // Dana here. Dana speaking. Only where a clause begins, and not as a
    // question: "is Dana here?" is about somebody else.
    (
      before: _pattern(r'(?<=^\s*|[.!?…,;:–—-]\s*)$'),
      after: _pattern(
        '\\s+(?:here|speaking)$_wordEnd$_notPossessive(?!\\s*\\?)',
      ),
    ),
  ];

  static final RegExp _sentenceEnd = RegExp(r'[.!?…]\s+');

  /// The introduction the name from [start] to [end] is part of, quoted from
  /// the start of its sentence or a little before it. Null when it is none.
  static String? _introductionIn(String text, int start, int end) {
    final lead = text.substring(0, start);
    for (final (:before, :after) in _introductions) {
      if (after.matchAsPrefix(text, end) == null) continue;
      final at = before.firstMatch(lead)?.start;
      if (at != null) return _quoteFrom(text, at);
    }
    return null;
  }

  static String _quoteFrom(String text, int at) {
    var start = 0;
    for (final end in _sentenceEnd.allMatches(text)) {
      if (end.end > at) break;
      start = end.end;
    }
    if (at - start <= _lead) return text.substring(start).trim();

    final word = text.indexOf(' ', at - _lead) + 1;
    return '…${text.substring(word > 0 && word < at ? word : at).trim()}';
  }
}
