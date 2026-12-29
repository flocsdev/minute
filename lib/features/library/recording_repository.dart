import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/db/embeddings.dart';
import 'package:minute/core/logging.dart';
import 'package:minute/features/speakers/redetected_voices.dart';
import 'package:minute/features/speakers/speaker_resolver.dart';
import 'package:path/path.dart' as p;

import 'gist.dart';
import 'line_correction.dart';
import 'recording.dart';
import 'recording_eraser.dart';
import 'unheard_voices.dart';

/// Reads and writes the archive.
///
/// Everything the app owns lives behind this — there is no server. Reactive
/// reads come off drift's `watch()` so the UI has a single source of truth.
abstract interface class RecordingRepository {
  /// Newest first, excluding soft-deleted rows. Never loads segment text.
  Stream<List<RecordingSummary>> watchAll();

  /// How many recordings there are, those deleted and not yet purged included:
  /// whether this phone has ever been used, not what the archive shows.
  Future<int> countIncludingDeleted();

  Stream<List<TranscriptSegment>> watchSegments(int recordingId);

  Future<List<TranscriptSegment>> segmentsOf(int recordingId);

  /// Just the bounds and speaker of every turn — no transcript text.
  ///
  /// Backs the utterance strip in the archive list. The full [segmentsOf] would
  /// pull every word of every visible recording to draw a 14px sparkline, and
  /// the strip needs none of them: it is a picture of *when* people spoke, not
  /// of what they said.
  Stream<List<UtteranceBounds>> watchBounds(int recordingId);

  /// The [title] of a recording made in the app is a timestamp, and the first
  /// summary may replace it. An import's is the name its owner gave the file.
  Future<Recording> startRecording({
    required String uuid,
    required String title,
    required DateTime startedAt,
    required String asrModelId,
    required int effectiveSampleRate,
    String? asrLanguage,
    RecordingKind kind = RecordingKind.meeting,
    String? importedFrom,
  });

  /// Records what the platform actually gave us once `onConfigChanged` fires.
  Future<void> updateEffectiveSampleRate(int recordingId, int sampleRate);

  Future<void> setState(int recordingId, RecordingLifecycle state);

  /// Appends transcribed spans. Batched: one statement per chunk, not one per
  /// segment.
  Future<void> appendSegments(int recordingId, List<NewSegment> segments);

  /// Drops every segment of a recording.
  ///
  /// For re-transcription, which replaces a transcript rather than adding to
  /// one. Only safe because the audio is the record in that case — calling this
  /// on a recording whose audio was not retained destroys the only copy, so the
  /// caller checks `audioRetained` first.
  Future<void> deleteSegments(int recordingId);

  /// Swaps the whole transcript for [replacement], in one transaction.
  ///
  /// For *Transcribe again*: the new transcript is decoded in full before
  /// this is called, so a run that stops halfway never touches the old one
  /// (`docs/eng/14-retranscribe-plan.md` §2). Also records what produced it,
  /// clears the model-cleanup mark (the new text has not been through the
  /// model) and owes the recording to the indexer, whose mention links went
  /// with the old segments. Search re-queues itself through the triggers.
  Future<void> replaceTranscript(
    int recordingId,
    ReplacementTranscript replacement,
  );

  /// Which recogniser, told which language, produced this recording's
  /// transcript. Null [asrLanguage] is "detected".
  Future<void> setTranscribedWith(
    int recordingId, {
    required String asrModelId,
    required String? asrLanguage,
  });

  /// Records the cleaned form of one segment.
  ///
  /// Never clears an existing value and never writes empty text: cleanup is an
  /// enhancement layered over the record, and `displayText` falls back to the
  /// raw transcript precisely so a bad cleanup pass cannot lose it.
  ///
  /// Never touches a line a person corrected ([correctSegment]). Every cleanup
  /// writes through here, so this is the one place that has to know.
  Future<void> setCleanedText(int recordingId, int idx, String cleaned);

  /// Puts a person's own words in place of one line's.
  ///
  /// What was recognised stays in the row, and no cleanup replaces [text]
  /// afterwards; only a new transcript does. Throws when [text] is blank, and
  /// when the line is gone, which is what *Transcribe again* does to a line
  /// that was open for correcting.
  Future<void> correctSegment({
    required int recordingId,
    required int segmentId,
    required String text,
  });

  /// Which model cleaned this recording. Written once, when cleanup finishes.
  Future<void> setLlmModelId(int recordingId, String modelId);

  /// Records that [recordingId] is owed a summary. Idempotent: a recording
  /// already owed one keeps its original place in the queue.
  Future<void> markSummaryPending(int recordingId);

  /// The summary was written, or was given up on.
  Future<void> clearSummaryPending(int recordingId);

  /// Counts one failed attempt and returns the new total.
  Future<int> recordSummaryFailure(int recordingId);

  /// Recordings owed a summary, longest-waiting first.
  ///
  /// Only finished ones: a recording still transcribing or cleaning is not
  /// ready to summarize, and its own pipeline will get there.
  Future<List<int>> pendingSummaries();

  /// Live recordings in [state]. For the launch-time sweep, which looks for
  /// `cleaning` rows left by a process that died before cleanup finished — at
  /// launch nothing can legitimately be cleaning.
  Future<List<int>> recordingsInState(RecordingLifecycle state);

  /// Decides what [recordingId]'s summary will be written as, before it is.
  Future<void> setSummaryShape(int recordingId, SummaryShape shape);

  /// Stores [summary] in place of whatever summary the recording had, in one
  /// transaction.
  ///
  /// A replacement, not three upserts: a part this summary does not have —
  /// to-dos, once a meeting is summarized as a talk — is deleted, or it would
  /// stand under the new summary as if it belonged to it. The title is taken
  /// once, in place of the timestamp, and never by a later summary.
  Future<void> replaceSummary(int recordingId, NewSummary summary);

  /// At most [limit] of the recordings that are still called by their timestamp
  /// and have a generated summary to be named from, newest first, without
  /// [except].
  ///
  /// Not those whose summary is owed: a new one brings a name of its own.
  Future<List<int>> unnamed({
    required int limit,
    Set<int> except = const {},
  });

  /// Gives [recordingId] the name Minute found for it, in its summary or in the
  /// calendar, in place of the timestamp. Does nothing to a recording that has
  /// a name, or is gone.
  Future<void> nameIfUnnamed(int recordingId, String title);

  /// Notes attached to a recording, in reading order.
  Stream<List<Note>> watchNotes(int recordingId);

  Future<List<Note>> notesOf(int recordingId);

  /// Inserts or replaces the note of [kind] for this recording.
  ///
  /// Upsert rather than append: writing a kind again replaces the previous one
  /// instead of stacking duplicates on the detail screen.
  ///
  /// [generatedOn] is where [generatedBy] ran, when not on this phone.
  Future<void> upsertNote({
    required int recordingId,
    required NoteKind kind,
    required String title,
    required String body,
    String? generatedBy,
    String? generatedOn,
  });

  /// Deletes this recording's note of [kind], if it has one.
  Future<void> deleteNote({required int recordingId, required NoteKind kind});

  /// Keeps what a person typed about this recording. Nothing but white space
  /// deletes the note: an empty one is not a note.
  Future<void> writeUserNote(int recordingId, String text);

  /// Writes a note that belongs to the archive rather than to one recording.
  ///
  /// Separate from [upsertNote] because that one keys on `(recordingId, kind)`,
  /// which for a null recording would collapse every archive note into a single
  /// row. Keyed on [slug] instead — the note's file name in the agent's virtual
  /// namespace — so writing the same name twice overwrites, which is what a file
  /// write means.
  Future<int> writeArchiveNote({
    required String slug,
    required String title,
    required String body,
    String? generatedBy,
  });

