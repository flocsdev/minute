import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_transfers.dart';
import 'package:minute/core/result.dart';
import 'package:minute/core/settings/preferences_store.dart';
import 'package:minute/features/app_lock/app_lock_controller.dart';
import 'package:minute/features/app_lock/device_authenticator.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/onboarding/launch_controller.dart';
import 'package:minute/features/onboarding/onboarding_controller.dart';
import 'package:minute/features/onboarding/ui/onboarding_screen.dart';
import 'package:minute/features/settings/device_fit.dart';
import 'package:minute/features/settings/model_bundle.dart';
import 'package:minute/features/settings/settings_controller.dart';
import 'package:minute/shared/formatters.dart';
import 'package:minute/shared/widgets/surfaces.dart';

import '../../support/app_lock.dart';
import '../../support/log_capture.dart';
import '../../support/readings.dart';
import '../settings/settings_fixtures.dart';

/// Remembers what was asked for. What the rows show is up to the test.
class _Transfers extends Fake implements ModelTransfers {
  final List<String> asked = [];
  final List<String> cancelled = [];

  @override
  Future<Result<void>> download(ModelSpec spec) async {
    asked.add(spec.id);
    return const Ok(null);
  }

  @override
  Future<void> cancel(ModelSpec spec) async => cancelled.add(spec.id);
}

class _Preferences extends InMemoryPreferencesStore {
  bool full = false;

  /// The one key that cannot be written.
  String? refused;

  @override
  Future<void> put(String key, String value) => full || key == refused
      ? Future.error(StateError('disk full'))
      : super.put(key, value);
}

class _NoRecordings extends Fake implements RecordingRepository {
  @override
  Future<int> countIncludingDeleted() async => 0;
}

ModelBundle _bundle(
  List<ModelSpec> specs, {
  DownloadPhase? phase,
  double received = 0,
  String? message,
  bool here = false,
}) => ModelBundle([
  for (final spec in specs)
    ModelTile.overlay(
      ModelTile(status: here ? present(spec) : absent(spec)),
      phase == null
          ? null
          : ModelDownload(
              spec: spec,
              phase: phase,
              receivedBytes: (spec.totalBytes * received).round(),
              message: message,
            ),
    ),
]);

const _record = [sileroVad, parakeetTdt06bUltraInt8];
const _voices = [pyannoteSegmentation, camPlusPlusZhEn];
const _speech = [..._record, ..._voices];

