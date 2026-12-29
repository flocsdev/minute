// Measures speaker models on the set tool/fetch_speaker_eval.sh builds.
//
// Usage:
//   dart run tool/speaker_eval.dart [--snr 15] [--diarize all|<file>,...]
//       [--thresholds 0.9,1.0,...] [--diarize-only true]
//       [--segmentation pyannote-segmentation-3-0.int8.onnx]
//       [--models <file>,...] [--jobs 4]
//       [--meetings synthetic|ami-dev-far|...] [--min-cluster 8]
//
// Two measurements, one per question the app asks:
//
// * **Verification.** Every pair of utterances, at full length and cut to 3 s
//   and 1.5 s from the middle (live VAD segments are often that short). For
//   each model: the equal-error rate, and the cosine distance at which
//   different people are judged the same voice 1% and 0.1% of the time — the
//   number `ModelSpec.matchDistanceThreshold` should come from — with how
//   often one person is split in two at that distance.
//
// * **Separation.** Re-detect speakers' own pipeline (pyannote segmentation +
//   the embedder + sherpa's clustering) on synthetic 2-6 voice meetings, with
//   the speaker count given and with clustering thresholds 0.3-0.9. Scored as
//   diarization error rate: missed speech + false alarm + confusion over all
//   reference speech, 10 ms frames, no collar, overlap counted, clusters
//   mapped to speakers greedily by overlap (which can only overstate DER).
//   On the synthetic meetings, or on a set of real ones (`--meetings`, the
//   names of tool/turn_split_eval.dart). With `--min-cluster`, every row is
//   scored a second time without the voices that have less speech than that:
//   the ones Re-detect leaves without a name when nobody known matches them
//   (`ModelSpec.minimumEnrollEvidence`). A voice needs that much twice, as in
//   the app: in the lines it is given, which are made here by the app's own
//   `SpeechFinder` and `TurnSplitter`, and in what is stored as its samples,
//   its turns without those too short to embed.
//
// Runs on the dev machine against the macOS sherpa library from the pub
// cache. The numbers rank models and set thresholds; LibriSpeech is cleaner
// than a phone in a room, so they are not a promise about one.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:minute/features/capture/asr/turn_splitter.dart';
import 'package:minute/features/speakers/embedded_audio.dart';
import 'package:minute/features/speakers/speaker_resolver.dart';
import 'package:minute/features/speakers/turn_assignment.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'eval_support.dart';

const _segmentationFiles = {
  'pyannote-segmentation-3-0.int8.onnx',
  'pyannote-segmentation-3-0.fp32.onnx',
};
const _crops = <double?>[null, 3.0, 1.5];
const _defaultThresholds = [0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9];