  /// The correction hints, in the order cleanup reads them.
  ///
  /// By hit count, so the prompt builder can take the top N and stay inside the
  /// context budget. Nothing counts hits yet, so today this is oldest first.
  Future<List<Correction>> corrections();

  /// The same corrections for a person to read: live, and newest first.
  Stream<List<Correction>> watchCorrections();

  Future<void> upsertCorrection({required String wrong, required String right});

  /// Forgets the correction for [wrong], returning what was removed, or null
  /// when there was none.
  Future<CorrectionSnapshot?> deleteCorrection(String wrong);

  /// Puts a deleted correction back where it stood in the list. One taught
  /// again in the meantime is the newer decision, and stays.
  Future<void> restoreCorrection(CorrectionSnapshot snapshot);

  // ── Speakers ──────────────────────────────────────────────────────────────

  /// Every known voice, with its profile.
  ///
  /// Read once per recording and held in memory: the resolver compares each
  /// utterance against all of them, and doing that as a query per utterance
  /// puts a database round trip inside the capture path.
  Future<List<SpeakerProfile>> speakerProfiles();

  /// Every known voice that has a profile in [embeddingModelId]'s space.
  ///
  /// A voice learned by that model contributes its running profile. A voice
  /// learned by another one contributes the mean of its samples in this space,
  /// if it has any ([SpeakerProfile.derived]) — which is how Maya is still
  /// Maya after the speaker model changes, once she has been heard by the new
  /// one or learned again from kept audio. A voice with neither is left out:
  /// comparing across spaces produces confident nonsense. So is one whose
  /// profile was emptied because every recording behind it was deleted.
  Future<List<SpeakerProfile>> speakerProfilesIn(String embeddingModelId);

  /// How many voices [embeddingModelId] knows, live.
  Stream<VoiceCoverage> watchVoiceCoverage(String embeddingModelId);

  Stream<List<Speaker>> watchSpeakers();

  /// The speakers appearing in one recording, in the order first heard.
  Future<List<Speaker>> speakersIn(int recordingId);

  Stream<List<Speaker>> watchSpeakersIn(int recordingId);

  /// Creates a voice the archive has not heard before.
  ///
  /// Without a [name] it takes the next free `Recognized Voice N`
  /// ([Speaker.nextGeneratedName]).
  Future<int> enrollSpeaker({
    String? name,
    required Float32List embedding,
    required String embeddingModelId,
  });

  /// Creates a voice from the pieces of speech that agree on it, and puts it
  /// on their lines.
  ///
  /// The speaker, its samples and its lines in one transaction: a voice with
  /// half its lines, or none, is a person nobody can account for.
  ///
  /// The lines of [followers] get the name and leave no sample: somebody else
  /// is heard in them too, and the profile is rebuilt from the samples when a
  /// recording is deleted (`RecordingEraser`).
  Future<Speaker> enrollConfirmedVoice({
    required Float32List embedding,
    required String embeddingModelId,
    required List<HeardPiece> pieces,
    required List<HeardPiece> followers,
  });

  /// Folds another sample into an existing profile.
  ///
  /// With [embeddingModelId], the profile moves to that model's space: a
  /// voice matched through a [SpeakerProfile.derived] profile becomes one the
  /// active model knows directly. Nothing is lost by the move — the old space
  /// is rebuilt from its samples whenever it is asked for.
  Future<void> updateSpeakerEmbedding({
    required int speakerId,
    required Float32List merged,
    required int updateCount,
    String? embeddingModelId,
  });

  Future<void> attributeSegment({
    required int recordingId,
    required int idx,
    required int speakerId,
  });

  /// Every embedding this recording produced, keyed by the segment it came
  /// from.
  ///
  /// The read side of the audit trail `speaker_samples` exists to be. It is
  /// what makes re-clustering an archive possible without re-listening to the
  /// audio — which matters most on recordings whose audio was discarded.
  Future<Map<int, Float32List>> samplesOf(int recordingId);

  /// Keeps the evidence. See the `speaker_samples` table comment.
  ///
  /// [embeddingModelId] is required rather than derived from the speaker: a
  /// sample records which space *this vector* lives in, and reaching through a
  /// parent that may later be merged away answers a different question.
  Future<void> recordSpeakerSample({
    required int speakerId,
    required int recordingId,
    required Duration start,
    required Duration end,
    required Float32List embedding,
    required String embeddingModelId,
  });

  /// Makes [voices] everybody who is heard in [recordingId], and returns who
  /// they are.
  ///
  /// For Re-detect speakers, whose result supersedes everything that was
  /// thought while recording: a line none of [voices] has is left without a
  /// speaker, and their turns replace the recording's samples in
  /// [embeddingModelId]'s space. Samples another model learned from it stay.
  ///
  /// With [removeUnheard], every voice of the archive that nobody named and
  /// that now has no line and no sample anywhere is deleted: it was never
  /// anything but a guess, and there is nothing left it could be right about.
  /// Not while somebody else holds voices they have read and will write to by
  /// id; the next call takes what this one left.
  ///
  /// One transaction, so that a failure leaves the old names on every line.
  Future<Set<int>> replaceVoices({
    required int recordingId,
    required String embeddingModelId,
    required List<RedetectedVoice> voices,
    required bool removeUnheard,
  });

  /// Adds samples learned from kept audio, all in one transaction.
  Future<void> addSamples({
    required int recordingId,
    required List<NewSpeakerSample> samples,
  });

  /// Recordings that kept their audio and in which any of [speakerIds] were
  /// heard, newest first.
  Future<List<Recording>> recordingsWithAudioHearing(Set<int> speakerIds);

  Future<void> renameSpeaker(int speakerId, String name);

  /// Folds [fromId] into [intoId] and deletes it.
  ///
  /// Re-points every segment and sample, and merges the embeddings weighted by
  /// their update counts. This is the correction the shipped match threshold
  /// makes necessary — it is a guess, and it errs toward calling one person
  /// two.
  Future<void> mergeSpeakers({required int fromId, required int intoId});

  /// Closes out a capture. Does not touch segments — transcription may still
  /// be running behind it.
  Future<void> finishRecording({
    required int recordingId,
    required DateTime endedAt,
    required Duration duration,
    String? audioPath,
    int? audioBytes,
    bool audioRetained = false,
  });

  /// A recording that failed keeps everything it already had. Nothing about a
  /// failure discards a recording (`docs/eng/02-architecture.md` §5).
  Future<void> markFailed(int recordingId, String message);

  /// Takes the recording out of the archive. Everything it holds stays until
  /// [purgeDeleted], so [restore] brings all of it back.
  Future<void> softDelete(int recordingId);

  /// Undoes [softDelete].
  Future<void> restore(int recordingId);

  /// Removes one deleted recording for good: its audio, then its row and
  /// everything drawn from it ([RecordingEraser]).
  ///
  /// False when the audio would not go. Then nothing else has gone either, and
  /// the recording stays deleted for the next launch to try again. The same
  /// holds when this throws, except that the audio may be gone by then. Throws
  /// for a recording that has not been deleted: there is no way back from here.
  ///
  /// [audioHome] is where audio lives by uuid: a recording the app died in the
  /// middle of has files there and no path on its row, and once the row is gone
  /// nothing else would know them.
  Future<bool> purge(int recordingId, {required Directory audioHome});

