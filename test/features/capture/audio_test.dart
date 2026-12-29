import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/capture/asr/chunk_pipeline.dart';
import 'package:minute/features/capture/asr/vad_segmenter.dart';
import 'package:minute/features/capture/audio/pcm.dart';
import 'package:minute/features/capture/audio/resampler.dart';

void main() {
  group('pcm16ToFloat32', () {
    Uint8List le16(List<int> values) {
      final bytes = Uint8List(values.length * 2);
      final view = ByteData.view(bytes.buffer);
      for (var i = 0; i < values.length; i++) {
        view.setInt16(i * 2, values[i], Endian.little);
      }
      return bytes;
    }

    test('maps the int16 range into [-1, 1)', () {
      final out = pcm16ToFloat32(le16([0, 32767, -32768, 16384, -16384]));
      expect(out[0], 0.0);
      expect(out[1], closeTo(0.99997, 0.0001));
      expect(out[2], -1.0);
      expect(out[3], 0.5);
      expect(out[4], -0.5);
    });

    test('reads little-endian regardless of host', () {
      // 0x0100 little-endian is 1, not 256.
      expect(pcm16ToFloat32(Uint8List.fromList([1, 0]))[0],
          closeTo(1 / 32768.0, 1e-9));
    });

    test('a trailing odd byte is dropped', () {
      expect(pcm16ToFloat32(Uint8List.fromList([0, 0, 7])).length, 1);
    });

    test('an empty buffer produces no samples', () {
      expect(pcm16ToFloat32(Uint8List(0)), isEmpty);
    });

    test('an unaligned view decodes rather than throwing', () {
      // buffer.asInt16List on an odd offset throws RangeError. A platform
      // channel is under no obligation to hand back an aligned view.
      final source = le16([100, -100, 200]);
      final padded = Uint8List(source.lengthInBytes + 1)
        ..setRange(1, source.lengthInBytes + 1, source);
      final unaligned =
          Uint8List.view(padded.buffer, 1, source.lengthInBytes);

      expect(unaligned.offsetInBytes.isOdd, isTrue);
      expect(pcm16ToFloat32(unaligned), pcm16ToFloat32(source));
    });

    test('a 4096-byte buffer yields 2048 samples', () {
      // streamBufferSize: 4096 is ~128 ms at 16 kHz mono s16.
      expect(pcm16ToFloat32(Uint8List(4096)).length, 2048);
    });
  });

  group('peakAmplitude', () {
    test('is zero for silence and one for a full-scale sample', () {
      expect(peakAmplitude(Float32List(128)), 0.0);
      expect(
        peakAmplitude(Float32List.fromList([0.1, -1.0, 0.3])),
        1.0,
      );
    });
  });

  group('Resampler', () {
    /// A sine at [hz] sampled at [rate], [n] samples long.
    Float32List tone(double hz, int rate, int n, {double phase = 0}) =>
        Float32List.fromList(
          List<double>.generate(
            n,
            (i) => sin(2 * pi * hz * (i / rate) + phase),
          ),
        );

    test('is an identity operation when the rates match', () {
      final r = Resampler(inputRate: 16000);
      expect(r.isActive, isFalse);

      final input = tone(440, 16000, 512);
      expect(identical(r.process(input), input), isTrue,
          reason: 'the identity path must not copy');
    });

    /// The band-limiting kernel is centred on the read position and reaches
    /// half its length ahead, so each call holds back that much lookahead and
    /// emits it on the next one. Only the final half-kernel of a whole stream
    /// is never emitted, which is under a millisecond.
    double expectedCount(int inputSamples, int inputRate) {
      final ratio = inputRate / 16000;
      return inputSamples / ratio - 32 / ratio;
    }

    test('48 kHz in yields one third as many samples', () {
      final r = Resampler(inputRate: 48000);
      expect(r.isActive, isTrue);

      final out = r.process(tone(440, 48000, 4800));
      expect(out.length, closeTo(expectedCount(4800, 48000), 2));
    });

    test('44.1 kHz in yields the right count for a non-integer ratio', () {
      final r = Resampler(inputRate: 44100);
      final out = r.process(tone(440, 44100, 44100));
      expect(out.length, closeTo(expectedCount(44100, 44100), 2));
    });

    test('8 kHz in upsamples', () {
      final r = Resampler(inputRate: 8000);
      final out = r.process(tone(440, 8000, 8000));
      expect(out.length, closeTo(expectedCount(8000, 8000), 2));
    });

    test('lookahead is held back, not lost', () {
      // Feed the same total in two calls; the second call emits what the
      // first held back, so nothing is dropped at a buffer boundary.
      final oneCall = Resampler(inputRate: 48000).process(tone(440, 48000, 9600));

      final split = Resampler(inputRate: 48000);
      final first = split.process(tone(440, 48000, 4800));
      final second = split.process(tone(440, 48000, 4800, phase: 2 * pi * 440 * 4800 / 48000));

      expect(first.length + second.length, oneCall.length);
    });

    /// Amplitude of [out] at [hz], by projection onto a complex exponential.
    double magnitudeAt(List<double> out, double hz, int rate) {
      var re = 0.0;
      var im = 0.0;
      for (var i = 0; i < out.length; i++) {
        final a = 2 * pi * hz * i / rate;
        re += out[i] * cos(a);
        im += out[i] * sin(a);
      }
      return 2 * sqrt(re * re + im * im) / out.length;
    }

    test('a speech-band tone survives 48k→16k at full amplitude', () {
      final out = Resampler(inputRate: 48000).process(tone(1000, 48000, 48000));
      // Skip the filter's startup transient: the kernel spans 64 input
      // samples, so the first handful of outputs see zeroed history.
      final settled = out.sublist(32);
      expect(magnitudeAt(settled, 1000, 16000), closeTo(1.0, 0.02));
    });

    test('content above the output Nyquist is rejected, not folded in', () {
      // Without a band-limiting filter this is where the pipeline quietly
      // breaks. 48000/16000 is exactly 3, so linear interpolation degenerates
      // to raw decimation: every one of these tones came back at unity gain,
      // aliased into the speech band, feeding SenseVoice full-amplitude junk.
      const cases = <(double, double)>[
        (9000, 7000), // the awkward one: lands just inside the band
        (10000, 6000),
        (12000, 4000),
        (15000, 1000),
        (20000, 4000),
      ];

      for (final (input, alias) in cases) {
        final out = Resampler(inputRate: 48000).process(tone(input, 48000, 48000));
        final settled = out.sublist(32);
        expect(
          magnitudeAt(settled, alias, 16000),
          lessThan(0.02),
          reason: '${input.toStringAsFixed(0)} Hz must not alias to '
              '${alias.toStringAsFixed(0)} Hz',
        );
      }
    });

    test('the passband is flat across the speech range', () {
      // Including 6 kHz: fricative energy lives up there, and an early
      // rolloff would quietly cost /s/ and /sh/ on the resampled path.
      for (final hz in [200.0, 1000.0, 3000.0, 5000.0, 6000.0]) {
        final out = Resampler(inputRate: 48000).process(tone(hz, 48000, 48000));
        expect(
          magnitudeAt(out.sublist(32), hz, 16000),
          closeTo(1.0, 0.02),
          reason: '${hz.toStringAsFixed(0)} Hz',
        );
      }
    });

    test('a 44.1 kHz source is band-limited too', () {
      // The non-integer ratio means linear interpolation does filter a little
      // here — but nowhere near enough.
      final out = Resampler(inputRate: 44100).process(tone(14000, 44100, 44100));
      expect(magnitudeAt(out.sublist(32), 2000, 16000), lessThan(0.05));
    });

    test('streaming in small buffers matches one large buffer', () {
      // The carried position and previous sample are what make this true. A
      // resampler reset per buffer injects a click every 128 ms.
      final source = tone(440, 48000, 48000);

      final oneShot = Resampler(inputRate: 48000).process(source);

      final streaming = Resampler(inputRate: 48000);
      final collected = <double>[];
      for (var i = 0; i < source.length; i += 2048) {
        final end = min(i + 2048, source.length);
        collected.addAll(streaming.process(source.sublist(i, end)));
      }

      expect(collected.length, closeTo(oneShot.length, 2));
      for (var i = 0; i < min(collected.length, oneShot.length); i++) {
        expect(collected[i], closeTo(oneShot[i], 1e-5), reason: 'sample $i');
      }
    });

    test('there is no discontinuity at buffer boundaries', () {
      final source = tone(200, 48000, 48000);
      final r = Resampler(inputRate: 48000);
      final collected = <double>[];
      for (var i = 0; i < source.length; i += 999) {
        final end = min(i + 999, source.length);
        collected.addAll(r.process(source.sublist(i, end)));
      }

      // At 200 Hz and 16 kHz the largest legitimate step between adjacent
      // samples is well under 0.1. A boundary click would blow past it.
      for (var i = 1; i < collected.length; i++) {
        expect((collected[i] - collected[i - 1]).abs(), lessThan(0.15),
            reason: 'step at $i');
      }
    });

    test('switching rate mid-stream keeps producing output', () {
      // A Bluetooth headset connecting mid-session is the ordinary case, and
      // setOnConfigChanged can fire after the first buffers have arrived.
      final r = Resampler(inputRate: 16000);
      expect(r.process(tone(440, 16000, 1600)).length, 1600);

      r.setInputRate(48000);
      expect(r.isActive, isTrue);
      expect(r.process(tone(440, 48000, 4800)).length,
          closeTo(expectedCount(4800, 48000), 2));

      r.setInputRate(16000);
      expect(r.isActive, isFalse);
      expect(r.process(tone(440, 16000, 1600)).length, 1600);
    });

    test('setting the same rate is a no-op', () {
      final r = Resampler(inputRate: 48000);
      r.process(tone(440, 48000, 4800));
      r.setInputRate(48000);
      expect(r.inputRate, 48000);
    });

    test('an empty buffer produces no output', () {
      expect(Resampler(inputRate: 48000).process(Float32List(0)), isEmpty);
    });

    test('the returned list owns its whole buffer', () {
      // Downstream transfers samples across isolates through .buffer; a view
      // over an over-allocated list would carry the slack with it.
      final out = Resampler(inputRate: 48000).process(tone(440, 48000, 4801));
      expect(out.buffer.lengthInBytes, out.lengthInBytes);
    });
  });


  /// Replay slicing, which is the difference between a deferred transcript and
  /// an empty one.
  ///
  /// The engine was originally handed a whole 30-second chunk per `feed`. That
  /// is not the live path in a different shape: it overruns the pre-roll ring
  /// (~22 s) so a single call overwrites its own start, and it fills the
  /// detector's 30-second buffer before anything drains it. Both failures are
  /// silent, and both look like a recogniser that heard one or two words.
  group('replaySlices', () {
    test('cuts into buffers the size a microphone would deliver', () {
      final slices = replaySlices(Float32List(16000 * 30), 2048).toList();

      expect(slices.length, (16000 * 30 / 2048).ceil());
      for (final slice in slices.take(slices.length - 1)) {
        expect(slice.length, 2048);
      }
    });

    test('no slice is ever larger than the pre-roll ring can hold', () {
      // The property that actually matters, tied to the tuning it depends on
      // rather than to the literal 2048 — if `retentionSeconds` ever shrinks
      // below one slice, this is what says so.
      const tuning = VadTuning();
      final capacity = (tuning.retentionSeconds * 16000).round();

      for (final slice in replaySlices(Float32List(16000 * 30), 2048)) {
        expect(slice.length, lessThan(capacity));
      }
    });

    test('preserves every sample, in order', () {
      final source = Float32List.fromList([
        for (var i = 0; i < 5000; i++) i.toDouble(),
      ]);

      final rejoined = <double>[
        for (final slice in replaySlices(source, 2048)) ...slice,
      ];

      expect(rejoined, source.toList());
    });

    test('the trailing partial slice is kept, not dropped', () {
      // 5000 is not a multiple of 2048. Dropping the remainder would lose the
      // last fraction of a second of every chunk in the recording.
      expect(
        replaySlices(Float32List(5000), 2048).map((s) => s.length),
        [2048, 2048, 904],
      );
    });

    test('empty audio yields nothing rather than an empty slice', () {
      expect(replaySlices(Float32List(0), 2048), isEmpty);
    });
  });

  group('ChunkPipeline', () {
    Float32List ramp(int n, {int from = 0}) =>
        Float32List.fromList(List<double>.generate(n, (i) => (from + i) * 1.0));

    test('a 30 s chunk is 480,000 samples at 16 kHz', () {
      expect(ChunkPipeline().samplesPerChunk, 480000);
    });

    test('emits nothing until a full chunk is available', () {
      final p = ChunkPipeline();
      expect(p.add(ramp(479999)), isEmpty);
      expect(p.bufferedSamples, 479999);
    });

    test('cuts exactly at the boundary', () {
      final p = ChunkPipeline();
      final chunks = p.add(ramp(480000));
      expect(chunks, hasLength(1));
      expect(chunks.single.index, 0);
      expect(chunks.single.startSample, 0);
      expect(chunks.single.samples.length, 480000);
      expect(p.bufferedSamples, 0);
    });

    test('chunk n starts at n × 30 s worth of samples', () {
      final p = ChunkPipeline();
      final chunks = p.add(ramp(480000 * 3));
      expect(chunks.map((c) => c.index), [0, 1, 2]);
      expect(chunks.map((c) => c.startSample), [0, 480000, 960000]);
      expect(chunks.map((c) => c.start.inSeconds), [0, 30, 60]);
    });

    test('chunks do not overlap and lose no samples', () {
      const total = 480000 * 2;
      final p = ChunkPipeline();
      final chunks = <AudioChunk>[];
      for (var i = 0; i < total; i += 2048) {
        chunks.addAll(p.add(ramp(min(2048, total - i), from: i)));
      }
      final tail = p.finish();

      final reassembled = <double>[
        for (final c in chunks) ...c.samples,
        if (tail != null) ...tail.samples,
      ];
      expect(reassembled.length, 480000 * 2);
      for (var i = 0; i < reassembled.length; i += 4096) {
        expect(reassembled[i], i * 1.0, reason: 'sample $i');
      }
    });

    test('a WAV chunk is about 960 KB', () {
      final p = ChunkPipeline();
      final chunk = p.add(ramp(480000)).single;
      expect(chunk.expectedWavBytes, 960044);
      expect(chunk.expectedWavBytes / 1024, closeTo(937.5, 1));
    });

    test('file names sort in timeline order', () {
      final p = ChunkPipeline();
      final chunks = p.add(ramp(480000 * 2));
      expect(chunks.map((c) => c.fileName),
          ['chunk_00000.wav', 'chunk_00001.wav']);

      final names = ['chunk_00010.wav', 'chunk_00002.wav']..sort();
      expect(names.first, 'chunk_00002.wav');
    });

    test('finish returns the trailing partial chunk with its real duration',
        () {
      final p = ChunkPipeline();
      p.add(ramp(480000 + 16000));
      final tail = p.finish();

      expect(tail, isNotNull);
      expect(tail!.index, 1);
      expect(tail.startSample, 480000);
      expect(tail.samples.length, 16000);
      expect(tail.duration, const Duration(seconds: 1));
      expect(tail.start, const Duration(seconds: 30));
      expect(tail.end, const Duration(seconds: 31));
    });

    test('finish on a boundary returns nothing', () {
      final p = ChunkPipeline()..add(ramp(480000));
      expect(p.finish(), isNull);
    });

    test('finish resets, so the pipeline serves the next recording', () {
      final p = ChunkPipeline()..add(ramp(480000 + 100));
      p.finish();

      expect(p.chunksEmitted, 0);
      expect(p.bufferedSamples, 0);
      final chunks = p.add(ramp(480000));
      expect(chunks.single.index, 0);
      expect(chunks.single.startSample, 0);
    });

    test('adding an empty buffer changes nothing', () {
      final p = ChunkPipeline();
      expect(p.add(Float32List(0)), isEmpty);
      expect(p.bufferedSamples, 0);
    });

    test('a ten-minute recording holds at most one chunk in memory', () {
      // If this climbs, the chunking is not working and a long meeting will be
      // killed by the OS.
      final p = ChunkPipeline();
      for (var i = 0; i < 16000 * 600; i += 2048) {
        p.add(ramp(2048, from: i));
        expect(p.bufferedSamples, lessThan(p.samplesPerChunk + 2048));
      }
    });
  });
}
