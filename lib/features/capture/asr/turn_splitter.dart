/// Cuts a stretch of speech where the voice changes.
///
/// The VAD ends an utterance on silence, and people who talk in turn often
/// leave none. Two voices in one utterance is one line with one name on it,
/// and one embedding that describes nobody
/// (`docs/eng/15-speaker-models-plan.md` §6).
///
/// This decides **where to cut and nothing else**. The detector numbers the
/// voices it hears within one span, and those numbers are thrown away here:
/// who each piece is stays the job of `speaker_resolver.dart`, which compares
/// against the whole archive.
///
/// No Flutter, Riverpod or logging, so `tool/turn_split_eval.dart` measures
/// this code and not a copy of it. [SherpaTurnDetector] is bound by the same
/// rules as `sherpa_offline_engine.dart`: spawned isolate only, after
/// `initBindings()`.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'vad_segmenter.dart';

/// One voice talking, in samples from the start of the span it was found in.
class VoiceTurn {
  const VoiceTurn({
    required this.start,
    required this.end,
    required this.voice,
  });

  final int start;
  final int end;

  /// Which voice, numbered within this one span. Not an identity.
  final int voice;

  int get length => end - start;

  @override
  String toString() => 'VoiceTurn($start-$end: $voice)';
}

/// Finds who talks when within one span.
abstract interface class TurnDetector {
  List<VoiceTurn> detect(Float32List samples);

  void free();
}

/// Where to cut a span of [length] samples that holds [turns], in order.
/// Empty when it should stay whole.
///
/// A turn shorter than [minPiece] is folded into the neighbour it is closest
/// to: a recogniser handed a second of audio guesses, and a voice described by
/// one is discarded. A turn that lies inside another is dropped, because no
/// cut can take it out of the voice it is spoken over.
List<int> voiceChangeCuts(
  List<VoiceTurn> turns, {
  required int length,
  required int minPiece,
}) {
  final sorted = [
    for (final turn in turns)
      VoiceTurn(
        start: turn.start.clamp(0, length),
        end: turn.end.clamp(0, length),
        voice: turn.voice,
      ),
  ]..sort((a, b) => a.start != b.start ? a.start - b.start : b.end - a.end);

  // One voice at a time: nested turns go, overlapping ones meet in the middle.
  final line = <VoiceTurn>[];
  for (final turn in sorted) {
    if (turn.length <= 0) continue;
    final last = line.lastOrNull;
    if (last == null) {
      line.add(turn);
    } else if (turn.voice == last.voice) {
      line.last = _span(last, turn, last.voice);
    } else if (turn.end > last.end) {
      final meet = turn.start < last.end ? (turn.start + last.end) ~/ 2 : null;
      line.last = VoiceTurn(
        start: last.start,
        end: meet ?? last.end,
        voice: last.voice,
      );
      line.add(
        VoiceTurn(start: meet ?? turn.start, end: turn.end, voice: turn.voice),
      );
    }
  }

  // Shortest first, so what decides is the turn least able to stand alone and
  // not the order they were spoken in.
  while (line.length > 1) {
    var at = 0;
    for (var i = 1; i < line.length; i++) {
      if (line[i].length < line[at].length) at = i;
    }
    if (line[at].length >= minPiece) break;

    final before = at > 0 ? line[at].start - line[at - 1].end : null;
    final after = at < line.length - 1
        ? line[at + 1].start - line[at].end
        : null;
    final into = after == null || (before != null && before <= after)
        ? at - 1
        : at + 1;
    line[into] = _span(line[into], line[at], line[into].voice);
    line.removeAt(at);

    // The turns either side may now be the same voice, back to back.
    for (var i = line.length - 1; i > 0; i--) {
      if (line[i].voice != line[i - 1].voice) continue;
      line[i - 1] = _span(line[i - 1], line[i], line[i].voice);
      line.removeAt(i);
    }
  }

  return [
    for (var i = 1; i < line.length; i++)
      (line[i - 1].end + line[i].start) ~/ 2,
  ];
}

VoiceTurn _span(VoiceTurn a, VoiceTurn b, int voice) => VoiceTurn(
  start: math.min(a.start, b.start),
  end: math.max(a.end, b.end),
  voice: voice,
);

