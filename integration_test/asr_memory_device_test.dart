/// The recogniser's memory, measured on the phone, one onnxruntime profile per
/// run.
///
/// This is step 2 of `docs/eng/12-native-asr-runtime-plan.md`: replay audio
/// through the real ASR isolate and log the process's footprint after every
/// chunk, so the profiles in `ort_session_profile.dart` can be compared on the
/// device they are for.
///
/// **Run it with `flutter run`, never `flutter drive`.** `flutter drive`
/// uninstalls the app when it finishes, and Android deletes an uninstalled
/// app's data with it — recordings, chunk audio, the database, downloaded
/// models. Learned on 2026-10-06 by losing them. `flutter run --no-resident`
/// installs over the existing app, starts this file in place of `main.dart`,
/// and leaves everything where it was; the results are read from logcat.
///
/// ```sh
/// tool/fetch_asr_eval.sh
/// adb push build/asr-eval/librispeech-clean-15min \
///   /sdcard/Android/data/dev.flocs.minute/files/asr_eval/
/// flutter run --profile --no-resident -d <device> \
///   -t integration_test/asr_memory_device_test.dart \
///   --dart-define=MINUTE_ORT_PROFILE=arenaOff \
///   --dart-define=MINUTE_ASR_MODEL=qwen3-asr-0.6b-int8-2026-03-25 \
///   --dart-define=MINUTE_EVAL_SET=librispeech-clean-15min
/// adb logcat -s flutter | grep -E '^.*(MEM|HYP|RESULT|SKIP)'
/// ```
///
/// **One profile per process.** The arena never hands memory back and the
/// allocator keeps what it was given, so a second profile measured in the same
/// process starts from the first one's high-water mark.
///
/// **Two kinds of audio, treated differently.**
/// - `MINUTE_EVAL_SET`: a public-domain set pushed to the app's external
///   files directory. Its transcript is printed in full (`HYP` lines), so it
///   can be scored on the host with `tool/score_wer.dart`.
/// - `MINUTE_REPLAY_DIR`: a recording already in the app's chunk directory —
///   usually someone's real conversation. Only a hash of the transcript and its
///   counts leave the device: enough to tell two profiles' output apart, and
///   nothing of what was said.
///
/// A model that is not on the phone is downloaded first, the way the app
/// downloads it. Do that in a run of its own (`MINUTE_MAX_CHUNKS=1`) before
/// measuring: a download in the measured process is not what is being
/// measured.
// The measured numbers are the deliverable.
// ignore_for_file: avoid_print
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:minute/core/llm/local/litert_engine_host.dart';
import 'package:minute/core/llm/local/local_llm_runtime.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_downloader.dart';
import 'package:minute/core/process_memory.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/capture/asr/ort_session_profile.dart';
import 'package:minute/features/capture/asr/sherpa_asr_isolate.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'support/device_models.dart';

const String _profileName = String.fromEnvironment(
  'MINUTE_ORT_PROFILE',
  defaultValue: 'stock',
);
const String _modelId = String.fromEnvironment(
  'MINUTE_ASR_MODEL',
  defaultValue: 'qwen3-asr-0.6b-int8-2026-03-25',
);

/// A directory name under `<external files>/asr_eval`. Takes precedence over
/// [_replayDir].
const String _evalSet = String.fromEnvironment('MINUTE_EVAL_SET');

/// A directory name under the app's `recordings`. Empty, with no
/// [_evalSet], picks the one with the most chunks.
const String _replayDir = String.fromEnvironment('MINUTE_REPLAY_DIR');

/// Stops after this many chunks; 0 replays all of them.
const int _maxChunks = int.fromEnvironment('MINUTE_MAX_CHUNKS');

