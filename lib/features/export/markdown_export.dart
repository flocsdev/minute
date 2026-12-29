/// The archive, as Markdown.
///
/// Decision P4: export is a **one-way serializer**, not the storage layer.
/// Storage-as-markdown would mean reimplementing every query as a file scan;
/// this is the escape hatch that keeps the standalone database (decision P3)
/// from being a trap, and until sync exists it is the only way the archive
/// leaves the device by the user's choice.
///
/// Pure — no `path_provider`, no `share_plus`, no drift. Delivery lives in
/// `export_service.dart`, so what a file *says* can be asserted without a file
/// system.
///
/// **Not the same renderer as `archive_document.dart`,** and the two must not
/// be merged. That one drops every blank line so a citation's line number
/// stays stable; markdown for a human needs exactly those blank lines. They
/// share the formatters in `shared/formatters.dart` and nothing else.
library;

import '../../shared/formatters.dart';
import '../library/recording.dart';

/// One recording: front matter, notes, transcript.
String renderRecordingMarkdown({
  required Recording recording,
  required List<TranscriptSegment> segments,
  required List<Note> notes,
  Map<int, Speaker> speakers = const {},
}) {
  final buffer = StringBuffer()
    ..writeln('# ${recording.title}')
    ..writeln()
    ..writeln('- Recorded: ${recording.startedAt.toIso8601String()}')
    ..writeln('- Duration: ${formatDuration(recording.duration)}')
    ..writeln('- Transcribed by: ${recording.asrModelId}');

  final named = _namesIn(segments, speakers);
  if (named.isNotEmpty) {
    buffer.writeln('- Speakers: ${named.join(', ')}');
  }

  for (final note in notes) {
    buffer
      ..writeln()
      ..writeln('## ${note.title}');
    // Provenance survives the export. A summary a machine wrote reads
    // differently from one a person did, and a file that loses the difference
    // is a file that quietly launders it.
    if (note.provenance case final said?) {
      buffer
        ..writeln()
        ..writeln('*${said.replaceFirst('g', 'G')}.*');
    }
    buffer.writeln();
    switch (note.kind) {
      // One item per line in the store. Markdown runs plain lines together
      // into a paragraph, so here each is a list item.
      case NoteKind.keyPoints || NoteKind.actionItems:
        for (final line in note.lines) {
          buffer.writeln('- $line');
        }
      case NoteKind.summary || NoteKind.userNote || NoteKind.cleanup:
        buffer.writeln(note.body);
    }
  }

  buffer
    ..writeln()
    ..writeln('## Transcript')
    ..writeln();

  for (final segment in segments) {
    if (segment.isGap) {
      // Rendered with its length, never a silent splice. A transcript that
      // closes over a two-minute hole reads as continuous, and anyone reading
      // it later — including a model — will bridge it.
      buffer
        ..writeln('*⟨ interrupted — ${formatDuration(segment.length)} ⟩*')
        ..writeln();
      continue;
    }

    final text = segment.displayText.trim();
    if (text.isEmpty) continue;

    final speaker = speakers[segment.speakerId];
    final attribution = speaker != null && speaker.isNamed
        ? '**${speaker.displayName}** '
        : '';
    buffer
      ..writeln('`${formatTimecode(segment.start)}` $attribution$text')
      ..writeln();
  }

  return buffer.toString();
}

/// One index entry: what it is, and every place it came from.
String renderWikiMarkdown({
  required WikiEntry entry,
  List<String> aliases = const [],
  List<WikiMention> mentions = const [],
}) {
  final buffer = StringBuffer()
    ..writeln('# ${entry.canonicalName}')
    ..writeln()
    ..writeln('- Kind: ${entry.kind.name}');

  if (aliases.isNotEmpty) {
    buffer.writeln('- Also known as: ${aliases.join(', ')}');
  }
  if (mentions.isNotEmpty) {
    buffer.writeln('- Appears in: ${formatCount(mentions.length, 'minute', 'minutes')}');
  }

  final summary = entry.summary ?? '';
  if (summary.isNotEmpty || entry.body.isNotEmpty) {
    buffer.writeln();
    if (entry.isGenerated) {
      buffer
        ..writeln('*Generated on device by ${entry.generatedBy}.*')
        ..writeln();
    }
    if (summary.isNotEmpty) {
      buffer
        ..writeln(summary)
        ..writeln();
    }
    if (entry.body.isNotEmpty) buffer.writeln(entry.body);
  }

  if (mentions.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('## Mentioned in')
      ..writeln();
    for (final mention in mentions) {
      final date = formatDateHeader(mention.occurredAt);
      final quote = mention.excerpt.trim();
      buffer.writeln(
        quote.isEmpty
            ? '- ${mention.recordingTitle} · $date'
            : '- ${mention.recordingTitle} · $date — $quote',
      );
    }
  }

  return buffer.toString();
}

/// A file name for one recording, safe on every platform an export can land on.
String exportFileName(Recording recording) {
  final date = recording.startedAt;
  final stamp =
      '${date.year}-${_two(date.month)}-${_two(date.day)}';
  final slug = _fileSlug(recording.title);
  return '$stamp-$slug.md';
}

/// The same name as the Markdown, so the two sit side by side wherever the
/// user puts them.
String audioExportFileName(Recording recording) =>
    exportFileName(recording).replaceFirst(RegExp(r'\.md$'), '.wav');

String wikiExportFileName(WikiEntry entry) =>
    '${entry.kind.name}-${entry.slug}.md';

String _two(int value) => value.toString().padLeft(2, '0');

/// Lowercase, ASCII-safe, and never empty.
///
/// Deliberately harsher than `slugify`: this string becomes a real file name
/// on a file system this app does not control, so anything that could be a
/// path separator, a reserved character, or a leading dot is removed rather
/// than transliterated.
String _fileSlug(String title) {
  final slug = title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  if (slug.isEmpty) return 'minute';
  // Leave room for the date prefix and the extension inside the 255-byte
  // limit every mainstream file system shares.
  return slug.length <= 80 ? slug : slug.substring(0, 80);
}

/// Names worth listing in the front matter, in the order first heard.
List<String> _namesIn(
  List<TranscriptSegment> segments,
  Map<int, Speaker> speakers,
) {
  final names = <String>[];
  for (final segment in segments) {
    final speaker = speakers[segment.speakerId];
    if (speaker == null || !speaker.isNamed) continue;
    final name = speaker.displayName!;
    if (!names.contains(name)) names.add(name);
  }
  return names;
}
