/// A backup made and restored through the two services, with real databases and
/// real files. Only the platform is missing: the picker, the share sheet and
/// the question of how much room there is.
///
/// Everyone and everything named here is invented.
library;

import 'dart:io';

import 'package:drift/drift.dart' show QueryExecutor, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/connection.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_registry.dart';
import 'package:minute/core/models/model_selection.dart';
import 'package:minute/core/result.dart';
import 'package:minute/core/settings/preferences_store.dart';
import 'package:minute/core/storage_probe.dart';
import 'package:minute/features/backup/archive_swap.dart';
import 'package:minute/features/backup/backup_file_port.dart';
import 'package:minute/features/backup/backup_format.dart';
import 'package:minute/features/backup/backup_job.dart';
import 'package:minute/features/backup/backup_outlet.dart';
import 'package:minute/features/backup/backup_service.dart';
import 'package:minute/features/backup/restore_service.dart';
import 'package:minute/features/library/audio_home.dart';
import 'package:minute/features/library/minute_status.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/onboarding/launch_controller.dart';
import 'package:path/path.dart' as p;

import '../../db/generated_migrations/schema_v11.dart' as v11;

import 'backup_fakes.dart' show wrongPassphrase;

const _passphrase = 'heron under the pier';
const _quick = KeyDerivation(memoryKiB: 64, iterations: 1);
final _made = DateTime(2026, 12, 12, 14, 5);
final _manifest = BackupManifest(
  schemaVersion: 12,
  createdAt: _made,
  includesAudio: true,
  recordings: 1,
  totalBytes: 1,
);

class _Storage implements StorageProbe {
  int? free;

  @override
  Future<int?> freeBytes() async => free;
}

/// Hands over [file] the way the platforms do: as a copy.
class _Picker implements BackupFilePort {
  File? file;

  @override
  Future<PickedBackup?> pickBackup(Directory dest) async {
    final chosen = file;
    if (chosen == null) return null;
    final copy = File(p.join(dest.path, 'id', p.basename(chosen.path)));
    copy.createSync(recursive: true);
    return BackupPicked(chosen.copySync(copy.path));
  }
}

/// Where a backup goes, on the test's own disk.
class _Place implements BackupOutlet, BackupPlace {
  _Place(this.directory);

  final Directory directory;

  /// Where the last one was put.
  File? saved;

  /// Nobody chooses a place.
  bool backsOut = false;

  /// The share sheet, closed.
  bool keepsNothing = false;

  /// What goes wrong while it is written.
  BackupProblem? fails;
  bool deletes = true;
  int discarded = 0;

  /// Runs while the place is being asked for.
  void Function()? whileChoosing;

  @override
  bool onThisPhone = false;

  @override
  Future<BackupPlace?> choose(String name) async {
    whileChoosing?.call();
    if (backsOut) return null;
    saved = File(p.join(directory.path, name));
    return this;
  }

  @override
  Future<SavedBackup?> keep(
    File file, {
    void Function(int bytes)? onProgress,
    CancelSignal? cancel,
  }) async {
    if (keepsNothing) return null;
    if (fails case final problem?) throw BackupException(problem);
    file.copySync(saved!.path);
    onProgress?.call(file.lengthSync());
    return SavedBackup(name: p.basename(saved!.path), onThisPhone: onThisPhone);
  }

  @override
  Future<bool> discard() async {
    discarded++;
    return deletes;
  }
}

/// Each phone's database is a type of its own. Drift warns about two of one
/// type, which is right in the app and noise about two phones.
class _OldDatabase extends AppDatabase {
  _OldDatabase(super.executor);
}

class _NewDatabase extends AppDatabase {
  _NewDatabase(super.executor);
}

/// One phone: its own directories, its own database on disk.
class _Phone {
  _Phone(Directory root, String name, this._database)
    : support = Directory(p.join(root.path, name, 'files'))
        ..createSync(recursive: true),
      temporary = Directory(p.join(root.path, name, 'cache'))
        ..createSync(recursive: true) {
    open();
  }