/// An LLM catalog id to load before the recogniser and keep resident through
/// the replay — the condition the field kills happened in (a summary model
/// still loaded when an import started). Empty loads none.
const String _preloadLlm = String.fromEnvironment('MINUTE_PRELOAD_LLM');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('recogniser memory across a replay', (tester) async {
    final profile = OrtSessionProfile.fromName(_profileName);
    final spec = asrCatalog.firstWhere((s) => s.id == _modelId);

    final llmSpec = _preloadLlm.isEmpty
        ? null
        : llmCatalog.firstWhere((s) => s.id == _preloadLlm);
    final ready = await deviceModels.ensureAll(
      [spec, sileroVad, ?llmSpec],
      onProgress: (download) {
        final progress = download.progress;
        if (progress.receivedBytes == progress.totalBytes) {
          print('DOWNLOADED ${progress.modelName}: ${progress.byteSummary}');
        }
      },
    );
    if (ready.isOk == false) {
      print('SKIP $_modelId could not be downloaded: ${ready.failureOrNull}');
      return;
    }
    final paths = await _paths(spec, profile);

    final (chunks, isEval) = await _chunks();
    if (chunks.isEmpty) {
      print('SKIP no audio to replay (eval set "$_evalSet")');
      return;
    }

    const process = ProcSelfMemoryReader();
    const probe = PlatformMemoryProbe();
    final rows = <Map<String, Object?>>[];
    var peakFootprint = 0;
    var peakRssSwap = 0;

    Future<void> sample(String label, {Duration? took}) async {
      final own = await process.read();
      final device = await probe.read();
      if (own != null) {
        if (own.footprintBytes > peakFootprint) {
          peakFootprint = own.footprintBytes;
        }
        if (own.rssPlusSwapBytes > peakRssSwap) {
          peakRssSwap = own.rssPlusSwapBytes;
        }
      }
      rows.add({
        'label': label,
        'pssMb': (own?.pssBytes ?? 0) >> 20,
        'swapPssMb': (own?.swapPssBytes ?? 0) >> 20,
        'rssMb': (own?.rssBytes ?? 0) >> 20,
        'swapMb': (own?.swapBytes ?? 0) >> 20,
        'availMb': device.availableBytes >> 20,
        'ms': took?.inMilliseconds,
      });
      print(
        'MEM $label ${own ?? 'n/a'} avail ${device.availableBytes >> 20} MB'
        '${took == null ? '' : ' took ${took.inMilliseconds} ms'}',
      );
    }

    print(
      '── $_modelId · profile ${profile.name} · ${chunks.length} chunks · '
      '${isEval ? 'eval $_evalSet' : 'recording'} ──',
    );
    print('provider ${resolveAsrProvider(paths.providerConfigPath)}');
    await sample('before');

    final llm = LocalLlmRuntime(
      loader: LiteRtLoader(beforeInitialize: deviceModels.start).load,
    );
    addTearDown(llm.unload);
    if (llmSpec != null) {
      final file = await ModelDownloader.fileFor(llmSpec, llmSpec.primary);
      final loaded = await llm.load(
        LlmModelConfig.forSpec(
          llmSpec,
          modelPath: file.path,
          tier: (await probe.read()).tier,
        ),
      );
      if (loaded case Err(:final failure)) {
        print('SKIP the LLM did not load: $failure');
        return;
      }
      await sample('llm loaded (${llmSpec.id})');
    }

    final engine = SherpaAsrIsolate();
    addTearDown(engine.dispose);
    final load = await engine.load(paths);
    await sample('loaded', took: load);

    final texts = <String>[];
    final outputs = engine.results.listen((output) {
      for (final segment in output.segments) {
        if (segment.isGap) continue;
        texts.add(segment.text);
        // Public-domain audio only. A recording's words never leave the phone.
        if (isEval) print('HYP ${segment.text}');
      }
    });

    await engine.beginRecording(wavDirectory: null);
    final started = Stopwatch()..start();
    for (var i = 0; i < chunks.length; i++) {
      final chunk = Stopwatch()..start();
      await engine.feedFile(chunks[i].path);
      await sample('chunk ${i + 1}/${chunks.length}', took: chunk.elapsed);
    }
    final summary = await engine.endRecording();
    started.stop();
    await outputs.cancel();
    await sample('ended');

    final joined = texts.join('\n');
    final result = <String, Object?>{
      'model': _modelId,
      'profile': profile.name,
      'audio': isEval ? _evalSet : 'recording',
      'llm': _preloadLlm.isEmpty ? null : _preloadLlm,
      'chunks': chunks.length,
      'loadMs': load.inMilliseconds,
      'replayMs': started.elapsedMilliseconds,
      'rtf': double.parse(summary.realTimeFactor.toStringAsFixed(4)),
      'segments': texts.length,
      'chars': joined.length,
      'transcriptSha256': sha256.convert(utf8.encode(joined)).toString(),
      'peakFootprintMb': peakFootprint >> 20,
      'peakRssPlusSwapMb': peakRssSwap >> 20,
    };
    binding.reportData = {'result': result, 'rows': rows};
    // One line, so it survives logcat's line limit and greps cleanly.
    print('RESULT ${jsonEncode(result)}');
  });
}

/// The recogniser's files as the app lays them out, with [profile]'s
/// settings file.
Future<AsrModelPaths> _paths(ModelSpec spec, OrtSessionProfile profile) async {
  final assets = <AsrAssetRole, String>{};
  for (final asset in spec.assets) {
    final file = await ModelDownloader.fileFor(spec, asset);
    if (asset.role case final role?) assets[role] = file.path;
  }
  final vad = await ModelDownloader.fileFor(sileroVad, sileroVad.primary);

  final support = await getApplicationSupportDirectory();
  final configPath = await writeOrtConfig(
    Directory(p.join(support.path, 'asr')),
    profile,
    // Proof in logcat that sherpa read the file, on the run that matters.
    debug: true,
  );

  return AsrModelPaths(
    modelId: spec.id,
    architecture: spec.architecture ?? AsrArchitecture.senseVoice,
    assetPaths: assets,
    useInverseTextNormalization: spec.useInverseTextNormalization,
    forcedLanguage: spec.forcedLanguage,
    vadModelPath: vad.path,
    providerConfigPath: configPath,
  );
}

/// The chunk WAVs to replay, in timeline order, and whether they are an eval
/// set (public domain) rather than a recording.
Future<(List<File>, bool)> _chunks() async {
  List<File> wavs(Directory dir) =>
      dir
          .listSync()
          .whereType<File>()
          .where((f) => p.basename(f.path).startsWith('chunk_'))
          .where((f) => f.path.endsWith('.wav'))
          .toList()
        ..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));

  List<File> capped(List<File> all) => _maxChunks > 0 && all.length > _maxChunks
      ? all.sublist(0, _maxChunks)
      : all;

  if (_evalSet.isNotEmpty) {
    final external = await getExternalStorageDirectory();
    if (external == null) return (const <File>[], true);
    final dir = Directory(p.join(external.path, 'asr_eval', _evalSet));
    return (dir.existsSync() ? capped(wavs(dir)) : const <File>[], true);
  }

  final root = Directory(
    p.join((await getApplicationSupportDirectory()).path, 'recordings'),
  );
  if (!root.existsSync()) return (const <File>[], false);

  Directory? chosen;
  if (_replayDir.isNotEmpty) {
    chosen = Directory(p.join(root.path, _replayDir));
  } else {
    var most = 0;
    for (final dir in root.listSync().whereType<Directory>()) {
      final count = wavs(dir).length;
      if (count > most) {
        most = count;
        chosen = dir;
      }
    }
  }
  if (chosen == null || !chosen.existsSync()) return (const <File>[], false);
  return (capped(wavs(chosen)), false);
}
