// What tool/speaker_eval.dart, tool/turn_split_eval.dart and
// tool/voice_evidence_eval.dart share: reading the set
// tool/fetch_speaker_eval.sh builds, noise, the app's path from audio to named
// voices, scoring and a worker pool.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:minute/features/capture/asr/speech_finder.dart';
import 'package:minute/features/capture/asr/turn_splitter.dart';
import 'package:minute/features/capture/asr/vad_segmenter.dart';
import 'package:minute/features/speakers/embedded_audio.dart';
import 'package:minute/features/speakers/provisional_voices.dart';
import 'package:minute/features/speakers/redetected_voices.dart';
import 'package:minute/features/speakers/speaker_resolver.dart';
import 'package:minute/features/speakers/turn_assignment.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// Everything here is 16 kHz, like the app.
const evalSampleRate = 16000;

/// The offered speaker models and what their catalog entries say. Not
/// imported: the catalog needs Flutter, and these tools run under plain Dart.
/// `test/features/speakers/eval_tunings_test.dart` holds the two together.
const speakerModelTunings = {
  '3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx': SpeakerTuning(
    matchDistanceThreshold: 0.48,
    minimumEnrollEvidence: Duration(seconds: 8),
    minimumEnrollShare: 0.03,
    ignoresMixedPieces: true,
  ),
  'nemo_en_titanet_small.onnx': SpeakerTuning(matchDistanceThreshold: 0.44),
};

/// `ModelSpec.clusterThreshold`, the same for both of them.
const speakerClusterThreshold = 0.9;

/// `ModelSpec.turnSplitThreshold`, the same for both of them.
const speakerTurnSplitThreshold = 0.8;

class Turn {
  Turn(this.start, this.end, this.speaker);

  final double start;
  final double end;
  final String speaker;
}

class Reference {
  Reference(this.turns) : speakers = turns.map((t) => t.speaker).toSet().length;

  final List<Turn> turns;
  final int speakers;
}

Reference readTurns(String path) => Reference([
  for (final line in File(path).readAsLinesSync())
    if (line.trim().isNotEmpty)
      () {
        final f = line.split('\t');
        return Turn(double.parse(f[0]), double.parse(f[1]), f[2]);
      }(),
]);

/// White noise at [snr] dB below the signal's RMS. Seeded, so runs agree.
Float32List noisy(Float32List samples, double snr, math.Random random) {
  var power = 0.0;
  for (final s in samples) {
    power += s * s;
  }
  power /= math.max(1, samples.length);
  final sigma = math.sqrt(power / math.pow(10, snr / 10));
  final out = Float32List(samples.length);
  for (var i = 0; i < samples.length; i++) {
    // Box–Muller.
    final u = 1 - random.nextDouble();
    final v = random.nextDouble();
    final g = math.sqrt(-2 * math.log(u)) * math.cos(2 * math.pi * v);
    out[i] = (samples[i] + sigma * g).clamp(-1.0, 1.0);
  }
  return out;
}

/// The spans the engine would hand to the recogniser: its own
/// [SpeechFinder], fed as a recording is, without interruptions.
List<SpeechSpan> speechSpans(
  String model,
  Float32List samples,
  VadTuning tuning,
) {
  final finder = SpeechFinder(
    detector: SherpaSpeechDetector(modelPath: model, tuning: tuning),
    tuning: tuning,
    timelineMsOf: (position) => position * 1000 ~/ evalSampleRate,
  );
  try {
    final out = <SpeechSpan>[];
    for (var at = 0; at < samples.length; at += 2048) {
      out.addAll(
        finder.add(
          Float32List.sublistView(
            samples,
            at,
            math.min(at + 2048, samples.length),
          ),
        ),
      );
    }
    return out..addAll(finder.flush());
  } finally {
    finder.free();
  }
}

/// What the app makes lines of: [speechSpans], cut where the voice changes by
/// its own [TurnSplitter]. A [splitThreshold] of null cuts nothing, as for a
/// speaker model without one.
List<SpeechSpan> speechPieces({
  required String vad,
  required String segmentation,
  required String speaker,
  required double? splitThreshold,
  required Float32List samples,
  VadTuning tuning = const VadTuning(),
}) {
  final spans = speechSpans(vad, samples, tuning);
  if (splitThreshold == null) return spans;
  final splitter = TurnSplitter.fromTuning(
    tuning,
    SherpaTurnDetector(
      segmentationModelPath: segmentation,
      speakerModelPath: speaker,
      threshold: splitThreshold,
      numThreads: 2,
    ),
  );
  try {
    return [for (final span in spans) ...splitter.split(span)];
  } finally {
    splitter.free();
  }
}

