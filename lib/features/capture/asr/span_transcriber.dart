/// From stretches of speech to transcript segments: cut where the voice
/// changes, then decode and embed every piece on its own.
///
/// Apart from the engine so the order of those steps is testable without a
/// model. The three things that need one are passed in.
library;

import 'dart:typed_data';

import '../../../core/logging.dart';
import '../../speakers/embedded_audio.dart';
import 'asr_engine.dart';
import 'turn_splitter.dart';
import 'vad_segmenter.dart';

/// What some spans became, and what they cost.
typedef TranscribedSpans = ({
  List<AsrSegment> segments,
  Duration speech,

  /// Inside the recogniser.
  Duration compute,

  /// Finding where the voice changes. Apart from [compute], which is compared
  /// with the recogniser's published speed.
  Duration splitting,
});

class SpanTranscriber {
  const SpanTranscriber({
    required this.decode,
    required this.embed,
    this.splitter,
    this.comparesHalves = false,
    this.sampleRate = 16000,
  });

  /// The words in the samples, or an empty string.
  final String Function(Float32List samples) decode;

  /// The voice in the samples, or null when they cannot describe one.
  final Float32List? Function(Float32List samples, int durationMs) embed;

  /// Null keeps every span whole.
  final TurnSplitter? splitter;

  /// Whether to find out how far apart the halves of a piece are, at the cost
  /// of embedding it once more ([AsrModelPaths.comparesHalves]).
  final bool comparesHalves;

  final int sampleRate;

  TranscribedSpans transcribe(List<SpeechSpan> spans) {
    final segments = <AsrSegment>[];
    var speech = Duration.zero;
    final compute = Stopwatch();
    final splitting = Stopwatch();

    for (final span in spans) {
      splitting.start();
      final pieces = _split(span);
      splitting.stop();

      for (final piece in pieces) {
        final durationMs = piece.samples.length * 1000 ~/ sampleRate;
        compute.start();
        final text = decode(piece.samples);
        compute.stop();
        speech += Duration(milliseconds: durationMs);

        if (text.isEmpty) continue;

        Float32List? voiceIn(Float32List samples) =>
            embed(samples, samples.length * 1000 ~/ sampleRate);
        // Embedded from the same samples the recogniser just saw, while they
        // are still in hand — nothing is re-read and nothing is held on to.
        // Never more than a stretch of them: see [maxEmbeddedSeconds].
        final embedding = voiceIn(
          middleOf(piece.samples, maxEmbeddedSeconds, sampleRate: sampleRate),
        );
        segments.add(
          AsrSegment(
            startMs: piece.startMs,
            endMs: piece.startMs + durationMs,
            text: text,
            embedding: embedding,
            // A piece without a voice is compared with nobody, so nobody asks
            // about its halves.
            halvesApart: comparesHalves && embedding != null
                ? halvesApart(
                    piece.samples,
                    embed: voiceIn,
                    sampleRate: sampleRate,
                  )
                : null,
          ),
        );
      }
    }
    return (
      segments: segments,
      speech: speech,
      compute: compute.elapsed,
      splitting: splitting.elapsed,
    );
  }

  /// A detector that fails costs this span its cuts, never its words.
  List<SpeechSpan> _split(SpeechSpan span) {
    final splitter = this.splitter;
    if (splitter == null) return [span];
    try {
      return splitter.split(span);
    } on Object catch (error) {
      logWarning('asr', 'turn splitting failed for one segment', error);
      return [span];
    }
  }
}