  /// Purges every recording deleted before [deletedBefore].
  ///
  /// The cutoff is what keeps an *Undo* that is still on screen working. One
  /// that cannot be purged does not keep the others from it.
  Future<void> purgeDeleted({
    required DateTime deletedBefore,
    required Directory audioHome,
  });

  /// The user's own name for the recording. Final: no summary replaces it.
  Future<void> rename(int recordingId, String title);

  /// Deletes the audio while keeping the record.
  ///
  /// A replay still reading the audio is left to finish: the row forgets it
  /// now, and `AudioHome` deletes the files at the next launch.
  ///
  /// Timecodes stay — they are positions in the transcript, not offsets into a
  /// file — but they stop being tappable, and the header says *audio removed*.
  Future<void> discardAudio(int recordingId);

  Future<Recording?> byId(int recordingId);

  /// By the stable id, including soft-deleted rows. Import recovery asks this
  /// to tell a job that already became a recording from one that has not.
  Future<Recording?> byUuid(String uuid);

  /// By the stable id, only when it has not been deleted. A file imported
  /// again after its recording was deleted is a deliberate re-import, not a
  /// duplicate.
  Future<Recording?> liveByUuid(String uuid);

  /// The highest segment index already stored, or -1 when there are none.
  Future<int> lastSegmentIndex(int recordingId);
}

/// One summary, in the parts the notes table keeps apart.
class NewSummary {
  const NewSummary({
    required this.shape,
    required this.prose,
    required this.generatedBy,
    this.generatedOn,
    this.title,
    this.list,
    this.toDos = const [],
  });

  /// What it was written as.
  final SummaryShape shape;

  final String prose;

  /// The model that wrote it.
  final String generatedBy;

  /// Where that model ran, or null for this phone. See `Notes.generatedOn`.
  final String? generatedOn;

  /// A name for the recording, or null when the model gave none worth using.
  final String? title;

  /// The shape's list, under what the shape calls it — `Decided`. Null when
  /// the shape has none or the model found nothing for it.
  final ({String title, List<String> items})? list;

  final List<String> toDos;
}

/// A transcript decoded in full, waiting to replace the current one.
class ReplacementTranscript {
  const ReplacementTranscript({
    required this.segments,
    required this.asrModelId,
    this.asrLanguage,
    this.speakers = const {},
    this.samples,
    this.samplesModelId,
  });

  final List<NewSegment> segments;
  final String asrModelId;
  final String? asrLanguage;

  /// Segment index → speaker, carried over from the old transcript.
  final Map<int, int> speakers;

  /// The recording's new speaker samples, replacing its old ones in
  /// [samplesModelId]'s space. Null leaves the old samples alone — the run
  /// produced no embeddings to replace them.
  final List<NewSpeakerSample>? samples;

  /// The speaker model [samples] came from. Samples from other models are
  /// never touched.
  final String? samplesModelId;
}

/// One embedding, and who it was attributed to.
class NewSpeakerSample {
  const NewSpeakerSample({
    required this.speakerId,
    required this.start,
    required this.end,
    required this.embedding,
    required this.embeddingModelId,
  });

  final int speakerId;
  final Duration start;
  final Duration end;
  final Float32List embedding;
  final String embeddingModelId;
}

/// One transcript line and the voice in it.
class HeardPiece {
  const HeardPiece({
    required this.recordingId,
    required this.segmentIdx,
    required this.start,
    required this.end,
    required this.embedding,
  });

  final int recordingId;
  final int segmentIdx;
  final Duration start;
  final Duration end;

  /// As the model gave it, before any averaging.
  final Float32List embedding;

  Duration get length => end - start;
}

/// A speaker as the resolver needs one: identity plus vector.
class SpeakerProfile {
  const SpeakerProfile({
    required this.speaker,
    required this.embedding,
    this.derived = false,
    this.sampleCount,
  });

  final Speaker speaker;
  final Float32List embedding;

  /// True when [embedding] is the mean of samples in a space the speaker has no
  /// stored profile in. Matching it moves the profile there
  /// (`updateSpeakerEmbedding(embeddingModelId:)`).
  final bool derived;

  /// How many samples a [derived] profile was averaged from — its weight in
  /// the running average, the role `updateCount` plays for a stored one.
  final int? sampleCount;

  /// The weight [embedding] carries when another sample is folded in.
  int get weight => derived ? (sampleCount ?? 1) : speaker.updateCount;
}

/// How much of the archive's cast one speaker model knows.
class VoiceCoverage {
  const VoiceCoverage({
    this.total = 0,
    this.named = 0,
    this.unknown = 0,
    this.unknownNamed = 0,
  });

  final int total;

  /// Voices a person gave a name to.
  final int named;

  /// Voices this model has no profile for — neither its own nor one built
  /// from samples. A recording made now cannot recognise them.
  final int unknown;
  final int unknownNamed;

  @override
  bool operator ==(Object other) =>
      other is VoiceCoverage &&
      other.total == total &&
      other.named == named &&
      other.unknown == unknown &&
      other.unknownNamed == unknownNamed;

  @override
  int get hashCode => Object.hash(total, named, unknown, unknownNamed);
}

/// The drift-backed implementation.
class DriftRecordingRepository implements RecordingRepository {
  DriftRecordingRepository(this._db);

  final AppDatabase _db;

  @override
  Stream<List<RecordingSummary>> watchAll() {
    final count = _db.transcriptSegments.id.count();
    final speakers = _db.transcriptSegments.speakerId.count(distinct: true);
    // Read inside the one statement, off the `notes_recording_kind` index. A
    // second join would multiply the segments being counted.
    final notes = _db.notes;
    final opening = subqueryExpression<String>(
      _db.selectOnly(notes)
        ..addColumns([notes.body.substr(1, summaryOpeningLength)])
        ..where(
          notes.recordingId.equalsExp(_db.recordings.id) &
              notes.kind.equalsValue(NoteKind.summary),
        )
        ..limit(1),
    );
    final query =
        _db.select(_db.recordings).join([
          leftOuterJoin(
            _db.transcriptSegments,
            _db.transcriptSegments.recordingId.equalsExp(_db.recordings.id),
          ),
        ])
        ..where(_db.recordings.deletedAt.isNull())
        ..addColumns([count, speakers, opening])
        ..groupBy([_db.recordings.id])
        ..orderBy([OrderingTerm.desc(_db.recordings.startedAt)]);

    return query.watch().map(
      (rows) => rows
          .map(
            (row) => RecordingSummary(
              recording: Recording.fromRow(row.readTable(_db.recordings)),
              segmentCount: row.read(count) ?? 0,
              speakerCount: row.read(speakers) ?? 0,
              gist: gistOf(row.read(opening)),
            ),
          )
          .toList(),
    );
  }

  @override
  Future<int> countIncludingDeleted() =>
      _db.recordings.count().getSingle();

  @override
  Stream<List<TranscriptSegment>> watchSegments(int recordingId) =>
      _segmentQuery(recordingId).watch().map(_toSegments);

  @override
  Future<List<TranscriptSegment>> segmentsOf(int recordingId) =>
      _segmentQuery(recordingId).get().then(_toSegments);

  @override
  Stream<List<UtteranceBounds>> watchBounds(int recordingId) {
    final t = _db.transcriptSegments;
    final query =
        _db.selectOnly(t)
          ..addColumns([t.startMs, t.endMs, t.speakerId])
          ..where(t.recordingId.equals(recordingId) & t.isGap.equals(false))
          ..orderBy([OrderingTerm.asc(t.startMs)]);

    return query.watch().map(
      (rows) => rows
          .map(
            (row) => UtteranceBounds(
              start: Duration(milliseconds: row.read(t.startMs) ?? 0),
              end: Duration(milliseconds: row.read(t.endMs) ?? 0),
              speakerId: row.read(t.speakerId),
            ),
          )
          .toList(),
    );
  }

