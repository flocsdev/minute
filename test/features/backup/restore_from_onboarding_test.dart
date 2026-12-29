/// Restoring on a phone that is being set up for the first time.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/minute_root.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/inference/inference_scheduler.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_transfers.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/backup/backup_format.dart';
import 'package:minute/features/backup/backup_service.dart';
import 'package:minute/features/backup/ui/restore_screens.dart';
import 'package:minute/features/import/import_providers.dart';
import 'package:minute/features/onboarding/ui/onboarding_screen.dart';
import 'package:minute/features/speakers/voice_tidy_controller.dart';
import 'package:minute/shared/widgets/surfaces.dart';

import 'backup_fakes.dart';

class _Memory implements MemoryProbe {
  const _Memory();

  @override
  Object? noSuchMethod(Invocation invocation) => throw StateError('not asked');
}

void main() {
  late FakeRestoreService restore;
  BackupManifest? replacedWith;
  late AppDatabase db;

  setUp(() {
    restore = FakeRestoreService();
    replacedWith = null;
    db = AppDatabase.memory();
  });
  tearDown(() => db.close());

  Future<void> open(
    WidgetTester tester, {
    Map<String, ModelDownload> downloads = const {},
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...backupOverrides(
            backup: FakeBackupService(
              size: const ArchiveSize(
                recordings: 0,
                databaseBytes: 1,
                audioBytes: 0,
              ),
            ),
            restore: restore,
          ),
          recordingsProvider.overrideWith((ref) => Stream.value(const [])),
          importControllerProvider.overrideWith(() => FakeImports(const [])),
          indexWaitProvider.overrideWith((ref) => null),
          voicesInUseProvider.overrideWith((ref) => false),
          modelDownloadsProvider.overrideWith((ref) => Stream.value(downloads)),
          appDatabaseProvider.overrideWithValue(db),
          inferenceSchedulerProvider.overrideWithValue(
            InferenceScheduler(
              memoryProbe: const _Memory(),
              tierOverride: ResidencyTier.coResident,
            ),
          ),
          deferredTranscriberProvider.overrideWith((ref) async => null),
          archiveReplacerProvider.overrideWithValue(
            ({required database, required restored}) async =>
                replacedWith = restored,
          ),
        ],
        child: MaterialApp(
          theme: MinuteTheme.light(),
          home: const OnboardingScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> unlock(WidgetTester tester) async {
    await tap(tester, 'I have a backup');
    await tester.enterText(find.byType(TextField), 'correct horse');
    await tester.pump();
    await tap(tester, 'Open the backup');
  }

  testWidgets('goes from the first page to the same restore', (tester) async {
    await open(tester);
    expect(
      find.byType(ActionButton),
      findsOneWidget,
      reason: 'setting up is the one primary action',
    );

    await unlock(tester);
    expect(find.text('Restore this backup?'), findsOneWidget);
    expect(find.textContaining('deleted'), findsNothing);
    await tap(tester, 'Restore');
    expect(find.byType(RestoreProgressScreen), findsOneWidget);
    expect(find.text('Set up'), findsNothing);

    restore.staged.complete(const Ok(null));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(replacedWith, same(manifest));
  });

  testWidgets('backing out at any question is back at the first page', (
    tester,
  ) async {
    await open(tester);
    await unlock(tester);
    await tap(tester, 'Cancel');
    await tester.pumpAndSettle();
    expect(restore.abandoned, 1);
    expect(restore.stagings, 0);
    expect(find.text('Set up'), findsOneWidget);

    restore.picked = const Ok(null);
    await tap(tester, 'I have a backup');
    await tester.pumpAndSettle();
    expect(find.text('I have a backup'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets(
    'a file that is no backup is said there, and can be tried again',
    (tester) async {
      restore.picked = const Err(
        AppFailure(FailureKind.io, 'That file is not a Minute backup.'),
      );
      await open(tester);
      await tap(tester, 'I have a backup');
      expect(find.text('That file is not a Minute backup.'), findsOneWidget);
      await tap(tester, 'I have a backup');
      expect(restore.picks, 2);
    },
  );

  // The next page starts downloads, and one can come back from it.
  testWidgets('not while a model is being downloaded', (tester) async {
    await open(
      tester,
      downloads: {
        gemma4E2b.id: const ModelDownload(
          spec: gemma4E2b,
          phase: DownloadPhase.downloading,
        ),
      },
    );
    await tap(tester, 'I have a backup');
    expect(find.textContaining('or cancel the download.'), findsOneWidget);
    expect(restore.picks, 0);
  });

  testWidgets('it can be read and reached at 2x on a small phone', (
    tester,
  ) async {
    await open(tester);
    tester.view.physicalSize = const Size(360, 700);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(find.text('I have a backup').hitTestable(), findsOneWidget);
    expect(find.text('Set up').hitTestable(), findsOneWidget);
  });
}
