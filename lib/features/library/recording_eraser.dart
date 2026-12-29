/// Removing one recording for good, and what was drawn from it.
///
/// The foreign keys take what belongs to the recording: its transcript, notes,
/// ticked to-dos, search vectors, voice samples and index links, and the search
/// index follows through its triggers. What is left to do here is what was
/// *made from* the recording and lives somewhere else: the voices that learned
/// from it, the index entries written from it, and the kept answers that read
/// it.
///
/// Only a purge comes here, never the delete a person can undo
/// (`docs/eng/05-data-layer.md` §8).
library;

import 'package:drift/drift.dart';

import '../../core/db/database.dart';
import '../../core/db/embeddings.dart';
import '../agent/archive_paths.dart';
import '../agent/ask_threads.dart';
import '../agent/thread_sources.dart';
import '../speakers/speaker_resolver.dart';
import 'unheard_voices.dart';

class RecordingEraser {
  RecordingEraser(this._db);

  final AppDatabase _db;

  /// Deletes the row of [recordingId] and everything drawn from it.
  ///
  /// One transaction: a recording that is gone while a voice still carries it
  /// would leave nothing that says there is something left to forget.
  ///
  /// Another recording that is deleted and can still be restored counts as
  /// there throughout, because restoring it has to bring everything back.
  Future<void> erase(int recordingId) => _db.transaction(() async {
    // Asked while the rows that answer are still there.
    final voices = await _voicesIn(recordingId);
    final entries = await _entriesMentionedIn(recordingId);
    await _deleteThreadsThatRead(recordingId);
    await _forgetQuestionsFrom(recordingId);

    await (_db.delete(
      _db.recordings,
    )..where((r) => r.id.equals(recordingId))).go();

    for (final speakerId in voices) {
      await _relearn(speakerId);
    }
    await _forgetEntries(entries);
  });

  // ── Voices ────────────────────────────────────────────────────────────────

  /// Everybody heard in the recording, by a sample or by a line.
  Future<Set<int>> _voicesIn(int recordingId) async {
    final samples = _db.speakerSamples;
    final lines = _db.transcriptSegments;
    final sampled = _db.selectOnly(samples, distinct: true)
      ..addColumns([samples.speakerId])
      ..where(samples.recordingId.equals(recordingId));
    final attributed = _db.selectOnly(lines, distinct: true)
      ..addColumns([lines.speakerId])
      ..where(lines.recordingId.equals(recordingId));
    return {
      for (final row in await sampled.get()) ?row.read(samples.speakerId),
      for (final row in await attributed.get()) ?row.read(lines.speakerId),
    };
  }

  /// Makes a voice again from the samples it has left, or deletes it when it is
  /// heard nowhere any more.
  ///
  /// The stored profile is a running average, and one recording cannot be taken
  /// back out of it. The samples were never averaged, so the profile is built
  /// from them, in its own model's space only. Samples in another space are
  /// what `speakerProfilesIn` builds that space's profile from, and need
  /// nothing done to them.
  ///
  /// Without a sample in its space the profile is emptied. Lines in other
  /// recordings may still carry the name, so the row stays for them, but an
  /// empty voiceprint matches nobody (`isUsableEmbedding`).
  Future<void> _relearn(int speakerId) async {
    await (_db.delete(
      _db.speakers,
    )..where((s) => s.id.equals(speakerId) & isHeardNowhere(_db, s))).go();
    final speaker = await (_db.select(
      _db.speakers,
    )..where((s) => s.id.equals(speakerId))).getSingleOrNull();
    if (speaker == null) return;

    final samples =
        await (_db.select(_db.speakerSamples)
              ..where((s) => s.speakerId.equals(speakerId))
              ..orderBy([(s) => OrderingTerm.asc(s.id)]))
            .get();
    final own = [
      for (final sample in samples)
        if (sample.embeddingModelId == speaker.embeddingModelId)
          decodeEmbedding(sample.embedding),
    ];
    final profile = meanEmbedding(own);
    // Not `lastSeenAt`: nobody was heard just now.
    await (_db.update(
      _db.speakers,
    )..where((s) => s.id.equals(speakerId))).write(
      SpeakersCompanion(
        embedding: Value(encodeEmbedding(profile)),
        embeddingDim: Value(profile.length),
        updateCount: Value(own.length),
      ),
    );
  }

