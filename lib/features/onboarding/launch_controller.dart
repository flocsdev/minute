/// Which of the app's two beginnings this launch gets.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/logging.dart';
import '../../core/settings/preferences_store.dart';

/// What stands under everything else.
enum LaunchDestination {
  /// The first-run set-up, in place of the shell.
  setUp,

  /// The shell, on the archive.
  archive,
}

/// Setting up is for someone who has never used the app. A phone that has held
/// a recording has been used, whether or not it was ever asked anything.
LaunchDestination launchDestination({
  required bool onboardingSeen,
  required int recordings,
}) => onboardingSeen || recordings > 0
    ? LaunchDestination.archive
    : LaunchDestination.setUp;

/// Decides once, at launch, and again only when the set-up is done.
///
/// Not derived from the live archive: it would put the set-up in front of
/// someone who had just deleted their last recording.
class LaunchController extends AsyncNotifier<LaunchDestination> {
  @override
  Future<LaunchDestination> build() async {
    final preferences = ref.read(preferencesStoreProvider);
    final repository = ref.read(recordingRepositoryProvider);
    try {
      final seen = (await preferences.read()).onboardingSeen;
      final destination = launchDestination(
        onboardingSeen: seen,
        recordings: seen ? 0 : await repository.countIncludingDeleted(),
      );
      if (!seen && destination == LaunchDestination.archive) {
        // The shell is about to purge what was deleted, and the next launch
        // could count nothing.
        await _markSeen(preferences);
      }
      return destination;
    } on Object catch (error, stack) {
      // Nobody is kept out of their recordings by a question that could not be
      // asked.
      logError('onboarding', 'could not tell a first launch', error, stack);
      return LaunchDestination.archive;
    }
  }

  /// The set-up is over: remembers it, and goes to the archive. Throws when it
  /// could not be remembered, and then nothing moves.
  Future<void> finishSetUp() async {
    await _markSeen(ref.read(preferencesStoreProvider));
    state = const AsyncData(LaunchDestination.archive);
  }

  static Future<void> _markSeen(PreferencesStore preferences) =>
      preferences.put(PreferenceKey.onboardingSeen, storedFlag(value: true));
}

final launchControllerProvider =
    AsyncNotifierProvider<LaunchController, LaunchDestination>(
      LaunchController.new,
    );
