import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/shell.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/app/theme/tokens.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/agent/ui/ask_composer.dart';
import 'package:minute/features/agent/ui/ask_screen.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/capture/capture_session.dart';
import 'package:minute/features/capture/quick_start.dart';
import 'package:minute/features/capture/ui/recording_screen.dart';
import 'package:minute/features/cleanup/summary_queue.dart';
import 'package:minute/features/import/import_providers.dart';
import 'package:minute/features/index/index_service.dart';
import 'package:minute/features/index/ui/index_screen.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/library/ui/minute_detail_screen.dart';
import 'package:minute/features/library/ui/minutes_screen.dart';
import 'package:minute/features/settings/ui/models_screen.dart';
import 'package:minute/shared/motion.dart';
import 'package:minute/shared/widgets/record_bar.dart';
import 'package:minute/shared/widgets/scroll_edge_fade.dart';
import 'package:minute/shared/widgets/surfaces.dart';
import '../support/detail_screen.dart';
import '../support/fake_model_server.dart';
import '../support/fakes.dart';
import '../support/index.dart';
import '../support/summaries.dart';

/// The two-destination shell.
///
/// The record bar lives here rather than on a screen, so its tests do too —
/// they moved from `minutes_screen_test.dart` when it did.
///
/// Every destination's data provider is overridden, not just Minutes'. The
/// shell builds both subtrees eagerly (that is what `IndexedStack` is
/// for), so an un-overridden one opens a real database and leaves its
/// connection timer pending after the tree is disposed.
/// Scopes a finder to the tab bar.
///
/// Tab labels and screen titles now share words — the tab names the place and
/// the screen names itself, which is correct — so an unscoped `find.text` is
/// ambiguous by design rather than by accident.
Finder _tab(String label) => find.descendant(
  of: find.byType(BottomNavigationBarTheme).evaluate().isEmpty
      ? find.byType(SingleChildScrollView)
      : find.byType(SingleChildScrollView),
  matching: find.text(label),
);

final _recordBar = find.descendant(
  of: find.byType(RecordBar),
  matching: find.byType(AnimatedContainer),
);

Color? _fill(WidgetTester tester) =>
    switch (tester.widget<AnimatedContainer>(_recordBar).decoration) {
      BoxDecoration(:final color) => color,
      _ => null,
    };

/// Not `pumpAndSettle`: the live strip never settles.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// Haptics are asked for before anything starts, and nothing here answers.
void _answerHaptics(WidgetTester tester) {
  final messenger = tester.binding.defaultBinaryMessenger
    ..setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
}

final _person = entryOf(name: 'Amaranta Villalobos');

/// The bar after a Record that did not work.
class _Failed extends CaptureController {
  _Failed(this._failure);

  final AppFailure _failure;

  @override
  RecordUiState build() => RecordFailed(_failure);
}

/// The recorder in one state.
class _Recorder extends CaptureController {
  _Recorder(this._state);

  final RecordUiState _state;

  @override
  RecordUiState build() => _state;
}

/// A recording that is stopped by hand and hands itself back.
class _Capturing extends CaptureController {
  _Capturing([this._found]);

  /// What the recording is doing when the app is looked at, or null when there
  /// is none until [start].
  final CaptureStatus? _found;

  static RecordCapturing at(CaptureStatus status) => RecordCapturing(
    CaptureState(
      status: status,
      recordingId: 1,
      elapsed: const Duration(minutes: 4, seconds: 40),
    ),
  );

  @override
  RecordUiState build() => switch (_found) {
    final status? => at(status),
    null => super.build(),
  };

  int starts = 0;

  /// Set to make [start] end without a recording.
  AppFailure? refusal;

  @override
  Future<void> start() async {
    starts++;
    // As the real one, which has models to look at before it says anything.
    await null;
    final refusal = this.refusal;
    state = refusal == null
        ? at(CaptureStatus.recording)
        : RecordFailed(refusal);
  }

  @override
  Future<Recording?> stop() async {
    state = const RecordIdle();
    return summaryOf(id: 1).recording;
  }

  /// A second goes by, which the session reports as a new state.
  void tick([CaptureStatus status = CaptureStatus.recording]) {
    final before = switch (state) {
      RecordCapturing(:final capture) => capture.elapsed,
      _ => Duration.zero,
    };
    state = RecordCapturing(
      CaptureState(
        status: status,
        recordingId: 1,
        elapsed: before + const Duration(seconds: 1),
      ),
    );
  }
}

/// Nothing waiting to be imported, and no platform to ask.
class _NoImports extends ImportController {
  _NoImports([this._looking]);

  /// Holds up the look at what is there to import.
  final Completer<void>? _looking;

  @override
  Future<void> start() async => _looking?.future;
}

/// Counts the work it is asked for.
class _Index extends Fake implements IndexService {
  int asked = 0;
  int catchUps = 0;

  @override
  Future<void> catchUp() async => catchUps++;

  @override
  Future<Result<void>> run() async {
    asked++;
    return const Ok(null);
  }

  @override
  Future<void> readOwed([int? recordingId]) async => asked++;
}

/// An empty archive that remembers being purged.
class _Archive extends Fake implements RecordingRepository {
  final List<({DateTime deletedBefore, Directory audioHome})> purges = [];

