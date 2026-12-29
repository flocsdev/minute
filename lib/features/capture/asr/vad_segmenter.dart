/// Silero VAD tuning, and the timeline arithmetic around it.
///
/// The parameters are the whole content of this file, so each one is argued.
/// sherpa's own defaults are tuned for short-command recognition and two of
/// them are actively wrong for meeting transcription.
///
/// This half is pure so it can be reasoned about without a model: the
/// `VoiceActivityDetector` itself lives in `speech_finder.dart`, inside the
/// isolate.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// Voice-activity parameters, with the reasoning attached.
class VadTuning {
  const VadTuning({
    this.threshold = 0.5,
    this.minSilenceDuration = 0.5,
    this.minSpeechDuration = 0.25,
    this.maxSpeechDuration = 12.0,
    this.maxSpanDuration = 16.0,
    this.preRollDuration = 0.25,
    this.windowSize = 512,
    this.minDecodeDuration = 1.5,
    this.maxJoinGap = 1.0,
    this.minSplitDuration = 4.0,
    this.levelledPeak = 0.708,
    this.maxDetectorGain = 31.6,
    this.gainMemory = 10.0,
    this.maxSpanGain = 100.0,
  });

  /// Speech probability above which a frame counts as speech.
  ///
  /// sherpa's default, and **measured to be the wrong lever** for the onset
  /// clipping it looks like it should fix. Running the device gate at 0.35
  /// produced byte-identical segment boundaries and byte-identical text — the
  /// detector's onset lag is not threshold-sensitive in this range. What fixes
  /// it is [preRollDuration].
  ///
  /// **Measured again with [maxDetectorGain] in front of it** (decision M30),
  /// where the detector hears louder noise too. On mixed English, Polish and
  /// Hungarian speech made to sound like a phone on a table, 0.7 gave the best
  /// word error rate: 20.1 % over the two sets, against 20.9 % at 0.6, 22.1 %
  /// at 0.5 and 35.9 % without gain. But on the one real recording it found
  /// 13.6 s of speech and 0.6 found 14.5 s, where the app had found 15.9 s
  /// before; 0.5 found 16.8 s. Losing speech the app used to hear was ruled out
  /// beforehand, so it stays at 0.5. It is one recording of 44 s: with more of
  /// them, measure this again (`docs/eng/07-testing.md` §8).
  final double threshold;

  /// Silence that closes an utterance, in seconds.
  ///
  /// 0.5 s is roughly a clause break in conversational speech, which is where
  /// a transcript wants its boundaries. Shorter fragments sentences across
  /// segments and costs SenseVoice the context its punctuation depends on.
  final double minSilenceDuration;

  /// Speech shorter than this is discarded, in seconds.
  ///
  /// Filters coughs, chair scrapes and door clicks before they reach the
  /// recognizer. Note this is a *different* threshold from the 1.0 s floor
  /// speaker embeddings will need in Phase 3 — that one is about identity, not
  /// about whether anything was said.
  final double minSpeechDuration;

  /// Where one utterance should end if nobody pauses, in seconds.
  ///
  /// **Not a hard cap.** Past it sherpa accepts a shorter pause and a stricter
  /// idea of speech, and waits for one: eight real meetings gave utterances of
  /// up to 60 s and another four of up to 131 s. The cap is [maxSpanDuration].
  ///
  /// **sherpa's default is 5.0, and that is wrong here.** Five-second segments
  /// chop continuous speech mid-sentence, which is exactly the fixed-grid
  /// problem VAD exists to solve.
  ///
  /// 12 and not 20, so that sherpa looks for a natural pause for 4 s before the
  /// hard cut. It halved the hard cuts on the table speech, 132 to 63, and
  /// **did not improve the words**: 19.5 % of them wrong against 18.7 % at
  /// 20 s, within the one point allowed beforehand (Parakeet Ultra,
  /// `docs/eng/07-testing.md` §8).
  final double maxSpeechDuration;

  /// The longest stretch of speech handed on, in seconds. A hard cap
  /// ([cappedSpans], decision M31).
  ///
  /// A recogniser's memory grows with the longest piece it is given. Parakeet
  /// Ultra on the dev Mac, about 1,190 MB loaded, peaked at 1,364 MB after
  /// pieces of 10 s, 1,506 after 15 s and 1,818 after 30 s; on the S23 the
  /// memory guard stopped a replay after its first chunk held longer ones.
  /// Shorter pieces were better heard as well: 18.7 % of the words of the table
  /// speech were wrong, against 22.1 % without a cap.
  final double maxSpanDuration;

