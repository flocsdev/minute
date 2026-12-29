/// Finding a recording again: the Archive's search field.
///
/// Words only, off the FTS5 tables in `search.drift`. Search by meaning belongs
/// to Ask, which can take the seconds it needs; this answers while someone is
/// still typing.
///
/// Plain Dart, no widgets.
library;

import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../core/db/database.dart';
import '../../core/db/fts_query.dart';
import '../../shared/formatters.dart';
import '../index/name_matching.dart' show foldDiacritics;
import 'recording.dart';
import 'search_excerpt.dart';

/// Shorter than this is not a search yet.
const int shortestSearch = 2;

/// Everything the archive has for a query. A record of groups, so that what is
/// found besides recordings gets a place of its own.
class ArchiveResults {
  const ArchiveResults({
    required this.recordings,
    required this.total,
    this.entries = const [],
  });

  /// The people and topics it finds, at most [ArchiveSearch.mostEntries].
  final List<FoundEntry> entries;

  /// Best first, at most [ArchiveSearch.mostRecordings].
  final List<FoundRecording> recordings;

  /// How many recordings matched, shown or not.
  final int total;
}

/// A person, a project or a topic that matched.
class FoundEntry {
  const FoundEntry({
    required this.id,
    required this.kind,
    required this.name,
    required this.recordings,
    this.alias,
  });

  final int id;
  final WikiKind kind;
  final String name;

  /// How many recordings mention it.
  final int recordings;

  /// The other name it was found by, or null when its own says why it is here.
  final String? alias;
}

/// A recording that matched, and why.
class FoundRecording {
  const FoundRecording({
    required this.summary,
    required this.excerpts,
    required this.more,
  });

  final RecordingSummary summary;

  Recording get recording => summary.recording;

  /// Best first, at most [ArchiveSearch.mostExcerpts]. Empty when only the
  /// title matched.
  final List<FoundExcerpt> excerpts;

  /// Matches in this recording beyond [excerpts].
  final int more;
}

/// A line that matched, with the matched words marked.
sealed class FoundExcerpt {
  const FoundExcerpt(this.spans);

  final List<ExcerptSpan> spans;

  /// Where the line is from, in a word or two.
  String get source;
}

/// Something that was said.
final class SaidExcerpt extends FoundExcerpt {
  const SaidExcerpt(
    super.spans, {
    required this.segmentId,
    required this.source,
  });

  final int segmentId;

  @override
  final String source;
}

/// Something that was written about it, by the phone or by a person.
final class WrittenExcerpt extends FoundExcerpt {
  const WrittenExcerpt(super.spans, {required this.source});

  @override
  final String source;
}

class ArchiveSearch {
  ArchiveSearch(this._db);

  final AppDatabase _db;

  static const int mostRecordings = 30;
  static const int mostExcerpts = 3;
  static const int mostEntries = 4;

  /// SQLite's word for all of them.
  static const int _noLimit = -1;

  /// The recordings in [among] that [query] finds, and the entries of the index
  /// it finds, which are about all of the recordings and not only those.
  ///
  /// Every word has to match: all of them in the title, or all of them in one
  /// line of the transcript or in one note. A title comes before anything that
  /// was said, then the best single match decides, then the newer recording.
  Future<ArchiveResults> search(
    String query, {
    required List<RecordingSummary> among,
  }) async {
    final found = <int, _Found>{};
    for (final summary in among) {
      found[summary.recording.id] = _Found(
        summary,
        inTitle: _isInTitle(query, summary.recording.title),
      );
    }

    final match = ftsAsTyped(query);
    if (match != null) {
      for (final row in await _db.findSegments(match, mostExcerpts).get()) {
        found[row.recordingId]
          ?..said = row.matches
          ..lines.add(
            _Line(
              row.score,
              segment: (id: row.id, at: Duration(milliseconds: row.startMs)),
            ),
          );
      }
      for (final row in await _db.findRecordingNotes(match).get()) {
        final spans = excerptOf(row.marked ?? '', heading: row.title);
        if (spans == null) continue;
        found[row.recordingId]
          ?..written += 1
          ..lines.add(
            _Line(
              row.score,
              note: WrittenExcerpt(spans, source: _sourceOf(row)),
            ),
          );
      }
    }

    final ranked = found.values.where((f) => f.isFound).toList()
      ..sort(_Found.bestFirst);
    final shown = ranked.take(mostRecordings).toList();

    final marked = match == null
        ? const <int, String>{}
        : await _marked(match, [
            for (final one in shown)
              for (final line in one.best) ?line.segment?.id,
          ]);
    return ArchiveResults(
      entries: match == null ? const [] : await _entries(query, match),
      total: ranked.length,
      recordings: [for (final one in shown) one.quoting(marked)],
    );
  }

