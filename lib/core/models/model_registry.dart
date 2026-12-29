/// What is actually on disk, joined to what the binary knows how to fetch.
///
/// [modelCatalog] is const data compiled into the app; the `models` table is
/// state about files in the application support directory. The join is what the
/// settings screen renders, and the reason `verifiedAt` is persisted at all: a
/// streaming SHA-256 over a 2.5 GB file takes seconds, and it must run once
/// rather than on every render (`docs/eng/06-ported-logic.md` §7).
library;

import 'dart:async';
import 'dart:io';

// drift exports its own `VerificationResult` for companion validation; the one
// this file wants is the model verifier's.
import 'package:drift/drift.dart' hide VerificationResult;

import '../db/database.dart';
import '../logging.dart';
import 'model_catalog.dart';
import 'model_downloader.dart';
import 'model_verifier.dart';

/// A catalog entry plus everything known about it locally.
class ModelStatus {
  const ModelStatus({
    required this.spec,
    required this.state,
    required this.bytesOnDisk,
    this.verifiedAt,
    this.availableOnThisDevice = true,
  });

  final ModelSpec spec;
  final ModelState state;

  /// Real bytes occupied, including a partial download and the engine's caches
  /// ([ModelDownloader.engineCachesFor]). The storage breakdown adds these up,
  /// so a half-finished 2.5 GB file has to count.
  final int bytesOnDisk;

  final DateTime? verifiedAt;

  /// False when the device does not meet [ModelSpec.minRamBytes].
  final bool availableOnThisDevice;

  /// Ready to load: present, and the expensive check has passed.
  bool get isUsable => state == ModelState.verified;

  bool get isPresent =>
      state == ModelState.downloaded || state == ModelState.verified;
}

/// Reconciles the catalog with the filesystem and the `models` table.
class ModelRegistry {
  ModelRegistry({
    required AppDatabase database,
    required this.downloader,
    this.verifier = const ModelVerifier(),
  }) : _db = database;

  final AppDatabase _db;
  final ModelDownloader downloader;
  final ModelVerifier verifier;

  final StreamController<void> _changes = StreamController.broadcast();

  /// Fires after a model is recorded as downloaded, verified, corrupt, or
  /// removed — whenever the answer to "what is on this phone" may differ.
  ///
  /// Model selection is derived from the files on disk, and used to be read
  /// once and never again: delete every recogniser, download another, and the
  /// record button still asked for the one it saw at launch.
  Stream<void> get changes => _changes.stream;

  Future<void> dispose() => _changes.close();

  /// Every catalog entry with its current state, cheap enough for a rebuild.
  ///
  /// Uses the byte-count tier only. The SHA-256 pass belongs to [verify], which
  /// runs once after a download.
  Future<List<ModelStatus>> statuses({int? deviceRamBytes}) async {
    final rows = {
      for (final row in await _db.select(_db.models).get()) row.id: row,
    };
    return [
      for (final spec in modelCatalog)
        await _statusFor(spec, rows[spec.id], deviceRamBytes: deviceRamBytes),
    ];
  }

