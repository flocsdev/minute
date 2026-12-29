// Measures cutting speech where the voice changes, on the meetings
// tool/fetch_speaker_eval.sh prepares.
//
// Usage:
//   dart run tool/turn_split_eval.dart --set ami-dev-far
//       [--models <file>,...] [--thresholds 0.4,0.5,...] [--min-spans 4.0]
//       [--min-pieces 1.5] [--segmentation <file>] [--snr 15] [--jobs 4]
//
// Sets: `ami-<dev|test|fresh>-<far|close>` (real four-person meetings, from a
// table microphone or the headsets) and `synthetic` (the LibriSpeech meetings
// of tool/speaker_eval.dart).
//
// Each recording goes through what the app does: the app's own `SpeechFinder`
// (gain, Silero, pre-roll, joining), then its own `TurnSplitter`, then one
// embedding per piece and the app's own rule for naming voices at the model's
// own thresholds (`ProvisionalVoices`). The row called `off` is the same
// without the splitter.
//
// * **recall** — changes of voice with a cut within 0.5 s. Only changes a cut
//   could make: both voices still 1.5 s long after the app's own folding.
//   `all` counts every change, "mm-hm" included.
// * **wrong cuts** — cuts with no change of voice within 0.5 s, or with the
//   same person talking most on both sides; per minute of speech in which one
//   person talks. `halved` is the worst of them, the ones with one person on
//   both sides: a sentence cut in two.
// * **purity** — the share of speech that belongs to its piece's main voice.
// * **label error** — diarization error rate of the finished lines: every
//   piece under the name it ended up with. What the user would see.
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:minute/features/capture/asr/turn_splitter.dart';
import 'package:minute/features/capture/asr/vad_segmenter.dart';
import 'package:minute/features/speakers/embedded_audio.dart';
import 'package:minute/features/speakers/speaker_resolver.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'eval_support.dart';

const _tuning = VadTuning();
const _rate = evalSampleRate;
const _tolerance = 0.5;

Future<void> main(List<String> args) async {
  final options = parseOptions(args);
  final root = Directory.current.path;
  final work = '$root/build/speaker-eval';
  final set = options['set'] ?? 'ami-dev-far';
  final directory = Directory(
    set == 'synthetic' ? '$work/set/meetings' : '$work/ami/$set',
  );
  if (!directory.existsSync()) {
    stderr.writeln('no $set set; run tool/fetch_speaker_eval.sh first');
    exit(66);
  }
  final library = options['sherpa-lib'] ?? sherpaLibrary(root);
  final segmentation =
      options['segmentation'] ?? 'pyannote-segmentation-3-0.fp32.onnx';
  final snr = double.tryParse(options['snr'] ?? '');
  final jobs = int.tryParse(options['jobs'] ?? '') ?? 4;
  final models = options['models']?.split(',') ?? speakerModelTunings.keys;
  List<double> numbers(String key, List<double> otherwise) =>
      options[key]?.split(',').map(double.parse).toList() ?? otherwise;
  final thresholds = numbers('thresholds', [0.4, 0.5, 0.6, 0.7, 0.8, 0.9]);
  final minSpans = numbers('min-spans', [_tuning.minSplitDuration]);
  final minPieces = numbers('min-pieces', [_tuning.minDecodeDuration]);

  final recordings = [
    for (final entry in directory.listSync())
      if (entry.path.endsWith('.wav'))
        entry.path.substring(0, entry.path.length - 4),
  ]..sort();

  print(
    '# Turn splitting · $set · ${recordings.length} recordings · '
    '$segmentation${snr == null ? '' : ' · $snr dB'}\n',
  );
  print(
    '| model | threshold | min span · piece | recall | recall, all '
    '| right · wrong | wrong/min | halved/min | purity | label error (worst) | voices (true) | s per s |',
  );
  print('|---|---|---|---|---|---|---|---|---|---|---|---|');

  final shapes = [
    for (final minSpan in minSpans)
      for (final minPiece in minPieces) (minSpan: minSpan, minPiece: minPiece),
  ];
  final groups = [
    for (final model in models)
      for (final threshold in [null, ...thresholds])
        (
          model: model,
          threshold: threshold,
          shapes: threshold == null ? shapes.take(1).toList() : shapes,
        ),
  ];
  // One job per model, threshold and recording; the shapes share its
  // detections, which are what takes the time.
  final outcomes = await runPool(jobs, [
    for (final group in groups)
      for (final recording in recordings)
        () => Isolate.run(
          () => _run(
            library: library,
            vad: '$work/models/silero_vad.onnx',
            segmentation: '$work/models/$segmentation',
            speaker: '$work/models/${group.model}',
            tuning: speakerModelTunings[group.model]!,
            splitThreshold: group.threshold,
            shapes: group.shapes,
            recording: recording,
            snr: snr,
          ),
        ),
  ]);

  final rows = [
    for (final (g, group) in groups.indexed)
      for (final (s, shape) in group.shapes.indexed)
        (
          model: group.model,
          threshold: group.threshold,
          shape: shape,
          runs: [
            for (var r = 0; r < recordings.length; r++)
              outcomes[g * recordings.length + r][s],
          ],
        ),
  ];
  for (final row in rows) {
    final runs = row.runs;
    double sum(double Function(_Score) of) =>
        runs.fold(0, (total, run) => total + of(run));
    String share(double part, double whole) =>
        whole == 0 ? '—' : percent(part / whole);
    final wrong = sum((r) => (r.cuts - r.rightCuts).toDouble());
    final off = row.threshold == null;
    print(
      '| ${row.model.split(RegExp('[_.]')).take(3).join('_')} '
      '| ${row.threshold ?? 'off'} '
      '| ${off ? '' : '${row.shape.minSpan} · ${row.shape.minPiece}'} '
      '| ${share(sum((r) => r.found.toDouble()), sum((r) => r.changes.toDouble()))} '
      '| ${share(sum((r) => r.foundAll.toDouble()), sum((r) => r.changesAll.toDouble()))} '
      '| ${sum((r) => r.rightCuts.toDouble()).round()} · ${wrong.round()} '
      '| ${(wrong / (sum((r) => r.singleSeconds) / 60)).toStringAsFixed(2)} '
      '| ${(sum((r) => r.halved.toDouble()) / (sum((r) => r.singleSeconds) / 60)).toStringAsFixed(2)} '
      '| ${share(sum((r) => r.mainSeconds), sum((r) => r.speechSeconds))} '
      '| ${percent(sum((r) => r.labelError) / runs.length)} '
      '(${percent(runs.map((r) => r.labelError).reduce(math.max))}) '
      '| ${runs.map((r) => '${r.voices}(${r.trueVoices})').join(' ')} '
      '| ${(sum((r) => r.splitSeconds) / sum((r) => r.spanSeconds)).toStringAsFixed(3)} |',
    );
  }
}