  final AppDatabase Function(QueryExecutor) _database;
  final Directory support;
  final Directory temporary;
  final storage = _Storage();
  final picker = _Picker();
  late AppDatabase db;

  late final place = _Place(support.parent);

  void open() => db = _database(
    NativeDatabase(
      File(p.join(support.path, 'minute.sqlite')),
      setup: applyPragmas,
    ),
  );

  DriftRecordingRepository get library => DriftRecordingRepository(db);
  DriftPreferencesStore get preferences => DriftPreferencesStore(db);

  String audioPath(String uuid) => p.join(support.path, 'recordings', uuid);

  Future<Directory> audioHome() =>
      AudioHome(database: db, support: support, temporary: temporary).open();

  BackupService get backup => BackupService(
    database: db,
    audioHome: audioHome,
    storage: storage,
    directory: () async => temporary,
    outlet: place,
    clock: () => _made,
    derivation: _quick,
  );

  RestoreService get restore => RestoreService(
    database: db,
    support: () async => support,
    files: picker,
    storage: storage,
  );

  /// The part `MinuteRoot` does: close, swap, open again.
  Future<SwapOutcome> swap() async {
    await db.close();
    final outcome = ArchiveSwap(RestoreArea(support)).run(_manifest);
    open();
    return outcome;
  }

  Future<Recording> record(
    String uuid,
    String title, {
    bool audio = true,
    RecordingLifecycle state = RecordingLifecycle.ready,
  }) async {
    final recording = await library.startRecording(
      uuid: uuid,
      title: title,
      startedAt: DateTime(2026, 12, 1, 9),
      asrModelId: 'parakeet',
      effectiveSampleRate: 16000,
    );
    await library.appendSegments(recording.id, [
      NewSegment(
        idx: 0,
        start: Duration.zero,
        end: const Duration(seconds: 3),
        text: 'What $title was about.',
      ),
    ]);
    if (audio) {
      File(p.join(audioPath(uuid), 'chunk_00000.wav'))
        ..createSync(recursive: true)
        ..writeAsStringSync('audio of $uuid');
    }
    await library.finishRecording(
      recordingId: recording.id,
      endedAt: DateTime(2026, 12, 1, 10),
      duration: const Duration(hours: 1),
      audioPath: audio ? audioPath(uuid) : null,
      audioBytes: audio ? 16 : null,
      audioRetained: audio,
    );
    await library.setState(recording.id, state);
    return recording;
  }

  Future<List<String>> titles() async =>
      [for (final row in await db.select(db.recordings).get()) row.title]
        ..sort();

  bool hasAudio(String uuid) =>
      File(p.join(audioPath(uuid), 'chunk_00000.wav')).existsSync();
}

