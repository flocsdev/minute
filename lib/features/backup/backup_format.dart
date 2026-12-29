/// The `.minutebackup` file: what its bytes mean.
///
/// ```text
/// header   39 bytes, in the clear
/// chunk 0  1 MiB of plaintext, sealed, and its 16-byte tag
/// chunk 1  …
/// chunk n  whatever is left, sealed as the last one
/// ```
///
/// The plaintext is one stream cut into chunks: a [BackupManifest], then every
/// file as a name, a length and its bytes. The manifest is always inside the
/// first chunk, so a wrong passphrase, or a backup this version cannot use, is
/// known after reading 1 MiB of a file that may hold several GB.
///
/// Each chunk is sealed on its own with a nonce made of its number and whether
/// it is the last one, and with the header as associated data. A chunk that was
/// changed, moved, repeated or taken from another backup does not open, and a
/// file cut short ends in a chunk that was not sealed as the last.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../core/logging.dart' show LogSafeError;

/// What a backup is called by, and how the picker's copy is recognised.
const String backupExtension = '.minutebackup';

/// Written into every backup, for whoever has to explain an old one. Held equal
/// to the pubspec by a test.
const String minuteVersion = '0.1.0';

/// `Minute backup 2026-12-27.minutebackup`.
String backupFileName(DateTime made) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'Minute backup ${made.year}-${two(made.month)}-${two(made.day)}'
      '$backupExtension';
}

/// Why a backup could not be made or read. [BackupException] carries it out of
/// the isolate, and the services turn it into a sentence.
enum BackupProblem {
  /// The file does not start like a backup.
  notABackup,

  /// A file format this version does not know.
  newerFormat,

  /// The first chunk did not open. A wrong passphrase looks exactly like
  /// damage there, and is far more likely.
  wrongPassphrase,

  /// Changed, reordered or cut short.
  damaged,

  /// A recording's audio went away while it was being read.
  sourceChanged,

  storageFull,
  cancelled,

  /// No room where the user chose to keep a backup, which need not be this
  /// phone.
  placeFull,

  /// Made, and it did not arrive whole where it was to be kept.
  notKept,

  /// Anything else the file system said no to.
  io,
}

class BackupException implements LogSafeError {
  const BackupException(this.problem, [this.cause]);

  final BackupProblem problem;

  /// For the log, in this app's own words. Never a path: a file's name may be
  /// someone's.
  final String? cause;

  @override
  String get logText =>
      'BackupException(${problem.name}${cause == null ? '' : ', $cause'})';

  @override
  String toString() => logText;
}

/// How the key is made from the passphrase. Argon2id, the only one there is.
///
/// Stored in each file, so a later version can ask for more work and still open
/// what this one wrote.
class KeyDerivation {
  const KeyDerivation({
    required this.memoryKiB,
    required this.iterations,
    this.parallelism = 1,
  });

  /// 64 MiB, three passes: 0.4 s on the dev Mac. Well above the minimum OWASP
  /// asks for, because the file is meant to be kept where others may reach it.
  static const standard = KeyDerivation(memoryKiB: 64 * 1024, iterations: 3);

  final int memoryKiB;
  final int iterations;
  final int parallelism;

  /// The numbers come from a file anyone may have written. Without a limit, one
  /// could ask a phone for 4 TB of memory before a passphrase is even wrong.
  bool get isReasonable =>
      memoryKiB >= 8 &&
      memoryKiB <= 256 * 1024 &&
      iterations >= 1 &&
      iterations <= 16 &&
      parallelism == 1;
}

/// The first [length] bytes, in the clear and authenticated by every chunk.
class BackupHeader {
  const BackupHeader({
    required this.salt,
    this.derivation = KeyDerivation.standard,
    this.chunkBytes = standardChunkBytes,
  });

  /// Reads a header, and says why it cannot.
  factory BackupHeader.decode(Uint8List bytes) {
    if (bytes.length < _magic.length + 1 || !_startsWithMagic(bytes)) {
      throw const BackupException(BackupProblem.notABackup);
    }
    // Before anything else in it is believed: a later version may lay out the
    // rest differently.
    if (bytes[8] > formatVersion) {
      throw const BackupException(BackupProblem.newerFormat);
    }
    if (bytes.length < length || bytes[8] == 0 || bytes[9] != _argon2id) {
      throw const BackupException(BackupProblem.damaged);
    }
    final data = ByteData.sublistView(bytes);
    final header = BackupHeader(
      derivation: KeyDerivation(
        memoryKiB: data.getUint32(10),
        iterations: data.getUint32(14),
        parallelism: data.getUint8(18),
      ),
      chunkBytes: data.getUint32(19),
      salt: Uint8List.sublistView(bytes, 23, length),
    );
    if (!header.derivation.isReasonable ||
        header.chunkBytes < 1024 ||
        header.chunkBytes > 8 * 1024 * 1024) {
      throw const BackupException(BackupProblem.damaged);
    }
    return header;
  }

