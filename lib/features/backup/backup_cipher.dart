/// The key, and the isolates that seal and open chunks with it.
///
/// XChaCha20-Poly1305 from `package:cryptography`, in Dart, with nothing native
/// to audit. One isolate does about 35 MB/s on the dev Mac and AES-256-GCM does
/// 16, so chunks go to a few isolates at once: four reach 115 MB/s. They can,
/// because a chunk needs nothing from the one before it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

import 'backup_format.dart';

/// 32 bytes from [passphrase] and the header's salt. Half a second of work, on
/// purpose, so it never runs on the root isolate.
Future<Uint8List> deriveBackupKey(
  String passphrase,
  BackupHeader header,
) async {
  final argon2 = DartArgon2id(
    memory: header.derivation.memoryKiB,
    iterations: header.derivation.iterations,
    parallelism: header.derivation.parallelism,
    hashLength: 32,
    // It is already off the root isolate, and one lane has nothing to share.
    maxIsolates: 0,
  );
  final key = await argon2.deriveKey(
    secretKey: SecretKey(utf8.encode(passphrase)),
    nonce: header.salt,
  );
  return Uint8List.fromList(await key.extractBytes());
}

/// The bytes a sealed chunk has more than its plaintext.
const int sealBytes = 16;

/// Seals or opens one chunk after another, several at once.
class CipherPool {
  CipherPool._(this._workers);

  /// Enough for the cipher not to be what a phone waits for, and never every
  /// core: the screen that shows the progress needs one.
  static int get defaultWorkers =>
      (Platform.numberOfProcessors - 2).clamp(1, 4);

  static Future<CipherPool> start({
    required Uint8List key,
    required BackupHeader header,
    int? workers,
  }) async {
    final aad = header.encode();
    return CipherPool._(
      await Future.wait([
        for (var i = 0; i < (workers ?? defaultWorkers); i++)
          _Worker.spawn(key, aad),
      ]),
    );
  }

  final List<_Worker> _workers;
  int _next = 0;

  /// How many chunks to have in hand at once: one being worked on and one
  /// waiting, for each worker. This is what bounds the memory.
  int get window => _workers.length * 2;

  Future<Uint8List> seal(
    int index,
    Uint8List plain, {
    required bool last,
  }) async {
    final sealed = await _worker().run((_Work.seal, index, last), plain);
    if (sealed == null) throw const BackupException(BackupProblem.io);
    return sealed;
  }

  /// The plaintext, or null when the chunk is not what was sealed as number
  /// [index] of this backup.
  Future<Uint8List?> open(int index, Uint8List sealed, {required bool last}) =>
      _worker().run((_Work.open, index, last), sealed);

  _Worker _worker() => _workers[_next++ % _workers.length];

  void close() {
    for (final worker in _workers) {
      worker.close();
    }
  }
}

enum _Work { seal, open }

typedef _Task = (_Work work, int index, bool last);

class _Worker {
  _Worker._(this._isolate, this._requests, this._replies, Stream<Object?> all) {
    all.listen(_onReply);
  }

  static Future<_Worker> spawn(Uint8List key, Uint8List aad) async {
    final replies = ReceivePort();
    final all = replies.asBroadcastStream();
    final ready = all.first;
    final isolate = await Isolate.spawn(
      _serve,
      (replies.sendPort, key, aad),
      debugName: 'backup cipher',
      onExit: replies.sendPort,
      onError: replies.sendPort,
    );
    final requests = await ready;
    if (requests is! SendPort) {
      replies.close();
      throw const BackupException(BackupProblem.io, 'no cipher isolate');
    }
    return _Worker._(isolate, requests, replies, all);
  }

  final Isolate _isolate;
  final SendPort _requests;
  final ReceivePort _replies;

  /// Replies come back in the order the requests went out.
  final List<Completer<Uint8List?>> _waiting = [];

  Future<Uint8List?> run(_Task task, Uint8List bytes) {
    final completer = Completer<Uint8List?>();
    _waiting.add(completer);
    _requests.send((task, TransferableTypedData.fromList([bytes])));
    return completer.future;
  }

  void _onReply(Object? reply) {
    if (reply case (final TransferableTypedData? bytes,)) {
      _waiting.removeAt(0).complete(bytes?.materialize().asUint8List());
      return;
    }
    // It died, with an error or without. Nobody may be left waiting for it.
    for (final completer in _waiting) {
      completer.completeError(
        const BackupException(BackupProblem.io, 'the cipher isolate ended'),
      );
    }
    _waiting.clear();
  }

  void close() {
    _replies.close();
    _isolate.kill(priority: Isolate.immediate);
  }
}

Future<void> _serve((SendPort, Uint8List, Uint8List) setup) async {
  final (replies, keyBytes, aad) = setup;
  const cipher = DartXchacha20.poly1305Aead();
  final key = SecretKey(keyBytes);
  final requests = ReceivePort();
  replies.send(requests.sendPort);

  await for (final message in requests) {
    final ((work, index, last), data) =
        message as (_Task, TransferableTypedData);
    final bytes = data.materialize().asUint8List();
    final nonce = _nonceOf(index, last: last);
    Uint8List? result;
    switch (work) {
      case _Work.seal:
        final box = await cipher.encrypt(
          bytes,
          secretKey: key,
          nonce: nonce,
          aad: aad,
        );
        result = Uint8List(box.cipherText.length + sealBytes)
          ..setAll(0, box.cipherText)
          ..setAll(box.cipherText.length, box.mac.bytes);
      case _Work.open:
        final end = bytes.length - sealBytes;
        try {
          final plain = await cipher.decrypt(
            SecretBox(
              Uint8List.sublistView(bytes, 0, end),
              nonce: nonce,
              mac: Mac(Uint8List.sublistView(bytes, end)),
            ),
            secretKey: key,
            aad: aad,
          );
          result = plain is Uint8List ? plain : Uint8List.fromList(plain);
        } on SecretBoxAuthenticationError {
          result = null;
        }
    }
    replies.send((
      result == null ? null : TransferableTypedData.fromList([result]),
    ));
  }
}

/// 24 bytes: the chunk's number, and a one at the end of the last chunk's.
///
/// Counting is safe because the key is new for every backup; a chunk's nonce is
/// never used twice with it.
Uint8List _nonceOf(int index, {required bool last}) {
  final nonce = Uint8List(24);
  ByteData.sublistView(nonce)
    ..setUint64(0, index)
    ..setUint8(23, last ? 1 : 0);
  return nonce;
}
