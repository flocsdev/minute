/// The database behind the agent's tools.
///
/// Separate from `RecordingRepository` deliberately. That one serves the UI and
/// is already 700 lines; this one answers a different question — *what does the
/// archive look like as a filesystem* — and its shape is driven by the virtual
/// namespace rather than by any screen.
///
/// Everything here returns domain models or documents, never drift rows
/// (`docs/eng/02-architecture.md` §1).
library;

import 'package:drift/drift.dart';

import '../../core/db/database.dart';
import '../library/recording.dart';
import '../search/semantic_search.dart' show PassageMatch;
import 'archive_document.dart';
import 'archive_paths.dart';

/// One entry in a `list_dir` result.
class DirectoryEntry {
  const DirectoryEntry({
    required this.name,
    required this.isDirectory,
    this.detail,
  });

  /// The file or directory name, with a trailing `/` on directories.
  final String name;
  final bool isDirectory;

  /// A short descriptor — a date and duration, a note kind, a summary line.
  final String? detail;

  @override
  String toString() => detail == null ? name : '$name  —  $detail';
}

/// What a search is narrowed to.
class ArchiveFilter {
  const ArchiveFilter({this.after, this.before, this.speakerIds});

  /// Recordings that started at this moment or later.
  final DateTime? after;

  /// Recordings that started before this moment.
  final DateTime? before;

  /// Only what these speakers said. More than one, because two voices can carry
  /// one name.
  final List<int>? speakerIds;

  bool get isEmpty => after == null && before == null && speakerIds == null;

  /// Whether a recording that started at [startedAt] is in the period. False
  /// for a note without a recording: its column is null, and so is this.
  Expression<bool> _covers(Expression<int> startedAt) => Expression.and([
    if (after case final after?)
      startedAt.isBiggerOrEqualValue(after.millisecondsSinceEpoch),
    if (before case final before?)
      startedAt.isSmallerThanValue(before.millisecondsSinceEpoch),
  ]);
}

/// Which corpus a search hit came from.
enum HitKind { segment, note, wiki }

/// One search hit, already addressed.
class ArchiveHit {
  const ArchiveHit({
    required this.kind,
    required this.path,
    required this.snippet,
    required this.rank,
    this.line,
    this.label,
    this.anchor,
  });

  final HitKind kind;

  /// Where `read_file` can find it.
  final String path;

  /// The `«…»` excerpt FTS5 produced.
  final String snippet;

  /// Position within its own corpus's result list, 1-based. This is what the
  /// fusion in `search_tool.dart` interleaves on — see the note there about why
  /// bm25 values cannot be compared across corpora.
  final int rank;

  /// The line in the rendered document, when known.
  final int? line;

  /// A timecode for a segment, a kind for a note, the section for a wiki entry.
  final String? label;

  final LineAnchor? anchor;
}

/// A document `grep` should search, before it has been rendered.
class GrepTarget {
  const GrepTarget({required this.path, required this.load});

  final VirtualPath path;

  /// Deferred so the caller can stop rendering once it has enough groups, and
  /// so a candidate that turns out to be gone is not an error.
  final Future<ArchiveDocument?> Function() load;
}

class ArchiveRepository {
  ArchiveRepository(this._db);

  final AppDatabase _db;

  /// How many documents `grep` will render for one call.
  ///
  /// The FTS prefilter narrows to ≤500 candidate segments
  /// (`docs/eng/05-data-layer.md` §4); those cluster into far fewer documents,
  /// and this is the ceiling for the unindexed fallback path where there is no
  /// prefilter at all.
  static const int grepDocumentLimit = 120;

  // ---------------------------------------------------------------- documents

  /// Resolves a virtual path to a rendered document, or null when nothing is
  /// there.
  Future<ArchiveDocument?> document(VirtualPath path) async => switch (path.kind) {
    ArchiveKind.recording => _recordingDocument(path),
    ArchiveKind.note => _noteDocument(path),
    ArchiveKind.wikiEntry => _wikiDocument(path),
    _ => Future.value(),
  };

