/// A foreign audio file, turned into the chunk directory a recording has.
///
/// Decoder blocks at whatever format the file was made in → mono → the
/// capture path's own [Resampler] → the capture path's own [ChunkPipeline] →
/// `chunk_NNNNN.wav` at 16 kHz. What comes out is indistinguishable from a
/// deferred recording's audio, which is the point: `DeferredTranscriber` reads
/// it without knowing it was imported.
///
/// Plain Dart with the decoder and the file writes injected, so the whole path
/// is testable without a platform. The isolate around it lives in
/// `transcode_isolate.dart`.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../core/result.dart';
import '../capture/asr/chunk_pipeline.dart';
import '../capture/audio/pcm.dart';
import '../capture/audio/resampler.dart';
import '../capture/audio/wav.dart';
import 'audio_decoder.dart';

/// What the transcode produced.
class TranscodeResult {
  const TranscodeResult({
    required this.chunks,
    required this.duration,
    required this.bytes,
    required this.sourceSampleRate,
    required this.recordedAt,
  });

  final int chunks;

  /// Of the 16 kHz audio written, which is the recording's duration.
  final Duration duration;

  /// On disk, for the storage breakdown.
  final int bytes;

  /// What the file was made at. Recorded as the recording's effective rate, the
  /// same reading a resampled microphone recording carries.
  final int sourceSampleRate;

  final DateTime? recordedAt;
}

/// Writes one chunk. Returns the bytes committed.
typedef ChunkWriter = Future<int> Function(String path, Uint8List wav);

Future<int> _writeFile(String path, Uint8List wav) async {
  await File(path).writeAsBytes(wav, flush: true);
  return wav.length;
}

class Transcoder {
  Transcoder({required this.decoder, ChunkWriter? writeChunk})
    : _writeChunk = writeChunk ?? _writeFile;

  final AudioDecoder decoder;
  final ChunkWriter _writeChunk;

  static const int targetRate = 16000;

  /// Transcodes [sourcePath] into [outDir], which must exist.
  ///
  /// [isCancelled] is asked after every block; when it says yes the decoder is
  /// closed and this throws [FailureKind.cancelled]. Cancellation is checked
  /// rather than forced so it never lands with a platform call in flight (see
  /// `transcode_isolate.dart`). [onProgress] reports `(read, total)` against
  /// the container's duration.
  Future<TranscodeResult> run(
    String sourcePath,
    Directory outDir, {
    bool Function()? isCancelled,
    void Function(Duration read, Duration total)? onProgress,
  }) async {
    final session = await decoder.open(sourcePath);

    Resampler? resampler;
    int? sourceRate;
    final pipeline = ChunkPipeline(sampleRate: targetRate);
    var written = 0;
    var bytes = 0;
    var chunks = 0;

    Future<void> emit(AudioChunk chunk) async {
      bytes += await _writeChunk(
        p.join(outDir.path, chunk.fileName),
        encodeWavPcm16(chunk.samples, sampleRate: targetRate),
      );
      written += chunk.samples.length;
      chunks++;
    }

    try {
      while (true) {
        if (isCancelled?.call() ?? false) {
          throw const AppFailure(FailureKind.cancelled, 'Import cancelled.');
        }
        final block = await session.read();
        if (block == null) break;
        if (block.pcm16.isEmpty || block.sampleRate <= 0) continue;

        sourceRate ??= block.sampleRate;
        // Through the resampler unconditionally, the capture path's rule: it is
        // an identity when the rates already match, and a branch that decides
        // whether to resample is a branch that can be wrong.
        final active = resampler ??= Resampler(inputRate: block.sampleRate);
        active.setInputRate(block.sampleRate);

        final mono = downmixPcm16ToFloat32(block.pcm16, block.channels);
        for (final chunk in pipeline.add(active.process(mono))) {
          await emit(chunk);
        }
        onProgress?.call(block.position, session.duration);
      }

      final tail = pipeline.finish();
      if (tail != null) await emit(tail);
    } finally {
      await session.close();
    }

    if (written == 0) {
      throw const AppFailure(
        FailureKind.notFound,
        'There is no audio in this file.',
      );
    }

    return TranscodeResult(
      chunks: chunks,
      duration: Duration(microseconds: written * 1000000 ~/ targetRate),
      bytes: bytes,
      sourceSampleRate: sourceRate ?? targetRate,
      recordedAt: session.recordedAt,
    );
  }
}