  /// How far before the cap a cut may fall, in seconds: a piece that is cut is
  /// between 10 and 16 s long.
  static const double spanCutWindow = 6;

  /// Audio prepended to each utterance before it reaches the recognizer, in
  /// seconds.
  ///
  /// Silero reports a speech start slightly *after* speech actually starts, so
  /// the first phoneme lands outside the segment. Measured on the device gate,
  /// nine repeats of one sentence came back as `THE TRIBAL`, `HE TRIBL`,
  /// `A TRIBL`, `TRIVL`, `RIVBL` — the same words, with the leading plosive
  /// eaten by tens of milliseconds of detector lag.
  ///
  /// 250 ms is comfortably more than that lag and comfortably less than the
  /// 0.5 s silence that closes the previous utterance, so the pre-roll can
  /// never reach back into the neighbouring segment's speech.
  final double preRollDuration;

  /// Frames per VAD inference. Silero requires 512 at 16 kHz.
  final int windowSize;

  /// Speech shorter than this is not decoded on its own if it can be joined to
  /// the utterance after it, in seconds.
  ///
  /// Every segment is decoded in isolation, and the multilingual recognisers
  /// identify the language per segment. On a 300 ms "yeah" that is a coin
  /// toss, which is where transcripts that wander into other languages came
  /// from. 1.5 s is enough for language identification to have something to go
  /// on, and is the same order as the 1 s below which an utterance is too short
  /// to say who spoke (`SherpaOfflineEngine._minimumEmbedMs`).
  final double minDecodeDuration;

  /// How far apart a short segment and the next may be and still be decoded
  /// together, in seconds.
  ///
  /// Twice [minSilenceDuration]: a clause break or a quick reply, not a pause
  /// someone would hear as the conversation moving on.
  final double maxJoinGap;

  /// Speech shorter than this is not checked for a change of voice, in
  /// seconds.
  ///
  /// Two pieces of [minDecodeDuration] with the pre-roll and a pause between
  /// them are about this long, and on eight real meetings listening from 3 s
  /// instead found one more change (`docs/eng/15-speaker-models-plan.md`
  /// §6.3).
  final double minSplitDuration;

  /// The peak both gains aim for, in `[0, 1]`: −3 dBFS (`speech_gain.dart`).
  final double levelledPeak;

  /// The most the voice detector's copy is raised: +30 dB. It is never
  /// lowered.
  ///
  /// The recording this was made for has its speech at −45 dBFS RMS with peaks
  /// at −25, so +22 dB brings those peaks to [levelledPeak], and the rest is
  /// for people further away. +20 dB was measured too and was worse: 22.1 %
  /// word error rate against 20.9 % on the read table speech, 23.5 against
  /// 19.3 on the spontaneous (Parakeet Ultra, threshold 0.7).
  final double maxDetectorGain;

  /// How long a loud moment holds the detector's gain down, in seconds.
  ///
  /// The only value measured. It means somebody quiet who speaks within ten
  /// seconds of somebody loud is heard at the loud one's gain.
  final double gainMemory;

  /// The most one span is raised for the recogniser and the speaker model:
  /// +40 dB. Past it a span is noise, and louder noise invites words.
  final double maxSpanGain;

  /// The point below which a segment is not worth sending to the recognizer at
  /// all, in samples at 16 kHz.
  int get minSpeechSamples => (minSpeechDuration * 16000).round();

  int get preRollSamples => (preRollDuration * 16000).round();

  int get minDecodeSamples => (minDecodeDuration * 16000).round();

  int get maxJoinGapSamples => (maxJoinGap * 16000).round();

  int get minSplitSamples => (minSplitDuration * 16000).round();

  int get maxSpanSamples => (maxSpanDuration * 16000).round();

  /// The longest a joined segment may be: what the VAD itself could hand over,
  /// so a join never shows a recogniser an input longer than it already gets,
  /// and never so long that [cappedSpans] would cut it apart again.
  int get maxJoinedSamples => math.min(
    ((maxSpeechDuration + preRollDuration) * 16000).round(),
    maxSpanSamples,
  );

