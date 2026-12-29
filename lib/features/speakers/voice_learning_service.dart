/// *Learn voices again*: teaching the selected speaker model the voices the
/// archive already knows, from the audio it kept.
///
/// Every voice is learned in one model's vector space. When the speaker model
/// changes — the user picks another, or the old one is retired — the new model
/// knows nobody: Maya, named a hundred recordings ago, comes back as
/// `Recognized Voice 9`. This is the way back. For each voice the selected
/// model has no profile for, it finds the recordings that kept their audio and
/// in which that voice was attributed, embeds the longest of those lines with
/// the new model, and stores them as samples in the new space — which is what
/// `RecordingRepository.speakerProfilesIn` builds a profile from.
///
/// **Attributions are evidence, not truth.** Lines were attributed by the old
/// model, which may have merged two people, and the retired model often did.
/// So a voice's new samples are checked against each other before any is
/// kept ([agreeing]): those farther than the new model's own match threshold
/// from the most typical line are dropped, and a voice whose lines disagree
/// with one another is not learned at all. Better a voice the new model has to
/// meet again than one it learned as two people.
///
/// Nothing is overwritten. Old-model profiles and samples stay, so choosing
/// the old model again finds everyone where they were.
library;

import 'dart:typed_data';

import '../../core/inference/inference_scheduler.dart';
import '../../core/logging.dart';
import '../../core/memory_probe.dart';
import '../../core/result.dart';
import '../export/audio_export.dart';
import '../library/recording.dart';
import '../library/recording_repository.dart';
import 'recording_timeline.dart';
import 'speaker_resolver.dart';
import 'voice_learning_isolate.dart';

/// What a run did.
class VoiceLearningOutcome {
  const VoiceLearningOutcome({
    required this.learned,
    required this.unlearned,
    required this.recordingsRead,
    required this.stoppedEarly,
  });

  /// Voices the selected model now knows.
  final int learned;

  /// Voices it still does not: no kept audio with them in it, too little of
  /// it, or lines that did not agree with one another.
  final int unlearned;

  final int recordingsRead;

  /// True when the run gave way to a recording and should be run again.
  final bool stoppedEarly;
}

/// Progress, for the Settings row.
typedef VoiceLearningProgress = ({int done, int total});

class VoiceLearningService {
  VoiceLearningService({
    required this.repository,
    required this.scheduler,
    this.libraryDirectory,
    required this.embeddingModelPath,
    required this.embeddingModelId,
    required this.matchDistanceThreshold,
    this.run = embedVoices,
    this.chunksOf = keptChunks,
  });

  final RecordingRepository repository;
  final InferenceScheduler scheduler;
  final String? libraryDirectory;
  final String embeddingModelPath;
  final String embeddingModelId;

  /// The selected model's own threshold, used to decide which of a voice's
  /// new samples agree with the rest.
  final double matchDistanceThreshold;

  final Future<VoiceEmbeddingResult> Function(VoiceEmbeddingRequest) run;
  final Future<({List<String?> paths, int bytes, int missing})> Function(
    String audioPath,
  )
  chunksOf;

  /// Lines shorter than this are not learned from — the enrolment floor
  /// (`SpeakerTuning.minimumEnrollDuration`).
  static const Duration minimumLine = Duration(seconds: 2);

  /// Per voice per recording, the longest lines first.
  static const int linesPerRecording = 6;

  /// Per voice in all. Enough for a stable centre; more is only time.
  static const int linesPerVoice = 24;

  /// Learns every voice the selected model does not know yet.
  ///
  /// [shouldYield] is asked between recordings; when it says yes the run
  /// stops with what it has, and [VoiceLearningOutcome.stoppedEarly] says so.
  /// Record always wins, and a second recogniser working beside a live
  /// recording takes cores the live path needs.
  Future<Result<VoiceLearningOutcome>> learn({
    void Function(VoiceLearningProgress progress)? onProgress,
    bool Function()? shouldYield,
  }) async {
    final known = {
      for (final p in await repository.speakerProfilesIn(embeddingModelId))
        p.speaker.id,
    };
    final everyone = await repository.speakerProfiles();
    final unknown = {
      for (final p in everyone)
        if (!known.contains(p.speaker.id)) p.speaker.id,
    };
    if (unknown.isEmpty) {
      return const Ok(
        VoiceLearningOutcome(
          learned: 0,
          unlearned: 0,
          recordingsRead: 0,
          stoppedEarly: false,
        ),
      );
    }

    final recordings = await repository.recordingsWithAudioHearing(unknown);
    final collected = <int, List<_Learned>>{};
    var read = 0;
    var stoppedEarly = false;
    onProgress?.call((done: 0, total: recordings.length));

    for (final recording in recordings) {
      if (shouldYield?.call() ?? false) {
        stoppedEarly = true;
        break;
      }
      final result = await _learnFrom(recording, unknown, collected);
      if (result case Err(:final failure)) {
        // Memory refused: say so rather than half-learn silently. What was
        // collected so far is still worth keeping.
        if (failure.kind == FailureKind.outOfMemory) {
          await _keep(collected);
          return Err(failure);
        }
        logWarning(
          'voices',
          'recording ${recording.id} skipped: ${failure.message}',
        );
      }
      read++;
      onProgress?.call((done: read, total: recordings.length));
    }

    final learned = await _keep(collected);
    logInfo(
      'voices',
      'learned $learned of ${unknown.length} voices for $embeddingModelId '
          'from $read recordings',
    );
    return Ok(
      VoiceLearningOutcome(
        learned: learned,
        unlearned: unknown.length - learned,
        recordingsRead: read,
        stoppedEarly: stoppedEarly,
      ),
    );
  }

