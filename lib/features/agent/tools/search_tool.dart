/// `search` — ranked full-text search across the whole archive.
///
/// The tool the system prompt teaches the model to reach for first
/// (`docs/eng/05-data-layer.md` §4: *"cheapest and best"*). One call covers
/// transcripts, notes and index entries, because a summary is often where the
/// answer is already condensed and making the model spend a second iteration to
/// reach it is the most expensive kind of thrift — especially on the 6 GB tier's
/// six-iteration budget.
library;

import 'dart:math';

import '../../../core/db/fts_query.dart';
import '../../../core/logging.dart';
import '../../index/name_matching.dart' show foldDiacritics, jaroWinkler;
import '../archive_repository.dart';
import 'tool.dart';

class SearchTool implements ArchiveTool {
  SearchTool(this._archive);

  final ArchiveRepository _archive;

  /// Reciprocal-rank-fusion constant. 60 is the value from the original paper
  /// and the ubiquitous default; nothing here is sensitive to it.
  static const int _rrfK = 60;

  static const int _defaultLimit = 12;
  static const int _maxLimit = 40;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'search',
    description:
        'Search the whole archive — transcripts, summaries and index entries — '
        'for words or phrases. Ranked by relevance, with a short excerpt around '
        'each match. This is the cheapest and best way to find something; use '
        'it before grep or list_dir. Matches whole words and their common '
        'endings, so "confirm" finds "confirming". Accents are ignored, so '
        '"Sahin" finds "Şahin". Can be narrowed to a period with after and '
        'before, and to what one person said with speaker. Narrowed, it leaves '
        'out index entries, which have no date and no speaker; narrowed to a '
        'speaker, it leaves out summaries too.',
    parameters: {
      'type': 'object',
      'properties': {
        'query': {
          'type': 'string',
          'description':
              'Words to search for. Two or three content words work best. '
              'Put a phrase in double quotes to match it exactly.',
        },
        'limit': {
          'type': 'integer',
          'description': 'Maximum results to return (default $_defaultLimit).',
        },
        'after': {
          'type': 'string',
          'description':
              'Only recordings from this day on, as YYYY-MM-DD. The day itself '
              'is included.',
        },
        'before': {
          'type': 'string',
          'description':
              'Only recordings from before this day, as YYYY-MM-DD. The day '
              'itself is not included: for all of July, after is 2026-07-01 '
              'and before is 2026-08-01.',
        },
        'speaker': {
          'type': 'string',
          'description':
              'Only what this person said. Their name as transcripts write '
              'it, for example "Maya Okonkwo".',
        },
      },
      'required': ['query'],
    },
  );

  @override
  Future<ToolOutcome> call(Map<String, Object?> arguments) async {
    final query = requireString(
      arguments,
      'query',
      tool: 'search',
      hint: 'For example: {"query": "audit deadline"}.',
    );
    final limit = optionalInt(
      arguments,
      'limit',
      tool: 'search',
      fallback: _defaultLimit,
      max: _maxLimit,
    );
    final narrowed = await _narrowing(arguments);

    final ({List<ArchiveHit> segments, List<ArchiveHit> notes, List<ArchiveHit> wiki})
    results;
    final match = buildFtsQuery(query);
    try {
      results = await _archive.search(
        match,
        limit: limit,
        filter: narrowed.filter,
      );
    } on Object catch (error) {
      logSearchFailure(match, error);
      return ToolOutcome.error(
        'search failed for "$query" ($error). Try again, or list_dir '
        '/recordings to see what the archive contains.',
      );
    }

    final fused = fuseArchiveHits(
      [results.segments, results.notes, results.wiki],
      limit,
    );

    if (fused.isEmpty) {
      return ToolOutcome.error(
        'No matches for "$query"${narrowed.words}. '
        '${narrowed.filter.isEmpty ? '' : 'Try without the filter. '}Try fewer or more common words, or '
        'list_dir /recordings to see what the archive contains.',
      );
    }

    final buffer = StringBuffer()
      ..writeln('${fused.length} result${fused.length == 1 ? '' : 's'} '
          'for "$query"${narrowed.words}, most relevant first:');
    for (final hit in fused) {
      buffer
        ..write(hit.path)
        ..write(hit.label == null ? '' : ':${hit.label}')
        ..write(' — ')
        ..writeln(_oneLine(hit.snippet));
    }
    return ToolOutcome(buffer.toString().trimRight());
  }

  /// What the arguments narrow the search to, and how a result says so.
  Future<({ArchiveFilter filter, String words})> _narrowing(
    Map<String, Object?> arguments,
  ) async {
    final after = optionalDay(arguments, 'after', tool: 'search');
    final before = optionalDay(arguments, 'before', tool: 'search');
    if (after != null && before != null && !after.isBefore(before)) {
      throw const ToolArgumentError(
        'search requires "after" to be an earlier day than "before". The day '
        'in "before" is not included: for one day, "before" is the day after '
        'it.',
      );
    }
    final speaker = optionalString(arguments, 'speaker', tool: 'search');
    final spoken = speaker == null ? null : await _speaker(speaker);

    final parts = [
      if (after != null) 'from ${arguments['after']}',
      if (before != null) 'before ${arguments['before']}',
      if (spoken != null) 'spoken by ${spoken.name}',
    ];
    return (
      filter: ArchiveFilter(
        after: after,
        before: before,
        speakerIds: spoken?.ids,
      ),
      words: parts.isEmpty ? '' : ' (${parts.join(', ')})',
    );
  }

  /// Everybody called [name], or a refusal that says who there is.
  Future<({List<int> ids, String name})> _speaker(String name) async {
    final known = await _archive.namedSpeakers();
    final wanted = _folded(name);
    final found = [
      for (final speaker in known)
        if (_folded(speaker.name) == wanted) speaker,
    ];
    if (found case [final first, ...]) {
      return (ids: [for (final speaker in found) speaker.id], name: first.name);
    }
    final closest = closestNames(name, known.map((speaker) => speaker.name));
    throw ToolArgumentError(
      closest.isEmpty
          ? 'Nobody in the archive has a name yet, so search cannot be '
                'narrowed to "$name". Search without "speaker".'
          : 'Nobody in the archive is called "$name". The closest names are '
                '${closest.map((name) => '"$name"').join(', ')}. Use one of '
                'them, or search without "speaker" for where the name is '
                'mentioned.',
    );
  }

  /// Snippets can carry a newline from the transcript. One hit is one line, so
  /// the model can count results without parsing.
  static String _oneLine(String snippet) =>
      snippet.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// How names are compared: without case, accents, or the spaces around them.
