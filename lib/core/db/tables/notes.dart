import 'package:drift/drift.dart';

import 'recordings.dart';

/// What a note is.
///
/// [summary], [keyPoints] and [actionItems] are the parts of one summary, and
/// one model writes them together; [userNote] is typed by a person.
/// [cleanup] exists so a re-run can be attributed and audited — the cleaned
/// text itself lives on `transcript_segments`, not here.
///
/// [keyPoints] is whatever list the summary's shape calls for, so its title
/// says which: `Decided`, `Key points`, `Questions and answers`. It and
/// [actionItems] keep one item per line.
///
/// Persisted by name, so a value may be added but never renamed. Declared in
/// the order a reader meets them, which `Note.inReadingOrder` relies on.
enum NoteKind { summary, keyPoints, actionItems, userNote, cleanup }

/// Prose attached to a recording.
///
/// [generatedBy] is the model id that wrote it, null when a person did, and
/// [generatedOn] is where that model ran. The UI reads both to say who wrote it:
/// a machine's contribution has to stay visually falsifiable (decision G3), and
/// that means the provenance has to survive in the store, not just in the widget
/// that rendered it.
@DataClassName('NoteRow')
@TableIndex(name: 'notes_recording_kind', columns: {#recordingId, #kind})
class Notes extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Stable across export; the integer id is not.
  TextColumn get uuid => text().unique()();

  /// Null for a note that belongs to the archive rather than one recording.
  IntColumn get recordingId => integer()
      .nullable()
      .references(Recordings, #id, onDelete: KeyAction.cascade)();

  TextColumn get title => text()();
  TextColumn get body => text()();

  TextColumn get kind => textEnum<NoteKind>()();

  /// The model id that wrote this, or null when a person did.
  TextColumn get generatedBy => text().nullable()();

  /// Where [generatedBy] ran when that was not this phone, as answers name it:
  /// `OpenAI`, `192.168.1.20:1234` (`OnlineRoute.recipient`). Null for this
  /// phone, which is what it was for everything written before schema v13, and
  /// for what a person wrote.
  TextColumn get generatedOn => text().nullable()();
  IntColumn get generatedAt => integer().nullable()();

  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
}
