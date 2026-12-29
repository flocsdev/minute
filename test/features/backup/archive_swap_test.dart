/// The swap, stopped between every two things it does.
///
/// A process can be killed anywhere, and what must never happen is a phone with
/// half of each archive, or neither.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/backup/archive_swap.dart';
import 'package:minute/features/backup/backup_format.dart';
import 'package:path/path.dart' as p;

/// Dies before or after the operation numbered [at]. An error and not an
/// exception, because nothing may catch it: a killed process runs no handlers.
class _KilledAt extends SwapFiles {
  _KilledAt(this.at, {required this.after});

  final int at;
  final bool after;
  int _count = 0;

  void _do(void Function() operation) {
    final mine = _count++ == at;
    if (mine && !after) throw StateError('killed');
    operation();
    if (mine) throw StateError('killed');
  }

  @override
  void rename(FileSystemEntity from, String to) =>
      _do(() => super.rename(from, to));

  @override
  void delete(FileSystemEntity entity) => _do(() => super.delete(entity));
}

/// The disk says no to the rename numbered [at], and to nothing else. With
/// [diesAt], the process then dies before the rename of that number.
class _RefusesRename extends SwapFiles {
  _RefusesRename(this.at, {this.diesAt});

  final int at;
  final int? diesAt;
  int _count = 0;

  @override
  void rename(FileSystemEntity from, String to) {
    final mine = _count++;
    if (mine == at) throw FileSystemException('refused', to);
    if (mine == diesAt) throw StateError('killed');
    super.rename(from, to);
  }
}

/// The old archive will not be deleted.
class _KeepsOld extends SwapFiles {
  @override
  void delete(FileSystemEntity entity) {
    final name = p.basename(entity.path);
    if (name == 'replaced' || name == 'restore') {
      throw FileSystemException('refused', entity.path);
    }
    super.delete(entity);
  }
}

final _manifest = BackupManifest(
  schemaVersion: 12,
  createdAt: DateTime(2026, 12, 12, 21, 40),
  includesAudio: true,
  recordings: 38,
  totalBytes: 4096,
);

/// Restored, and able to say from what.
final _isRestored = isA<ArchiveRestored>().having(
  (outcome) => outcome.manifest?.toJson(),
  'manifest',
  _manifest.toJson(),
);

