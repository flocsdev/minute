import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/app/theme/tokens.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/features/agent/ask_examples.dart';
import 'package:minute/features/agent/ask_threads.dart';
import 'package:minute/features/agent/ui/ask_composer.dart';
import 'package:minute/features/agent/ui/ask_controller.dart';
import 'package:minute/features/agent/ui/ask_header.dart';
import 'package:minute/features/agent/ui/ask_screen.dart';
import 'package:minute/features/agent/ui/ask_thread_row.dart';
import 'package:minute/features/index/ui/index_entry_screen.dart';
import 'package:minute/features/library/minute_status.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/ui/detail_sections.dart';
import 'package:minute/features/library/ui/minute_detail_screen.dart';
import 'package:minute/shared/formatters.dart';
import 'package:minute/shared/motion.dart';
import 'package:minute/shared/widgets/readings.dart';
import 'package:minute/shared/widgets/scroll_edge_fade.dart';
import 'package:minute/shared/widgets/surfaces.dart';

import '../../fixtures/mock_minutes.dart';
import '../../support/ask.dart';
import '../../support/detail_screen.dart';
import '../../support/index.dart';
import '../../support/readings.dart';
import '../../support/summaries.dart';

/// The Ask screen's state matrix.
///
/// Providers are overridden rather than driven through a real loop: the loop's
/// behaviour is `agent_loop_test.dart`'s job, and a widget test that also ran an
/// agent would be slow and would fail for two unrelated reasons at once.
void main() {
  Widget app({
    AskState? state,
    String answer = '',
    List<RecordingSummary> recordings = const [],
    List<AskThreadSummary> threads = const [],
    LlmReadiness readiness = LlmReadiness.unsupportedDevice,
    _FakeThreads? store,
    _FixedAskController? controller,
    double textScale = 1,
    bool reduceMotion = false,
  }) => ProviderScope(
    overrides: [
      ...detailOverrides,
      recordingsProvider.overrideWith((ref) => Stream.value(recordings)),
      askReadinessProvider.overrideWithValue(readiness),
      askThreadRepositoryProvider.overrideWithValue(
        store ?? _FakeThreads(threads),
      ),
      segmentsProvider.overrideWith((ref, id) => Stream.value(_segments)),
      utteranceBoundsProvider.overrideWith((ref, id) => Stream.value(const [])),
      ...indexOverrides(entries: [_maya]),
      indexEntryDetailProvider.overrideWith((ref, id) => const Stream.empty()),
      ...archiveOverrides(
        recordings: [_kitchen.recording],
        entries: [_maya],
        notes: [_summary],
        segments: _segments,
      ),
      if (controller != null || state != null)
        askControllerProvider.overrideWith(
          () =>
              controller ??
              _FixedAskController(state ?? const AskIdle(), answer),
        ),
    ],
    child: MediaQuery(
      data: MediaQueryData(
        textScaler: TextScaler.linear(textScale),
        disableAnimations: reduceMotion,
      ),
      child: MaterialApp(theme: MinuteTheme.light(), home: const AskScreen()),
    ),
  );

  AskAnswered answered({String? notice, List<TrailEntry> trail = const []}) =>
      AskAnswered(
        question: 'When does it have to be ordered?',
        trail: trail,
        answeredAt: DateTime.now(),
        notice: notice,
      );

  Finder send() => find.byTooltip('Send');
  bool canSend(WidgetTester tester) =>
      tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byIcon(Icons.arrow_upward),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed !=
      null;

  group('empty', () {
    testWidgets('a first-run archive says so rather than faking examples',
        (tester) async {
      // There is nothing an example could be answered from on day one. Offering
      // one would be the one dishonest thing on a screen whose whole job is
      // honesty.
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      expect(find.textContaining('Record a conversation'), findsOneWidget);
      // An online route may be on, and this screen does not say which is.
      expect(find.textContaining('uploaded'), findsNothing);
      expect(find.text('TRY ASKING'), findsNothing);
    });

    testWidgets('a populated archive offers questions it can answer',
        (tester) async {
      await tester.pumpWidget(app(recordings: mockMinutes));
      await tester.pumpAndSettle();

      expect(find.text('TRY ASKING'), findsOneWidget);
      for (final example in askExamples) {
        expect(find.text(example), findsOneWidget);
      }
      expect(find.textContaining('Record a conversation'), findsNothing);
    });

    testWidgets('an example goes into the field, and is not sent',
        (tester) async {
      final controller = _FixedAskController(const AskIdle());
      await tester.pumpWidget(
        app(recordings: mockMinutes, controller: controller),
      );
      await tester.pumpAndSettle();
      expect(canSend(tester), isFalse);

      await tester.tap(find.text(askExamples.last));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller?.text, askExamples.last);
      expect(field.focusNode?.hasFocus, isTrue);
      expect(controller.asked, isEmpty);
      expect(canSend(tester), isTrue);
    });

    test('examples are for an archive with something in it, and few questions',
        () {
      expect(offersExamples(recordings: 0, threads: 0), isFalse);
      expect(offersExamples(recordings: 1, threads: 0), isTrue);
      expect(offersExamples(recordings: 9, threads: 2), isTrue);
      expect(offersExamples(recordings: 9, threads: 3), isFalse);
    });
  });

  group('working', () {
    testWidgets('says what it is at, and shows no spinner', (tester) async {
      // On a local model the first step can be 10–20 s away. A spinner here
      // would be the one generic-AI tell this app has avoided everywhere else.
      await tester.pumpWidget(
        app(
          state: const AskWorking(question: 'When does the audit close?', trail: []),
          reduceMotion: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Getting ready…'), findsOneWidget);
      expect(find.byType(JobMeter), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('When does the audit close?'), findsOneWidget);
    });

    testWidgets('a status is said in words', (tester) async {
      await tester.pumpWidget(
        app(
          state: const AskWorking(
            question: 'q',
            trail: [],
            status: 'Synthesizing answer…',
          ),
          reduceMotion: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Writing the answer…'), findsOneWidget);
      expect(find.textContaining('ynthesizing'), findsNothing);
    });

    testWidgets('one line for the step it is on, and no tool or file in it',
        (tester) async {
      await tester.pumpWidget(
        app(
          state: AskWorking(
            question: 'q',
            trail: [
              TrailEntry(id: '1', summary: 'search "audit"', output: '3 results'),
              TrailEntry(id: '2', summary: 'read_file "/$_kitchenPath"'),
            ],
          ),
          reduceMotion: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reading Kitchen renovation…'), findsOneWidget);
      expect(find.textContaining('audit'), findsNothing);
      expect(find.textContaining('read_file'), findsNothing);
      expect(find.textContaining('.md'), findsNothing);
    });

    testWidgets('the step line is announced', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        app(
          state: const AskWorking(question: 'q', trail: []),
          reduceMotion: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.bySemanticsLabel('Getting ready…')),
        isSemantics(isLiveRegion: true),
      );
      handle.dispose();
    });
  });

  group('answered', () {
    testWidgets('is tagged, and says who wrote it and when', (tester) async {
      await tester.pumpWidget(app(state: answered(), answer: 'By Friday.'));
      await tester.pumpAndSettle();

      expect(find.text('ANSWER'), findsOneWidget);
      expect(find.text('By Friday.'), findsOneWidget);
      final foot = tester.widget<Readings>(find.byType(Readings));
      expect(foot.parts.first, 'Written on this device');
      expect(foot.parts.last, matches(RegExp(r'^\d\d:\d\d$')));
      expect(find.text('SOURCES'), findsNothing);
    });

    for (final reduced in [false, true]) {
      testWidgets('the steps fold into one line, and open into words'
          '${reduced ? ', with reduced motion' : ''}',
          (tester) async {
        // They must be *there*: whoever asked needs to be able to check how an
        // answer was reached.
        await tester.pumpWidget(
          app(
            state: answered(
              trail: [
                TrailEntry(id: '1', summary: 'search "audit"', output: '3 results'),
                TrailEntry(
                  id: '2',
                  summary: 'read_file "/$_kitchenPath"',
                  output: '9 lines',
                ),
                TrailEntry(
                  id: '3',
                  summary: 'search "oak"',
                  output: 'It broke.',
                  isError: true,
                ),
              ],
            ),
            answer: 'By Friday.',
            reduceMotion: reduced,
          ),
        );
        await tester.pumpAndSettle();

        final line = find.text('Looked in 1 recording');
        expect(line, findsOneWidget);
        expect(find.text('Searched for “audit”'), findsNothing);
        await tester.tap(line);
        await tester.pumpAndSettle();
        expect(find.text('Searched for “audit”'), findsOneWidget);
        expect(find.text('Read Kitchen renovation'), findsOneWidget);
        expect(find.text("Couldn't search for “oak”"), findsOneWidget);
      });
    }

    testWidgets('a path becomes a number, and a row that says what it is',
        (tester) async {
      await tester.pumpWidget(
        app(
          state: answered(),
          answer:
              'By Friday ($_kitchenPath:7). It is oak ($_kitchenPath:4).\n\n'
              '$_kitchenPath:7',
        ),
      );
      await tester.pumpAndSettle();

      expect(
        // As it is seen: read aloud, a number says what it stands for.
        find.byWidgetPredicate(
          (w) =>
              w is RichText &&
              w.text.toPlainText(includeSemanticsLabels: false) ==
                  'By Friday [1]. It is oak [2].',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('.md', findRichText: true), findsNothing);
      expect(find.text('SOURCES'), findsOneWidget);
      expect(find.text('Kitchen renovation'), findsNWidgets(2));
      final day = formatDay(_kitchen.recording.startedAt);
      expect(findReadings([day, '5:52']), findsOneWidget);
      expect(findReadings([day, 'summary']), findsOneWidget);
    });

    testWidgets('a source opens the recording at what was said',
        (tester) async {
      await tester.pumpWidget(
        app(state: answered(), answer: 'By Friday ($_kitchenPath:7).'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kitchen renovation'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      final page = tester.widget<MinuteDetailScreen>(
        find.byType(MinuteDetailScreen),
      );
      expect(page.recording.id, _kitchen.recording.id);
      expect(page.focusSegmentId, 12);
    });

    testWidgets('and on its summary, for a line of the summary',
        (tester) async {
      await tester.pumpWidget(
        app(state: answered(), answer: 'It is oak ($_kitchenPath:4).'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kitchen renovation'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      final page = tester.widget<MinuteDetailScreen>(
        find.byType(MinuteDetailScreen),
      );
      expect(page.focusSegmentId, isNull);
      expect(page.initialView, DetailView.summary);
    });

    testWidgets('a number in the text does the same', (tester) async {
      await tester.pumpWidget(
        app(state: answered(), answer: 'Friday ($_kitchenPath:7).'),
      );
      await tester.pumpAndSettle();
      await tester.tapOnText(find.textRange.ofSubstring('[1]').first);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(
        tester
            .widget<MinuteDetailScreen>(find.byType(MinuteDetailScreen))
            .focusSegmentId,
        12,
      );
    });

    testWidgets('a person opens their page', (tester) async {
      await tester.pumpWidget(
        app(
          state: answered(),
          answer: 'Ask Maya (wiki/people/${_maya.slug}.md).',
        ),
      );
      await tester.pumpAndSettle();
      expect(findReadings(['person']), findsOneWidget);
      await tester.tap(find.text(_maya.canonicalName));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester.widget<IndexEntryScreen>(find.byType(IndexEntryScreen)).entryId,
        _maya.id,
      );
    });

    testWidgets('one that is gone says so, and leads nowhere', (tester) async {
      await tester.pumpWidget(
        app(
          state: answered(),
          answer: 'By Friday (recordings/2026-07-01/gone.md:3).',
        ),
      );
      await tester.pumpAndSettle();

      final row = find.text('A recording that is no longer here');
      expect(row, findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsNothing);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byType(AskScreen), findsOneWidget);
      expect(find.byType(MinuteDetailScreen), findsNothing);
    });

    for (final reduced in [false, true]) {
      testWidgets('four sources, and the rest on demand'
          '${reduced ? ', with reduced motion' : ''}', (tester) async {
        await tester.pumpWidget(
          app(
            state: answered(),
            answer: [
              for (var i = 1; i < 7; i++) 'It is $i (recordings/2026-07-0$i/a.md).',
            ].join(' '),
            reduceMotion: reduced,
          ),
        );
        await tester.pumpAndSettle();
        final rows = find.text('A recording that is no longer here');
        expect(rows, findsNWidgets(4));

        await tester.ensureVisible(find.text('+ 2 more'));
        await tester.tap(find.text('+ 2 more'));
        await tester.pumpAndSettle();
        expect(rows, findsNWidgets(6));
        expect(find.textContaining(' more'), findsNothing);
      });
    }

    testWidgets('copying an answer gives numbers and no paths', (tester) async {
      await tester.pumpWidget(
        app(
          state: answered(),
          answer:
              'By Friday ($_kitchenPath:7).\n\nIt is oak ($_kitchenPath:4).'
              '\n\n$_kitchenPath:7',
        ),
      );
      await tester.pumpAndSettle();

      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      tester
          .state<SelectableRegionState>(find.byType(SelectableRegion))
          .selectAll();
      await tester.pump();
      Actions.invoke(
        tester.element(find.textContaining('By Friday', findRichText: true)),
        CopySelectionTextIntent.copy,
      );
      await tester.pumpAndSettle();
      expect(copied, 'By Friday [1].\n\nIt is oak [2].');
    });

    testWidgets('a notice sits alongside the answer, not instead of it',
        (tester) async {
      await tester.pumpWidget(
        app(
          state: answered(notice: 'Stopped after 15 steps'),
          answer: 'By Friday.',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('It ran out of steps'), findsOneWidget);
      expect(find.text('By Friday.'), findsOneWidget);
    });

    testWidgets('stopped before a word was written offers to ask again',
        (tester) async {
      final controller = _FixedAskController(answered(notice: 'Stopped'));
      await tester.pumpWidget(app(controller: controller));
      await tester.pumpAndSettle();

      expect(find.text('STOPPED'), findsOneWidget);
      expect(find.text('ANSWER'), findsNothing);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(controller.asked, ['When does it have to be ordered?']);
    });
  });

  group('unavailable and failed', () {
    testWidgets('a 4 GB device is offered the one route that works', (
      tester,
    ) async {
      await tester.pumpWidget(app(state: const AskUnavailable()));
      await tester.pumpAndSettle();

      expect(find.textContaining('6 GB'), findsOneWidget);
      expect(find.textContaining('keyword'), findsNothing);
      expect(find.textContaining('Anthropic'), findsOneWidget);
      expect(find.text('Open Settings'), findsOneWidget);
    });

    testWidgets('each cause has its own words and its own way on',
        (tester) async {
      for (final (readiness, tag, action) in const [
        (
          LlmReadiness.notDownloaded,
          'MODEL NOT DOWNLOADED',
          'Download a model',
        ),
        (LlmReadiness.unsupportedModel, 'MODEL NOT SUPPORTED', 'Choose a model'),
        (LlmReadiness.checking, 'GETTING READY', null),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          app(
            state: const AskUnavailable(),
            readiness: readiness,
            recordings: mockMinutes,
            threads: _threads,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(tag), findsOneWidget);
        expect(find.textContaining('6 GB'), findsNothing);
        if (action != null) expect(find.text(action), findsOneWidget);
        // What was answered before can still be read, and nothing is offered
        // that cannot be asked.
        expect(find.text(_threads.first.title), findsOneWidget);
        expect(find.text('TRY ASKING'), findsNothing);
      }
    });

    testWidgets('a cause with no action keeps its distance from the history',
        (tester) async {
      await tester.pumpWidget(
        app(
          state: const AskUnavailable(),
          readiness: LlmReadiness.checking,
          threads: _threads,
        ),
      );
      await tester.pumpAndSettle();
      double top(DateTime day) => tester
          .getTopLeft(find.text(formatDay(day).toUpperCase()))
          .dy;
      final row = tester.getBottomLeft(find.byType(KeptThreadRow).first).dy;
      final said = tester
          .getBottomLeft(find.text('Send your question again in a moment.'))
          .dy;
      expect(
        top(_threads.first.updatedAt) - said,
        top(_threads.last.updatedAt) - row + MinuteSpace.lg,
      );
    });

    testWidgets('a question nothing here can answer goes back into the field',
        (tester) async {
      final controller = _FixedAskController(const AskIdle());
      await tester.pumpWidget(app(controller: controller));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'When is it?');
      await tester.pump();
      await tester.tap(send());
      controller.show(const AskWorking(question: 'When is it?', trail: []));
      await tester.pump();
      controller.show(const AskUnavailable());
      await tester.pumpAndSettle();

      expect(controller.asked, ['When is it?']);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'When is it?',
      );
    });

    testWidgets('a history that cannot be read is said to be there',
        (tester) async {
      await tester.pumpWidget(app(store: _UnreadThreads()));
      await tester.pumpAndSettle();
      expect(find.text("COULDN'T READ"), findsOneWidget);
      expect(find.textContaining('Record a conversation'), findsNothing);
    });

    testWidgets('a failure keeps the question on screen', (tester) async {
      await tester.pumpWidget(
        app(
          state: const AskFailed(
            question: 'When does the audit close?',
            message: 'The model failed.',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('When does the audit close?'), findsOneWidget);
      expect(find.text('The model failed.'), findsOneWidget);
    });

    testWidgets('a failure offers to ask again', (tester) async {
      // The composer clears on send and a failed question is not kept, so
      // this is the only way back to it without retyping.
      final controller = _FixedAskController(
        const AskFailed(
          question: 'When does the audit close?',
          message: 'The model failed.',
        ),
      );
      await tester.pumpWidget(app(controller: controller));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Try again'));
      expect(controller.asked, ['When does the audit close?']);
    });
  });

  group('the composer', () {
    testWidgets('offers Send when idle, once there is something to send',
        (tester) async {
      final controller = _FixedAskController(const AskIdle());
      await tester.pumpWidget(app(controller: controller));
      await tester.pumpAndSettle();
      expect(send(), findsOneWidget);
      expect(find.byTooltip('Stop'), findsNothing);
      expect(canSend(tester), isFalse);

      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      expect(canSend(tester), isFalse);

      await tester.enterText(find.byType(TextField), 'When is it?');
      await tester.pump();
      expect(canSend(tester), isTrue);
      await tester.tap(send());
      await tester.pump();
      expect(controller.asked, ['When is it?']);
      expect(canSend(tester), isFalse);
    });

    testWidgets('offers Stop while generating', (tester) async {
      // A separate pump rather than a re-pump: swapping the override on a
      // mounted ProviderScope reuses the element tree and keeps the old
      // notifier, so the state never changes and the test passes for the wrong
      // reason.
      final controller = _FixedAskController(
        const AskAnswering(question: 'q', trail: []),
      );
      await tester.pumpWidget(app(controller: controller, reduceMotion: true));
      await tester.pumpAndSettle();
      expect(send(), findsNothing);
      await tester.tap(find.byTooltip('Stop'));
      expect(controller.stops, 1);
    });

    testWidgets('the keyboard cannot send while an answer is being written',
        (tester) async {
      final controller = _FixedAskController(
        const AskAnswering(question: 'q', trail: []),
      );
      await tester.pumpWidget(app(controller: controller, reduceMotion: true));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'And then?');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      expect(controller.asked, isEmpty);
      expect(find.text('And then?'), findsOneWidget);
    });

    testWidgets('the send control is the only filled primary', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      expect(send(), findsOneWidget);
      expect(find.byType(ActionButton), findsNothing);
      final colors = MinuteTheme.colorsOf(tester.element(send()));
      final style = tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byIcon(Icons.arrow_upward),
              matching: find.byType(IconButton),
            ),
          )
          .style;
      expect(style?.backgroundColor?.resolve({}), colors.bright);
      expect(
        style?.backgroundColor?.resolve({WidgetState.disabled}),
        colors.ridge,
      );
    });
  });

  group('accessibility', () {
    testWidgets('survives 1.5x and 2.0x text scale', (tester) async {
      for (final scale in [1.5, 2.0]) {
        await tester.pumpWidget(
          app(
            textScale: scale,
            state: answered(),
            answer: 'By Friday ($_kitchenPath:7).',
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'at ${scale}x');
      }
    });

    testWidgets('renders with reduced motion', (tester) async {
      await tester.pumpWidget(app(reduceMotion: true));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the answer is not a live region while streaming',
        (tester) async {
      // A live region re-announcing on every token is unusable; the answer is
      // announced once on completion instead.
      await tester.pumpWidget(
        app(
          state: const AskAnswering(question: 'q', trail: []),
          answer: 'By Fri',
          reduceMotion: true,
        ),
      );
      await tester.pumpAndSettle();

      final live = find.byWidgetPredicate(
        (w) => w is Semantics && (w.properties.liveRegion ?? false),
      );
      expect(live, findsOneWidget, reason: 'the line that says what it is at');
      expect(
        find.descendant(of: live, matching: find.textContaining('By Fri')),
        findsNothing,
      );
    });

    testWidgets('it is announced once it is whole, without paths',
        (tester) async {
      final controller = _FixedAskController(
        const AskAnswering(question: 'q', trail: []),
        'By Friday ($_kitchenPath:7).',
      );
      await tester.pumpWidget(app(controller: controller, reduceMotion: true));
      await tester.pumpAndSettle();
      tester.takeAnnouncements();

      controller.show(answered());
      await tester.pumpAndSettle();
      final said = tester.takeAnnouncements().single.message;
      expect(said, contains('By Friday'));
      expect(said, isNot(contains('.md')));
    });

    testWidgets('what can be tapped clears the 48dp floor', (tester) async {
      await tester.pumpWidget(
        app(
          state: const AskAnswering(question: 'q', trail: []),
          reduceMotion: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(IconButton).last),
        const Size.square(48),
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        app(
          state: answered(
            trail: [TrailEntry(id: '1', summary: 'search "a"', output: 'x')],
          ),
          answer: 'By Friday ($_kitchenPath:7).',
        ),
      );
      await tester.pumpAndSettle();
      for (final label in ['Searched your recordings', 'Kitchen renovation']) {
        final target = find.ancestor(
          of: find.text(label),
          matching: find.byType(Pressable),
        );
        expect(
          tester.getSize(target.first).height,
          greaterThanOrEqualTo(48),
          reason: label,
        );
      }
    });
  });

  group('the design grammar', () {
    testWidgets('there are no cards and no shadows', (tester) async {
      await tester.pumpWidget(
        app(
          state: answered(
            trail: [TrailEntry(id: '1', summary: 'search', output: 'x')],
          ),
          answer: 'By Friday ($_kitchenPath:7).',
        ),
      );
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

    for (final (name, state) in [
      ('the history', null),
      ('an open thread', answered()),
    ]) {
      testWidgets('$name fades under the header and the field, with no rule at '
          'either', (tester) async {
        await tester.pumpWidget(app(state: state, answer: 'By Friday.'));
        await tester.pumpAndSettle();
        expect(find.byType(Divider), findsNothing);
        // From the one to the other, with nothing in between.
        final list = tester.getRect(find.byType(ScrollEdgeFade));
        expect(list.top, tester.getRect(find.byType(AskHeader)).bottom);
        expect(list.bottom, tester.getRect(find.byType(AskComposer)).top);
      });
    }
  });
  group('the history', () {
    testWidgets('three kept threads replace the suggestions', (tester) async {
      // Someone with that many came for one of them or for the composer.
      await tester.pumpWidget(
        app(recordings: mockMinutes, threads: _threads),
      );
      await tester.pumpAndSettle();
      expect(find.text('When does the vendor audit close?'), findsOneWidget);
      // Under the list, while there are two.
      expect(
        tester.getTopLeft(find.text('TRY ASKING')).dy,
        greaterThan(tester.getTopLeft(find.text(_threads.last.title)).dy),
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        app(recordings: mockMinutes, threads: [..._threads, _stopped]),
      );
      await tester.pumpAndSettle();
      expect(find.text('TRY ASKING'), findsNothing);
    });

    testWidgets('an answer that was stopped is tagged', (tester) async {
      await tester.pumpWidget(app(threads: [_stopped, ..._threads]));
      await tester.pumpAndSettle();
      expect(find.text('STOPPED'), findsOneWidget);
    });

    testWidgets('everything on a row starts on one edge', (tester) async {
      await tester.pumpWidget(app(threads: _threads));
      await tester.pumpAndSettle();
      for (final text in [
        find.text('Who owns the Q3 roadmap?'),
        find.text('Priya, since the June planning offsite.'),
        find.text('16:40'),
      ]) {
        expect(tester.getTopLeft(text).dx, MinuteSpace.gutter);
      }
    });

    testWidgets('a row shows the answer to its question and how many followed',
        (tester) async {
      await tester.pumpWidget(app(threads: _threads));
      await tester.pumpAndSettle();

      expect(find.textContaining('Ines and Bartholomew'), findsOneWidget);
      expect(find.text('3 questions'), findsOneWidget);
      // One is what a thread is, and says nothing.
      expect(find.text('1 question'), findsNothing);
    });

    testWidgets('a thread written partly off the phone says so on its row',
        (tester) async {
      await tester.pumpWidget(app(threads: _threads));
      await tester.pumpAndSettle();
      // One of the two threads went through the Anthropic API.
      expect(find.text('ANTHROPIC'), findsOneWidget);
    });

    testWidgets('the header is the name of the place, and its menu',
        (tester) async {
      await tester.pumpWidget(app(threads: _threads));
      await tester.pumpAndSettle();
      expect(find.textContaining('kept on this phone'), findsNothing);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Delete all threads'), findsOneWidget);
    });

    testWidgets('with nothing kept, the suggestions say questions will be',
        (tester) async {
      await tester.pumpWidget(app(recordings: mockMinutes));
      await tester.pumpAndSettle();
      expect(find.textContaining('kept here, on this phone'), findsOneWidget);
    });

    testWidgets('a swipe deletes, and the bar offers Undo by name',
        (tester) async {
      final store = _FakeThreads(_threads);
      await tester.pumpWidget(app(store: store));
      await tester.pumpAndSettle();

      await tester.drag(
        find.text('When does the vendor audit close?'),
        const Offset(-600, 0),
      );
      await tester.pumpAndSettle();

      expect(store.deleted, [1]);
      expect(find.text('When does the vendor audit close?'), findsNothing);
      expect(
        find.text('Deleted “When does the vendor audit close?”'),
        findsOneWidget,
      );

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(store.restored, [1]);
      expect(find.text('When does the vendor audit close?'), findsOneWidget);
    });

    testWidgets('delete is reachable without the swipe', (tester) async {
      // A swipe is an accelerator, never the only way. Screen-reader users get
      // the same act as a custom action on the row.
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(app(threads: _threads));
      await tester.pumpAndSettle();

      final node = tester.getSemantics(
        find.bySemanticsLabel(RegExp('^When does the vendor audit close')),
      );
      final labels = node.getSemanticsData().customSemanticsActionIds!.map(
        (id) => CustomSemanticsAction.getAction(id)!.label,
      );
      expect(labels, containsAll(['Delete', 'Rename']));
      handle.dispose();
    });

    testWidgets('a long-press opens the row sheet with Delete last',
        (tester) async {
      await tester.pumpWidget(app(threads: _threads));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('When does the vendor audit close?'));
      await tester.pumpAndSettle();

      final rename = tester.getTopLeft(find.text('Rename'));
      final delete = tester.getTopLeft(find.text('Delete'));
      expect(delete.dy, greaterThan(rename.dy));
    });

    testWidgets('rename from the row sheet', (tester) async {
      final store = _FakeThreads(_threads);
      await tester.pumpWidget(app(store: store));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Who owns the Q3 roadmap?'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Q3 roadmap owner');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(store.renamed, {2: 'Q3 roadmap owner'});
      expect(tester.takeException(), isNull);
    });

    testWidgets('survives 2.0x text scale', (tester) async {
      await tester.pumpWidget(app(threads: _threads, textScale: 2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('a thread', () {
    final viewing = AskViewing(
      threadId: 1,
      title: 'When does the vendor audit close?',
      earlier: [
        _turn(0, 'When does the vendor audit close?', 'On the 14th.'),
        _turn(1, 'And who is preparing it?', 'Ines and Bartholomew.'),
      ],
    );

    testWidgets('shows every kept turn, newest at the top of the view',
        (tester) async {
      await tester.pumpWidget(app(state: viewing));
      await tester.pumpAndSettle();

      expect(find.text('And who is preparing it?'), findsOneWidget);
      expect(find.text('Ines and Bartholomew.'), findsOneWidget);
      // The earlier turn is above the centre: scroll up to it.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(find.text('On the 14th.'), findsOneWidget);
    });

    group('sets out the first question once, in the header:', () {
      const asked = 'When does the vendor audit close?';
      final states = <String, (AskInThread, String)>{
        'looking': (
          const AskWorking(question: asked, title: asked, trail: []),
          'Getting ready…',
        ),
        'writing': (
          const AskAnswering(question: asked, title: asked, trail: []),
          'Writing the answer…',
        ),
        'answered': (
          AskAnswered(
            question: asked,
            title: asked,
            trail: const [],
            answeredAt: DateTime(2026, 10, 6, 9, 20),
          ),
          'ANSWER',
        ),
        'stopped': (
          AskAnswered(
            question: asked,
            title: asked,
            trail: const [],
            answeredAt: DateTime(2026, 10, 6, 9, 20),
            notice: 'Stopped',
          ),
          'STOPPED',
        ),
        'failed': (
          const AskFailed(question: asked, title: asked, message: 'It broke.'),
          "COULDN'T ANSWER",
        ),
      };
      for (final MapEntry(key: name, value: (state, says)) in states.entries) {
        testWidgets(name, (tester) async {
          final semantics = tester.ensureSemantics();
          await tester.pumpWidget(
            app(
              state: state,
              answer: name == 'stopped' ? '' : 'On the 14th.',
              reduceMotion: true,
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text(asked), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(ScreenHeader),
              matching: find.text(asked),
            ),
            findsOneWidget,
          );
          expect(
            tester.getSemantics(find.bySemanticsLabel(asked)),
            isSemantics(isHeader: true),
          );
          expect(find.text(says), findsOneWidget);
          semantics.dispose();
        });
      }
    });

    testWidgets('and in full, however many lines it takes', (tester) async {
      const asked =
          'What did Amaranta say about the photographs with no date on the '
          'back, and who did she want to show them to?';
      await tester.pumpWidget(
        app(
          state: const AskWorking(question: asked, title: asked, trail: []),
          textScale: 2,
          reduceMotion: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.renderObject<RenderParagraph>(find.text(asked)).didExceedMaxLines,
        isFalse,
      );
      expect(find.text('Getting ready…'), findsOneWidget);
    });

    testWidgets('a later question is set out where it was asked', (
      tester,
    ) async {
      await tester.pumpWidget(app(state: viewing));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(find.text('On the 14th.'), findsOneWidget);
      expect(find.text('And who is preparing it?'), findsOneWidget);
      expect(find.text('When does the vendor audit close?'), findsOneWidget);
    });

    testWidgets('and so is the first one, once the thread is renamed', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          state: AskViewing(
            threadId: 1,
            title: 'Vendor audit',
            earlier: [
              _turn(0, 'When does the vendor audit close?', 'On the 14th.'),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Vendor audit'), findsOneWidget);
      expect(find.text('When does the vendor audit close?'), findsOneWidget);
    });

    testWidgets('names the thread and offers the way back', (tester) async {
      await tester.pumpWidget(app(state: viewing));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Back'), findsOneWidget);
      expect(find.text('Ask'), findsNothing);
      expect(
        tester.widget<ScreenHeader>(find.byType(ScreenHeader)).title,
        'When does the vendor audit close?',
      );
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      for (final action in ['New question', 'Rename', 'Delete thread']) {
        expect(find.text(action), findsOneWidget);
      }
    });

    testWidgets('the composer says the next question is a follow-up',
        (tester) async {
      await tester.pumpWidget(app(state: viewing));
      await tester.pumpAndSettle();
      expect(find.text('Ask a follow-up'), findsOneWidget);
    });

    testWidgets("an earlier turn's steps fold into one line", (tester) async {
      await tester.pumpWidget(
        app(
          state: AskAnswered(
            question: 'And who is preparing it?',
            trail: const [],
            answeredAt: DateTime(2026, 10, 6, 9, 20),
            threadId: 1,
            title: 'Vendor audit',
            earlier: [
              _turn(0, 'When does the vendor audit close?', 'On the 14th.'),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 600));
      await tester.pumpAndSettle();

      expect(find.text('Searched your recordings'), findsOneWidget);
      expect(find.text('Searched for “audit”'), findsNothing);

      await tester.tap(find.text('Searched your recordings'));
      await tester.pumpAndSettle();
      expect(find.text('Looked at your latest recordings'), findsOneWidget);
      expect(find.text('Searched for “audit”'), findsOneWidget);
    });

    testWidgets('a kept answer says who wrote it and on which day',
        (tester) async {
      await tester.pumpWidget(app(state: viewing));
      await tester.pumpAndSettle();
      expect(find.text('ANSWER'), findsOneWidget);
      final day = formatDay(DateTime(2026, 10, 6));
      expect(findReadings(['Written by Anthropic', day]), findsOneWidget);
      // Not said of an answer that was not.
      expect(find.textContaining('on this device'), findsNothing);
    });

    testWidgets('survives 2.0x text scale', (tester) async {
      await tester.pumpWidget(app(state: viewing, textScale: 2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

}

/// Pins the controller to one state, so a widget test exercises rendering
/// rather than the loop.
class _FixedAskController extends AskController {
  _FixedAskController(this._state, [String words = '']) {
    answer.value = words;
  }

  final AskState _state;
  final List<String> asked = [];
  int stops = 0;

  @override
  AskState build() {
    super.build();
    return _state;
  }

  void show(AskState next) => state = next;

  @override
  Future<void> ask(String question) async => asked.add(question);

  @override
  void stop() => stops++;
}

final _kitchen = summaryOf(id: 1);
final _kitchenPath = archivePathOf(_kitchen.recording);
final _maya = entryOf(name: 'Maya Okonkwo');

/// 1 title, 2 facts, 3-4 this, 5 the heading of the talk, 6-7 the talk.
final _summary = Note(
  id: 1,
  uuid: 'note-1',
  recordingId: 1,
  title: 'Summary',
  body: 'The floor is oak.',
  kind: NoteKind.summary,
  generatedBy: 'm',
  generatedAt: DateTime(2026, 7, 21, 14, 20),
  updatedAt: DateTime(2026, 7, 21, 14, 20),
);

final _segments = [
  for (final (index, (at, said)) in const [
    (Duration(seconds: 4), 'So, the floor.'),
    (Duration(minutes: 5, seconds: 52), 'Order it by Friday.'),
  ].indexed)
    TranscriptSegment(
      id: 11 + index,
      recordingId: 1,
      idx: index,
      start: at,
      end: at + const Duration(seconds: 9),
      text: said,
      cleanedText: null,
      confidence: null,
      isGap: false,
      source: SegmentSource.offline,
      speakerId: null,
    ),
];

SavedAskTurn _turn(int position, String question, String answer) =>
    SavedAskTurn(
      id: position + 1,
      threadId: 1,
      position: position,
      question: question,
      answer: answer,
      provenance: position == 1
          ? 'ANSWER · WRITTEN BY ANTHROPIC'
          : 'ANSWER · WRITTEN ON THIS DEVICE · ONE SEARCH',
      offDevice: position == 1,
      askedAt: DateTime(2026, 10, 6, 9, 12 + position),
      trail: const [
        AskStep(summary: 'most recent recordings', output: '/recordings/a.md'),
        AskStep(summary: 'search "audit"', output: '3 results'),
      ],
    );

final _threads = [
  AskThreadSummary(
    id: 1,
    title: 'When does the vendor audit close?',
    createdAt: DateTime(2026, 10, 6, 9, 12),
    updatedAt: DateTime(2026, 10, 6, 9, 20),
    turnCount: 3,
    firstAnswer:
        'On the 14th, once legal has reviewed the evidence pack that Ines and '
        'Bartholomew are preparing for the auditors.',
    onlineWriters: const {OnlineProvider.anthropic},
  ),
  AskThreadSummary(
    id: 2,
    title: 'Who owns the Q3 roadmap?',
    createdAt: DateTime(2026, 10, 1, 16, 40),
    updatedAt: DateTime(2026, 10, 1, 16, 40),
    turnCount: 1,
    firstAnswer: 'Priya, since the June planning offsite.',
  ),
];

final _stopped = AskThreadSummary(
  id: 3,
  title: 'What did we agree on the price?',
  createdAt: DateTime(2026, 9, 30, 9, 12),
  updatedAt: DateTime(2026, 9, 30, 9, 14),
  turnCount: 1,
  firstAnswer: 'To charge by the seat and',
  lastNotice: 'Stopped',
);

class _UnreadThreads extends _FakeThreads {
  _UnreadThreads() : super(const []);

  @override
  Stream<List<AskThreadSummary>> watchThreads() =>
      Stream.error(StateError('not a database'));
}

/// The history in memory: a list, a stream of it, and a log of deletes.
class _FakeThreads implements AskThreadRepository {
  _FakeThreads(List<AskThreadSummary> threads) : _threads = [...threads];

  final List<AskThreadSummary> _threads;
  final _changes = StreamController<List<AskThreadSummary>>.broadcast();
  final List<int> deleted = [];
  final List<int> restored = [];
  final Map<int, String> renamed = {};
  final Map<int, AskThreadSummary> _bin = {};

  @override
  Stream<List<AskThreadSummary>> watchThreads() async* {
    yield List.of(_threads);
    yield* _changes.stream;
  }

  @override
  Future<AskThreadSnapshot?> delete(int threadId) async {
    final thread = _threads.firstWhere((t) => t.id == threadId);
    _threads.remove(thread);
    _bin[threadId] = thread;
    deleted.add(threadId);
    _changes.add(List.of(_threads));
    return AskThreadSnapshot(
      thread: AskThreadRow(
        id: thread.id,
        title: thread.title,
        createdAt: thread.createdAt.millisecondsSinceEpoch,
        updatedAt: thread.updatedAt.millisecondsSinceEpoch,
      ),
      turns: const [],
    );
  }

  @override
  Future<void> restore(AskThreadSnapshot snapshot) async {
    final thread = _bin.remove(snapshot.thread.id);
    if (thread == null) return;
    restored.add(thread.id);
    _threads
      ..add(thread)
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _changes.add(List.of(_threads));
  }

  @override
  Future<int> deleteAll() async {
    final count = _threads.length;
    _threads.clear();
    _changes.add(const []);
    return count;
  }

  @override
  Future<AskThread?> open(int threadId) async => null;

  @override
  Future<SavedAskTurn> record(NewAskTurn turn, {int? threadId}) =>
      throw UnimplementedError('not asked in a widget test');

  @override
  Future<void> rename(int threadId, String title) async =>
      renamed[threadId] = title;
}
