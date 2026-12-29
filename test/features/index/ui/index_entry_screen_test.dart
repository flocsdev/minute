/// One index entry.
///
/// The rules under test are the ones that carry product meaning: what a machine
/// wrote says so, it is written once because somebody opened it, staleness is a
/// count rather than a hedge, and a busy entry caps rather than building 400
/// rows.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/app/theme/tokens.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/index/index_repository.dart';
import 'package:minute/features/index/index_service.dart';
import 'package:minute/features/index/ui/index_entry_screen.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/shared/widgets/readings.dart';
import 'package:minute/shared/widgets/surfaces.dart';

import '../../../support/index.dart';
import '../../../support/readings.dart';

const _summary = 'Owns the platform rollout.';
const _body = '- Owns the rollout.\n- Confirms with compliance.';

WikiMention mention(int i) => WikiMention(
  entryId: 1,
  recordingId: i + 1,
  recordingTitle: 'Platform sync $i',
  segmentId: i + 1,
  startMs: 16000,
  excerpt: 'Maya flagged the rollout risk.',
  occurredAt: DateTime(2026, 3, 3).add(Duration(days: i)),
  relevance: 0.6,
);

/// What is going on elsewhere on the phone, as the test says.
class _WaitNow extends Notifier<IndexWait?> {
  @override
  IndexWait? build() => null;

  void put(IndexWait? wait) => state = wait;
}

final _waitNow = NotifierProvider<_WaitNow, IndexWait?>(_WaitNow.new);

/// Writes when the test says so.
class _Writer extends Fake implements IndexService {
  final List<({int id, bool force})> asked = [];
  void Function(EntryStep step)? onStep;
  Completer<Result<void>> _answer = Completer();

  void finish(Result<void> result) => _answer.complete(result);

  @override
  Future<Result<void>> regenerate(
    int entryId, {
    bool force = false,
    void Function(EntryStep step)? onStep,
  }) {
    asked.add((id: entryId, force: force));
    this.onStep = onStep;
    _answer = Completer();
    return _answer.future;
  }
}

