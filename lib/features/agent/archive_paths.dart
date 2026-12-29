/// The virtual namespace the agent's tools navigate.
///
/// Specified in `docs/eng/05-data-layer.md` §4:
///
/// ```
/// /recordings/2026-07-21/platform-sync.md
/// /notes/platform-sync-summary.md
/// /wiki/people/maya-okonkwo.md
/// /wiki/projects/migration.md
/// ```
///
/// None of it exists on disk. Every path is synthesized from the database, and
/// `path_sandbox.dart` confines the tools to this shape rather than to a real
/// filesystem — which is what removes the symlink-escape class of bug entirely.
library;

import '../../core/db/database.dart';

/// The three top-level directories.
const String recordingsDir = 'recordings';
const String notesDir = 'notes';
const String wikiDir = 'wiki';

/// Which part of the namespace a path names.
enum ArchiveKind { root, recordings, recordingDay, recording, notes, note, wiki, wikiKind, wikiEntry }

/// A parsed virtual path.
///
/// [slug] and [id] are the addressing pair. [id] is set only when the path
/// carried the disambiguated `<slug>-<id>.md` form — see [archiveFileName] for
/// why that form exists.
class VirtualPath {
  const VirtualPath({
    required this.kind,
    required this.raw,
    this.day,
    this.slug,
    this.id,
    this.wikiKind,
  });

  final ArchiveKind kind;

  /// Normalized, always without a leading slash, `''` for the root.
  final String raw;

  /// `2026-07-21`, for a recording or a day directory.
  final String? day;

  final String? slug;

  /// The row id, when the path was disambiguated.
  final int? id;

  final WikiKind? wikiKind;

  bool get isDirectory => switch (kind) {
    ArchiveKind.root ||
    ArchiveKind.recordings ||
    ArchiveKind.recordingDay ||
    ArchiveKind.notes ||
    ArchiveKind.wiki ||
    ArchiveKind.wikiKind => true,
    _ => false,
  };

  @override
  String toString() => '/$raw';

  @override
  bool operator ==(Object other) =>
      other is VirtualPath &&
      other.kind == kind &&
      other.raw == raw &&
      other.day == day &&
      other.slug == slug &&
      other.id == id &&
      other.wikiKind == wikiKind;

  @override
  int get hashCode => Object.hash(kind, raw, day, slug, id, wikiKind);
}

/// Why a path could not be parsed. Shown to the model verbatim, so it says what
/// to do rather than only what went wrong.
class PathParseError implements Exception {
  const PathParseError(this.message);
  final String message;

  @override
  String toString() => message;
}

/// `Platform sync · Q3` → `platform-sync-q3`.
///
/// The rule from `docs/eng/05-data-layer.md` §4: lowercase, non-alphanumeric →
/// `-`, collapse runs, trim, cap at 60 characters, fall back to `untitled`.
///
/// Non-ASCII letters are *not* transliterated. `Şahin` slugs to `sahin` only
/// where the character happens to decompose; anything outside the ASCII
/// alphanumeric range becomes a separator instead. That is a deliberate
/// simplification — the slug is an address, and search is what handles names
/// (`remove_diacritics 2` in `search.drift` does that job properly). A slug
/// that silently transliterated would make two distinct people collide.
String slugify(String input) {
  final buffer = StringBuffer();
  var pendingSeparator = false;

  for (final unit in input.toLowerCase().codeUnits) {
    final isDigit = unit >= 0x30 && unit <= 0x39;
    final isLower = unit >= 0x61 && unit <= 0x7A;

    if (isDigit || isLower) {
      // The separator is only emitted once something follows it, which is what
      // trims leading and trailing runs without a second pass.
      if (pendingSeparator && buffer.isNotEmpty) buffer.write('-');
      pendingSeparator = false;
      buffer.writeCharCode(unit);
    } else {
      pendingSeparator = true;
    }
  }

  final slug = buffer.toString();
  if (slug.isEmpty) return 'untitled';
  if (slug.length <= 60) return slug;

  // Cap at 60, and do not leave a dangling separator at the cut.
  final capped = slug.substring(0, 60);
  return capped.endsWith('-') ? capped.substring(0, capped.length - 1) : capped;
}

/// `platform-sync-summary` — a note's title plus its kind, per the §4 example.
///
/// The kind is part of the name because one recording produces a summary and
/// an action-item list under the same title, and they are different files.
String noteSlug(String title, NoteKind kind) =>
    slugify('$title ${noteKindSlug(kind)}');

/// The word a note's file name ends in.
String noteKindSlug(NoteKind kind) => switch (kind) {
  NoteKind.summary => 'summary',
  NoteKind.keyPoints => 'points',
  NoteKind.actionItems => 'actions',
  NoteKind.userNote => 'note',
  NoteKind.cleanup => 'cleanup',
};

/// `2026-07-21` — the day directory for a recording.
String dayDirectory(DateTime when) {
  final month = when.month.toString().padLeft(2, '0');
  final day = when.day.toString().padLeft(2, '0');
  return '${when.year}-$month-$day';
}

/// The file name for a row: `<slug>.md`, or `<slug>-<id>.md` when disambiguated.
///
/// Two recordings on the same day with the same title produce the same slug, and
/// a path that names two things is worse than an ugly one. The row id is what
/// disambiguates, and it is chosen over ordinal `-2`, `-3` numbering for one
/// reason: **an id never changes.** Ordinals renumber the moment an earlier row
/// is deleted, which would silently repoint a citation the model has already
/// emitted at a different recording.
///
/// The plain form is used when the slug is unique in its directory, so the ugly
/// form only appears where it is earning something.
String archiveFileName(String slug, {int? disambiguateWith}) =>
    disambiguateWith == null ? '$slug.md' : '$slug-$disambiguateWith.md';