  Future<ModelStatus> _statusFor(
    ModelSpec spec,
    ModelRow? row, {
    int? deviceRamBytes,
  }) async {
    final directory = await ModelDownloader.directoryFor(spec);

    var bytes = 0;
    var allPresent = true;
    for (final asset in spec.assets) {
      final file = File('${directory.path}/${asset.fileName}');
      final check = verifier.checkSize(file, asset);
      if (check == VerificationResult.sizeMatches) {
        bytes += asset.expectedBytes;
      } else {
        allPresent = false;
        // A partial download still occupies the disk, and the user is owed an
        // honest number for it.
        if (file.existsSync()) bytes += file.lengthSync();
      }
    }

    // Kept out of the state: a cache with no model beside it is not a partial
    // download.
    var cacheBytes = 0;
    for (final cache in await ModelDownloader.engineCachesFor(spec)) {
      cacheBytes += await cache.length();
    }

    final floor = spec.minRamBytes;
    return ModelStatus(
      spec: spec,
      state: _stateFor(row, allPresent: allPresent, bytesOnDisk: bytes),
      bytesOnDisk: bytes + cacheBytes,
      verifiedAt: row?.verifiedAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row!.verifiedAt!),
      availableOnThisDevice:
          floor == null || deviceRamBytes == null || deviceRamBytes >= floor,
    );
  }

  ModelState _stateFor(
    ModelRow? row, {
    required bool allPresent,
    required int bytesOnDisk,
  }) {
    // The filesystem outranks the table. A file deleted by the OS under storage
    // pressure leaves a stale `verified` row behind, and trusting it means
    // discovering the truth when the model loads instead of in settings.
    if (!allPresent) {
      if (row?.state == ModelState.corrupt) return ModelState.corrupt;
      return bytesOnDisk > 0 ? ModelState.downloading : ModelState.absent;
    }
    return row?.verifiedAt != null
        ? ModelState.verified
        : ModelState.downloaded;
  }

  /// One model's status — its row and its files, not the whole catalog's.
  Future<ModelStatus> statusOf(ModelSpec spec, {int? deviceRamBytes}) async {
    final row = await (_db.select(
      _db.models,
    )..where((m) => m.id.equals(spec.id))).getSingleOrNull();
    return _statusFor(spec, row, deviceRamBytes: deviceRamBytes);
  }

  /// Runs the expensive tier and records the outcome.
  ///
  /// On mismatch the file is deleted and the row marked corrupt, which is the
  /// whole point of the two-tier design: a bad 2.5 GB download fails here, with
  /// an explanation and a re-download button, rather than when it loads, with
  /// an opaque native error.
  Future<ModelState> verify(ModelSpec spec) async {
    final directory = await ModelDownloader.directoryFor(spec);

    for (final asset in spec.assets) {
      final file = File('${directory.path}/${asset.fileName}');
      final result = await verifier.verify(file, asset);
      if (result == VerificationResult.verified) continue;

      if (file.existsSync()) await file.delete();
      logWarning(
        'models',
        '${spec.id}/${asset.fileName} failed verification ($result); removed',
      );
      await _upsert(spec, state: ModelState.corrupt);
      return ModelState.corrupt;
    }

    await _upsert(
      spec,
      state: ModelState.verified,
      verifiedAt: DateTime.now().millisecondsSinceEpoch,
    );
    return ModelState.verified;
  }

  /// Records a completed download. Does not verify — that is a separate,
  /// expensive step the caller schedules.
  Future<void> markDownloaded(ModelSpec spec) => _upsert(
    spec,
    state: ModelState.downloaded,
    downloadedAt: DateTime.now().millisecondsSinceEpoch,
  );

  /// Deletes the files and forgets the row.
  Future<void> remove(ModelSpec spec) async {
    await downloader.remove(spec);
    await (_db.delete(_db.models)..where((m) => m.id.equals(spec.id))).go();
    logInfo('models', 'removed ${spec.id}');
    _changed();
  }

  /// Total bytes Minute is using for models.
  Future<int> bytesOnDisk() async {
    final all = await statuses();
    return all.fold<int>(0, (sum, s) => sum + s.bytesOnDisk);
  }

  Future<void> _upsert(
    ModelSpec spec, {
    required ModelState state,
    int? downloadedAt,
    int? verifiedAt,
  }) async {
    final directory = await ModelDownloader.directoryFor(spec);
    var bytes = 0;
    for (final asset in spec.assets) {
      final file = File('${directory.path}/${asset.fileName}');
      if (file.existsSync()) bytes += file.lengthSync();
    }

    await _db
        .into(_db.models)
        .insertOnConflictUpdate(
          ModelsCompanion.insert(
            id: spec.id,
            kind: spec.kind,
            displayName: spec.displayName,
            // Relative: an absolute path does not survive an iOS app update,
            // because the container UUID changes.
            relPath: spec.id,
            expectedBytes: spec.totalBytes,
            expectedSha256: spec.primary.expectedSha256,
            minRamBytes: Value(spec.minRamBytes),
            state: state,
            downloadedAt: Value(downloadedAt),
            verifiedAt: Value(verifiedAt),
            sizeOnDisk: Value(bytes),
          ),
        );
    _changed();
  }

  void _changed() {
    if (!_changes.isClosed) _changes.add(null);
  }
}
