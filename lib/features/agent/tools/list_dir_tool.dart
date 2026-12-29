/// `list_dir` — the archive as a directory tree.
///
/// Synthesized entirely from the database; nothing here touches a filesystem.
/// The listing never loads segment text, which is the §6 performance rule: an
/// archive of five thousand recordings has to be walkable without reading a
/// transcript.
library;

import '../archive_paths.dart';
import '../archive_repository.dart';
import 'archive_sandbox.dart';
import 'tool.dart';

class ListDirTool implements ArchiveTool {
  ListDirTool(this._archive);

  final ArchiveRepository _archive;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'list_dir',
    description:
        'List a directory in the archive. Start at / to see the three top-level '
        'directories: /recordings holds one directory per date, /notes holds '
        'summaries and action lists, /wiki holds accumulated entries for '
        'people, projects, topics and organisations. Use this to orient '
        'yourself when search has not found what you need.',
    parameters: {
      'type': 'object',
      'properties': {
        'path': {
          'type': 'string',
          'description': 'The directory to list. Defaults to /.',
        },
      },
      'required': <String>[],
    },
  );

  @override
  Future<ToolOutcome> call(Map<String, Object?> arguments) async {
    // Unlike the other tools, a missing argument is meaningful here: listing the
    // root is what a model does first, and demanding `{"path": "/"}` for it
    // would spend an iteration on ceremony.
    final raw = switch (arguments['path']) {
      final String value when value.trim().isNotEmpty => value.trim(),
      null => '/',
      final String _ => '/',
      final other => throw ToolArgumentError(
        'list_dir requires "path" to be a string; got $other.',
      ),
    };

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

    if (!path.isDirectory) {
      return ToolOutcome.error(
        '$raw is a file, not a directory. Use read_file to read it.',
      );
    }

    final entries = await _archive.list(path);
    if (entries.isEmpty) {
      // An empty result reads to a model as a failure worth retrying. Saying the
      // directory exists and is empty closes that loop — and /wiki/people is
      // genuinely empty until Phase 5.
      return ToolOutcome('$path is empty.');
    }

    final buffer = StringBuffer()
      ..writeln('$path — ${entries.length} '
          'entr${entries.length == 1 ? 'y' : 'ies'}');
    for (final entry in entries) {
      buffer.writeln(
        entry.detail == null ? entry.name : '${entry.name}  —  ${entry.detail}',
      );
    }
    return ToolOutcome(buffer.toString().trimRight());
  }
}
