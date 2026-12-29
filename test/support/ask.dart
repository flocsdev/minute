import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/agent/answer_sources.dart';
import 'package:minute/features/agent/archive_document.dart';
import 'package:minute/features/agent/archive_paths.dart';
import 'package:minute/features/agent/thread_sources.dart';
import 'package:minute/features/library/recording.dart';

/// What Ask looks the sources of an answer up in: these recordings under these
/// names, each with these notes and this transcript.
List<Override> archiveOverrides({
  List<Recording> recordings = const [],
  List<WikiEntry> entries = const [],
  List<Note> notes = const [],
  List<TranscriptSegment> segments = const [],
}) => [
  archiveNamesProvider.overrideWith(
    (ref) async => ArchiveNames(
      sources: ThreadSources(
        recordings: [for (final recording in recordings) _rowOf(recording)],
        notes: const [],
      ),
      entries: entries,
    ),
  ),
  recordingDocumentProvider.overrideWith((ref, id) async {
    final recording = recordings.where((r) => r.id == id).firstOrNull;
    if (recording == null) return null;
    return renderRecordingDocument(
      path: parseArchivePath(archivePathOf(recording)),
      recording: recording,
      notes: notes,
      segments: segments,
    );
  }),
];

/// What the archive calls [recording].
String archivePathOf(Recording recording) =>
    '$recordingsDir/${dayDirectory(recording.startedAt)}/'
    '${archiveFileName(slugify(recording.title))}';

RecordingRow _rowOf(Recording recording) => RecordingRow(
  id: recording.id,
  uuid: recording.uuid,
  title: recording.title,
  titleIsAuto: false,
  startedAt: recording.startedAt.millisecondsSinceEpoch,
  durationMs: recording.duration.inMilliseconds,
  kind: recording.kind,
  audioRetained: false,
  asrModelId: recording.asrModelId,
  effectiveSampleRate: recording.effectiveSampleRate,
  state: recording.state,
  summaryAttempts: 0,
);
