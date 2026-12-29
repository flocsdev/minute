/// Packing, looking into and unpacking a backup, each in an isolate of its own.
///
/// Paths and ports only: no Riverpod, no database, no platform channel. The
/// services on either side of this (`backup_service.dart`,
/// `restore_service.dart`) decide what goes in and what becomes of it.
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'backup_cipher.dart';
import 'backup_format.dart';
import 'backup_stream.dart';

/// Asks a job to stop. It does at the next chunk, and deletes what it wrote.
class CancelSignal {
  final Completer<void> _requested = Completer<void>();

  bool get isRequested => _requested.isCompleted;
  Future<void> get requested => _requested.future;

  void cancel() {
    if (!isRequested) _requested.complete();
  }
}

/// Bytes of the archive's files done so far.
typedef BackupProgress = void Function(int bytes);

/// Writes [entries] into one sealed file at [outPath].
Future<void> packBackup({
  required BackupManifest manifest,
  required List<BackupEntry> entries,
  required String passphrase,
  required String outPath,
  KeyDerivation derivation = KeyDerivation.standard,
  int chunkBytes = BackupHeader.standardChunkBytes,
  BackupProgress? onProgress,
  CancelSignal? cancel,
}) => _run(
  (job) async {
    final random = Random.secure();
    final header = BackupHeader(
      salt: Uint8List.fromList([
        for (var i = 0; i < BackupHeader.saltBytes; i++) random.nextInt(256),
      ]),
      derivation: derivation,
      chunkBytes: chunkBytes,
    );
    final key = await deriveBackupKey(passphrase, header);
    final pool = await CipherPool.start(key: key, header: header);
    final file = File(outPath);
    final out = file.openSync(mode: FileMode.writeOnly);
    try {
      out.writeFromSync(header.encode());
      final writer = SealedWriter(out, pool, header);
      await writer.add(manifest.encode());
      for (final entry in entries) {
        await writer.add(entry.encodeHeading());
        await _addFile(writer, entry, chunkBytes, job);
      }
      await writer.finish();
      out.flushSync();
    } on Object {
      out.closeSync();
      if (file.existsSync()) file.deleteSync();
      rethrow;
    } finally {
      pool.close();
    }
    out.closeSync();
  },
  onProgress: onProgress,
  cancel: cancel,
);

/// The manifest, from the first chunk and nothing after it.
Future<BackupManifest> inspectBackup({
  required String path,
  required String passphrase,
}) => _run(
  (_) => _withReader(
    path,
    passphrase,
    (reader) => reader.readManifest(),
    workers: 1,
    ahead: 1,
  ),
);

/// Writes everything in the backup under [stagePath], and returns only once the
/// whole stream has been read and found intact.
///
/// The caller deletes [stagePath] when this throws.
Future<void> unpackBackup({
  required String path,
  required String passphrase,
  required String stagePath,
  BackupProgress? onProgress,
  CancelSignal? cancel,
}) => _run(
  (job) => _withReader(path, passphrase, (reader) async {
    final manifest = await reader.readManifest();
    var total = 0;
    var hasDatabase = false;
    // There even when the backup has no audio: the swap reads "this directory
    // has not been moved yet" from it.
    Directory(
      p.join(stagePath, BackupEntry.recordings),
    ).createSync(recursive: true);

    for (
      var entry = await reader.nextEntry();
      entry != null;
      entry = await reader.nextEntry()
    ) {
      final (:name, :bytes) = entry;
      if (name == BackupEntry.database) hasDatabase = true;
      final file = File(p.joinAll([stagePath, ...p.posix.split(name)]))
        ..createSync(recursive: true, exclusive: true);
      final out = file.openSync(mode: FileMode.writeOnly);
      try {
        await reader.pipe(bytes, (part) {
          job.checkCancelled();
          out.writeFromSync(part);
          job.advance(part.length);
        });
        // On the disk and not only handed to the system: the originals are
        // deleted on the strength of this copy.
        out.flushSync();
      } finally {
        out.closeSync();
      }
      total += bytes;
    }
    if (!hasDatabase || total != manifest.totalBytes) {
      throw const BackupException(BackupProblem.damaged);
    }
  }),
  onProgress: onProgress,
  cancel: cancel,
);