  SimpleSelectStatement<TranscriptSegments, TranscriptSegmentRow>
  _segmentQuery(int recordingId) =>
      _db.select(_db.transcriptSegments)
        ..where((t) => t.recordingId.equals(recordingId))
        ..orderBy([(t) => OrderingTerm.asc(t.idx)]);

  static List<TranscriptSegment> _toSegments(List<TranscriptSegmentRow> rows) =>
      rows.map(TranscriptSegment.fromRow).toList();

  @override
  Future<Recording> startRecording({
    required String uuid,
    required String title,
    required DateTime startedAt,
    required String asrModelId,
    required int effectiveSampleRate,
    String? asrLanguage,
    RecordingKind kind = RecordingKind.meeting,
    String? importedFrom,
  }) async {
    final row = await _db
        .into(_db.recordings)
        .insertReturning(
          RecordingsCompanion.insert(
            uuid: uuid,
            title: title,
            startedAt: startedAt.millisecondsSinceEpoch,
            kind: kind,
            asrModelId: asrModelId,
            asrLanguage: Value(asrLanguage),
            effectiveSampleRate: effectiveSampleRate,
            state: RecordingLifecycle.recording,
            importedFrom: Value(importedFrom),
            titleIsAuto: Value(importedFrom == null),
          ),
        );
    return Recording.fromRow(row);
  }

  @override
  Future<void> updateEffectiveSampleRate(int recordingId, int sampleRate) =>
      (_db.update(_db.recordings)..where((r) => r.id.equals(recordingId))).write(
        RecordingsCompanion(effectiveSampleRate: Value(sampleRate)),
      );

  @override
  Future<void> setState(int recordingId, RecordingLifecycle state) =>
      (_db.update(_db.recordings)..where((r) => r.id.equals(recordingId)))
          .write(RecordingsCompanion(state: Value(state)));

  @override
  Future<void> appendSegments(
    int recordingId,
    List<NewSegment> segments,
  ) async {
    if (segments.isEmpty) return;
    await _db.batch(
      (b) => b.insertAll(
        _db.transcriptSegments,
        segments.map(
          (s) => TranscriptSegmentsCompanion.insert(
            recordingId: recordingId,
            idx: s.idx,
            startMs: s.start.inMilliseconds,
            endMs: s.end.inMilliseconds,
            rawText: s.text,
            confidence: Value(s.confidence),
            isGap: Value(s.isGap),
            source: s.source,
          ),
        ),
      ),
    );
  }

  @override
  Future<void> deleteSegments(int recordingId) async {
    await (_db.delete(
      _db.transcriptSegments,
    )..where((t) => t.recordingId.equals(recordingId))).go();
  }

  @override
  Future<void> replaceTranscript(
    int recordingId,
    ReplacementTranscript replacement,
  ) => _db.transaction(() async {
    await deleteSegments(recordingId);
    // One batch, speakers included: an hour is a thousand rows, and a
    // follow-up UPDATE per row would be a thousand more statements inside
    // the transaction for nothing.
    await _db.batch(
      (b) => b.insertAll(
        _db.transcriptSegments,
        replacement.segments.map(
          (s) => TranscriptSegmentsCompanion.insert(
            recordingId: recordingId,
            idx: s.idx,
            startMs: s.start.inMilliseconds,
            endMs: s.end.inMilliseconds,
            rawText: s.text,
            confidence: Value(s.confidence),
            isGap: Value(s.isGap),
            source: s.source,
            speakerId: Value(replacement.speakers[s.idx]),
          ),
        ),
      ),
    );

    final samples = replacement.samples;
    final space = replacement.samplesModelId;
    if (samples != null && space != null) {
      // Only the space the new samples are in. Samples another speaker model
      // learned from this recording — *Learn voices again* — describe the
      // same voices at the same times and are still true.
      await (_db.delete(_db.speakerSamples)..where(
            (s) =>
                s.recordingId.equals(recordingId) &
                s.embeddingModelId.equals(space),
          ))
          .go();
      for (final sample in samples) {
        await recordSpeakerSample(
          speakerId: sample.speakerId,
          recordingId: recordingId,
          start: sample.start,
          end: sample.end,
          embedding: sample.embedding,
          embeddingModelId: sample.embeddingModelId,
        );
      }
    }

    await (_db.update(
      _db.recordings,
    )..where((r) => r.id.equals(recordingId))).write(
      RecordingsCompanion(
        asrModelId: Value(replacement.asrModelId),
        asrLanguage: Value(replacement.asrLanguage),
        llmModelId: const Value(null),
        indexedAt: const Value(null),
      ),
    );
  });

  @override
  Future<void> setTranscribedWith(
    int recordingId, {
    required String asrModelId,
    required String? asrLanguage,
  }) =>
      (_db.update(_db.recordings)..where((r) => r.id.equals(recordingId))).write(
        RecordingsCompanion(
          asrModelId: Value(asrModelId),
          asrLanguage: Value(asrLanguage),
        ),
      );

  @override
  Future<void> setCleanedText(int recordingId, int idx, String cleaned) async {
    final trimmed = cleaned.trim();
    // An empty cleanup result is a failed cleanup, and a failed cleanup must
    // leave the raw transcript standing (06-ported-logic.md §9).
    if (trimmed.isEmpty) return;
    await (_db.update(_db.transcriptSegments)..where(
          (s) =>
              s.recordingId.equals(recordingId) &
              s.idx.equals(idx) &
              s.source.equalsValue(SegmentSource.manual).not(),
        ))
        .write(TranscriptSegmentsCompanion(cleanedText: Value(trimmed)));
  }

  @override
  Future<void> correctSegment({
    required int recordingId,
    required int segmentId,
    required String text,
  }) async {
    final line = asOneLine(text);
    if (line.isEmpty) {
      throw ArgumentError.value(text, 'text', 'a corrected line has words');
    }
    final changed =
        await (_db.update(_db.transcriptSegments)..where(
              (s) =>
                  s.recordingId.equals(recordingId) & s.id.equals(segmentId),
            ))
            .write(
              TranscriptSegmentsCompanion(
                cleanedText: Value(line),
                source: const Value(SegmentSource.manual),
              ),
            );
    if (changed == 0) {
      throw StateError('segment $segmentId is not in recording $recordingId');
    }
  }

  @override
  Future<void> setLlmModelId(int recordingId, String modelId) =>
      (_db.update(_db.recordings)..where((r) => r.id.equals(recordingId))).write(
        RecordingsCompanion(llmModelId: Value(modelId)),
      );

  @override
  Future<void> markSummaryPending(int recordingId) =>
      (_db.update(_db.recordings)..where(
            (r) => r.id.equals(recordingId) & r.summaryPendingSince.isNull(),
          ))
          .write(
            RecordingsCompanion(
              summaryPendingSince: Value(
                DateTime.now().millisecondsSinceEpoch,
              ),
              summaryAttempts: const Value(0),
            ),
          );

  @override
  Future<void> clearSummaryPending(int recordingId) =>
      (_db.update(_db.recordings)..where((r) => r.id.equals(recordingId)))
          .write(
            const RecordingsCompanion(
              summaryPendingSince: Value(null),
              summaryAttempts: Value(0),
            ),
          );