  /// By its name or another name first, then by what is written about it. Among
  /// equals, the one that comes up in the most recordings is the one somebody
  /// is most likely to mean.
  Future<List<FoundEntry>> _entries(String query, String match) async {
    // All that match, because which four to show is decided by a count the
    // text index does not have.
    final byText = await _db.searchWiki(match, _noLimit).get();
    final byAlias = await _db.searchWikiAliases(match, _noLimit).get();

    final found = <int, ({WikiKind kind, String name})>{
      for (final row in byText)
        row.id: (kind: row.kind, name: row.canonicalName),
      for (final row in byAlias)
        row.id: (kind: row.kind, name: row.canonicalName),
    };
    final aliases = <int, String>{};
    for (final row in byAlias) {
      aliases.putIfAbsent(row.id, () => row.alias);
    }
    final counts = await _recordingsMentioning(found.keys);

    final entries = [
      for (final MapEntry(key: id, value: (:kind, :name)) in found.entries)
        // None is not in the archive any more.
        if (counts[id] case final recordings?)
          (
            named: _isInTitle(query, name) || aliases.containsKey(id),
            entry: FoundEntry(
              id: id,
              kind: kind,
              name: name,
              recordings: recordings,
              alias: _isInTitle(query, name) ? null : aliases[id],
            ),
          ),
    ]..sort((a, b) {
      if (a.named != b.named) return a.named ? -1 : 1;
      final byCount = b.entry.recordings.compareTo(a.entry.recordings);
      if (byCount != 0) return byCount;
      return a.entry.name.compareTo(b.entry.name);
    });
    return [for (final (named: _, :entry) in entries.take(mostEntries)) entry];
  }

  Future<Map<int, int>> _recordingsMentioning(Iterable<int> entries) async {
    if (entries.isEmpty) return const {};
    final links = _db.wikiLinks;
    final recordings = _db.recordings;
    final count = links.recordingId.count(distinct: true);
    final rows =
        await (_db.selectOnly(links).join([
                innerJoin(
                  recordings,
                  recordings.id.equalsExp(links.recordingId),
                  useColumns: false,
                ),
              ])
              ..addColumns([links.entryId, count])
              ..where(
                links.entryId.isIn(entries) & recordings.deletedAt.isNull(),
              )
              ..groupBy([links.entryId]))
            .get();
    return {
      for (final row in rows)
        if ((row.read(links.entryId), row.read(count)) case (
          final id?,
          final recordings?,
        ))
          id: recordings,
    };
  }

  Future<Map<int, String>> _marked(String match, List<int> segmentIds) async {
    if (segmentIds.isEmpty) return const {};
    final rows = await _db.highlightSegments(match, segmentIds).get();
    return {for (final row in rows) row.id: row.marked ?? ''};
  }

  /// The words of [query] in any order, each anywhere in a word, and blind to
  /// case and accents as the index is.
  static bool _isInTitle(String query, String title) {
    final words = _folded(query).split(RegExp(r'\s+')).where((w) => w != '');
    final folded = _folded(title);
    return words.isNotEmpty && words.every(folded.contains);
  }

  static String _folded(String text) => foldDiacritics(text.toLowerCase());

  static String _sourceOf(FindRecordingNotesResult note) => switch (note.kind) {
    NoteKind.actionItems => 'to do',
    NoteKind.userNote => 'note',
    // The list has the name its summary's shape gave it: `decided`.
    NoteKind.keyPoints => note.title.toLowerCase(),
    NoteKind.summary || NoteKind.cleanup => 'summary',
  };
}

/// One matching line, before it is known whether it will be shown.
class _Line {
  const _Line(this.score, {this.segment, this.note});

  /// From `bm25()`: the lower, the better.
  final double score;
  final ({int id, Duration at})? segment;
  final WrittenExcerpt? note;
}

/// A recording while its matches are being counted.
class _Found {
  _Found(this.summary, {required this.inTitle});

  final RecordingSummary summary;
  final bool inTitle;
  final List<_Line> lines = [];
  int said = 0;
  int written = 0;

  bool get isFound => inTitle || lines.isNotEmpty;

  double get _score =>
      lines.fold(0, (best, line) => math.min(best, line.score));

  static int bestFirst(_Found a, _Found b) {
    if (a.inTitle != b.inTitle) return a.inTitle ? -1 : 1;
    final byScore = a._score.compareTo(b._score);
    if (byScore != 0) return byScore;
    return b.summary.recording.startedAt.compareTo(
      a.summary.recording.startedAt,
    );
  }

  late final List<_Line> best = (lines
        ..sort((a, b) => a.score.compareTo(b.score)))
      .take(ArchiveSearch.mostExcerpts)
      .toList();

  FoundRecording quoting(Map<int, String> marked) {
    final excerpts = <FoundExcerpt>[
      for (final line in best) ?line.note ?? _quoted(line.segment, marked),
    ];
    return FoundRecording(
      summary: summary,
      excerpts: excerpts,
      more: said + written - excerpts.length,
    );
  }

  static SaidExcerpt? _quoted(
    ({int id, Duration at})? segment,
    Map<int, String> marked,
  ) {
    // A line can be corrected between the two statements, and then no longer
    // matches.
    final spans = excerptOf(marked[segment?.id] ?? '');
    if (segment == null || spans == null) return null;
    return SaidExcerpt(
      spans,
      segmentId: segment.id,
      source: formatTimecodeShort(segment.at),
    );
  }
}
