/// A recording's chunks laid back on the transcript's timeline.
///
/// The property that matters: a turn at 00:42:10 is the segment at 00:42:10,
/// which only holds if every interruption comes back as silence of its real
/// length in the right place.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/export/audio_export.dart';
import 'package:minute/features/speakers/embedded_audio.dart';
import 'package:minute/features/speakers/recording_timeline.dart';

void main() {
  /// Chunks of known values, so positions can be read back from samples.
  ChunkSamples Function(String) reader(Map<String, List<double>> chunks) =>
      (path) =>
          (samples: Float32List.fromList(chunks[path]!), sampleRate: 16000);

  test('chunks are joined in order', () {
    final out = assembleTimeline(
      chunkPaths: ['a', 'b'],
      silences: const [],
      read: reader({
        'a': [1, 2],
        'b': [3, 4, 5],
      }),
    );
    expect(out, [1, 2, 3, 4, 5]);
  });

  test('a gap goes back where it was, including across a chunk boundary', () {
    final out = assembleTimeline(
      chunkPaths: ['a', 'b'],
      silences: const [
        SilenceInsert(atSample: 1, samples: 2),
        // Exactly at the boundary between the chunks.
        SilenceInsert(atSample: 3, samples: 1),
      ],
      read: reader({
        'a': [1, 2, 3],
        'b': [4, 5],
      }),
    );
    expect(out, [1, 0, 0, 2, 3, 0, 4, 5]);
  });

  test('a recording that ended in an interruption keeps the trailing gap', () {
    final out = assembleTimeline(
      chunkPaths: ['a'],
      silences: const [SilenceInsert(atSample: 2, samples: 3)],
      read: reader({
        'a': [1, 2],
      }),
    );
    expect(out, [1, 2, 0, 0, 0]);
  });

  test('a chunk at the wrong rate is refused, not read as nonsense', () {
    expect(
      () => assembleTimeline(
        chunkPaths: ['a'],
        silences: const [],
        read: (_) => (samples: Float32List(4), sampleRate: 48000),
      ),
      throwsFormatException,
    );
  });

  test('spans are cut by time and clamped to the audio', () {
    final timeline = Float32List.fromList(
      List.generate(32000, (i) => i.toDouble()),
    );
    final span = spanOf(
      timeline,
      const Duration(milliseconds: 500),
      const Duration(seconds: 1),
    );
    expect(span.first, 8000);
    expect(span.length, 8000);
    expect(
      spanOf(
        timeline,
        const Duration(seconds: 1),
        const Duration(minutes: 1),
      ).length,
      16000,
    );
  });

  test('a long span is embedded from its middle', () {
    final samples = Float32List(16000 * 60);
    expect(middleOf(samples, 20).length, 16000 * 20);
    expect(middleOf(Float32List(100), 20).length, 100);
  });

  test(
    'a missing chunk is a full chunk of silence, so later turns stay put',
    () {
      final out = assembleTimeline(
        chunkPaths: ['a', null, 'c'],
        silences: const [],
        read: reader({
          'a': List.filled(30 * 16000, 1),
          'c': [3, 3],
        }),
      );
      expect(out.length, 60 * 16000 + 2);
      expect(out[30 * 16000 - 1], 1);
      expect(out[30 * 16000], 0);
      expect(out[60 * 16000], 3, reason: 'chunk c starts at 1:00, not 0:30');
    },
  );

  test('keptChunks names the holes the OS left', () async {
    final dir = await Directory.systemTemp.createTemp('kept');
    addTearDown(() => dir.delete(recursive: true));
    for (final i in [0, 2, 3]) {
      File(
        '${dir.path}/chunk_${'$i'.padLeft(5, '0')}.wav',
      ).writeAsBytesSync([0, 0, 0, 0]);
    }
    final kept = await keptChunks(dir.path);
    expect(kept.paths, hasLength(4));
    expect(kept.paths[1], isNull);
    expect(kept.missing, 1);
  });
}
