/// Where model files live, and how a download's progress is said.
///
/// The fetching itself moved to [ModelTransfers], which hands it to the OS. This
/// file used to stream every byte through Dio on the UI isolate, which is what
/// made a download heat the phone, and what stopped it dead at screen lock.
/// What is left is the part every caller agrees on: the paths.
///
/// Model downloads are the only network call in the application, and they move
/// weights, not user data. Nothing here ever sends audio, transcripts, or
/// derived text — see the on-device guarantee in CLAUDE.md.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../shared/formatters.dart';
import '../logging.dart';
import 'model_catalog.dart';
import 'model_verifier.dart';

/// Progress for one model, across all of its files.
class DownloadProgress {
  const DownloadProgress({
    required this.modelName,
    required this.fileName,
    required this.receivedBytes,
    required this.totalBytes,
  });

  /// The model's display name, not its id — this reaches the user.
  final String modelName;

  final String fileName;
  final int receivedBytes;
  final int totalBytes;

  double get fraction => totalBytes == 0 ? 0 : receivedBytes / totalBytes;

  /// `112 MB of 2.9 GB`, which is what `docs/design/00-system.md` asks the
  /// download state to say. Real numbers, never a percentage alone, and written
  /// like every other size in the app.
  String get byteSummary =>
      '${formatBytes(receivedBytes)} of ${formatBytes(totalBytes)}';
}

/// Where models live.
class ModelDownloader {
  ModelDownloader({ModelVerifier? verifier})
    : _verifier = verifier ?? const ModelVerifier();

  final ModelVerifier _verifier;

  /// Application Support, alongside the database (decision D5): not
  /// user-visible, and excluded from iCloud backup by the transfer engine.
  static Future<Directory> modelsRoot() async {
    final dir = await getApplicationSupportDirectory();
    return Directory(p.join(dir.path, _modelsDirectory));
  }

  static const _modelsDirectory = 'models';

  /// Where Android keeps partial downloads. On the same filesystem as
  /// [modelsRoot], so a finished file is moved into place, not copied.
  static Future<Directory> partialsRoot() async {
    final dir = await getApplicationSupportDirectory();
    return Directory(p.join(dir.path, 'model-downloads'));
  }

  /// [directoryFor], relative to Application Support — the form the OS
  /// transfer service takes, because an absolute path does not survive an iOS
  /// app update.
  static String relativeDirectoryFor(ModelSpec spec) =>
      p.join(_modelsDirectory, spec.id);

  static Future<Directory> directoryFor(ModelSpec spec) async {
    final root = await modelsRoot();
    return Directory(p.join(root.path, spec.id));
  }

  static Future<File> fileFor(ModelSpec spec, ModelAsset asset) async {
    final dir = await directoryFor(spec);
    return File(p.join(dir.path, asset.fileName));
  }

  /// Files the language engine wrote for [spec] so its next load is quicker.
  ///
  /// It writes them directly into Application Support and offers no other
  /// place. Their names begin with the model file's own name, and they are not
  /// small: 788 MB for Gemma 4 E2B on a Galaxy S23. They are the model's as far
  /// as the user is concerned, so they are counted and deleted with it.
  static Future<List<File>> engineCachesFor(ModelSpec spec) async {
    if (spec.llmBackend == null) return const [];
    final support = await getApplicationSupportDirectory();
    if (!support.existsSync()) return const [];
    return [
      await for (final entity in support.list(followLinks: false))
        if (entity is File &&
            p.basename(entity.path).startsWith(spec.primary.fileName))
          entity,
    ];
  }

  /// The cheap check across every asset. Instant, safe to call on any render.
  Future<bool> isPresent(ModelSpec spec) async {
    for (final asset in spec.assets) {
      final file = await fileFor(spec, asset);
      if (_verifier.checkSize(file, asset) != VerificationResult.sizeMatches) {
        return false;
      }
    }
    return true;
  }

  /// Deletes `.part` files left by the Dio downloader this replaced.
  ///
  /// The OS transfer service keeps its partial bytes in its own temporary
  /// space and cannot resume from these, so they are dead weight — up to a
  /// model's full size each — that nothing would otherwise ever remove.
  static Future<void> sweepLegacyPartials() async {
    final root = await modelsRoot();
    if (!root.existsSync()) return;
    await for (final entity in root.list(recursive: true)) {
      if (entity is File && entity.path.endsWith('.part')) {
        logInfo('models', 'removing stale partial ${p.basename(entity.path)}');
        await entity.delete();
      }
    }
  }

  /// Removes a model's files, and what the engine made from them.
  Future<void> remove(ModelSpec spec) async {
    for (final cache in await engineCachesFor(spec)) {
      await cache.delete();
    }
    final dir = await directoryFor(spec);
    if (dir.existsSync()) await dir.delete(recursive: true);
  }
}
