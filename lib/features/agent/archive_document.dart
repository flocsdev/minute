/// The one renderer, and the reason there is only one.
///
/// `grep` emits `recordings/2026-07-21/platform-sync.md:34: …`. The model may
/// then call `read_file` on that path, and the Ask screen turns `path:line` into
/// a tap that jumps to a timestamp. All three have to agree on what line 34 is,
/// or the citation is a lie the UI presents as fact.
///
/// The tempting shortcut — "line number is the segment index" — is wrong: it
/// ignores the title, the metadata line, the summary block, and the gap markers
/// that sit between segments. **A line number cannot be computed without knowing
/// what precedes it.** So grep locates its hits by rendering the document, and
/// `read_file` prints the same document. Consistency by construction rather than
/// by convention.
///
/// This is deliberately *not* `renderRecordingMarkdown`. That serves
/// the user-facing export (decision P4) and is allowed blank lines and prose.
/// This one is dense and line-addressable, because a blank line here costs the
/// model context and shifts every number below it. Making one serve both would
/// compromise both.
///
/// Everything in this file is pure. It takes already-fetched domain models and
/// returns lines, which is what lets the line-numbering contract be tested
/// without a database anywhere near it.
library;

import '../../shared/formatters.dart';
import '../library/recording.dart';
import 'archive_paths.dart';

/// What a citation on a line jumps to.
///
/// Sealed rather than nullable fields: a segment line resolves to a timestamp, a
/// note line resolves only to its recording, and a wiki line resolves to
/// nothing until Phase 5 gives entries provenance. Collapsing those into one
/// class with nullable members would make every consumer guess which case it
/// had.
sealed class LineAnchor {
  const LineAnchor();
}

/// The line is one utterance. A citation here opens the transcript at [startMs].
final class SegmentAnchor extends LineAnchor {
  const SegmentAnchor({
    required this.recordingId,
    required this.segmentId,
    required this.startMs,
  });

  final int recordingId;
  final int segmentId;
  final int startMs;

  @override
  bool operator ==(Object other) =>
      other is SegmentAnchor &&
      other.recordingId == recordingId &&
      other.segmentId == segmentId &&
      other.startMs == startMs;

  @override
  int get hashCode => Object.hash(recordingId, segmentId, startMs);

  @override
  String toString() => 'SegmentAnchor($recordingId/$segmentId @$startMs)';
}

/// The line belongs to a recording but has no timestamp — a title, a summary.
final class RecordingAnchor extends LineAnchor {
  const RecordingAnchor(this.recordingId);

  final int recordingId;

  @override
  bool operator ==(Object other) =>
      other is RecordingAnchor && other.recordingId == recordingId;

  @override
  int get hashCode => recordingId.hashCode;

  @override
  String toString() => 'RecordingAnchor($recordingId)';
}

/// A run of utterances that search by meaning matched as one passage.
///
/// Not a line anchor in the citation sense: no rendered line carries it. It
/// rides on a search hit and tells the context builder which lines to show —
/// [fromSegmentId] through [toSegmentId], in document order — because the
/// passage was embedded whole and nothing says which of its lines the question
/// was about.
final class PassageAnchor extends LineAnchor {
  const PassageAnchor({
    required this.recordingId,
    required this.fromSegmentId,
    required this.toSegmentId,
  });

  final int recordingId;
  final int fromSegmentId;
  final int toSegmentId;

  @override
  bool operator ==(Object other) =>
      other is PassageAnchor &&
      other.recordingId == recordingId &&
      other.fromSegmentId == fromSegmentId &&
      other.toSegmentId == toSegmentId;

  @override
  int get hashCode => Object.hash(recordingId, fromSegmentId, toSegmentId);

  @override
  String toString() =>
      'PassageAnchor($recordingId/$fromSegmentId..$toSegmentId)';
}

/// One line of a rendered document.
class DocumentLine {
  const DocumentLine({
    required this.number,
    required this.text,
    this.anchor,
    this.note,
    this.isGap = false,
  });

  /// 1-indexed, matching what `grep` prints and `read_file` shows.
  final int number;

  final String text;

  /// Null for lines a citation cannot meaningfully point at.
  final LineAnchor? anchor;

  /// Which of a recording's notes the line is in, its heading included.
  final NoteKind? note;

  /// An interruption: a stretch of the recording with nothing said in it.
  final bool isGap;

  @override
  String toString() => '$number: $text';
}

/// What somebody who follows a citation into a recording is shown: something
/// that was said, one of its notes, or neither, and then it is the recording
/// alone.
typedef DocumentPlace = ({SegmentAnchor? said, NoteKind? note});

