/// Turns embeddings into attributions, one recording at a time.
///
/// Sits between the ASR isolate (which computes embeddings and knows nothing
/// about the database) and the repository (which knows nothing about vectors).
/// It holds the archive's speakers in memory for the length of a recording,
/// because the resolver compares each utterance against all of them and a
/// query per utterance would put a database round trip inside the capture path.
///
/// A voice nobody knows is held in memory until enough speech agrees with it
/// ([ProvisionalVoices]). Until then its lines have no name, and nothing about
/// it is stored: a recording that dies loses the waiting voices and nothing
/// else.
///
/// **Every failure here is silent by design.** Attribution is a suggestion
/// layered over the record; a segment that cannot be attributed is a segment
/// without a name, never a recording that fails.
library;

import 'dart:typed_data';

import '../../core/logging.dart';
import '../library/recording.dart';
import '../library/recording_repository.dart';
import 'provisional_voices.dart';
import 'speaker_resolver.dart';

class SpeakerAttributor {
  SpeakerAttributor({
    required this.repository,
    required this.tuning,
    required this.embeddingModelId,
  });

  final RecordingRepository repository;
  final SpeakerTuning tuning;

  /// Which model produced the embeddings being compared.
  ///
  /// Profiles built by a different model live in a different vector space, so
  /// comparing across them produces confident nonsense. A voice learned by
  /// another model is compared through its samples in this space, when it has
  /// any (`speakerProfilesIn`), and is otherwise left out.
  final String embeddingModelId;

  List<SpeakerProfile> _known = const [];
  late final _provisional = ProvisionalVoices<HeardPiece>(tuning);
  bool _loaded = false;

  /// Reads the archive's speakers once, at the start of a recording, and
  /// forgets the voices the last one left waiting. Their lines stay without a
  /// name.
  Future<void> begin() async {
    _provisional.clear();
    try {
      _known = await repository.speakerProfilesIn(embeddingModelId);
      _loaded = true;
      logInfo('speakers', 'loaded ${_known.length} known voices');
    } on Object catch (error, stack) {
      logError('speakers', 'could not read known speakers', error, stack);
      _known = const [];
      _loaded = false;
    }
  }

  /// Attributes one utterance, returning the speaker id or null.
  ///
  /// Writes through the repository as a side effect: the segment's
  /// `speakerId`, the updated profile, and the sample that justifies it. When
  /// this is the piece that confirms a new voice, the same for every earlier
  /// piece of it.
  ///
  /// [embedding] and [halvesApart] are the segment's own (`AsrSegment`).
  Future<int?> attribute({
    required int recordingId,
    required int segmentIdx,
    required Float32List embedding,
    required double? halvesApart,
    required Duration start,
    required Duration end,
  }) async {
    if (!_loaded) return null;

    try {
      final piece = HeardPiece(
        recordingId: recordingId,
        segmentIdx: segmentIdx,
        start: start,
        end: end,
        embedding: embedding,
      );
      final decision = _provisional.hear(
        piece: piece,
        embedding: embedding,
        length: piece.length,
        halvesApart: halvesApart,
        known: [
          for (final profile in _known)
            KnownSpeaker(
              id: profile.speaker.id,
              embedding: profile.embedding,
              updateCount: profile.weight,
              displayName: profile.speaker.displayName,
            ),
        ],
      );

      return switch (decision) {
        ArchiveVoice(:final match) => await _recognise(match, piece),
        ConfirmedVoice(:final voice) => await _enroll(voice),
        WaitingVoice() || NoVoice() => null,
      };
    } on Object catch (error, stack) {
      logError('speakers', 'attribution failed for one segment', error, stack);
      return null;
    }
  }

  Future<int> _recognise(MatchedSpeaker match, HeardPiece piece) async {
    final id = await _link(match.id, match.merged, match.distance);
    await repository.attributeSegment(
      recordingId: piece.recordingId,
      idx: piece.segmentIdx,
      speakerId: id,
    );
    // The evidence, kept unaveraged, so the archive can be re-clustered when
    // the threshold is measured again.
    await repository.recordSpeakerSample(
      speakerId: id,
      recordingId: piece.recordingId,
      start: piece.start,
      end: piece.end,
      embedding: piece.embedding,
      embeddingModelId: embeddingModelId,
    );
    return id;
  }

  Future<int> _link(int id, Float32List merged, double distance) async {
    final index = _known.indexWhere((p) => p.speaker.id == id);
    final previous = index >= 0 ? _known[index].weight : 1;
    final updateCount = previous + 1;

    // A voice known only through its samples in this space is now one this
    // model knows directly: the stored profile moves here. The space it left
    // is rebuilt from its samples if that model is ever chosen again.
    await repository.updateSpeakerEmbedding(
      speakerId: id,
      merged: merged,
      updateCount: updateCount,
      embeddingModelId: embeddingModelId,
    );

    // Kept in memory too, so the next utterance in this recording compares
    // against the profile as it now stands rather than as it was at start.
    if (index >= 0) {
      final speaker = _known[index].speaker;
      _known[index] = SpeakerProfile(
        speaker: Speaker(
          id: speaker.id,
          uuid: speaker.uuid,
          displayName: speaker.displayName,
          isSelf: speaker.isSelf,
          updateCount: updateCount,
          embeddingModelId: embeddingModelId,
        ),
        embedding: merged,
      );
    }

    logInfo(
      'speakers',
      'matched speaker $id at distance ${distance.toStringAsFixed(3)}',
    );
    return id;
  }

  Future<int> _enroll(ProvisionalVoice<HeardPiece> voice) async {
    final speaker = await repository.enrollConfirmedVoice(
      embedding: voice.centroid,
      embeddingModelId: embeddingModelId,
      pieces: voice.pieces,
      followers: voice.followers,
    );
    // Only now that it is stored. A failure above leaves it waiting, and the
    // next piece that agrees with it tries again.
    _provisional.settle(voice);
    _known = [
      ..._known,
      SpeakerProfile(speaker: speaker, embedding: voice.centroid),
    ];
    logInfo(
      'speakers',
      'enrolled speaker ${speaker.id} on ${voice.heard.inMilliseconds} ms '
          'in ${voice.pieces.length} pieces',
    );
    return speaker.id;
  }
}
