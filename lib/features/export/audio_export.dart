/// A recording's audio, as one ordinary file.
///
/// The app keeps audio as thirty-second chunk WAVs, which is right for
/// transcription and wrong for anyone else. This stitches them into a single
/// 16 kHz mono PCM16 WAV — lossless with respect to what is kept, readable by
/// everything, and with no encoder to depend on.
///
/// **Interruptions come back as silence of their real length.** Gap segments
/// sit on the wall-clock timeline; the chunks hold only the audio either side.
/// Putting the hole back is what makes `00:42:10` in the transcript — and in
/// the exported Markdown — the same moment in this file. A silent splice would
/// be the thing `markdown_export.dart` already refuses to do, and the strip
/// draws silence to scale for the same reason (`docs/eng/10-import-export.md`).
///
/// Pure Dart and `dart:io`, no Flutter: [stitchWav] runs inside `Isolate.run`.
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../capture/audio/wav.dart';
import '../library/recording.dart';

/// Silence to put back: [samples] long, before audio sample [atSample].
class SilenceInsert {
  const SilenceInsert({required this.atSample, required this.samples});

  /// A position in the stitched chunk audio, not on the wall clock.
  final int atSample;
  final int samples;

  @override
  bool operator ==(Object other) =>
      other is SilenceInsert &&
      other.atSample == atSample &&
      other.samples == samples;

  @override
  int get hashCode => Object.hash(atSample, samples);

  @override
  String toString() => 'SilenceInsert($atSample, $samples)';
}

/// Where the gaps fall in the audio, from the transcript's gap segments.
///
/// A gap's start is on the wall clock, which already includes every earlier
/// gap. Its position in the audio is that start less the gaps before it —
/// true for live recordings and deferred replays alike, because both shift the
/// timeline by exactly the gap they insert.
List<SilenceInsert> silenceFor(
  List<TranscriptSegment> segments, {
  int sampleRate = 16000,
}) {
  final gaps = segments.where((s) => s.isGap).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  final inserts = <SilenceInsert>[];
  var shifted = Duration.zero;
  for (final gap in gaps) {
    final length = gap.end - gap.start;
    if (length <= Duration.zero) continue;
    final at = gap.start - shifted;
    inserts.add(
      SilenceInsert(
        atSample: math.max(0, _samples(at, sampleRate)),
        samples: _samples(length, sampleRate),
      ),
    );
    shifted += length;
  }
  return inserts;
}

int _samples(Duration d, int rate) => d.inMicroseconds * rate ~/ 1000000;

/// A recording's chunk WAVs in timeline order — the zero-padded names sort
/// that way. Empty when the directory is gone.
Future<List<File>> chunkFilesIn(Directory dir) async {
  if (!dir.existsSync()) return const [];
  final files = <File>[
    await for (final entry in dir.list())
      if (entry is File && entry.path.endsWith('.wav')) entry,
  ];
  files.sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
  return files;
}

/// Bytes the stitched file will occupy, for the size quoted before it exists.
int stitchedBytes({
  required int chunkDataBytes,
  required List<SilenceInsert> silences,
}) =>
    wavHeaderBytes +
    chunkDataBytes +
    silences.fold<int>(0, (sum, s) => sum + s.samples * 2);

/// What a stitch produced.
class StitchResult {
  const StitchResult({required this.bytes, required this.duration});
  final int bytes;
  final Duration duration;
}

/// Writes [chunkPaths], in order, as one WAV at [outPath], with [silences]
/// inserted. Every chunk must be 16 kHz mono PCM16 — what both chunk writers
/// produce — and anything else throws rather than being stitched into noise.
///
/// Streams: one chunk's worth of bytes in memory at a time, never the
/// recording.
Future<StitchResult> stitchWav({
  required List<String> chunkPaths,
  required List<SilenceInsert> silences,
  required String outPath,
  int sampleRate = 16000,
}) async {
  final layouts = <WavLayout>[];
  var dataBytes = 0;
  for (final path in chunkPaths) {
    final layout = await _layoutOf(path);
    if (!layout.isMonoPcm16 || layout.sampleRate != sampleRate) {
      throw FormatException(
        'chunk is ${layout.channels} ch ${layout.bitsPerSample}-bit '
        '${layout.sampleRate} Hz, expected mono 16-bit $sampleRate Hz',
        path,
      );
    }
    layouts.add(layout);
    dataBytes += layout.dataBytes & ~1;
  }

  final ordered = [...silences]
    ..sort((a, b) => a.atSample.compareTo(b.atSample));
  final silenceBytes = ordered.fold<int>(0, (sum, s) => sum + s.samples * 2);
  final total = dataBytes + silenceBytes;

  final sink = File(outPath).openWrite();
  var position = 0; // samples of chunk audio written so far
  var next = 0; // the next silence to place
  final zeros = Uint8List(64 * 1024);

  void writeSilence(int samples) {
    var remaining = samples * 2;
    while (remaining > 0) {
      final n = math.min(remaining, zeros.length);
      sink.add(n == zeros.length ? zeros : Uint8List(n));
      remaining -= n;
    }
  }

  try {
    sink.add(encodeWavHeader(dataBytes: total, sampleRate: sampleRate));

    for (var i = 0; i < chunkPaths.length; i++) {
      final layout = layouts[i];
      final file = await File(chunkPaths[i]).open();
      try {
        await file.setPosition(layout.dataOffset);
        final bytes = await file.read(layout.dataBytes & ~1);
        var offset = 0; // in samples, within this chunk
        final samples = bytes.length ~/ 2;
        while (offset < samples) {
          // Silence due inside this chunk splits it; anything due at or
          // before the current position goes in first.
          if (next < ordered.length &&
              ordered[next].atSample <= position + offset) {
            writeSilence(ordered[next].samples);
            next++;
            continue;
          }
          final until = next < ordered.length
              ? math.min(samples, ordered[next].atSample - position)
              : samples;
          sink.add(Uint8List.sublistView(bytes, offset * 2, until * 2));
          offset = until;
        }
        position += samples;
      } finally {
        await file.close();
      }
    }

    // Gaps after the last of the audio — a recording interrupted and then
    // stopped before it resumed — still happened.
    while (next < ordered.length) {
      writeSilence(ordered[next].samples);
      next++;
    }
    await sink.flush();
  } finally {
    await sink.close();
  }

  return StitchResult(
    bytes: wavHeaderBytes + total,
    duration: Duration(microseconds: (total ~/ 2) * 1000000 ~/ sampleRate),
  );
}

Future<WavLayout> _layoutOf(String path) async {
  final file = await File(path).open();
  try {
    final length = await file.length();
    final head = await file.read(math.min(length, 4096));
    return parseWavLayout(head, fileLength: length);
  } finally {
    await file.close();
  }
}
