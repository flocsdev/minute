/// What the citations in an answer lead to: a recording at a moment, one of its
/// notes, or somebody or something in people and topics.
///
/// The path says which file, by the name the archive had for it when the answer
/// was written ([ThreadSources]). The line says where in it, by the document the
/// model was shown ([ArchiveDocument.placeOf]). Nothing of either is stored with
/// the answer, so both are worked out again from the archive as it is now.
library;

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../../core/db/database.dart';
import '../../shared/formatters.dart';
import '../index/index_words.dart';
import '../library/recording.dart';
import 'archive_document.dart';
import 'archive_paths.dart';
import 'cited_answer.dart';
import 'thread_sources.dart';

/// Where a citation leads. Two that are equal are one source.
@immutable
sealed class AnswerSource {
  const AnswerSource();
}

final class RecordingSource extends AnswerSource {
  const RecordingSource(this.recording, {this.said, this.note});

  final Recording recording;

  /// What was said there, when it is known.
  final SegmentAnchor? said;

  /// The note it is from, when it is not from the transcript.
  final NoteKind? note;

  @override
  bool operator ==(Object other) =>
      other is RecordingSource &&
      other.recording.id == recording.id &&
      other.said == said &&
      other.note == note;

  @override
  int get hashCode => Object.hash(recording.id, said, note);
}

final class EntrySource extends AnswerSource {
  const EntrySource({required this.id, required this.name, required this.kind});

  final int id;
  final String name;
  final WikiKind kind;

  @override
  bool operator ==(Object other) => other is EntrySource && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Deleted since, or not to be told apart from another any more.
final class MissingSource extends AnswerSource {
  const MissingSource(this.file);

  final String file;

  /// `recordings`, `notes` or `wiki`.
  String get directory => file.substring(0, file.indexOf('/'));

  @override
  bool operator ==(Object other) => other is MissingSource && other.file == file;

  @override
  int get hashCode => file.hashCode;
}

/// The archive's files under every name they are known to have had.
class ArchiveNames {
  ArchiveNames({
    required this._sources,
    this._entries = const [],
    this._notesChangedAt = const {},
  });

  static Future<ArchiveNames> read(AppDatabase db) async {
    final notes = db.notes;
    final changedAt = notes.updatedAt.max();
    final changes = db.selectOnly(notes)
      ..addColumns([notes.recordingId, changedAt])
      ..groupBy([notes.recordingId]);
    final entries = await db.select(db.wikiEntries).get();
    return ArchiveNames(
      sources: await ThreadSources.read(db),
      entries: [for (final row in entries) WikiEntry.fromRow(row)],
      notesChangedAt: {
        for (final row in await changes.get())
          if ((row.read(notes.recordingId), row.read(changedAt))
              case (final id?, final at?))
            id: DateTime.fromMillisecondsSinceEpoch(at),
      },
    );
  }

  final ThreadSources _sources;
  final List<WikiEntry> _entries;
  final Map<int, DateTime> _notesChangedAt;

  /// What an answer written at [askedAt] called [file].
  AnswerSource sourceOf(String file, DateTime askedAt) {
    if (file.startsWith('$wikiDir/')) return _entryAt(file);

    final note = _sources.noteAt(file, askedAt);
    final row = note == null
        ? _sources.recordingAt(file, askedAt)
        : _sources.recordingWithId(note.recordingId);
    // One that can still be brought back is gone until it is.
    if (row == null || row.deletedAt != null) return MissingSource(file);
    return RecordingSource(Recording.fromRow(row), note: note?.kind);
  }

  AnswerSource _entryAt(String file) {
    for (final entry in _entries) {
      final path = '$wikiDir/${wikiDirectoryFor(entry.kind)}/'
          '${archiveFileName(entry.slug)}';
      if (path == file) {
        return EntrySource(
          id: entry.id,
          name: entry.canonicalName,
          kind: entry.kind,
        );
      }
    }
    return MissingSource(file);
  }

