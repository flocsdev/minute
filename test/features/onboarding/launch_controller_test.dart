import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/settings/preferences_store.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/onboarding/launch_controller.dart';

/// Cannot be read, or cannot be written.
class _Broken extends InMemoryPreferencesStore {
  _Broken({this.readable = true});

  final bool readable;

  @override
  Future<Preferences> read() =>
      readable ? super.read() : throw StateError('unreadable');

  @override
  Future<void> put(String key, String value) => throw StateError('read-only');
}

void main() {
  group('who is set up', () {
    test('a new install', () {
      expect(
        launchDestination(onboardingSeen: false, recordings: 0),
        LaunchDestination.setUp,
      );
    });

    test('not a phone with recordings, whatever it was asked', () {
      expect(
        launchDestination(onboardingSeen: false, recordings: 3),
        LaunchDestination.archive,
      );
    });

    test('not a second time, with an empty archive or a full one', () {
      for (final recordings in [0, 3]) {
        expect(
          launchDestination(onboardingSeen: true, recordings: recordings),
          LaunchDestination.archive,
        );
      }
    });
  });

  group('at launch', () {
    late AppDatabase db;
    late RecordingRepository repository;

    setUp(() {
      db = AppDatabase.memory();
      repository = DriftRecordingRepository(db);
    });
    tearDown(() => db.close());

    Future<Recording> record() => repository.startRecording(
      uuid: 'r1',
      title: 'Kitchen renovation',
      startedAt: DateTime(2026, 7, 21),
      asrModelId: 'm',
      effectiveSampleRate: 16000,
    );

    ProviderContainer launch([PreferencesStore? preferences]) {
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          if (preferences != null)
            preferencesStoreProvider.overrideWithValue(preferences),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    Future<bool> seen() async =>
        (await DriftPreferencesStore(db).read()).onboardingSeen;

    test('a new install is set up, and nothing is written yet', () async {
      expect(
        await launch().read(launchControllerProvider.future),
        LaunchDestination.setUp,
      );
      expect(await seen(), isFalse);
    });

    test('an install with recordings goes to them, and is not asked again', () async {
      await record();
      expect(
        await launch().read(launchControllerProvider.future),
        LaunchDestination.archive,
      );
      expect(await seen(), isTrue);
    });

    test('so does one whose only recording was deleted, which is about to be '
        'purged', () async {
      await repository.softDelete((await record()).id);
      expect(
        await launch().read(launchControllerProvider.future),
        LaunchDestination.archive,
      );
      expect(await seen(), isTrue);
    });

    test('finishing opens the archive, for good', () async {
      final container = launch();
      await container.read(launchControllerProvider.future);
      await container.read(launchControllerProvider.notifier).finishSetUp();
      expect(
        container.read(launchControllerProvider).value,
        LaunchDestination.archive,
      );
      expect(
        await launch().read(launchControllerProvider.future),
        LaunchDestination.archive,
      );
    });

    test('what cannot be read keeps nobody out', () async {
      expect(
        await launch(
          _Broken(readable: false),
        ).read(launchControllerProvider.future),
        LaunchDestination.archive,
      );
    });

    test('nor does an existing install that cannot be marked', () async {
      await record();
      expect(
        await launch(_Broken()).read(launchControllerProvider.future),
        LaunchDestination.archive,
      );
    });

    test('finishing that cannot be remembered moves nothing', () async {
      final container = launch(_Broken());
      await container.read(launchControllerProvider.future);
      await expectLater(
        container.read(launchControllerProvider.notifier).finishSetUp(),
        throwsStateError,
      );
      expect(
        container.read(launchControllerProvider).value,
        LaunchDestination.setUp,
      );
    });
  });
}
