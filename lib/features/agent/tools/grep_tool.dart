/// `grep` — regular-expression search with context.
///
/// The output format is reproduced exactly from
/// `docs/eng/06-ported-logic.md` §6, and it is **load-bearing**: the system
/// prompt describes this shape to the model, so changing it degrades the model's
/// ability to read results.
///
/// ```
/// recordings/2026-07-21/platform-sync.md:34: We can't ship before the audit
/// recordings/2026-07-21/platform-sync.md:35: closes on the 23rd.
/// recordings/2026-07-21/platform-sync.md:36: Devrim is confirming.
/// --
/// wiki/projects/migration.md:12: Blocked on the Q3 audit.
/// ```
///
/// Two lines of context either side is deliberate — it saves the model a
/// follow-up `read_file` call, which on a fifteen-iteration budget is worth real
/// money.
library;

import '../archive_document.dart';
import '../archive_repository.dart';
import 'literal_atoms.dart';
import 'tool.dart';

class GrepTool implements ArchiveTool {
  GrepTool(this._archive, {this.timeout = const Duration(seconds: 30)});

  final ArchiveRepository _archive;

  /// §6's budget. On expiry, return what was found with a note rather than
  /// failing — a partial answer is worth more than an error.
  final Duration timeout;

  static const int _defaultMaxResults = 40;

  /// §6: cap at `min(maxResults, 200)` groups.
  static const int _hardCap = 200;

  /// Longest line handed to `RegExp`.
  ///
  /// A VAD segment is seconds of speech, so lines are a couple of hundred
  /// characters and backtracking is bounded in practice. This is the guard for
  /// the case where it is not — a pasted wall of text in a note.
  static const int _maxLineLength = 2000;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'grep',
    description:
        'Search the archive with a regular expression, returning each match '
        'with two lines of context either side and its exact line number. Use '
        'this when you need a pattern rather than words — a date format, a '
        'number, a phrase with variable wording. For ordinary words, search is '
        'faster and ranks better. Line numbers match read_file exactly, so a '
        'result can be cited as path:line.',
    parameters: {
      'type': 'object',
      'properties': {
        'pattern': {
          'type': 'string',
          'description':
              'A Dart/JavaScript-style regular expression, case-insensitive.',
        },
        'max_results': {
          'type': 'integer',
          'description':
              'Maximum match groups to return (default $_defaultMaxResults, '
              'maximum $_hardCap).',
        },
      },
      'required': ['pattern'],
    },
  );

  @override
  Future<ToolOutcome> call(Map<String, Object?> arguments) async {
    final pattern = requireString(
      arguments,
      'pattern',
      tool: 'grep',
      hint: r'For example: {"pattern": "audit\\s+clos\\w+"}.',
    );
    final maxResults = optionalInt(
      arguments,
      'max_results',
      tool: 'grep',
      fallback: _defaultMaxResults,
      max: _hardCap,
    );

    if (looksCatastrophic(pattern)) {
      // Refused rather than run. A nested quantifier on a long line can take
      // exponential time, and the deadline below is checked between lines — it
      // cannot interrupt a single match already in progress.
      return ToolOutcome.error(
        'grep will not run "$pattern": a quantifier inside a quantified group '
        'can take exponential time. Rewrite it without the nested repetition, '
        r'for example \w+\s+audit rather than (\w+\s?)+audit.',
      );
    }

    final RegExp regex;
    try {
      regex = RegExp(pattern, caseSensitive: false, multiLine: false);
    } on FormatException catch (error) {
      return ToolOutcome.error(
        'grep could not parse "$pattern": ${error.message}. '
        'Backslashes must be escaped in JSON — write "\\\\d" for a digit.',
      );
    }

    final atoms = extractLiteralAtoms(pattern);
    final matchQuery = buildMatchQuery(atoms);
    final targets = await _archive.grepTargets(matchQuery);

    final deadline = DateTime.now().add(timeout);
    final groups = <String>[];
    var timedOut = false;
    var searchedDocuments = 0;

    for (final target in targets) {
      if (groups.length >= maxResults) break;
      if (!DateTime.now().isBefore(deadline)) {
        timedOut = true;
        break;
      }

      final document = await target.load();
      if (document == null) continue;
      searchedDocuments++;

      final relative = _relative(document.path.toString());
      for (final line in document.lines) {
        if (groups.length >= maxResults) break;
        if (!DateTime.now().isBefore(deadline)) {
          timedOut = true;
          break;
        }
        if (line.text.length > _maxLineLength) continue;
        if (!regex.hasMatch(line.text)) continue;

        groups.add(_renderGroup(relative, document.window(line.number)));
      }
    }

    if (groups.isEmpty) {
      return ToolOutcome.error(
        matchQuery == null
            ? 'No matches for /$pattern/ in $searchedDocuments '
                  'document${searchedDocuments == 1 ? '' : 's'}. '
                  'Try search with plain words instead.'
            : 'No matches for /$pattern/. The pattern was narrowed to files '
                  'containing ${atoms.join(' and ')}; if that is wrong, try '
                  'search with plain words instead.',
      );
    }

    final buffer = StringBuffer();
    if (timedOut) {
      // §6: return what was found with a note rather than failing.
      buffer.writeln(
        '(stopped after ${timeout.inSeconds}s — '
        '${groups.length} match${groups.length == 1 ? '' : 'es'} found so far, '
        'there may be more)',
      );
    } else if (groups.length >= maxResults) {
      buffer.writeln(
        '(showing the first $maxResults matches; there may be more)',
      );
    }
    buffer.write(groups.join('\n--\n'));
    return ToolOutcome(buffer.toString());
  }

  /// One match plus its context, as `path:line: text` lines.
  static String _renderGroup(String relative, List<DocumentLine> window) => [
    for (final line in window) '$relative:${line.number}: ${line.text}',
  ].join('\n');

  /// §6: *"paths relative to the virtual root — never absolute"*.
  static String _relative(String path) =>
      path.startsWith('/') ? path.substring(1) : path;
}