/// The voice in [samples], or null when there is too little of it.
Float32List? embedVoice(
  sherpa.SpeakerEmbeddingExtractor extractor,
  Float32List samples,
) {
  final stream = extractor.createStream();
  try {
    stream.acceptWaveform(samples: samples, sampleRate: evalSampleRate);
    stream.inputFinished();
    return extractor.isReady(stream) ? extractor.compute(stream) : null;
  } finally {
    stream.free();
  }
}

/// How long the app says [span] is: whole milliseconds.
Duration lengthOf(SpeechSpan span) =>
    Duration(milliseconds: span.samples.length * 1000 ~/ evalSampleRate);

/// sherpa's diarizer as Re-detect speakers sets it up. [count] null is *Not
/// sure*: the clustering stops at [threshold].
sherpa.OfflineSpeakerDiarization diarizer({
  required String segmentation,
  required String speaker,
  required int? count,
  required double threshold,
}) => sherpa.OfflineSpeakerDiarization(
  sherpa.OfflineSpeakerDiarizationConfig(
    segmentation: sherpa.OfflineSpeakerSegmentationModelConfig(
      pyannote: sherpa.OfflineSpeakerSegmentationPyannoteModelConfig(
        model: segmentation,
      ),
      numThreads: 2,
      debug: false,
    ),
    embedding: sherpa.SpeakerEmbeddingExtractorConfig(
      model: speaker,
      numThreads: 2,
      debug: false,
    ),
    clustering: sherpa.FastClusteringConfig(
      numClusters: count ?? -1,
      threshold: threshold,
    ),
  ),
);

/// What the isolate of Re-detect speakers answers with
/// (`diarization_isolate.dart`, which plain Dart cannot import): the turns in
/// [samples], in whole milliseconds, each embedded where it is long enough.
List<DiarizedTurn> diarizedTurns({
  required String segmentation,
  required String speaker,
  required int? count,
  required double threshold,
  required Float32List samples,
}) {
  final engine = diarizer(
    segmentation: segmentation,
    speaker: speaker,
    count: count,
    threshold: threshold,
  );
  final List<sherpa.OfflineSpeakerDiarizationSegment> segments;
  try {
    segments = engine.process(samples: fillLastWindow(samples));
  } finally {
    engine.free();
  }
  final extractor = sherpa.SpeakerEmbeddingExtractor(
    config: sherpa.SpeakerEmbeddingExtractorConfig(
      model: speaker,
      numThreads: 2,
      debug: false,
    ),
  );
  Float32List? embed(Duration start, Duration end) {
    if (end - start < minimumEmbeddedTurn) return null;
    int sampleAt(Duration at) =>
        (at.inMilliseconds * evalSampleRate ~/ 1000).clamp(0, samples.length);
    return embedVoice(
      extractor,
      middleOf(
        Float32List.sublistView(samples, sampleAt(start), sampleAt(end)),
        maxEmbeddedSeconds,
      ),
    );
  }

  Duration at(double seconds) =>
      Duration(milliseconds: (seconds * 1000).round());
  try {
    return [
      for (final segment in segments)
        DiarizedTurn(
          start: at(segment.start),
          end: at(segment.end),
          speaker: segment.speaker,
          embedding: embed(at(segment.start), at(segment.end)),
        ),
    ];
  } finally {
    extractor.free();
  }
}

/// `SpeakerAttributor` with the archive in memory: the app's own
/// [ProvisionalVoices], and a map where it has a database.
class EvalArchive<T extends Object> {
  EvalArchive(SpeakerTuning tuning) : _provisional = ProvisionalVoices(tuning);

  final ProvisionalVoices<T> _provisional;
  final Map<int, KnownSpeaker> _known = {};
  final Map<T, int> _voices = Map.identity();
  var _founded = 0;

  int get voices => _known.length;

  /// The voice [piece] ended up under, or null. Final only when the recording
  /// is over: a later piece can still confirm the voice it is waiting in.
  int? voiceOf(T piece) => _voices[piece];

  /// The next recording starts.
  void begin() => _provisional.clear();

  /// [halvesApart] as the engine measures it.
  void hear(
    T piece,
    Float32List embedding,
    Duration length, {
    required double? halvesApart,
  }) {
    final decision = _provisional.hear(
      piece: piece,
      embedding: embedding,
      length: length,
      halvesApart: halvesApart,
      known: _known.values.toList(),
    );
    switch (decision) {
      case ArchiveVoice(match: MatchedSpeaker(:final id, :final merged)):
        _known[id] = KnownSpeaker(
          id: id,
          embedding: merged,
          updateCount: (_known[id]?.updateCount ?? 0) + 1,
        );
        _voices[piece] = id;
      case ConfirmedVoice(:final voice):
        final id = _found(voice.centroid, updateCount: voice.pieces.length);
        for (final agreed in [...voice.pieces, ...voice.followers]) {
          _voices[agreed] = id;
        }
        _provisional.settle(voice);
      case WaitingVoice() || NoVoice():
        break;
    }
  }

