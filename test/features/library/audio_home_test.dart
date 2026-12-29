/// Kept audio is brought out of the directory the system may empty, once, and
/// nothing that happens on the way loses any of it.
///
/// Every failure here is silent on a phone: a recording that lost its audio
/// looks like one whose audio was not kept.
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/models/backup_exclusion.dart';
import 'package:minute/features/library/audio_home.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:path/path.dart' as p;

void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late Directory root;
  late Directory support;
  late Directory temporary;

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    root = Directory.systemTemp.createTempSync('minute_home');
    support = Directory(p.join(root.path, 'files'))..createSync();
    temporary = Directory(p.join(root.path, 'cache'))..createSync();
  });

  tearDown(() async {
    await db.close();
    root.deleteSync(recursive: true);
  });

  AudioHome home({Future<void> Function(Directory, String)? rename}) =>
      rename == null
      ? AudioHome(database: db, support: support, temporary: temporary)
      : AudioHome(
          database: db,
          support: support,
          temporary: temporary,
          rename: rename,
        );

  String oldPath(String uuid) => p.join(temporary.path, 'minute_chunks', uuid);
  String newPath(String uuid) => p.join(support.path, 'recordings', uuid);

  void writeAudio(String path) {
    Directory(path).createSync(recursive: true);
    File(p.join(path, 'chunk_00000.wav')).writeAsStringSync('first $path');
    File(p.join(path, 'chunk_00001.wav')).writeAsStringSync('second');
    File(p.join(path, 'gaps.json')).writeAsStringSync('[]');
  }

  void expectAudio(String uuid) {
    final files = Directory(
      newPath(uuid),
    ).listSync().map((file) => p.basename(file.path));
    expect(
      files,
      unorderedEquals(['chunk_00000.wav', 'chunk_00001.wav', 'gaps.json']),
    );
    expect(
      File(p.join(newPath(uuid), 'chunk_00000.wav')).readAsStringSync(),
      'first ${oldPath(uuid)}',
    );
    expect(Directory(oldPath(uuid)).existsSync(), isFalse);
  }

  /// A recording as an earlier version left it, its audio in the cache.
  Future<int> keep(
    String uuid, {
    RecordingLifecycle state = RecordingLifecycle.ready,
  }) async {
    writeAudio(oldPath(uuid));
    final recording = await repo.startRecording(
      uuid: uuid,
      title: 'Kept',
      startedAt: DateTime(2026, 12, 25),
      asrModelId: 'parakeet',
      effectiveSampleRate: 16000,
    );
    await repo.finishRecording(
      recordingId: recording.id,
      endedAt: DateTime(2026, 12, 25, 1),
      duration: const Duration(minutes: 1),
      audioPath: oldPath(uuid),
      audioBytes: 10,
      audioRetained: true,
    );
    await repo.setState(recording.id, state);
    return recording.id;
  }

  Future<Recording> read(int id) async => (await repo.byId(id))!;

  test('a fresh install gets an empty directory of its own', () async {
    final dir = await home().open();
    expect(dir.path, p.join(support.path, 'recordings'));
    expect(dir.listSync(), isEmpty);
  });

  test(
    'recordings are written there, and not where the system may empty',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(
        paths,
        (call) async => switch (call.method) {
          'getApplicationSupportDirectory' => support.path,
          'getTemporaryDirectory' => temporary.path,
          _ => null,
        },
      );
      addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);
      final id = await keep('kept');

      final dir = await container.read(chunkDirectoryProvider.future);

      expect(dir.path, p.join(support.path, 'recordings'));
      expect((await read(id)).audioPath, newPath('kept'));
    },
  );

  test('kept audio moves in, and its recording knows', () async {
    final kept = await keep('kept');
    final owed = await keep('owed', state: RecordingLifecycle.transcribing);
    final deleted = await keep('deleted');
    await repo.softDelete(deleted);

    await home().open();

    for (final (id, uuid) in [
      (kept, 'kept'),
      (owed, 'owed'),
      (deleted, 'deleted'),
    ]) {
      expectAudio(uuid);
      expect((await read(id)).audioPath, newPath(uuid));
      expect((await read(id)).audioRetained, isTrue);
    }
    expect((await read(owed)).state, RecordingLifecycle.transcribing);

    // Once: the next launch finds nothing to do.
    await home(rename: (_, _) => fail('moved again')).open();
    expectAudio('kept');
  });

  test('audio of a recording the app died in moves too', () async {
    await repo.startRecording(
      uuid: 'cut-off',
      title: 'Cut off',
      startedAt: DateTime(2026, 12, 25),
      asrModelId: 'parakeet',
      effectiveSampleRate: 16000,
    );
    writeAudio(oldPath('cut-off'));
    await home().open();
    expectAudio('cut-off');
  });

  test('audio nothing refers to stays where the system may have it', () async {
    final id = await keep('discarded');
    await (db.update(db.recordings)..where((r) => r.id.equals(id))).write(
      const RecordingsCompanion(
        audioPath: Value(null),
        audioRetained: Value(false),
      ),
    );
    final dir = await home().open();
    expect(dir.listSync(), isEmpty);
    expect(Directory(oldPath('discarded')).existsSync(), isTrue);
  });

  group('interrupted', () {
    test('after a move, before its row was written', () async {
      final id = await keep('kept');
      Directory(newPath('kept')).parent.createSync();
      Directory(oldPath('kept')).renameSync(newPath('kept'));

      await home().open();

      expectAudio('kept');
      expect((await read(id)).audioPath, newPath('kept'));
    });

    test('in the middle of a copy', () async {
      final id = await keep('kept');
      final partial = Directory('${newPath('kept')}.moving')
        ..createSync(recursive: true);
      File(p.join(partial.path, 'chunk_00000.wav')).writeAsStringSync('fir');

      await home(rename: _otherFileSystem).open();

      expectAudio('kept');
      expect((await read(id)).audioPath, newPath('kept'));
      expect(partial.existsSync(), isFalse);
    });

    test('after a copy, before the original was deleted', () async {
      final id = await keep('kept');
      Directory(newPath('kept')).createSync(recursive: true);
      for (final file in Directory(oldPath('kept')).listSync()) {
        (file as File).copySync(p.join(newPath('kept'), p.basename(file.path)));
      }

      await home().open();

      expectAudio('kept');
      expect((await read(id)).audioPath, newPath('kept'));
    });
  });

  test('one that cannot be moved keeps the path that works', () async {
    final stuck = await keep('stuck');
    final kept = await keep('kept');
    // A directory inside is nothing Minute writes, and a copy would miss it.
    Directory(p.join(oldPath('stuck'), 'unknown')).createSync();

    await home(rename: _otherFileSystem).open();

    expect((await read(stuck)).audioPath, oldPath('stuck'));
    expect(
      File(p.join(oldPath('stuck'), 'chunk_00001.wav')).existsSync(),
      isTrue,
    );
    expectAudio('kept');
    expect((await read(kept)).audioPath, newPath('kept'));

    await home().open();
    expect((await read(stuck)).audioPath, newPath('stuck'));
  });

  test('a path from before an iOS update is corrected', () async {
    final id = await keep('kept');
    await home().open();
    await (db.update(db.recordings)..where((r) => r.id.equals(id))).write(
      const RecordingsCompanion(
        audioPath: Value('/var/containers/OLD-ID/recordings/kept'),
      ),
    );
    await home().open();
    expect((await read(id)).audioPath, newPath('kept'));
  });

  test('nobody reads a path whose directory has just gone', () async {
    final id = await keep('kept');
    final moved = Completer<void>();
    final asked = Completer<void>();
    final opening = home(
      rename: (from, to) async {
        await from.rename(to);
        moved.complete();
        await asked.future;
      },
    ).open();

    await moved.future;
    final reading = read(id);
    asked.complete();
    expect((await reading).audioPath, newPath('kept'));
    await opening;
  });

  group('discarded audio', () {
    test('is deleted', () async {
      final id = await keep('kept');
      await home().open();
      await repo.discardAudio(id);
      expect(Directory(newPath('kept')).existsSync(), isFalse);
      expect((await read(id)).audioRetained, isFalse);
    });

    test('is left to a replay still reading it, and swept after', () async {
      final id = await keep('owed', state: RecordingLifecycle.transcribing);
      await home().open();
      await repo.discardAudio(id);
      expect(Directory(newPath('owed')).existsSync(), isTrue);
      expect((await read(id)).audioPath, isNull);

      await home().open();
      expect(Directory(newPath('owed')).existsSync(), isFalse);
    });
  });

  group('on iOS', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = BackupExclusion();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.iOS);
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel.channel, null);
    });

    test('the directory is out of the backup before audio is in it', () async {
      await keep('kept');
      final excluded = <Object?>[];
      messenger.setMockMethodCallHandler(channel.channel, (call) async {
        expect(Directory(newPath('kept')).existsSync(), isFalse);
        excluded.add(call.arguments);
        return null;
      });
      await home().open();
      expect(excluded, [
        [p.join(support.path, 'recordings')],
      ]);
      expectAudio('kept');
    });
  });
}

Future<void> _otherFileSystem(Directory from, String to) =>
    throw FileSystemException('Cross-device link', from.path);
