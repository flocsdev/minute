/// Voices heard in this recording that are not in the archive yet.
///
/// One piece of speech is weak evidence for a new person. From a microphone on
/// a table, a two- or three-second piece misses its own speaker's profile about
/// one time in five, and every miss used to found a permanent voice: 132 of
/// them for 46 people over twelve meetings, against 56 with this
/// (`docs/eng/15-speaker-models-plan.md` §8). So a voice that matches nobody
/// waits here, and is enrolled once enough speech agrees with it
/// ([SpeakerTuning.isEnoughToEnroll]). How much is enough grows with the
/// recording: in a long one, eight stray seconds that agree are no rarity
/// (§9). And a piece with two people in it is evidence for neither.
///
/// Pure Dart like `speaker_resolver.dart`, and for one reason more:
/// `tool/voice_evidence_eval.dart` measures this code, not a copy of it.
library;

import 'dart:typed_data';

import 'speaker_resolver.dart';

/// A voice waiting for enough speech, and the pieces that agree on it.
///
/// [T] is whatever the caller needs to find a piece again when it gets its
/// name: the attributor keeps the segment, the eval keeps the reference.
class ProvisionalVoice<T> {
  ProvisionalVoice._(this._centroid, T first, this._heard) : _pieces = [first];

  Float32List _centroid;
  Duration _heard;
  final List<T> _pieces;
  final List<T> _followers = [];

  /// The running average of [pieces], unit length: the profile it is enrolled
  /// with.
  Float32List get centroid => _centroid;

  /// How much speech is behind it.
  Duration get heard => _heard;

  List<T> get pieces => List.unmodifiable(_pieces);

  /// Pieces that sound like it and have somebody else in them as well: they get
  /// its name with the others, and count for nothing in [centroid] or [heard].
  List<T> get followers => List.unmodifiable(_followers);

  void _fold(Float32List merged, T piece, Duration length) {
    _centroid = merged;
    _heard += length;
    _pieces.add(piece);
  }
}

/// What one piece of speech turned out to be.
sealed class VoiceDecision<T> {
  const VoiceDecision();
}

/// A voice the archive already knows.
final class ArchiveVoice<T> extends VoiceDecision<T> {
  const ArchiveVoice(this.match);

  final MatchedSpeaker match;
}

/// A new voice, without enough speech behind it yet. Nothing is written.
final class WaitingVoice<T> extends VoiceDecision<T> {
  const WaitingVoice();
}

/// A new voice with enough speech behind it: enrol [voice] and give every one
/// of its pieces and followers the name, then [ProvisionalVoices.settle] it.
final class ConfirmedVoice<T> extends VoiceDecision<T> {
  const ConfirmedVoice(this.voice);

  final ProvisionalVoice<T> voice;
}

/// Not enough speech, or not usable, to say anything.
final class NoVoice<T> extends VoiceDecision<T> {
  const NoVoice();
}

/// The voices of one recording that are still waiting.
class ProvisionalVoices<T> {
  ProvisionalVoices(this.tuning);

  final SpeakerTuning tuning;
  final List<ProvisionalVoice<T>> _waiting = [];

  /// All the speech of this recording that was long enough to be compared,
  /// whoever it turned out to be.
  Duration _speechSoFar = Duration.zero;

  /// The next recording: forgets everyone still waiting, whose lines stay
  /// without a name, and how much was heard.
  void clear() {
    _waiting.clear();
    _speechSoFar = Duration.zero;
  }

  /// Decides whose voice [piece] is, among the archive's voices ([known]) and
  /// the ones waiting here. Every piece of the recording comes here once, in
  /// the order it was said.
  ///
  /// Both are compared together and the nearest wins. Asking the archive first
  /// measured worse: it gives a piece to a known voice that is barely within
  /// the distance when a waiting one is much closer.
  ///
  /// [halvesApart] is `halvesApart` of its audio, null when that is not known.
  /// A piece with two people in it ([SpeakerTuning.isMixed]) may still be
  /// somebody the archive knows, but it neither founds a voice nor counts
  /// towards one ([ProvisionalVoice.followers]).
  VoiceDecision<T> hear({
    required T piece,
    required Float32List embedding,
    required Duration length,
    required double? halvesApart,
    required List<KnownSpeaker> known,
  }) {
    if (length >= tuning.minimumMatchDuration) _speechSoFar += length;

    SpeakerMatch resolveAmong(List<KnownSpeaker> voices) => resolveSpeaker(
      candidate: embedding,
      known: voices,
      audioDuration: length,
      tuning: tuning,
    );
    final waiting = [
      for (final (i, voice) in _waiting.indexed)
        KnownSpeaker(
          id: _waitingId(i),
          embedding: voice.centroid,
          updateCount: voice._pieces.length,
        ),
    ];

    if (tuning.isMixed(halvesApart)) {
      if (resolveAmong(known) case final MatchedSpeaker match) {
        return ArchiveVoice<T>(match);
      }
      if (resolveAmong(waiting) case MatchedSpeaker(:final id)) {
        _waiting[_waitingId(id)]._followers.add(piece);
        return WaitingVoice<T>();
      }
      return NoVoice<T>();
    }

    final match = resolveAmong([...known, ...waiting]);
    final ProvisionalVoice<T> voice;
    if (match is MatchedSpeaker) {
      if (match.id >= 0) return ArchiveVoice<T>(match);
      voice = _waiting[_waitingId(match.id)]
        .._fold(match.merged, piece, length);
    } else if (match is EnrollSpeaker) {
      voice = ProvisionalVoice<T>._(match.embedding, piece, length);
      _waiting.add(voice);
    } else {
      return NoVoice<T>();
    }
    return tuning.isEnoughToEnroll(voice.heard, speechSoFar: _speechSoFar)
        ? ConfirmedVoice<T>(voice)
        : WaitingVoice<T>();
  }

  /// Takes [voice] off the list, now that the archive has it.
  ///
  /// Apart from [hear], so that a voice the archive failed to store is still
  /// waiting, and the next piece that agrees with it tries again.
  void settle(ProvisionalVoice<T> voice) => _waiting.remove(voice);

  /// Waiting voices answer to negative ids, which no row has. Its own inverse.
  static int _waitingId(int index) => -1 - index;
}
