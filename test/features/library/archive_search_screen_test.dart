/// Typing in the Archive, and what becomes of the list.
///
/// What a search *finds* is `archive_search_test.dart`'s. This one answers from
/// a script, when it is told to.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/features/index/index_repository.dart';
import 'package:minute/features/index/ui/index_entry_screen.dart';
import 'package:minute/features/library/archive_search.dart';
import 'package:minute/features/library/minute_status.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/ui/archive_row.dart';
import 'package:minute/features/library/ui/minute_detail_screen.dart';
import 'package:minute/features/library/ui/minutes_screen.dart';

import '../../support/detail_screen.dart';
import '../../support/fakes.dart';
import '../../support/index.dart';
import '../../support/readings.dart';
import '../../support/summaries.dart';

class _Search extends Fake implements ArchiveSearch {
  final List<({String query, List<int> among})> asked = [];

  /// What it finds, whatever was asked.
  List<FoundRecording> found = const [];
  int? total;
  List<FoundEntry> entries = const [];
  Object? error;

  /// Set to hold the answer back.
  Completer<void>? wait;

  @override
  Future<ArchiveResults> search(
    String query, {
    required List<RecordingSummary> among,
  }) async {
    asked.add((query: query, among: [for (final s in among) s.recording.id]));
    await wait?.future;
    if (error case final error?) throw error;
    return ArchiveResults(
      recordings: found,
      total: total ?? found.length,
      entries: entries,
    );
  }
}

const _segment = 71;

FoundRecording _found(RecordingSummary summary, {int more = 0}) =>
    FoundRecording(
      summary: summary,
      excerpts: const [
        SaidExcerpt(
          [
            (text: 'take the ', matched: false),
            (text: 'wall', matched: true),
            (text: ' out', matched: false),
          ],
          segmentId: _segment,
          source: '12:05',
        ),
        WrittenExcerpt([(text: 'Wall first', matched: true)], source: 'to do'),
      ],
      more: more,
    );