Future<void> main(List<String> args) async {
  final options = parseOptions(args);
  final root = Directory.current.path;
  final work = '$root/build/speaker-eval';
  final set = '$work/set';
  final modelsDir = '$work/models';
  if (!File('$set/utterances.tsv').existsSync()) {
    stderr.writeln('no eval set; run tool/fetch_speaker_eval.sh first');
    exit(66);
  }

  final library = options['sherpa-lib'] ?? sherpaLibrary(root);
  final snr = double.tryParse(options['snr'] ?? '');
  final jobs = int.tryParse(options['jobs'] ?? '') ?? 4;
  // What Re-detect segments with. The catalog ships fp32: int8 went deaf on
  // a real phone recording (docs/eng/15-speaker-models-plan.md §3.4).
  final segmentationFile =
      options['segmentation'] ?? 'pyannote-segmentation-3-0.fp32.onnx';
  final thresholds =
      options['thresholds']?.split(',').map(double.parse).toList() ??
      _defaultThresholds;
  // Verification is skipped with --diarize-only, for a second sweep.
  final verify = options['diarize-only'] != 'true';
  final models =
      options['models']?.split(',') ??
            [
              for (final entry in Directory(modelsDir).listSync())
                if (entry is File &&
                    entry.path.endsWith('.onnx') &&
                    !_segmentationFiles.contains(entry.uri.pathSegments.last) &&
                    !entry.path.endsWith('silero_vad.onnx'))
                  entry.uri.pathSegments.last,
            ]
        ..sort();

  print('# Speaker eval · ${snr == null ? 'clean' : '$snr dB SNR'}\n');
  final results = <String, Object?>{'snr': snr, 'models': {}};

  // ── Verification ──────────────────────────────────────────────────────────
  final utterances = [
    for (final line in File('$set/utterances.tsv').readAsLinesSync())
      if (line.trim().isNotEmpty) line.split('\t'),
  ];
  final verification = await runPool(jobs, [
    if (verify)
      for (final model in models)
        () => Isolate.run(
          () => _embedAll(
            library: library,
            model: '$modelsDir/$model',
            wavs: [for (final u in utterances) '$set/utterances/${u[0]}.wav'],
            snr: snr,
          ),
        ),
  ]);

  if (verify) {
    print(
      '## Verification — ${utterances.length} utterances, '
      '${utterances.map((u) => u[1]).toSet().length} speakers\n',
    );
    print(
      '| model | dim | length | EER | at EER | FMR 1% → dist · split '
      '| FMR 0.1% → dist · split | ms/utt |',
    );
    print('|---|---|---|---|---|---|---|---|');
    final speakers = [for (final u in utterances) u[1]];
    for (final (index, model) in models.indexed) {
      final run = verification[index];
      final perCrop = <String, Object?>{};
      for (final (c, crop) in _crops.indexed) {
        final scores = _pairScores(run.embeddings[c], speakers);
        final eer = _eer(scores);
        final at1 = _atFalseMerge(scores, 0.01);
        final at01 = _atFalseMerge(scores, 0.001);
        final label = crop == null ? 'full' : '${crop}s';
        perCrop[label] = {
          'eer': eer.rate,
          'eerDistance': eer.distance,
          'fmr1Distance': at1.distance,
          'fmr1Split': at1.splitRate,
          'fmr01Distance': at01.distance,
          'fmr01Split': at01.splitRate,
          'sameMedian': scores.sameMedian,
          'differentMedian': scores.differentMedian,
          'missing': run.missing[c],
        };
        print(
          '| $model | ${run.dim} | $label | ${percent(eer.rate)} '
          '| ${eer.distance.toStringAsFixed(3)} '
          '| ${at1.distance.toStringAsFixed(3)} · ${percent(at1.splitRate)} '
          '| ${at01.distance.toStringAsFixed(3)} · ${percent(at01.splitRate)} '
          '| ${c == 0 ? run.msPerUtterance.toStringAsFixed(0) : ''} |',
        );
      }
      (results['models'] as Map)[model] = {
        'dim': run.dim,
        'msPerUtterance': run.msPerUtterance,
        'verification': perCrop,
      };
    }
  }

  // ── Separation ────────────────────────────────────────────────────────────
  final diarize = switch (options['diarize']) {
    null => const <String>[],
    'all' => models,
    final list => list.split(','),
  };
  if (diarize.isEmpty) {
    _write(work, snr, results, separationOnly: !verify);
    return;
  }

  final minCluster = double.tryParse(options['min-cluster'] ?? '');
  final meetingSet = options['meetings'] ?? 'synthetic';
  final meetingsDir = Directory(
    meetingSet == 'synthetic' ? '$set/meetings' : '$work/ami/$meetingSet',
  );
  if (!meetingsDir.existsSync()) {
    stderr.writeln('no $meetingSet set; run tool/fetch_speaker_eval.sh first');
    exit(66);
  }
  final meetings = [
    for (final entry in meetingsDir.listSync())
      if (entry is File && entry.path.endsWith('.wav'))
        entry.path.substring(0, entry.path.length - 4),
  ]..sort();
  final references = {
    for (final meeting in meetings) meeting: readTurns('$meeting.tsv'),
  };

  final tasks = <_DiarizeTask>[
    for (final model in diarize)
      for (final meeting in meetings) ...[
        _DiarizeTask(model, meeting, references[meeting]!.speakers, null),
        for (final t in thresholds) _DiarizeTask(model, meeting, null, t),
      ],
  ];
  final outcomes = await runPool(jobs, [
    for (final task in tasks)
      () => Isolate.run(
        () => _diarizeOne(
          library: library,
          segmentation: '$modelsDir/$segmentationFile',
          embedding: '$modelsDir/${task.model}',
          wav: '${task.meeting}.wav',
          count: task.count,
          threshold: task.threshold ?? 0.5,
          snr: snr,
        ),
      ),
  ]);

  // Only the floor looks at the lines, and making them is slow.
  final transcripts = [
    if (minCluster != null)
      for (final model in diarize)
        for (final meeting in meetings) (model: model, meeting: meeting),
  ];
  final lines = Map.fromIterables(
    transcripts,
    await runPool(jobs, [
      for (final (:model, :meeting) in transcripts)
        () => Isolate.run(
          () => _linesOf(
            library: library,
            vad: '$modelsDir/silero_vad.onnx',
            segmentation: '$modelsDir/$segmentationFile',
            speaker: '$modelsDir/$model',
            splitThreshold: speakerModelTunings.containsKey(model)
                ? speakerTurnSplitThreshold
                : null,
            wav: '$meeting.wav',
            snr: snr,
          ),
        ),
    ]),
  );

  print(
    '\n## Separation — $meetingSet, ${meetings.length} meetings, '
    '${meetings.map((m) => references[m]!.speakers).join('/')} voices\n',
  );
  print(
    '| model | clustering | mean DER | worst DER | voices found (true) '
    '| RTF |',
  );
  print('|---|---|---|---|---|---|');
  for (final model in diarize) {
    final rows = <String, Object?>{};
    for (final mode in [null, ...thresholds]) {
      for (final floor in [null, ?minCluster]) {
        final ders = <double>[];
        final found = <String>[];
        var rtf = 0.0;
        for (final (i, task) in tasks.indexed) {
          if (task.model != model || task.threshold != mode) continue;
          final outcome = floor == null
              ? outcomes[i]
              : outcomes[i].withoutVoicesUnder(
                  floor,
                  lines[(model: model, meeting: task.meeting)] ?? const [],
                );
          final reference = references[task.meeting]!;
          ders.add(diarizationErrorRate(reference.turns, outcome.turns));
          found.add('${outcome.speakers}(${reference.speakers})');
          rtf += outcome.rtf;
        }
        if (ders.isEmpty) continue;
        final mean = ders.reduce((a, b) => a + b) / ders.length;
        final worst = ders.reduce(math.max);
        final label = [
          mode == null ? 'count given' : 'threshold $mode',
          if (floor != null) 'voices of $floor s or more',
        ].join(' · ');
        rows[label] = {'meanDer': mean, 'worstDer': worst, 'found': found};
        print(
          '| $model | $label | ${percent(mean)} | ${percent(worst)} '
          '| ${found.join(' ')} | ${(rtf / ders.length).toStringAsFixed(3)} |',
        );
      }
    }
    final entry = (results['models'] as Map)[model] as Map? ?? {};
    entry['separation'] = rows;
    (results['models'] as Map)[model] = entry;
  }
  _write(work, snr, results, separationOnly: !verify);
}