  /// How far before the moment the detector notices speech a span may still
  /// need audio from: the 0.31 s by which sherpa back-dates a start, the
  /// pre-roll, and a pause to join across ([maxJoinGap]).
  double get lookBackDuration => preRollDuration + 2;

  int get lookBackSamples => (lookBackDuration * 16000).round();

  /// How much recent audio is retained to cut the oldest utterance the
  /// detector might still be holding out of it. An utterance longer than
  /// [maxSpeechDuration] makes the buffer grow ([PreRollBuffer.add]).
  double get retentionSeconds => maxSpeechDuration + lookBackDuration;
}

/// A rolling window of recent audio as captured, addressed by absolute sample
/// position.
///
/// Exists so a completed VAD segment can be cut out of the audio the detector
/// did not hear a raised copy of, and widened backwards into what preceded it.
/// Pure, so the arithmetic that decides *which* samples are taken is testable
/// without a model.
class PreRollBuffer {
  PreRollBuffer({required this.capacity});

  /// Samples retained at least. Sized from [VadTuning.retentionSeconds]: a
  /// segment normally closes within `maxSpeechDuration` of its start, and the
  /// pre-roll reaches back further still.
  final int capacity;

  Float32List _ring = Float32List(0);
  int _writePosition = 0;

  /// Absolute position of the next sample to be written.
  int get position => _writePosition;

  void reset() {
    _writePosition = 0;
    _overwrittenBefore = 0;
    _ring = Float32List(capacity);
  }

  /// Appends [samples].
  ///
  /// Audio from [keepFrom] on is never overwritten: the buffer doubles
  /// instead, and stays that size until [reset]. `maxSpeechDuration` is not a
  /// hard cap, real meetings gave utterances of up to 131 s, and an utterance
  /// whose start is gone has lost its words. sherpa's own buffer holds the
  /// same utterance and doubles in the same way, so this is never much longer
  /// than that one: 8 MB for those 131 s.
  void add(Float32List samples, {int? keepFrom}) {
    if (_ring.isEmpty) _ring = Float32List(capacity);
    if (keepFrom != null) {
      _growTo(_writePosition + samples.length - keepFrom);
    }
    for (var i = 0; i < samples.length; i++) {
      _ring[(_writePosition + i) % _ring.length] = samples[i];
    }
    _writePosition += samples.length;
  }

  void _growTo(int length) {
    var size = _ring.length;
    while (size < length) {
      size *= 2;
    }
    if (size == _ring.length) return;
    final held = before(_writePosition, _ring.length);
    final grown = Float32List(size);
    for (var i = 0; i < held.length; i++) {
      grown[(_writePosition - held.length + i) % size] = held[i];
    }
    _ring = grown;
    _overwrittenBefore = _writePosition - held.length;
  }

  /// Where the audio carried into a grown ring began. The room before it was
  /// never written.
  int _overwrittenBefore = 0;

  /// The [count] samples ending at absolute position [end], or fewer if that
  /// far back has already been overwritten or never existed.
  Float32List before(int end, int count) {
    if (_ring.isEmpty || count <= 0) return Float32List(0);

    final oldest = math.max(_writePosition - _ring.length, _overwrittenBefore);
    final from = (end - count).clamp(oldest, _writePosition);
    final length = end - from;
    if (length <= 0) return Float32List(0);

    final out = Float32List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _ring[(from + i) % _ring.length];
    }
    return out;
  }
}

/// Tracks where the recording is, in samples, across feeds and gaps.
///
/// The VAD reports segment starts relative to its own accumulated stream, which
/// is *not* the recording timeline: a gap advances wall-clock without any
/// samples passing through the detector. This keeps the two reconciled so a
/// transcript never claims speech happened during a phone call.
class VadTimeline {
  VadTimeline({this.sampleRate = 16000});

  final int sampleRate;

  /// Samples handed to the VAD since the recording began.
  int _samplesFed = 0;

  /// Milliseconds of timeline that passed without samples — interruptions.
  int _gapMs = 0;

  /// Offset applied to VAD-reported sample positions, so they keep meaning the
  /// right instant after a gap.
  int _vadOriginMs = 0;