void main() {
  IndexEntryDetail detailOf({
    WikiEntry? entry,
    List<String> aliases = const [],
    List<WikiMention>? mentions,
    int newMentionCount = 0,
    DateTime? firstSeenAt,
  }) {
    final all = mentions ?? [mention(0)];
    return IndexEntryDetail(
      entry: entry ?? entryOf(summary: _summary, body: _body),
      aliases: aliases,
      mentions: all,
      recordingCount: {for (final m in all) m.recordingId}.length,
      newMentionCount: newMentionCount,
      firstSeenAt: firstSeenAt,
    );
  }

  /// Without a model unless there is a [service] to write with.
  Widget app({
    WikiEntry? entry,
    List<String> aliases = const [],
    List<WikiMention>? mentions,
    int newMentionCount = 0,
    DateTime? firstSeenAt,
    Stream<IndexEntryDetail?>? changing,
    _Writer? service,
    LlmReadiness? readiness,
    IndexState? state,
    double textScale = 1,
  }) => ProviderScope(
    overrides: [
      ...indexOverrides(
        service: service,
        state: state,
        wait: (ref) => ref.watch(_waitNow),
      ),
      llmReadinessProvider.overrideWithValue(
        readiness ??
            (service == null
                ? LlmReadiness.unsupportedDevice
                : LlmReadiness.ready),
      ),
      indexEntryDetailProvider.overrideWith(
        (ref, id) =>
            changing ??
            Stream.value(
              detailOf(
                entry: entry,
                aliases: aliases,
                mentions: mentions,
                newMentionCount: newMentionCount,
                firstSeenAt: firstSeenAt,
              ),
            ),
      ),
    ],
    child: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: MaterialApp(
        theme: MinuteTheme.light(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const IndexEntryScreen(entryId: 1),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );

  Future<void> open(WidgetTester tester, Widget app) async {
    await tester.pumpWidget(app);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  void waitFor(WidgetTester tester, IndexWait? wait) =>
      ProviderScope.containerOf(tester.element(find.byType(IndexEntryScreen)))
          .read(_waitNow.notifier)
          .put(wait);

  testWidgets('shows the name, what it is, and where it appears', (
    tester,
  ) async {
    await open(
      tester,
      app(
        aliases: ['Maya', 'M.O.'],
        mentions: [mention(0), mention(1)],
        firstSeenAt: DateTime(2025, 3, 3),
      ),
    );

    expect(find.text('Maya Okonkwo'), findsOneWidget);
    expect(find.text('Also called Maya, M.O.'), findsOneWidget);
    expect(
      findReadings([
        'person',
        'in 2 recordings',
        'first Monday 3 March 2025',
      ]),
      findsOneWidget,
    );
  });

  group('the summary', () {
    testWidgets('is tagged with what it is, and says at its foot where and '
        'when it was written', (tester) async {
      await open(tester, app());
      expect(tester.widget<Tag>(find.byType(Tag)).text, 'SUMMARY');

      final foot = tester.widget<Readings>(
        findReadings(['Written on this device', 'updated Tuesday 21 July']),
      );
      expect(foot.style.color, MinuteColors.light.mute);
      // The prose is not muted: it is what the page is for.
      expect(
        tester.widget<Text>(find.text(_summary)).style?.color,
        MinuteColors.light.text,
      );
    });

    testWidgets('has marks for its list, not the dashes the model wrote', (
      tester,
    ) async {
      await open(tester, app());
      expect(find.text('Confirms with compliance.'), findsOneWidget);
      expect(find.byType(ItemMark), findsNWidgets(2));
    });

    testWidgets('says so when a person wrote it', (tester) async {
      await open(tester, app(entry: entryOf(summary: 'Mine.', byHand: true)));
      expect(find.textContaining('Written by hand'), findsOneWidget);
      expect(find.textContaining('Written on this device'), findsNothing);
    });

    testWidgets('that is not there has no tag, and says why', (tester) async {
      await open(tester, app(entry: entryOf()));
      expect(find.byType(Tag), findsNothing);
      expect(find.text('NOT ON THIS DEVICE'), findsOneWidget);
      expect(find.text('Platform sync 0'), findsOneWidget);
    });
  });

  group('is written because it was opened', () {
    testWidgets('once, when there is none, saying each step', (tester) async {
      final writer = _Writer();
      final changes = StreamController<IndexEntryDetail?>();
      addTearDown(changes.close);
      changes.add(detailOf(entry: entryOf()));
      await open(tester, app(service: writer, changing: changes.stream));

      expect(writer.asked, [(id: 1, force: false)]);
      expect(find.text('WAITING FOR THE MODEL'), findsOneWidget);
      writer.onStep?.call(EntryStep.loading);
      await tester.pumpAndSettle();
      expect(find.text('LOADING THE MODEL'), findsOneWidget);
      writer.onStep?.call(EntryStep.writing);
      await tester.pumpAndSettle();
      expect(find.text('WRITING'), findsOneWidget);
      expect(find.byType(WorkMeter), findsOneWidget);
      expect(find.text('Platform sync 0'), findsOneWidget);

      // Done, and the page keeps its word until it has the text.
      writer.finish(const Ok(null));
      await tester.pumpAndSettle();
      expect(find.text('WRITING'), findsOneWidget);
      changes.add(
        detailOf(
          entry: entryOf(summary: _summary, updatedAt: DateTime(2026, 7, 22)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(_summary), findsOneWidget);
      expect(find.text('WRITING'), findsNothing);

      // Behind again, while the page is open: that is for the next opening.
      changes.add(
        detailOf(
          entry: entryOf(summary: _summary, updatedAt: DateTime(2026, 7, 22)),
          newMentionCount: 1,
        ),
      );
      await tester.pumpAndSettle();
      expect(writer.asked, hasLength(1));
      expect(
        find.text('1 new mention since this was written'),
        findsOneWidget,
      );
      expect(find.text('Update'), findsOneWidget);
    });

    testWidgets('when it is behind, with the old one there to read', (
      tester,
    ) async {
      final writer = _Writer();
      await open(tester, app(service: writer, newMentionCount: 3));
      writer.onStep?.call(EntryStep.writing);
      await tester.pumpAndSettle();
      expect(find.text('REWRITING'), findsOneWidget);
      expect(find.text(_summary), findsOneWidget);
    });

    testWidgets('and not when it is current', (tester) async {
      final writer = _Writer();
      await open(tester, app(service: writer));
      expect(writer.asked, isEmpty);
      expect(find.text(_summary), findsOneWidget);
    });

    testWidgets('after what it waits for, which it names', (tester) async {
      final writer = _Writer();
      await tester.pumpWidget(app(entry: entryOf(), service: writer));
      ProviderScope.containerOf(tester.element(find.text('Open')))
        ..listen(_waitNow, (_, _) {})
        ..read(_waitNow.notifier).put(IndexWait.recording);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(writer.asked, isEmpty);
      expect(find.text('WAITING FOR THE RECORDING'), findsOneWidget);
      expect(
        find.text('It is written when the recording stops.'),
        findsOneWidget,
      );

      waitFor(tester, IndexWait.summary);
      await tester.pumpAndSettle();
      expect(writer.asked, isEmpty);
      expect(find.text('WAITING FOR A SUMMARY'), findsOneWidget);

      waitFor(tester, null);
      await tester.pumpAndSettle();
      expect(writer.asked, hasLength(1));
    });

    testWidgets('after an update, and not after older recordings that are only '
        'being caught up on', (tester) async {
      for (final catchingUp in [false, true]) {
        final writer = _Writer();
        await tester.pumpWidget(
          KeyedSubtree(
            key: ValueKey(catchingUp),
            child: app(
              entry: entryOf(),
              service: writer,
              state: IndexState(
                phase: IndexPhase.reading,
                done: 3,
                total: 14,
                catchingUp: catchingUp,
              ),
            ),
          ),
        );
        ProviderScope.containerOf(
          tester.element(find.text('Open')),
        ).listen(indexStateProvider, (_, _) {});
        await tester.pump();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(
          find.text('WAITING FOR THE UPDATE'),
          catchingUp ? findsNothing : findsOneWidget,
        );
        expect(writer.asked, hasLength(catchingUp ? 1 : 0));
      }
    });

    testWidgets('and says why when it fails, once, with a way to try again', (
      tester,
    ) async {
      final writer = _Writer();
      await open(tester, app(entry: entryOf(), service: writer));
      writer.finish(
        const Err(AppFailure(FailureKind.engineFailed, 'It broke.')),
      );
      await tester.pumpAndSettle();
      expect(find.text('FAILED'), findsOneWidget);
      expect(find.text('It broke.'), findsOneWidget);
      expect(writer.asked, hasLength(1));

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(writer.asked, hasLength(2));
      expect(find.text('It broke.'), findsNothing);
    });

    testWidgets('a rewrite that failed keeps the old one', (tester) async {
      final writer = _Writer();
      await open(tester, app(service: writer, newMentionCount: 2));
      writer.finish(
        const Err(AppFailure(FailureKind.engineFailed, 'It broke.')),
      );
      await tester.pumpAndSettle();
      expect(find.text('NOT REWRITTEN'), findsOneWidget);
      expect(find.text(_summary), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('refused because something else began is a wait', (
      tester,
    ) async {
      final writer = _Writer();
      await open(tester, app(entry: entryOf(), service: writer));
      waitFor(tester, IndexWait.recording);
      writer.finish(
        const Err(AppFailure(FailureKind.cancelled, 'Stopped.')),
      );
      await tester.pumpAndSettle();
      expect(find.text('WAITING FOR THE RECORDING'), findsOneWidget);
      expect(find.text('Stopped.'), findsNothing);

      waitFor(tester, null);
      await tester.pumpAndSettle();
      expect(writer.asked, hasLength(2));
    });

    testWidgets('never over what a person wrote, unless they say so', (
      tester,
    ) async {
      final writer = _Writer();
      await open(
        tester,
        app(
          entry: entryOf(summary: 'Mine.', byHand: true),
          newMentionCount: 2,
          service: writer,
        ),
      );
      expect(writer.asked, isEmpty);

      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep mine'));
      await tester.pumpAndSettle();
      expect(writer.asked, isEmpty);

      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rewrite'));
      await tester.pumpAndSettle();
      expect(writer.asked, [(id: 1, force: true)]);
    });
  });

  group('staleness', () {
    testWidgets('is a count, also on a phone that cannot write', (
      tester,
    ) async {
      await open(tester, app(newMentionCount: 3));
      expect(
        find.text('3 new mentions since this was written'),
        findsOneWidget,
      );
      expect(find.text('Update'), findsNothing);
    });
  });

  group('when the last recording that mentions it is deleted', () {
    testWidgets('it is left for the list it was opened from', (tester) async {
      final changes = StreamController<IndexEntryDetail?>();
      addTearDown(changes.close);
      changes.add(detailOf(mentions: [mention(0), mention(1)]));
      await open(tester, app(changing: changes.stream));

      changes.add(detailOf(mentions: [mention(1)]));
      await tester.pumpAndSettle();
      expect(find.text('Platform sync 0'), findsNothing);
      expect(find.text('Platform sync 1'), findsOneWidget);

      changes.add(detailOf(mentions: const []));
      await tester.pumpAndSettle();
      expect(find.byType(IndexEntryScreen), findsNothing);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('from the page over it, that one goes first', (tester) async {
      final changes = StreamController<IndexEntryDetail?>();
      addTearDown(changes.close);
      changes.add(detailOf());
      await open(tester, app(changing: changes.stream));
      final navigator = Navigator.of(
        tester.element(find.byType(IndexEntryScreen)),
      );
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(builder: (_) => const Text('A recording')),
        ),
      );
      await tester.pumpAndSettle();

      changes.add(detailOf(mentions: const []));
      await tester.pumpAndSettle();
      expect(find.text('A recording'), findsOneWidget);

      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.byType(IndexEntryScreen), findsNothing);
      expect(find.text('Open'), findsOneWidget);
    });
  });

  group('mentions', () {
    testWidgets('lists backlinks with their quotes', (tester) async {
      await open(tester, app(mentions: [mention(0)]));

      expect(find.text('MENTIONED IN'), findsOneWidget);
      expect(find.text('Platform sync 0'), findsOneWidget);
      expect(find.text('Maya flagged the rollout risk.'), findsOneWidget);
    });

    testWidgets('caps a busy entry and offers the rest', (tester) async {
      // A person in 400 minutes. The cap is what keeps the screen openable.
      await open(
        tester,
        app(mentions: [for (var i = 0; i < 120; i++) mention(i)]),
      );

      // Only the first 50 are built at all; the control sits past them, so
      // reaching it means scrolling — which is the point.
      expect(find.text('Platform sync 0'), findsOneWidget);
      expect(find.text('Platform sync 60'), findsNothing);

      await tester.scrollUntilVisible(find.text('Show all 120'), 400);
      expect(find.text('Show all 120'), findsOneWidget);
    });

    testWidgets('a mention announces as one sentence', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, app(mentions: [mention(0)]));

      expect(
        find.bySemanticsLabel(
          RegExp(r'Platform sync 0, .*Maya flagged the rollout risk\.'),
        ),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  testWidgets('a merged-away entry says so instead of showing nothing',
      (tester) async {
    await open(tester, app(changing: Stream.value(null)));

    expect(find.textContaining('merged into another'), findsOneWidget);
  });

  testWidgets('survives 1.5x and 2.0x text scale', (tester) async {
    for (final scale in [1.5, 2.0]) {
      await tester.pumpWidget(const SizedBox());
      await open(
        tester,
        app(
          textScale: scale,
          aliases: ['Maya', 'M.O.'],
          mentions: [mention(0), mention(1)],
          newMentionCount: 3,
          firstSeenAt: DateTime(2026, 3, 3),
        ),
      );
      expect(tester.takeException(), isNull, reason: 'at ${scale}x');
    }
  });
}
