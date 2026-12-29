/// The recording screen.
///
/// It had no widget test, which made it the one hole in the accessibility gate
/// (`docs/eng/07-testing.md` §5) — and it is the screen with the most states
/// and the least room, so it is the one most likely to clip at 1.5x.
///
/// It is also the only screen carrying `signal`, and the only one where a
/// wrong label is a consent problem rather than a cosmetic one: someone has to
/// be able to tell, without looking, whether the microphone is live.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/app/theme/tokens.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/capture/capture_session.dart';
import 'package:minute/features/capture/ui/level_meter.dart';
import 'package:minute/features/capture/ui/recording_screen.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/ui/minute_detail_screen.dart';
import 'package:minute/shared/widgets/utterance_strip.dart';

import '../../support/detail_screen.dart';
import '../../support/summaries.dart';

class _StubController extends CaptureController {
  _StubController(this._state);

  final RecordUiState _state;
  int discards = 0;

  /// What Stop hands back, once it is told to.
  final Completer<Recording?> stopped = Completer<Recording?>();

  @override
  Future<Recording?> stop() async {
    moveTo(
      const RecordCapturing(
        CaptureState(
          status: CaptureStatus.finishing,
          recordingId: 1,
          elapsed: Duration(minutes: 4, seconds: 40),
        ),
      ),
    );
    final recording = await stopped.future;
    // The controller is done before the screen hears what was saved.
    state = const RecordIdle();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return recording;
  }

  @override
  RecordUiState build() => _state;

  @override
  Future<void> discard() async {
    discards++;
    state = const RecordIdle();
  }

  void moveTo(RecordUiState next) => state = next;
}

const String _comesLive = 'The transcript appears here as people speak.';