  @override
  Future<int> recordSummaryFailure(int recordingId) async {
    await _db.customUpdate(
      'UPDATE recordings SET summary_attempts = summary_attempts + 1 '
      'WHERE id = ?',
      variables: [Variable.withInt(recordingId)],
      updates: {_db.recordings},
    );
    final row = await (_db.select(_db.recordings)
          ..where((r) => r.id.equals(recordingId)))
        .getSingleOrNull();
    return row?.summaryAttempts ?? 0;
  }

  @override
  Future<List<int>> pendingSummaries() async {
    final rows =
        await (_db.select(_db.recordings)
              ..where(
                (r) =>
                    r.summaryPendingSince.isNotNull() &
                    r.deletedAt.isNull() &
                    r.state.equalsValue(RecordingLifecycle.ready),
              )
              ..orderBy([(r) => OrderingTerm.asc(r.summaryPendingSince)]))
            .get();
    return [for (final row in rows) row.id];
  }

  @override
  Future<List<int>> recordingsInState(RecordingLifecycle state) async {
    final rows =
        await (_db.select(_db.recordings)
              ..where((r) => r.state.equalsValue(state) & r.deletedAt.isNull()))
            .get();
    return [for (final row in rows) row.id];
  }

  @override
  Stream<List<Note>> watchNotes(int recordingId) =>
      _noteQuery(recordingId).watch().map(_toNotes);

  @override
  Future<List<Note>> notesOf(int recordingId) =>
      _noteQuery(recordingId).get().then(_toNotes);

  SimpleSelectStatement<Notes, NoteRow> _noteQuery(int recordingId) =>
      _db.select(_db.notes)
        ..where((n) => n.recordingId.equals(recordingId));

  static List<Note> _toNotes(List<NoteRow> rows) =>
      rows.map(Note.fromRow).toList()..sort(Note.inReadingOrder);

  @override
  Future<void> setSummaryShape(int recordingId, SummaryShape shape) =>
      (_db.update(_db.recordings)..where((r) => r.id.equals(recordingId))).write(
        RecordingsCompanion(summaryShape: Value(shape)),
      );

  @override
  Future<void> replaceSummary(int recordingId, NewSummary summary) =>
      _db.transaction(() async {
        final parts = {
          NoteKind.summary: (title: 'Summary', lines: [summary.prose]),
          NoteKind.keyPoints: (
            title: summary.list?.title ?? '',
            lines: summary.list?.items ?? const <String>[],
          ),
          NoteKind.actionItems: (title: 'To do', lines: summary.toDos),
        };
        for (final MapEntry(key: kind, value: part) in parts.entries) {
          if (part.lines.isEmpty) {
            await deleteNote(recordingId: recordingId, kind: kind);
            continue;
          }
          await upsertNote(
            recordingId: recordingId,
            kind: kind,
            title: part.title,
            body: part.lines.join('\n'),
            generatedBy: summary.generatedBy,
            generatedOn: summary.generatedOn,
          );
        }

        await setSummaryShape(recordingId, summary.shape);
        if (summary.title case final title?) {
          await nameIfUnnamed(recordingId, title);
        }
      });

  @override
  Future<List<int>> unnamed({
    required int limit,
    Set<int> except = const {},
  }) async {
    final notes = _db.notes;
    final summarized = _db.selectOnly(notes)
      ..addColumns([notes.recordingId])
      ..where(
        notes.recordingId.isNotNull() &
            notes.kind.equalsValue(NoteKind.summary) &
            notes.generatedBy.isNotNull(),
      );
    final rows =
        await (_db.select(_db.recordings)
              ..where(
                (r) =>
                    r.titleIsAuto.equals(true) &
                    r.deletedAt.isNull() &
                    r.summaryPendingSince.isNull() &
                    r.state.equalsValue(RecordingLifecycle.ready) &
                    r.id.isInQuery(summarized) &
                    r.id.isNotIn(except),
              )
              ..orderBy([(r) => OrderingTerm.desc(r.startedAt)])
              ..limit(limit))
            .get();
    return [for (final row in rows) row.id];
  }

  @override
  Future<void> nameIfUnnamed(int recordingId, String title) =>
      // Asked of the row as it is now, not as it was when the work on a name
      // started: a rename while a model was writing wins.
      (_db.update(_db.recordings)..where(
            (r) => r.id.equals(recordingId) & r.titleIsAuto.equals(true),
          ))
          .write(
            RecordingsCompanion(
              title: Value(title),
              titleIsAuto: const Value(false),
            ),
          );