void main() {
  late Directory root;
  late _Phone old;
  late _Phone fresh;

  setUp(() {
    root = Directory.systemTemp.createTempSync('minute-backup');
    old = _Phone(root, 'old', _OldDatabase.new);
    fresh = _Phone(root, 'new', _NewDatabase.new);
  });

  tearDown(() async {
    await old.db.close();
    await fresh.db.close();
    root.deleteSync(recursive: true);
  });

  Future<File> makeOn(_Phone phone, {bool audio = true}) async {
    final result = await phone.backup.make(
      passphrase: _passphrase,
      includeAudio: audio,
    );
    expect(result.valueOrNull?.at, _made, reason: '${result.failureOrNull}');
    return phone.place.saved!;
  }

  /// Everything up to the swap, as the screen does it.
  Future<Result<void>> stageOn(_Phone phone, File backup) async {
    phone.picker.file = backup;
    final file = (await phone.restore.pick()).valueOrNull;
    final manifest = await phone.restore.open(file!, _passphrase);
    return switch (manifest) {
      Ok(:final value) => phone.restore.stage(file, _passphrase, value),
      Err(:final failure) => Err(failure),
    };
  }

  Future<void> restoreOn(_Phone phone, File backup) async {
    final staged = await stageOn(phone, backup);
    expect(staged.isOk, isTrue, reason: '${staged.failureOrNull}');
    expect(await phone.swap(), isA<ArchiveRestored>());
  }

  group('a backup', () {
    test('comes back on another phone with its audio', () async {
      await old.record('r-1', 'Lease renewal');
      await old.record('r-2', 'Garden plan', audio: false);
      await old.preferences.put(PreferenceKey.retainAudio, 'true');
      await fresh.record('r-9', 'Only on the new phone');

      await restoreOn(fresh, await makeOn(old));

      expect(await fresh.titles(), ['Garden plan', 'Lease renewal']);
      expect((await fresh.preferences.read()).retainAudio, isTrue);
      expect(fresh.hasAudio('r-9'), isFalse);

      // The rows still name the old phone's directories. `AudioHome` is what
      // puts that right at launch.
      await fresh.audioHome();
      final lease = (await fresh.library.byUuid('r-1'))!;
      expect(lease.audioPath, fresh.audioPath('r-1'));
      expect(lease.audioRetained, isTrue);
      expect(fresh.hasAudio('r-1'), isTrue);
      expect(
        (await fresh.library.segmentsOf(lease.id)).single.text,
        'What Lease renewal was about.',
      );
    });

    test('says when it was made, on both phones', () async {
      await old.record('r-1', 'Lease renewal');
      final backup = await makeOn(old);
      expect((await old.preferences.read()).lastBackupAt, _made);
      await restoreOn(fresh, backup);
      expect((await fresh.preferences.read()).lastBackupAt, _made);
    });

    test('leaves nothing behind where it was written', () async {
      await old.record('r-1', 'Lease renewal');
      await makeOn(old);
      expect(old.temporary.listSync(), isEmpty);
    });

    Future<Result<MadeBackup?>> make({
      BackupStepProgress? onProgress,
      CancelSignal? cancel,
    }) => old.backup.make(
      passphrase: _passphrase,
      includeAudio: true,
      onProgress: onProgress,
      cancel: cancel,
    );

    test('that nobody saved is deleted and was never made', () async {
      await old.record('r-1', 'Lease renewal');
      old.place.keepsNothing = true;
      final result = await make();
      expect(result, isA<Ok<MadeBackup?>>());
      expect(result.valueOrNull, isNull);
      expect(old.temporary.listSync(), isEmpty);
      expect((await old.preferences.read()).lastBackupAt, isNull);
    });

    test('asks for the place first, so backing out costs nothing', () async {
      await old.record('r-1', 'Lease renewal');
      old.place
        ..backsOut = true
        ..whileChoosing = () => expect(old.temporary.listSync(), isEmpty);
      final steps = <BackupStep>{};
      final result = await make(onProgress: (step, _, _) => steps.add(step));
      expect(result.failureOrNull!.kind, FailureKind.cancelled);
      expect(steps, {BackupStep.choosing});
      expect(old.temporary.listSync(), isEmpty);
      expect((await old.preferences.read()).lastBackupAt, isNull);
    });

    test(
      'goes through its steps in order, and says what it is called',
      () async {
        await old.record('r-1', 'Lease renewal');
        old.place.onThisPhone = true;
        final steps = <BackupStep>[];
        final result = await make(
          onProgress: (step, done, total) {
            if (steps.lastOrNull != step) steps.add(step);
            expect(done, lessThanOrEqualTo(total));
          },
        );
        expect(steps, BackupStep.values);
        final saved = result.valueOrNull!.saved;
        expect(saved.name, 'Minute backup 2026-12-12.minutebackup');
        expect(saved.onThisPhone, isTrue);
      },
    );

    test('that did not arrive is no backup, and nothing is left', () async {
      await old.record('r-1', 'Lease renewal');
      for (final (problem, says) in [
        (BackupProblem.placeFull, 'no room for the backup where you chose'),
        (BackupProblem.notKept, "didn't arrive complete"),
      ]) {
        old.place.fails = problem;
        final failure = (await make()).failureOrNull!;
        expect(failure.message, contains(says));
        expect(failure.message, isNot(contains('unfinished file')));
        expect(old.temporary.listSync(), isEmpty);
      }
      expect(old.place.discarded, 2);
      expect((await old.preferences.read()).lastBackupAt, isNull);
    });

    test('that could not be deleted again is told about, even to someone who '
        'stopped it', () async {
      await old.record('r-1', 'Lease renewal');
      old.place
        ..fails = BackupProblem.cancelled
        ..deletes = false;
      final failure = (await make()).failureOrNull!;
      expect(failure.kind, isNot(FailureKind.cancelled));
      expect(failure.message, contains('An unfinished file is still where'));
    });

    test('needs its room twice only when it is kept on this phone', () async {
      await old.record('r-1', 'Lease renewal');
      File(
        p.join(old.audioPath('r-1'), 'chunk_00001.wav'),
      ).writeAsBytesSync(List.filled(20 << 20, 5));
      old.storage.free = 60 << 20;
      expect((await make()).isOk, isTrue);

      old.place.onThisPhone = true;
      final failure = (await make()).failureOrNull!;
      expect(failure.kind, FailureKind.storageFull);
      expect(failure.message, contains('somewhere other than this phone'));
      expect(old.place.discarded, 1);

      old.storage.free = 10 << 20;
      expect(
        (await make()).failureOrNull!.message,
        isNot(contains('somewhere other')),
        reason: 'that would not be enough either',
      );
    });

    test('leaves out a deleted recording, and its text and audio', () async {
      await old.record('r-1', 'Lease renewal');
      final gone = await old.record('r-2', 'Surprise party');
      await old.library.softDelete(gone.id);

      final measured = await old.backup.measure();
      expect(measured!.recordings, 1);
      await restoreOn(fresh, await makeOn(old));

      expect(await fresh.titles(), ['Lease renewal']);
      expect(fresh.hasAudio('r-2'), isFalse);
      await fresh.db.close();
      final bytes = File(
        p.join(fresh.support.path, 'minute.sqlite'),
      ).readAsBytesSync();
      expect(String.fromCharCodes(bytes), isNot(contains('Surprise party')));
      fresh.open();
      // Here it can still be undone.
      await old.library.restore(gone.id);
      expect(await old.titles(), ['Lease renewal', 'Surprise party']);
      expect(old.hasAudio('r-2'), isTrue);
    });

    test('carries what was ticked off, but not in a deleted recording',
        () async {
      final lease = await old.record('r-1', 'Lease renewal');
      final gone = await old.record('r-2', 'Surprise party');
      for (final (recording, key) in [
        (lease, 'sign the lease'),
        (gone, 'order the cake'),
      ]) {
        await old.db
            .into(old.db.doneToDos)
            .insert(
              DoneToDosCompanion.insert(
                recordingId: recording.id,
                lineKey: key,
                doneAt: 1764580000000,
              ),
            );
      }
      await old.library.softDelete(gone.id);

      await restoreOn(fresh, await makeOn(old));

      final tick = (await fresh.db.select(fresh.db.doneToDos).get()).single;
      expect(tick.lineKey, 'sign the lease');
      expect(tick.doneAt, 1764580000000);
      expect(tick.recordingId, (await fresh.library.byUuid('r-1'))?.id);
    });

    test('is refused when there is no room, and says both numbers', () async {
      await old.record('r-1', 'Lease renewal');
      old.storage.free = 3 * 1024 * 1024;
      final result = await old.backup.make(
        passphrase: _passphrase,
        includeAudio: true,
      );
      final failure = result.failureOrNull!;
      expect(failure.kind, FailureKind.storageFull);
      expect(failure.message, contains('needs 33 MB'));
      expect(failure.message, contains('has 3.0 MB'));
      expect(old.temporary.listSync(), isEmpty);
    });

    test('can be stopped, and leaves nothing', () async {
      await old.record('r-1', 'Lease renewal');
      final result = await old.backup.make(
        passphrase: _passphrase,
        includeAudio: true,
        cancel: CancelSignal()..cancel(),
      );
      expect(result.failureOrNull!.kind, FailureKind.cancelled);
      expect(old.temporary.listSync(), isEmpty);
    });

    test('left half made by a killed process is cleared at launch', () {
      File(
        p.join(old.temporary.path, 'minute-backup', 'minute.sqlite'),
      ).createSync(recursive: true);
      BackupService.sweep(old.temporary);
      expect(old.temporary.listSync(), isEmpty);
    });
  });

  group('without audio', () {
    test('every recording reads as one whose audio was deleted', () async {
      await old.record('r-1', 'Lease renewal');
      final owed = await old.record(
        'r-2',
        'Never transcribed',
        state: RecordingLifecycle.transcribing,
      );
      await restoreOn(fresh, await makeOn(old, audio: false));
      await fresh.audioHome();

      for (final row in await fresh.db.select(fresh.db.recordings).get()) {
        expect(row.audioPath, isNull, reason: row.title);
        expect(row.audioBytes, isNull, reason: row.title);
        expect(row.audioRetained, isFalse, reason: row.title);
      }
      // The same row that "Delete audio, keep transcripts" leaves on the phone
      // it was recorded on: not transcribed, and nothing offered.
      await old.library.discardAudio(owed.id);
      final here = (await fresh.library.byUuid('r-2'))!;
      final there = (await old.library.byUuid('r-2'))!;
      expect(here.state, there.state);
      expect(here.audioRetained, there.audioRetained);
      expect(
        transcriptStatusFor(
          recording: here,
          segmentCount: 0,
          transcriptionRunning: false,
          recleaning: false,
          cleanup: null,
        ),
        isA<TranscriptStalled>(),
      );
    });

    test(
      'preparing it on the same phone leaves the live audio alone',
      () async {
        await old.record('r-1', 'Lease renewal');
        final backup = await makeOn(old, audio: false);
        expect((await stageOn(old, backup)).isOk, isTrue);
        expect(old.hasAudio('r-1'), isTrue);
        expect((await old.library.byUuid('r-1'))!.audioRetained, isTrue);

        expect(await old.swap(), isA<ArchiveRestored>());
        expect(old.hasAudio('r-1'), isFalse);
      },
    );

    test('is told apart by the manifest', () async {
      await old.record('r-1', 'Lease renewal');
      final file = await makeOn(old, audio: false);
      final manifest = await fresh.restore.open(file, _passphrase);
      expect(manifest.valueOrNull!.includesAudio, isFalse);
      expect(manifest.valueOrNull!.recordings, 1);
      expect(manifest.valueOrNull!.createdAt, _made);
    });
  });

  group('a restore that cannot be done leaves the phone as it was', () {
    Future<void> expectUntouched() async {
      expect(await fresh.titles(), ['Only on the new phone']);
      expect(fresh.hasAudio('r-9'), isTrue);
      expect(
        Directory(p.join(fresh.support.path, 'restore')).existsSync(),
        isFalse,
      );
    }

    setUp(() async {
      await old.record('r-1', 'Lease renewal');
      await fresh.record('r-9', 'Only on the new phone');
    });

    test('a wrong passphrase, and then the right one', () async {
      fresh.picker.file = await makeOn(old);
      final file = (await fresh.restore.pick()).valueOrNull!;
      final wrong = await fresh.restore.open(file, 'heron');
      expect(wrong.failureOrNull!.message, wrongPassphrase);
      expect((await fresh.restore.open(file, _passphrase)).isOk, isTrue);
      await fresh.restore.abandon();
      await expectUntouched();
    });

    test('damaged after the first chunk', () async {
      // Enough audio for the damage to be past what the manifest check reads.
      File(
        p.join(old.audioPath('r-1'), 'chunk_00001.wav'),
      ).writeAsBytesSync(List.filled(3 << 20, 5));
      final backup = await makeOn(old);
      final bytes = backup.readAsBytesSync();
      bytes[bytes.length - 1000] ^= 1;
      backup.writeAsBytesSync(bytes);

      final result = await stageOn(fresh, backup);
      expect(result.failureOrNull!.message, contains('damaged or incomplete'));
      await expectUntouched();
    });

    test('made by a newer Minute', () async {
      await old.db.customStatement('PRAGMA user_version = 99');
      final source = File(p.join(old.support.path, 'minute.sqlite'));
      final path = p.join(root.path, 'newer.minutebackup');
      await packBackup(
        manifest: BackupManifest(
          schemaVersion: fresh.db.schemaVersion + 1,
          createdAt: _made,
          includesAudio: false,
          recordings: 1,
          totalBytes: source.lengthSync(),
        ),
        entries: [
          BackupEntry(
            name: BackupEntry.database,
            path: source.path,
            bytes: source.lengthSync(),
          ),
        ],
        passphrase: _passphrase,
        outPath: path,
        derivation: _quick,
      );
      final result = await stageOn(fresh, File(path));
      expect(
        result.failureOrNull!.message,
        'This backup was made by a newer Minute. Update the app, then restore.',
      );
      await fresh.restore.abandon();
      await expectUntouched();
    });

    test('not a backup at all, before a passphrase is asked for', () async {
      fresh.picker.file = File(p.join(root.path, 'song.wav'))
        ..writeAsStringSync('RIFF and some more');
      final result = await fresh.restore.pick();
      expect(result.failureOrNull!.message, contains('not a Minute backup'));
      await expectUntouched();
    });

    test('nothing chosen', () async {
      final result = await fresh.restore.pick();
      expect(result.isOk, isTrue);
      expect(result.valueOrNull, isNull);
      await expectUntouched();
    });

    test('no room for it', () async {
      final backup = await makeOn(old);
      fresh.storage.free = 1000;
      final result = await stageOn(fresh, backup);
      expect(result.failureOrNull!.kind, FailureKind.storageFull);
      expect(result.failureOrNull!.message, contains('this phone has 1 KB'));
      await expectUntouched();
    });

    test('stopped', () async {
      fresh.picker.file = await makeOn(old);
      final file = (await fresh.restore.pick()).valueOrNull!;
      final manifest = (await fresh.restore.open(
        file,
        _passphrase,
      )).valueOrNull!;
      final result = await fresh.restore.stage(
        file,
        _passphrase,
        manifest,
        cancel: CancelSignal()..cancel(),
      );
      expect(result.failureOrNull!.kind, FailureKind.cancelled);
      await expectUntouched();
    });
  });

  test('a backup from an older version is migrated', () async {
    final path = p.join(root.path, 'v11.sqlite');
    final before = v11.DatabaseAtV11(NativeDatabase(File(path)));
    await before
        .into(before.recordings)
        .insert(
          v11.RecordingsCompanion.insert(
            uuid: 'r-1',
            title: 'From last year',
            startedAt: 1753000000000,
            kind: 'meeting',
            asrModelId: 'parakeet',
            effectiveSampleRate: 16000,
            state: 'ready',
            endedAt: const Value(1753000001000),
          ),
        );
    await before.close();
    final file = p.join(root.path, 'older.minutebackup');
    await packBackup(
      manifest: BackupManifest(
        schemaVersion: 11,
        createdAt: _made,
        includesAudio: false,
        recordings: 1,
        totalBytes: File(path).lengthSync(),
      ),
      entries: [
        BackupEntry(
          name: BackupEntry.database,
          path: path,
          bytes: File(path).lengthSync(),
        ),
      ],
      passphrase: _passphrase,
      outPath: file,
      derivation: _quick,
    );

    await restoreOn(fresh, File(file));

    expect(await fresh.titles(), ['From last year']);
    final version = await fresh.db
        .customSelect('PRAGMA user_version')
        .getSingle();
    expect(version.data.values.single, fresh.db.schemaVersion);
  });

  group('restored on a phone nobody has used', () {
    Future<LaunchDestination> launch() {
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(fresh.db)],
      );
      addTearDown(container.dispose);
      return container.read(launchControllerProvider.future);
    }

    test('it opens on the archive and is not set up again', () async {
      await old.record('r-1', 'Lease renewal');
      final backup = await makeOn(old);
      expect(await launch(), LaunchDestination.setUp);
      await restoreOn(fresh, backup);
      expect(await launch(), LaunchDestination.archive);
      expect((await fresh.preferences.read()).onboardingSeen, isTrue);
    });

    test('so it does from an empty archive that had been set up', () async {
      await old.preferences.put(PreferenceKey.onboardingSeen, 'true');
      await restoreOn(fresh, await makeOn(old));
      expect(await launch(), LaunchDestination.archive);
    });
  });

  group('models', () {
    ModelsCompanion row(ModelSpec spec) => ModelsCompanion.insert(
      id: spec.id,
      kind: spec.kind,
      displayName: spec.displayName,
      relPath: spec.id,
      expectedBytes: spec.totalBytes,
      expectedSha256: '',
      state: ModelState.verified,
    );

    test('the rows are about the files on this phone', () async {
      await old.db.into(old.db.models).insert(row(gemma4E2b));
      await fresh.db.into(fresh.db.models).insert(row(sileroVad));
      await restoreOn(fresh, await makeOn(old));
      final rows = await fresh.db.select(fresh.db.models).get();
      expect([for (final row in rows) row.id], [sileroVad.id]);
    });

    test('a chosen model that is not here is said to be missing', () async {
      await old.preferences.put(PreferenceKey.summaryModel, gemma4E2b.id);
      await restoreOn(fresh, await makeOn(old));
      final selection = selectModel(
        role: ModelRole.summary,
        choice: (await fresh.preferences.read()).choiceFor(
          PreferenceKey.summaryModel,
        ),
        statuses: [
          const ModelStatus(
            spec: gemma4E2b,
            state: ModelState.absent,
            bytesOnDisk: 0,
          ),
          ModelStatus(
            spec: lfm25_1_2b,
            state: ModelState.verified,
            bytesOnDisk: lfm25_1_2b.totalBytes,
          ),
        ],
        totalRamBytes: 8 << 30,
        languageCode: 'en',
      );
      expect(selection.spec?.id, lfm25_1_2b.id);
      expect(selection.origin, SelectionOrigin.fellBackFromMissingPin);
      expect(selection.warning, SelectionWarning.pinnedModelMissing);
    });

    test('a chosen model too large for this phone is used, and said', () async {
      await old.preferences.put(PreferenceKey.summaryModel, gemma4E2b.id);
      await restoreOn(fresh, await makeOn(old));
      final selection = selectModel(
        role: ModelRole.summary,
        choice: (await fresh.preferences.read()).choiceFor(
          PreferenceKey.summaryModel,
        ),
        statuses: [
          ModelStatus(
            spec: gemma4E2b,
            state: ModelState.verified,
            bytesOnDisk: gemma4E2b.totalBytes,
          ),
        ],
        totalRamBytes: 3 << 30,
        languageCode: 'en',
      );
      expect(selection.warning, SelectionWarning.aboveTier);
    });
  });
}
