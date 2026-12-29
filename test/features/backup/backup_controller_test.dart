import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/minute_root.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_transfers.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/backup/backup_controller.dart';
import 'package:minute/features/backup/backup_service.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/import/import_providers.dart';
import 'package:minute/features/import/import_queue.dart';
import 'package:minute/features/speakers/voice_tidy_controller.dart';

import 'backup_fakes.dart';

class _Memory implements MemoryProbe {
  @override
  Object? noSuchMethod(Invocation invocation) => throw StateError('not asked');
}

/// What else the phone is doing. A test changes it halfway.
class _Busy extends Notifier<IndexWait?> {
  @override
  IndexWait? build() => null;

  void set(IndexWait? wait) => state = wait;
}

final _busy = NotifierProvider<_Busy, IndexWait?>(_Busy.new);

void main() {
  late FakeBackupService backup;
  late FakeRestoreService restore;
  late AppDatabase db;
  late InferenceScheduler scheduler;
  late List<String> events;

  setUp(() async {
    backup = FakeBackupService();
    restore = FakeRestoreService();
    db = AppDatabase.memory();
    events = [];
    scheduler = InferenceScheduler(
      memoryProbe: _Memory(),
      tierOverride: ResidencyTier.coResident,
    );
    for (final slot in ModelSlot.values) {
      scheduler
        ..registerUnloader(slot, () async => events.add('unload ${slot.name}'))
        ..markResident(slot, const ModelMemoryEstimate.resident(1 << 20));
    }
  });
  tearDown(() async {
    await scheduler.dispose();
    await db.close();
  });

  ProviderContainer phone({
    RecordUiState capture = const RecordIdle(),
    List<ImportJob> imports = const [],
    Map<String, ModelDownload> downloads = const {},
    bool learning = false,
  }) {
    final container = ProviderContainer(
      overrides: [
        ...backupOverrides(backup: backup, restore: restore),
        captureControllerProvider.overrideWith(() => FakeCapture(capture)),
        importControllerProvider.overrideWith(() => FakeImports(imports)),
        indexWaitProvider.overrideWith(
          (ref) =>
              capture is RecordIdle ? ref.watch(_busy) : IndexWait.recording,
        ),
        voicesInUseProvider.overrideWith((ref) => learning),
        modelDownloadsProvider.overrideWith((ref) => Stream.value(downloads)),
        appDatabaseProvider.overrideWithValue(db),
        inferenceSchedulerProvider.overrideWithValue(scheduler),
        deferredTranscriberProvider.overrideWith((ref) async => null),
        archiveReplacerProvider.overrideWithValue(({
          required database,
          required restored,
        }) async {
          expect(database, same(db));
          expect(scheduler.recognising, isTrue, reason: 'nothing may start');
          events.add('replace with ${restored.recordings}');
        }),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  BackupController of(ProviderContainer container) =>
      container.read(backupControllerProvider.notifier);
  BackupState stateOf(ProviderContainer container) =>
      container.read(backupControllerProvider);
  BackupNotice? noticeOf(ProviderContainer container) =>
      (stateOf(container) as BackupIdle).notice;

  /// As far as the last question.
  Future<ProviderContainer> opened([ProviderContainer? container]) async {
    final phoneNow = container ?? phone();
    await of(phoneNow).pick();
    await of(phoneNow).unlock('correct horse');
    expect(stateOf(phoneNow), isA<RestoreOpened>());
    return phoneNow;
  }

  group('making', () {
    test('goes from bytes to made', () async {
      final container = phone();
      final making = of(
        container,
      ).make(passphrase: 'correct horse', includeAudio: false);
      await pumpEventQueue();
      expect(backup.made.single, (
        passphrase: 'correct horse',
        includeAudio: false,
      ));
      expect(stateOf(container), isA<BackupMaking>());

      expect((stateOf(container) as BackupMaking).step, BackupStep.choosing);

      backup.report?.call(BackupStep.encrypting, 3, 10);
      final state = stateOf(container) as BackupMaking;
      expect(
        (state.step, state.done, state.total),
        (BackupStep.encrypting, 3, 10),
      );

      backup.result.complete(Ok(madeBackup(name: 'a.minutebackup')));
      await making;
      expect((noticeOf(container) as BackupMade).saved.name, 'a.minutebackup');
    });

    test('says when it was saved nowhere', () async {
      final container = phone();
      backup.result.complete(const Ok(null));
      await of(container).make(passphrase: 'correct horse', includeAudio: true);
      expect(noticeOf(container), isA<BackupNotSaved>());
    });

    test('can be stopped, and says nothing about it', () async {
      final container = phone();
      final making = of(
        container,
      ).make(passphrase: 'correct horse', includeAudio: true);
      await pumpEventQueue();
      of(container).cancel();
      expect(backup.cancel?.isRequested, isTrue);
      backup.result.complete(
        const Err(AppFailure(FailureKind.cancelled, 'Stopped.')),
      );
      await making;
      expect(noticeOf(container), isNull);
    });

    test('is refused while recording', () async {
      final container = phone(capture: const RecordPreparing());
      await of(container).make(passphrase: 'correct horse', includeAudio: true);
      expect(backup.made, isEmpty);
      expect(
        (noticeOf(container) as BackupFailed).message,
        'A recording is in progress. Stop it first.',
      );
    });
  });

  group('restoring', () {
    test('a wrong passphrase can be tried again', () async {
      final container = phone();
      await of(container).pick();
      await of(container).unlock('wrong');
      expect((stateOf(container) as RestoreLocked).error, wrongPassphrase);
      await of(container).unlock('correct horse');
      final opened = stateOf(container) as RestoreOpened;
      expect(opened.manifest.recordings, 38);
      expect(opened.recordingsHere, 42);
    });

    test('choosing nothing changes nothing', () async {
      restore.picked = const Ok(null);
      final container = phone();
      await of(container).pick();
      expect(noticeOf(container), isNull);
    });

    test('a file that is no backup is said at once', () async {
      restore.picked = const Err(
        AppFailure(FailureKind.io, 'That file is not a Minute backup.'),
      );
      final container = phone();
      await of(container).pick();
      expect(
        (noticeOf(container) as RestoreFailed).message,
        'That file is not a Minute backup.',
      );
    });

    test('keeping what is here deletes the copy', () async {
      final container = await opened();
      await of(container).abandon();
      expect(stateOf(container), isA<BackupIdle>());
      expect(restore.abandoned, 1);
      expect(restore.stagings, 0);
    });

    test('unloads every engine before the archive is replaced', () async {
      restore.staged.complete(const Ok(null));
      final container = await opened();
      await of(container).restore();
      expect(events, [
        'unload embedding',
        'unload llm',
        'unload asr',
        'replace with 38',
      ]);
      expect((stateOf(container) as RestoreRunning).progress, isNull);
    });

    test('a backup that cannot be read changes nothing', () async {
      restore.staged.complete(
        const Err(AppFailure(FailureKind.io, 'This backup is damaged.')),
      );
      final container = await opened();
      await of(container).restore();
      expect(events, isEmpty);
      expect(
        (noticeOf(container) as RestoreFailed).message,
        'This backup is damaged.',
      );
    });

    test('can be stopped while it is reading', () async {
      final container = await opened();
      final restoring = of(container).restore();
      await pumpEventQueue();
      of(container).cancel();
      expect(restore.cancel?.isRequested, isTrue);
      restore.staged.complete(
        const Err(AppFailure(FailureKind.cancelled, 'Stopped.')),
      );
      await restoring;
      expect(noticeOf(container), isNull);
      expect(events, isEmpty);
    });

    test('an engine that will not stop leaves the archive alone', () async {
      restore.staged.complete(const Ok(null));
      scheduler.registerUnloader(
        ModelSlot.llm,
        () async => throw StateError('stuck'),
      );
      final container = await opened();
      await of(container).restore();
      expect(events, ['unload embedding']);
      expect(noticeOf(container), isA<RestoreFailed>());
      expect(restore.abandoned, 1);
      expect(scheduler.recognising, isFalse, reason: 'work may start again');
    });

    test('is refused if something started before they agreed', () async {
      final container = await opened();
      container.read(_busy.notifier).set(IndexWait.summary);
      await of(container).restore();
      expect(noticeOf(container), isA<RestoreFailed>());
      expect(restore.stagings, 0);
      expect(restore.abandoned, 1);
    });

    test('is refused if something started while it was reading', () async {
      final container = await opened();
      final restoring = of(container).restore();
      await pumpEventQueue();
      container.read(_busy.notifier).set(IndexWait.transcription);
      restore.staged.complete(const Ok(null));
      await restoring;
      expect(events, isEmpty);
      expect(restore.abandoned, 1);
      expect(
        (noticeOf(container) as RestoreFailed).message,
        'A recording is being transcribed. Restore when it is done. Nothing '
        'was changed.',
      );
    });

    group('is refused before a file is asked for', () {
      Future<void> refused(ProviderContainer container, String why) async {
        await of(container).pick();
        expect((noticeOf(container) as RestoreFailed).message, contains(why));
        expect(restore.picks, 0);
      }

      test('while recording', () async {
        await refused(
          phone(capture: const RecordPreparing()),
          'A recording is in progress.',
        );
      });
      test('while transcribing', () async {
        final container = phone();
        container.read(_busy.notifier).set(IndexWait.transcription);
        await refused(container, 'being transcribed');
      });
      test('while a summary is written', () async {
        final container = phone();
        container.read(_busy.notifier).set(IndexWait.summary);
        await refused(container, 'A summary is being written');
      });
      test('while importing', () async {
        await refused(
          phone(
            imports: const [
              ImportJob(id: 'a', name: 'a.m4a', phase: ImportPreparing()),
            ],
          ),
          'being imported',
        );
      });
      test('while learning voices', () async {
        await refused(phone(learning: true), 'learning voices');
      });
      test('while a model is downloaded', () async {
        await refused(
          phone(
            downloads: {
              gemma4E2b.id: const ModelDownload(
                spec: gemma4E2b,
                phase: DownloadPhase.downloading,
              ),
            },
          ),
          'A model is being downloaded',
        );
      });
    });

    test('a download that failed is in nobody\'s way', () async {
      final container = phone(
        downloads: {
          gemma4E2b.id: const ModelDownload(
            spec: gemma4E2b,
            phase: DownloadPhase.failed,
          ),
        },
      );
      container.listen(modelDownloadsProvider, (_, _) {});
      await pumpEventQueue();
      expect(container.read(restoreBlockerProvider), isNull);
    });
  });
}
