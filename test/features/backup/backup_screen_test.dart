import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/backup/backup_service.dart';
import 'package:minute/features/backup/ui/backup_screen.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/import/import_providers.dart';
import 'package:minute/features/speakers/voice_tidy_controller.dart';
import 'package:minute/shared/widgets/surfaces.dart';

import 'backup_fakes.dart';

void main() {
  late FakeBackupService backup;
  late FakeRestoreService restore;

  setUp(() {
    backup = FakeBackupService();
    restore = FakeRestoreService();
  });

  Future<void> open(
    WidgetTester tester, {
    DateTime? lastBackup,
    RecordUiState capture = const RecordIdle(),
    IndexWait? wait,
    Size size = const Size(400, 1400),
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...backupOverrides(backup: backup, restore: restore),
          preferencesProvider.overrideWith(
            (ref) => Stream.value(backedUp(lastBackup)),
          ),
          recordingsProvider.overrideWith((ref) => Stream.value(const [])),
          captureControllerProvider.overrideWith(() => FakeCapture(capture)),
          importControllerProvider.overrideWith(() => FakeImports(const [])),
          indexWaitProvider.overrideWith((ref) => wait),
          voicesInUseProvider.overrideWith((ref) => false),
          modelDownloadsProvider.overrideWith((ref) => Stream.value(const {})),
        ],
        child: MaterialApp(
          theme: MinuteTheme.light(),
          home: const BackupScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// [WorkMeter] can move for as long as it is there.
  Future<void> beat(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> typeNew(
    WidgetTester tester, {
    String first = 'correct horse',
    String second = 'correct horse',
  }) async {
    await tester.enterText(find.byType(TextField).first, first);
    await tester.enterText(find.byType(TextField).last, second);
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Make a backup'),
      ),
    );
    await beat(tester);
  }

  Future<void> make(WidgetTester tester) async {
    await tester.tap(find.text('Make a backup'));
    await tester.pumpAndSettle();
    await typeNew(tester);
  }

  /// To the confirm, through the right passphrase.
  Future<void> unlock(WidgetTester tester) async {
    await tester.tap(find.text('Restore from a backup'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'correct horse');
    await tester.tap(find.text('Open the backup'));
    await tester.pumpAndSettle();
  }

  testWidgets('says what is in it, what is not, and what the passphrase is', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Never made'), findsOneWidget);
    expect(find.text('42 recordings'), findsOneWidget);
    expect(find.text('430 MB'), findsOneWidget);
    expect(find.textContaining('Not models'), findsOneWidget);
    expect(find.textContaining('not API keys'), findsOneWidget);
    expect(find.textContaining('nobody can open the file'), findsOneWidget);
    expect(
      find.textContaining('replaces everything Minute holds on this phone'),
      findsOneWidget,
    );
    expect(find.byType(ActionButton), findsOneWidget);
  });

  testWidgets('says when the last one was made', (tester) async {
    await open(tester, lastBackup: DateTime(2025, 12, 12, 21, 40));
    expect(find.text('12 Dec 2025, 21:40'), findsOneWidget);
  });

  testWidgets('leaving audio out changes the size and what is made', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Audio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Left out'));
    await tester.pumpAndSettle();
    expect(find.text('18 MB'), findsOneWidget);
    await make(tester);
    expect(backup.made.single.includeAudio, isFalse);
  });

  testWidgets('with no audio kept there is nothing to choose', (tester) async {
    backup = FakeBackupService(
      size: const ArchiveSize(recordings: 1, databaseBytes: mb, audioBytes: 0),
    );
    await open(tester);
    expect(find.text('Audio'), findsNothing);
  });

  testWidgets('a passphrase is long enough and typed the same twice', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Make a backup'));
    await tester.pumpAndSettle();
    await typeNew(tester, first: 'short', second: 'short');
    expect(find.text('Use at least 8 characters.'), findsOneWidget);
    await typeNew(tester, second: 'correct house');
    expect(find.text('The two are not the same.'), findsOneWidget);
    expect(backup.made, isEmpty);
    await typeNew(tester);
    expect(backup.made.single.passphrase, 'correct horse');
  });

  testWidgets('a passphrase is hidden until asked for', (tester) async {
    await open(tester);
    await tester.tap(find.text('Make a backup'));
    await tester.pumpAndSettle();
    TextField first() => tester.widget(find.byType(TextField).first);
    expect(first().obscureText, isTrue);
    expect(first().enableSuggestions, isFalse);
    await tester.tap(find.byTooltip('Show').first);
    await tester.pump();
    expect(first().obscureText, isFalse);
  });

  testWidgets('making shows bytes, can be stopped, and ends in a sentence', (
    tester,
  ) async {
    await open(tester);
    await make(tester);
    expect(find.text('Waiting for a place to keep it'), findsOneWidget);
    backup.report?.call(BackupStep.copying, 0, 0);
    await beat(tester);
    expect(find.text('Copying the archive'), findsOneWidget);

    backup.report?.call(BackupStep.encrypting, 200 * mb, 430 * mb);
    await beat(tester);
    expect(find.text('200 MB of 430 MB'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    expect(backup.cancel?.isRequested, isTrue);

    backup.report?.call(BackupStep.handingOver, 100 * mb, 430 * mb);
    await beat(tester);
    expect(find.text('Saving it where you chose'), findsOneWidget);
    expect(find.text('100 MB of 430 MB'), findsOneWidget);

    backup.result.complete(Ok(madeBackup()));
    await beat(tester);
    expect(
      find.text(
        'Backup saved as “Minute backup 2026-12-12.minutebackup”, where you '
        'chose to keep it.',
      ),
      findsOneWidget,
    );
    expect(find.text('Make a backup'), findsOneWidget);
  });

  testWidgets('one kept on this phone says to copy it, and one only shared '
      'says to look', (tester) async {
    for (final (made, says) in [
      (madeBackup(onThisPhone: true), 'copy it somewhere else too'),
      (madeBackup(name: null), 'Check that the file has arrived'),
    ]) {
      backup = FakeBackupService(outcome: Ok(made));
      await tester.pumpWidget(const SizedBox());
      await open(tester);
      await make(tester);
      expect(find.textContaining(says), findsOneWidget);
    }
  });

  testWidgets('one that was saved nowhere says it is gone', (tester) async {
    await open(tester);
    backup.result.complete(const Ok(null));
    await make(tester);
    expect(find.text('NOT SAVED'), findsOneWidget);
    expect(find.textContaining('so it was deleted'), findsOneWidget);
  });

  testWidgets('a failure says what happened', (tester) async {
    await open(tester);
    backup.result.complete(
      const Err(
        AppFailure(FailureKind.io, 'The backup needs 860 MB. 120 MB is free.'),
      ),
    );
    await make(tester);
    expect(find.text('FAILED'), findsOneWidget);
    expect(
      find.text('The backup needs 860 MB. 120 MB is free.'),
      findsOneWidget,
    );
  });

  testWidgets('while recording neither can be started, and it says why', (
    tester,
  ) async {
    await open(
      tester,
      capture: const RecordPreparing(),
      wait: IndexWait.recording,
    );
    expect(
      find.text('A recording is in progress. Stop it first.'),
      findsNWidgets(2),
    );
    await tester.tap(find.text('Make a backup'));
    await tester.tap(find.text('Restore from a backup'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('a wrong passphrase is said in the sheet, and tried again', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Restore from a backup'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'wrong');
    await tester.tap(find.text('Open the backup'));
    await tester.pumpAndSettle();
    expect(find.text(wrongPassphrase), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'correct horse');
    await tester.tap(find.text('Open the backup'));
    await tester.pumpAndSettle();
    expect(find.text('Replace 42 recordings on this phone?'), findsOneWidget);
  });

  testWidgets('the confirm names both sides, and keeping leaves nothing', (
    tester,
  ) async {
    await open(tester);
    await unlock(tester);
    expect(find.text('Replace 42 recordings on this phone?'), findsOneWidget);
    expect(
      find.textContaining('It holds 38 recordings, with audio.'),
      findsOneWidget,
    );
    expect(find.textContaining('This cannot be undone.'), findsOneWidget);
    await tester.tap(find.text('Keep what is here'));
    await tester.pumpAndSettle();
    expect(restore.stagings, 0);
    expect(restore.abandoned, 1);
    expect(find.text('Make a backup'), findsOneWidget);
  });

  testWidgets('with no recordings here, nothing is said to be lost', (
    tester,
  ) async {
    backup = FakeBackupService(
      size: const ArchiveSize(recordings: 0, databaseBytes: mb, audioBytes: 0),
    );
    await open(tester);
    await unlock(tester);
    expect(find.text('Restore this backup?'), findsOneWidget);
    expect(find.textContaining('38 recordings, with audio.'), findsOneWidget);
    expect(find.textContaining('deleted'), findsNothing);
    await tester.tap(find.text('Restore'));
    await beat(tester);
    expect(restore.stagings, 1);
  });

  testWidgets('giving up on the passphrase forgets the file', (tester) async {
    await open(tester);
    await tester.tap(find.text('Restore from a backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(restore.abandoned, 1);
    expect(find.text('Make a backup'), findsOneWidget);
  });

  testWidgets('restoring takes the screen, and can be stopped until it is in', (
    tester,
  ) async {
    await open(tester);
    await unlock(tester);
    await tester.tap(find.text('Replace with the backup'));
    await beat(tester);
    restore.report?.call(100 * mb, 400 * mb);
    await beat(tester);
    expect(find.text('Restoring'), findsOneWidget);
    expect(find.text('100 MB of 400 MB'), findsOneWidget);
    expect(find.byTooltip('Back'), findsNothing);

    await tester.tap(find.text('Cancel'));
    expect(restore.cancel?.isRequested, isTrue);
    restore.staged.complete(
      const Err(AppFailure(FailureKind.io, 'This backup is damaged.')),
    );
    await beat(tester);
    expect(find.text('FAILED'), findsOneWidget);
    expect(find.text('This backup is damaged.'), findsOneWidget);
  });

  for (final keyboard in [0.0, 300.0]) {
    testWidgets('fits 360 px at twice the text size, keyboard $keyboard', (
      tester,
    ) async {
      await open(tester, size: const Size(360, 740), textScale: 2);
      await tester.scrollUntilVisible(
        find.text('Make a backup'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Make a backup'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Cancel'));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the row in Settings answers when', (tester) async {
    Future<void> row(DateTime? last) => tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          preferencesProvider.overrideWith(
            (ref) => Stream.value(backedUp(last)),
          ),
        ],
        child: MaterialApp(
          theme: MinuteTheme.light(),
          home: const Scaffold(body: BackupRow()),
        ),
      ),
    );
    await row(null);
    await tester.pump();
    expect(find.text('Never made'), findsOneWidget);
    final now = DateTime.now();
    await row(DateTime(now.year, 1, 3));
    await tester.pump();
    expect(find.text('Made 3 Jan'), findsOneWidget);
  });
}
