/// The speaker isolates against real sherpa-onnx, on the dev machine.
///
/// Every other speaker test fakes the isolate. That is how Re-detect speakers
/// shipped handing a *directory* to `readWave`: the fake never read audio. This
/// runs the real `diarize`, `embedVoices` and turn detector over a recording split into
/// thirty-second chunks, the way kept audio is stored.
///
/// Opt-in: skipped unless `tool/fetch_speaker_eval.sh` has built the eval set
/// and fetched the models, and only on macOS, where the pub cache has the
/// sherpa library. Nothing here touches the network.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/features/capture/asr/turn_splitter.dart';
import 'package:minute/features/capture/asr/vad_segmenter.dart';
import 'package:minute/features/speakers/diarization_isolate.dart';
import 'package:minute/features/speakers/recording_timeline.dart';
import 'package:minute/features/speakers/speaker_resolver.dart';
import 'package:minute/features/speakers/voice_learning_isolate.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

const _work = 'build/speaker-eval';
const _meeting = '$_work/set/meetings/meeting-3v-1';
const _model =
    '$_work/models/3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx';
const _segmentation = '$_work/models/pyannote-segmentation-3-0.fp32.onnx';

String? _sherpaLibrary() {
  if (!Platform.isMacOS) return null;
  final lock = File('pubspec.lock').readAsStringSync();
  final version = RegExp(
    r'sherpa_onnx_macos:[\s\S]*?version: "([^"]+)"',
  ).firstMatch(lock)?.group(1);
  final home =
      Platform.environment['PUB_CACHE'] ??
      '${Platform.environment['HOME']}/.pub-cache';
  final dir = '$home/hosted/pub.dev/sherpa_onnx_macos-$version/macos';
  return Directory(dir).existsSync() ? dir : null;
}

/// The cuts in one voice followed by another with 0.3 s between, where the
/// second begins, and the cuts in one voice followed by itself.
(List<int>, int, List<int>) _cutPairs(
  String library,
  double threshold,
  List<String> wavs,
) {
  sherpa.initBindings(library);
  final [a, b, aAgain] = [
    for (final wav in wavs) sherpa.readWave(wav).samples,
  ];
  final splitter = TurnSplitter.fromTuning(
    const VadTuning(),
    SherpaTurnDetector(
      segmentationModelPath: _segmentation,
      speakerModelPath: _model,
      threshold: threshold,
      numThreads: 2,
    ),
  );
  List<int> cuts(Float32List one, Float32List two) {
    final samples = Float32List(one.length + 4800 + two.length)
      ..setAll(0, one)
      ..setAll(one.length + 4800, two);
    return [
      for (final piece
          in splitter
              .split(SpeechSpan(start: 0, samples: samples, startMs: 0))
              .skip(1))
        piece.start,
    ];
  }

  try {
    return (cuts(a, b), a.length + 2400, cuts(a, aAgain));
  } finally {
    splitter.free();
  }
}

void main() {
  final library = _sherpaLibrary();
  final ready =
      library != null &&
      File('$_meeting.wav').existsSync() &&
      File(_model).existsSync() &&
      File(_segmentation).existsSync();
  final skip = ready ? null : 'run tool/fetch_speaker_eval.sh first (macOS)';

  late Directory chunks;
  late List<(double, double, String)> reference;

  setUpAll(() async {
    if (!ready) return;
    chunks = await Directory.systemTemp.createTemp('minute-chunks');
    // The app's chunk layout: chunk_00000.wav, 30 s each.
    final split = await Process.run('ffmpeg', [
      '-v', 'error', '-y', '-i', '$_meeting.wav', //
      '-f', 'segment', '-segment_time', '30', '-c', 'copy',
      '${chunks.path}/chunk_%05d.wav',
    ]);
    expect(split.exitCode, 0, reason: '${split.stderr}');
    reference = [
      for (final line in File('$_meeting.tsv').readAsLinesSync())
        if (line.isNotEmpty)
          (
            double.parse(line.split('\t')[0]),
            double.parse(line.split('\t')[1]),
            line.split('\t')[2],
          ),
    ];
  });

  tearDownAll(() async {
    if (ready) await chunks.delete(recursive: true);
  });

  test(
    'Re-detect reads chunked audio and finds the voices it is told of',
    () async {
      final kept = await keptChunks(chunks.path);
      expect(kept.paths.length, greaterThan(1));

      final result = await diarize(
        DiarizationRequest(
          libraryDirectory: library,
          segmentationModelPath: _segmentation,
          embeddingModelPath: _model,
          chunkPaths: kept.paths,
          expectedSpeakers: 3,
        ),
      );

      expect(result, isA<DiarizationOk>(), reason: '$result');
      final turns = (result as DiarizationOk).turns;
      expect(turns.map((t) => t.speaker).toSet(), hasLength(3));
      // The last turn reaches the end of the last chunk: every chunk was read.
      expect(turns.last.end.inSeconds, greaterThan(reference.last.$2 - 5));
      expect(turns.where((t) => t.embedding != null), isNotEmpty);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'Learn voices embeds spans so one voice is closer to itself',
    () async {
      final kept = await keptChunks(chunks.path);
      final long = [
        for (final r in reference)
          if (r.$2 - r.$1 >= 3) r,
      ].take(8).toList();

      final result = await embedVoices(
        VoiceEmbeddingRequest(
          libraryDirectory: library,
          embeddingModelPath: _model,
          chunkPaths: kept.paths,
          silences: const [],
          spans: [
            for (final r in long)
              (startMs: (r.$1 * 1000).round(), endMs: (r.$2 * 1000).round()),
          ],
        ),
      );

      expect(result, isA<VoiceEmbeddingOk>(), reason: '$result');
      final embeddings = (result as VoiceEmbeddingOk).embeddings;
      final same = <double>[];
      final different = <double>[];
      for (var i = 0; i < long.length; i++) {
        for (var j = i + 1; j < long.length; j++) {
          final a = embeddings[i];
          final b = embeddings[j];
          if (a == null || b == null) continue;
          final d = cosineDistance(l2Normalize(a), l2Normalize(b));
          (long[i].$3 == long[j].$3 ? same : different).add(d);
        }
      }
      expect(same, isNotEmpty);
      expect(different, isNotEmpty);
      double mean(List<double> xs) => xs.reduce((a, b) => a + b) / xs.length;
      expect(mean(same), lessThan(mean(different)));
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'Turn splitting cuts between two people, and not one person in two',
    () async {
      final rows = [
        for (final line in File('$_work/set/utterances.tsv').readAsLinesSync())
          if (line.isNotEmpty) line.split('\t'),
      ];
      // Six to nine seconds each, so two and the pause fit in one utterance.
      List<String> ofSpeaker(String speaker) => [
        for (final row in rows)
          if (row[1] == speaker &&
              double.parse(row[3]) > 6 &&
              double.parse(row[3]) < 9)
            '$_work/set/utterances/${row[0]}.wav',
      ];
      final speakers = rows.map((row) => row[1]).toSet();
      final [first, second, ...] = [
        for (final speaker in speakers)
          if (ofSpeaker(speaker).length >= 2) ofSpeaker(speaker),
      ];

      final threshold = camPlusPlusZhEn.turnSplitThreshold!;
      final (cuts, change, unchanged) = await Isolate.run(
        () => _cutPairs(library!, threshold, [
          first[0],
          second[0],
          first[1],
        ]),
      );

      expect(cuts, hasLength(1));
      expect((cuts.single - change).abs(), lessThan(8000), reason: '$cuts');
      expect(unchanged, isEmpty);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