  Future<ArchiveDocument?> _recordingDocument(VirtualPath path) async {
    final recording = await _resolveRecording(path);
    if (recording == null) return null;

    final notes = await _notesOf(recording.id);
    final segments = await _segmentsOf(recording.id);
    return renderRecordingDocument(
      path: path,
      recording: recording,
      notes: notes,
      segments: segments,
      speakerNames: await _speakerNames(recording.id),
    );
  }

  Future<ArchiveDocument?> _noteDocument(VirtualPath path) async {
    final note = await _resolveNote(path);
    if (note == null) return null;

    String? recordingTitle;
    if (note.recordingId case final id?) {
      final row = await (_db.select(_db.recordings)
            ..where((r) => r.id.equals(id)))
          .getSingleOrNull();
      recordingTitle = row?.title;
    }
    return renderNoteDocument(
      path: path,
      note: note,
      recordingTitle: recordingTitle,
    );
  }

  Future<ArchiveDocument?> _wikiDocument(VirtualPath path) async {
    final entry = await _resolveWiki(path);
    if (entry == null) return null;
    return renderWikiDocument(path: path, entry: entry);
  }

  // ----------------------------------------------------------------- listings

  /// Synthesizes a directory listing from the database.
  ///
  /// Never loads segment text — the archive listing reads `recordings` plus a
  /// counted join and nothing more (`docs/eng/05-data-layer.md` §6).
  Future<List<DirectoryEntry>> list(VirtualPath path) async =>
      switch (path.kind) {
        ArchiveKind.root => const [
          DirectoryEntry(name: '$recordingsDir/', isDirectory: true),
          DirectoryEntry(name: '$notesDir/', isDirectory: true),
          DirectoryEntry(name: '$wikiDir/', isDirectory: true),
        ],
        ArchiveKind.recordings => _listDays(),
        ArchiveKind.recordingDay => _listRecordings(path.day!),
        ArchiveKind.notes => _listNotes(),
        ArchiveKind.wiki => [
          for (final kind in WikiKind.values)
            DirectoryEntry(
              name: '${wikiDirectoryFor(kind)}/',
              isDirectory: true,
            ),
        ],
        ArchiveKind.wikiKind => _listWiki(path.wikiKind!),
        _ => const [],
      };