// ── Embedding ───────────────────────────────────────────────────────────────

class _EmbedRun {
  _EmbedRun(this.dim, this.embeddings, this.missing, this.msPerUtterance);

  final int dim;

  /// Per crop, per utterance; null where the extractor had too little audio.
  final List<List<Float32List?>> embeddings;
  final List<int> missing;
  final double msPerUtterance;
}

_EmbedRun _embedAll({
  required String library,
  required String model,
  required List<String> wavs,
  required double? snr,
}) {
  sherpa.initBindings(library);
  final extractor = sherpa.SpeakerEmbeddingExtractor(
    config: sherpa.SpeakerEmbeddingExtractorConfig(
      model: model,
      numThreads: 1,
      debug: false,
    ),
  );
  final noise = math.Random(1);
  final out = [for (final _ in _crops) <Float32List?>[]];
  final missing = [for (final _ in _crops) 0];
  final clock = Stopwatch();
  var timed = 0;
  try {
    for (final wav in wavs) {
      final wave = sherpa.readWave(wav);
      final samples = snr == null
          ? wave.samples
          : noisy(wave.samples, snr, noise);
      for (final (c, crop) in _crops.indexed) {
        final piece = crop == null
            ? samples
            : _middle(samples, crop, wave.sampleRate);
        if (crop == null) clock.start();
        final stream = extractor.createStream();
        Float32List? embedding;
        try {
          stream.acceptWaveform(samples: piece, sampleRate: wave.sampleRate);
          stream.inputFinished();
          if (extractor.isReady(stream)) {
            final computed = extractor.compute(stream);
            if (computed.isNotEmpty) embedding = computed;
          }
        } finally {
          stream.free();
        }
        if (crop == null) {
          clock.stop();
          timed++;
        }
        if (embedding == null) missing[c]++;
        out[c].add(embedding);
      }
    }
    return _EmbedRun(
      extractor.dim,
      out,
      missing,
      clock.elapsedMilliseconds / math.max(1, timed),
    );
  } finally {
    extractor.free();
  }
}