  static const int formatVersion = 1;
  static const int saltBytes = 16;
  static const int length = 39;
  static const int standardChunkBytes = 1024 * 1024;

  static const int _argon2id = 1;

  /// `MINUTEBK`.
  static const List<int> _magic = [77, 73, 78, 85, 84, 69, 66, 75];

  /// New for every backup, so no two are ever sealed with the same key and the
  /// nonces may simply count.
  final Uint8List salt;
  final KeyDerivation derivation;

  /// How much plaintext a chunk holds. Every chunk but the last is full.
  final int chunkBytes;

  Uint8List encode() {
    final bytes = Uint8List(length)
      ..setAll(0, _magic)
      ..setAll(23, salt);
    ByteData.sublistView(bytes)
      ..setUint8(8, formatVersion)
      ..setUint8(9, _argon2id)
      ..setUint32(10, derivation.memoryKiB)
      ..setUint32(14, derivation.iterations)
      ..setUint8(18, derivation.parallelism)
      ..setUint32(19, chunkBytes);
    return bytes;
  }

  static bool _startsWithMagic(Uint8List bytes) {
    for (var i = 0; i < _magic.length; i++) {
      if (bytes[i] != _magic[i]) return false;
    }
    return true;
  }
}

/// What a backup says about itself, before any of its files.
class BackupManifest {
  const BackupManifest({
    required this.schemaVersion,
    required this.createdAt,
    required this.includesAudio,
    required this.recordings,
    required this.totalBytes,
    this.appVersion = minuteVersion,
  });

  factory BackupManifest.fromJson(Map<String, Object?> json) => switch (json) {
    {
      'schemaVersion': final int schemaVersion,
      'createdAt': final int createdAt,
      'includesAudio': final bool includesAudio,
      'recordings': final int recordings,
      'totalBytes': final int totalBytes,
      'appVersion': final String appVersion,
    } =>
      BackupManifest(
        schemaVersion: schemaVersion,
        createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt),
        includesAudio: includesAudio,
        recordings: recordings,
        totalBytes: totalBytes,
        appVersion: appVersion,
      ),
    _ => throw const BackupException(BackupProblem.damaged),
  };

  /// The database's, which decides whether this app can open it.
  final int schemaVersion;
  final DateTime createdAt;
  final bool includesAudio;
  final int recordings;

  /// Of the files, without names and tags: what a restore will write.
  final int totalBytes;
  final String appVersion;

  Map<String, Object?> toJson() => {
    'formatVersion': BackupHeader.formatVersion,
    'appVersion': appVersion,
    'schemaVersion': schemaVersion,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'includesAudio': includesAudio,
    'recordings': recordings,
    'totalBytes': totalBytes,
  };

  /// With its length in front.
  Uint8List encode() => _lengthPrefixed(utf8.encode(jsonEncode(toJson())));
}

/// One file of the archive, on its way into a backup.
class BackupEntry {
  const BackupEntry({
    required this.name,
    required this.path,
    required this.bytes,
  });

  static const String database = 'minute.sqlite';
  static const String recordings = 'recordings';

  /// Where it goes: [database], or `recordings/<recording>/<file>`.
  final String name;

  /// Where it is now.
  final String path;
  final int bytes;

  /// The name and the length, which come before the bytes.
  Uint8List encodeHeading() {
    final prefixed = _lengthPrefixed(utf8.encode(name));
    final heading = Uint8List(prefixed.length + 8)..setAll(0, prefixed);
    ByteData.sublistView(heading).setUint64(prefixed.length, bytes);
    return heading;
  }

  static final RegExp _plainName = RegExp(r'^[A-Za-z0-9_][A-Za-z0-9._-]*$');

  /// Whether [name] is one a backup may hold. Only these two shapes, so that no
  /// file, however it was made, can be written outside the restore's own
  /// directory.
  static bool isAllowed(String name) {
    if (name == database) return true;
    final parts = p.posix.split(name);
    return parts.length == 3 &&
        parts.first == recordings &&
        parts.skip(1).every(_plainName.hasMatch);
  }
}

Uint8List _lengthPrefixed(List<int> content) {
  final bytes = Uint8List(4 + content.length)..setAll(4, content);
  ByteData.sublistView(bytes).setUint32(0, content.length);
  return bytes;
}
