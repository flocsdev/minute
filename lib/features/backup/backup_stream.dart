/// A backup's plaintext as one stream, cut into sealed chunks and back.
///
/// Both ends keep a handful of chunks in hand and never the file, which may be
/// larger than the phone's memory several times over. They run in the backup's
/// own isolate (`backup_job.dart`), where reading and writing may block.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'backup_cipher.dart';
import 'backup_format.dart';

/// Takes plaintext, writes sealed chunks to [_out] in order.
class SealedWriter {
  SealedWriter(this._out, this._pool, BackupHeader header)
    : _chunk = Uint8List(header.chunkBytes);

  final RandomAccessFile _out;
  final CipherPool _pool;
  final Queue<Future<Uint8List>> _sealing = Queue();

  Uint8List _chunk;
  int _filled = 0;
  int _index = 0;

  Future<void> add(Uint8List bytes) async {
    var from = 0;
    while (from < bytes.length) {
      // Sealed when the next byte arrives and not when it fills: only then is
      // it known that this was not the last chunk.
      if (_filled == _chunk.length) await _seal(last: false);
      final take = math.min(bytes.length - from, _chunk.length - _filled);
      _chunk.setRange(_filled, _filled + take, bytes, from);
      _filled += take;
      from += take;
    }
  }

  /// Seals what is left as the last chunk and waits for everything to be
  /// written.
  Future<void> finish() async {
    await _seal(last: true);
    while (_sealing.isNotEmpty) {
      await _writeOldest();
    }
  }

  Future<void> _seal({required bool last}) async {
    final sealed = _pool.seal(
      _index++,
      Uint8List.sublistView(_chunk, 0, _filled),
      last: last,
    );
    // Awaited later, in order. A failure must not count as unhandled before.
    sealed.ignore();
    _sealing.add(sealed);
    _chunk = Uint8List(_chunk.length);
    _filled = 0;
    while (_sealing.length >= _pool.window) {
      await _writeOldest();
    }
  }

  Future<void> _writeOldest() async =>
      _out.writeFromSync(await _sealing.removeFirst());
}

/// Reads sealed chunks from [_file], hands out the plaintext.
class SealedReader {
  SealedReader._(
    this._file,
    this._pool,
    this._sealedChunk,
    this._bodyBytes,
    this._ahead,
  );

  /// [file] is left just after its [header]. [ahead] is how many chunks to open
  /// before they are asked for: 1 to look at the manifest and nothing else.
  factory SealedReader(
    RandomAccessFile file,
    CipherPool pool,
    BackupHeader header, {
    int? ahead,
  }) {
    final body = file.lengthSync() - BackupHeader.length;
    if (body < sealBytes) throw const BackupException(BackupProblem.damaged);
    file.setPositionSync(BackupHeader.length);
    return SealedReader._(
      file,
      pool,
      header.chunkBytes + sealBytes,
      body,
      ahead ?? pool.window,
    );
  }

  final RandomAccessFile _file;
  final CipherPool _pool;
  final int _sealedChunk;
  final int _bodyBytes;
  final int _ahead;

  final Queue<Future<Uint8List?>> _opening = Queue();
  int _requested = 0;
  int _opened = 0;

  Uint8List _plain = Uint8List(0);
  int _at = 0;

  /// The file's length says how many chunks it has, so which one is the last is
  /// known here and not read from it. A shortened file has a different last
  /// chunk than was sealed, and that one does not open.
  late final int _chunks = (_bodyBytes / _sealedChunk).ceil();

  Future<BackupManifest> readManifest() async {
    final length = ByteData.sublistView(await read(4)).getUint32(0);
    if (length > 64 * 1024) {
      throw const BackupException(BackupProblem.damaged);
    }
    try {
      final json = jsonDecode(utf8.decode(await read(length)));
      return BackupManifest.fromJson(json as Map<String, Object?>);
    } on FormatException {
      throw const BackupException(BackupProblem.damaged);
    } on TypeError {
      throw const BackupException(BackupProblem.damaged);
    }
  }

  /// The next file's name and length, or null after the last one.
  Future<({String name, int bytes})?> nextEntry() async {
    if (await _isAtEnd()) return null;
    final length = ByteData.sublistView(await read(4)).getUint32(0);
    if (length > 1024) throw const BackupException(BackupProblem.damaged);
    final name = utf8.decode(await read(length), allowMalformed: true);
    final bytes = ByteData.sublistView(await read(8)).getUint64(0);
    if (!BackupEntry.isAllowed(name) || bytes < 0) {
      throw const BackupException(BackupProblem.damaged);
    }
    return (name: name, bytes: bytes);
  }

  /// Exactly [length] bytes. For the small things between the files.
  Future<Uint8List> read(int length) async {
    final result = Uint8List(length);
    var filled = 0;
    await pipe(length, (part) {
      result.setAll(filled, part);
      filled += part.length;
    });
    return result;
  }

  /// Hands exactly [length] bytes to [sink], in the pieces they arrive in.
  Future<void> pipe(int length, void Function(Uint8List part) sink) async {
    var left = length;
    while (left > 0) {
      if (await _isAtEnd()) throw const BackupException(BackupProblem.damaged);
      final take = math.min(left, _plain.length - _at);
      sink(Uint8List.sublistView(_plain, _at, _at + take));
      _at += take;
      left -= take;
    }
  }

  /// Opens the next chunk when this one is used up. True after the last.
  Future<bool> _isAtEnd() async {
    while (_at == _plain.length) {
      if (_opened == _chunks) return true;
      _requestAhead();
      final plain = await _opening.removeFirst();
      if (plain == null) {
        throw BackupException(
          _opened == 0 ? BackupProblem.wrongPassphrase : BackupProblem.damaged,
        );
      }
      _opened++;
      _plain = plain;
      _at = 0;
    }
    return false;
  }

  void _requestAhead() {
    while (_opening.length < _ahead && _requested < _chunks) {
      final last = _requested == _chunks - 1;
      final size = last ? _bodyBytes - _requested * _sealedChunk : _sealedChunk;
      if (size < sealBytes) throw const BackupException(BackupProblem.damaged);
      final sealed = _file.readSync(size);
      if (sealed.length != size) {
        throw const BackupException(BackupProblem.damaged);
      }
      final opened = _pool.open(_requested++, sealed, last: last);
      opened.ignore();
      _opening.add(opened);
    }
  }
}