Float32List _middle(Float32List samples, double seconds, int rate) {
  final length = (seconds * rate).round();
  if (samples.length <= length) return samples;
  final start = (samples.length - length) ~/ 2;
  return Float32List.sublistView(samples, start, start + length);
}

// ── Verification scoring ────────────────────────────────────────────────────

class _Scores {
  _Scores(this.same, this.different);

  /// Cosine distances, sorted ascending.
  final List<double> same;
  final List<double> different;

  double get sameMedian => same.isEmpty ? double.nan : same[same.length ~/ 2];
  double get differentMedian =>
      different.isEmpty ? double.nan : different[different.length ~/ 2];
}

_Scores _pairScores(List<Float32List?> embeddings, List<String> speakers) {
  final same = <double>[];
  final different = <double>[];
  final units = [for (final e in embeddings) e == null ? null : l2Normalize(e)];
  for (var i = 0; i < units.length; i++) {
    final a = units[i];
    if (a == null) continue;
    for (var j = i + 1; j < units.length; j++) {
      final b = units[j];
      if (b == null) continue;
      final d = cosineDistance(a, b);
      (speakers[i] == speakers[j] ? same : different).add(d);
    }
  }
  return _Scores(same..sort(), different..sort());
}

/// Fraction of [sorted] at or below [x].
double _fractionAtOrBelow(List<double> sorted, double x) {
  var lo = 0;
  var hi = sorted.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (sorted[mid] <= x) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return sorted.isEmpty ? 0 : lo / sorted.length;
}

({double rate, double distance}) _eer(_Scores s) {
  // Sweep the candidate thresholds; at the crossing, merges (different pairs
  // under the line) equal splits (same pairs over it).
  var best = (rate: 1.0, distance: 0.0, gap: double.infinity);
  for (var t = 0.0; t <= 2.0; t += 0.001) {
    final merge = _fractionAtOrBelow(s.different, t);
    final split = 1 - _fractionAtOrBelow(s.same, t);
    final gap = (merge - split).abs();
    if (gap < best.gap) {
      best = (rate: (merge + split) / 2, distance: t, gap: gap);
    }
  }
  return (rate: best.rate, distance: best.distance);
}

/// The largest distance at which at most [rate] of different-speaker pairs
/// fall under the line, and how many same-speaker pairs are left over it.
({double distance, double splitRate}) _atFalseMerge(_Scores s, double rate) {
  final index = (s.different.length * rate).floor();
  final distance = index == 0
      ? s.different.first - 1e-6
      : s.different[index - 1];
  return (
    distance: distance,
    splitRate: 1 - _fractionAtOrBelow(s.same, distance),
  );
}

// ── Separation ──────────────────────────────────────────────────────────────

class _DiarizeTask {
  _DiarizeTask(this.model, this.meeting, this.count, this.threshold);

  final String model;
  final String meeting;
  /// Null where the clustering decides.
  final int? count;

