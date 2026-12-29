/// Which recordings a kept answer read, worked out from the paths in it.
///
/// A thread stores no recording ids. What ties it to a recording is what the
/// archive's own namespace calls one: the answer cites `path:line`, and every
/// step that showed the model something names the file it came from. Those
/// paths are built from titles, so they are only as good as what is known about
/// the names a recording has had.
///
/// Two earlier names can be worked out from the row: the timestamp a recording
/// starts with, and the file name an import came with. A name a person or a
/// summary gave and a rename then replaced is gone. A path like that is still
/// resolved when only one recording of its day can have been meant. When more
/// than one could, it is resolved to none: the eraser deletes what it finds
/// here, and somebody's answers are not deleted on a guess. The Ask screen
/// links what it finds, and a link to the wrong recording is no better.
library;

import '../../core/db/database.dart';
import '../import/import_staging.dart' show titleFromFileName;
import '../library/recording.dart' show timestampTitle;
import 'archive_paths.dart';
import 'ask_threads.dart';

/// The parts of a note that name it, without its text.
typedef NamedNote = ({
  int id,
  int? recordingId,
  String title,
  NoteKind kind,
  int createdAt,
});

class ThreadSources {
  /// [recordings] and [notes] are the whole archive's, those deleted and not
  /// yet purged included. One left out would make a path that could mean two
  /// recordings look as if it could only mean the other.
  ThreadSources({required List<RecordingRow> recordings, required this.notes})
    : _recordings = [for (final row in recordings) _Named(row)];

  /// Everything in [db] that has, or had, a name in the archive.
  static Future<ThreadSources> read(AppDatabase db) async {
    final notes = db.notes;
    final named = db.selectOnly(notes)
      ..addColumns([
        notes.id,
        notes.recordingId,
        notes.title,
        notes.kind,
        notes.createdAt,
      ]);
    return ThreadSources(
      recordings: await db.select(db.recordings).get(),
      notes: [
        for (final row in await named.get())
          if ((
                row.read(notes.id),
                row.read(notes.title),
                row.readWithConverter(notes.kind),
                row.read(notes.createdAt),
              )
              case (final id?, final title?, final kind?, final createdAt?))
            (
              id: id,
              recordingId: row.read(notes.recordingId),
              title: title,
              kind: kind,
              createdAt: createdAt,
            ),
      ],
    );
  }

  final List<_Named> _recordings;
  final List<NamedNote> notes;

  /// The recordings [turn] cites or was shown any of.
  Set<int> readBy(SavedAskTurn turn) {
    final askedAt = turn.askedAt.millisecondsSinceEpoch;
    return {
      for (final passage in [
        turn.answer,
        for (final step in turn.trail)
          // One that failed showed the model nothing, and may name a file
          // that never was.
          if (!step.isError) ...[step.summary, ?step.output],
      ]) ...[
        for (final match in _recordingPath.allMatches(passage))
          ?_recordingNamed(match[1] ?? '', match[2] ?? '', askedAt),
        for (final match in _notePath.allMatches(passage))
          ?_noteNamed(match[1] ?? '', askedAt)?.recordingId,
      ],
    };
  }

  /// The recording an answer written at [askedAt] called [file], deleted or
  /// not, or null when that cannot be told.
  RecordingRow? recordingAt(String file, DateTime askedAt) {
    final match = _recordingPath.firstMatch(file);
    if (match == null) return null;
    final id = _recordingNamed(
      match[1] ?? '',
      match[2] ?? '',
      askedAt.millisecondsSinceEpoch,
    );
    return recordingWithId(id);
  }

  RecordingRow? recordingWithId(int? id) =>
      _recordings.where((r) => r.row.id == id).firstOrNull?.row;

  /// The note an answer written at [askedAt] called [file].
  NamedNote? noteAt(String file, DateTime askedAt) {
    final match = _notePath.firstMatch(file);
    if (match == null) return null;
    return _noteNamed(match[1] ?? '', askedAt.millisecondsSinceEpoch);
  }

  int? _recordingNamed(String day, String stem, int askedAt) {
    final thatDay = [
      for (final recording in _recordings)
        if (recording.day == day && recording.row.startedAt <= askedAt)
          recording,
    ];
    final called = thatDay.where((r) => r.wasCalled(stem)).toList();
    if (called.isNotEmpty) return _only(called)?.row.id;

    // A name none of them is known to have had. The id in the file name says
    // which when there is one, because an id never changes.
    final renamed = thatDay.where((r) => r.mayHaveHadOtherNames).toList();
    final byId = renamed.where((r) => stem.endsWith('-${r.row.id}')).toList();
    return _only(byId.isEmpty ? renamed : byId)?.row.id;
  }

  NamedNote? _noteNamed(String stem, int askedAt) {
    final byId = notes
        .where((n) => stem.endsWith('-${noteKindSlug(n.kind)}-${n.id}'))
        .toList();
    if (byId.isNotEmpty) return _only(byId);
    return _only([
      for (final note in notes)
        if (note.createdAt <= askedAt &&
            noteSlug(note.title, note.kind) == stem)
          note,
    ]);
  }

  static T? _only<T>(List<T> found) => found.length == 1 ? found.first : null;
}

/// A recording, and every name it is known to have had.
class _Named {
  _Named(this.row)
    : day = dayDirectory(_startOf(row)),
      _slugs = {
        slugify(row.title),
        if (row.importedFrom case final file?)
          slugify(titleFromFileName(file))
        else ...[
          // Named at the tap and started when the model was loaded, which can
          // be in the next minute.
          slugify(timestampTitle(_startOf(row))),
          slugify(
            timestampTitle(_startOf(row).subtract(const Duration(minutes: 1))),
          ),
        ],
      };

  final RecordingRow row;
  final String day;
  final Set<String> _slugs;

  /// Whether the archive could have called this [stem], in either form a file
  /// name takes.
  bool wasCalled(String stem) =>
      _slugs.any((slug) => stem == slug || stem == '$slug-${row.id}');

  /// False while it still has the timestamp it started with.
  bool get mayHaveHadOtherNames => !row.titleIsAuto;

  static DateTime _startOf(RecordingRow row) =>
      DateTime.fromMillisecondsSinceEpoch(row.startedAt);
}

final RegExp _recordingPath = RegExp(
  r'recordings/(\d{4}-\d{2}-\d{2})/([a-z0-9-]+)\.md',
);
final RegExp _notePath = RegExp(r'notes/([a-z0-9-]+)\.md');
