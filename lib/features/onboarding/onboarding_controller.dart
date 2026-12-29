/// The first run, step by step.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/logging.dart';
import '../app_lock/app_lock_controller.dart';
import '../app_lock/device_authenticator.dart';
import '../settings/model_bundle.dart';
import 'launch_controller.dart';

/// The steps, in order.
enum OnboardingStep {
  about,
  models,
  audio;

  /// From one, as it is said: `2 of 3`.
  int get number => index + 1;
}

class OnboardingState {
  const OnboardingState({
    this.step = OnboardingStep.about,
    this.keepAudio = true,
    this.transcribeAfter = false,
    this.appLock = false,
    this.choseDownloads = false,
    this.finishing = false,
    this.failure,
  });

  final OnboardingStep step;

  /// An answer, like the two below. None is written before Start is tapped on
  /// the last step, so a set-up that is left before that changes nothing.
  final bool keepAudio;

  /// Whether a recording is transcribed when it is over, and not during it.
  final bool transcribeAfter;

  /// Whether the lock is wanted. Turning it on takes the phone's unlock, which
  /// Start asks for before the page changes. It is not on until then.
  final bool appLock;

  /// Somebody took one of the downloads by itself, which answers for the others:
  /// they are not wanted now.
  final bool choseDownloads;

  /// The answers are being written, or the phone's unlock is being asked for.
  final bool finishing;

  /// Why the last thing asked for on this step did not happen. A download that
  /// fails says so on its own row.
  final String? failure;
}

/// The downloads of the set-up, as they stand together.
class SetUpDownloads {
  const SetUpDownloads({
    required this.speech,
    required this.summaries,
    required this.search,
  });

  final AsyncValue<ModelBundle> speech;

  /// Null inside where this phone is not offered it, like [search].
  final AsyncValue<ModelBundle?> summaries;
  final AsyncValue<ModelBundle?> search;

  /// Offered until the phone has said otherwise, so a row that belongs here is
  /// there from the start.
  bool get offersSummaries => !summaries.hasValue || summaries.value != null;
  bool get offersSearch => !search.hasValue || search.value != null;

  /// How many are shown.
  int get count => 1 + (offersSummaries ? 1 : 0) + (offersSearch ? 1 : 0);

  /// Every one that is still to be asked for. Empty until the phone has answered
  /// for all of them: a total that grows under a finger is not an offer.
  List<ModelBundle> get missing => _areKnown
      ? [
          for (final bundle in _bundles)
            if (bundle.needsDownload) bundle,
        ]
      : const [];

  int get missingBytes =>
      missing.fold(0, (sum, bundle) => sum + bundle.missingBytes);

  bool get areAllHere =>
      _bundles.length == count &&
      _bundles.every((bundle) => bundle.phase == BundlePhase.ready);

  /// Whether the step offers to fetch all that is [missing], and not to go on.
  ///
  /// Not while something is on its way, nor once one was taken by itself
  /// ([OnboardingState.choseDownloads]): somebody has decided by then. What
  /// failed is offered again either way.
  bool offersAll({required bool chose}) {
    if (missing.isEmpty) return false;
    if (missing.any((b) => b.phase == BundlePhase.failed)) return true;
    return !chose && !_bundles.any((b) => b.isUnderWay);
  }

  bool get _areKnown => [
    speech,
    summaries,
    search,
  ].every((bundle) => bundle.hasValue || bundle.hasError);

  List<ModelBundle> get _bundles => [
    ?speech.value,
    ?summaries.value,
    ?search.value,
  ];
}

final setUpDownloadsProvider = Provider.autoDispose<SetUpDownloads>(
  (ref) => SetUpDownloads(
    speech: ref.watch(speechSetupBundleProvider),
    summaries: ref.watch(summaryBundleProvider),
    search: ref.watch(searchBundleProvider),
  ),
);

/// Nothing here outlives the process: a set-up that was interrupted starts from
/// the beginning, over whatever downloads it had begun.
class OnboardingController extends Notifier<OnboardingState> {
  @override
  OnboardingState build() => const OnboardingState();

  void next() => _go(1);

  void back() => _go(-1);

  void _go(int by) {
    final to = state.step.index + by;
    if (state.finishing || to < 0 || to >= OnboardingStep.values.length) return;
    _show(step: OnboardingStep.values[to]);
  }

  void chooseAudio({required bool keep}) {
    if (!state.finishing) _show(keepAudio: keep);
  }

  void chooseTranscription({required bool after}) {
    if (!state.finishing) _show(transcribeAfter: after);
  }

  void chooseLock({required bool on}) {
    if (!state.finishing) _show(appLock: on);
  }