void main() {
  late _Transfers transfers;
  late _Preferences preferences;
  late LockFixture lock;
  late StreamController<ModelBundle> speech;
  late ProviderContainer container;

  setUp(() {
    transfers = _Transfers();
    preferences = _Preferences();
    lock = LockFixture()..lock.lifecycleChanged(AppLifecycleState.resumed);
    speech = StreamController();
  });

  Future<void> open(
    WidgetTester tester, {
    ModelBundle? summaries,
    bool offersSummaries = true,
    ModelBundle? search,
    bool offersSearch = true,
    double textScale = 1,
    Size size = const Size(412, 915),
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      overrides: [
        modelTransfersProvider.overrideWithValue(transfers),
        preferencesStoreProvider.overrideWithValue(preferences),
        appLockProvider.overrideWithValue(lock.lock),
        recordingRepositoryProvider.overrideWithValue(_NoRecordings()),
        speechSetupBundleProvider.overrideWith((ref) => speech.stream),
        speechBundleProvider.overrideWith(
          (ref) => switch (ref.watch(speechSetupBundleProvider).value) {
            null => const Stream.empty(),
            final bundle => Stream.value(
              ModelBundle([
                for (final tile in bundle.tiles)
                  if (_record.contains(tile.spec)) tile,
              ]),
            ),
          },
        ),
        summaryBundleProvider.overrideWith(
          (ref) => Stream.value(
            offersSummaries ? summaries ?? _bundle([gemma4E2b]) : null,
          ),
        ),
        searchBundleProvider.overrideWith(
          (ref) => Stream.value(
            offersSearch ? search ?? _bundle([defaultSearchModel]) : null,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    // Not waited for: a stream nobody came to listen to never finishes closing.
    addTearDown(() => unawaited(speech.close()));
    // The gate over the app does this, and the lock then knows the setting.
    container.read(appLockControllerProvider);
    await container.read(launchControllerProvider.future);
    speech.add(_bundle(_speech));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MediaQuery(
          data: MediaQueryData.fromView(
            tester.view,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: MaterialApp(
            theme: MinuteTheme.light(),
            home: const OnboardingScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> go(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> toModels(WidgetTester tester) => go(tester, 'Set up');

  Future<void> toAudio(WidgetTester tester) async {
    await toModels(tester);
    await go(tester, 'Not now');
  }

  String action(WidgetTester tester) =>
      tester.widget<ActionButton>(find.byType(ActionButton)).label;

  /// All that is missing at first, as the button says it.
  final all =
      'Download all '
      '${formatBytes(_bundle([..._speech, gemma4E2b, defaultSearchModel]).missingBytes)}';

  group('the way through', () {
    testWidgets('three steps, one action each, and nothing written on the way', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Minute writes down what was said.'), findsOneWidget);
      expect(
        find.text(
          'Nothing leaves this phone unless you set up an online model. There '
          'is no account.',
        ),
        findsOneWidget,
      );
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing);

      await go(tester, 'Set up');
      expect(find.text('Three downloads'), findsOneWidget);
      expect(find.text('2 / 3'), findsOneWidget);
      expect(find.text('Minute writes down what was said.'), findsNothing);
      expect(find.byType(ActionButton), findsOneWidget);

      await go(tester, 'Not now');
      expect(find.text('Keep the audio?'), findsOneWidget);
      expect(find.byType(ActionButton), findsOneWidget);
      expect((await preferences.read()).raw, isEmpty);
    });

    testWidgets('the arrow and the system lead back, and an answer survives it', (
      tester,
    ) async {
      await open(tester);
      await toAudio(tester);
      await go(tester, 'Transcript only');

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Three downloads'), findsOneWidget);

      await go(tester, 'Not now');
      await go(tester, 'Start');
      expect((await preferences.read()).retainAudio, isFalse);
    });

    testWidgets('system back leaves the app only from the first step', (
      tester,
    ) async {
      await open(tester);
      await toModels(tester);

      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Minute writes down what was said.'), findsOneWidget);
      expect(
        tester.widget(find.byWidgetPredicate((w) => w is PopScope)),
        isA<PopScope>().having((scope) => scope.canPop, 'canPop', isTrue),
      );
    });

    testWidgets('is said to a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      await toModels(tester);
      expect(
        tester.getSemantics(find.text('2 / 3')),
        isSemantics(label: 'Step 2 of 3', isLiveRegion: true),
      );
      expect(
        tester.getSemantics(find.text('Three downloads')),
        isSemantics(isHeader: true),
      );
      semantics.dispose();
    });
  });

  group('the downloads', () {
    testWidgets('start on a tap and not before', (tester) async {
      await open(tester);
      await toModels(tester);
      expect(transfers.asked, isEmpty);
      expect(find.text('Parakeet is a 675 MB download'), findsOneWidget);

      await tester.tap(find.text('Download').first);
      await tester.pumpAndSettle();
      // All that Record needs, so that its first press has nothing to fetch, and
      // what tells speakers apart.
      expect(transfers.asked, [for (final spec in _speech) spec.id]);

      await tester.tap(find.text('Download').last);
      await tester.pumpAndSettle();
      expect(transfers.asked.last, defaultSearchModel.id);
    });

    testWidgets('going on without them starts nothing, and says what follows', (
      tester,
    ) async {
      await open(tester);
      await toModels(tester);
      expect(find.textContaining('You can also do this later.'), findsOneWidget);
      await go(tester, 'Not now');
      expect(find.text('Keep the audio?'), findsOneWidget);
      await go(tester, 'Start');
      expect(transfers.asked, isEmpty);
    });

    testWidgets('are all asked for with one tap, which goes on at once', (
      tester,
    ) async {
      await open(tester);
      await toModels(tester);
      expect(action(tester), all);
      expect(
        find.text(
          'Minute chose these for this phone. You can change them in Settings.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Large downloads. Use Wi-Fi if your mobile data is limited.'),
        findsOneWidget,
      );

      await go(tester, all);
      expect(find.text('Keep the audio?'), findsOneWidget);
      expect(transfers.asked, [
        for (final spec in _speech) spec.id,
        gemma4E2b.id,
        defaultSearchModel.id,
      ]);
      await go(tester, 'Start');
      expect(transfers.cancelled, isEmpty);
    });

    testWidgets('that are missing are asked for, and what is here is not', (
      tester,
    ) async {
      await open(tester, summaries: _bundle([gemma4E2b], here: true));
      await toModels(tester);
      await go(
        tester,
        'Download all '
        '${formatBytes(_bundle([..._speech, defaultSearchModel]).missingBytes)}',
      );
      expect(transfers.asked, [
        for (final spec in _speech) spec.id,
        defaultSearchModel.id,
      ]);
    });

    testWidgets('taken one by one are an answer, until it is taken back', (
      tester,
    ) async {
      await open(tester);
      await toModels(tester);
      await tester.tap(find.text('Download').first);
      await tester.pumpAndSettle();
      expect(action(tester), 'Continue');
      expect(find.text('Not now'), findsNothing);

      // It arrives, and the button is not another one under the finger.
      speech.add(_bundle(_speech, here: true));
      await tester.pumpAndSettle();
      expect(action(tester), 'Continue');

      speech.add(
        _bundle(_speech, phase: DownloadPhase.downloading, received: 0.1),
      );
      await tester.pumpAndSettle();
      await go(tester, 'Cancel');
      speech.add(_bundle(_speech));
      await tester.pumpAndSettle();
      expect(action(tester), all);

      await tester.tap(find.text('Download').first);
      await tester.pumpAndSettle();
      transfers.asked.clear();
      await go(tester, 'Continue');
      expect(find.text('Keep the audio?'), findsOneWidget);
      expect(transfers.asked, isEmpty);
    });

    testWidgets('under way on arrival are not asked for again', (tester) async {
      await open(tester);
      speech.add(
        _bundle(_speech, phase: DownloadPhase.downloading, received: 0.5),
      );
      await toModels(tester);
      expect(action(tester), 'Continue');
      expect(find.text('Not now'), findsNothing);
    });

    test('are not offered together before all of them are known', () {
      final downloads = SetUpDownloads(
        speech: AsyncData(_bundle(_speech)),
        summaries: const AsyncLoading(),
        search: const AsyncData(null),
      );
      expect(downloads.offersAll(chose: false), isFalse);
      // The row that may belong here is there meanwhile, and the other is not.
      expect(downloads.count, 2);
    });

    testWidgets('show how far they are, aloud too, and can be cancelled', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      await toModels(tester);
      speech.add(
        _bundle(_speech, phase: DownloadPhase.downloading, received: 0.5),
      );
      await tester.pumpAndSettle();

      expect(findReadings(['50%', '337 MB of 675 MB']), findsOneWidget);
      expect(find.textContaining('You can also do this later.'), findsNothing);
      expect(
        tester.getSemantics(findReadings(['50%', '337 MB of 675 MB'])),
        isSemantics(
          label: 'Parakeet download',
          value: '50%, 337 MB of 675 MB',
        ),
      );
      await go(tester, 'Cancel');
      expect(transfers.cancelled, [for (final spec in _speech) spec.id]);
      semantics.dispose();
    });

    testWidgets('end as ready, with nothing left to press', (tester) async {
      await open(
        tester,
        summaries: _bundle([gemma4E2b], here: true),
        search: _bundle([defaultSearchModel], here: true),
      );
      speech.add(_bundle(_speech, here: true));
      await toModels(tester);
      expect(find.text('READY'), findsNWidgets(3));
      expect(find.text('Download'), findsNothing);
      expect(find.text('Not now'), findsNothing);
      expect(find.textContaining('Wi-Fi'), findsNothing);
      await go(tester, 'Continue');
      expect(find.text('Keep the audio?'), findsOneWidget);
      expect(transfers.asked, isEmpty);
    });

    testWidgets('that fail say why, and are tried again in place', (
      tester,
    ) async {
      await open(tester);
      await toModels(tester);
      speech.add(
        _bundle(
          _speech,
          phase: DownloadPhase.failed,
          message: 'Check your connection and try again.',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('FAILED'), findsOneWidget);
      expect(find.text('Check your connection and try again.'), findsOneWidget);

      await go(tester, 'Try again');
      expect(transfers.asked, [for (final spec in _speech) spec.id]);
      // Still failed, so still offered with the rest, taken by itself or not.
      expect(action(tester), all);
      expect(find.text('Not now'), findsOneWidget);
    });

    testWidgets('bring the speaker models, and say what they are for', (
      tester,
    ) async {
      await open(tester);
      await toModels(tester);
      const both =
          'Turns speech into text and tells speakers apart. Needed to record.';
      expect(find.text(both), findsOneWidget);
      expect(transfers.asked, isEmpty);

      // A phone that is not offered them.
      speech.add(_bundle(_record));
      await tester.pumpAndSettle();
      expect(find.text(both), findsNothing);
      expect(
        find.text('Turns speech into text. Needed to record.'),
        findsOneWidget,
      );
    });

    testWidgets('without the speaker models leave a phone that records, and '
        'say so', (tester) async {
      await open(tester);
      await toModels(tester);
      expect(find.textContaining('can record without it.'), findsNothing);

      speech.add(
        ModelBundle([
          ..._bundle(_record, here: true).tiles,
          ..._bundle(
            _voices,
            phase: DownloadPhase.failed,
            message: 'Check your connection and try again.',
          ).tiles,
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.text('FAILED'), findsOneWidget);
      expect(
        find.textContaining('can record without it.'),
        findsOneWidget,
      );
      // Record has nothing left to download.
      expect(find.textContaining('You can also do this later.'), findsNothing);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('are two where search would do nothing, with no word on it', (
      tester,
    ) async {
      await open(tester, offersSearch: false);
      await toModels(tester);
      expect(find.text('Two downloads'), findsOneWidget);
      expect(find.text('Search'), findsNothing);
      expect(find.text('Download'), findsNWidgets(2));
    });

    testWidgets('say what search is for', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      await toModels(tester);
      expect(find.text('Search'), findsOneWidget);
      expect(find.text('Lets Ask find things by meaning.'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Download Search, ${formatBytes(defaultSearchModel.totalBytes)}',
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('are one where the phone is too small for summaries', (
      tester,
    ) async {
      await open(tester, offersSummaries: false, offersSearch: false);
      await toModels(tester);
      expect(find.text('One download'), findsOneWidget);
      expect(
        find.text('$summariesDoNotFit $worksWithoutSummaries'),
        findsOneWidget,
      );
      expect(find.text('Summaries'), findsNothing);
      expect(find.text('Download'), findsOneWidget);
      expect(
        find.text(
          'Minute chose this for this phone. You can change it in Settings.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('that cannot be read about do not hold anyone up', (
      tester,
    ) async {
      await open(tester);
      speech.addError(StateError('no disk'));
      await toModels(tester);
      await go(tester, 'Not now');
      expect(find.text('Keep the audio?'), findsOneWidget);
    });
  });

  group('the audio', () {
    testWidgets('is kept unless the other answer is given', (tester) async {
      await open(tester);
      await toAudio(tester);
      await go(tester, 'Start');

      final written = await preferences.read();
      expect(written.retainAudio, isTrue);
      expect(written.onboardingSeen, isTrue);
      expect(
        container.read(launchControllerProvider).value,
        LaunchDestination.archive,
      );
    });

    testWidgets('is not kept when it is', (tester) async {
      await open(tester);
      await toAudio(tester);
      await go(tester, 'Transcript only');
      await go(tester, 'Start');

      final written = await preferences.read();
      expect(written.raw[PreferenceKey.retainAudio], 'false');
      expect(written.onboardingSeen, isTrue);
    });

    testWidgets('is a choice of one, to a screen reader as well', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      await toAudio(tester);

      void expectChosen(String title, {required bool chosen}) => expect(
        tester.getSemantics(find.text(title)),
        isSemantics(
          isInMutuallyExclusiveGroup: true,
          hasCheckedState: true,
          isChecked: chosen,
          hasTapAction: true,
        ),
      );
      expectChosen('Keep audio', chosen: true);
      expectChosen('Transcript only', chosen: false);
      await go(tester, 'Transcript only');
      expectChosen('Keep audio', chosen: false);
      expectChosen('Transcript only', chosen: true);
      semantics.dispose();
    });

    testWidgets('is transcribed while recording unless somebody says after', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      await toAudio(tester);
      void expectChosen(String title, {required bool chosen}) => expect(
        tester.getSemantics(find.text(title)),
        isSemantics(isInMutuallyExclusiveGroup: true, isChecked: chosen),
      );
      expectChosen('While recording', chosen: true);
      expectChosen('After recording', chosen: false);
      await go(tester, 'Start');

      expect((await preferences.read()).deferredTranscription, isFalse);
      semantics.dispose();
    });

    testWidgets('is transcribed after recording when that was chosen, and '
        'neither answer changes the other', (tester) async {
      await open(tester);
      await toAudio(tester);
      await go(tester, 'After recording');
      expect(container.read(onboardingControllerProvider).keepAudio, isTrue);
      await go(tester, 'Transcript only');
      expect((await preferences.read()).deferredTranscription, isFalse);
      await go(tester, 'Start');

      final written = await preferences.read();
      expect(written.deferredTranscription, isTrue);
      expect(written.raw[PreferenceKey.retainAudio], 'false');
    });

    testWidgets('scrolls to every answer on a small phone with large text, and '
        'Start stays in reach', (tester) async {
      await open(tester, textScale: 2, size: const Size(360, 700));
      await toAudio(tester);

      expect(find.text('Start').hitTestable(), findsOneWidget);
      expect(find.text('After recording').hitTestable(), findsNothing);
      await go(tester, 'After recording');
      expect(
        container.read(onboardingControllerProvider).transcribeAfter,
        isTrue,
      );
      await tester.ensureVisible(find.text('App lock'));
      await tester.pumpAndSettle();
      expect(find.text('App lock').hitTestable(), findsOneWidget);
      expect(find.text('Start').hitTestable(), findsOneWidget);
    });

    testWidgets('that cannot be saved says so and stays, until it can', (
      tester,
    ) async {
      await open(tester);
      await toAudio(tester);
      preferences.full = true;
      await go(tester, 'Start');

      expect(find.text('Keep the audio?'), findsOneWidget);
      expect(find.textContaining("couldn't be saved"), findsOneWidget);
      expect(
        container.read(launchControllerProvider).value,
        LaunchDestination.setUp,
      );

      preferences.full = false;
      await go(tester, 'Start');
      expect((await preferences.read()).onboardingSeen, isTrue);
    });
  });

  group('the lock', () {
    Future<void> toLock(WidgetTester tester) async {
      await open(tester);
      await toAudio(tester);
    }

    Future<void> answer(WidgetTester tester, AuthResult result) async {
      lock.phone.answer(result);
      await tester.pumpAndSettle();
    }

    LaunchDestination? destination() =>
        container.read(launchControllerProvider).value;

    testWidgets('is off, and nobody who leaves it so is asked for anything', (
      tester,
    ) async {
      await toLock(tester);
      expect(find.text('Off'), findsOneWidget);
      await go(tester, 'Start');
      expect(lock.phone.prompts, isEmpty);
      expect((await preferences.read()).appLock, isFalse);
      expect(destination(), LaunchDestination.archive);
    });

    testWidgets('is a wish until Start, and leaves nothing if it stops there', (
      tester,
    ) async {
      await toLock(tester);
      await go(tester, 'Off');
      expect(find.text('On'), findsOneWidget);
      expect(find.textContaining('When you tap Start it asks'), findsOneWidget);
      expect(lock.phone.prompts, isEmpty);
      expect((await preferences.read()).raw, isEmpty);
      lock.goAway(const Duration(minutes: 5));
      expect(lock.lock.isCovered, isFalse);

      // It survives the way back, and can be taken back.
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await go(tester, 'Not now');
      await go(tester, 'On');
      await go(tester, 'Start');
      expect(lock.phone.prompts, isEmpty);
      expect(destination(), LaunchDestination.archive);
    });

    testWidgets('goes on with the unlock, before the page changes', (
      tester,
    ) async {
      await toLock(tester);
      await go(tester, 'Off');
      await go(tester, 'Start');
      expect(lock.phone.prompts, ['Turn on app lock']);
      expect(destination(), LaunchDestination.setUp);

      // Nothing on the page moves while the prompt is up.
      await go(tester, 'Transcript only');
      await go(tester, 'On');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('Keep the audio?'), findsOneWidget);
      expect(find.text('On'), findsOneWidget);
      expect(lock.phone.prompts, hasLength(1));

      await answer(tester, const AuthPassed());
      final written = await preferences.read();
      expect(written.appLock, isTrue);
      expect(written.retainAudio, isTrue);
      expect(written.onboardingSeen, isTrue);
      expect(destination(), LaunchDestination.archive);
      // It guards from now on, and not against whoever just turned it on.
      expect(lock.lock.isCovered, isFalse);
      lock.goAway(const Duration(minutes: 5));
      expect(lock.lock.isCovered, isTrue);
    });

    for (final (name, result, said) in [
      (
        'backed out of',
        const AuthCancelled(),
        "App lock is still off. The unlock wasn't finished. Use the switch to "
            'try again, or tap Start to leave it off.',
      ),
      (
        'not passed',
        const AuthFailed("That didn't match. Try again."),
        "App lock is still off. That didn't match. Try again. Or tap Start to "
            'leave it off.',
      ),
    ]) {
      testWidgets('$name stays off and says so, and Start goes on without', (
        tester,
      ) async {
        await toLock(tester);
        await go(tester, 'Off');
        await go(tester, 'Start');
        await answer(tester, result);

        expect(find.text(said), findsOneWidget);
        expect(find.text('Off'), findsOneWidget);
        expect((await preferences.read()).appLock, isFalse);
        expect(destination(), LaunchDestination.setUp);
        // Said here, and not again in Settings.
        expect(container.read(appLockControllerProvider), isNull);

        await go(tester, 'Start');
        expect(lock.phone.prompts, hasLength(1));
        expect(destination(), LaunchDestination.archive);
      });
    }

    testWidgets('that could not be saved is not on', (tester) async {
      await toLock(tester);
      preferences.refused = PreferenceKey.appLock;
      await go(tester, 'Off');
      await go(tester, 'Start');
      await printedBy(() => answer(tester, const AuthPassed()));
      expect(find.textContaining("Couldn't save that."), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(destination(), LaunchDestination.setUp);
      lock.goAway(const Duration(minutes: 5));
      expect(lock.lock.isCovered, isFalse);
    });

    testWidgets('is not asked for twice when the end could not be saved, and '
        'is what the switch says', (tester) async {
      await toLock(tester);
      preferences.refused = PreferenceKey.onboardingSeen;
      await go(tester, 'Off');
      await go(tester, 'Start');
      await printedBy(() => answer(tester, const AuthPassed()));
      expect(find.textContaining("couldn't be saved"), findsOneWidget);
      expect(find.text('On'), findsOneWidget);

      await printedBy(() => go(tester, 'Start'));
      expect(lock.phone.prompts, hasLength(1));

      // Second thoughts: it is on by now, so off takes the unlock too.
      preferences.refused = null;
      await go(tester, 'On');
      await go(tester, 'Start');
      expect(lock.phone.prompts.last, 'Turn off app lock');
      await answer(tester, const AuthCancelled());
      expect(find.textContaining('App lock is still on.'), findsOneWidget);
      expect(find.text('On'), findsOneWidget);
      await go(tester, 'Start');
      expect((await preferences.read()).appLock, isTrue);
      expect(destination(), LaunchDestination.archive);
    });

    testWidgets('has no switch without a screen lock, until there is one', (
      tester,
    ) async {
      lock.phone.screenLock = false;
      await toLock(tester);
      final first = find.text('Set a screen lock on this phone first.');
      expect(first, findsOneWidget);
      expect(find.text('Off'), findsNothing);

      lock.phone.screenLock = true;
      lock.goAway(
        const Duration(seconds: 30),
        say: tester.binding.handleAppLifecycleStateChanged,
      );
      await tester.pumpAndSettle();
      expect(first, findsNothing);
      expect(find.text('Off'), findsOneWidget);
    });

    testWidgets('that lost its screen lock on the way says so', (tester) async {
      await toLock(tester);
      await go(tester, 'Off');
      lock.phone.screenLock = false;
      await go(tester, 'Start');
      expect(
        find.text(
          'App lock is still off. This phone has no screen lock. Tap Start to '
          'leave it off.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Set a screen lock on this phone first.'),
        findsOneWidget,
      );
      await go(tester, 'Start');
      expect(destination(), LaunchDestination.archive);
    });

    testWidgets('is a switch, and what it does, to a screen reader', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await toLock(tester);
      expect(
        tester.getSemantics(find.text('Off')),
        isSemantics(
          label:
              'App lock. Minute asks for your fingerprint, your face or the '
              'PIN of this phone before it shows anything.',
          hasToggledState: true,
          isToggled: false,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      semantics.dispose();
    });
  });

  testWidgets('every target is 48dp', (tester) async {
    await open(tester);
    await toModels(tester);
    expect(tester.getSize(find.byTooltip('Back')).height, greaterThanOrEqualTo(48));
    for (final action in tester.widgetList(find.byType(InlineAction))) {
      expect(
        tester.getSize(find.byWidget(action)).height,
        greaterThanOrEqualTo(48),
      );
    }
    expect(find.byType(InlineAction), findsNWidgets(3));
    expect(
      tester.getSize(find.byType(QuietAction)).height,
      greaterThanOrEqualTo(48),
    );
  });
}