String _folded(String name) =>
    foldDiacritics(name.toLowerCase()).replaceAll(RegExp(r'\s+'), ' ').trim();

/// Up to [most] of the [known] names, the ones nearest to [name] first. A first
/// name is as near to a full one as it is to itself.
List<String> closestNames(
  String name,
  Iterable<String> known, {
  int most = 5,
}) {
  final wanted = _folded(name);
  double nearness(String candidate) {
    final folded = _folded(candidate);
    return [
      jaroWinkler(wanted, folded),
      for (final part in folded.split(' ')) jaroWinkler(wanted, part),
    ].reduce(max);
  }

  final scored = [for (final each in known.toSet()) (nearness(each), each)]
    ..sort((a, b) {
      final byNearness = b.$1.compareTo(a.$1);
      return byNearness != 0 ? byNearness : a.$2.compareTo(b.$2);
    });
  return [for (final (_, each) in scored.take(most)) each];
}

/// Turns what the model typed into an FTS5 MATCH expression.
///
/// **FTS5's implicit operator between bare terms is AND, not OR.** So a query
/// of `audit deadline` requires both words in the *same segment* and returns
/// nothing, even though "audit" appears throughout the archive — and the model
/// is left to conclude the archive does not mention audits. Found by measuring
/// retrieval recall over the eval corpus, where multi-word questions scored
/// zero across whole strata while their single-word equivalents scored fine.
///
/// Joining with OR and letting `bm25()` rank is what "search" means everywhere
/// else: a segment matching all three terms outranks one matching a single
/// term, so recall goes up without precision collapsing. It is also what makes
/// the tool description's advice — two or three content words — true rather
/// than actively harmful.
///
/// Anything the model wrote deliberately is left alone: a quoted phrase, or an
/// explicit `AND` / `OR` / `NOT`, means it knows what it is asking for. A
/// trailing `*` still asks for a prefix.
///
/// Everything else is data. Each term is quoted ([ftsPhrase]) and an operator
/// is written only between two terms, so no input is a parse error: a stray
/// `AND`, a hyphen or an apostrophe would otherwise cost the whole search.
///
/// Shared with the eval harness so the measurement describes the retrieval that
/// actually ships rather than a reimplementation of it.
String buildFtsQuery(String userQuery) {
  // An odd number of quotes cannot be a phrase, so drop them all rather than
  // guess where the phrase was meant to end.
  final text = '"'.allMatches(userQuery).length.isOdd
      ? userQuery.replaceAll('"', ' ')
      : userQuery;

  final expression = <String>[];
  var deliberate = false;
  String? operator;
  for (final match in _queryPart.allMatches(text)) {
    final part = match[0] ?? '';
    if (ftsOperators.contains(part)) {
      // Of two in a row the last one counts: people write "AND NOT", and
      // FTS5's NOT already takes two sides.
      if (expression.isNotEmpty) operator = part;
      continue;
    }
    final phrase = ftsPhrase(part);
    if (phrase == null) continue;
    if (operator != null) expression.add(operator);
    deliberate |= operator != null || part.startsWith('"');
    operator = null;
    expression.add(part.endsWith('*') ? '$phrase*' : phrase);
  }

  if (expression.isEmpty) return ftsMatchNothing;
  return expression.join(deliberate ? ' ' : ' OR ');
}