/// Not `pumpAndSettle`: the level meter never settles.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  Widget app(
    RecordUiState state, {
    double textScale = 1,
    bool reduceMotion = false,
    List<TranscriptSegment> segments = const [],
  }) => ProviderScope(
    overrides: [
      captureControllerProvider.overrideWith(() => _StubController(state)),
      segmentsProvider.overrideWith((ref, id) => Stream.value(segments)),
    ],
    child: MediaQuery(
      data: MediaQueryData(
        textScaler: TextScaler.linear(textScale),
        disableAnimations: reduceMotion,
      ),
      child: MaterialApp(
        theme: MinuteTheme.light(),
        home: const RecordingScreen(),
      ),
    ),
  );

  RecordUiState capturing(
    CaptureStatus status, {
    Duration elapsed = const Duration(seconds: 42),
    bool heardAnything = true,
    String? interruptionReason,
    CaptureMode mode = CaptureMode.live,
  }) => RecordCapturing(
    CaptureState(
      status: status,
      mode: mode,
      recordingId: 1,
      elapsed: elapsed,
      heardAnything: heardAnything,
      interruptionReason: interruptionReason,
    ),
  );

  group('the states say which one they are', () {
    testWidgets('starting is a label, never a spinner', (tester) async {
      // The UI is already the recording UI between the tap and the first
      // buffer; a spinner there reads as "nothing is happening yet".
      await tester.pumpWidget(app(capturing(CaptureStatus.starting)));
      await tester.pump();

      expect(find.text('STARTING'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('recording says so', (tester) async {
      await tester.pumpWidget(app(capturing(CaptureStatus.recording)));
      await tester.pump();
      expect(find.text('RECORDING'), findsOneWidget);
    });

    testWidgets('paused is distinguishable from interrupted', (tester) async {
      // Different events with different meanings: one the user chose, one
      // took the microphone from them.
      await tester.pumpWidget(app(capturing(CaptureStatus.paused)));
      await tester.pump();
      expect(find.text('PAUSED'), findsOneWidget);
      expect(find.text('Resume'), findsOneWidget);
    });

    testWidgets('an interruption is explained and needs a decision',
        (tester) async {
      // Never auto-resume. A recorder that silently restarts after a phone
      // call is a privacy incident.
      await tester.pumpWidget(
        app(
          capturing(
            CaptureStatus.interrupted,
            interruptionReason: 'a phone call took the microphone',
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('phone call'), findsOneWidget);
      expect(find.text('Resume'), findsOneWidget);
    });

    testWidgets('nothing heard yet is stated rather than left blank',
        (tester) async {
      await tester.pumpWidget(
        app(capturing(CaptureStatus.recording, heardAnything: false)),
      );
      await tester.pump();
      expect(find.text(_comesLive), findsOneWidget);
    });
  });

  group('deferred capture says it is deferred', () {
    // A mode that produces no transcript until you stop must say so, or the
    // screen it leaves behind is indistinguishable from a broken recogniser —
    // a live status line above a transcript pane that stays empty for an hour.
    testWidgets('once, under a chip that says only the state', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        app(capturing(CaptureStatus.recording, mode: CaptureMode.deferred)),
      );
      await tester.pump();

      expect(find.text('RECORDING'), findsOneWidget);
      expect(
        find.textContaining(RegExp('transcri', caseSensitive: false)),
        findsOneWidget,
      );
      expect(
        find.text(
          'The transcript is written after you stop. You chose this in '
          'Settings.',
        ),
        findsOneWidget,
      );
      // Heard as well as seen, and as often.
      expect(
        find.bySemanticsLabel(RegExp('recording', caseSensitive: false)),
        findsAtLeast(1),
      );
      expect(
        find.bySemanticsLabel(RegExp('after you stop')),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('the transcript pane does not promise words that will not '
        'come', (tester) async {
      // That words appear as people speak is the specific lie to avoid: in this
      // mode it would stand there for the entire recording.
      await tester.pumpWidget(
        app(
          capturing(
            CaptureStatus.recording,
            heardAnything: false,
            mode: CaptureMode.deferred,
          ),
        ),
      );
      await tester.pump();

      expect(find.text(_comesLive), findsNothing);
      expect(find.textContaining('after you stop'), findsOneWidget);
    });

    testWidgets('a live recording is unaffected', (tester) async {
      await tester.pumpWidget(
        app(capturing(CaptureStatus.recording, heardAnything: false)),
      );
      await tester.pump();

      expect(find.text('RECORDING'), findsOneWidget);
      expect(find.text(_comesLive), findsOneWidget);
    });
  });

  group('when the transcript comes', () {
    const memory =
        "The transcript is written after you stop. There wasn't enough free "
        'memory for the speech model.';
    const chosen =
        'The transcript is written after you stop. You chose this in Settings.';
    const afterResume = 'The transcript appears here after you resume.';

    test('is said for each state, and never says the state again', () {
      const live = {
        CaptureStatus.starting: _comesLive,
        CaptureStatus.recording: _comesLive,
        CaptureStatus.paused: afterResume,
        CaptureStatus.interrupted: afterResume,
      };
      const deferred = {
        CaptureStatus.starting,
        CaptureStatus.recording,
        CaptureStatus.paused,
        CaptureStatus.interrupted,
        CaptureStatus.finishing,
      };
      for (final status in CaptureStatus.values) {
        expect(
          transcriptNote(CaptureState(status: status)),
          live[status],
          reason: 'live, ${status.name}',
        );
        for (final (forMemory, note) in [(false, chosen), (true, memory)]) {
          expect(
            transcriptNote(
              CaptureState(
                status: status,
                mode: CaptureMode.deferred,
                deferredForMemory: forMemory,
              ),
            ),
            deferred.contains(status) ? note : isNull,
            reason: 'deferred, ${status.name}, for memory: $forMemory',
          );
        }
      }
    });
  });

  group('elapsed time', () {
    testWidgets('a long recording renders as hours', (tester) async {
      // 1:51:04 — the edge case the fixtures were built around.
      await tester.pumpWidget(
        app(
          capturing(
            CaptureStatus.recording,
            elapsed: const Duration(hours: 1, minutes: 51, seconds: 4),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('1:51:04'), findsOneWidget);
    });

    testWidgets('is announced as a sentence, not as digits', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(app(capturing(CaptureStatus.recording)));
      await tester.pump();

      expect(find.bySemanticsLabel(RegExp('Elapsed')), findsOneWidget);
      handle.dispose();
    });
  });

  group('accessibility', () {
    testWidgets('survives 1.5x and 2.0x text scale in every state',
        (tester) async {
      // The gate. This screen has the least room and the most states, so it
      // is where a fixed height would clip first.
      for (final scale in [1.5, 2.0]) {
        for (final status in [
          CaptureStatus.starting,
          CaptureStatus.recording,
          CaptureStatus.paused,
          CaptureStatus.interrupted,
          CaptureStatus.finishing,
        ]) {
          await tester.pumpWidget(
            app(
              capturing(
                status,
                elapsed: const Duration(hours: 1, minutes: 51, seconds: 4),
                interruptionReason: 'a phone call took the microphone',
              ),
              textScale: scale,
            ),
          );
          await tester.pump();
          expect(
            tester.takeException(),
            isNull,
            reason: '$status at ${scale}x',
          );
        }
      }
    });

    testWidgets('renders with reduced motion', (tester) async {
      // The level trace stops and becomes a static label; haptics still fire.
      await tester.pumpWidget(
        app(capturing(CaptureStatus.recording), reduceMotion: true),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('every control clears the 48dp floor', (tester) async {
      await tester.pumpWidget(app(capturing(CaptureStatus.recording)));
      await tester.pump();

      for (final label in ['Pause', 'Stop and save']) {
        final size = tester.getSize(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(ConstrainedBox),
          ).first,
        );
        expect(size.height, greaterThanOrEqualTo(48), reason: label);
      }
    });
  });

  /// Opened from somewhere, as it is in the app, so it can close.
  Future<_StubController> open(
    WidgetTester tester, {
    CaptureStatus status = CaptureStatus.recording,
  }) async {
    final controller = _StubController(
      capturing(status, elapsed: const Duration(minutes: 4, seconds: 40)),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          captureControllerProvider.overrideWith(() => controller),
          segmentsProvider.overrideWith((ref, id) => Stream.value(const [])),
          ...detailOverrides,
        ],
        child: MaterialApp(
          theme: MinuteTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const RecordingScreen(),
                ),
              ),
              child: const Text('the archive'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('the archive'));
    await _settle(tester);
    return controller;
  }

  group('Stop and save', () {
    final saved = summaryOf(
      id: 7,
      state: RecordingLifecycle.transcribing,
    ).recording;

    testWidgets('puts the recording in its place, and Back is where it was '
        'pressed from', (tester) async {
      final controller = await open(tester);
      await tester.tap(find.text('Stop and save'));
      await _settle(tester);
      expect(find.text('SAVING'), findsOneWidget);

      controller.stopped.complete(saved);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 60));
      expect(
        find.text('04:40', skipOffstage: false),
        findsOneWidget,
        reason: 'it leaves as it was, not with the clock back at 00:00',
      );
      await _settle(tester);

      expect(find.byType(RecordingScreen), findsNothing);
      final detail = tester.widget<MinuteDetailScreen>(
        find.byType(MinuteDetailScreen),
      );
      expect(detail.recording.id, 7);
      expect(detail.initialView, isNull, reason: 'the default view decides');

      await tester.pageBack();
      await _settle(tester);
      expect(find.text('the archive'), findsOneWidget);
      expect(find.byType(RecordingScreen), findsNothing);
    });

    testWidgets('one that could not be saved closes, and shows nothing', (
      tester,
    ) async {
      final controller = await open(tester);
      await tester.tap(find.text('Stop and save'));
      await tester.pump();
      controller.stopped.complete(null);
      await _settle(tester);

      expect(find.byType(MinuteDetailScreen), findsNothing);
      expect(find.byType(RecordingScreen), findsNothing);
      expect(find.text('the archive'), findsOneWidget);
    });

    testWidgets('somebody who left while it was saving stays where they are', (
      tester,
    ) async {
      final controller = await open(tester);
      await tester.tap(find.text('Stop and save'));
      await tester.pump();
      expect(find.text('SAVING'), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await _settle(tester);
      controller.stopped.complete(saved);
      await _settle(tester);

      expect(find.byType(MinuteDetailScreen), findsNothing);
      expect(find.text('the archive'), findsOneWidget);
    });

    testWidgets('a recording that ends by itself only closes', (tester) async {
      final controller = await open(tester);
      controller.moveTo(const RecordIdle());
      await _settle(tester);
      expect(find.byType(MinuteDetailScreen), findsNothing);
      expect(find.text('the archive'), findsOneWidget);
    });
  });

  group('hiding', () {
    testWidgets('says what becomes of the recording', (tester) async {
      for (final (status, says) in [
        (CaptureStatus.recording, 'Hide — recording continues'),
        (CaptureStatus.paused, 'Hide — recording stays paused'),
        (CaptureStatus.interrupted, 'Hide — recording stays paused'),
        (CaptureStatus.finishing, 'Hide'),
      ]) {
        await tester.pumpWidget(app(capturing(status)));
        await tester.pump();
        expect(find.byTooltip(says), findsOneWidget, reason: status.name);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('is nowhere near throwing it away', (tester) async {
      final controller = await open(tester);
      final hide = find.byTooltip('Hide — recording continues');
      expect(tester.getSize(hide).shortestSide, greaterThanOrEqualTo(48));
      final screen = tester.getSize(find.byType(RecordingScreen)).width;
      expect(tester.getRect(hide).right, lessThan(screen / 4));
      expect(
        tester.getRect(find.byTooltip('Discard recording')).left,
        greaterThan(screen * 3 / 4),
      );

      await tester.tap(hide);
      await _settle(tester);
      expect(find.byType(RecordingScreen), findsNothing);
      expect(find.text('the archive'), findsOneWidget);
      expect(controller.discards, 0);
    });
  });

  group('discarding', () {
    final discard = find.byTooltip('Discard recording');

    testWidgets('asks first, and Keep goes on recording', (tester) async {
      final controller = await open(tester);
      expect(tester.getSize(discard).shortestSide, greaterThanOrEqualTo(48));
      await tester.tap(discard);
      await _settle(tester);

      expect(find.text('Discard this 4 min recording?'), findsOneWidget);
      expect(find.text('Nothing from it is kept.'), findsOneWidget);
      expect(find.text('RECORDING'), findsOneWidget, reason: 'not paused');

      await tester.tap(find.text('Keep recording'));
      await _settle(tester);
      expect(controller.discards, 0);
      expect(find.byType(RecordingScreen), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('Discard discards, and closes without a word', (tester) async {
      final controller = await open(tester, status: CaptureStatus.paused);
      await tester.tap(discard);
      await _settle(tester);
      await tester.tap(find.text('Discard'));
      await _settle(tester);

      expect(controller.discards, 1);
      expect(find.byType(RecordingScreen), findsNothing);
      expect(find.byType(MinuteDetailScreen), findsNothing);
      expect(find.text('the archive'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a recording that ends by itself takes the question with it', (
      tester,
    ) async {
      final controller = await open(tester);
      await tester.tap(discard);
      await _settle(tester);
      controller.moveTo(const RecordIdle());
      await _settle(tester);

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(RecordingScreen), findsNothing);
      expect(find.text('the archive'), findsOneWidget);
      expect(controller.discards, 0);
    });

    testWidgets('is not offered before there is one, or once it is saving', (
      tester,
    ) async {
      for (final status in [CaptureStatus.starting, CaptureStatus.finishing]) {
        await open(tester, status: status);
        await tester.tap(discard);
        await _settle(tester);
        expect(find.byType(AlertDialog), findsNothing, reason: '$status');
        await tester.pumpWidget(const SizedBox());
      }
    });

    test('the question says how much, in words that make a sentence', () {
      for (final (elapsed, question) in const [
        (Duration.zero, 'Discard this 1 second recording?'),
        (Duration(seconds: 12), 'Discard this 12 second recording?'),
        (Duration(minutes: 4, seconds: 59), 'Discard this 4 min recording?'),
        (Duration(minutes: 74), 'Discard this 1 h 14 min recording?'),
      ]) {
        expect(discardQuestion(elapsed), question);
      }
    });
  });

  group('the layout', () {
    testWidgets('what is drawn stops at the gutter on both sides', (
      tester,
    ) async {
      await tester.pumpWidget(app(capturing(CaptureStatus.recording)));
      await tester.pump();

      final page = tester.getRect(find.byType(Scaffold));
      for (final drawn in [LevelMeter, UtteranceStrip]) {
        final rect = tester.getRect(find.byType(drawn));
        expect(rect.left, MinuteSpace.gutter, reason: '$drawn');
        expect(page.right - rect.right, MinuteSpace.gutter, reason: '$drawn');
      }
    });

    testWidgets('a line has a short time, and the words of every line start '
        'together', (tester) async {
      TranscriptSegment line(int idx, Duration start, String text) =>
          TranscriptSegment(
            id: idx,
            recordingId: 1,
            idx: idx,
            start: start,
            end: start + const Duration(seconds: 3),
            text: text,
            cleanedText: null,
            confidence: null,
            isGap: false,
            source: SegmentSource.streaming,
            speakerId: null,
          );
      await tester.pumpWidget(
        app(
          capturing(CaptureStatus.recording),
          segments: [
            line(0, const Duration(seconds: 4), 'the first'),
            line(1, const Duration(minutes: 12, seconds: 5), 'the last'),
          ],
        ),
      );
      await _settle(tester);

      expect(find.text('0:04'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('the first')).dx,
        tester.getTopLeft(find.text('the last')).dx,
      );
    });
  });

  group('the design grammar', () {
    testWidgets('there are no cards and no shadows', (tester) async {
      await tester.pumpWidget(app(capturing(CaptureStatus.recording)));
      await tester.pump();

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
  });
}
