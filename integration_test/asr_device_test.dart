/// The transcription device gate, as a runnable measurement.
///
/// It downloads the real models, loads them in the real ASR isolate, feeds real
/// speech through the real Silero VAD, and writes the resulting segments to a
/// real drift database.
///
/// ```sh
/// flutter drive --driver=test_driver/integration_test.dart \
///   --target=integration_test/asr_device_test.dart --profile -d <device>
/// ```
///
/// **Profile or release, on a physical device.** Debug builds run the JIT and
/// simulators have desktop CPUs with no thermal throttling; both report a
/// real-time factor that is not true. The gate is **RTF ≤ 0.25** on a mid-range
/// Android and a 6 GB iPhone (`docs/eng/07-testing.md` §3).
///
/// Needs network on first run: the models are 226 MiB and are never bundled.
// The measured numbers are the deliverable, and they have to survive a release
// build where the logger is not visible.
// ignore_for_file: avoid_print
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_downloader.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/capture/asr/sherpa_asr_isolate.dart';
import 'package:minute/features/capture/audio/pcm.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'support/device_models.dart';

/// The fixture is ~7 s; repeated to clear the 60 s the gate asks for.
const int _repeats = 9;

/// Fed in ~128 ms buffers, as the real capture path does — a VAD handed one
/// enormous buffer is not the VAD being tested.
const int _bufferSamples = 2048;