class _Score {
  var changes = 0;
  var found = 0;
  var changesAll = 0;
  var foundAll = 0;
  var cuts = 0;
  var rightCuts = 0;
  var halved = 0;

  /// Speech in the spans while exactly one person talks.
  var singleSeconds = 0.0;
  var speechSeconds = 0.0;
  var mainSeconds = 0.0;
  var labelError = 0.0;
  var voices = 0;
  var trueVoices = 0;
  var spanSeconds = 0.0;
  var splitSeconds = 0.0;
}

/// Listens to each span once, however many shapes are tried on it.
class _Remembering implements TurnDetector {
  _Remembering(this._detector);

  final TurnDetector _detector;
  final _heard = Map<Float32List, (List<VoiceTurn>, double)>.identity();

  /// Since it was last read, as if nothing had been remembered.
  double seconds = 0;

  @override
  List<VoiceTurn> detect(Float32List samples) {
    final (turns, cost) = _heard.putIfAbsent(samples, () {
      final clock = Stopwatch()..start();
      final turns = _detector.detect(samples);
      return (turns, clock.elapsedMicroseconds / 1e6);
    });
    seconds += cost;
    return turns;
  }

  @override
  void free() => _detector.free();
}

List<_Score> _run({
  required String library,
  required String vad,
  required String segmentation,
  required String speaker,
  required SpeakerTuning tuning,
  required double? splitThreshold,
  required List<({double minSpan, double minPiece})> shapes,
  required String recording,
  required double? snr,
}) {
  sherpa.initBindings(library);
  final reference = readTurns('$recording.tsv');
  final wave = sherpa.readWave('$recording.wav');
  final samples = snr == null
      ? wave.samples
      : noisy(wave.samples, snr, math.Random(3));

  final detector = splitThreshold == null
      ? null
      : _Remembering(
          SherpaTurnDetector(
            segmentationModelPath: segmentation,
            speakerModelPath: speaker,
            threshold: splitThreshold,
            numThreads: 2,
          ),
        );
  final extractor = sherpa.SpeakerEmbeddingExtractor(
    config: sherpa.SpeakerEmbeddingExtractorConfig(
      model: speaker,
      numThreads: 1,
      debug: false,
    ),
  );

  // Most pieces are the same under every shape.
  final voices = <(int, int), _Voice?>{};
  _Voice? voiceOf(SpeechSpan piece) => voices.putIfAbsent(
    (piece.start, piece.samples.length),
    () {
      Float32List? embed(Float32List samples) => embedVoice(extractor, samples);
      final whole = embed(middleOf(piece.samples, maxEmbeddedSeconds));
      return whole == null
          ? null
          : (whole: whole, apart: halvesApart(piece.samples, embed: embed));
    },
  );
  try {
    final spans = speechSpans(vad, samples, _tuning);
    return [
      for (final shape in shapes)
        _score(
          reference: reference,
          spans: spans,
          detector: detector,
          splitter: detector == null
              ? null
              : TurnSplitter(
                  detector: detector,
                  minSpanSamples: (shape.minSpan * _rate).round(),
                  minPieceSamples: (shape.minPiece * _rate).round(),
                ),
          voiceOf: voiceOf,
          tuning: tuning,
        ),
    ];
  } finally {
    detector?.free();
    extractor.free();
  }
}