  /// Null for the run that is given the count.
  final double? threshold;
}

class _DiarizeOutcome {
  _DiarizeOutcome(this.spans, this.rtf);

  /// In whole milliseconds, as the app has them.
  final List<SpeakerSpan> spans;
  final double rtf;

  int get speakers => spans.map((s) => s.speaker).toSet().length;

  List<Turn> get turns => [
    for (final span in spans)
      Turn(
        span.start.inMilliseconds / 1000,
        span.end.inMilliseconds / 1000,
        '${span.speaker}',
      ),
  ];

  /// `DiarizationService`'s rule for founding a voice, when nobody is known.
  _DiarizeOutcome withoutVoicesUnder(
    double seconds,
    List<AssignableSegment> lines,
  ) {
    final floor = Duration(milliseconds: (seconds * 1000).round());
    final given = <int, Duration>{};
    final assignments = assignTurns(segments: lines, spans: spans);
    for (final line in lines) {
      if (assignments[line.id] case final speaker?) {
        given[speaker] =
            (given[speaker] ?? Duration.zero) + (line.end - line.start);
      }
    }
    final stored = <int, Duration>{};
    for (final span in spans) {
      final length = span.end - span.start;
      if (length < minimumEmbeddedTurn) continue;
      stored[span.speaker] = (stored[span.speaker] ?? Duration.zero) + length;
    }
    bool founds(int speaker) => [
      given[speaker],
      stored[speaker],
    ].every((speech) => speech != null && speech >= floor);
    return _DiarizeOutcome([
      for (final span in spans)
        if (founds(span.speaker)) span,
    ], rtf);
  }
}

/// The lines the app's transcript of [wav] would have, before the recogniser
/// drops the ones it finds no words in.
List<AssignableSegment> _linesOf({
  required String library,
  required String vad,
  required String segmentation,
  required String speaker,
  required double? splitThreshold,
  required String wav,
  required double? snr,
}) {
  sherpa.initBindings(library);
  final pieces = speechPieces(
    vad: vad,
    segmentation: segmentation,
    speaker: speaker,
    splitThreshold: splitThreshold,
    samples: _meetingAudio(wav, snr),
  );
  return [
    for (final (i, piece) in pieces.indexed)
      AssignableSegment(
        id: i,
        start: Duration(milliseconds: piece.startMs),
        end: Duration(milliseconds: piece.startMs) + lengthOf(piece),
      ),
  ];
}

/// The same noise every time, so the lines and the turns are of one recording.
Float32List _meetingAudio(String wav, double? snr) {
  final samples = sherpa.readWave(wav).samples;
  return snr == null ? samples : noisy(samples, snr, math.Random(2));
}

_DiarizeOutcome _diarizeOne({
  required String library,
  required String segmentation,
  required String embedding,
  required String wav,
  required int? count,
  required double threshold,
  required double? snr,
}) {
  sherpa.initBindings(library);
  final engine = diarizer(
    segmentation: segmentation,
    speaker: embedding,
    count: count,
    threshold: threshold,
  );
  try {
    final samples = _meetingAudio(wav, snr);
    final clock = Stopwatch()..start();
    final segments = engine.process(samples: fillLastWindow(samples));
    clock.stop();
    return _DiarizeOutcome([
      for (final s in segments)
        SpeakerSpan(
          start: Duration(milliseconds: (s.start * 1000).round()),
          end: Duration(milliseconds: (s.end * 1000).round()),
          speaker: s.speaker,
        ),
    ], clock.elapsedMilliseconds / 1000 / (samples.length / evalSampleRate));
  } finally {
    engine.free();
  }
}

// ── Plumbing ────────────────────────────────────────────────────────────────

void _write(
  String work,
  double? snr,
  Map<String, Object?> results, {
  bool separationOnly = false,
}) {
  // A separation-only sweep gets its own file rather than replacing a full
  // run's.
  final name = [
    'results',
    snr == null ? 'clean' : '${snr}db',
    if (separationOnly) 'separation',
  ].join('-');
  final file = File('$work/$name.json');
  file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
  print('\nwritten: ${file.path}');
}