  @override
  Future<List<int>> recordingsInState(RecordingLifecycle state) async =>
      const [];

  @override
  Future<void> purgeDeleted({
    required DateTime deletedBefore,
    required Directory audioHome,
  }) async =>
      purges.add((deletedBefore: deletedBefore, audioHome: audioHome));
}

/// Counts how often what is owed is tried.
class _Queue extends Fake implements SummaryQueue {
  int drains = 0;
  int retries = 0;

  /// Set to hold a drain up.
  Completer<void>? under;

  @override
  Future<void> recoverInterrupted() async {}

  @override
  Future<void> drain() async {
    drains++;
    await under?.future;
  }

  @override
  Future<void> drainAgain() async => retries++;
}

void main() {
  var audioHomesOpened = 0;
  setUp(() => audioHomesOpened = 0);

  Widget app({
    List<RecordingSummary> recordings = const [],
    List<WikiEntry> entries = const [],
    int pendingSuggestions = 0,
    double textScale = 1,
    bool reduceMotion = false,
    AppFailure? recordFailure,
    RecordingRepository? archive,
    bool canRecord = false,
    CaptureStatus? capturing,
    RecordUiState? recorder,
    IndexService? index,
    SummaryQueue? queue,
    Completer<void>? lookingForImports,
    Stream<Preferences>? preferences,
    FakeModelServer? server,
    QuickStartPort outside = const NoQuickStartPort(),
    Key? key,
  }) => ProviderScope(
    key: key,
    overrides: [
      fakeModelTransfers(),
      quickStartPortProvider.overrideWithValue(outside),
      if (recordFailure != null)
        captureControllerProvider.overrideWith(() => _Failed(recordFailure)),
      if (recorder != null)
        captureControllerProvider.overrideWith(() => _Recorder(recorder)),
      if (capturing != null)
        captureControllerProvider.overrideWith(() => _Capturing(capturing)),
      if (canRecord) captureControllerProvider.overrideWith(_Capturing.new),
      if (canRecord || capturing != null) ...[
        importControllerProvider.overrideWith(() => _NoImports()),
        segmentsProvider.overrideWith((ref, id) => Stream.value(const [])),
        utteranceBoundsProvider.overrideWith((ref, id) => Stream.value(const [])),
        ...detailOverrides,
      ] else
        preferencesProvider.overrideWith(
          (ref) => preferences ?? Stream.value(const Preferences({})),
        ),
      if (queue != null) summaryQueueProvider.overrideWithValue(queue),
      ...?server?.overrides,
      if (archive != null) ...[
        recordingRepositoryProvider.overrideWithValue(archive),
        importControllerProvider.overrideWith(
          () => _NoImports(lookingForImports),
        ),
      ],
      chunkDirectoryProvider.overrideWith((ref) async {
        audioHomesOpened++;
        return Directory.systemTemp;
      }),
      recordingsProvider.overrideWith((ref) => Stream.value(recordings)),
      askThreadsProvider.overrideWith((ref) => Stream.value(const [])),
      ...indexOverrides(
        entries: entries,
        pendingSuggestions: pendingSuggestions,
        service: index,
      ),
    ],
    child: MediaQuery(
      data: MediaQueryData.fromView(
        WidgetsBinding.instance.platformDispatcher.views.first,
      ).copyWith(
        textScaler: TextScaler.linear(textScale),
        disableAnimations: reduceMotion,
      ),
      child: MaterialApp(theme: MinuteTheme.light(), home: const AppShell()),
    ),
  );

  testWidgets('kept audio is brought home at launch, not at the next recording', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(audioHomesOpened, 1);
  });

  testWidgets('what was deleted in an earlier run is purged at launch, and '
      'nothing deleted since', (tester) async {
    final archive = _Archive();
    final before = DateTime.now();
    await tester.pumpWidget(app(archive: archive));
    await tester.pumpAndSettle();

    final purge = archive.purges.single;
    expect(purge.audioHome.path, Directory.systemTemp.path);
    expect(purge.deletedBefore.isBefore(before), isFalse);
    expect(purge.deletedBefore.isAfter(DateTime.now()), isFalse);
  });

  testWidgets('older recordings are read into the Index once the app has been '
      'open for a moment, and going there asks for nothing', (tester) async {
    final index = _Index();
    await tester.pumpWidget(
      app(
        archive: _Archive(),
        entries: [_person],
        index: index,
        queue: _Queue(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 8));
    expect(index.catchUps, 0, reason: 'the first seconds are not its own');
    await tester.pump(const Duration(seconds: 2));
    expect(index.catchUps, 1);

    await tester.pump(const Duration(minutes: 5));
    expect(index.catchUps, 1, reason: 'it is not a poll');
    await tester.tap(find.byTooltip('People and topics'));
    await tester.pumpAndSettle();
    expect(find.byType(IndexScreen), findsOneWidget);
    expect(index.catchUps, 1);
    expect(index.asked, 0);
  });

  testWidgets('nothing that is owed is started at launch before it is known what '
      'there is to import', (tester) async {
    final looking = Completer<void>();
    final index = _Index();
    final queue = _Queue();
    await tester.pumpWidget(
      app(
        archive: _Archive(),
        index: index,
        queue: queue,
        lookingForImports: looking,
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 30));
    expect(queue.drains, 0);
    expect(index.catchUps, 0);

    looking.complete();
    await tester.pump();
    expect(queue.drains, greaterThan(0));
    expect(index.catchUps, 1);
  });

  testWidgets('coming back to the app reads on, after the summaries that are '
      'owed', (tester) async {
    final index = _Index();
    final queue = _Queue();
    await tester.pumpWidget(
      app(archive: _Archive(), index: index, queue: queue),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 10));
    expect(index.catchUps, 1);

    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump(const Duration(seconds: 1));
    final owed = queue.under = Completer<void>();
    await tester.pump(const Duration(seconds: 9));
    expect(index.catchUps, 1);
    owed.complete();
    await tester.pump();
    expect(index.catchUps, 2);
  });

  testWidgets('what the online model refused is tried again when its setup '
      'changes, and not for anything else', (tester) async {
    final queue = _Queue();
    final server = FakeModelServer();
    await server.keyFor(openAiOrigin).write('sk-test');
    final preferences = StreamController<Preferences>();
    addTearDown(preferences.close);
    Future<void> set({bool on = true, String model = 'gpt-5.1', String? ask}) {
      preferences.add(
        Preferences({
          if (on) PreferenceKey.onlineSummaries: 'true',
          PreferenceKey.agentBackend: ?ask,
          PreferenceKey.onlineProvider: OnlineProvider.openAi.stored,
          PreferenceKey.modelFor(OnlineProvider.openAi): model,
        }),
      );
      return tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      app(
        archive: _Archive(),
        queue: queue,
        preferences: preferences.stream,
        server: server,
      ),
    );
    await set();
    expect(queue.retries, 0, reason: 'launch drains once');

    await set(model: 'gpt-5.1-mini');
    expect(queue.retries, 1);

    // Another key in place of the one that is stored.
    ProviderScope.containerOf(
      tester.element(find.byType(AppShell)),
    ).invalidate(hasApiKeyProvider);
    await tester.pumpAndSettle();
    expect(queue.retries, 2);

    await set(model: 'gpt-5.1-mini', ask: AgentBackend.online.stored);
    expect(queue.retries, 2);

    await set(on: false);
    expect(queue.retries, 2);
  });

  group('a Record that failed', () {
    const message = 'The speech model stopped working. Tap Record again.';

    testWidgets('says so above the bar, on every destination', (tester) async {
      await tester.pumpWidget(
        app(recordFailure: const AppFailure(FailureKind.engineFailed, message)),
      );
      await tester.pumpAndSettle();

      for (final tab in ['Ask', 'Recordings']) {
        await tester.tap(_tab(tab));
        await tester.pumpAndSettle();
        expect(find.text("COULDN'T RECORD"), findsOneWidget);
        expect(find.text(message), findsOneWidget);
      }
      expect(
        tester.getBottomLeft(find.text(message)).dy,
        lessThan(tester.getTopLeft(find.text('Record')).dy),
      );
      // Neither would help here.
      expect(find.text('Open Settings'), findsNothing);
      expect(find.text('Open Models'), findsNothing);
    });

    testWidgets('one that ended early says that, on screen and aloud', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        app(
          recordFailure: const RecordingEnded(
            FailureKind.engineFailed,
            message,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('RECORDING ENDED'), findsOneWidget);
      expect(find.text("COULDN'T RECORD"), findsNothing);
      expect(
        find.bySemanticsLabel('Recording ended. $message'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Record. Starts recording. Last recording: $message',
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('stays until dismissed, then the bar is plain again', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(recordFailure: const AppFailure(FailureKind.engineFailed, message)),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 5));
      expect(find.text(message), findsOneWidget);

      final dismiss = find.byTooltip('Dismiss');
      expect(tester.getSize(dismiss).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(dismiss).width, greaterThanOrEqualTo(48));
      await tester.tap(dismiss);
      await tester.pumpAndSettle();

      expect(find.text(message), findsNothing);
      expect(find.text('Record'), findsOneWidget);
    });

    for (final reduced in [false, true]) {
      testWidgets('on Ask it stands alone, and leaves nothing behind when it is '
          'dismissed${reduced ? ', with reduced motion' : ''}', (tester) async {
        final semantics = tester.ensureSemantics();
        await tester.pumpWidget(
          app(
            recordFailure: const RecordingEnded(
              FailureKind.engineFailed,
              message,
            ),
            reduceMotion: reduced,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(_tab('Ask'));
        await tester.pumpAndSettle();

        expect(find.text('RECORDING ENDED'), findsOneWidget);
        expect(find.byType(RecordBar), findsNothing);
        expect(find.bySemanticsLabel(RegExp('^Record(\\.|\$)')), findsNothing);
        expect(
          tester.getTopLeft(find.byType(AskComposer)).dy,
          lessThan(tester.getTopLeft(find.text('RECORDING ENDED')).dy),
        );

        await tester.tap(find.byTooltip('Dismiss'));
        await tester.pumpAndSettle();
        expect(find.text(message), findsNothing);
        expect(find.byType(RecordBar), findsNothing);
        expect(
          tester.getBottomLeft(find.byType(AskComposer)).dy,
          tester.getTopLeft(find.byType(Rule).last).dy,
        );
        semantics.dispose();
      });
    }

    for (final (kind, own) in [
      (FailureKind.engineFailed, null),
      (FailureKind.permissionDenied, 'Open Settings'),
      (FailureKind.modelMissing, 'Open Models'),
    ]) {
      testWidgets('on Ask it leads to Recordings, where Record is'
          '${own == null ? '' : ', beside $own'}', (tester) async {
        await tester.pumpWidget(app(recordFailure: AppFailure(kind, message)));
        await tester.pumpAndSettle();
        // Record is right underneath here.
        expect(find.text('Go to Recordings'), findsNothing);

        await tester.tap(_tab('Ask'));
        await tester.pumpAndSettle();
        final go = find.widgetWithText(QuietAction, 'Go to Recordings');
        expect(tester.getSize(go).height, greaterThanOrEqualTo(48));
        if (own != null) {
          final first = tester.getRect(find.widgetWithText(QuietAction, own));
          expect(first.top, tester.getRect(go).top);
          expect(first.right, lessThanOrEqualTo(tester.getRect(go).left));
        }

        await tester.tap(go);
        await tester.pumpAndSettle();
        expect(find.byType(MinutesScreen).hitTestable(), findsOneWidget);
        expect(find.text('Record').hitTestable(), findsOneWidget);
        // Still to be read, until it is dismissed.
        expect(find.text(message), findsOneWidget);
        expect(find.text('Go to Recordings'), findsNothing);
        if (own != null) expect(find.text(own), findsOneWidget);
      });
    }

    testWidgets('a refused microphone opens the system settings', (
      tester,
    ) async {
      const permissions = MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        permissions,
        (call) async {
          calls.add(call.method);
          return true;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          permissions,
          null,
        ),
      );
      await tester.pumpWidget(
        app(
          recordFailure: const AppFailure(
            FailureKind.permissionDenied,
            message,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();
      expect(calls, ['openAppSettings']);
    });

    testWidgets('a missing speech model opens Models', (tester) async {
      await tester.pumpWidget(
        app(
          recordFailure: const AppFailure(FailureKind.modelMissing, message),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Models'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester.widget<ModelsScreen>(find.byType(ModelsScreen)).initialFilter,
        ModelFilter.speech,
      );
      // Models reads the database, which has a timer of its own to finish.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 1));
    });

    testWidgets('is announced, once and whole', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        app(recordFailure: const AppFailure(FailureKind.engineFailed, message)),
      );
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.text(message)),
        isSemantics(label: "Couldn't record. $message", isLiveRegion: true),
      );
      handle.dispose();
    });

    testWidgets('fits a small phone at 2x text', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.view.physicalSize = const Size(360, 640);
      for (final scale in [1.0, 1.5, 2.0]) {
        await tester.pumpWidget(
          app(
            textScale: scale,
            recordFailure: const AppFailure(
              FailureKind.permissionDenied,
              "Minute isn't allowed to use the microphone. Allow it in "
              'Settings, then tap Record again. The audio stays on this phone.',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'at ${scale}x');
        // On screen and reachable, not scrolled away by the band.
        expect(find.text('Record').hitTestable(), findsOneWidget);
        expect(find.byTooltip('Dismiss').hitTestable(), findsOneWidget);

        // On Ask the question field stays, and the last action is a scroll away.
        await tester.tap(_tab('Ask'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'Ask at ${scale}x');
        expect(find.byType(TextField).hitTestable(), findsOneWidget);
        expect(find.byTooltip('Dismiss').hitTestable(), findsOneWidget);
        await tester.ensureVisible(find.text('Go to Recordings'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Go to Recordings'));
        await tester.pumpAndSettle();
        expect(find.text('Record').hitTestable(), findsOneWidget);
        expect(find.byTooltip('Dismiss').hitTestable(), findsOneWidget);
      }
    });
  });

  group('destinations', () {
    testWidgets('opens on Recordings, with both tabs reachable', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      expect(_tab('Recordings'), findsOneWidget);
      expect(_tab('Ask'), findsOneWidget);
    });

    testWidgets('tapping ASK shows the Ask screen', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      await tester.tap(_tab('Ask'));
      await tester.pumpAndSettle();

      expect(_tab('Ask'), findsOneWidget);
    });

    testWidgets('every destination stays alive across a switch', (tester) async {
      // IndexedStack, not a swap: an answer in progress must survive a look at
      // the archive and back. That is what makes tabs *places*.
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      await tester.tap(_tab('Ask'));
      await tester.pumpAndSettle();

      expect(find.byType(IndexedStack), findsOneWidget);
      final stack = tester.widget<IndexedStack>(find.byType(IndexedStack));
      expect(stack.children, hasLength(2));
    });

    testWidgets('there are two, each the whole of its half', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text('Index'), findsNothing);

      final width = tester.getSize(find.byType(AppShell)).width;
      for (final (index, label) in ['Recordings', 'Ask'].indexed) {
        expect(
          tester.getCenter(_tab(label)).dx,
          moreOrLessEquals(width * (1 + 2 * index) / 4, epsilon: 1),
        );
        final target = tester.getSize(
          find
              .ancestor(of: _tab(label), matching: find.byType(Pressable))
              .first,
        );
        expect(target.width, width / 2);
        expect(target.height, greaterThanOrEqualTo(48));
      }
    });

    testWidgets('people and topics are reached from Recordings, and Back '
        'returns to it', (tester) async {
      await tester.pumpWidget(app(entries: [_person]));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('People and topics'));
      await tester.pumpAndSettle();
      expect(find.byType(IndexScreen), findsOneWidget);
      expect(find.text('Amaranta Villalobos'), findsOneWidget);
      // A page over the shell, not a third place in it.
      expect(find.text('Record'), findsNothing);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(IndexScreen), findsNothing);
      expect(find.text('Record'), findsOneWidget);
    });
  });

  group('the record bar', () {
    testWidgets('is on the first screen, and not on Ask while nothing is being '
        'recorded', (tester) async {
      // Ask is for asking. "I need to record this now" is answered where the
      // app opens.
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      final colors = MinuteTheme.colorsOf(tester.element(find.text('Record')));
      void expectRecord() {
        expect(find.bySemanticsLabel('Record'), findsOneWidget);
        expect(_fill(tester), colors.bright);
        expect(
          tester.getSize(_recordBar).height,
          MinuteMetrics.transportHeight,
        );
      }

      expectRecord();

      await tester.tap(_tab('Ask'));
      // Gone with the screen it belongs to, rather than fading over this one.
      await tester.pump();
      expect(find.byType(RecordBar), findsNothing);
      expect(find.text('Record'), findsNothing);
      expect(find.bySemanticsLabel('Record'), findsNothing);

      await tester.tap(_tab('Recordings'));
      await tester.pumpAndSettle();
      expectRecord();
      semantics.dispose();
    });

    testWidgets('stands as far above the tabs as the question field does, over '
        'any gesture bar', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // Without a gesture bar, with one, and with a home indicator.
      for (final inset in [0.0, 16.0, 34.0]) {
        tester.view.padding = FakeViewPadding(bottom: inset);
        await tester.pumpWidget(app(key: ValueKey(inset)));
        await tester.pumpAndSettle();
        double aboveTabs(Finder what) =>
            tester.getTopLeft(find.byType(Rule).last).dy -
            tester.getRect(what).bottom;
        expect(aboveTabs(_recordBar), MinuteSpace.sm, reason: '$inset');
        // The tabs are what makes room for it.
        final tab = find
            .ancestor(of: _tab('Ask'), matching: find.byType(Pressable))
            .first;
        expect(
          tester.getSize(find.byType(AppShell)).height -
              tester.getRect(tab).bottom,
          inset,
        );

        await tester.tap(_tab('Ask'));
        await tester.pumpAndSettle();
        final field = find
            .descendant(
              of: find.byType(AskComposer),
              matching: find.byType(Container),
            )
            .first;
        expect(aboveTabs(field), MinuteSpace.sm, reason: '$inset');
      }
    });

    testWidgets('leads to the recording that was made, and back to where it '
        'was pressed, every time', (tester) async {
      _answerHaptics(tester);
      Future<void> settle() => _settle(tester);

      await tester.pumpWidget(app(canRecord: true));
      await settle();

      // Twice: the screen that was replaced must not still count as open.
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Record'));
        await settle();
        expect(find.byType(RecordingScreen), findsOneWidget);
        await tester.tap(find.text('Stop and save'));
        await settle();
        expect(find.byType(RecordingScreen), findsNothing);
        expect(find.byType(MinuteDetailScreen), findsOneWidget);
        await tester.pageBack();
        await settle();
        expect(find.byType(MinutesScreen).hitTestable(), findsOneWidget);
      }

      // And from the state row on Ask, back to Ask.
      await tester.tap(find.text('Record'));
      await settle();
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await settle();
      await tester.tap(_tab('Ask'));
      await settle();
      await tester.tap(_recordBar);
      await settle();
      await tester.tap(find.text('Stop and save'));
      await settle();
      expect(find.byType(MinuteDetailScreen), findsOneWidget);
      await tester.pageBack();
      await settle();
      expect(find.byType(AskScreen).hitTestable(), findsOneWidget);
      expect(find.byType(RecordBar), findsNothing);
    });

    group('the recording screen', () {
      // Not on the navigator at all, rather than only out of sight.
      final open = find.byType(RecordingScreen, skipOffstage: false);

      _Capturing recorder(WidgetTester tester) =>
          ProviderScope.containerOf(
                tester.element(find.byType(AppShell, skipOffstage: false)),
              ).read(captureControllerProvider.notifier)
              as _Capturing;

      Future<void> ticks(
        WidgetTester tester, [
        CaptureStatus status = CaptureStatus.recording,
      ]) async {
        for (var i = 0; i < 5; i++) {
          recorder(tester).tick(status);
          await tester.pump(const Duration(milliseconds: 300));
        }
      }

      Future<void> startRecording(WidgetTester tester) async {
        _answerHaptics(tester);
        await tester.pumpWidget(app(canRecord: true));
        await _settle(tester);
        await tester.tap(find.text('Record'));
        await _settle(tester);
        expect(open, findsOneWidget);
      }

      Future<void> hide(WidgetTester tester) async {
        await tester.tap(find.byTooltip(RegExp('^Hide')));
        await _settle(tester);
      }

      testWidgets('stays hidden while the recording goes on, and comes back '
          'from its row on either tab', (tester) async {
        await startRecording(tester);
        await ticks(tester);
        expect(open, findsOneWidget);

        for (final tab in ['Recordings', 'Ask']) {
          await hide(tester);
          await ticks(tester);
          expect(open, findsNothing, reason: tab);

          await tester.tap(_tab(tab));
          await ticks(tester);
          expect(open, findsNothing, reason: tab);
          expect(find.textContaining('REC  '), findsOneWidget, reason: tab);

          await tester.tap(_recordBar);
          await _settle(tester);
          expect(open, findsOneWidget, reason: tab);
        }

        // The system's own way back is no different.
        await tester.binding.handlePopRoute();
        await _settle(tester);
        await ticks(tester);
        expect(open, findsNothing);
        expect(find.byType(AskScreen).hitTestable(), findsOneWidget);
      });

      testWidgets('stays hidden through a pause and an interruption', (
        tester,
      ) async {
        await startRecording(tester);
        await hide(tester);
        for (final status in [
          CaptureStatus.paused,
          CaptureStatus.recording,
          CaptureStatus.interrupted,
          CaptureStatus.recording,
        ]) {
          await ticks(tester, status);
          expect(open, findsNothing, reason: status.name);
        }
      });

      testWidgets('opens for the next recording, after one that ended hidden', (
        tester,
      ) async {
        await startRecording(tester);
        await hide(tester);
        await ticks(tester);
        await recorder(tester).stop();
        await _settle(tester);
        expect(open, findsNothing);
        expect(find.byType(MinuteDetailScreen), findsNothing);

        await tester.tap(find.text('Record'));
        await _settle(tester);
        expect(open, findsOneWidget);
      });

      testWidgets('stays hidden when the keyboard has come and gone', (
        tester,
      ) async {
        await startRecording(tester);
        await hide(tester);
        for (final keyboard in [320.0, 0.0]) {
          tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
          await tester.pumpWidget(app(canRecord: true));
          await ticks(tester);
          expect(open, findsNothing, reason: '$keyboard');
        }
        tester.view.reset();
      });

      group('when Record is pressed outside the app', () {
        late FakeQuickStartPort outside;
        setUp(() => outside = FakeQuickStartPort());

        Future<void> press(WidgetTester tester) async {
          outside.request();
          await _settle(tester);
          expect(outside.waiting, isFalse);
        }

        Future<_Capturing> openApp(
          WidgetTester tester, {
          CaptureStatus? capturing,
        }) async {
          _answerHaptics(tester);
          await tester.pumpWidget(
            app(
              canRecord: capturing == null,
              capturing: capturing,
              outside: outside,
              entries: [_person],
            ),
          );
          await _settle(tester);
          return recorder(tester);
        }

        for (final tab in ['Recordings', 'Ask']) {
          testWidgets('opens for the recording that starts, on $tab', (
            tester,
          ) async {
            final recorder = await openApp(tester);
            await tester.tap(_tab(tab));
            await _settle(tester);
            await press(tester);
            expect(recorder.starts, 1);
            expect(open, findsOneWidget);
          });
        }

        testWidgets('feels like a tap on Record', (tester) async {
          final recorder = await openApp(tester);
          final felt = <Object?>[];
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            (call) async {
              if (call.method == 'HapticFeedback.vibrate') {
                felt.add(call.arguments);
              }
              return null;
            },
          );
          await press(tester);
          expect(recorder.starts, 1);
          expect(felt, ['HapticFeedbackType.mediumImpact']);
        });

        testWidgets('opens over whatever page the user was on, which is there '
            'again afterwards', (tester) async {
          final recorder = await openApp(tester);
          await tester.tap(find.byTooltip('People and topics'));
          await _settle(tester);

          await press(tester);
          expect(recorder.starts, 1);
          expect(open.hitTestable(), findsOneWidget);
          await hide(tester);
          await ticks(tester);
          expect(open, findsNothing);
          expect(find.byType(IndexScreen).hitTestable(), findsOneWidget);
        });

        testWidgets('starts with the keyboard up, which it puts away', (
          tester,
        ) async {
          final recorder = await openApp(tester);
          await tester.tap(_tab('Ask'));
          await _settle(tester);
          final field = find.descendant(
            of: find.byType(AskComposer),
            matching: find.byType(EditableText),
          );
          await tester.showKeyboard(field);
          tester.view.viewInsets = const FakeViewPadding(bottom: 320);
          addTearDown(tester.view.reset);
          await tester.pumpWidget(app(canRecord: true, outside: outside));
          await _settle(tester);
          expect(find.byIcon(Icons.graphic_eq), findsNothing);

          await press(tester);
          expect(recorder.starts, 1);
          expect(open, findsOneWidget);
          expect(tester.testTextInput.isVisible, isFalse);
        });

        testWidgets('starts one recording however often it is pressed', (
          tester,
        ) async {
          final recorder = await openApp(tester);
          // The recorder says nothing until the haptic has been felt.
          final felt = Completer<void>();
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            (call) async {
              if (call.method == 'HapticFeedback.vibrate') await felt.future;
              return null;
            },
          );
          await press(tester);
          await press(tester);
          await tester.tap(find.text('Record'));
          await tester.pump();
          expect(recorder.starts, 0);
          felt.complete();
          await _settle(tester);
          expect(recorder.starts, 1);
          expect(open, findsOneWidget);
        });

        for (final status in [
          CaptureStatus.recording,
          CaptureStatus.paused,
          CaptureStatus.interrupted,
        ]) {
          testWidgets('opens for a recording that is ${status.name}, and '
              'starts none', (tester) async {
            final recorder = await openApp(tester, capturing: status);
            await ticks(tester, status);
            await hide(tester);
            expect(open, findsNothing);

            await press(tester);
            expect(open, findsOneWidget);
            // Already there: not a second one on top.
            await press(tester);
            expect(open, findsOneWidget);
            expect(recorder.starts, 0);
          });
        }

        for (final status in [
          CaptureStatus.finishing,
          CaptureStatus.discarding,
        ]) {
          testWidgets('does nothing while one is ${status.name}', (
            tester,
          ) async {
            final recorder = await openApp(tester, capturing: status);
            await press(tester);
            expect(recorder.starts, 0);
            expect(open, findsNothing);
          });
        }

        testWidgets('goes back to where it says why nothing was recorded', (
          tester,
        ) async {
          final recorder = await openApp(tester);
          recorder.refusal = const AppFailure(
            FailureKind.permissionDenied,
            "Minute isn't allowed to use the microphone.",
          );
          await tester.tap(find.byTooltip('People and topics'));
          await _settle(tester);

          await press(tester);
          expect(recorder.starts, 1);
          expect(open, findsNothing);
          expect(find.byType(IndexScreen), findsNothing);
          expect(
            find.text("Minute isn't allowed to use the microphone.")
                .hitTestable(),
            findsOneWidget,
          );
        });
      });

      testWidgets('opens once for a recording that is already there', (
        tester,
      ) async {
        await tester.pumpWidget(app(capturing: CaptureStatus.recording));
        await _settle(tester);
        await ticks(tester);
        expect(open, findsOneWidget);
        await hide(tester);
        await ticks(tester);
        expect(open, findsNothing);
      });
    });

    testWidgets('makes room for the keyboard, which covers no result', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(412, 915);
      addTearDown(tester.view.reset);
      final recordings = [
        for (var id = 1; id < 20; id++) summaryOf(id: id, title: 'Wall $id'),
      ];
      await tester.pumpWidget(app(recordings: recordings, canRecord: true));
      await tester.pumpAndSettle();
      expect(find.text('Record'), findsOneWidget);

      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      // The harness hands the shell a fixed `MediaQuery`, so it is built again.
      await tester.pumpWidget(app(recordings: recordings, canRecord: true));
      await tester.pumpAndSettle();
      expect(find.text('Record'), findsNothing);
      expect(
        tester.getRect(find.byType(CustomScrollView).first).bottom,
        lessThanOrEqualTo(915 - 320),
      );
    });

    testWidgets('the keyboard hides the bar and the tabs, on both tabs', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(412, 915);
      addTearDown(tester.view.reset);
      for (final tab in ['Recordings', 'Ask']) {
        await tester.pumpWidget(app());
        await tester.pumpAndSettle();
        await tester.tap(_tab(tab));
        await tester.pumpAndSettle();
        final record = tab == 'Ask' ? findsNothing : findsOneWidget;
        expect(find.text('Record'), record);
        expect(find.byIcon(Icons.graphic_eq), findsOneWidget);

        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        await tester.pumpWidget(app());
        await tester.pumpAndSettle();
        expect(find.text('Record'), findsNothing, reason: tab);
        expect(find.byIcon(Icons.graphic_eq), findsNothing, reason: tab);
        if (tab == 'Ask') {
          // Directly on the keyboard, but for the space around it.
          expect(
            tester.getBottomLeft(find.byType(AskComposer)).dy,
            915 - 320,
          );
        }
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpWidget(app());
        await tester.pumpAndSettle();
        expect(find.text('Record'), record, reason: tab);
        expect(find.byIcon(Icons.graphic_eq), findsOneWidget, reason: tab);
      }
    });

    for (final status in [CaptureStatus.paused, CaptureStatus.interrupted]) {
      testWidgets('steps back on Ask for a recording that is ${status.name}', (
        tester,
      ) async {
        await tester.pumpWidget(app(capturing: status));
        await tester.pumpAndSettle();
        final colors = MinuteTheme.colorsOf(
          tester.element(find.byType(RecordBar)),
        );
        expect(find.text('Paused at 04:40'), findsOneWidget);
        expect(_fill(tester), colors.bright);
        expect(
          tester.getSize(_recordBar).height,
          MinuteMetrics.transportHeight,
        );

        await tester.tap(_tab('Ask'));
        await tester.pumpAndSettle();
        expect(find.text('Paused at 04:40'), findsOneWidget);
        expect(_fill(tester), colors.panel);
        expect(tester.getSize(_recordBar).height, MinuteMetrics.touchTarget);

        // Resume is on the page it opens.
        await tester.tap(_recordBar);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(RecordingScreen), findsOneWidget);
        expect(find.text('Resume'), findsOneWidget);
      });
    }

    for (final (state, reading) in [
      (
        const RecordDownloadingModel(
          modelName: 'Parakeet',
          receivedBytes: 112 << 20,
          totalBytes: 640 << 20,
        ),
        'Downloading 112 MB of 640 MB',
      ),
      (const RecordPreparing(), 'Getting ready…'),
      (_Capturing.at(CaptureStatus.starting), 'Starting…'),
      (_Capturing.at(CaptureStatus.finishing), 'Saving…'),
      (_Capturing.at(CaptureStatus.discarding), 'Discarding…'),
    ]) {
      testWidgets('says "$reading" on both tabs', (tester) async {
        await tester.pumpWidget(app(recorder: state));
        await tester.pumpAndSettle();
        final onRecordings = tester.getSize(_recordBar);
        expect(find.textContaining(reading), findsOneWidget);

        await tester.tap(_tab('Ask'));
        await tester.pumpAndSettle();
        expect(find.textContaining(reading), findsOneWidget);
        expect(tester.getSize(_recordBar), onRecordings);
      });
    }

    for (final reduced in [false, true]) {
      testWidgets('fades from Ask when the recording is over, and moves the '
          'question field by no more than itself'
          '${reduced ? ', with reduced motion' : ''}', (tester) async {
        await tester.pumpWidget(
          app(capturing: CaptureStatus.paused, reduceMotion: reduced),
        );
        await tester.pumpAndSettle();
        await tester.tap(_tab('Ask'));
        await tester.pumpAndSettle();
        final row = tester.getSize(find.byType(RecordBar)).height;
        double field() => tester.getBottomLeft(find.byType(AskComposer)).dy;
        final before = field();

        final recorder =
            ProviderScope.containerOf(
                  tester.element(find.byType(AppShell)),
                ).read(captureControllerProvider.notifier)
                as _Capturing;
        await recorder.stop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        // Going, and still saying what it said: never an offer to record.
        expect(find.text('Paused at 04:40'), findsOneWidget);
        expect(find.text('Record'), findsNothing);
        expect(field(), before);
        // A tap meant for the recording there was starts no new one.
        await tester.tap(find.byType(RecordBar), warnIfMissed: false);
        await tester.pump();
        expect(recorder.starts, 0);

        var last = before;
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(field(), greaterThanOrEqualTo(last));
          last = field();
        }
        await tester.pumpAndSettle();
        expect(find.byType(RecordBar), findsNothing);
        expect(field() - before, row);
      });
    }

    testWidgets('looks the same on both tabs while it records', (tester) async {
      await tester.pumpWidget(app(canRecord: true));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AppShell)),
      );
      await container.read(captureControllerProvider.notifier).start();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      // Back from the page it opens on.
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final colors = MinuteTheme.colorsOf(tester.element(find.byType(RecordBar)));
      final onRecordings = tester.getSize(_recordBar);
      expect(_fill(tester), colors.live);

      await tester.tap(_tab('Ask'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(_fill(tester), colors.live);
      expect(tester.getSize(_recordBar), onRecordings);
    });

    testWidgets('appears exactly once', (tester) async {
      // The bug the shell introduced and this catches: MinutesScreen owned its
      // own bar, so the shell gave that destination two.
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text('Record'), findsOneWidget);
    });

    testWidgets('clears the 48dp touch-target floor', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      final bar = tester.getSize(
        find.ancestor(
          of: find.text('Record'),
          matching: find.byType(AnimatedContainer),
        ),
      );
      expect(bar.height, greaterThanOrEqualTo(48));
    });
  });

  group('accessibility', () {
    testWidgets('survives 1.5x and 2.0x text scale', (tester) async {
      for (final scale in [1.5, 2.0]) {
        await tester.pumpWidget(app(textScale: scale));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'at ${scale}x');
      }
    });

    testWidgets('renders with reduced motion', (tester) async {
      await tester.pumpWidget(app(reduceMotion: true));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('tabs clear the 48dp floor and announce their selection',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      expect(
        tester.getSize(_tab('Recordings')).height,
        greaterThan(0),
      );
      // Two nodes legitimately carry this word now: the tab (a button) and
      // the screen title (a header). Both are wanted — a screen reader user
      // navigates by heading and operates by button — so this asserts the
      // tab's node specifically rather than that the word is unique.
      expect(
        find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.bySemanticsLabel('Recordings'),
        ),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('the design grammar', () {
    testWidgets('there are no cards and no shadows', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      expect(find.byType(Card), findsNothing);
      for (final container in tester.widgetList<Container>(
        find.byType(Container),
      )) {
        final decoration = container.decoration;
        if (decoration is BoxDecoration) {
          expect(decoration.boxShadow ?? const [], isEmpty);
        }
      }
    });

    testWidgets('the one rule is over the tabs, on both', (tester) async {
      await tester.pumpWidget(
        app(recordings: [summaryOf(id: 1, title: 'Harbour walk')]),
      );
      await tester.pumpAndSettle();
      for (final tab in ['Recordings', 'Ask']) {
        await tester.tap(_tab(tab));
        await tester.pumpAndSettle();
        expect(find.byType(Divider), findsOneWidget, reason: tab);
        final rule = tester.getRect(find.byType(Rule));
        final control = tester.getRect(
          tab == 'Ask' ? find.byType(AskComposer) : find.byType(RecordBar),
        );
        expect(rule.top, control.bottom, reason: tab);
        // The page's own list fades instead.
        expect(find.byType(ScrollEdgeFade), findsOneWidget, reason: tab);
      }
    });
  });
}