/// A quoted phrase, or a run up to a space or a character that separates terms
/// rather than joining the parts of one.
final RegExp _queryPart = RegExp(r'"[^"]*"\*?|[^\s"(){}\[\]:;,^]+');

/// Records that the database refused a search.
///
/// To the reader a failed search looks like one that found nothing, so without
/// this line a malformed query is invisible. SQLite's own message quotes the
/// query and so does the exception's `toString`, and a query is made of
/// somebody's question: only the code ([describeError]) and the query's
/// shape are logged.
void logSearchFailure(String match, Object error) {
  logWarning(
    'search',
    'search failed (${describeError(error)}) for ${ftsShape(match)}',
  );
}

/// Interleaves the three hit lists [ArchiveRepository.search] returns, by
/// reciprocal rank.
///
/// Shared with `ArchiveAnswerer`, so the single-search route ranks exactly as
/// the `search` tool does.
///
/// **Not by bm25.** The three FTS5 tables are three different corpora with
/// different average document lengths, and bm25 normalizes against the corpus
/// it was computed over. Sorting the union by raw score would quietly favour
/// whichever corpus happens to score harder — which, since notes are short and
/// transcripts are long, means it would systematically favour one kind of hit
/// for a reason that has nothing to do with relevance.
///
/// Each hit appears in exactly one list, so `1/(k + rank)` reduces to
/// interleaving on rank position. No calibration, nothing to maintain, and
/// correct for the same reason the general form is.
List<ArchiveHit> fuseArchiveHits(List<List<ArchiveHit>> lists, int limit) {
  final scored = <(double, int, ArchiveHit)>[];
  for (final (listIndex, list) in lists.indexed) {
    for (final hit in list) {
      // listIndex is the tiebreak, so an equal rank across corpora orders
      // segments before notes before wiki — deterministically, which matters
      // for the eval harness comparing runs.
      scored.add((1 / (SearchTool._rrfK + hit.rank), listIndex, hit));
    }
  }

  scored.sort((a, b) {
    final byScore = b.$1.compareTo(a.$1);
    return byScore != 0 ? byScore : a.$2.compareTo(b.$2);
  });

  return [for (final (_, _, hit) in scored.take(limit)) hit];
}