const String _fixtureUrl =
    'https://huggingface.co/csukuangfj/'
    'sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2025-09-09/'
    'resolve/main/test_wavs/en.wav';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late SherpaAsrIsolate engine;

  tearDownAll(() async => engine.dispose());

  testWidgets('device gate: VAD-segmented transcription throughput',
      (tester) async {
    // ── models ──────────────────────────────────────────────────────────
    print('── models ──');
    final ready = await deviceModels.ensureAll(
      const [sileroVad, senseVoiceSmallInt8],
      onProgress: (download) {
        final progress = download.progress;
        if (progress.receivedBytes == progress.totalBytes) {
          print('  ${progress.modelName}: ${progress.byteSummary}');
        }
      },
    );
    expect(ready.isOk, isTrue, reason: '${ready.failureOrNull}');

    final paths = AsrModelPaths.senseVoice(
      modelId: senseVoiceSmallInt8.id,
      modelPath: (await ModelDownloader.fileFor(
        senseVoiceSmallInt8,
        senseVoiceSmallInt8.assetNamed('model.int8.onnx'),
      )).path,
      tokensPath: (await ModelDownloader.fileFor(
        senseVoiceSmallInt8,
        senseVoiceSmallInt8.assetNamed('tokens.txt'),
      )).path,
      vadModelPath: (await ModelDownloader.fileFor(
        sileroVad,
        sileroVad.primary,
      )).path,
    );

    // ── load ────────────────────────────────────────────────────────────
    engine = SherpaAsrIsolate();
    final loadTime = await engine.load(paths);
    print('MEASURED model load: ${loadTime.inMilliseconds} ms');
    expect(loadTime, greaterThan(Duration.zero));

    // Model residency must survive across recordings. A non-zero second load
    // means the isolate died and the cost is being paid again.
    final reload = await engine.load(paths);
    print('MEASURED second load: ${reload.inMilliseconds} ms (must be 0)');
    expect(reload, Duration.zero);

    // ── audio ───────────────────────────────────────────────────────────
    final oneTake = _readWav(await _fixture());
    final samples = Float32List(oneTake.length * _repeats);
    for (var i = 0; i < _repeats; i++) {
      samples.setRange(i * oneTake.length, (i + 1) * oneTake.length, oneTake);
    }
    final audioSeconds = samples.length / 16000;
    print('── audio: ${audioSeconds.toStringAsFixed(1)} s ──');
    expect(audioSeconds, greaterThanOrEqualTo(60));

    // ── record ──────────────────────────────────────────────────────────
    final chunkDir = Directory(
      p.join((await getTemporaryDirectory()).path, 'gate_chunks'),
    );
    await chunkDir.create(recursive: true);

    final db = AppDatabase.memory();
    addTearDown(db.close);
    final repo = DriftRecordingRepository(db);
    final recording = await repo.startRecording(
      uuid: 'gate-${DateTime.now().millisecondsSinceEpoch}',
      title: 'Device gate',
      startedAt: DateTime.now(),
      asrModelId: senseVoiceSmallInt8.id,
      effectiveSampleRate: 16000,
    );

    var nextIdx = 0;
    String? headerCheck;
    var chunkBytes = 0;

    final subscription = engine.results.listen((output) async {
      headerCheck ??= output.headerCheck;
      chunkBytes += output.wavBytesWritten;
      if (output.segments.isEmpty) return;
      await repo.appendSegments(recording.id, [
        for (final segment in output.segments)
          NewSegment(
            idx: nextIdx++,
            start: segment.start,
            end: segment.end,
            text: segment.text,
            isGap: segment.isGap,
          ),
      ]);
    });

    await engine.beginRecording(wavDirectory: chunkDir.path);

    final wall = Stopwatch()..start();
    for (var i = 0; i < samples.length; i += _bufferSamples) {
      final end = (i + _bufferSamples).clamp(0, samples.length);
      engine.feed(Float32List.sublistView(samples, i, end));
      // Yield, so the isolate gets to run rather than being handed the whole
      // recording in one synchronous burst.
      await Future<void>.delayed(Duration.zero);
    }
    final summary = await engine.endRecording();
    wall.stop();
    await subscription.cancel();

    // ── the gate ────────────────────────────────────────────────────────
    print('════════════════════════════════════════');
    print('MEASURED audio in:      ${summary.audioIn.inMilliseconds} ms');
    print('MEASURED speech:        ${summary.speechDecoded.inMilliseconds} ms '
        '(${(summary.speechFraction * 100).toStringAsFixed(0)}%)');
    print('MEASURED compute:       ${summary.computeTime.inMilliseconds} ms');
    print('MEASURED wall clock:    ${wall.elapsedMilliseconds} ms');
    print('MEASURED RTF:           '
        '${summary.realTimeFactor.toStringAsFixed(4)}  (gate ≤ 0.25)');
    print('MEASURED decode RTF:    '
        '${summary.decodeRealTimeFactor.toStringAsFixed(4)}');
    print('MEASURED chunks:        ${summary.chunksWritten} '
        '($chunkBytes bytes)');
    print('MEASURED wav round-trip: $headerCheck');
    print('════════════════════════════════════════');

    final stored = await repo.segmentsOf(recording.id);
    print('MEASURED segments: ${stored.length}');
    for (final segment in stored) {
      print(
        '  [${segment.start.inMilliseconds}–${segment.end.inMilliseconds} ms] '
        '${segment.text}',
      );
    }

    // sherpa's writer and reader must agree, or every transcript is quietly
    // wrong and nothing else would say so.
    expect(headerCheck, startsWith('OK'));

    // 30 s of 16 kHz mono as 16-bit PCM, plus a 44-byte header, per chunk.
    expect(chunkBytes, greaterThan(0));

    expect(stored, isNotEmpty);
    for (final segment in stored) {
      expect(segment.start, lessThan(segment.end));
      expect(segment.text.trim(), isNotEmpty);
      expect(
        segment.end.inMilliseconds,
        lessThanOrEqualTo(summary.audioIn.inMilliseconds + 1000),
      );
    }
    for (var i = 1; i < stored.length; i++) {
      expect(
        stored[i].start,
        greaterThanOrEqualTo(stored[i - 1].start),
        reason: 'segments must advance along the timeline',
      );
    }

    // VAD segmentation, not a fixed grid: with 9 repeats of a 7-second
    // utterance there should be several segments, and none should be pinned to
    // a 30-second boundary.
    expect(
      stored.length,
      greaterThan(1),
      reason: 'the VAD should have found more than one utterance',
    );
    expect(
      summary.speechFraction,
      lessThan(1.0),
      reason: 'silence must not be decoded',
    );

    expect(summary.realTimeFactor, lessThanOrEqualTo(0.25), reason: 'RTF gate');

    await chunkDir.delete(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 30)));

  testWidgets('device gate: what speaker embedding costs', (tester) async {
    // Phase 3b puts a third model in the ASR isolate and runs it once per
    // utterance. Whether that is affordable is a measurement, not an opinion —
    // and it is being asked while transcription quality is under scrutiny, so
    // the honest thing is to report the delta rather than assume it is small.
    await deviceModels.ensureAll(const [
      sileroVad,
      senseVoiceSmallInt8,
      defaultSpeakerModel,
    ]);

    final base = AsrModelPaths.senseVoice(
      modelId: senseVoiceSmallInt8.id,
      modelPath: (await ModelDownloader.fileFor(
        senseVoiceSmallInt8,
        senseVoiceSmallInt8.assetNamed('model.int8.onnx'),
      )).path,
      tokensPath: (await ModelDownloader.fileFor(
        senseVoiceSmallInt8,
        senseVoiceSmallInt8.assetNamed('tokens.txt'),
      )).path,
      vadModelPath: (await ModelDownloader.fileFor(
        sileroVad,
        sileroVad.primary,
      )).path,
    );
    final speakerPath = (await ModelDownloader.fileFor(
      defaultSpeakerModel,
      defaultSpeakerModel.primary,
    )).path;

    final oneTake = _readWav(await _fixture());
    final samples = Float32List(oneTake.length * _repeats);
    for (var i = 0; i < _repeats; i++) {
      samples.setRange(i * oneTake.length, (i + 1) * oneTake.length, oneTake);
    }

    /// Runs the whole fixture through a fresh isolate and reports the summary.
    Future<AsrSummary> run(AsrModelPaths paths) async {
      final isolate = SherpaAsrIsolate();
      try {
        await isolate.load(paths);
        var embedded = 0;
        final subscription = isolate.results.listen((output) {
          for (final segment in output.segments) {
            if (segment.embedding != null) embedded++;
          }
        });
        await isolate.beginRecording();
        for (var i = 0; i < samples.length; i += _bufferSamples) {
          final end = (i + _bufferSamples).clamp(0, samples.length);
          isolate.feed(Float32List.sublistView(samples, i, end));
          await Future<void>.delayed(Duration.zero);
        }
        final summary = await isolate.endRecording();
        await subscription.cancel();
        if (paths.speakerModelPath != null) {
          print('MEASURED embedded segments: $embedded');
          expect(embedded, greaterThan(0), reason: 'the extractor ran');
        }
        return summary;
      } finally {
        await isolate.dispose();
      }
    }

    final without = await run(base);
    final with_ = await run(
      AsrModelPaths.senseVoice(
        modelId: base.modelId,
        modelPath: base.requirePath(AsrAssetRole.model),
        tokensPath: base.requirePath(AsrAssetRole.tokens),
        vadModelPath: base.vadModelPath,
        speakerModelPath: speakerPath,
      ),
    );

    final delta = with_.realTimeFactor - without.realTimeFactor;
    print('');
    print('════ EMBEDDING COST ════');
    print('RTF without:  ${without.realTimeFactor.toStringAsFixed(4)}');
    print('RTF with:     ${with_.realTimeFactor.toStringAsFixed(4)}');
    print('delta:        ${delta.toStringAsFixed(4)}');
    print('gate:         ≤ 0.25 with embedding on');
    print('════════════════════════');

    // The Phase 1 gate still stands, now with a third model in the loop. If
    // this fails, attribution is gated rather than shipped — a transcript that
    // arrives late is worse than one that does not name its speakers.
    expect(
      with_.realTimeFactor,
      lessThanOrEqualTo(0.25),
      reason: 'RTF gate, with embedding',
    );
    expect(
      with_.segmentCount,
      without.segmentCount,
      reason: 'embedding must not change what the VAD and recognizer produce',
    );
  }, timeout: const Timeout(Duration(minutes: 30)));
}