  /// Re-detect speakers on [recording], which has been heard: the app's own
  /// [redetectedVoices], and what `RecordingRepository.replaceVoices` does with
  /// the answer. Nobody here has a name.
  void redetect(
    List<T> recording, {
    required List<DiarizedTurn> turns,
    required ({Duration start, Duration end}) Function(T piece) spanOf,
    required SpeakerTuning tuning,
    required bool toldHowMany,
  }) {
    final voices = redetectedVoices(
      lines: [
        for (final (i, piece) in recording.indexed)
          AssignableSegment(
            id: i,
            start: spanOf(piece).start,
            end: spanOf(piece).end,
          ),
      ],
      turns: turns,
      known: _known.values.toList(),
      vouchedFor: const {},
      tuning: tuning,
      toldHowMany: toldHowMany,
    );
    if (voices.isEmpty) return;
    recording.forEach(_voices.remove);
    for (final voice in voices) {
      final id = voice.speakerId ?? _found(voice.embedding, updateCount: 1);
      for (final line in voice.lines) {
        _voices[recording[line]] = id;
      }
    }
    // A voice has samples only in a recording it has lines in, so one without
    // a line is heard nowhere.
    final heard = _voices.values.toSet();
    _known.removeWhere((id, _) => !heard.contains(id));
  }

  /// Numbered as they are founded, and no number twice.
  int _found(Float32List embedding, {required int updateCount}) {
    final id = _founded++;
    _known[id] = KnownSpeaker(
      id: id,
      embedding: embedding,
      updateCount: updateCount,
    );
    return id;
  }
}

/// Frame-level DER, 10 ms frames, no collar, overlap counted.
double diarizationErrorRate(List<Turn> reference, List<Turn> hypothesis) {
  const step = 0.01;
  final end = [
    ...reference,
    ...hypothesis,
  ].fold(0.0, (m, t) => math.max(m, t.end));
  final frames = (end / step).ceil() + 1;

  List<Set<String>> frameSets(List<Turn> turns) {
    final sets = List.generate(frames, (_) => <String>{});
    for (final t in turns) {
      for (var f = (t.start / step).round(); f < (t.end / step).round(); f++) {
        sets[f].add(t.speaker);
      }
    }
    return sets;
  }

  final ref = frameSets(reference);
  final hyp = frameSets(hypothesis);

  // Greedy one-to-one mapping by co-occurring frames.
  final overlap = <(String, String), int>{};
  for (var f = 0; f < frames; f++) {
    for (final h in hyp[f]) {
      for (final r in ref[f]) {
        overlap[(h, r)] = (overlap[(h, r)] ?? 0) + 1;
      }
    }
  }
  final pairs = overlap.entries.toList()..sort((a, b) => b.value - a.value);
  final mapping = <String, String>{};
  final taken = <String>{};
  for (final MapEntry(key: (h, r)) in pairs) {
    if (mapping.containsKey(h) || taken.contains(r)) continue;
    mapping[h] = r;
    taken.add(r);
  }

  var speech = 0;
  var errors = 0;
  for (var f = 0; f < frames; f++) {
    final r = ref[f];
    final h = hyp[f];
    speech += r.length;
    final correct = h.where((s) => r.contains(mapping[s])).length;
    errors += math.max(r.length, h.length) - correct;
  }
  return speech == 0 ? 0 : errors / speech;
}

/// Runs [tasks] at most [width] at a time, results in order.
Future<List<T>> runPool<T>(int width, List<Future<T> Function()> tasks) async {
  final results = List<T?>.filled(tasks.length, null);
  var next = 0;
  Future<void> worker() async {
    while (next < tasks.length) {
      final index = next++;
      results[index] = await tasks[index]();
      stderr.write('.');
    }
  }

  await Future.wait([for (var i = 0; i < width; i++) worker()]);
  stderr.writeln();
  return results.cast<T>();
}

String percent(double x) => '${(x * 100).toStringAsFixed(2)}%';

/// The macOS sherpa library for the version pubspec.lock pins.
String sherpaLibrary(String root) {
  final lock = File('$root/pubspec.lock').readAsStringSync();
  final match = RegExp(
    r'sherpa_onnx_macos:[\s\S]*?version: "([^"]+)"',
  ).firstMatch(lock);
  final version = match?.group(1);
  final home =
      Platform.environment['PUB_CACHE'] ??
      '${Platform.environment['HOME']}/.pub-cache';
  return '$home/hosted/pub.dev/sherpa_onnx_macos-$version/macos';
}

Map<String, String> parseOptions(List<String> args) {
  final out = <String, String>{};
  for (var i = 0; i + 1 < args.length; i += 2) {
    if (!args[i].startsWith('--')) {
      stderr.writeln('unexpected argument: ${args[i]}');
      exit(64);
    }
    out[args[i].substring(2)] = args[i + 1];
  }
  return out;
}