  // ── The index ─────────────────────────────────────────────────────────────

  Future<Set<int>> _entriesMentionedIn(int recordingId) async {
    final links = _db.wikiLinks;
    final query = _db.selectOnly(links, distinct: true)
      ..addColumns([links.entryId])
      ..where(links.recordingId.equals(recordingId));
    return {for (final row in await query.get()) ?row.read(links.entryId)};
  }

  /// Withdraws the questions the recording raised, quote and all.
  ///
  /// One that was answered with *Different* keeps the answer and loses the
  /// quote. The answer is the person's own, and without it the next recording
  /// to use both names would ask again.
  Future<void> _forgetQuestionsFrom(int recordingId) async {
    await (_db.delete(_db.wikiSuggestions)..where(
          (s) =>
              s.evidenceRecordingId.equals(recordingId) &
              s.status.equalsValue(WikiSuggestionStatus.rejected).not(),
        ))
        .go();
    await (_db.update(_db.wikiSuggestions)
          ..where((s) => s.evidenceRecordingId.equals(recordingId)))
        .write(const WikiSuggestionsCompanion(excerpt: Value(null)));
  }

  /// Deletes those of [entryIds] nothing mentions any more, and clears what a
  /// model wrote about the rest, so that opening one writes it again from what
  /// is left.
  ///
  /// Every one of the rest, because nothing says which mentions a text was
  /// written from: the watermark is the newest recording there was, and a link
  /// is dated by the last reading, which can be later than the text.
  ///
  /// What a person wrote is neither deleted nor cleared.
  Future<void> _forgetEntries(Set<int> entryIds) async {
    final links = _db.wikiLinks;
    await (_db.delete(_db.wikiEntries)..where(
          (w) =>
              w.id.isIn(entryIds) &
              // Text that replaced a person's own, when they asked for that,
              // is the model's although `autoGenerated` stays false.
              (w.autoGenerated.equals(true) | w.generatedBy.isNotNull()) &
              notExistsQuery(
                _db.selectOnly(links)
                  ..addColumns([links.id])
                  ..where(links.entryId.equalsExp(w.id)),
              ),
        ))
        .go();
    await (_db.update(
      _db.wikiEntries,
    )..where((w) => w.id.isIn(entryIds) & w.generatedBy.isNotNull())).write(
      WikiEntriesCompanion(
        summary: const Value(null),
        body: const Value(''),
        generatedBy: const Value(null),
        sourceWatermark: const Value(null),
        // There are no words of theirs left to guard.
        autoGenerated: const Value(true),
        updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
      ),
    );
  }

  // ── Kept answers ──────────────────────────────────────────────────────────

  /// Deletes every thread with an answer that cites the recording or was
  /// written from any of it. Whole: a follow-up without the turn it follows
  /// says nothing, and was written from it.
  Future<void> _deleteThreadsThatRead(int recordingId) async {
    final recording = await (_db.select(
      _db.recordings,
    )..where((r) => r.id.equals(recordingId))).getSingleOrNull();
    if (recording == null) return;

    // Narrowed first: a turn carries everything its steps returned, and most
    // turns name neither this day nor a note.
    final day = dayDirectory(
      DateTime.fromMillisecondsSinceEpoch(recording.startedAt),
    );
    final turns =
        await (_db.select(_db.askTurns)..where((t) {
              Expression<bool> names(String path) =>
                  t.answer.contains(path) | t.trailJson.contains(path);
              return names('$recordingsDir/$day/') | names('$notesDir/');
            }))
            .get();
    if (turns.isEmpty) return;

    final sources = await ThreadSources.read(_db);
    final read = {
      for (final turn in turns)
        if (sources.readBy(SavedAskTurn.fromRow(turn)).contains(recordingId))
          turn.threadId,
    };
    await (_db.delete(_db.askThreads)..where((t) => t.id.isIn(read))).go();
  }
}
