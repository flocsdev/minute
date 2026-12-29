/// The prompt entity extraction runs, and the parsing of what comes back.
///
/// Pure — no drift, no Flutter, no engine. Split from `entity_extractor.dart`
/// so the prompt's most important property can be unit-tested directly: the
/// instructions are fixed for a whole indexing run, and nothing
/// recording-specific may ever leak into them.
library;

import 'dart:convert';

import '../../core/db/database.dart' show WikiKind;

// **The roster of already-known entities is deliberately absent** from both sets
// of instructions. The obvious design feeds the existing entry names in so the
// model reuses them rather than inventing variants. That would move linking
// into the model, where it is untestable and where picking the wrong Maya is
// silent. Linking is arithmetic over names, so it belongs in
// `alias_resolver.dart` where a threshold can be argued about.
//
// So the division is: the model does open-vocabulary surface extraction, Dart
// does every decision about identity.

const String _role = '''
You are an index builder. You are NOT a chatbot. Do not greet, explain, apologise, or refuse.

You will be shown an excerpt from a recorded conversation. List the recurring subjects it is ABOUT.
''';

const String _fields = '''
kind is exactly one of: person, project, topic, org
name is the subject's name, copied EXACTLY as it appears in the excerpt
fact is one short clause about it, under 20 words, stated in the excerpt
''';

const String _rules = '''
- Copy names VERBATIM from the excerpt. Do not expand initials, correct spellings, translate, or guess a fuller name. If a name is not written in the excerpt, do not write it.
- State only what the excerpt says. Never infer, never combine what you already know.
- Skip pronouns, greetings, filler, and one-off nouns. A subject worth indexing is one the conversation keeps returning to.
''';

/// The most subjects one excerpt may yield.
const int maxEntitiesPerChunk = 8;

/// The instructions for an engine held to [entitySchema].
const String entityJsonInstructions =
    '''
$_role
Answer with a JSON array. Each item is an object with exactly three fields: kind, name, fact.

$_fields
Rules:
$_rules- At most $maxEntitiesPerChunk items. Fewer is correct when the excerpt is thin. An empty array is correct when it is chatter.
''';

/// The instructions for an engine that takes no schema. One line per subject,
/// so a reply cut short costs its last line and nothing else.
const String entityLineInstructions =
    '''
$_role
Output one subject per line, exactly three fields separated by single tab characters:

kind<TAB>name<TAB>fact

$_fields
Rules:
$_rules- At most $maxEntitiesPerChunk lines. Fewer is correct when the excerpt is thin. No lines at all is correct when it is chatter.
- No headings, no numbering, no bullet characters, no blank lines, no commentary.
''';

/// What a constrained reply must be.
///
/// It closes the set of kinds and leaves no room for a preamble or an apology.
/// `fact` may be empty: a model that found a real name and has nothing to say
/// about it should be able to say so rather than invent a clause.
final Map<String, Object?> entitySchema = {
  'type': 'array',
  'maxItems': maxEntitiesPerChunk,
  'items': {
    'type': 'object',
    'properties': {
      'kind': {
        'type': 'string',
        'enum': [for (final kind in WikiKind.values) kind.name],
      },
      'name': {'type': 'string', 'minLength': 1},
      'fact': {'type': 'string'},
    },
    'required': ['kind', 'name', 'fact'],
    'additionalProperties': false,
  },
};

/// One parsed subject, before it means anything.
class ParsedEntity {
  const ParsedEntity({
    required this.kind,
    required this.name,
    required this.fact,
  });

  final WikiKind kind;
  final String name;
  final String fact;
}

/// A segment as extraction sees it — enough to chunk and to cite.
class ExtractionSegment {
  const ExtractionSegment({
    required this.id,
    required this.idx,
    required this.startMs,
    required this.text,
    this.speakerId,
    this.speakerName,
  });

  final int id;
  final int idx;
  final int startMs;
  final String text;
  final int? speakerId;

  /// The speaker's display name, when a person has supplied one. Null for an
  /// unnamed or auto-enrolled voice — and that distinction is load-bearing in
  /// `alias_resolver.dart`, which will not bind an entry to a placeholder.
  final String? speakerName;
}

/// A window of transcript handed to the model as one call.
class ExtractionChunk {
  const ExtractionChunk({required this.body, required this.segments});

  ExtractionChunk.of(List<ExtractionSegment> segments)
    : this(
        body: segments.map(_renderSegment).join('\n'),
        segments: List.unmodifiable(segments),
      );

  /// What the model sees after its instructions.
  final String body;

  /// The segments this chunk was built from, in order. Evidence for any name
  /// the model reports is looked up here and nowhere else — a chunk cannot
  /// cite a segment it did not contain.
  final List<ExtractionSegment> segments;
}