  /// Whether the lines of [recordingId]'s document are still numbered as they
  /// were at [askedAt]. Its notes stand above the transcript, so one written or
  /// changed since has moved everything below it.
  bool numberedAsAt(DateTime askedAt, {required int recordingId}) =>
      !(_notesChangedAt[recordingId]?.isAfter(askedAt) ?? false);
}

/// The sources of one answer, each once, and which of them each of its
/// citations is.
class AnswerSources {
  AnswerSources._(this.sources, this._indices);

  final List<AnswerSource> sources;
  final List<int> _indices;

  /// Which of [sources] the [citation]th of the answer's citations leads to.
  int indexOf(int citation) => _indices[citation];

  /// [spans] with every mark standing for one of [sources], and one mark where
  /// two in a row turned out to be the same.
  List<AnswerSpan> number(List<AnswerSpan> spans) {
    final numbered = <AnswerSpan>[];
    int? before;
    for (final span in spans) {
      switch (span) {
        case WordsSpan(:final text):
          numbered.add(span);
          if (text.trim().isNotEmpty) before = null;
        case MarkSpan(:final citation):
          final source = indexOf(citation);
          if (source == before) {
            // The space between the two.
            if (numbered.last is WordsSpan) numbered.removeLast();
            continue;
          }
          numbered.add(MarkSpan(source));
          before = source;
      }
    }
    return numbered;
  }
}

/// What a source is called in the list under an answer.
String sourceName(AnswerSource source) => switch (source) {
  RecordingSource(:final recording) => recording.title,
  EntrySource(:final name) => name,
  MissingSource(directory: wikiDir) => 'An entry that is no longer here',
  MissingSource(directory: notesDir) => 'A summary that is no longer here',
  MissingSource() => 'A recording that is no longer here',
};

/// Where in it: the day and the moment, or which of its notes.
List<String> sourceFacts(AnswerSource source, {DateTime? now}) =>
    switch (source) {
      RecordingSource(:final recording, :final said, :final note) => [
        formatDay(recording.startedAt, now: now),
        if (said != null)
          formatTimecodeShort(Duration(milliseconds: said.startMs)),
        ?switch (note) {
          null => null,
          NoteKind.actionItems => 'to do',
          NoteKind.userNote => 'note',
          NoteKind.summary || NoteKind.keyPoints || NoteKind.cleanup =>
            'summary',
        },
      ],
      EntrySource(:final kind) => [kind.noun],
      MissingSource() => const [],
    };

/// Works out where [citations], from an answer written at [askedAt], lead.
///
/// [documentOf] renders a recording as the model is shown it. It is asked once
/// for each recording that is cited by line.
Future<AnswerSources> resolveSources(
  List<Citation> citations, {
  required DateTime askedAt,
  required ArchiveNames names,
  required Future<ArchiveDocument?> Function(int recordingId) documentOf,
}) async {
  final documents = <int, ArchiveDocument?>{};
  final sources = <AnswerSource>[];
  final indices = <int>[];

  for (final citation in citations) {
    var source = names.sourceOf(citation.file, askedAt);
    if (source case RecordingSource(:final recording, note: null)
        when citation.line != null || citation.at != null) {
      if (!documents.containsKey(recording.id)) {
        documents[recording.id] = await documentOf(recording.id);
      }
      final place = _placeOf(
        citation,
        documents[recording.id],
        numbered: names.numberedAsAt(askedAt, recordingId: recording.id),
      );
      source = RecordingSource(recording, said: place?.said, note: place?.note);
    }
    var index = sources.indexOf(source);
    if (index < 0) {
      index = sources.length;
      sources.add(source);
    }
    indices.add(index);
  }
  return AnswerSources._(sources, indices);
}

DocumentPlace? _placeOf(
  Citation citation,
  ArchiveDocument? document, {
  required bool numbered,
}) {
  if (document == null) return null;
  if (citation.at case final at?) return document.placeAt(at);
  // A time that may be wrong is worse than none: it would be shown as where
  // something was said.
  if (citation.line case final line? when numbered) {
    return document.placeOf(line);
  }
  return null;
}
