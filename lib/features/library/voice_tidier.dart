/// Removing the voices that were founded on a few seconds of speech, and
/// putting them back.
///
/// `stray_voices.dart` decides which they are. This gathers what that decision
/// needs and does the removal. It is offered in Settings and never runs by
/// itself.
library;

import 'package:drift/drift.dart';

import '../../core/db/database.dart';
import '../speakers/stray_voices.dart';

/// Everything a tidy took away, as it was.
///
/// In memory only: the way back lasts as long as the message that offers it.
class TidiedVoices {
  const TidiedVoices({
    required this.speakers,
    required this.samples,
    required this.lines,
  });

  final List<SpeakerRow> speakers;
  final List<SpeakerSampleRow> samples;

  /// Which transcript lines carried each voice: segment ids by speaker id.
  final Map<int, List<int>> lines;

  int get count => speakers.length;
}

class VoiceTidier {
  VoiceTidier(this._db, {required this.floors});

  final AppDatabase _db;

  /// How much speech founds a voice, by speaker model
  /// (`ModelSpec.minimumEnrollEvidence`).
  final Map<String, Duration> floors;

  /// The voices [tidy] would remove, kept current.
  Stream<StrayVoices> watch() => _evidence().watch().map(_straysAmong);

  /// Removes every stray voice and takes it off its lines, which stay in the
  /// transcripts without a name.
  ///
  /// One transaction, and the strays are looked for inside it: a voice that
  /// was named since the count was shown is not one any more.
  Future<TidiedVoices> tidy() => _db.transaction(() async {
    final ids = _straysAmong(await _evidence().get()).ids;
    final lines = _db.transcriptSegments;

    final speakers = await (_db.select(
      _db.speakers,
    )..where((s) => s.id.isIn(ids))).get();
    final samples = await (_db.select(
      _db.speakerSamples,
    )..where((s) => s.speakerId.isIn(ids))).get();
    final attributed = _db.selectOnly(lines)
      ..addColumns([lines.id, lines.speakerId])
      ..where(lines.speakerId.isIn(ids));
    final linesBySpeaker = <int, List<int>>{};
    for (final row in await attributed.get()) {
      if ((row.read(lines.id), row.read(lines.speakerId)) case (
        final line?,
        final speaker?,
      )) {
        (linesBySpeaker[speaker] ??= []).add(line);
      }
    }

    // The foreign keys would do the first two. Said here, because what is
    // taken has to be exactly what was read above.
    await (_db.update(lines)..where((t) => t.speakerId.isIn(ids))).write(
      const TranscriptSegmentsCompanion(speakerId: Value(null)),
    );
    await (_db.delete(
      _db.speakerSamples,
    )..where((s) => s.speakerId.isIn(ids))).go();
    await (_db.delete(_db.speakers)..where((s) => s.id.isIn(ids))).go();

    return TidiedVoices(
      speakers: speakers,
      samples: samples,
      lines: linesBySpeaker,
    );
  });

  /// Puts back what [tidy] took, under the same ids.
  ///
  /// A line that has been given to somebody since keeps them. One transaction,
  /// and plain inserts: an id that is taken stops it with nothing changed.
  /// None can be, because all three tables are `AUTOINCREMENT`, which never
  /// gives a deleted row's id to another.
  Future<void> undo(TidiedVoices tidied) => _db.transaction(() async {
    await _db.batch((batch) {
      batch
        ..insertAll(_db.speakers, tidied.speakers)
        ..insertAll(_db.speakerSamples, tidied.samples);
      for (final MapEntry(key: speaker, value: lines) in tidied.lines.entries) {
        batch.update(
          _db.transcriptSegments,
          TranscriptSegmentsCompanion(speakerId: Value(speaker)),
          where: (t) => t.id.isIn(lines) & t.speakerId.isNull(),
        );
      }
    });
  });

  StrayVoices _straysAmong(List<QueryRow> rows) =>
      StrayVoices.among(rows.map(_evidenceFrom), floors);

  /// One row per voice, added up by SQLite: no embedding is ever read.
  Selectable<QueryRow> _evidence() => _db.customSelect(
    'SELECT s.id, s.display_name, s.is_self, s.embedding_model_id, '
    // Per model, and the most of them (`VoiceEvidence.heard`).
    '(SELECT SUM(x.end_ms - x.start_ms) FROM speaker_samples x '
    'WHERE x.speaker_id = s.id GROUP BY x.embedding_model_id '
    'ORDER BY 1 DESC LIMIT 1) AS heard_ms, '
    '(EXISTS (SELECT 1 FROM wiki_entries w WHERE w.speaker_id = s.id) '
    'OR EXISTS (SELECT 1 FROM wiki_suggestions q WHERE q.speaker_id = s.id)'
    ') AS is_referenced '
    'FROM speakers s',
    readsFrom: {
      _db.speakers,
      _db.speakerSamples,
      _db.wikiEntries,
      _db.wikiSuggestions,
    },
  );

  static VoiceEvidence _evidenceFrom(QueryRow row) => VoiceEvidence(
    id: row.read<int>('id'),
    displayName: row.readNullable<String>('display_name'),
    isSelf: row.read<bool>('is_self'),
    embeddingModelId: row.read<String>('embedding_model_id'),
    heard: switch (row.readNullable<int>('heard_ms')) {
      final ms? => Duration(milliseconds: ms),
      null => null,
    },
    isReferenced: row.read<bool>('is_referenced'),
  );
}
