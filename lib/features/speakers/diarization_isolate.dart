/// Speaker separation, in an isolate of its own.
///
/// A separate short-lived isolate rather than a new message on the ASR
/// isolate's protocol. That protocol is a *streaming session* — load, begin,
/// feed, end — and diarization is the opposite shape: one whole file, once,
/// after the recording is finished. Threading a batch job through a streaming
/// protocol would tie a post-hoc upgrade to the lifetime of the live capture
/// path, which is the one thing in this app that must never be made more
/// fragile.
///
/// Two `sherpa_onnx` rules bind here and are the reason this file exists at
/// all (`docs/eng/03-ml-stack.md` §1.6):
///
/// - `initBindings()` is **per-isolate static state**, so it is called inside
///   the spawned isolate as the first thing it does.
/// - The API is **synchronous blocking FFI**, so it must never touch the root
///   isolate. Diarizing an hour of audio is tens of seconds of blocked native
///   code, and on the root isolate that is a frozen app.
library;

import 'dart:isolate';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../capture/asr/turn_splitter.dart' show fillLastWindow;
import '../export/audio_export.dart';
import 'embedded_audio.dart';
import 'recording_timeline.dart';
import 'redetected_voices.dart';

/// Everything the isolate needs. Plain data — it crosses an isolate boundary.
class DiarizationRequest {
  const DiarizationRequest({
    this.libraryDirectory,
    required this.segmentationModelPath,
    required this.embeddingModelPath,
    required this.chunkPaths,
    this.silences = const [],
    this.numThreads = 4,
    this.clusterThreshold = 0.5,
    this.expectedSpeakers,
  });

  /// Where the sherpa native library lives, for hosts that cannot find it by
  /// name. Null on iOS and Android, where the platform package puts the
  /// library inside the app — the same contract as `AsrModelPaths`.
  final String? libraryDirectory;
  final String segmentationModelPath;
  final String embeddingModelPath;

  /// The recording's chunk WAVs, in order, and where its interruptions go
  /// (`recording_timeline.dart`).
  /// Null where a chunk is missing; read as silence.
  final List<String?> chunkPaths;
  final List<SilenceInsert> silences;

  /// Four: nothing else may run beside it (decision M17), and on the S23 a
  /// 14-minute recording took 116 s with four against 147 s with two.
  final int numThreads;

  /// Cosine threshold for the clustering pass, from the speaker model's
  /// catalog entry. Distinct from `SpeakerTuning.matchDistanceThreshold`,
  /// which matches a voice *across* recordings — this one only separates
  /// voices *within* one, and the two must not be collapsed into one number.
  final double clusterThreshold;

  /// When the user said how many people were in the room. Null lets the
  /// clustering decide, which is the honest default.
  final int? expectedSpeakers;
}

sealed class DiarizationResult {
  const DiarizationResult();
}

final class DiarizationOk extends DiarizationResult {
  const DiarizationOk(this.turns);
  final List<DiarizedTurn> turns;
}

final class DiarizationFailed extends DiarizationResult {
  const DiarizationFailed(this.message);
  final String message;
}

/// Runs one diarization pass and lets the isolate die.
///
/// Spawned per job rather than kept alive: this runs at most once per
/// recording on a device that already refuses model loads to avoid being
/// killed. Holding the models between jobs would be a permanent cost for an
/// occasional feature.
Future<DiarizationResult> diarize(DiarizationRequest request) async {
  final port = ReceivePort();
  try {
    await Isolate.spawn(_entry, (port.sendPort, request));
    final reply = await port.first;
    return reply as DiarizationResult;
  } on Object catch (error) {
    return DiarizationFailed('$error');
  } finally {
    port.close();
  }
}

void _entry((SendPort, DiarizationRequest) message) {
  final (reply, request) = message;
  sherpa.OfflineSpeakerDiarization? engine;
  sherpa.SpeakerEmbeddingExtractor? extractor;
  try {
    // First thing, always. Bindings are per-isolate static state and every
    // call below is a null dereference without this.
    sherpa.initBindings(request.libraryDirectory);

    final config = sherpa.OfflineSpeakerDiarizationConfig(
      segmentation: sherpa.OfflineSpeakerSegmentationModelConfig(
        pyannote: sherpa.OfflineSpeakerSegmentationPyannoteModelConfig(
          model: request.segmentationModelPath,
        ),
        numThreads: request.numThreads,
        // The default is `true`, which writes model shapes to stdout on every
        // load. Useful once, noise forever.
        debug: false,
      ),
      embedding: sherpa.SpeakerEmbeddingExtractorConfig(
        model: request.embeddingModelPath,
        numThreads: request.numThreads,
        // Also `true` by default, here too.
        debug: false,
      ),
      clustering: sherpa.FastClusteringConfig(
        numClusters: request.expectedSpeakers ?? -1,
        threshold: request.clusterThreshold,
      ),
    );

    engine = sherpa.OfflineSpeakerDiarization(config);
    final rate = engine.sampleRate;

    final samples = assembleTimeline(
      chunkPaths: request.chunkPaths,
      silences: request.silences,
      sampleRate: rate,
      read: (path) {
        final wave = sherpa.readWave(path);
        return (samples: wave.samples, sampleRate: wave.sampleRate);
      },
    );
    if (samples.isEmpty) {
      reply.send(const DiarizationFailed('no audio in the chunks'));
      return;
    }

    // Padded first: a voice heard in the silence sherpa fills its last window
    // with ends the process, not the call (see [fillLastWindow]).
    final segments = engine.process(samples: fillLastWindow(samples));
    // The diarizer's own extractor is not reachable through the API, so the
    // turns are embedded by a second one over the same file.
    engine.free();
    engine = null;

    extractor = sherpa.SpeakerEmbeddingExtractor(
      config: sherpa.SpeakerEmbeddingExtractorConfig(
        model: request.embeddingModelPath,
        numThreads: request.numThreads,
        debug: false,
      ),
    );

    final turns = <DiarizedTurn>[];
    for (final segment in segments) {
      final start = Duration(milliseconds: (segment.start * 1000).round());
      final end = Duration(milliseconds: (segment.end * 1000).round());
      Float32List? embedding;
      if (end - start >= minimumEmbeddedTurn) {
        embedding = _embed(
          extractor,
          middleOf(
            spanOf(samples, start, end, sampleRate: rate),
            maxEmbeddedSeconds,
            sampleRate: rate,
          ),
          rate,
        );
      }
      turns.add(
        DiarizedTurn(
          start: start,
          end: end,
          speaker: segment.speaker,
          embedding: embedding,
        ),
      );
    }
    reply.send(DiarizationOk(turns));
  } on Object catch (error) {
    reply.send(DiarizationFailed('$error'));
  } finally {
    engine?.free();
    extractor?.free();
  }
}

/// One embedding, or null when the extractor had too little to work with.
Float32List? _embed(
  sherpa.SpeakerEmbeddingExtractor extractor,
  Float32List samples,
  int sampleRate,
) {
  final stream = extractor.createStream();
  try {
    stream.acceptWaveform(samples: samples, sampleRate: sampleRate);
    stream.inputFinished();
    if (!extractor.isReady(stream)) return null;
    final embedding = extractor.compute(stream);
    return embedding.isEmpty ? null : embedding;
  } finally {
    stream.free();
  }
}