  /// Total elapsed recording time, gaps included.
  Duration get elapsed =>
      Duration(milliseconds: _samplesToMs(_samplesFed) + _gapMs);

  Duration get audioFed => Duration(milliseconds: _samplesToMs(_samplesFed));

  Duration get totalGap => Duration(milliseconds: _gapMs);

  void reset() {
    _samplesFed = 0;
    _gapMs = 0;
    _vadOriginMs = 0;
  }

  void onSamples(int count) => _samplesFed += count;

  /// Records an interruption of [duration] and returns the gap's span on the
  /// timeline.
  (int startMs, int endMs) onGap(Duration duration) {
    final startMs = elapsed.inMilliseconds;
    _gapMs += duration.inMilliseconds;
    final endMs = elapsed.inMilliseconds;

    // The VAD is reset across a gap, so its sample counter restarts from zero
    // while the timeline does not. Everything it reports from here is offset
    // by where we actually are.
    _vadOriginMs = endMs;
    _vadSamplesConsumed = _samplesFed;
    return (startMs, endMs);
  }

  /// Samples already fed at the moment the current VAD epoch started.
  int _vadSamplesConsumed = 0;

  /// Converts a VAD-reported sample position into a timeline millisecond.
  int timelineMsOf(int vadSamplePosition) =>
      _vadOriginMs + _samplesToMs(vadSamplePosition);

  /// True when [vadSamplePosition] is inside the current epoch — a sanity
  /// guard against a stale segment arriving after a reset.
  bool isCurrentEpoch(int vadSamplePosition) =>
      _vadOriginMs + _samplesToMs(vadSamplePosition) <=
      elapsed.inMilliseconds + 1000;

  int _samplesToMs(int samples) => samples * 1000 ~/ sampleRate;

  /// Samples fed since the current VAD epoch began.
  int get samplesThisEpoch => _samplesFed - _vadSamplesConsumed;
}

/// One stretch of speech on its way to the recogniser.
class SpeechSpan {
  const SpeechSpan({
    required this.start,
    required this.samples,
    required this.startMs,
  });

  /// Where the first sample sits in the [PreRollBuffer], so the audio between
  /// two spans can be fetched.
  final int start;

  final Float32List samples;

  /// Where it starts on the recording's timeline.
  final int startMs;

  int get end => start + samples.length;
}

/// [span] in pieces no longer than [VadTuning.maxSpanDuration], or [span]
/// itself when it already fits.
///
/// Each cut is made in the middle of the quietest 200 ms of the last
/// [VadTuning.spanCutWindow] seconds before the cap, where it is least likely
/// to go through a word. The pieces follow each other sample for sample: a
/// cut adds no pre-roll and drops nothing. None is shorter than
/// [VadTuning.minDecodeDuration], which moves the last cut earlier when the
/// span is only a little too long.
///
/// Give it the audio as captured. The detector's copy has a gain that moves,
/// and its quietest moment may only be where that gain was low.
List<SpeechSpan> cappedSpans(SpeechSpan span, VadTuning tuning) {
  final length = span.samples.length;
  final cap = tuning.maxSpanSamples;
  final window = (VadTuning.spanCutWindow * 16000).round();
  final pieces = <SpeechSpan>[];
  var from = 0;
  while (length - from > cap) {
    final latest = math.min(from + cap, length - tuning.minDecodeSamples);
    final cut = _quietest(span.samples, from + cap - window, latest);
    pieces.add(_piece(span, from, cut));
    from = cut;
  }
  if (from == 0) return [span];
  return pieces..add(_piece(span, from, length));
}

SpeechSpan _piece(SpeechSpan span, int from, int to) => SpeechSpan(
  start: span.start + from,
  samples: Float32List.sublistView(span.samples, from, to),
  startMs: span.startMs + from * 1000 ~/ 16000,
);

/// The middle of the quietest 200 ms between [from] and [to], in steps of
/// 10 ms. The latest of equals, because a longer piece has more context.
int _quietest(Float32List samples, int from, int to) {
  const step = 160;
  const steps = 20;
  final energies = [
    for (var at = from; at + step <= to; at += step)
      Float32List.sublistView(
        samples,
        at,
        at + step,
      ).fold<double>(0, (sum, sample) => sum + sample * sample),
  ];
  var best = 0;
  var least = double.infinity;
  for (var i = 0; i + steps <= energies.length; i++) {
    final energy = energies
        .getRange(i, i + steps)
        .fold<double>(0, (sum, value) => sum + value);
    if (energy <= least) {
      least = energy;
      best = i;
    }
  }
  return from + (best + steps ~/ 2) * step;
}