/// A virtual file, rendered.
class ArchiveDocument {
  ArchiveDocument({required this.path, required this.lines});

  final VirtualPath path;
  final List<DocumentLine> lines;

  int get lineCount => lines.length;

  /// The line numbered [number], or null when it is out of range.
  DocumentLine? line(int number) =>
      number < 1 || number > lines.length ? null : lines[number - 1];

  /// The place line [number] of a recording's document is about.
  ///
  /// The heading over the transcript is about what follows it, and so is an
  /// interruption. The title and the line of facts under it are about the
  /// recording, and so is a number the document does not have.
  DocumentPlace placeOf(int number) {
    final cited = line(number);
    if (cited == null) return _nowhere;
    if (cited.note case final note?) return (said: null, note: note);
    final inTranscript =
        cited.anchor is SegmentAnchor || cited.text.startsWith('## ');
    return (
      said: inTranscript ? _said(lines.skip(number - 1)).firstOrNull : null,
      note: null,
    );
  }

  /// The place of the moment [at]: the last thing that had begun by then.
  DocumentPlace placeAt(Duration at) {
    // A timecode has no fractions, so its second has to be over.
    final by = at.inMilliseconds + 999;
    return (
      said: _said(lines).takeWhile((said) => said.startMs <= by).lastOrNull,
      note: null,
    );
  }

  static const DocumentPlace _nowhere = (said: null, note: null);

  static Iterable<SegmentAnchor> _said(Iterable<DocumentLine> lines) => lines
      .where((line) => !line.isGap)
      .map((line) => line.anchor)
      .whereType<SegmentAnchor>();

  /// The ±[radius] window around [number], clamped to the document.
  ///
  /// This is `grep`'s two-lines-either-side context, and it clamps rather than
  /// pads: a match on line 1 has no line -1, and inventing blank lines for it
  /// would put a `path:-1:` in output the model is told to trust.
  List<DocumentLine> window(int number, {int radius = 2}) {
    final from = (number - radius).clamp(1, lines.length);
    final to = (number + radius).clamp(1, lines.length);
    return lines.sublist(from - 1, to);
  }
}

/// Renders a recording: title, metadata, notes, then the transcript.
///
/// [speakerNames] maps speaker id to the label to print. Attribution is the
/// difference between a transcript and an answer to *"what did Maya say about
/// the migration"*, so it goes inline on the utterance rather than into a
/// separate block the model would have to correlate.
ArchiveDocument renderRecordingDocument({
  required VirtualPath path,
  required Recording recording,
  required List<Note> notes,
  required List<TranscriptSegment> segments,
  Map<int, String> speakerNames = const {},
}) {
  final lines = <DocumentLine>[];
  var number = 1;

  void emit(
    String text,
    LineAnchor anchor, {
    NoteKind? note,
    bool isGap = false,
  }) {
    lines.add(
      DocumentLine(
        number: number++,
        text: text,
        anchor: anchor,
        note: note,
        isGap: isGap,
      ),
    );
  }

  final self = RecordingAnchor(recording.id);

  emit('# ${recording.title}', self);
  emit(
    '${formatFullDate(recording.startedAt)} ${recording.startedAt.year} · '
    '${formatDuration(recording.duration)} · '
    'transcribed by ${recording.asrModelId}',
    self,
  );

  // Notes before the transcript: a summary is the densest answer in the file,
  // and read_file's first page should reach it without paging.
  for (final note in notes) {
    final provenance = switch (note.provenance) {
      null => '',
      final said => ' ($said)',
    };
    emit('## ${_noteHeading(note)}$provenance', self, note: note.kind);
    for (final body in _bodyLines(note.body)) {
      emit(body, self, note: note.kind);
    }
  }

  emit('## Transcript', self);

  if (segments.isEmpty) {
    emit('(no transcript yet)', self);
    return ArchiveDocument(path: path, lines: lines);
  }

  for (final segment in segments) {
    final anchor = SegmentAnchor(
      recordingId: segment.recordingId,
      segmentId: segment.id,
      startMs: segment.start.inMilliseconds,
    );

    if (segment.isGap) {
      // A gap is content, not an absence. A transcript that quietly joins two
      // sides of a two-minute hole reads as continuous, which is worse than no
      // transcript (`docs/eng/04-audio-capture.md` §4) — and the model would
      // draw conclusions across it.
      emit(
        '${formatTimecode(segment.start)}  ⟨ recording interrupted for '
        '${formatDuration(segment.length)} ⟩',
        anchor,
        isGap: true,
      );
      continue;
    }

    final speaker = segment.speakerId == null
        ? null
        : speakerNames[segment.speakerId];
    final attribution = speaker == null ? '' : '$speaker: ';
    emit(
      '${formatTimecode(segment.start)}  $attribution${segment.displayText}',
      anchor,
    );
  }

  return ArchiveDocument(path: path, lines: lines);
}

