/// The file format, end to end: what goes in comes out, and nothing that is not
/// exactly what went in is ever accepted.
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/backup/backup_cipher.dart';
import 'package:minute/features/backup/backup_format.dart';
import 'package:minute/features/backup/backup_job.dart';
import 'package:path/path.dart' as p;

const _passphrase = 'heron under the pier';

/// Fast enough to run in every test. The real cost has a test of its own.
const _quick = KeyDerivation(memoryKiB: 64, iterations: 1);
const _chunk = 4096;
const _sealedChunk = _chunk + sealBytes;

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('minute-backup-job'));
  tearDown(() => dir.deleteSync(recursive: true));

  Uint8List noise(int length, [int seed = 1]) {
    final random = Random(seed);
    return Uint8List.fromList([
      for (var i = 0; i < length; i++) random.nextInt(256),
    ]);
  }

  BackupEntry entry(String name, Uint8List bytes) {
    final file = File(p.join(dir.path, 'source', name))
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes);
    return BackupEntry(name: name, path: file.path, bytes: bytes.length);
  }

  BackupManifest manifestFor(List<BackupEntry> entries) => BackupManifest(
    schemaVersion: 12,
    createdAt: DateTime(2026, 12, 12, 14, 5),
    includesAudio: entries.length > 1,
    recordings: 3,
    totalBytes: entries.fold(0, (sum, e) => sum + e.bytes),
  );

  const out = 'made$backupExtension';

  Future<File> pack(List<BackupEntry> entries) async {
    final path = p.join(dir.path, out);
    await packBackup(
      manifest: manifestFor(entries),
      entries: entries,
      passphrase: _passphrase,
      outPath: path,
      derivation: _quick,
      chunkBytes: _chunk,
    );
    return File(path);
  }

  Future<Directory> unpack(
    File file, {
    String passphrase = _passphrase,
    String into = 'stage',
  }) async {
    final stage = Directory(p.join(dir.path, into))..createSync();
    await unpackBackup(
      path: file.path,
      passphrase: passphrase,
      stagePath: stage.path,
    );
    return stage;
  }

  Matcher failsWith(BackupProblem problem) => throwsA(
    isA<BackupException>().having((e) => e.problem, 'problem', problem),
  );

  /// About ten chunks.
  List<BackupEntry> archive() => [
    entry('minute.sqlite', noise(25000)),
    entry('recordings/a-1/chunk_0000.wav', noise(9000, 2)),
    entry('recordings/a-1/chunk_0001.wav', noise(0)),
    entry('recordings/b-2/chunk_0000.wav', noise(8192, 3)),
  ];

  group('round trip', () {
    test('every file comes back as it was, with its manifest', () async {
      final entries = archive();
      final file = await pack(entries);

      final manifest = await inspectBackup(
        path: file.path,
        passphrase: _passphrase,
      );
      expect(manifest.toJson(), manifestFor(entries).toJson());

      final stage = await unpack(file);
      for (final entry in entries) {
        expect(
          File(p.join(stage.path, entry.name)).readAsBytesSync(),
          File(entry.path).readAsBytesSync(),
          reason: entry.name,
        );
      }
    });

    test('without audio there is still a recordings directory', () async {
      final stage = await unpack(
        await pack([entry('minute.sqlite', noise(100))]),
      );
      expect(Directory(p.join(stage.path, 'recordings')).listSync(), isEmpty);
    });

    test('a stream that fills its last chunk exactly', () async {
      final empty = [entry('minute.sqlite', noise(0))];
      final overhead =
          manifestFor(empty).encode().length +
          empty.single.encodeHeading().length;
      // The manifest grows with the digits of the total, so this is searched
      // for and not computed.
      for (final spare in [3, 4]) {
        final entries = [
          entry('minute.sqlite', noise(2 * _chunk - overhead - spare)),
        ];
        final file = await pack(entries);
        final stage = await unpack(file);
        expect(
          File(p.join(stage.path, 'minute.sqlite')).readAsBytesSync(),
          File(entries.single.path).readAsBytesSync(),
        );
        stage.deleteSync(recursive: true);
        if ((file.lengthSync() - BackupHeader.length) % _sealedChunk == 0) {
          return;
        }
      }
      fail('neither length filled a chunk exactly');
    });

    test('nothing of what is inside can be read in the file', () async {
      final words = Uint8List.fromList('the lease ends in May'.codeUnits);
      final file = await pack([entry('minute.sqlite', words)]);
      final text = String.fromCharCodes(file.readAsBytesSync());
      expect(text, isNot(contains('lease')));
      expect(text, isNot(contains('sqlite')));
      expect(text, isNot(contains('recordings')));
    });

    test('the same archive twice makes two different files', () async {
      final entries = archive();
      final first = (await pack(entries)).readAsBytesSync();
      final second = (await pack(entries)).readAsBytesSync();
      expect(
        first.sublist(BackupHeader.length),
        isNot(second.sublist(BackupHeader.length)),
      );
    });
  });

  group('refuses', () {
    test('a wrong passphrase', () async {
      final file = await pack(archive());
      await expectLater(
        inspectBackup(path: file.path, passphrase: 'heron under the pie'),
        failsWith(BackupProblem.wrongPassphrase),
      );
      await expectLater(
        unpack(file, passphrase: ''),
        failsWith(BackupProblem.wrongPassphrase),
      );
    });

    test('a file cut in the middle of a chunk', () async {
      final file = await pack(archive());
      final bytes = file.readAsBytesSync();
      file.writeAsBytesSync(bytes.sublist(0, bytes.length - 100));
      await expectLater(unpack(file), failsWith(BackupProblem.damaged));
    });

    test('a file cut exactly between two chunks', () async {
      final file = await pack(archive());
      final bytes = file.readAsBytesSync();
      file.writeAsBytesSync(
        bytes.sublist(0, BackupHeader.length + 5 * _sealedChunk),
      );
      await expectLater(unpack(file), failsWith(BackupProblem.damaged));
    });

    test('a file with something added at the end', () async {
      final file = await pack(archive());
      file.writeAsBytesSync([1, 2, 3], mode: FileMode.append);
      await expectLater(unpack(file), failsWith(BackupProblem.damaged));
    });

    test('one changed byte, in a chunk or in its tag', () async {
      final file = await pack(archive());
      final bytes = file.readAsBytesSync();
      for (final at in [
        BackupHeader.length + 3 * _sealedChunk + 17,
        BackupHeader.length + 4 * _sealedChunk - 1,
        bytes.length - 1,
      ]) {
        final changed = Uint8List.fromList(bytes);
        changed[at] ^= 1;
        file.writeAsBytesSync(changed);
        await expectLater(
          unpack(file),
          failsWith(BackupProblem.damaged),
          reason: 'byte $at',
        );
        Directory(p.join(dir.path, 'stage')).deleteSync(recursive: true);
      }
    });

    test('two chunks in each other\'s place', () async {
      final file = await pack(archive());
      final bytes = file.readAsBytesSync();
      Uint8List chunk(int i) => bytes.sublist(
        BackupHeader.length + i * _sealedChunk,
        BackupHeader.length + (i + 1) * _sealedChunk,
      );
      final second = chunk(2);
      final third = chunk(3);
      file.writeAsBytesSync(
        bytes
          ..setAll(BackupHeader.length + 2 * _sealedChunk, third)
          ..setAll(BackupHeader.length + 3 * _sealedChunk, second),
      );
      await expectLater(unpack(file), failsWith(BackupProblem.damaged));
    });

    test('any change to the header', () async {
      final file = await pack(archive());
      final bytes = file.readAsBytesSync();
      for (var at = 0; at < BackupHeader.length; at++) {
        final changed = Uint8List.fromList(bytes);
        changed[at] ^= 1;
        file.writeAsBytesSync(changed);
        await expectLater(
          inspectBackup(path: file.path, passphrase: _passphrase),
          throwsA(isA<BackupException>()),
          reason: 'byte $at',
        );
      }
    });

    test('a file that is not a backup, or not one yet', () async {
      final file = File(p.join(dir.path, 'other'));
      for (final bytes in [<int>[], 'RIFF'.codeUnits, List.filled(4000, 7)]) {
        file.writeAsBytesSync(bytes);
        await expectLater(
          inspectBackup(path: file.path, passphrase: _passphrase),
          failsWith(BackupProblem.notABackup),
        );
      }
    });

    test('a file format from a later version', () async {
      final file = await pack(archive());
      final bytes = file.readAsBytesSync();
      bytes[8] = BackupHeader.formatVersion + 1;
      file.writeAsBytesSync(bytes);
      await expectLater(
        inspectBackup(path: file.path, passphrase: _passphrase),
        failsWith(BackupProblem.newerFormat),
      );
    });

    test('a header that asks for more memory than a phone has', () async {
      final header = BackupHeader(
        salt: noise(BackupHeader.saltBytes),
        derivation: const KeyDerivation(memoryKiB: 1 << 31, iterations: 3),
      );
      final file = File(p.join(dir.path, 'huge'))
        ..writeAsBytesSync([...header.encode(), ...noise(4000)]);
      await expectLater(
        inspectBackup(path: file.path, passphrase: _passphrase),
        failsWith(BackupProblem.damaged),
      );
    });

    test('a file name that leads out of the restore', () async {
      for (final name in [
        '../minute.sqlite',
        '/etc/hosts',
        'recordings/../../x',
        'recordings/a/../x',
        'recordings/a/.hidden',
        'recordings/a',
        'other.sqlite',
      ]) {
        expect(BackupEntry.isAllowed(name), isFalse, reason: name);
      }
      final source = entry('minute.sqlite', noise(10));
      final file = await pack([
        source,
        BackupEntry(
          name: 'recordings/../../escaped',
          path: source.path,
          bytes: source.bytes,
        ),
      ]);
      await expectLater(unpack(file), failsWith(BackupProblem.damaged));
      expect(File(p.join(dir.path, 'escaped')).existsSync(), isFalse);
    });

    test('a backup with no database in it', () async {
      final file = await pack([
        entry('recordings/a-1/chunk_0000.wav', noise(10)),
      ]);
      await expectLater(unpack(file), failsWith(BackupProblem.damaged));
    });
  });

  group('packing', () {
    test('stops when a recording went away, and leaves no file', () async {
      final entries = archive();
      File(entries[1].path).deleteSync();
      await expectLater(pack(entries), failsWith(BackupProblem.sourceChanged));
      expect(File(p.join(dir.path, out)).existsSync(), isFalse);
    });

    test('stops when it is cancelled, and leaves no file', () async {
      final entries = [entry('minute.sqlite', Uint8List(40 << 20))];
      final cancel = CancelSignal();
      final path = p.join(dir.path, out);
      await expectLater(
        packBackup(
          manifest: manifestFor(entries),
          entries: entries,
          passphrase: _passphrase,
          outPath: path,
          derivation: _quick,
          onProgress: (_) => cancel.cancel(),
          cancel: cancel,
        ),
        failsWith(BackupProblem.cancelled),
      );
      expect(File(path).existsSync(), isFalse);
    });
  });

  test('the version in a backup is the one in the pubspec', () {
    final line = File(
      'pubspec.yaml',
    ).readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    expect(line, startsWith('version: $minuteVersion+'));
  });

  test('is named by the day it was made', () {
    expect(
      backupFileName(DateTime(2026, 2, 7)),
      'Minute backup 2026-02-07.minutebackup',
    );
  });

  // The bar is 30 MB/s on the dev Mac, key and disk included. The number is
  // printed too, because that is what a change to the cipher is judged by.
  //
  // The best of three rounds. Beside the rest of the suite a round measures how
  // busy the machine is; a cipher that became slow is slow in all of them.
  //
  // Tagged `speed`: CI leaves the tag out, because a shared runner's disk says
  // nothing about the cipher. It runs in every local `flutter test`.
  test('packs and unpacks at 30 MB/s or more', () async {
    const bar = 30;
    const megabytes = 128;
    final entries = [
      entry('minute.sqlite', noise(1 << 20)),
      for (var i = 0; i < megabytes - 1; i++)
        entry('recordings/r-1/chunk_$i.wav', Uint8List(1 << 20)),
    ];
    final path = p.join(dir.path, out);
    double rate(Stopwatch watch) =>
        megabytes * 1000 / watch.elapsedMilliseconds;

    var packed = 0.0;
    var unpacked = 0.0;
    for (var round = 1; round <= 3; round++) {
      final packing = Stopwatch()..start();
      await packBackup(
        manifest: manifestFor(entries),
        entries: entries,
        passphrase: _passphrase,
        outPath: path,
      );
      packing.stop();
      final unpacking = Stopwatch()..start();
      // Its own folder: nothing is unpacked over a file that is there.
      await unpack(File(path), into: 'stage-$round');
      unpacking.stop();
      stdout.writeln(
        'backup throughput: packed at ${rate(packing).round()} MB/s, '
        'unpacked at ${rate(unpacking).round()} MB/s',
      );
      packed = max(packed, rate(packing));
      unpacked = max(unpacked, rate(unpacking));
      if (packed > bar && unpacked > bar) break;
    }
    expect(packed, greaterThan(bar));
    expect(unpacked, greaterThan(bar));
  }, tags: 'speed');
}