/// Holds back short segments so they are decoded together with the next one.
///
/// Pure: it decides *which* audio goes to the recogniser together, and the
/// engine fetches the audio between two spans from the ring, so every rule
/// here is testable without a model (`docs/eng/13-capture-quality-plan.md`
/// §3).
///
/// Only a short segment is ever held, and only forwards: holding every segment
/// for a possible join would delay every line of the live transcript by one
/// utterance.
class SegmentJoiner {
  SegmentJoiner({
    required this.minDecodeSamples,
    required this.maxJoinGapSamples,
    required this.maxJoinedSamples,
  });

  factory SegmentJoiner.fromTuning(VadTuning tuning) => SegmentJoiner(
    minDecodeSamples: tuning.minDecodeSamples,
    maxJoinGapSamples: tuning.maxJoinGapSamples,
    maxJoinedSamples: tuning.maxJoinedSamples,
  );

  final int minDecodeSamples;
  final int maxJoinGapSamples;
  final int maxJoinedSamples;

  SpeechSpan? _held;

  bool get isHolding => _held != null;

  /// A segment the VAD has closed. Returns what is ready to decode, in order:
  /// nothing, the held segment, this one, or the two joined.
  ///
  /// [between] supplies the audio from one ring position to another — the
  /// silence between two spans. It may return less than asked for if the ring
  /// no longer holds it; the gap is then filled with zeros, which is what the
  /// VAD said it was.
  List<SpeechSpan> offer(
    SpeechSpan span, {
    required Float32List Function(int from, int to) between,
  }) {
    final ready = <SpeechSpan>[];
    var next = span;

    final held = _held;
    if (held != null) {
      _held = null;
      final joined = _join(held, next, between);
      if (joined != null) {
        next = joined;
      } else {
        ready.add(held);
      }
    }

    if (next.samples.length < minDecodeSamples) {
      _held = next;
    } else {
      ready.add(next);
    }
    return ready;
  }

  /// Releases a held segment once nothing can be joined to it any more: the
  /// ring has moved past the join window and no speech is under way.
  ///
  /// While the VAD is mid-utterance the segment stays held, because that
  /// utterance may be the one it joins. If it turns out to have started too
  /// late, [offer] decodes the two separately.
  List<SpeechSpan> expire({required int position, required bool speaking}) {
    final held = _held;
    if (held == null || speaking) return const [];
    if (position - held.end <= maxJoinGapSamples) return const [];
    _held = null;
    return [held];
  }

  /// Everything still held, for the end of a recording or an interruption —
  /// words either side of a gap never land in the same segment.
  List<SpeechSpan> flush() {
    final held = _held;
    _held = null;
    return held == null ? const [] : [held];
  }

  void reset() => _held = null;

  SpeechSpan? _join(
    SpeechSpan first,
    SpeechSpan second,
    Float32List Function(int from, int to) between,
  ) {
    final gap = second.start - first.end;
    if (gap > maxJoinGapSamples) return null;

    // A negative gap is the second span's pre-roll reaching back into the
    // first. Those samples are already in the first, so they are dropped from
    // the second rather than heard twice.
    final overlap = gap < 0 ? -gap : 0;
    if (overlap >= second.samples.length) return null;
    final gapLength = gap > 0 ? gap : 0;
    final length =
        first.samples.length + gapLength + second.samples.length - overlap;
    if (length > maxJoinedSamples) return null;

    final out = Float32List(length)..setAll(0, first.samples);
    var at = first.samples.length;
    if (gapLength > 0) {
      final fill = between(first.end, second.start);
      // Right-aligned: if the ring lost the oldest part of the gap, the
      // missing samples are the ones furthest from the second span.
      final take = fill.length < gapLength ? fill.length : gapLength;
      out.setRange(
        at + gapLength - take,
        at + gapLength,
        fill,
        fill.length - take,
      );
      at += gapLength;
    }
    out.setRange(at, length, second.samples, overlap);

    return SpeechSpan(start: first.start, samples: out, startMs: first.startMs);
  }
}