/// The voice in a piece, and how far apart its halves are (`halvesApart`).
typedef _Voice = ({Float32List whole, double? apart});

_Score _score({
  required Reference reference,
  required List<SpeechSpan> spans,
  required _Remembering? detector,
  required TurnSplitter? splitter,
  required _Voice? Function(SpeechSpan piece) voiceOf,
  required SpeakerTuning tuning,
}) {
  final score = _Score()..trueVoices = reference.speakers;
  final archive = EvalArchive<SpeechSpan>(tuning);
  final heard = <SpeechSpan>[];
  detector?.seconds = 0;
  for (final span in spans) {
    final pieces = splitter?.split(span) ?? [span];
    score.spanSeconds += span.samples.length / _rate;
    _scoreSpan(score, reference.turns, span, pieces);

    for (final piece in pieces) {
      final voice = voiceOf(piece);
      if (voice == null) continue;
      heard.add(piece);
      archive.hear(
        piece,
        voice.whole,
        lengthOf(piece),
        halvesApart: voice.apart,
      );
    }
  }
  final lines = [
    for (final piece in heard)
      if (archive.voiceOf(piece) case final id?)
        Turn(piece.start / _rate, piece.end / _rate, '$id'),
  ];
  return score
    ..splitSeconds = detector?.seconds ?? 0
    ..voices = archive.voices
    ..labelError = diarizationErrorRate(reference.turns, lines);
}

void _scoreSpan(
  _Score score,
  List<Turn> reference,
  SpeechSpan span,
  List<SpeechSpan> pieces,
) {
  final length = span.samples.length;
  final voices = <String, int>{};
  final turns = [
    for (final turn in reference)
      if ((turn.end * _rate).round() > span.start &&
          (turn.start * _rate).round() < span.end)
        VoiceTurn(
          start: math.max(0, (turn.start * _rate).round() - span.start),
          end: math.min(length, (turn.end * _rate).round() - span.start),
          voice: voices.putIfAbsent(turn.speaker, () => voices.length),
        ),
  ];

  final every = voiceChangeCuts(turns, length: length, minPiece: 0);
  final possible = voiceChangeCuts(
    turns,
    length: length,
    minPiece: _tuning.minDecodeSamples,
  );
  final cuts = [for (final piece in pieces.skip(1)) piece.start - span.start];
  bool near(int a, int b) => (a - b).abs() <= _tolerance * _rate;
  int hits(List<int> changes) =>
      changes.where((change) => cuts.any((cut) => near(cut, change))).length;

  score
    ..changes += possible.length
    ..found += hits(possible)
    ..changesAll += every.length
    ..foundAll += hits(every)
    ..cuts += cuts.length;

  // Who talks most in each piece, on a 10 ms grid.
  const step = _rate ~/ 100;
  final mains = <int?>[];
  for (final piece in pieces) {
    final from = piece.start - span.start;
    final counts = List.filled(voices.length, 0);
    var speech = 0;
    for (var at = from; at < from + piece.samples.length; at += step) {
      final talking = {
        for (final turn in turns)
          if (turn.start <= at && at < turn.end) turn.voice,
      };
      if (talking.isEmpty) continue;
      speech++;
      if (talking.length == 1) score.singleSeconds += 0.01;
      for (final voice in talking) {
        counts[voice]++;
      }
    }
    final most = counts.fold(0, math.max);
    mains.add(speech == 0 ? null : counts.indexOf(most));
    score
      ..speechSeconds += speech / 100
      ..mainSeconds += most / 100;
  }
  for (final (i, cut) in cuts.indexed) {
    if (every.any((change) => near(cut, change)) &&
        mains[i] != null &&
        mains[i + 1] != null &&
        mains[i] != mains[i + 1]) {
      score.rightCuts++;
    }
    if (mains[i] != null && mains[i] == mains[i + 1]) score.halved++;
  }
}