/// Renders a standalone note — what `/notes/<slug>.md` resolves to.
ArchiveDocument renderNoteDocument({
  required VirtualPath path,
  required Note note,
  String? recordingTitle,
}) {
  final lines = <DocumentLine>[];
  var number = 1;
  final anchor = note.recordingId == null
      ? null
      : RecordingAnchor(note.recordingId!);

  void emit(String text) {
    lines.add(DocumentLine(number: number++, text: text, anchor: anchor));
  }

  emit('# ${note.title}');
  final origin = recordingTitle == null
      ? 'Archive note'
      : 'From $recordingTitle';
  final provenance = note.provenance ?? 'written by hand';
  emit('$origin · ${_noteHeading(note)} · $provenance');

  for (final body in _bodyLines(note.body)) {
    emit(body);
  }

  return ArchiveDocument(path: path, lines: lines);
}

/// Renders a wiki entry — what `/wiki/<section>/<slug>.md` resolves to.
///
/// [aliases] and [mentions] are appended *below* the body, never inserted above
/// it. Line numbers are citations here (see [_bodyLines]), so a section that
/// grows at the top would silently move every `path:line` the agent has already
/// emitted for this file.
ArchiveDocument renderWikiDocument({
  required VirtualPath path,
  required WikiEntry entry,
  List<String> aliases = const [],
  List<WikiMention> mentions = const [],
}) {
  final lines = <DocumentLine>[];
  var number = 1;

  void emit(String text, [LineAnchor? anchor]) {
    lines.add(DocumentLine(number: number++, text: text, anchor: anchor));
  }

  emit('# ${entry.canonicalName}');
  final provenance = entry.generatedBy == null
      ? 'written by hand'
      : 'generated on device by ${entry.generatedBy}';
  emit('${_wikiKindLabel(entry.kind)} · $provenance');

  if (aliases.isNotEmpty) {
    emit('Also known as: ${aliases.join(', ')}');
  }

  final summary = entry.summary ?? '';
  if (summary.isNotEmpty) emit(summary);

  final body = _bodyLines(entry.body);
  for (final line in body) {
    emit(line);
  }

  if (mentions.isNotEmpty) {
    emit('## Mentioned in');
    for (final mention in mentions) {
      // The anchor is what makes a mention a citation the user can follow, and
      // it is why this loop emits one line per mention rather than a block.
      final anchor = switch (mention) {
        WikiMention(recordingId: final id?, segmentId: final segment?) =>
          SegmentAnchor(
            recordingId: id,
            segmentId: segment,
            startMs: mention.startMs ?? 0,
          ),
        WikiMention(recordingId: final id?) => RecordingAnchor(id),
        _ => null,
      };
      emit('${mention.recordingTitle} — ${mention.excerpt}', anchor);
    }
  }

  // Only when there is genuinely nothing to read. An entry with backlinks but
  // no generated prose is the normal state on the 4 GB tier, where the indexer
  // links but never writes — telling the model that file is empty would send it
  // looking elsewhere for something it is already holding.
  if (summary.isEmpty && body.isEmpty && mentions.isEmpty) {
    emit('(no notes recorded for this entry yet)');
  }

  return ArchiveDocument(path: path, lines: lines);
}

String _noteHeading(Note note) => switch (note.kind) {
  NoteKind.summary => 'Summary',
  // `Decided`, `Key points`: the shape's own word for the list.
  NoteKind.keyPoints => note.title,
  NoteKind.actionItems => 'Action items',
  // One of the archive's own may have been written by the agent; the one on a
  // recording is only ever typed.
  NoteKind.userNote =>
    note.recordingId == null ? 'Note' : "The user's own note",
  NoteKind.cleanup => 'Cleanup log',
};

String _wikiKindLabel(WikiKind kind) => switch (kind) {
  WikiKind.person => 'Person',
  WikiKind.project => 'Project',
  WikiKind.topic => 'Topic',
  WikiKind.org => 'Organisation',
};

/// Splits a body into lines, dropping blank ones.
///
/// The document carries no blank lines at all. Two reasons, and both bind: a
/// blank line spends tokens saying nothing, and it shifts every line number
/// below it — so a stray trailing newline in a summary would move every
/// transcript citation in the file by one.
List<String> _bodyLines(String body) => body
    .split('\n')
    .map((line) => line.trimRight())
    .where((line) => line.isNotEmpty)
    .toList();