/// Splits a transcript into windows that fit the context.
///
/// [maxChars] defaults to 6,000 — roughly 1,700 tokens — which with the
/// instructions (~400) and 384 tokens of output sits around 2,500 of the 4,096
/// every role loads with (`llmContextTokensFor`).
///
/// [overlapSegments] repeats the tail of each window at the head of the next so
/// a name is never severed from the clause that explains it. Duplicates cost
/// nothing: candidates merge by normalized name downstream.
List<ExtractionChunk> chunkTranscript(
  List<ExtractionSegment> segments, {
  int maxChars = 6000,
  int overlapSegments = 2,
}) {
  final usable = segments.where((s) => s.text.trim().isNotEmpty).toList();
  if (usable.isEmpty) return const [];

  final chunks = <ExtractionChunk>[];
  var current = <ExtractionSegment>[];
  var length = 0;

  void flush() {
    if (current.isEmpty) return;
    chunks.add(ExtractionChunk.of(current));
  }

  for (final segment in usable) {
    final rendered = _renderSegment(segment);

    // A single segment longer than the budget still gets its own chunk rather
    // than being dropped. An over-long window costs a truncated generation; a
    // dropped one loses whatever was said in it, permanently and silently.
    if (current.isNotEmpty && length + rendered.length > maxChars) {
      flush();
      current = current.length > overlapSegments
          ? current.sublist(current.length - overlapSegments)
          : List.of(current);
      length = current.fold(0, (sum, s) => sum + _renderSegment(s).length);
    }

    current.add(segment);
    length += rendered.length;
  }
  flush();

  return chunks;
}

String _renderSegment(ExtractionSegment segment) {
  final text = segment.text.trim();
  final speaker = segment.speakerName;
  return speaker == null ? text : '$speaker: $text';
}

/// Wraps a chunk in the header the model needs to date what it is reading.
String renderChunk({
  required String title,
  required DateTime startedAt,
  required String body,
}) {
  final date =
      '${startedAt.year}-${_two(startedAt.month)}-${_two(startedAt.day)}';
  return '# $title · $date\n\n$body';
}

String _two(int value) => value.toString().padLeft(2, '0');

/// Words that are never a subject worth an index entry.
///
/// The schema cannot express this — "we" is a perfectly well-formed name as far
/// as it is concerned — so it lands here, where it is a list somebody can read
/// and argue with.
const Set<String> _stopNames = {
  'we',
  'us',
  'they',
  'them',
  'it',
  'this',
  'that',
  'everyone',
  'everybody',
  'someone',
  'anyone',
  'nobody',
  'the team',
  'the group',
  'the meeting',
  'the call',
  'today',
  'tomorrow',
  'yesterday',
  'the project',
  'the plan',
  'the thing',
  'stuff',
  'things',
};

final RegExp _thinkBlock = RegExp(
  r'<think\b[^>]*>.*?</think>',
  dotAll: true,
  caseSensitive: false,
);
final RegExp _unclosedThink = RegExp(
  r'^\s*<think\b[^>]*>',
  caseSensitive: false,
);

/// Parses the model's output into subjects worth considering.
///
/// Reads both formats: the JSON of a constrained reply, and the lines of an
/// unconstrained one.
///
/// Tolerant by construction. Everything here is a *drop*, never a throw: a
/// malformed subject is one lost candidate, and an exception would lose the
/// whole recording's extraction.
List<ParsedEntity> parseEntities(
  String raw, {
  int maxEntities = maxEntitiesPerChunk,
}) {
  var text = raw.replaceAll(_thinkBlock, '');
  if (_unclosedThink.hasMatch(text)) {
    final close = text.toLowerCase().indexOf('</think>');
    text = close == -1 ? '' : text.substring(close + '</think>'.length);
  }

  final json = _jsonObjectsIn(text).map(_fromJson).nonNulls;
  final parsed = json.isNotEmpty
      ? json
      : text.split('\n').map(_fromLine).nonNulls;
  return parsed.take(maxEntities).toList();
}

/// Every complete `{…}` in [text].
///
/// Not `jsonDecode` over the whole reply: an array cut off at the token cap
/// decodes to nothing, and everything before the cut is still good.
Iterable<String> _jsonObjectsIn(String text) sync* {
  var start = -1;
  var inString = false;
  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (start == -1) {
      if (char == '{') start = i;
    } else if (inString) {
      if (char == r'\') {
        i++;
      } else if (char == '"') {
        inString = false;
      }
    } else if (char == '"') {
      inString = true;
    } else if (char == '{') {
      // The subjects are flat, so the one before this never closed.
      start = i;
    } else if (char == '}') {
      yield text.substring(start, i + 1);
      start = -1;
    }
  }
}

ParsedEntity? _fromJson(String object) {
  try {
    final decoded = jsonDecode(object);
    if (decoded case {'kind': final String kind, 'name': final String name}) {
      final fact = decoded['fact'];
      return _entity(kind, name, fact is String ? fact : '');
    }
  } on FormatException {
    // Dropped, like a malformed line.
  }
  return null;
}

ParsedEntity? _fromLine(String line) {
  final fields = line.split('\t');
  // Fewer than three fields is the shape of a truncated final line. Not an
  // error — the model ran out of tokens mid-entity, and everything above it is
  // still good.
  if (fields.length < 3) return null;
  // Any tabs past the third field belong to the fact; the model was told three
  // fields, and re-joining is kinder than discarding the line.
  return _entity(fields[0], fields[1], fields.sublist(2).join(' '));
}

ParsedEntity? _entity(String rawKind, String rawName, String fact) {
  final kind = _kindFor(rawKind.trim());
  final name = rawName.trim();
  if (kind == null || name.length < 2) return null;
  if (_stopNames.contains(name.toLowerCase())) return null;
  return ParsedEntity(kind: kind, name: name, fact: fact.trim());
}

WikiKind? _kindFor(String raw) => switch (raw.toLowerCase()) {
  'person' => WikiKind.person,
  'project' => WikiKind.project,
  'topic' => WikiKind.topic,
  'org' => WikiKind.org,
  _ => null,
};
