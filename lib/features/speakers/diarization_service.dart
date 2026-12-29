/// Re-attributing a finished recording using speaker separation.
///
/// This is an **upgrade path, not a replacement**. The default — one embedding
/// per VAD segment — assumes each segment holds one voice, which is true for a
/// 1-on-1 and a small standup and stops being true the moment people talk over
/// each other. `docs/decisions.md` defers this until multi-speaker meetings are
/// the actual complaint, which is why it is opt-in and why nothing calls it
/// automatically.
///
/// The important architectural line: **diarization improves the clustering, it
/// does not earn the right to assert identity.** It answers "which turns belong
/// together", and then each cluster's centroid goes through the *existing*
/// `resolveSpeaker` to answer "whose voice is this" — so the enrolment floors,
/// the `Recognized Voice N` naming, the `speaker_samples` audit trail and the
/// rename/merge sheet all keep working unchanged. Risk 7's rule holds:
/// auto-attribution stays a suggestion.
library;

import '../../core/inference/inference_scheduler.dart';
import '../../core/logging.dart';
import '../../core/memory_probe.dart';
import '../../core/result.dart';
import '../export/audio_export.dart';
import '../library/recording.dart';
import '../library/recording_repository.dart';
import 'diarization_isolate.dart';
import 'recording_timeline.dart';
import 'redetected_voices.dart';
import 'speaker_resolver.dart';
import 'turn_assignment.dart';

/// What one recording's re-detection produced.
class DiarizationOutcome {
  const DiarizationOutcome({
    required this.speakersFound,
    required this.segmentsAttributed,
  });

  final int speakersFound;
  final int segmentsAttributed;
}

class DiarizationService {
  DiarizationService({
    required this.repository,
    required this.scheduler,
    this.libraryDirectory,
    required this.segmentationModelPath,
    required this.embeddingModelPath,
    required this.embeddingModelId,
    required this.tuning,
    this.clusterThreshold = 0.5,
    this.run = diarize,
    this.chunksOf = keptChunks,
  });

  final RecordingRepository repository;
  final InferenceScheduler scheduler;
  final String? libraryDirectory;
  final String segmentationModelPath;
  final String embeddingModelPath;
  final String embeddingModelId;
  final SpeakerTuning tuning;

  /// From the speaker model's catalog entry (`ModelSpec.clusterThreshold`).
  final double clusterThreshold;

  /// Injected so the service is testable without an isolate or a model.
  final Future<DiarizationResult> Function(DiarizationRequest) run;

  /// The recording's chunk WAVs and their total size in bytes. Injected for
  /// the same reason.
  final Future<({List<String?> paths, int bytes, int missing})> Function(
    String audioPath,
  )
  chunksOf;