  @override
  Future<void> upsertNote({
    required int recordingId,
    required NoteKind kind,
    required String title,
    required String body,
    String? generatedBy,
    String? generatedOn,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing =
        await (_db.select(_db.notes)..where(
              (n) => n.recordingId.equals(recordingId) & n.kind.equalsValue(kind),
            ))
            .getSingleOrNull();

    if (existing == null) {
      await _db
          .into(_db.notes)
          .insert(
            NotesCompanion.insert(
              uuid: '$recordingId-${kind.name}-$now',
              recordingId: Value(recordingId),
              title: title,
              body: body,
              kind: kind,
              generatedBy: Value(generatedBy),
              generatedOn: Value(generatedOn),
              generatedAt: Value(generatedBy == null ? null : now),
              createdAt: now,
              updatedAt: now,
            ),
          );
      return;
    }

    await (_db.update(_db.notes)..where((n) => n.id.equals(existing.id))).write(
      NotesCompanion(
        title: Value(title),
        body: Value(body),
        generatedBy: Value(generatedBy),
        generatedOn: Value(generatedOn),
        generatedAt: Value(generatedBy == null ? null : now),
        updatedAt: Value(now),
      ),
    );
  }

  @override
  Future<void> deleteNote({
    required int recordingId,
    required NoteKind kind,
  }) =>
      (_db.delete(_db.notes)..where(
            (n) => n.recordingId.equals(recordingId) & n.kind.equalsValue(kind),
          ))
          .go();

  @override
  Future<void> writeUserNote(int recordingId, String text) {
    final body = text.trim();
    if (body.isEmpty) {
      return deleteNote(recordingId: recordingId, kind: NoteKind.userNote);
    }
    return upsertNote(
      recordingId: recordingId,
      kind: NoteKind.userNote,
      // Its heading in an export, where the reader may be someone else.
      title: 'My note',
      body: body,
    );
  }

  @override
  Future<int> writeArchiveNote({
    required String slug,
    required String title,
    required String body,
    String? generatedBy,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    // The uuid is the identity, so an overwrite is an update rather than a
    // second row appearing under the same file name.
    final uuid = 'archive-$slug';

    final existing = await (_db.select(_db.notes)
          ..where((n) => n.uuid.equals(uuid)))
        .getSingleOrNull();

    if (existing != null) {
      await (_db.update(_db.notes)..where((n) => n.id.equals(existing.id)))
          .write(
            NotesCompanion(
              title: Value(title),
              body: Value(body),
              generatedBy: Value(generatedBy),
              generatedAt: Value(generatedBy == null ? null : now),
              updatedAt: Value(now),
            ),
          );
      return existing.id;
    }

    final row = await _db.into(_db.notes).insertReturning(
          NotesCompanion.insert(
            uuid: uuid,
            title: title,
            body: body,
            kind: NoteKind.userNote,
            generatedBy: Value(generatedBy),
            generatedAt: Value(generatedBy == null ? null : now),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return row.id;
  }

  @override
  Future<List<Correction>> corrections() async =>
      _toCorrections(
        await (_db.select(_db.corrections)..orderBy([
              (c) => OrderingTerm.desc(c.hitCount),
              (c) => OrderingTerm.asc(c.id),
            ]))
            .get(),
      );

  @override
  Stream<List<Correction>> watchCorrections() =>
      (_db.select(_db.corrections)
            ..orderBy([(c) => OrderingTerm.desc(c.id)]))
          .watch()
          .map(_toCorrections);

  static List<Correction> _toCorrections(List<CorrectionRow> rows) =>
      rows.map(Correction.fromRow).toList();

  @override
  Future<void> upsertCorrection({
    required String wrong,
    required String right,
  }) async {
    // `wrong` is the unique key, so it is normalized on the way in — otherwise
    // "Dev Rim" and "dev rim" become two hints that say the same thing and both
    // occupy the prefix.
    final key = wrong.trim().toLowerCase();
    await _db
        .into(_db.corrections)
        .insert(
          CorrectionsCompanion.insert(
            wrong: key,
            right: right.trim(),
            createdAt: DateTime.now().millisecondsSinceEpoch,
          ),
          // Targeted at the unique index on `wrong`, not the primary key —
          // `insertOnConflictUpdate` would resolve against `id` and let the
          // duplicate hint through.
          onConflict: DoUpdate(
            (old) => CorrectionsCompanion(right: Value(right.trim())),
            target: [_db.corrections.wrong],
          ),
        );
  }

  @override
  Future<CorrectionSnapshot?> deleteCorrection(String wrong) =>
      _db.transaction(() async {
        final row = await (_db.select(
          _db.corrections,
        )..where((c) => c.wrong.equals(wrong))).getSingleOrNull();
        if (row == null) return null;
        await (_db.delete(
          _db.corrections,
        )..where((c) => c.id.equals(row.id))).go();
        return CorrectionSnapshot(row);
      });

  @override
  Future<void> restoreCorrection(CorrectionSnapshot snapshot) => _db
      .into(_db.corrections)
      .insert(snapshot.row, mode: InsertMode.insertOrIgnore);

  @override
  Future<void> finishRecording({
    required int recordingId,
    required DateTime endedAt,
    required Duration duration,
    String? audioPath,
    int? audioBytes,
    bool audioRetained = false,
  }) =>
      (_db.update(_db.recordings)..where((r) => r.id.equals(recordingId))).write(
        RecordingsCompanion(
          endedAt: Value(endedAt.millisecondsSinceEpoch),
          durationMs: Value(duration.inMilliseconds),
          audioPath: Value(audioPath),
          audioBytes: Value(audioBytes),
          audioRetained: Value(audioRetained),
        ),
      );

  @override
  Future<void> markFailed(int recordingId, String message) =>
      (_db.update(_db.recordings)..where((r) => r.id.equals(recordingId))).write(
        RecordingsCompanion(
          state: const Value(RecordingLifecycle.failed),
          errorMessage: Value(message),
        ),
      );

  @override
  Future<void> softDelete(int recordingId) =>
      (_db.update(_db.recordings)..where((r) => r.id.equals(recordingId))).write(
        RecordingsCompanion(
          deletedAt: Value(DateTime.now().millisecondsSinceEpoch),
        ),
      );

  @override
  Future<void> restore(int recordingId) =>
      (_db.update(_db.recordings)..where((r) => r.id.equals(recordingId)))
          .write(const RecordingsCompanion(deletedAt: Value(null)));

  @override
  Future<bool> purge(int recordingId, {required Directory audioHome}) async {
    final row = await (_db.select(
      _db.recordings,
    )..where((r) => r.id.equals(recordingId))).getSingleOrNull();
    if (row == null) return true;
    if (row.deletedAt == null) {
      throw StateError('recording $recordingId has not been deleted');
    }
    // The files first, and the row only once they are gone: the row is all
    // that names them, so it is kept for the next launch to try again.
    final gone = [
      for (final path in {p.join(audioHome.path, row.uuid), ?row.audioPath})
        await _deleteAudio(path),
    ];
    if (gone.contains(false)) return false;
    await RecordingEraser(_db).erase(recordingId);
    return true;
  }

  @override
  Future<void> purgeDeleted({
    required DateTime deletedBefore,
    required Directory audioHome,
  }) async {
    final rows =
        await (_db.select(_db.recordings)..where(
              (r) => r.deletedAt.isSmallerThanValue(
                deletedBefore.millisecondsSinceEpoch,
              ),
            ))
            .get();
    var purged = 0;
    for (final row in rows) {
      try {
        if (await purge(row.id, audioHome: audioHome)) purged++;
      } on Object catch (error, stack) {
        logError('library', 'recording ${row.id} was not purged', error, stack);
      }
    }
    if (rows.isNotEmpty) {
      logInfo('library', 'purged $purged of ${rows.length} deleted recordings');
    }
  }

  /// Deletes one recording's audio directory. False when it is still there.
  Future<bool> _deleteAudio(String path) async {
    try {
      final dir = Directory(path);
      if (dir.existsSync()) await dir.delete(recursive: true);
      return true;
    } on FileSystemException catch (error) {
      logWarning('audio', 'audio was not deleted', error);
      return false;
    }
  }

  // ── Speakers ──────────────────────────────────────────────────────────────

  @override
  Future<List<SpeakerProfile>> speakerProfiles() async {
    final rows = await _db.select(_db.speakers).get();
    return [
      for (final row in rows)
        SpeakerProfile(
          speaker: Speaker.fromRow(row),
          embedding: decodeEmbedding(row.embedding),
        ),
    ];
  }

  @override
  Future<List<SpeakerProfile>> speakerProfilesIn(
    String embeddingModelId,
  ) async {
    final rows = await _db.select(_db.speakers).get();
    bool isStoredHere(SpeakerRow row) =>
        row.embeddingModelId == embeddingModelId && row.embedding.isNotEmpty;
    final elsewhere = {
      for (final row in rows)
        if (!isStoredHere(row)) row.id,
    };

    // Only the samples that can build a profile: in this space, for a voice
    // whose stored profile is not. A voice the active model already knows
    // directly never reads its samples here, so the cost stays with voices
    // that have not been heard since the model changed.
    final bySpeaker = <int, List<Float32List>>{};
    if (elsewhere.isNotEmpty) {
      final samples =
          await (_db.select(_db.speakerSamples)..where(
                (s) =>
                    s.embeddingModelId.equals(embeddingModelId) &
                    s.speakerId.isIn(elsewhere),
              ))
              .get();
      for (final sample in samples) {
        (bySpeaker[sample.speakerId] ??= []).add(
          decodeEmbedding(sample.embedding),
        );
      }
    }

    return [
      for (final row in rows)
        if (isStoredHere(row))
          SpeakerProfile(
            speaker: Speaker.fromRow(row),
            embedding: decodeEmbedding(row.embedding),
          )
        else if (bySpeaker[row.id] case final samples?)
          SpeakerProfile(
            speaker: Speaker.fromRow(row),
            embedding: meanEmbedding(samples),
            derived: true,
            sampleCount: samples.length,
          ),
    ];
  }

  @override
  Stream<VoiceCoverage> watchVoiceCoverage(String embeddingModelId) => _db
      .customSelect(
        'SELECT s.display_name AS name, '
        // An emptied profile is not one (`RecordingEraser`).
        '((s.embedding_model_id = ?1 AND length(s.embedding) > 0) OR EXISTS ('
        'SELECT 1 FROM speaker_samples x '
        'WHERE x.speaker_id = s.id AND x.embedding_model_id = ?1'
        ')) AS known '
        'FROM speakers s',
        variables: [Variable.withString(embeddingModelId)],
        readsFrom: {_db.speakers, _db.speakerSamples},
      )
      .watch()
      .map((rows) {
        var named = 0;
        var unknown = 0;
        var unknownNamed = 0;
        for (final row in rows) {
          final isNamed = Speaker.isChosenName(row.readNullable<String>('name'));
          final known = row.read<bool>('known');
          if (isNamed) named++;
          if (!known) unknown++;
          if (!known && isNamed) unknownNamed++;
        }
        return VoiceCoverage(
          total: rows.length,
          named: named,
          unknown: unknown,
          unknownNamed: unknownNamed,
        );
      });

  @override
  Stream<List<Speaker>> watchSpeakers() =>
      (_db.select(_db.speakers)
            ..orderBy([(s) => OrderingTerm.desc(s.lastSeenAt)]))
          .watch()
          .map((rows) => rows.map(Speaker.fromRow).toList());

  @override
  Future<List<Speaker>> speakersIn(int recordingId) =>
      _speakersInQuery(recordingId).get().then(_toSpeakers);

  @override
  Stream<List<Speaker>> watchSpeakersIn(int recordingId) =>
      _speakersInQuery(recordingId).watch().map(_toSpeakers);

  /// Speakers heard in one recording, ordered by when they first spoke —
  /// which is the order the transcript introduces them in.
  JoinedSelectStatement<HasResultSet, dynamic> _speakersInQuery(
    int recordingId,
  ) {
    final firstHeard = _db.transcriptSegments.startMs.min();
    return _db.select(_db.speakers).join([
        innerJoin(
          _db.transcriptSegments,
          _db.transcriptSegments.speakerId.equalsExp(_db.speakers.id),
        ),
      ])
      ..where(_db.transcriptSegments.recordingId.equals(recordingId))
      ..addColumns([firstHeard])
      ..groupBy([_db.speakers.id])
      ..orderBy([OrderingTerm.asc(firstHeard)]);
  }

  List<Speaker> _toSpeakers(List<TypedResult> rows) => [
    for (final row in rows) Speaker.fromRow(row.readTable(_db.speakers)),
  ];

  @override
  Future<int> enrollSpeaker({
    String? name,
    required Float32List embedding,
    required String embeddingModelId,
  }) => _db.transaction(() async {
    final row = await _insertSpeaker(
      name: name,
      embedding: embedding,
      embeddingModelId: embeddingModelId,
    );
    return row.id;
  });

  @override
  Future<Speaker> enrollConfirmedVoice({
    required Float32List embedding,
    required String embeddingModelId,
    required List<HeardPiece> pieces,
    required List<HeardPiece> followers,
  }) => _db.transaction(() async {
    final row = await _insertSpeaker(
      embedding: embedding,
      embeddingModelId: embeddingModelId,
      updateCount: pieces.length,
    );
    for (final piece in [...pieces, ...followers]) {
      await attributeSegment(
        recordingId: piece.recordingId,
        idx: piece.segmentIdx,
        speakerId: row.id,
      );
    }
    for (final piece in pieces) {
      await recordSpeakerSample(
        speakerId: row.id,
        recordingId: piece.recordingId,
        start: piece.start,
        end: piece.end,
        embedding: piece.embedding,
        embeddingModelId: embeddingModelId,
      );
    }
    return Speaker.fromRow(row);
  });

  /// Inside a transaction, so nobody else takes the number it reads.
  Future<SpeakerRow> _insertSpeaker({
    String? name,
    required Float32List embedding,
    required String embeddingModelId,
    int updateCount = 1,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    return _db
        .into(_db.speakers)
        .insertReturning(
          SpeakersCompanion.insert(
            uuid: 'spk-$now-${embedding.hashCode.toUnsigned(32)}',
            displayName: Value(name ?? await _nextGeneratedName()),
            updateCount: Value(updateCount),
            embedding: encodeEmbedding(embedding),
            embeddingDim: embedding.length,
            embeddingModelId: embeddingModelId,
            createdAt: now,
            lastSeenAt: now,
          ),
        );
  }

  Future<String> _nextGeneratedName() async {
    final name = _db.speakers.displayName;
    final rows = await (_db.selectOnly(
      _db.speakers,
    )..addColumns([name])).get();
    return Speaker.nextGeneratedName([for (final row in rows) row.read(name)]);
  }

  @override
  Future<void> updateSpeakerEmbedding({
    required int speakerId,
    required Float32List merged,
    required int updateCount,
    String? embeddingModelId,
  }) =>
      (_db.update(_db.speakers)..where((s) => s.id.equals(speakerId))).write(
        SpeakersCompanion(
          embedding: Value(encodeEmbedding(merged)),
          embeddingDim: Value(merged.length),
          updateCount: Value(updateCount),
          embeddingModelId: embeddingModelId == null
              ? const Value.absent()
              : Value(embeddingModelId),
          lastSeenAt: Value(DateTime.now().millisecondsSinceEpoch),
        ),
      );

  @override
  Future<void> attributeSegment({
    required int recordingId,
    required int idx,
    required int speakerId,
  }) =>
      (_db.update(_db.transcriptSegments)..where(
            (s) => s.recordingId.equals(recordingId) & s.idx.equals(idx),
          ))
          .write(TranscriptSegmentsCompanion(speakerId: Value(speakerId)));

  @override
  Future<Map<int, Float32List>> samplesOf(int recordingId) async {
    final samples = await (_db.select(
      _db.speakerSamples,
    )..where((s) => s.recordingId.equals(recordingId))).get();
    if (samples.isEmpty) return const {};

    final segments = await (_db.select(
      _db.transcriptSegments,
    )..where((s) => s.recordingId.equals(recordingId))).get();

    // Joined on the time span, because `speaker_samples` records where in the
    // recording an embedding came from rather than which segment row it was.
    // That is the right storage shape — a sample outlives the segmentation
    // that produced it, which is exactly what makes re-clustering possible —
    // and it costs this lookup.
    final byStart = {for (final segment in segments) segment.startMs: segment.id};

    return {
      for (final sample in samples)
        ?byStart[sample.startMs]: decodeEmbedding(sample.embedding),
    };
  }

  @override
  Future<void> recordSpeakerSample({
    required int speakerId,
    required int recordingId,
    required Duration start,
    required Duration end,
    required Float32List embedding,
    required String embeddingModelId,
  }) => _db
      .into(_db.speakerSamples)
      .insert(
        SpeakerSamplesCompanion.insert(
          speakerId: speakerId,
          recordingId: recordingId,
          startMs: start.inMilliseconds,
          endMs: end.inMilliseconds,
          embedding: encodeEmbedding(embedding),
          embeddingModelId: Value(embeddingModelId),
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );

  @override
  Future<Set<int>> replaceVoices({
    required int recordingId,
    required String embeddingModelId,
    required List<RedetectedVoice> voices,
    required bool removeUnheard,
  }) => _db.transaction(() async {
    final lines = _db.transcriptSegments;
    await (_db.update(lines)..where((t) => t.recordingId.equals(recordingId)))
        .write(const TranscriptSegmentsCompanion(speakerId: Value(null)));
    await (_db.delete(_db.speakerSamples)..where(
          (s) =>
              s.recordingId.equals(recordingId) &
              s.embeddingModelId.equals(embeddingModelId),
        ))
        .go();

    final heard = <int>{};
    for (final voice in voices) {
      final id =
          voice.speakerId ??
          (await _insertSpeaker(
            embedding: voice.embedding,
            embeddingModelId: embeddingModelId,
          )).id;
      heard.add(id);
      await (_db.update(lines)..where(
            (t) =>
                t.recordingId.equals(recordingId) & t.idx.isIn(voice.lines),
          ))
          .write(TranscriptSegmentsCompanion(speakerId: Value(id)));
      await _insertSamples(recordingId, [
        for (final turn in voice.turns)
          NewSpeakerSample(
            speakerId: id,
            start: turn.start,
            end: turn.end,
            embedding: turn.embedding,
            embeddingModelId: embeddingModelId,
          ),
      ]);
    }

    if (removeUnheard) await _removeUnheard();
    return heard;
  });

  /// Deletes the voices nobody named that are heard nowhere.
  Future<void> _removeUnheard() async {
    final unheard = await (_db.select(
      _db.speakers,
    )..where((s) => isHeardNowhere(_db, s))).get();
    final ids = [
      for (final voice in unheard.map(Speaker.fromRow))
        if (!voice.isVouchedFor) voice.id,
    ];
    await (_db.delete(_db.speakers)..where((s) => s.id.isIn(ids))).go();
  }

  @override
  Future<void> addSamples({
    required int recordingId,
    required List<NewSpeakerSample> samples,
  }) => _db.transaction(() => _insertSamples(recordingId, samples));

  Future<void> _insertSamples(
    int recordingId,
    List<NewSpeakerSample> samples,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.batch(
      (batch) => batch.insertAll(_db.speakerSamples, [
        for (final sample in samples)
          SpeakerSamplesCompanion.insert(
            speakerId: sample.speakerId,
            recordingId: recordingId,
            startMs: sample.start.inMilliseconds,
            endMs: sample.end.inMilliseconds,
            embedding: encodeEmbedding(sample.embedding),
            embeddingModelId: Value(sample.embeddingModelId),
            createdAt: now,
          ),
      ]),
    );
  }

  @override
  Future<List<Recording>> recordingsWithAudioHearing(
    Set<int> speakerIds,
  ) async {
    if (speakerIds.isEmpty) return const [];
    final r = _db.recordings;
    final t = _db.transcriptSegments;
    final query =
        _db.selectOnly(r, distinct: true)
          ..addColumns([r.id, r.startedAt])
          ..join([innerJoin(t, t.recordingId.equalsExp(r.id))])
          ..where(
            r.audioRetained.equals(true) &
                r.deletedAt.isNull() &
                t.speakerId.isIn(speakerIds),
          )
          ..orderBy([OrderingTerm.desc(r.startedAt)]);
    final ids = [for (final row in await query.get()) row.read(r.id)!];
    return [for (final id in ids) ?await byId(id)];
  }

  @override
  Future<void> renameSpeaker(int speakerId, String name) =>
      (_db.update(_db.speakers)..where((s) => s.id.equals(speakerId))).write(
        SpeakersCompanion(displayName: Value(name.trim())),
      );

  @override
  Future<void> mergeSpeakers({
    required int fromId,
    required int intoId,
  }) async {
    if (fromId == intoId) return;

    // One transaction: a half-merged archive — segments moved but the profile
    // not folded, or the source deleted with its samples orphaned — is worse
    // than either state on its own.
    await _db.transaction(() async {
      final from = await (_db.select(
        _db.speakers,
      )..where((s) => s.id.equals(fromId))).getSingleOrNull();
      final into = await (_db.select(
        _db.speakers,
      )..where((s) => s.id.equals(intoId))).getSingleOrNull();
      if (from == null || into == null) return;

      await (_db.update(_db.transcriptSegments)
            ..where((s) => s.speakerId.equals(fromId)))
          .write(TranscriptSegmentsCompanion(speakerId: Value(intoId)));

      await (_db.update(_db.speakerSamples)
            ..where((s) => s.speakerId.equals(fromId)))
          .write(SpeakerSamplesCompanion(speakerId: Value(intoId)));

      // Weighted by how established each side is, so merging a one-sample
      // voice into a fifty-sample one barely moves the latter, and the other
      // way round it mostly becomes the former.
      //
      // From the stored profiles and not from the samples: a voice may have
      // none, or fewer than its profile was made of, and a mean of the other
      // side's samples would then leave it out.
      //
      // Only within one space. Two profiles from different models can share a
      // width — CAM++ and TitaNet are both 192 — so averaging them raises no
      // error and produces a vector that describes nobody. Across spaces the
      // target keeps its own profile, and the source's samples, now pointing
      // at the target, are what the other model will know it by.
      final sameSpace = from.embeddingModelId == into.embeddingModelId;
      final merged = sameSpace
          ? mergeEmbedding(
              decodeEmbedding(into.embedding),
              into.updateCount,
              decodeEmbedding(from.embedding),
              incomingUpdateCount: from.updateCount,
            )
          : decodeEmbedding(into.embedding);

      await (_db.update(_db.speakers)..where((s) => s.id.equals(intoId))).write(
        SpeakersCompanion(
          embedding: Value(encodeEmbedding(merged)),
          embeddingDim: Value(merged.length),
          updateCount: Value(
            sameSpace ? into.updateCount + from.updateCount : into.updateCount,
          ),
          lastSeenAt: Value(
            into.lastSeenAt > from.lastSeenAt
                ? into.lastSeenAt
                : from.lastSeenAt,
          ),
        ),
      );

      await (_db.delete(_db.speakers)..where((s) => s.id.equals(fromId))).go();
    });
  }

  @override
  Future<void> rename(int recordingId, String title) =>
      (_db.update(_db.recordings)..where((r) => r.id.equals(recordingId)))
          .write(
            RecordingsCompanion(
              title: Value(title.trim()),
              titleIsAuto: const Value(false),
            ),
          );

  @override
  Future<void> discardAudio(int recordingId) async {
    final recording = await byId(recordingId);
    // The row first. Files nothing names are swept at the next launch, and a
    // row naming files that are gone would offer to play them.
    await (_db.update(
      _db.recordings,
    )..where((r) => r.id.equals(recordingId))).write(
      const RecordingsCompanion(
        audioPath: Value(null),
        audioBytes: Value(null),
        audioRetained: Value(false),
      ),
    );
    final path = recording?.audioPath;
    if (path == null || recording?.state == RecordingLifecycle.transcribing) {
      return;
    }
    await _deleteAudio(path);
  }

  @override
  Future<Recording?> byId(int recordingId) async {
    final row = await (_db.select(
      _db.recordings,
    )..where((r) => r.id.equals(recordingId))).getSingleOrNull();
    return row == null ? null : Recording.fromRow(row);
  }

  @override
  Future<Recording?> byUuid(String uuid) async {
    final row = await (_db.select(
      _db.recordings,
    )..where((r) => r.uuid.equals(uuid))).getSingleOrNull();
    return row == null ? null : Recording.fromRow(row);
  }

  @override
  Future<Recording?> liveByUuid(String uuid) async {
    final row =
        await (_db.select(_db.recordings)
              ..where((r) => r.uuid.equals(uuid) & r.deletedAt.isNull()))
            .getSingleOrNull();
    return row == null ? null : Recording.fromRow(row);
  }

  @override
  Future<int> lastSegmentIndex(int recordingId) async {
    final maxIdx = _db.transcriptSegments.idx.max();
    final query = _db.selectOnly(_db.transcriptSegments)
      ..addColumns([maxIdx])
      ..where(_db.transcriptSegments.recordingId.equals(recordingId));
    final row = await query.getSingle();
    return row.read(maxIdx) ?? -1;
  }
}
