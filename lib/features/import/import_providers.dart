/// Import's wiring: the queue's collaborators, bound to the app's providers.
///
/// Every binding here is one the app already uses for its own recordings —
/// the same model jobs as Record, the same replay as a deferred recording, the
/// same summary queue as Stop. Nothing about an imported file gets a parallel
/// path of its own.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../app/bootstrap.dart';
import '../../core/logging.dart';
import '../../core/result.dart';
import '../capture/asr/asr_engine.dart';
import '../capture/asr/deferred_transcriber.dart';
import '../capture/capture_controller.dart';
import '../capture/transcript_follow_up.dart';
import 'audio_files.dart';
import 'import_queue.dart';
import 'import_staging.dart';
import 'transcode_isolate.dart';

final audioFilePortProvider = Provider<AudioFilePort>(
  (ref) => PlatformAudioFilePort(),
);

/// `<support>/imports` — see [ImportStaging.root] for why not temporary.
final importStagingRootProvider = FutureProvider<Directory>((ref) async {
  final support = await getApplicationSupportDirectory();
  return Directory(p.join(support.path, 'imports'));
});

/// Reads a file into chunks. A provider for the tests, which have no isolate
/// that can reach a platform decoder.
final transcodeStarterProvider = Provider<TranscodeStarter>(
  (ref) => spawnTranscode,
);

final importQueueProvider = FutureProvider<ImportQueue>((ref) async {
  final queue = ImportQueue(
    staging: ImportStaging(await ref.watch(importStagingRootProvider.future)),
    repository: ref.watch(recordingRepositoryProvider),
    chunkRoot: () => ref.read(chunkDirectoryProvider.future),
    prepareModels: (onProgress) => _prepareModels(ref, onProgress),
    takeRecogniser: () => _takeRecogniser(ref),
    replay: (id, paths, onProgress, {required handOver}) =>
        _replay(ref, id, paths, onProgress, handOver: handOver),
    canTranscribe: () => switch (ref.read(captureControllerProvider)) {
      RecordIdle() || RecordFailed() => true,
      _ => false,
    },
    keepAlive: ref.watch(processingKeepAliveProvider),
    oweSummary: (id) async {
      if (ref.read(summaryReadinessProvider) == LlmReadiness.ready) {
        await ref.read(summaryQueueProvider).owe(id);
      }
    },
    afterDrain: () => ref
        .read(summaryQueueProvider)
        .drain()
        // Then search by meaning, as after a recording. As a backfill: an
        // import can be dozens of files, and they follow the power setting.
        .then((_) => ref.read(embeddingQueueProvider.future))
        .then((queue) => queue?.drain())
        .catchError((Object _) {})
        // Then names, people and topics, a few and not all of them for the same
        // reason. Those left are done after the recordings that follow.
        .then((_) => catchUpArchive(ref)),
    transcode: ref.watch(transcodeStarterProvider),
  );
  ref.onDispose(queue.dispose);
  return queue;
});

/// The same jobs Record uses: a model already downloading is joined, and one
/// already verified costs a stat.
Future<Result<AsrModelPaths>> _prepareModels(
  Ref ref,
  void Function(int received, int total) onProgress,
) async {
  final ready = await ref
      .read(modelTransfersProvider)
      .ensureAll(
        await ref.read(requiredModelsProvider.future),
        onProgress: (download) => onProgress(
          download.progress.receivedBytes,
          download.progress.totalBytes,
        ),
      );
  if (ready case Err(:final failure)) return Err(failure);

  final paths = await ref.read(asrModelPathsProvider.future);
  if (paths == null) {
    return const Err(
      AppFailure(
        FailureKind.modelMissing,
        'The transcription model is not on this device.',
      ),
    );
  }
  // Residency decided by a real memory reading before the first load, as on
  // the record path.
  await ref.read(inferenceReadyProvider.future);
  return Ok(paths);
}

/// The claim that keeps a language model from starting, and then the ones that
/// are loaded put out of memory.
///
/// On every tier. Where both may stay loaded, that is for while the phone is
/// idle, and an import is minutes in which no language model may work.
Future<void Function()> _takeRecogniser(Ref ref) async {
  final scheduler = await ref.read(inferenceReadyProvider.future);
  final giveBack = scheduler.claimRecogniser();
  try {
    await scheduler.freeForRecogniser(mayWaitForLlm: true);
  } on Object {
    giveBack();
    rethrow;
  }
  return giveBack;
}

