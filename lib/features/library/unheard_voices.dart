/// Which voices nothing in the archive was said by any more.
///
/// One definition, for the two things that can take a voice's last line away:
/// deleting a recording (`RecordingEraser`) and finding its speakers again
/// (`RecordingRepository.replaceVoices`). What each does about it differs. A
/// recording deleted for good takes a voice heard nowhere else with it, whoever
/// named it; Re-detect only ever removes one that nobody named.
library;

import 'package:drift/drift.dart';

import '../../core/db/database.dart';

/// True for a voice with no line in any recording and no sample from one.
Expression<bool> isHeardNowhere(AppDatabase db, $SpeakersTable speaker) {
  final lines = db.transcriptSegments;
  final samples = db.speakerSamples;
  return notExistsQuery(
        db.selectOnly(lines)
          ..addColumns([lines.id])
          ..where(lines.speakerId.equalsExp(speaker.id)),
      ) &
      notExistsQuery(
        db.selectOnly(samples)
          ..addColumns([samples.id])
          ..where(samples.speakerId.equalsExp(speaker.id)),
      );
}
