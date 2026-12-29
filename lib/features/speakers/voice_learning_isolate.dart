/// Embeds chosen spans of one recording's kept audio, in an isolate of its own.
///
/// The worker behind *Learn voices again* (`voice_learning_service.dart`): it
/// is handed the spans where known voices spoke and returns what the selected
/// speaker model makes of each. Spawned per recording and left to die, for
/// the reasons `diarization_isolate.dart` gives — the same two `sherpa_onnx`
/// rules bind here: `initBindings()` first, inside the isolate, and never any
/// of this on the root isolate.
library;

import 'dart:isolate';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../export/audio_export.dart';
import 'embedded_audio.dart';
import 'recording_timeline.dart';

/// A span to embed, in milliseconds on the transcript's timeline.
typedef SpanMs = ({int startMs, int endMs});

class VoiceEmbeddingRequest {
  const VoiceEmbeddingRequest({
    this.libraryDirectory,
    required this.embeddingModelPath,
    required this.chunkPaths,
    required this.silences,
    required this.spans,
  });

  final String? libraryDirectory;
  final String embeddingModelPath;

  /// Null where a chunk is missing; read as silence.
  final List<String?> chunkPaths;
  final List<SilenceInsert> silences;
  final List<SpanMs> spans;
}

sealed class VoiceEmbeddingResult {
  const VoiceEmbeddingResult();
}

/// One entry per requested span, in order; null where the span was too short
/// or the extractor declined it.
final class VoiceEmbeddingOk extends VoiceEmbeddingResult {
  const VoiceEmbeddingOk(this.embeddings);
  final List<Float32List?> embeddings;
}

final class VoiceEmbeddingFailed extends VoiceEmbeddingResult {
  const VoiceEmbeddingFailed(this.message);
  final String message;
}

Future<VoiceEmbeddingResult> embedVoices(VoiceEmbeddingRequest request) async {
  final port = ReceivePort();
  try {
    await Isolate.spawn(_entry, (port.sendPort, request));
    return await port.first as VoiceEmbeddingResult;
  } on Object catch (error) {
    return VoiceEmbeddingFailed('$error');
  } finally {
    port.close();
  }
}

void _entry((SendPort, VoiceEmbeddingRequest) message) {
  final (reply, request) = message;
  sherpa.SpeakerEmbeddingExtractor? extractor;
  try {
    sherpa.initBindings(request.libraryDirectory);
    extractor = sherpa.SpeakerEmbeddingExtractor(
      config: sherpa.SpeakerEmbeddingExtractorConfig(
        model: request.embeddingModelPath,
        numThreads: 2,
        debug: false,
      ),
    );

    final timeline = assembleTimeline(
      chunkPaths: request.chunkPaths,
      silences: request.silences,
      read: (path) {
        final wave = sherpa.readWave(path);
        return (samples: wave.samples, sampleRate: wave.sampleRate);
      },
    );

    final out = <Float32List?>[];
    for (final span in request.spans) {
      final samples = middleOf(
        spanOf(
          timeline,
          Duration(milliseconds: span.startMs),
          Duration(milliseconds: span.endMs),
        ),
        maxEmbeddedSeconds,
      );
      if (samples.isEmpty) {
        out.add(null);
        continue;
      }
      final stream = extractor.createStream();
      try {
        stream.acceptWaveform(samples: samples, sampleRate: 16000);
        stream.inputFinished();
        if (!extractor.isReady(stream)) {
          out.add(null);
          continue;
        }
        final embedding = extractor.compute(stream);
        out.add(embedding.isEmpty ? null : embedding);
      } finally {
        stream.free();
      }
    }
    reply.send(VoiceEmbeddingOk(out));
  } on Object catch (error) {
    reply.send(VoiceEmbeddingFailed('$error'));
  } finally {
    extractor?.free();
  }
}