/// Applies a [TurnDetector] to the spans on their way to the recogniser.
class TurnSplitter {
  const TurnSplitter({
    required this.detector,
    required this.minSpanSamples,
    required this.minPieceSamples,
  });

  TurnSplitter.fromTuning(VadTuning tuning, this.detector)
    : minSpanSamples = tuning.minSplitSamples,
      minPieceSamples = tuning.minDecodeSamples;

  final TurnDetector detector;

  /// A shorter span is not listened to at all ([VadTuning.minSplitDuration]).
  final int minSpanSamples;

  /// No piece is shorter than this ([VadTuning.minDecodeDuration]).
  final int minPieceSamples;

  /// [span] cut where the voice changes, or [span] itself.
  List<SpeechSpan> split(SpeechSpan span) {
    if (span.samples.length < minSpanSamples) return [span];

    final cuts = voiceChangeCuts(
      detector.detect(span.samples),
      length: span.samples.length,
      minPiece: minPieceSamples,
    );
    if (cuts.isEmpty) return [span];

    final edges = [0, ...cuts, span.samples.length];
    return [
      for (var i = 1; i < edges.length; i++)
        SpeechSpan(
          start: span.start + edges[i - 1],
          samples: Float32List.sublistView(
            span.samples,
            edges[i - 1],
            edges[i],
          ),
          startMs: span.startMs + edges[i - 1] * 1000 ~/ 16000,
        ),
    ];
  }

  void free() => detector.free();
}

/// Pyannote's window, fixed by the model file, and the step between two of
/// them, which [SherpaTurnDetector] asks sherpa for. In samples.
const int _window = 160000;
const int _windowStep = 16000;

/// [samples] with silence after them until sherpa's last window is full.
///
/// **Without it sherpa can end the process.** It fills the last window with
/// silence itself, and a voice the model hears mostly in there is left with
/// less real audio than the speaker model takes. sherpa answers that with
/// `exit(-1)`, which is not an exception, and the recording goes with it.
/// Seen on a real meeting. The model hears the same thing either way, and here
/// no voice can lie past the end of the audio.
///
/// Up to one window sherpa takes another path, which describes no voices.
Float32List fillLastWindow(Float32List samples) {
  final over = samples.length - _window;
  if (over <= 0 || over % _windowStep == 0) return samples;
  final steps = over ~/ _windowStep + 1;
  return Float32List(_window + steps * _windowStep)..setAll(0, samples);
}

/// Pyannote segmentation, the speaker model and sherpa's clustering, on one
/// span at a time.
class SherpaTurnDetector implements TurnDetector {
  /// [threshold] is `ModelSpec.turnSplitThreshold` for the model at
  /// [speakerModelPath]. Not `clusterThreshold`: that one is for a whole
  /// recording, and over a twenty-second span it hears one voice.
  SherpaTurnDetector({
    required String segmentationModelPath,
    required String speakerModelPath,
    required double threshold,
    required int numThreads,
  }) : _engine = sherpa.OfflineSpeakerDiarization(
         sherpa.OfflineSpeakerDiarizationConfig(
           segmentation: sherpa.OfflineSpeakerSegmentationModelConfig(
             pyannote: sherpa.OfflineSpeakerSegmentationPyannoteModelConfig(
               model: segmentationModelPath,
               windowShiftRatio: _windowStep / _window,
             ),
             numThreads: numThreads,
             debug: false,
           ),
           embedding: sherpa.SpeakerEmbeddingExtractorConfig(
             model: speakerModelPath,
             numThreads: numThreads,
             debug: false,
           ),
           clustering: sherpa.FastClusteringConfig(threshold: threshold),
           minDurationOn: 0.3,
           minDurationOff: 0.3,
         ),
       ) {
    if (_engine.sampleRate != 16000) {
      final rate = _engine.sampleRate;
      _engine.free();
      throw StateError('turn detector wants $rate Hz, the app has 16000');
    }
  }

  final sherpa.OfflineSpeakerDiarization _engine;

  @override
  List<VoiceTurn> detect(Float32List samples) => [
    for (final turn in _engine.process(samples: fillLastWindow(samples)))
      VoiceTurn(
        start: (turn.start * 16000).round(),
        end: (turn.end * 16000).round(),
        voice: turn.speaker,
      ),
  ];

  @override
  void free() => _engine.free();
}
