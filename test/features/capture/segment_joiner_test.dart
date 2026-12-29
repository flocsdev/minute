/// Short segments are decoded with the next one, never with audio from the
/// wrong place, and never across an interruption.
///
/// The joiner decides what the recogniser hears together; the engine only
/// fetches samples. Every rule that changes a transcript is here, without a
/// model.
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/capture/asr/vad_segmenter.dart';

/// A span whose samples all carry [value], so where each sample came from
/// is readable in the joined result.
SpeechSpan span(int start, int length, {double value = 1, int? startMs}) =>
    SpeechSpan(
      start: start,
      samples: Float32List(length)..fillRange(0, length, value),
      startMs: startMs ?? start ~/ 16,
    );

/// The ring, as the joiner sees it: the audio between two positions, here
/// all 0.5 so the gap is identifiable.
Float32List gapAudio(int from, int to) =>
    Float32List(to - from)..fillRange(0, to - from, 0.5);

void main() {
  const tuning = VadTuning();
  late SegmentJoiner joiner;

  setUp(() => joiner = SegmentJoiner.fromTuning(tuning));

  test('the defaults hold back under 1.5 s and join across up to 1 s', () {
    expect(tuning.minDecodeSamples, 24000);
    expect(tuning.maxJoinGapSamples, 16000);
    // A join may never be longer than what the VAD could hand over itself.
    expect(
      tuning.maxJoinedSamples,
      lessThanOrEqualTo(
        ((tuning.maxSpeechDuration + tuning.preRollDuration) * 16000).round(),
      ),
    );
  });

  test('a long segment goes straight through', () {
    final ready = joiner.offer(span(0, 32000), between: gapAudio);
    expect(ready, hasLength(1));
    expect(joiner.isHolding, isFalse);
  });

  test('a short segment is held, then decoded with the next, gap included', () {
    expect(joiner.offer(span(0, 8000), between: gapAudio), isEmpty);
    expect(joiner.isHolding, isTrue);

    final ready = joiner.offer(span(12000, 32000, value: 2), between: gapAudio);
    expect(ready, hasLength(1));
    final joined = ready.single;

    expect(joined.start, 0);
    expect(joined.startMs, 0, reason: 'the turn starts where the first did');
    expect(joined.samples.length, 8000 + 4000 + 32000);
    expect(joined.samples[0], 1);
    expect(joined.samples[8000], 0.5, reason: 'the real gap audio');
    expect(joined.samples[11999], 0.5);
    expect(joined.samples[12000], 2);
    expect(joiner.isHolding, isFalse);
  });

  test('two short segments in a row join and keep waiting while short', () {
    joiner.offer(span(0, 4000), between: gapAudio);
    final ready = joiner.offer(span(6000, 4000), between: gapAudio);
    // 10,000 samples is still under 1.5 s, so the pair is held as one.
    expect(ready, isEmpty);
    expect(joiner.isHolding, isTrue);
    expect(joiner.flush().single.samples.length, 10000);
  });

  test('too far apart: the held one is decoded alone, first', () {
    joiner.offer(span(0, 8000), between: gapAudio);
    final ready = joiner.offer(span(40000, 32000, value: 2), between: gapAudio);
    expect(ready, hasLength(2));
    expect(ready.first.start, 0);
    expect(ready.first.samples.length, 8000);
    expect(ready.last.start, 40000);
  });

  test('too long together: decoded separately', () {
    joiner.offer(span(0, 8000), between: gapAudio);
    final long = tuning.maxJoinedSamples - 8000;
    final ready = joiner.offer(span(9000, long), between: gapAudio);
    expect(ready, hasLength(2));
  });

  test('a pre-roll overlapping the held segment is not heard twice', () {
    joiner.offer(span(0, 8000), between: gapAudio);
    // Starts 1,000 samples before the held one ended.
    final ready = joiner.offer(span(7000, 30000, value: 2), between: gapAudio);
    final joined = ready.single;
    expect(joined.samples.length, 8000 + 30000 - 1000);
    expect(joined.samples[7999], 1);
    expect(joined.samples[8000], 2);
  });

  test('gap audio the ring has lost is silence, on the oldest side', () {
    joiner.offer(span(0, 8000), between: gapAudio);
    final ready = joiner.offer(
      span(12000, 32000, value: 2),
      // Only the newest 1,000 of the 4,000 gap samples survive.
      between: (from, to) => Float32List(1000)..fillRange(0, 1000, 0.5),
    );
    final joined = ready.single;
    expect(joined.samples[8000], 0, reason: 'lost: silence');
    expect(joined.samples[10999], 0);
    expect(joined.samples[11000], 0.5, reason: 'kept: next to the speech');
    expect(joined.samples[12000], 2);
  });

  group('expire', () {
    test('releases a held segment once nothing can join it', () {
      joiner.offer(span(0, 8000), between: gapAudio);
      expect(joiner.expire(position: 8000 + 16000, speaking: false), isEmpty);
      final ready = joiner.expire(position: 8000 + 16001, speaking: false);
      expect(ready.single.samples.length, 8000);
      expect(joiner.isHolding, isFalse);
    });

    test('keeps holding while someone is speaking — that may be the join', () {
      joiner.offer(span(0, 8000), between: gapAudio);
      expect(joiner.expire(position: 100000, speaking: true), isEmpty);
      expect(joiner.isHolding, isTrue);
    });
  });

  test('flush hands over what is held, for a gap or the end', () {
    joiner.offer(span(0, 8000), between: gapAudio);
    expect(joiner.flush(), hasLength(1));
    expect(joiner.flush(), isEmpty);
  });
}