Future<void> _addFile(
  SealedWriter writer,
  BackupEntry entry,
  int blockBytes,
  _Job job,
) async {
  final RandomAccessFile file;
  try {
    file = File(entry.path).openSync();
  } on FileSystemException {
    throw const BackupException(BackupProblem.sourceChanged);
  }
  try {
    var left = entry.bytes;
    while (left > 0) {
      job.checkCancelled();
      final block = file.readSync(min(left, blockBytes));
      if (block.isEmpty) {
        throw const BackupException(BackupProblem.sourceChanged);
      }
      await writer.add(block);
      left -= block.length;
      job.advance(block.length);
    }
  } finally {
    file.closeSync();
  }
}

Future<T> _withReader<T>(
  String path,
  String passphrase,
  Future<T> Function(SealedReader reader) body, {
  int? workers,
  int? ahead,
}) async {
  final file = File(path).openSync();
  try {
    final header = BackupHeader.decode(file.readSync(BackupHeader.length));
    final key = await deriveBackupKey(passphrase, header);
    final pool = await CipherPool.start(
      key: key,
      header: header,
      workers: workers,
    );
    try {
      return await body(SealedReader(file, pool, header, ahead: ahead));
    } finally {
      pool.close();
    }
  } finally {
    file.closeSync();
  }
}

// ── The isolate ─────────────────────────────────────────────────────────────

/// What a job can say while it runs.
class _Job {
  _Job(this._replies);

  final SendPort _replies;
  final Stopwatch _sinceReport = Stopwatch()..start();
  int _done = 0;
  bool cancelled = false;

  void checkCancelled() {
    if (cancelled) throw const BackupException(BackupProblem.cancelled);
  }

  /// Ten times a second at most: a screen cannot show more, and every message
  /// rebuilds it.
  void advance(int bytes) {
    _done += bytes;
    if (_sinceReport.elapsedMilliseconds < 100) return;
    _sinceReport.reset();
    _replies.send(_done);
  }
}

typedef _Body<T> = Future<T> Function(_Job job);

Future<T> _run<T>(
  _Body<T> body, {
  BackupProgress? onProgress,
  CancelSignal? cancel,
}) async {
  if (cancel?.isRequested ?? false) {
    throw const BackupException(BackupProblem.cancelled);
  }
  final replies = ReceivePort();
  final result = Completer<T>();
  replies.listen((message) {
    if (result.isCompleted) return;
    switch (message) {
      case final int bytes:
        onProgress?.call(bytes);
      case final SendPort control:
        unawaited(cancel?.requested.then((_) => control.send(null)));
      case (final T value,):
        result.complete(value);
      case final BackupException failure:
        result.completeError(failure, StackTrace.current);
      // It died: an uncaught error arrives as a list, an exit as null.
      default:
        result.completeError(
          const BackupException(BackupProblem.io, 'the backup isolate ended'),
          StackTrace.current,
        );
    }
  });
  try {
    await _spawn(replies.sendPort, body);
    return await result.future;
  } finally {
    replies.close();
  }
}

/// On its own, so that the closure it sends captures these two and nothing of
/// the caller's.
Future<void> _spawn<T>(SendPort replies, _Body<T> body) => Isolate.spawn(
  _serve<T>,
  (replies, body),
  debugName: 'backup',
  onExit: replies,
  onError: replies,
);

Future<void> _serve<T>((SendPort, _Body<T>) setup) async {
  final (replies, body) = setup;
  final job = _Job(replies);
  final control = ReceivePort()..listen((_) => job.cancelled = true);
  replies.send(control.sendPort);
  try {
    replies.send((await body(job),));
  } on BackupException catch (failure) {
    replies.send(failure);
  } on FileSystemException catch (error) {
    final code = error.osError?.errorCode;
    replies.send(
      BackupException(
        // ENOSPC, on both platforms.
        code == 28 ? BackupProblem.storageFull : BackupProblem.io,
        'os error $code',
      ),
    );
  } finally {
    control.close();
  }
}