/// Downloads the speech fixture once per device.
Future<File> _fixture() async {
  final dir = await getApplicationSupportDirectory();
  final file = File(p.join(dir.path, 'gate_en.wav'));
  if (file.existsSync() && file.lengthSync() > 0) return file;

  final response = await Dio().get<List<int>>(
    _fixtureUrl,
    options: Options(responseType: ResponseType.bytes),
  );
  await file.writeAsBytes(response.data ?? const []);
  return file;
}

/// Minimal 16-bit mono WAV reader. sherpa's own `readWave` is FFI and only
/// available inside the ASR isolate.
Float32List _readWav(File file) {
  final bytes = file.readAsBytesSync();
  final view = ByteData.view(bytes.buffer, bytes.offsetInBytes, bytes.length);

  var offset = 12; // past "RIFF" + size + "WAVE"
  while (offset + 8 <= bytes.length) {
    final id = String.fromCharCodes(bytes.sublist(offset, offset + 4));
    final size = view.getUint32(offset + 4, Endian.little);
    if (id == 'data') {
      return pcm16ToFloat32(
        Uint8List.view(bytes.buffer, bytes.offsetInBytes + offset + 8, size),
      );
    }
    offset += 8 + size + (size.isOdd ? 1 : 0);
  }
  throw StateError('no data chunk in ${file.path}');
}