  Future<List<DirectoryEntry>> _listDays() async {
    // One column, and deliberately not the segment text: a directory listing
    // that loaded transcripts would be the §6 performance rule broken on the
    // cheapest screen in the tool set.
    final query = _db.selectOnly(_db.recordings)
      ..addColumns([_db.recordings.startedAt])
      ..where(_db.recordings.deletedAt.isNull());

    // Grouping by day has to happen in Dart: the column is epoch millis and the
    // day boundary is local, which SQLite cannot know.
    final rows = await query.get();
    final perDay = <String, int>{};
    for (final row in rows) {
      final startedAt = row.read(_db.recordings.startedAt);
      if (startedAt == null) continue;
      final day = dayDirectory(DateTime.fromMillisecondsSinceEpoch(startedAt));
      perDay[day] = (perDay[day] ?? 0) + 1;
    }

    final days = perDay.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final day in days)
        DirectoryEntry(
          name: '$day/',
          isDirectory: true,
          detail: '${perDay[day]} recording${perDay[day] == 1 ? '' : 's'}',
        ),
    ];
  }

  Future<List<DirectoryEntry>> _listRecordings(String day) async {
    final byName = await _recordingsByFileName(day);
    final names = byName.keys.toList()..sort();
    return [
      for (final name in names)
        DirectoryEntry(
          name: name,
          isDirectory: false,
          detail: _recordingDetail(byName[name]!),
        ),
    ];
  }

  String _recordingDetail(Recording recording) {
    final parts = <String>[
      recording.title,
      _minutes(recording.duration),
      if (recording.state == RecordingLifecycle.failed) 'transcription failed',
    ];
    return parts.join(' · ');
  }

  Future<List<DirectoryEntry>> _listNotes() async {
    final byName = await _notesByFileName();
    final names = byName.keys.toList()..sort();
    return [
      for (final name in names)
        DirectoryEntry(
          name: name,
          isDirectory: false,
          detail: byName[name]!.isGenerated
              ? '${byName[name]!.title} · generated'
              : byName[name]!.title,
        ),
    ];
  }

  Future<List<DirectoryEntry>> _listWiki(WikiKind kind) async {
    final rows =
        await (_db.select(_db.wikiEntries)
              ..where((w) => w.kind.equalsValue(kind))
              ..orderBy([(w) => OrderingTerm.asc(w.slug)]))
            .get();

    return [
      for (final row in rows)
        DirectoryEntry(
          name: archiveFileName(row.slug),
          isDirectory: false,
          detail: row.summary?.isNotEmpty ?? false
              ? row.summary
              : row.canonicalName,
        ),
    ];
  }

  // ------------------------------------------------------------------- search

  /// Ranked hits from all three corpora, each list capped at [limit].
  ///
  /// Returned as three separate lists rather than one merged one: fusing them
  /// requires rank positions within each corpus, and merging here would throw
  /// away the only information that makes the fusion correct.
  ///
  /// With a [filter] there are no index hits: an entry has neither a date nor a
  /// speaker. With a speaker in it there are no notes either, which is a model
  /// writing about what was said and not anybody saying it.
  Future<({List<ArchiveHit> segments, List<ArchiveHit> notes, List<ArchiveHit> wiki})>
  search(
    String query, {
    int limit = 20,
    ArchiveFilter filter = const ArchiveFilter(),
  }) async {
    final speakerIds = filter.speakerIds;
    final segmentRows = await _db
        .searchSegments(
          query,
          limit,
          only: (_, segment, recording) => Expression.and([
            filter._covers(recording.startedAt),
            if (speakerIds != null) segment.speakerId.isIn(speakerIds),
          ]),
        )
        .get();
    final noteRows = speakerIds != null
        ? const <SearchNotesResult>[]
        : await _db
              .searchNotes(
                query,
                limit,
                only: (_, _, recording) => filter._covers(recording.startedAt),
              )
              .get();
    final wikiRows = filter.isEmpty
        ? await _db.searchWiki(query, limit).get()
        : const <SearchWikiResult>[];

    return (
      segments: await _segmentHits(segmentRows),
      notes: await _noteHits(noteRows),
      wiki: [
        for (final (index, row) in wikiRows.indexed)
          ArchiveHit(
            kind: HitKind.wiki,
            path: '/$wikiDir/${wikiDirectoryFor(row.kind)}/'
                '${archiveFileName(row.slug)}',
            snippet: row.snip ?? '',
            rank: index + 1,
            label: wikiDirectoryFor(row.kind),
          ),
      ],
    );
  }

  Future<List<ArchiveHit>> _segmentHits(List<SearchSegmentsResult> rows) async {
    final hits = <ArchiveHit>[];
    final pathCache = <int, String?>{};

    for (final (index, row) in rows.indexed) {
      // Cached because hits cluster: twenty matches in one meeting would
      // otherwise resolve the same path twenty times, and resolving means
      // re-deriving every slug in that day directory to check for a collision.
      if (!pathCache.containsKey(row.recordingId)) {
        pathCache[row.recordingId] = await _pathForRecordingId(row.recordingId);
      }
      final resolved = pathCache[row.recordingId];
      if (resolved == null) continue;

      hits.add(
        ArchiveHit(
          kind: HitKind.segment,
          path: resolved,
          snippet: row.snip ?? '',
          rank: index + 1,
          label: _timecodeOf(row.startMs),
          anchor: SegmentAnchor(
            recordingId: row.recordingId,
            segmentId: row.id,
            startMs: row.startMs,
          ),
        ),
      );
    }
    return hits;
  }

  Future<List<ArchiveHit>> _noteHits(List<SearchNotesResult> rows) async {
    final byName = await _notesByFileName();
    final nameById = {
      for (final entry in byName.entries) entry.value.id: entry.key,
    };

    return [
      for (final (index, row) in rows.indexed)
        if (nameById[row.id] case final name?)
          ArchiveHit(
            kind: HitKind.note,
            path: '/$notesDir/$name',
            snippet: row.snip ?? '',
            rank: index + 1,
            label: row.generatedBy == null
                ? row.kind.name
                : '${row.kind.name} · generated',
            anchor: row.recordingId == null
                ? null
                : RecordingAnchor(row.recordingId!),
          ),
    ];
  }

  /// Passages search by meaning found, addressed like any other hit.
  ///
  /// [matches] arrive best first, and the ranks follow that order. A passage
  /// whose recording is gone, or whose note was deleted since it was
  /// embedded, is dropped rather than shown pointing at nothing.
  Future<List<ArchiveHit>> passageHits(List<PassageMatch> matches) async {
    final hits = <ArchiveHit>[];
    final pathCache = <int, String?>{};
    Map<int, String>? noteNames;

    for (final match in matches) {
      final passage = match.passage;
      final rank = hits.length + 1;

      if (passage.noteId case final noteId?) {
        noteNames ??= {
          for (final MapEntry(:key, :value)
              in (await _notesByFileName()).entries)
            value.id: key,
        };
        final name = noteNames[noteId];
        if (name == null) continue;
        final note = await (_db.select(_db.notes)
              ..where((n) => n.id.equals(noteId)))
            .getSingleOrNull();
        hits.add(
          ArchiveHit(
            kind: HitKind.note,
            path: '/$notesDir/$name',
            snippet: _excerpt(note?.body ?? ''),
            rank: rank,
            label: note == null ? null : '${note.kind.name} · by meaning',
            anchor: RecordingAnchor(passage.recordingId),
          ),
        );
        continue;
      }

      final from = passage.fromSegmentId;
      final to = passage.toSegmentId;
      if (from == null || to == null) continue;
      if (!pathCache.containsKey(passage.recordingId)) {
        pathCache[passage.recordingId] = await _pathForRecordingId(
          passage.recordingId,
        );
      }
      final path = pathCache[passage.recordingId];
      if (path == null) continue;

      final first = await (_db.select(_db.transcriptSegments)
            ..where((s) => s.id.equals(from)))
          .getSingleOrNull();
      if (first == null) continue;
      hits.add(
        ArchiveHit(
          kind: HitKind.segment,
          path: path,
          snippet: _excerpt(first.cleanedText ?? first.rawText),
          rank: rank,
          label: _timecodeOf(first.startMs),
          anchor: PassageAnchor(
            recordingId: passage.recordingId,
            fromSegmentId: from,
            toSegmentId: to,
          ),
        ),
      );
    }
    return hits;
  }

  /// Where a recording lives in the archive namespace, or null when it is
  /// deleted.
  Future<String?> recordingPath(int recordingId) =>
      _pathForRecordingId(recordingId);

  /// Where a note lives in the archive namespace, or null when it is gone.
  Future<String?> notePath(int noteId) async {
    for (final MapEntry(:key, :value) in (await _notesByFileName()).entries) {
      if (value.id == noteId) return '/$notesDir/$key';
    }
    return null;
  }

  /// Recordings that are deleted but not yet purged. Their passages are still
  /// stored, and search by meaning skips them as text search does.
  Future<Set<int>> deletedRecordingIds() async {
    final query = _db.selectOnly(_db.recordings)
      ..addColumns([_db.recordings.id])
      ..where(_db.recordings.deletedAt.isNotNull());
    return {
      for (final row in await query.get()) ?row.read(_db.recordings.id),
    };
  }

  static String _excerpt(String text) {
    final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.length <= 120 ? flat : '${flat.substring(0, 120)}…';
  }

  // --------------------------------------------------------------------- grep

  /// The documents `grep` should search.
  ///
  /// [matchQuery] is an FTS5 MATCH expression built from the regex's literal
  /// atoms, or null when none could be extracted safely — in which case every
  /// document is a candidate and the search is exhaustive rather than indexed
  /// (`literal_atoms.dart` explains why that fallback has to exist).
  ///
  /// A note attached to a recording is *not* returned separately. Its text is
  /// already inside that recording's document, and returning both would report
  /// every summary match twice under two different paths. Standalone notes have
  /// no recording to live inside, so they are returned on their own. Every path
  /// grep emits is still resolvable by `read_file`; the reverse does not hold,
  /// and does not need to.
  Future<List<GrepTarget>> grepTargets(String? matchQuery) async {
    final recordingIds = <int>{};
    final noteIds = <int>{};
    final wikiIds = <int>{};

    if (matchQuery == null) {
      recordingIds.addAll(await _allRecordingIds(grepDocumentLimit));
      noteIds.addAll(await _orphanNoteIds(grepDocumentLimit));
      wikiIds.addAll(await _allWikiIds(grepDocumentLimit));
    } else {
      for (final row in await _db.grepCandidates(matchQuery, 500).get()) {
        recordingIds.add(row.recordingId);
      }
      for (final row in await _db.searchNotes(matchQuery, 200).get()) {
        if (row.recordingId case final id?) {
          recordingIds.add(id);
        } else {
          noteIds.add(row.id);
        }
      }
      for (final row in await _db.searchWiki(matchQuery, 200).get()) {
        wikiIds.add(row.id);
      }
    }

    final targets = <GrepTarget>[];

    for (final id in recordingIds.take(grepDocumentLimit)) {
      final path = await _pathForRecordingId(id);
      if (path == null) continue;
      final parsed = parseArchivePath(path);
      targets.add(GrepTarget(path: parsed, load: () => document(parsed)));
    }

    if (noteIds.isNotEmpty) {
      final byName = await _notesByFileName();
      for (final entry in byName.entries) {
        if (!noteIds.contains(entry.value.id)) continue;
        final parsed = parseArchivePath('/$notesDir/${entry.key}');
        targets.add(GrepTarget(path: parsed, load: () => document(parsed)));
      }
    }

    for (final id in wikiIds) {
      final row = await (_db.select(_db.wikiEntries)
            ..where((w) => w.id.equals(id)))
          .getSingleOrNull();
      if (row == null) continue;
      final parsed = parseArchivePath(
        '/$wikiDir/${wikiDirectoryFor(row.kind)}/${archiveFileName(row.slug)}',
      );
      targets.add(GrepTarget(path: parsed, load: () => document(parsed)));
    }

    return targets;
  }

  // ---------------------------------------------------------------- resolving

  /// The file names in one day directory, mapped to their recordings.
  ///
  /// This is where the collision rule lives: `<slug>.md` when the slug is unique
  /// that day, `<slug>-<id>.md` when it is not. The id is used rather than an
  /// ordinal because an id never changes — `-2`, `-3` numbering would silently
  /// repoint an already-emitted citation at a different recording the moment an
  /// earlier one was deleted.
  Future<Map<String, Recording>> _recordingsByFileName(String day) async {
    final bounds = _dayBounds(day);
    if (bounds == null) return {};

    final rows =
        await (_db.select(_db.recordings)
              ..where(
                (r) =>
                    r.deletedAt.isNull() &
                    r.startedAt.isBiggerOrEqualValue(bounds.$1) &
                    r.startedAt.isSmallerThanValue(bounds.$2),
              )
              ..orderBy([(r) => OrderingTerm.asc(r.id)]))
            .get();

    final recordings = [for (final row in rows) Recording.fromRow(row)];
    final slugCounts = <String, int>{};
    for (final recording in recordings) {
      final slug = slugify(recording.title);
      slugCounts[slug] = (slugCounts[slug] ?? 0) + 1;
    }

    return {
      for (final recording in recordings)
        archiveFileName(
          slugify(recording.title),
          disambiguateWith: (slugCounts[slugify(recording.title)] ?? 0) > 1
              ? recording.id
              : null,
        ): recording,
    };
  }

  /// The same rule for notes, which are flat rather than dated.
  Future<Map<String, Note>> _notesByFileName() async {
    final query = _db.select(_db.notes).join([
      leftOuterJoin(
        _db.recordings,
        _db.recordings.id.equalsExp(_db.notes.recordingId),
      ),
    ])..orderBy([OrderingTerm.asc(_db.notes.id)]);

    final rows = await query.get();
    final notes = <Note>[];
    for (final row in rows) {
      final recording = row.readTableOrNull(_db.recordings);
      // A note whose recording is soft-deleted is not addressable, for the same
      // reason its text is excluded from search results.
      if (recording != null && recording.deletedAt != null) continue;
      notes.add(Note.fromRow(row.readTable(_db.notes)));
    }

    final slugCounts = <String, int>{};
    for (final note in notes) {
      slugCounts[_noteSlug(note)] = (slugCounts[_noteSlug(note)] ?? 0) + 1;
    }

    return {
      for (final note in notes)
        archiveFileName(
          _noteSlug(note),
          disambiguateWith: (slugCounts[_noteSlug(note)] ?? 0) > 1
              ? note.id
              : null,
        ): note,
    };
  }

  static String _noteSlug(Note note) => noteSlug(note.title, note.kind);

  Future<Recording?> _resolveRecording(VirtualPath path) async {
    final byName = await _recordingsByFileName(path.day!);

    // The id form first, then the plain form. A slug may legitimately end in a
    // number — `q3-review-3` — so the parser cannot tell the two apart and
    // reports the id reading; this is where that gets settled against real rows.
    final withId = archiveFileName(path.slug!, disambiguateWith: path.id);
    if (byName[withId] case final found?) return found;

    final plain = archiveFileName(path.slug!);
    if (byName[plain] case final found?) return found;

    if (path.id != null) {
      final rejoined = archiveFileName('${path.slug}-${path.id}');
      if (byName[rejoined] case final found?) return found;
    }
    return null;
  }

  Future<Note?> _resolveNote(VirtualPath path) async {
    final byName = await _notesByFileName();
    final withId = archiveFileName(path.slug!, disambiguateWith: path.id);
    if (byName[withId] case final found?) return found;
    if (byName[archiveFileName(path.slug!)] case final found?) return found;
    if (path.id != null) {
      final rejoined = archiveFileName('${path.slug}-${path.id}');
      if (byName[rejoined] case final found?) return found;
    }
    return null;
  }

  Future<WikiEntry?> _resolveWiki(VirtualPath path) async {
    // wiki_entries.slug is a stored unique-per-kind column, so this one needs no
    // collision handling — the schema already guarantees it.
    for (final candidate in [
      path.slug!,
      if (path.id != null) '${path.slug}-${path.id}',
    ]) {
      final row =
          await (_db.select(_db.wikiEntries)..where(
                (w) =>
                    w.kind.equalsValue(path.wikiKind!) &
                    w.slug.equals(candidate),
              ))
              .getSingleOrNull();
      if (row != null) return WikiEntry.fromRow(row);
    }
    return null;
  }

  /// The paths of the [limit] most recent recordings, newest first.
  ///
  /// Recency is the one question full-text search cannot answer. "What was the
  /// last meeting about" shares no words with the meeting, so a search for it
  /// finds nothing or finds the wrong thing — the single-search Ask route
  /// includes these regardless of what the question says.
  Future<List<String>> recentRecordingPaths(int limit) async {
    final rows =
        await (_db.select(_db.recordings)
              ..where((r) => r.deletedAt.isNull())
              ..orderBy([(r) => OrderingTerm.desc(r.startedAt)])
              ..limit(limit))
            .get();

    return [for (final row in rows) ?await _pathForRecordingId(row.id)];
  }

  Future<String?> _pathForRecordingId(int id) async {
    final row = await (_db.select(_db.recordings)
          ..where((r) => r.id.equals(id) & r.deletedAt.isNull()))
        .getSingleOrNull();
    if (row == null) return null;

    final day = dayDirectory(DateTime.fromMillisecondsSinceEpoch(row.startedAt));
    final byName = await _recordingsByFileName(day);
    for (final entry in byName.entries) {
      if (entry.value.id == id) return '/$recordingsDir/$day/${entry.key}';
    }
    return null;
  }

  // ------------------------------------------------------------------ helpers

  Future<List<Note>> _notesOf(int recordingId) async {
    final rows =
        await (_db.select(_db.notes)
              ..where((n) => n.recordingId.equals(recordingId)))
            .get();
    return [for (final row in rows) Note.fromRow(row)]
      ..sort(Note.inReadingOrder);
  }

  Future<List<TranscriptSegment>> _segmentsOf(int recordingId) async {
    final rows =
        await (_db.select(_db.transcriptSegments)
              ..where((s) => s.recordingId.equals(recordingId))
              ..orderBy([(s) => OrderingTerm.asc(s.idx)]))
            .get();
    return [for (final row in rows) TranscriptSegment.fromRow(row)];
  }

  Future<Map<int, String>> _speakerNames(int recordingId) async {
    final query = _db.selectOnly(_db.transcriptSegments, distinct: true)
      ..addColumns([_db.transcriptSegments.speakerId])
      ..where(
        _db.transcriptSegments.recordingId.equals(recordingId) &
            _db.transcriptSegments.speakerId.isNotNull(),
      );

    final ids = [
      for (final row in await query.get())
        ?row.read(_db.transcriptSegments.speakerId),
    ];
    if (ids.isEmpty) return const {};

    final rows = await (_db.select(_db.speakers)
          ..where((s) => s.id.isIn(ids)))
        .get();
    return {
      for (final row in rows) row.id: Speaker.fromRow(row).label,
    };
  }

  /// Everybody in the archive who has a name, as transcripts call them.
  Future<List<({int id, String name})>> namedSpeakers() async {
    final rows = await (_db.select(
      _db.speakers,
    )..where((s) => s.displayName.isNotNull())).get();
    return [
      for (final row in rows) (id: row.id, name: Speaker.fromRow(row).label),
    ];
  }

  Future<List<int>> _allRecordingIds(int limit) async {
    final query = _db.selectOnly(_db.recordings)
      ..addColumns([_db.recordings.id])
      ..where(_db.recordings.deletedAt.isNull())
      ..orderBy([OrderingTerm.desc(_db.recordings.startedAt)])
      ..limit(limit);
    return [
      for (final row in await query.get())
        ?row.read(_db.recordings.id),
    ];
  }

  Future<List<int>> _orphanNoteIds(int limit) async {
    final query = _db.selectOnly(_db.notes)
      ..addColumns([_db.notes.id])
      ..where(_db.notes.recordingId.isNull())
      ..limit(limit);
    return [
      for (final row in await query.get())
        ?row.read(_db.notes.id),
    ];
  }

  Future<List<int>> _allWikiIds(int limit) async {
    final query = _db.selectOnly(_db.wikiEntries)
      ..addColumns([_db.wikiEntries.id])
      ..limit(limit);
    return [
      for (final row in await query.get())
        ?row.read(_db.wikiEntries.id),
    ];
  }

  /// Local-time day boundaries for `2026-07-21`, as epoch millis.
  (int, int)? _dayBounds(String day) {
    final parts = day.split('-');
    if (parts.length != 3) return null;
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final date = int.tryParse(parts[2]);
    if (year == null || month == null || date == null) return null;

    final start = DateTime(year, month, date);
    final end = DateTime(year, month, date + 1);
    return (start.millisecondsSinceEpoch, end.millisecondsSinceEpoch);
  }

  static String _minutes(Duration duration) {
    final minutes = duration.inMinutes;
    return minutes < 1 ? '< 1 min' : '$minutes min';
  }

  static String _timecodeOf(int startMs) {
    final duration = Duration(milliseconds: startMs);
    final hh = duration.inHours.toString().padLeft(2, '0');
    final mm = (duration.inMinutes % 60).toString().padLeft(2, '0');
    final ss = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }
}