/// Parses a virtual path. Accepts both file-name forms.
///
/// Throws [PathParseError] with a message written for the model. The caller is
/// the tool layer, which turns it into a `ToolOutcome` rather than letting it
/// reach the loop.
VirtualPath parseArchivePath(String input) {
  final trimmed = input.trim();
  final normalized = _stripSlashes(trimmed);

  if (normalized.isEmpty || normalized == '.') {
    return const VirtualPath(kind: ArchiveKind.root, raw: '');
  }

  final parts = normalized.split('/');
  return switch (parts.first) {
    recordingsDir => _parseRecordings(parts, normalized),
    notesDir => _parseNotes(parts, normalized),
    wikiDir => _parseWiki(parts, normalized),
    _ => throw PathParseError(
      "'$input' is not in the archive. The top-level directories are "
      '/$recordingsDir, /$notesDir and /$wikiDir.',
    ),
  };
}

VirtualPath _parseRecordings(List<String> parts, String raw) {
  if (parts.length == 1) {
    return VirtualPath(kind: ArchiveKind.recordings, raw: raw);
  }

  final day = parts[1];
  if (!_dayPattern.hasMatch(day)) {
    throw PathParseError(
      "'$day' is not a date directory. They are named YYYY-MM-DD — "
      'list /$recordingsDir to see which exist.',
    );
  }

  if (parts.length == 2) {
    return VirtualPath(
      kind: ArchiveKind.recordingDay,
      raw: raw,
      day: day,
    );
  }
  if (parts.length > 3) {
    throw PathParseError(
      "'$raw' is too deep. Recordings are at "
      '/$recordingsDir/YYYY-MM-DD/<name>.md',
    );
  }

  final (slug, id) = _splitFileName(parts[2], raw);
  return VirtualPath(
    kind: ArchiveKind.recording,
    raw: raw,
    day: day,
    slug: slug,
    id: id,
  );
}

VirtualPath _parseNotes(List<String> parts, String raw) {
  if (parts.length == 1) {
    return VirtualPath(kind: ArchiveKind.notes, raw: raw);
  }
  if (parts.length > 2) {
    throw PathParseError(
      "'$raw' is too deep. Notes are flat: /$notesDir/<name>.md",
    );
  }

  final (slug, id) = _splitFileName(parts[1], raw);
  return VirtualPath(kind: ArchiveKind.note, raw: raw, slug: slug, id: id);
}

VirtualPath _parseWiki(List<String> parts, String raw) {
  if (parts.length == 1) {
    return VirtualPath(kind: ArchiveKind.wiki, raw: raw);
  }

  final kindName = parts[1];
  final kind = wikiKindForDirectory(kindName);
  if (kind == null) {
    throw PathParseError(
      "'$kindName' is not a wiki section. They are "
      '${WikiKind.values.map(wikiDirectoryFor).join(', ')}.',
    );
  }

  if (parts.length == 2) {
    return VirtualPath(kind: ArchiveKind.wikiKind, raw: raw, wikiKind: kind);
  }
  if (parts.length > 3) {
    throw PathParseError(
      "'$raw' is too deep. Wiki entries are at /$wikiDir/<section>/<name>.md",
    );
  }

  final (slug, id) = _splitFileName(parts[2], raw);
  return VirtualPath(
    kind: ArchiveKind.wikiEntry,
    raw: raw,
    slug: slug,
    id: id,
    wikiKind: kind,
  );
}

/// `people`, `projects`, `topics`, `orgs` — plural, because they are directories.
String wikiDirectoryFor(WikiKind kind) => switch (kind) {
  WikiKind.person => 'people',
  WikiKind.project => 'projects',
  WikiKind.topic => 'topics',
  WikiKind.org => 'orgs',
};

WikiKind? wikiKindForDirectory(String directory) => switch (directory) {
  'people' => WikiKind.person,
  'projects' => WikiKind.project,
  'topics' => WikiKind.topic,
  'orgs' => WikiKind.org,
  _ => null,
};

/// Splits `platform-sync-3.md` into `('platform-sync', 3)` and
/// `platform-sync.md` into `('platform-sync', null)`.
///
/// A slug may legitimately end in a number — `q3-review` — so a trailing
/// `-<digits>` is ambiguous by construction. It is read as an id, and the
/// repository falls back to a slug match when no such row exists. Resolution
/// needs the database; parsing cannot decide it alone, and should not pretend to.
(String, int?) _splitFileName(String fileName, String raw) {
  if (!fileName.endsWith('.md')) {
    throw PathParseError("'$raw' must end in .md");
  }
  final stem = fileName.substring(0, fileName.length - 3);
  if (stem.isEmpty) throw PathParseError("'$raw' has no file name.");

  final match = _trailingIdPattern.firstMatch(stem);
  if (match == null) return (stem, null);
  return (match.group(1)!, int.parse(match.group(2)!));
}

String _stripSlashes(String value) {
  var start = 0;
  var end = value.length;
  while (start < end && value.codeUnitAt(start) == 0x2F) {
    start++;
  }
  while (end > start && value.codeUnitAt(end - 1) == 0x2F) {
    end--;
  }
  return value.substring(start, end);
}

final RegExp _dayPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final RegExp _trailingIdPattern = RegExp(r'^(.*)-(\d+)$');