Future<Result<void>> _replay(
  Ref ref,
  int recordingId,
  AsrModelPaths paths,
  void Function(int done, int total) onProgress, {
  required void Function() handOver,
}) async {
  final transcriber = await ref.read(deferredTranscriberProvider.future);
  if (transcriber == null) {
    return const Err(
      AppFailure(
        FailureKind.engineFailed,
        'Transcription is not available on this device.',
      ),
    );
  }
  final progress = transcriber.progress
      .where(
        (p) =>
            p.recordingId == recordingId &&
            p.status == TranscriptionStatus.running,
      )
      .listen((p) => onProgress(p.chunksDone, p.chunksTotal));
  try {
    // Busy from this call on, and holding a claim of its own from its turn.
    final replay = transcriber.transcribe(recordingId, paths);
    handOver();
    return await replay;
  } finally {
    await progress.cancel();
  }
}

/// Whether a file is being imported, or waits to be: [ImportQueue.isBusy], for
/// what is drawn. What starts work asks [isImporting].
final importingProvider = Provider<bool>(
  (ref) => ref.watch(
    importControllerProvider.select((jobs) => jobs.any((j) => !j.isFinished)),
  ),
);

/// [ImportQueue.isBusy] at this moment. The queue's changes reach
/// [importingProvider] a turn later, and what follows an import starts in the
/// same one.
bool isImporting(Ref ref) =>
    ref.read(importQueueProvider).value?.isBusy ?? false;

/// What the archive's tray draws, and the actions it offers.
class ImportController extends Notifier<List<ImportJob>> {
  StreamSubscription<List<ImportJob>>? _changes;
  StreamSubscription<void>? _shared;
  final _arrivals = StreamController<void>.broadcast();

  /// Fires when another app hands over a file, so the shell can bring the
  /// archive — and its tray — to the front.
  Stream<void> get arrivals => _arrivals.stream;

  @override
  List<ImportJob> build() {
    ref.onDispose(() {
      _changes?.cancel();
      _shared?.cancel();
      _arrivals.close();
    });
    return const [];
  }

  /// Recovers what a previous process left, takes anything shared while the
  /// app was closed, and listens for more. Called once, by the shell.
  Future<void> start() async {
    try {
      final queue = await ref.read(importQueueProvider.future);
      _changes ??= queue.changes.listen((jobs) => state = jobs);
      _shared ??= ref
          .read(audioFilePortProvider)
          .sharedAvailable
          .listen((_) => unawaited(takeShared()));
      await queue.recover();
      await takeShared();
    } on Object catch (error, stack) {
      logError('import', 'could not start imports', error, stack);
    }
  }

  /// The system picker. Returns a failure the caller should show, or null.
  Future<AppFailure?> pick() async {
    try {
      final root = await ref.read(importStagingRootProvider.future);
      final files = await ref.read(audioFilePortProvider).pick(root);
      if (files.isEmpty) return null;
      final queue = await ref.read(importQueueProvider.future);
      unawaited(queue.add(files));
      return null;
    } on Object catch (error, stack) {
      logError('import', 'picker failed', error, stack);
      return AppFailure(
        FailureKind.io,
        "Couldn't open that file. The original is unchanged.",
        cause: error,
      );
    }
  }

  /// Files another app handed over.
  Future<void> takeShared() async {
    try {
      final root = await ref.read(importStagingRootProvider.future);
      final files = await ref.read(audioFilePortProvider).takeShared(root);
      if (files.isEmpty) return;
      _arrivals.add(null);
      final queue = await ref.read(importQueueProvider.future);
      await queue.add(files);
    } on Object catch (error, stack) {
      logError('import', 'shared files could not be taken', error, stack);
    }
  }

  /// A recording stopped: anything waiting for it can go.
  Future<void> resume() async {
    final queue = ref.read(importQueueProvider).value;
    await queue?.pump();
  }

  Future<void> cancel(String id) async =>
      (await ref.read(importQueueProvider.future)).cancel(id);

  Future<void> dismiss(String id) async =>
      (await ref.read(importQueueProvider.future)).dismiss(id);
}

final importControllerProvider =
    NotifierProvider<ImportController, List<ImportJob>>(ImportController.new);
