import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/minute_root.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/app_lock/app_lock.dart';
import 'package:minute/features/app_lock/app_lock_controller.dart';
import 'package:minute/features/app_lock/device_authenticator.dart';
import 'package:minute/features/backup/archive_swap.dart';
import 'package:minute/features/backup/backup_format.dart';

import '../support/app_lock.dart';

/// Stands for everything the app keeps in a scope. Each scope makes its own.
final _scope = Provider<int>((ref) {
  final number = ++_scopes;
  ref.onDispose(() => _events.add('scope $number disposed'));
  return number;
});
int _scopes = 0;
List<String> _events = [];

class _Database extends AppDatabase {
  _Database() : super.memory();

  @override
  Future<void> close() {
    _events.add('close');
    return super.close();
  }
}

class _App extends ConsumerWidget {
  const _App();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    _replace = ref.watch(archiveReplacerProvider);
    _lock = ref.watch(appLockProvider);
    return Text('app ${ref.watch(_scope)}', textDirection: TextDirection.ltr);
  }
}

late ArchiveReplacer _replace;

/// The lock the app in the present scope has.
late AppLock _lock;

void main() {
  late LockFixture phone;
  setUp(() {
    phone = LockFixture();
    _scopes = 0;
    _events = [];
  });

  final manifest = BackupManifest(
    schemaVersion: 12,
    createdAt: DateTime(2026, 12, 12, 21, 40),
    includesAudio: false,
    recordings: 38,
    totalBytes: 1,
  );

  Future<void> restore(
    WidgetTester tester, {
    required Future<SwapOutcome> Function() replace,
    Future<SwapOutcome> Function()? settle,
  }) async {
    await tester.pumpWidget(
      MinuteRoot(
        replace: (_) {
          _events.add('swap');
          return replace();
        },
        settle: settle ?? () async => const NothingToSwap(),
        lock: phone.lock,
        app: const _App(),
      ),
    );
    expect(find.text('app 1'), findsOneWidget);
    final db = _Database();
    await tester.runAsync(() async {
      unawaited(_replace(database: db, restored: manifest));
      // The scope goes with the next frame, which a test has to ask for.
      await tester.pump();
      await db.close();
      await pumpEventQueue();
    });
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('the old scope is gone and the database closed before a file '
      'moves, and the app comes back in a new one', (tester) async {
    await restore(tester, replace: () async => ArchiveRestored(manifest));
    expect(_events.first, 'scope 1 disposed');
    expect(_events.indexOf('close'), lessThan(_events.indexOf('swap')));

    expect(find.text('Restored'), findsOneWidget);
    expect(find.textContaining('38 recordings and no audio'), findsOneWidget);
    await tester.tap(find.text('Open Minute'));
    await tester.pump();
    expect(find.text('app 2'), findsOneWidget);
  });

  testWidgets('a swap that was put back says nothing was lost', (tester) async {
    await restore(tester, replace: () async => const ArchivePutBack());
    expect(find.text('Not restored'), findsOneWidget);
    expect(find.textContaining('is still here'), findsOneWidget);
    await tester.tap(find.text('Open Minute'));
    await tester.pump();
    expect(find.text('app 2'), findsOneWidget);
  });

  testWidgets('one that finishes at the second try was a restore', (
    tester,
  ) async {
    await restore(
      tester,
      replace: () async => throw StateError('busy'),
      settle: () async => ArchiveRestored(manifest),
    );
    expect(find.text('Restored'), findsOneWidget);
  });

  testWidgets('one that can be neither finished nor undone keeps the app shut '
      'until it can', (tester) async {
    var stuck = true;
    await restore(
      tester,
      replace: () async => throw StateError('disk'),
      settle: () async =>
          stuck ? throw StateError('disk') : ArchiveRestored(manifest),
    );
    expect(find.text('Not finished'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Not finished'), findsOneWidget);
    expect(_scopes, 1, reason: 'nothing may open the database');

    stuck = false;
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Restored'), findsOneWidget);
    await tester.tap(find.text('Open Minute'));
    await tester.pump();
    expect(find.text('app 2'), findsOneWidget);
  });

  for (final (outcome, title, says) in [
    (
      ArchiveRestored(manifest),
      'Restored',
      '12 December 2026, 21:40, with 38 recordings',
    ),
    (const ArchiveRestored(null), 'Restored', 'what was in the backup'),
    (const ArchivePutBack(), 'Not restored', 'is still here'),
  ]) {
    testWidgets('a launch that finished an earlier restore says: $says', (
      tester,
    ) async {
      final launch = await settleRestore(() async => outcome);
      await tester.pumpWidget(
        MinuteRoot(
          initial: launch,
          replace: (_) async => outcome,
          settle: () async => const NothingToSwap(),
          lock: phone.lock,
        app: const _App(),
        ),
      );
      await tester.pump();
      expect(find.text(title), findsOneWidget);
      expect(find.textContaining(says), findsOneWidget);
      expect(_scopes, 0, reason: 'nobody has been let in yet');

      await tester.tap(find.text('Open Minute'));
      await tester.pump();
      expect(find.text('app 1'), findsOneWidget);
    });
  }

  test('an ordinary launch opens the app', () async {
    expect(await settleRestore(() async => const NothingToSwap()), isNull);
  });

  group('the app lock', () {
    /// Everything the system says, said the way the system does.
    void goAway(WidgetTester tester, Duration away) {
      phone.goAway(away, say: tester.binding.handleAppLifecycleStateChanged);
    }

    Future<void> unlockedAtLaunch(WidgetTester tester) async {
      phone.lock.follow(on: true);
      unawaited(phone.lock.unlock());
      await tester.pump();
      phone.phone.answer(const AuthPassed());
      await tester.pump();
      expect(phone.lock.state, AppLockState.unlocked);
    }

    testWidgets('does not fall because of a restore', (tester) async {
      await unlockedAtLaunch(tester);
      await restore(tester, replace: () async => ArchiveRestored(manifest));
      await tester.tap(find.text('Open Minute'));
      await tester.pump();
      expect(find.text('app 2'), findsOneWidget);
      // What the new scope does: it reads the setting, as a launch would.
      _lock.follow(on: true);
      expect(_lock.state, AppLockState.unlocked);
    });

    testWidgets('falls when they were away during one', (tester) async {
      await unlockedAtLaunch(tester);
      await restore(tester, replace: () async => ArchiveRestored(manifest));
      goAway(tester, const Duration(minutes: 5));
      await tester.pump();
      await tester.tap(find.text('Open Minute'));
      await tester.pump();
      _lock.follow(on: true);
      expect(_lock.state, AppLockState.locked);
    });

    testWidgets('hears that the app was away', (tester) async {
      await unlockedAtLaunch(tester);
      await tester.pumpWidget(
        MinuteRoot(
          replace: (_) async => const NothingToSwap(),
          settle: () async => const NothingToSwap(),
          lock: phone.lock,
          app: const _App(),
        ),
      );
      goAway(tester, const Duration(seconds: 60));
      expect(phone.lock.state, AppLockState.unlocked);
      goAway(tester, const Duration(seconds: 61));
      expect(phone.lock.state, AppLockState.locked);
    });
  });
}
