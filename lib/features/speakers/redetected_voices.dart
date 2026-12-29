/// Whose voices *Re-detect speakers* leaves in a recording.
///
/// The isolate says which turns belong together. This says who each of those
/// clusters is, and which of them are enough to be anybody. Pure Dart, like
/// `turn_assignment.dart`, and without the database, so that
/// `tool/voice_evidence_eval.dart` measures the rule the app runs.
library;

import 'dart:typed_data';

import 'speaker_resolver.dart';
import 'turn_assignment.dart';

/// One turn: a span of audio and which cluster it belongs to.
///
/// [speaker] is a cluster index local to this recording — "voice 0", "voice 1".
/// It is deliberately not an identity: naming it is the resolver's job, and
/// conflating the two is how an archive invents people.
class DiarizedTurn extends SpeakerSpan {
  const DiarizedTurn({
    required super.start,
    required super.end,
    required super.speaker,
    this.embedding,
  });

  /// This turn's voice in the selected speaker model's space, or null when
  /// the turn was too short to describe one.
  ///
  /// Computed from the audio, rather than looked up among the samples the
  /// recording made while it was captured. Those exist only if a speaker model
  /// was on the phone at the time, and only in *that* model's space — so a
  /// meeting recorded before the download, or under the old model, had nothing
  /// to cluster and re-detection found nobody in it.
  final Float32List? embedding;

  @override
  String toString() =>
      'DiarizedTurn(${start.inMilliseconds}-${end.inMilliseconds}: $speaker)';
}

/// One stretch of speech that describes a voice.
typedef EmbeddedTurn = ({Duration start, Duration end, Float32List embedding});

/// One voice that *Re-detect speakers* found in a recording.
class RedetectedVoice {
  const RedetectedVoice({
    required this.speakerId,
    required this.embedding,
    required this.lines,
    required this.turns,
  });

  /// Who it is, or null when it is somebody new.
  final int? speakerId;

  /// What it sounds like in this recording. The profile of somebody new;
  /// nobody already known is changed by it.
  final Float32List embedding;

  /// The transcript lines that are theirs, by `idx`.
  final List<int> lines;

  /// The evidence, kept as their samples.
  final List<EmbeddedTurn> turns;
}

/// Gives the clusters of [turns] their [lines], and each cluster its voice:
/// one of [known], or somebody new.
///
/// A line's id is its `idx`. A cluster that is not enough to be anybody is
/// left out, and its lines with it: they are nobody's, rather than turned into
/// a person the archive would then keep referring to.
///
/// Without [toldHowMany], every voice also has to hold
/// [SpeakerTuning.minimumEnrollShare] of the speech given to any cluster here,
/// a known one as much as a new one. A known one is what a wrong voice of an
/// earlier build is, and a few seconds that sound like it kept it in every
/// recording it was looked for in (`docs/eng/15-speaker-models-plan.md` §10).
/// Told how many people there were, nobody is dropped for saying little.
///
/// [vouchedFor] are the voices a person has answered for: named by hand, or
/// the owner's own. They keep their lines however few they are.
List<RedetectedVoice> redetectedVoices({
  required List<AssignableSegment> lines,
  required List<DiarizedTurn> turns,
  required List<KnownSpeaker> known,
  required Set<int> vouchedFor,
  required SpeakerTuning tuning,
  required bool toldHowMany,
}) {
  final assignments = assignTurns(segments: lines, spans: turns);
  final linesByCluster = <int, List<AssignableSegment>>{};
  for (final line in lines) {
    final cluster = assignments[line.id];
    if (cluster == null) continue;
    (linesByCluster[cluster] ??= []).add(line);
  }

  // Each cluster is described by its own turns, embedded from the audio in
  // the selected model's space — not by whatever samples the recording
  // happened to collect while it was captured.
  final turnsByCluster = <int, List<EmbeddedTurn>>{};
  for (final turn in turns) {
    final embedding = turn.embedding;
    if (embedding == null) continue;
    (turnsByCluster[turn.speaker] ??= []).add((
      start: turn.start,
      end: turn.end,
      embedding: embedding,
    ));
  }

  final found = <({RedetectedVoice voice, Duration said})>[];
  for (final MapEntry(key: cluster, value: said) in linesByCluster.entries) {
    final clusterTurns = turnsByCluster[cluster];
    if (clusterTurns == null) continue;
    // The centroid of a cluster is a better candidate than any single
    // utterance in it — which is the whole point of separating turns first.
    final centroid = meanEmbedding([
      for (final turn in clusterTurns) turn.embedding,
    ]);
    final length = _lengthOf(said);

    final int? speakerId;
    final match = resolveSpeaker(
      candidate: centroid,
      known: known,
      audioDuration: length,
      tuning: tuning,
    );
    if (match case MatchedSpeaker(:final id)) {
      speakerId = id;
    } else if (match is EnrollSpeaker &&
        // The floor twice: in the lines, and in what is stored as the voice's
        // samples. The lines are the stricter of the two on real meetings and
        // keep surplus voices out; the samples are what *Tidy voices* counts,
        // and it must not find a voice made here to be a stray
        // (`docs/eng/15-speaker-models-plan.md` §8.5).
        tuning.isEnoughToEnroll(length) &&
        tuning.isEnoughToEnroll(
          clusterTurns.fold(Duration.zero, (sum, t) => sum + (t.end - t.start)),
        )) {
      speakerId = null;
    } else {
      continue;
    }
    found.add((
      voice: RedetectedVoice(
        speakerId: speakerId,
        embedding: centroid,
        lines: [for (final line in said) line.id],
        turns: clusterTurns,
      ),
      said: length,
    ));
  }
  if (toldHowMany) return [for (final (:voice, said: _) in found) voice];

  // Of every line that went to a cluster, whether or not the cluster turned
  // out to be somebody. Two clusters of one known voice count together.
  final attributed = _lengthOf(linesByCluster.values.expand((said) => said));
  final saidByKnown = <int, Duration>{};
  for (final (:voice, :said) in found) {
    if (voice.speakerId case final id?) {
      saidByKnown[id] = (saidByKnown[id] ?? Duration.zero) + said;
    }
  }
  return [
    for (final (:voice, :said) in found)
      if (vouchedFor.contains(voice.speakerId) ||
          tuning.isEnoughOf(
            attributed,
            heard: saidByKnown[voice.speakerId] ?? said,
          ))
        voice,
  ];
}

Duration _lengthOf(Iterable<AssignableSegment> lines) =>
    lines.fold(Duration.zero, (sum, line) => sum + (line.end - line.start));
