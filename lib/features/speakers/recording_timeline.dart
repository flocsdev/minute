/// A recording's kept audio as one buffer, on the transcript's timeline.
///
/// Kept audio is a directory of thirty-second chunk WAVs, and the chunks hold
/// only what was heard: an interruption is a gap segment on the wall clock and
/// nothing in the files. Re-detect speakers used to hand the *directory* to
/// `readWave`, which read nothing, so it could not have worked on a single
/// recorded meeting. This assembles the chunks with each gap put back as
/// silence of its real length — the same rule `audio_export.dart` stitches by —
/// so a turn at 00:42:10 is the segment at 00:42:10.
///
/// No Flutter. [assembleTimeline] runs inside the isolate that needs the
/// samples, with the reader injected: `sherpa.readWave` there, a fake in tests.
library;

import 'dart:io';
import 'dart:typed_data';

import '../export/audio_export.dart';

/// A recording's chunk WAVs in timeline order, and their size on disk.
///
/// A chunk missing from the middle of the sequence is a null at its index,
/// not a gap closed up. Kept audio has lost chunks in the field — the
/// directory sits where the OS may reclaim files — and closing the gap would
/// slide every later turn earlier by thirty seconds a chunk, onto lines
/// somebody else said. [missing] says how many.
///
/// The size is what the scheduler is told the job will hold: a 16-bit chunk
/// becomes float samples twice its size once it is read.
Future<({List<String?> paths, int bytes, int missing})> keptChunks(
  String audioPath,
) async {
  final files = await chunkFilesIn(Directory(audioPath));
  final byIndex = <int, File>{};
  var bytes = 0;
  for (final file in files) {
    final match = _chunkName.firstMatch(file.uri.pathSegments.last);
    if (match == null) continue;
    byIndex[int.parse(match.group(1)!)] = file;
    bytes += await file.length();
  }
  if (byIndex.isEmpty) return (paths: const <String?>[], bytes: 0, missing: 0);
  final last = byIndex.keys.reduce((a, b) => a > b ? a : b);
  final paths = [for (var i = 0; i <= last; i++) byIndex[i]?.path];
  return (
    paths: paths,
    // Missing chunks are read as silence, which takes room too.
    bytes: bytes + (paths.length - byIndex.length) * _chunkBytes,
    missing: paths.length - byIndex.length,
  );
}

final RegExp _chunkName = RegExp(r'^chunk_(\d+)\.wav$');

/// Every chunk but the last is thirty seconds (`ChunkPipeline`).
const int _chunkSeconds = 30;
const int _chunkBytes = _chunkSeconds * 16000 * 2;

/// Samples and rate, as a reader returns them.
typedef ChunkSamples = ({Float32List samples, int sampleRate});

/// The chunks at [chunkPaths], in order, with [silences] inserted, and a null
/// path read as a full chunk of silence.
///
/// Throws [FormatException] when a chunk is not at [sampleRate]: the speaker
/// models are fixed-rate and wrong-rate audio produces plausible nonsense
/// rather than an error.
Float32List assembleTimeline({
  required List<String?> chunkPaths,
  required List<SilenceInsert> silences,
  required ChunkSamples Function(String path) read,
  int sampleRate = 16000,
}) {
  final chunks = <Float32List>[];
  var audio = 0;
  for (final path in chunkPaths) {
    if (path == null) {
      final silent = Float32List(_chunkSeconds * sampleRate);
      chunks.add(silent);
      audio += silent.length;
      continue;
    }
    final chunk = read(path);
    if (chunk.sampleRate != sampleRate) {
      throw FormatException(
        'chunk is ${chunk.sampleRate} Hz, expected $sampleRate Hz',
        path,
      );
    }
    chunks.add(chunk.samples);
    audio += chunk.samples.length;
  }

  final ordered = [...silences]
    ..sort((a, b) => a.atSample.compareTo(b.atSample));
  final silent = ordered.fold<int>(0, (sum, s) => sum + s.samples);
  final out = Float32List(audio + silent);

  // `atSample` is a position in the chunk audio, so silences are placed by
  // counting chunk samples written, not output samples.
  var written = 0; // chunk samples copied so far
  var cursor = 0; // position in [out]
  var next = 0;
  for (final chunk in chunks) {
    var offset = 0;
    while (offset < chunk.length) {
      while (next < ordered.length && ordered[next].atSample <= written) {
        cursor += ordered[next].samples; // already zero
        next++;
      }
      final until = next < ordered.length
          ? ordered[next].atSample - written
          : chunk.length - offset;
      final take = until < chunk.length - offset
          ? until
          : chunk.length - offset;
      out.setRange(cursor, cursor + take, chunk, offset);
      cursor += take;
      offset += take;
      written += take;
    }
  }
  // A gap at the very end — the recording ended in an interruption — is the
  // zeros already at the tail of [out].
  return out;
}

/// The samples between [start] and [end], clamped to [timeline].
Float32List spanOf(
  Float32List timeline,
  Duration start,
  Duration end, {
  int sampleRate = 16000,
}) {
  int at(Duration d) =>
      (d.inMicroseconds * sampleRate ~/ 1000000).clamp(0, timeline.length);
  final from = at(start);
  final to = at(end);
  return Float32List.sublistView(timeline, from, to < from ? from : to);
}
