/// `read_file` — one virtual file, line-numbered and paged.
///
/// Numbered because the model can only produce a `path:line` citation if it saw
/// the numbers, and the numbers are the same ones `grep` prints: both go through
/// `archive_document.dart`, which is the whole reason that file exists.
///
/// Paged because a ninety-minute recording is several hundred lines and the loop
/// truncates tool results at 4,000 characters — tapering to 800 late in a run.
/// Without `offset`, truncation would cut mid-document and leave the model no
/// way to ask for the rest.
library;

import '../archive_paths.dart';
import '../archive_repository.dart';
import 'archive_sandbox.dart';
import 'tool.dart';

class ReadFileTool implements ArchiveTool {
  ReadFileTool(this._archive);

  final ArchiveRepository _archive;

  static const int _defaultLimit = 120;
  static const int _maxLimit = 400;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'read_file',
    description:
        'Read one file from the archive, with line numbers. A recording file '
        'contains its summary followed by the timestamped transcript. Cite what '
        'you find as path:line. Long files are returned one page at a time — '
        'the last line of the result says how to read the rest.',
    parameters: {
      'type': 'object',
      'properties': {
        'path': {
          'type': 'string',
          'description':
              'A path from search, grep or list_dir — for example '
              '/recordings/2026-07-21/platform-sync.md',
        },
        'offset': {
          'type': 'integer',
          'description': 'First line to return, 1-based (default 1).',
        },
        'limit': {
          'type': 'integer',
          'description': 'How many lines to return (default $_defaultLimit).',
        },
      },
      'required': ['path'],
    },
  );

  @override
  Future<ToolOutcome> call(Map<String, Object?> arguments) async {
    final raw = requireString(
      arguments,
      'path',
      tool: 'read_file',
      hint: 'Use list_dir to find one.',
    );

    // The sandbox runs before the parser, for two reasons: an escape attempt
    // should be reported as an escape rather than as a malformed path, and the
    // normalized result lets a legitimate `..` resolve instead of tripping the
    // "too deep" check.
    final confined = confineToArchive(raw);
    if (confined case SafePathError(:final message)) {
      return ToolOutcome.error(message);
    }

    final VirtualPath path;
    try {
      path = parseArchivePath((confined as SafePathOk).path);
    } on PathParseError catch (error) {
      return ToolOutcome.error(error.message);
    }

    if (path.isDirectory) {
      return ToolOutcome.error(
        '$raw is a directory. Use list_dir to see what is in it.',
      );
    }

    final document = await _archive.document(path);
    if (document == null) {
      return ToolOutcome.error(
        'Nothing at $raw. Use list_dir on the directory above it, or search to '
        'find the right path.',
      );
    }

    final offset = optionalInt(
      arguments,
      'offset',
      tool: 'read_file',
      fallback: 1,
      max: document.lineCount,
    );
    final limit = optionalInt(
      arguments,
      'limit',
      tool: 'read_file',
      fallback: _defaultLimit,
      max: _maxLimit,
    );

    final last = (offset + limit - 1).clamp(offset, document.lineCount);
    final buffer = StringBuffer()
      ..writeln('${document.path} — ${document.lineCount} lines');
    for (var number = offset; number <= last; number++) {
      buffer.writeln('$number: ${document.line(number)!.text}');
    }

    // The note is not decoration. A model that cannot see how much it is
    // missing either stops early on a partial answer or pages blindly, and both
    // cost iterations.
    if (last < document.lineCount) {
      final remaining = document.lineCount - last;
      buffer.writeln(
        '($remaining more line${remaining == 1 ? '' : 's'} — read them with '
        '{"path": "${document.path}", "offset": ${last + 1}})',
      );
    }

    return ToolOutcome(buffer.toString().trimRight());
  }
}