  /// Fetches [bundle] and leaves the others for later.
  Future<void> download(ModelBundle bundle) {
    _show(choseDownloads: true);
    return _fetch([bundle]);
  }

  /// Fetches everything that is still missing, and goes on without waiting.
  Future<void> downloadAll() {
    final missing = ref.read(setUpDownloadsProvider).missing;
    next();
    return _fetch(missing);
  }

  /// Through the jobs Settings and Record use. They carry on whatever the person
  /// does next.
  Future<void> _fetch(List<ModelBundle> bundles) async {
    final transfers = ref.read(modelTransfersProvider);
    try {
      await Future.wait([
        for (final bundle in bundles)
          for (final tile in bundle.tiles) transfers.download(tile.spec),
      ]);
    } on Object catch (error, stack) {
      // One that stops is a result, on its row. This is one that never began.
      logError('onboarding', 'could not start a download', error, stack);
      if (!ref.mounted) return;
      _say(
        "The download couldn't be started. "
        '${state.step == OnboardingStep.models ? 'Try again.' : 'Go back to try again.'}',
      );
    }
  }

  /// Takes the answer back as well, so that all of them are offered again.
  Future<void> cancel(ModelBundle bundle) async {
    _show(choseDownloads: false);
    final transfers = ref.read(modelTransfersProvider);
    try {
      await Future.wait([
        for (final tile in bundle.tiles) transfers.cancel(tile.spec),
      ]);
    } on Object catch (error, stack) {
      logError('onboarding', 'could not cancel a download', error, stack);
      _say("The download couldn't be cancelled. Try again.");
    }
  }

  /// Writes the answers and opens the archive.
  ///
  /// The lock comes after the others and right before the end, so that it is not
  /// left on by a set-up that stopped at something else. Without the unlock the
  /// set-up stays where it is, says so, and the next tap goes on without.
  Future<void> finish() async {
    if (state.finishing) return;
    final OnboardingState(:keepAudio, :transcribeAfter, appLock: lockWanted) =
        state;
    _show(finishing: true);
    final preferences = ref.read(preferencesStoreProvider);
    try {
      await preferences.put(
        PreferenceKey.retainAudio,
        storedFlag(value: keepAudio),
      );
      await preferences.put(
        PreferenceKey.deferredTranscription,
        storedFlag(value: transcribeAfter),
      );
      // Already so when a first try got this far and no further. Then the phone
      // is not asked twice.
      if ((await preferences.read()).appLock != lockWanted) {
        final changed = await _turnLock(on: lockWanted);
        if (!changed || !ref.mounted) return;
      }
      await ref.read(launchControllerProvider.notifier).finishSetUp();
    } on Object catch (error, stack) {
      logError('onboarding', 'could not save the set-up', error, stack);
      if (!ref.mounted) return;
      _show(failure: "Your choices couldn't be saved. Tap Start to try again.");
    }
  }

  /// Whether the lock is as asked. When it is not, the switch goes back and the
  /// step says why.
  Future<bool> _turnLock({required bool on}) async {
    final lock = ref.read(appLockControllerProvider.notifier);
    final result = await lock.turn(on: on);
    if (result is AuthPassed) return true;
    if (!ref.mounted) return false;
    lock.failureShown();
    final still = on ? 'off' : 'on';
    final why = switch (result) {
      AuthFailed(:final message) => '$message Or tap',
      AuthUnavailable() => 'This phone has no screen lock. Tap',
      AuthPassed() ||
      AuthCancelled() =>
        "The unlock wasn't finished. Use the switch to try again, or tap",
    };
    _show(
      appLock: !on,
      failure: 'App lock is still $still. $why Start to leave it $still.',
    );
    return false;
  }

  /// About a download, which can answer when the set-up is over or finishing.
  void _say(String failure) {
    if (!ref.mounted) return;
    _show(failure: failure, finishing: state.finishing);
  }

  /// Every change drops what was said about the last one.
  void _show({
    OnboardingStep? step,
    bool? keepAudio,
    bool? transcribeAfter,
    bool? appLock,
    bool? choseDownloads,
    bool finishing = false,
    String? failure,
  }) => state = OnboardingState(
    step: step ?? state.step,
    keepAudio: keepAudio ?? state.keepAudio,
    transcribeAfter: transcribeAfter ?? state.transcribeAfter,
    appLock: appLock ?? state.appLock,
    choseDownloads: choseDownloads ?? state.choseDownloads,
    finishing: finishing,
    failure: failure,
  );
}

final onboardingControllerProvider =
    NotifierProvider.autoDispose<OnboardingController, OnboardingState>(
      OnboardingController.new,
    );