  Future<Result<void>> _learnFrom(
    Recording recording,
    Set<int> unknown,
    Map<int, List<_Learned>> collected,
  ) async {
    final audioPath = recording.audioPath;
    if (audioPath == null || !recording.audioRetained) return const Ok(null);
    final chunks = await chunksOf(audioPath);
    if (chunks.paths.isEmpty) return const Ok(null);

    final segments = await repository.segmentsOf(recording.id);
    final lines = <({int speakerId, TranscriptSegment segment})>[];
    final bySpeaker = <int, List<TranscriptSegment>>{};
    for (final segment in segments) {
      final id = segment.speakerId;
      if (id == null || segment.isGap || !unknown.contains(id)) continue;
      if (segment.length < minimumLine) continue;
      (bySpeaker[id] ??= []).add(segment);
    }
    for (final MapEntry(key: id, value: list) in bySpeaker.entries) {
      final room = linesPerVoice - (collected[id]?.length ?? 0);
      if (room <= 0) continue;
      list.sort((a, b) => b.length.compareTo(a.length));
      for (final segment in list.take(
        room < linesPerRecording ? room : linesPerRecording,
      )) {
        lines.add((speakerId: id, segment: segment));
      }
    }
    if (lines.isEmpty) return const Ok(null);

    final releaseRecogniser = scheduler.claimRecogniser();
    try {
      final room = await scheduler.reserve(
        ModelSlot.asr,
        // The extractor and the recording as float samples. Lines are cut
        // from that buffer, never copied whole.
        ModelMemoryEstimate.resident((64 << 20) + chunks.bytes * 2),
      );
      if (!room.isOk) return Err(room.failureOrNull!);

      final result = await run(
        VoiceEmbeddingRequest(
          libraryDirectory: libraryDirectory,
          embeddingModelPath: embeddingModelPath,
          chunkPaths: chunks.paths,
          silences: silenceFor(segments),
          spans: [
            for (final line in lines)
              (
                startMs: line.segment.start.inMilliseconds,
                endMs: line.segment.end.inMilliseconds,
              ),
          ],
        ),
      );
      switch (result) {
        case VoiceEmbeddingFailed(:final message):
          return Err(AppFailure(FailureKind.engineFailed, message));
        case VoiceEmbeddingOk(:final embeddings):
          for (final (i, line) in lines.indexed) {
            final embedding = i < embeddings.length ? embeddings[i] : null;
            if (embedding == null || !isUsableEmbedding(embedding)) continue;
            (collected[line.speakerId] ??= []).add(
              _Learned(recording.id, line.segment, embedding),
            );
          }
          return const Ok(null);
      }
    } finally {
      releaseRecogniser();
    }
  }

  /// Keeps each voice's samples that agree with one another, and returns how
  /// many voices that leaves learned.
  Future<int> _keep(Map<int, List<_Learned>> collected) async {
    final byRecording = <int, List<NewSpeakerSample>>{};
    var learned = 0;
    for (final MapEntry(key: speakerId, value: samples) in collected.entries) {
      final kept = agreeing([
        for (final s in samples) s.embedding,
      ], matchDistanceThreshold);
      if (kept.isEmpty) continue;
      learned++;
      for (final index in kept) {
        final sample = samples[index];
        (byRecording[sample.recordingId] ??= []).add(
          NewSpeakerSample(
            speakerId: speakerId,
            start: sample.segment.start,
            end: sample.segment.end,
            embedding: sample.embedding,
            embeddingModelId: embeddingModelId,
          ),
        );
      }
    }
    for (final MapEntry(key: recordingId, value: samples)
        in byRecording.entries) {
      await repository.addSamples(recordingId: recordingId, samples: samples);
    }
    collected.clear();
    return learned;
  }
}

/// The indices of [embeddings] that agree with the rest, or none.
///
/// Measured from the medoid — the line closest to all the others — not from
/// the mean. The old model's typical mistake is two people under one name,
/// and the mean of two people sits between them, near enough to both to keep
/// everything. The medoid is one of the lines, so it belongs to whichever
/// person most of them are, and the other person's lines are a whole speaker
/// distance away from it. A voice keeps its samples only when those within
/// [threshold] of the medoid are the majority: if they are not, there is no
/// one voice there to learn. A single line cannot be checked and is kept.
List<int> agreeing(List<Float32List> embeddings, double threshold) {
  if (embeddings.isEmpty) return const [];
  if (embeddings.length == 1) return const [0];

  final units = [for (final e in embeddings) l2Normalize(e)];
  var medoid = 0;
  var best = double.infinity;
  for (var i = 0; i < units.length; i++) {
    var sum = 0.0;
    for (var j = 0; j < units.length; j++) {
      if (i != j) sum += cosineDistance(units[i], units[j]);
    }
    if (sum < best) {
      best = sum;
      medoid = i;
    }
  }
  final kept = [
    for (var i = 0; i < units.length; i++)
      if (cosineDistance(units[i], units[medoid]) <= threshold) i,
  ];
  return kept.length * 2 > units.length ? kept : const [];
}

class _Learned {
  _Learned(this.recordingId, this.segment, this.embedding);

  final int recordingId;
  final TranscriptSegment segment;
  final Float32List embedding;
}
