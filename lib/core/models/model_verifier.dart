/// Two-tier model verification.
///
/// Ported from `GhostPepper/Cleanup/TextCleanupManager.swift`, specified in
/// `docs/eng/06-ported-logic.md` §7. Two checks with very different costs,
/// used at different moments:
///
/// | Tier | Check | When |
/// |---|---|---|
/// | Cheap | file exists and the byte count matches exactly | every list render |
/// | Full | streaming SHA-256 in 4 MB chunks | once, before first load |
///
/// The point is that a bad 237 MB download fails here, with an explanation,
/// rather than inside `OfflineRecognizer` with an opaque native error.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'model_catalog.dart';

/// What verification concluded about a file on disk.
enum VerificationResult {
  /// Not downloaded, or only partly downloaded.
  absent,

  /// Present at the right size. Contents unproven.
  sizeMatches,

  /// Hash confirmed. Safe to load.
  verified,

  /// Present at the right size but the wrong contents, or the wrong size.
  corrupt,
}

/// Verifies downloaded model files.
class ModelVerifier {
  const ModelVerifier();

  /// The cheap tier: existence plus an exact byte count.
  ///
  /// Synchronous by design. This runs on every settings render and every model
  /// list, so it has to be instant — and `avoid_slow_async_io` exists because
  /// the async forms of these calls are slower, not faster.
  VerificationResult checkSize(File file, ModelAsset asset) {
    if (!file.existsSync()) return VerificationResult.absent;
    final length = file.lengthSync();
    if (length == asset.expectedBytes) return VerificationResult.sizeMatches;
    // A short file is an interrupted download, which is resumable rather than
    // broken. A long one is something else entirely.
    return length < asset.expectedBytes
        ? VerificationResult.absent
        : VerificationResult.corrupt;
  }

  /// The full tier: streaming SHA-256, compared to the expected digest.
  ///
  /// Returns [VerificationResult.corrupt] on mismatch. The caller deletes the
  /// file — this method does not, so that verification stays a pure question.
  Future<VerificationResult> verify(File file, ModelAsset asset) async {
    final cheap = checkSize(file, asset);
    if (cheap != VerificationResult.sizeMatches) return cheap;

    final digest = await sha256OfFile(file);
    return digest == asset.expectedSha256.toLowerCase()
        ? VerificationResult.verified
        : VerificationResult.corrupt;
  }

  /// Streaming SHA-256, lowercase hex, on a background isolate.
  ///
  /// Hashing 2.5 GB is the most CPU this app spends outside inference, and it
  /// used to run on the UI isolate — twice per download, and again on every
  /// press of Record. Off the UI isolate the screen stays live; reading
  /// [_chunkBytes] at a time with a reused buffer keeps the per-chunk overhead
  /// (and the heat) down to the hash itself. The file is never read whole: a
  /// 237 MB model read into memory on a 4 GB phone is a crash, not a hash.
  Future<String> sha256OfFile(File file) {
    final path = file.path;
    return Isolate.run(() => _sha256OfPath(path), debugName: 'sha256');
  }
}

/// 4 MiB, the chunk `docs/eng/06-ported-logic.md` §7 specifies.
const _chunkBytes = 4 * 1024 * 1024;

String _sha256OfPath(String path) {
  final sink = _DigestSink();
  final input = sha256.startChunkedConversion(sink);
  final file = File(path).openSync();
  try {
    final buffer = Uint8List(_chunkBytes);
    while (true) {
      final read = file.readIntoSync(buffer);
      if (read == 0) break;
      input.add(Uint8List.sublistView(buffer, 0, read));
    }
  } finally {
    file.closeSync();
  }
  input.close();
  return sink.value.toString();
}

/// Catches the single digest `startChunkedConversion` emits on close.
///
/// `package:convert`'s `AccumulatorSink` does the same job, but `convert` is
/// only a transitive dependency here and four lines is cheaper than adding a
/// direct one.
class _DigestSink implements Sink<Digest> {
  late final Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