void main() {
  late Directory support;
  late RestoreArea area;

  setUp(() {
    support = Directory.systemTemp.createTempSync('minute-swap');
    area = RestoreArea(support);
  });
  tearDown(() => support.deleteSync(recursive: true));

  void write(Directory dir, String name, String contents) =>
      File(p.join(dir.path, name))
        ..createSync(recursive: true)
        ..writeAsStringSync(contents);

  void lay({bool liveAudio = true}) {
    write(support, 'minute.sqlite', 'old');
    write(support, 'minute.sqlite-wal', 'old log');
    write(support, 'minute.sqlite-shm', 'old index');
    write(support, 'models/kept.bin', 'model');
    if (liveAudio) write(support, 'recordings/a/0.wav', 'old audio');
    write(area.staged, 'minute.sqlite', 'new');
    write(area.staged, 'recordings/b/0.wav', 'new audio');
  }

  /// Every file under [support], by name.
  Map<String, String> contents() => {
    for (final file in support.listSync(recursive: true).whereType<File>())
      p.relative(file.path, from: support.path): file.readAsStringSync(),
  };

  const restored = {
    'minute.sqlite': 'new',
    'recordings/b/0.wav': 'new audio',
    'models/kept.bin': 'model',
  };
  const untouched = {
    'minute.sqlite': 'old',
    'minute.sqlite-wal': 'old log',
    'minute.sqlite-shm': 'old index',
    'recordings/a/0.wav': 'old audio',
    'models/kept.bin': 'model',
  };

  test('replaces the database, its log and the audio, and nothing else', () {
    lay();
    expect(ArchiveSwap(area).run(_manifest), _isRestored);
    expect(contents(), restored);
    expect(area.root.existsSync(), isFalse);
  });

  test('a phone with no recordings directory yet', () {
    lay(liveAudio: false);
    expect(ArchiveSwap(area).run(_manifest), _isRestored);
    expect(contents(), restored);
  });

  test('an ordinary launch does nothing', () {
    write(support, 'minute.sqlite', 'old');
    expect(ArchiveSwap(area).settle(), isA<NothingToSwap>());
    expect(contents(), {'minute.sqlite': 'old'});
  });

  test('a restore killed before it was complete is cleared away', () {
    lay();
    write(area.incoming, 'x/backup', 'file');
    expect(ArchiveSwap(area).settle(), isA<NothingToSwap>());
    expect(contents(), untouched);
    expect(area.root.existsSync(), isFalse);
  });

  // The marker under its name, four old things aside, two new ones in, the
  // marker renamed; then the staging area, the old archive, the marker and the
  // directory deleted.
  const operations = 12;

  test('killed at any point, the next launch finishes it and says so', () {
    var killed = 0;
    for (final after in [false, true]) {
      for (var at = 0; ; at++) {
        lay();
        final swap = ArchiveSwap(area, files: _KilledAt(at, after: after));
        try {
          swap.run(_manifest);
          // Nothing was left to be killed in: every point has been tried.
          break;
        } on StateError {
          killed++;
        }
        final outcome = ArchiveSwap(area).settle();
        final reason = 'operation $at, after: $after';
        if (at == 0 && !after) {
          // Before anything said that the staged archive was complete.
          expect(outcome, isA<NothingToSwap>(), reason: reason);
          expect(contents(), untouched, reason: reason);
        } else {
          // With the marker deleted, only an empty directory was left, and the
          // process had an instant to say it itself.
          final told = at > 10 || (at == 10 && after);
          expect(
            outcome,
            told ? isA<NothingToSwap>() : _isRestored,
            reason: reason,
          );
          expect(contents(), restored, reason: reason);
        }
        expect(area.root.existsSync(), isFalse);
        expect(ArchiveSwap(area).settle(), isA<NothingToSwap>());
        support.listSync().forEach((e) => e.deleteSync(recursive: true));
      }
      support.listSync().forEach((e) => e.deleteSync(recursive: true));
    }
    expect(killed, 2 * operations);
  });

  test('killed again while finishing, it is finished the time after', () {
    for (var first = 0; first < operations; first++) {
      for (var second = 0; second < operations; second++) {
        lay();
        ArchiveSwap swap(int at) =>
            ArchiveSwap(area, files: _KilledAt(at, after: true));
        expect(() => swap(first).run(_manifest), throwsStateError);
        try {
          swap(second).settle();
        } on StateError {
          // Killed again. Or there was too little left to be killed in.
        }
        ArchiveSwap(area).settle();
        expect(contents(), restored, reason: 'killed at $first, then $second');
        support.listSync().forEach((e) => e.deleteSync(recursive: true));
      }
    }
  });

  test('a move that fails puts back everything that was here', () {
    // From 1: the marker's own rename is not one that puts anything back.
    for (var at = 1; at <= 6; at++) {
      lay();
      expect(
        ArchiveSwap(area, files: _RefusesRename(at)).run(_manifest),
        isA<ArchivePutBack>(),
        reason: 'rename $at',
      );
      expect(contents(), untouched, reason: 'rename $at');
      expect(area.root.existsSync(), isFalse);
    }
  });

  test('killed while putting things back, nothing is lost', () {
    for (var at = 2; at <= 6; at++) {
      for (var later = 1; later <= at; later++) {
        lay();
        final swap = ArchiveSwap(
          area,
          files: _RefusesRename(at, diesAt: at + later),
        );
        try {
          swap.run(_manifest);
        } on StateError {
          ArchiveSwap(area).settle();
        }
        expect(
          contents(),
          anyOf(untouched, restored),
          reason: 'refused $at, killed $later later',
        );
        support.listSync().forEach((e) => e.deleteSync(recursive: true));
      }
    }
  });

  test('put back and killed while tidying up, the next launch says so', () {
    lay();
    write(area.root, 'undone', '');
    area.staged.deleteSync(recursive: true);
    write(area.staged, 'minute.sqlite', 'half of the new one is gone');
    expect(ArchiveSwap(area).settle(), isA<ArchivePutBack>());
    expect(contents(), untouched);
    expect(ArchiveSwap(area).settle(), isA<NothingToSwap>());
  });

  test('is restored even when what it was cannot be read any more', () {
    lay();
    area.ready.writeAsStringSync('not json');
    final outcome = ArchiveSwap(area).settle();
    expect((outcome as ArchiveRestored).manifest, isNull);
    expect(contents(), restored);
  });

  test('leftovers that will not go are not told about at every launch', () {
    lay();
    expect(ArchiveSwap(area, files: _KeepsOld()).run(_manifest), _isRestored);
    expect(ArchiveSwap(area).settle(), isA<NothingToSwap>());
    expect(contents(), restored);
  });
}