  /// Re-detects the speakers in [recordingId].
  ///
  /// [expectedSpeakers] is the number of people the user says were there,
  /// or null to let the clustering decide. Null is the better answer: a number
  /// forces that many groups, two people under one voice where it has to
  /// (`docs/eng/15-speaker-models-plan.md` §10). Without one, a voice nobody
  /// has named needs a share of the recording to be left in it
  /// ([redetectedVoices]).
  ///
  /// Requires the audio, and says so rather than failing obscurely: audio is
  /// discarded at finalization unless the user chose to keep it, and there is
  /// nothing to diarize without it. The transcript alone cannot answer who was
  /// talking — that information only ever existed in the waveform.
  ///
  /// What it finds replaces who said each line: a line it gives nobody ends up
  /// without a speaker, and a voice nobody named that is left with nothing is
  /// removed. When it recognises nobody at all there is nothing to replace
  /// with, and the recording stays as it was.
  ///
  /// [voicesHeld] says whether another job has the archive's voices in memory
  /// and will write to them by id. Asked when the result is written, minutes
  /// after the call; while it is true, no voice is removed.
  Future<Result<DiarizationOutcome>> redetect(
    int recordingId, {
    int? expectedSpeakers,
    required bool Function() voicesHeld,
  }) async {
    final recording = await repository.byId(recordingId);
    if (recording == null) {
      return const Err(
        AppFailure(FailureKind.notFound, 'That recording is no longer here.'),
      );
    }

    final audioPath = recording.audioPath;
    final chunks = audioPath == null || !recording.audioRetained
        ? (paths: const <String?>[], bytes: 0, missing: 0)
        : await chunksOf(audioPath);
    if (chunks.paths.isEmpty) {
      return const Err(
        AppFailure(
          FailureKind.notFound,
          'Separating speakers needs the original audio, and this recording '
          "didn't keep it.",
        ),
      );
    }

    if (chunks.missing > 0) {
      // Read as silence in place, so the rest still lines up with the
      // transcript. Said in the log, because it is audio the user was told
      // was kept.
      logWarning(
        'diarization',
        'recording $recordingId: ${chunks.missing} of '
            '${chunks.paths.length} chunks missing',
      );
    }

    final segments = await repository.segmentsOf(recordingId);

    // Through the scheduler, as a third consumer of the ASR slot. Diarization
    // loads two models and the whole recording on a device that already
    // refuses loads to avoid being killed — refusing here beats being
    // jetsammed, and a refusal costs a message where a kill costs whatever
    // was in flight.
    // A claim like a replay's: no LLM work starts beside the two models.
    final releaseRecogniser = scheduler.claimRecogniser();
    final room = await scheduler.reserve(
      ModelSlot.asr,
      // All resident: ONNX Runtime reads its models into ordinary heap rather
      // than mapping them, so none of this is evictable.
      ModelMemoryEstimate.resident(estimatedBytes(chunks.bytes)),
    );
    if (!room.isOk) {
      releaseRecogniser();
      return Err(room.failureOrNull!);
    }

    try {
      final result = await run(
        DiarizationRequest(
          libraryDirectory: libraryDirectory,
          segmentationModelPath: segmentationModelPath,
          embeddingModelPath: embeddingModelPath,
          chunkPaths: chunks.paths,
          silences: silenceFor(segments),
          clusterThreshold: clusterThreshold,
          expectedSpeakers: expectedSpeakers,
        ),
      );

      if (result case DiarizationFailed(:final message)) {
        logWarning('diarization', 'recording $recordingId: $message');
        return const Err(
          AppFailure(
            FailureKind.engineFailed,
            "Couldn't separate the speakers. The transcript is unchanged.",
          ),
        );
      }

      final turns = (result as DiarizationOk).turns;
      // The models are gone once `run` returns; writing the turns is not
      // recogniser work.
      releaseRecogniser();
      return Ok(
        await _apply(
          recordingId,
          segments,
          turns,
          toldHowMany: expectedSpeakers != null,
          voicesHeld: voicesHeld,
        ),
      );
    } on Object catch (error, stack) {
      logError('diarization', 'recording $recordingId failed', error, stack);
      return Err(
        AppFailure(
          FailureKind.engineFailed,
          "Couldn't separate the speakers. The transcript is unchanged.",
          cause: error,
        ),
      );
    } finally {
      releaseRecogniser();
    }
  }

  /// What the job holds at its peak: the two models with the scheduler's
  /// usual headroom, and the whole recording as float samples twice — once in
  /// the isolate and once in sherpa's copy. Chunks are 16-bit, so a float
  /// sample is twice its bytes on disk. An hour is about half a gigabyte,
  /// which is the number the scheduler must be told rather than discover.
  static int estimatedBytes(int chunkBytes) => (64 << 20) + chunkBytes * 4;

  Future<DiarizationOutcome> _apply(
    int recordingId,
    List<TranscriptSegment> segments,
    List<DiarizedTurn> turns, {
    required bool toldHowMany,
    required bool Function() voicesHeld,
  }) async {
    // Profiles from another embedder live in a different vector space;
    // comparing across them produces confident nonsense. A voice learned by
    // another model is compared through its samples in this one, if any.
    final profiles = await repository.speakerProfilesIn(embeddingModelId);
    final voices = redetectedVoices(
      lines: [
        for (final segment in segments)
          if (!segment.isGap)
            AssignableSegment(
              id: segment.idx,
              start: segment.start,
              end: segment.end,
            ),
      ],
      turns: turns,
      known: [
        for (final profile in profiles)
          KnownSpeaker(
            id: profile.speaker.id,
            embedding: profile.embedding,
            updateCount: profile.weight,
            displayName: profile.speaker.displayName,
          ),
      ],
      vouchedFor: {
        for (final SpeakerProfile(:speaker) in profiles)
          if (speaker.isVouchedFor) speaker.id,
      },
      tuning: tuning,
      toldHowMany: toldHowMany,
    );

    if (voices.isEmpty) {
      logInfo('diarization', 'recording $recordingId: nobody recognised');
      return const DiarizationOutcome(speakersFound: 0, segmentsAttributed: 0);
    }

    final heard = await repository.replaceVoices(
      recordingId: recordingId,
      embeddingModelId: embeddingModelId,
      voices: voices,
      removeUnheard: !voicesHeld(),
    );
    final attributed = voices.fold(0, (sum, v) => sum + v.lines.length);
    logInfo(
      'diarization',
      'recording $recordingId: ${heard.length} voices across '
          '$attributed of ${segments.length} segments',
    );
    return DiarizationOutcome(
      speakersFound: heard.length,
      segmentsAttributed: attributed,
    );
  }
}