void main() {
  late _Search search;
  setUp(() => search = _Search());

  final kitchen = summaryOf(id: 1, shape: SummaryShape.meeting);
  final walk = summaryOf(id: 2, title: 'Walk', shape: SummaryShape.voiceNote);

  Future<void> open(
    WidgetTester tester, {
    List<RecordingSummary>? recordings,
    Stream<List<RecordingSummary>>? changing,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fakeModelTransfers(),
          recordingsProvider.overrideWith(
            (ref) => changing ?? Stream.value(recordings ?? [kitchen, walk]),
          ),
          archiveSearchProvider.overrideWithValue(search),
          utteranceBoundsProvider.overrideWith((ref, id) => Stream.value(const [])),
          segmentsProvider.overrideWith((ref, id) => Stream.value(const [])),
          ...indexOverrides(),
          indexEntryDetailProvider.overrideWith(
            (ref, id) => Stream.value(
              IndexEntryDetail(
                entry: entryOf(id: id, name: 'Maya Okonkwo'),
                aliases: const [],
                mentions: const [],
                recordingCount: 0,
                newMentionCount: 0,
              ),
            ),
          ),
          ...detailOverrides,
        ],
        child: MaterialApp(
          theme: MinuteTheme.light(),
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: child ?? const SizedBox(),
          ),
          home: const MinutesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final field = find.byType(TextField);
  final page = find.byType(CustomScrollView);

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(field, text);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
  }

  Finder saying(String text) => find.textContaining(text, findRichText: true);

  testWidgets('typing replaces the list with what was found', (tester) async {
    search.found = [_found(kitchen, more: 4)];
    await open(tester);
    expect(find.byType(ArchiveRow), findsNWidgets(2));

    await type(tester, 'wall');
    expect(search.asked.single.query, 'wall');
    expect(find.byType(ArchiveRow), findsNothing);
    expect(find.text('1 recording'), findsOneWidget);
    expect(find.text('Kitchen renovation'), findsOneWidget);
    expect(saying('take the wall out'), findsOneWidget);
    expect(find.text('+ 4 more in this recording'), findsOneWidget);
  });

  testWidgets('holding any line of one opens what can be done with it, and '
      'the keyboard stays away after', (tester) async {
    final handle = tester.ensureSemantics();
    search.found = [_found(kitchen)];
    await open(tester);
    await type(tester, 'wall');
    expect(tester.testTextInput.isVisible, isTrue);

    for (final line in [
      find.text('Kitchen renovation'),
      saying('take the wall out'),
    ]) {
      await tester.longPress(line);
      await tester.pumpAndSettle();
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.text('Rename'), findsNothing);
      expect(tester.testTextInput.isVisible, isFalse);
    }
    expect(find.byType(MinuteDetailScreen), findsNothing);

    // On what names the recording, and not on each of its lines.
    final named = tester.getSemantics(
      find.bySemanticsLabel(RegExp('^Kitchen renovation, ')),
    );
    expect(named.getSemanticsData().customSemanticsActionIds, isNotEmpty);
    final line = tester.getSemantics(find.bySemanticsLabel(RegExp('^12:05, ')));
    expect(line.getSemanticsData().customSemanticsActionIds, isEmpty);
    handle.dispose();
  });

  testWidgets('one without a name is called what the list calls it', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    RecordingSummary unnamed(int id, {String? gist}) => summaryOf(
      id: id,
      title: '2026-07-21 14:05',
      titleIsAuto: true,
      gist: gist,
    );
    search.found = [
      _found(unnamed(1, gist: 'The wall comes out first.')),
      _found(unnamed(2)),
    ];
    await open(tester);
    await type(tester, 'wall');

    expect(find.textContaining('2026'), findsNothing);
    for (final lead in ['The wall comes out first.', 'Recording']) {
      expect(find.text(lead), findsOneWidget);
      expect(
        find.bySemanticsLabel('$lead, Tuesday 21 July, 9 min'),
        findsOneWidget,
      );
    }
    handle.dispose();
  });

  testWidgets('the matched words are brighter and heavier, in the same hue as '
      'all text', (tester) async {
    search.found = [_found(kitchen)];
    await open(tester);
    await type(tester, 'wall');

    final colors = MinuteTheme.colorsOf(tester.element(page));
    final line = tester.widget<Text>(
      find.byWidgetPredicate(
        (w) => w is Text && (w.textSpan?.toPlainText().contains('take') ?? false),
      ),
    );
    final spans = (line.textSpan! as TextSpan).children!.cast<TextSpan>();
    final match = spans.singleWhere((s) => s.text == 'wall');
    expect(match.style?.color, colors.text);
    expect(
      match.style?.fontVariations,
      contains(const FontVariation('wght', 600)),
    );
    expect(line.textSpan?.style?.color, colors.mute);
    expect(line.maxLines, 2);
  });

  testWidgets('waits for the typing to rest, and asks once', (tester) async {
    await open(tester);
    for (final text in ['wa', 'wal', 'wall']) {
      await tester.enterText(field, text);
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(search.asked, isEmpty);
    await tester.pump(const Duration(milliseconds: 80));
    expect(search.asked.map((a) => a.query), ['wall']);
    await tester.pumpAndSettle();
  });

  testWidgets('the search key does not wait', (tester) async {
    await open(tester);
    await tester.enterText(field, 'wall');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(search.asked.map((a) => a.query), ['wall']);
    await tester.pumpAndSettle();
    expect(search.asked, hasLength(1));
  });

  testWidgets('one letter is not a search', (tester) async {
    await open(tester);
    await type(tester, ' w ');
    expect(search.asked, isEmpty);
    expect(find.byType(ArchiveRow), findsNWidgets(2));

    await type(tester, 'wa');
    expect(find.byType(ArchiveRow), findsNothing);
    await type(tester, 'w');
    expect(find.byType(ArchiveRow), findsNWidgets(2));
  });

  testWidgets('clearing brings the list back to where it was', (tester) async {
    await open(
      tester,
      recordings: [for (var i = 1; i < 40; i++) summaryOf(id: i, title: '#$i')],
    );
    expect(find.byTooltip('Clear search'), findsNothing);
    final position = tester.state<ScrollableState>(
      find.descendant(of: page, matching: find.byType(Scrollable)).first,
    ).position;

    // The field scrolls with the list, so this is as far as it can be typed in.
    position.jumpTo(30);
    await tester.pump();
    await type(tester, 'wall');
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();

    expect(find.byType(ArchiveRow), findsWidgets);
    expect(position.pixels, 30);
    expect(tester.widget<TextField>(field).controller?.text, isEmpty);
  });

  group('opening', () {
    MinuteDetailScreen opened(WidgetTester tester) =>
        tester.widget<MinuteDetailScreen>(find.byType(MinuteDetailScreen));

    Future<void> searchAndTap(WidgetTester tester, Finder what) async {
      search.found = [_found(kitchen)];
      await open(tester);
      await type(tester, 'wall');
      await tester.tap(what);
      await tester.pumpAndSettle();
    }

    testWidgets('something said opens the transcript there, and Back returns '
        'to the results', (tester) async {
      await searchAndTap(tester, saying('take the wall out'));
      expect(opened(tester).recording.id, 1);
      expect(opened(tester).focusSegmentId, _segment);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(MinuteDetailScreen), findsNothing);
      expect(find.text('wall'), findsOneWidget);
      expect(saying('take the wall out'), findsOneWidget);
    });

    testWidgets('something written opens the summary', (tester) async {
      await searchAndTap(tester, saying('Wall first'));
      expect(opened(tester).focusSegmentId, isNull);
      expect(opened(tester).initialView, DetailView.summary);
    });

    testWidgets('the title opens it as the list would', (tester) async {
      await searchAndTap(tester, find.text('Kitchen renovation'));
      expect(opened(tester).focusSegmentId, isNull);
      expect(opened(tester).initialView, isNull);
    });
  });

  testWidgets('says it is searching only when it takes a while', (
    tester,
  ) async {
    final wait = search.wait = Completer<void>();
    search.found = [_found(kitchen)];
    await open(tester);
    await tester.enterText(field, 'wall');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 140));
    expect(find.text('Searching…'), findsNothing);
    expect(find.byType(ArchiveRow), findsNWidgets(2), reason: 'not a blank');

    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Searching…'), findsOneWidget);

    wait.complete();
    await tester.pumpAndSettle();
    expect(find.text('Searching…'), findsNothing);
    expect(find.text('1 recording'), findsOneWidget);

    // The next one keeps what is there until it knows better.
    search.wait = Completer<void>();
    await tester.enterText(field, 'walls');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 160));
    expect(find.text('Searching…'), findsOneWidget);
    expect(find.text('Kitchen renovation'), findsOneWidget);
    search.wait?.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('says that nothing was found, and where it looked', (
    tester,
  ) async {
    await open(tester);
    await type(tester, 'kitchen wall');
    expect(
      find.text('Nothing in your recordings matches “kitchen wall”.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Search looks at titles, transcripts, summaries, and people and '
        'topics.',
      ),
      findsOneWidget,
    );
    expect(find.text('Search all recordings'), findsNothing);
  });

  group('people and topics', () {
    const maya = FoundEntry(
      id: 5,
      kind: WikiKind.person,
      name: 'Maya Okonkwo',
      recordings: 6,
      alias: 'M.O.',
    );
    const wall = FoundEntry(
      id: 6,
      kind: WikiKind.topic,
      name: 'The wall',
      recordings: 1,
    );

    testWidgets('come before the recordings, and say what they are', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      search
        ..entries = const [maya, wall]
        ..found = [_found(kitchen)];
      await open(tester);
      await type(tester, 'wall');

      expect(
        findReadings(['person', 'in 6 recordings', 'also called M.O.']),
        findsOneWidget,
      );
      expect(findReadings(['topic', 'in 1 recording']), findsOneWidget);
      final down = [
        for (final text in [
          'PEOPLE AND TOPICS',
          'Maya Okonkwo',
          'The wall',
          '1 recording',
          'Kitchen renovation',
        ])
          tester.getTopLeft(find.text(text)).dy,
      ];
      expect(down, orderedEquals([...down]..sort()));

      final row = find.bySemanticsLabel(
        'Maya Okonkwo, person, in 6 recordings, also called M.O.',
      );
      expect(
        tester.getSemantics(row),
        isSemantics(isButton: true, hasTapAction: true),
      );
      expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
      handle.dispose();
    });

    testWidgets('open their page, and Back returns to the results', (
      tester,
    ) async {
      search
        ..entries = const [maya]
        ..found = [_found(kitchen)];
      await open(tester);
      await type(tester, 'maya');
      await tester.tap(find.text('Maya Okonkwo'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<IndexEntryScreen>(find.byType(IndexEntryScreen)).entryId,
        5,
      );

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(IndexEntryScreen), findsNothing);
      expect(find.text('maya'), findsOneWidget);
      expect(find.text('PEOPLE AND TOPICS'), findsOneWidget);
    });

    testWidgets('are something found, also without a recording', (
      tester,
    ) async {
      search.entries = const [maya];
      await open(tester);
      await type(tester, 'maya');
      expect(find.textContaining('Nothing in your'), findsNothing);
      expect(find.text('No recordings'), findsOneWidget);
      expect(find.text('Search all recordings'), findsNothing);
    });

    testWidgets('stay when a kind is chosen, which may be why there is no '
        'recording', (tester) async {
      search.entries = const [maya];
      await open(tester);
      await tester.tap(find.text('Voice notes'));
      await tester.pumpAndSettle();
      await type(tester, 'maya');
      expect(find.text('Maya Okonkwo'), findsOneWidget);
      expect(find.text('No voice notes'), findsOneWidget);

      search.found = [_found(kitchen)];
      await tester.tap(find.text('Search all recordings'));
      await tester.pumpAndSettle();
      expect(find.text('1 recording'), findsOneWidget);
      expect(find.text('Maya Okonkwo'), findsOneWidget);
    });
  });

  testWidgets('says so when the archive could not be read', (tester) async {
    search.error = StateError('disk');
    await open(tester);
    await type(tester, 'wall');
    expect(find.text('Your recordings could not be searched.'), findsOneWidget);

    search.error = null;
    search.found = [_found(kitchen)];
    await type(tester, 'walls');
    expect(find.text('1 recording'), findsOneWidget);
  });

  testWidgets('says how many there are, also when it shows fewer', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    search
      ..found = [_found(kitchen)]
      ..total = 84;
    await open(tester);
    await type(tester, 'wall');
    expect(
      tester.getSemantics(find.text('Best 1 of 84 recordings')),
      isSemantics(isLiveRegion: true),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('12:05, take the wall out')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });

  testWidgets('a recording deleted meanwhile leaves the results', (
    tester,
  ) async {
    final archive = StreamController<List<RecordingSummary>>();
    addTearDown(archive.close);
    archive.add([kitchen, walk]);
    search.found = [_found(kitchen)];
    await open(tester, changing: archive.stream);
    await type(tester, 'wall');

    search.found = const [];
    archive.add([walk]);
    await tester.pumpAndSettle();
    expect(search.asked.last.among, [2]);
    expect(find.text('Kitchen renovation'), findsNothing);
  });

  group('kinds', () {
    testWidgets('are not offered without a choice, and nor is a search of '
        'nothing', (tester) async {
      await open(tester, recordings: [kitchen, summaryOf(id: 3)]);
      expect(find.text('All'), findsNothing);
      expect(field, findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await open(tester, recordings: const []);
      expect(find.text('Nothing recorded yet.'), findsOneWidget);
      expect(field, findsNothing);
    });

    testWidgets('narrow the list, and All widens it', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      for (final (label, selected) in const [
        ('All', true),
        ('Meetings', false),
        ('Voice notes', false),
      ]) {
        final chip = find.bySemanticsLabel(label);
        expect(
          tester.getSemantics(chip),
          isSemantics(isButton: true, isSelected: selected, hasTapAction: true),
        );
        expect(tester.getSize(chip).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(chip).width, greaterThanOrEqualTo(48));
      }

      await tester.tap(find.text('Voice notes'));
      await tester.pumpAndSettle();
      expect(find.text('Walk'), findsOneWidget);
      expect(find.text('Kitchen renovation'), findsNothing);

      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(find.byType(ArchiveRow), findsNWidgets(2));
      handle.dispose();
    });

    testWidgets('narrow a search too, and there is a way out of finding '
        'nothing', (tester) async {
      await open(tester);
      await tester.tap(find.text('Voice notes'));
      await tester.pumpAndSettle();
      await type(tester, 'wall');
      expect(search.asked.last.among, [2]);
      expect(
        find.text('Nothing in your voice notes matches “wall”.'),
        findsOneWidget,
      );

      search.found = [_found(kitchen)];
      await tester.tap(find.text('Search all recordings'));
      await tester.pumpAndSettle();
      expect(search.asked.last.among, [1, 2]);
      expect(find.text('1 recording'), findsOneWidget);
    });

    testWidgets('one whose last recording is gone says so, with a way out', (
      tester,
    ) async {
      final archive = StreamController<List<RecordingSummary>>();
      addTearDown(archive.close);
      archive.add([kitchen, walk]);
      await open(tester, changing: archive.stream);
      await tester.tap(find.text('Voice notes'));
      await tester.pumpAndSettle();
      archive.add([kitchen]);
      await tester.pumpAndSettle();

      expect(find.text('No voice notes yet.'), findsOneWidget);
      await tester.tap(find.text('Show all recordings'));
      await tester.pumpAndSettle();
      expect(find.text('Kitchen renovation'), findsOneWidget);
      expect(find.text('Voice notes'), findsNothing);
    });
  });

  testWidgets('results hold at large text on a small phone', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);
    search.found = [_found(kitchen, more: 12), _found(walk)];
    await open(tester, textScale: 2);
    await type(tester, 'wall');
    expect(tester.takeException(), isNull);
  });
}
