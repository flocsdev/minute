/// The list of every recording's to-dos: each of its states, and what a tick
/// does to a row.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/app/theme/tokens.dart';
import 'package:minute/features/library/minute_status.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/ui/minute_detail_screen.dart';
import 'package:minute/features/todo/to_do.dart';
import 'package:minute/features/todo/ui/to_do_box.dart';
import 'package:minute/features/todo/ui/to_do_screen.dart';

import '../../../support/detail_screen.dart';
import '../../../support/index.dart';
import '../../../support/to_dos.dart';

void main() {
  Widget app(
    FakeToDos toDos, {
    double textScale = 1,
    bool reduceMotion = false,
    Widget home = const ToDoScreen(),
    List<Note> notes = const [],
  }) => ProviderScope(
    overrides: [
      ...detailOverrides,
      if (notes.isNotEmpty)
        notesProvider(1).overrideWith((ref) => Stream.value(notes)),
      ...indexOverrides(),
      segmentsProvider.overrideWith((ref, id) => Stream.value(const [])),
      utteranceBoundsProvider.overrideWith((ref, id) => Stream.value(const [])),
      toDoRepositoryProvider.overrideWithValue(toDos),
    ],
    child: MaterialApp(
      theme: MinuteTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduceMotion,
        ),
        child: child ?? const SizedBox.shrink(),
      ),
      home: home,
    ),
  );

  FakeToDos some() => FakeToDos(
    notes: [
      toDoNote(
        2,
        'Maya — send the measurements (tonight)\n'
        'Unassigned — book the room\n'
        'Ben — lift the boards',
      ),
      toDoNote(1, 'Maya — pay the builder', at: DateTime(2026, 7, 3)),
    ],
  );
  final measurements = toDoId(2, 'Maya — send the measurements (tonight)');
  final boards = toDoId(2, 'Ben — lift the boards');

  Finder boxOf(String what) => find.byWidgetPredicate(
    (widget) => widget is ToDoBox && widget.label == what,
  );
  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('is by person, then by recording, and nobody last', (
    tester,
  ) async {
    await tester.pumpWidget(app(some()));
    await tester.pumpAndSettle();
    expect(find.text('4 open'), findsOneWidget);
    final order = [
      'Ben',
      'Lift the boards',
      'Maya',
      'Send the measurements',
      'Pay the builder',
      'NO NAME GIVEN',
      'Book the room',
      'Mark all as done',
    ];
    final tops = [for (final text in order) top(tester, text)];
    expect(tops, [...tops]..sort());
    expect(find.text('tonight'), findsOneWidget);
    expect(find.text('3 Jul'), findsOneWidget);
    expect(find.text('Done'), findsNothing);
  });

  testWidgets('says nothing of a recording that has no name but its time', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        FakeToDos(
          notes: [
            toDoNote(1, 'Pay', title: '2026-07-21 14:00', titleIsAuto: true),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2026-07-21 14:00'), findsNothing);
    expect(find.text('21 Jul'), findsOneWidget);
  });

  testWidgets('ticks a to-do off, and it goes to Done', (tester) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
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
    final toDos = some();
    await tester.pumpWidget(app(toDos));
    await tester.pumpAndSettle();

    await tester.tap(boxOf('Lift the boards'));
    // The tick is there while the row still is.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.widget<ToDoBox>(boxOf('Lift the boards')).done, isTrue);
    expect(find.text('3 open'), findsOneWidget);
    await tester.pumpAndSettle();

    expect(toDos.done.keys, [boards]);
    expect(haptics, ['HapticFeedbackType.lightImpact']);
    expect(find.text('Lift the boards'), findsNothing);
    // His only one, so he goes too.
    expect(find.text('Ben'), findsNothing);
    expect(find.text('Done'), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(tester.widget<ToDoBox>(boxOf('Lift the boards')).done, isTrue);
    // Nothing above it says whose it was.
    expect(find.text('Ben'), findsOneWidget);
  });

  testWidgets('a row on its way out is shorter at every frame', (tester) async {
    await tester.pumpWidget(app(some()));
    await tester.pumpAndSettle();
    final rest = find.text('Pay the builder');
    await tester.tap(boxOf('Send the measurements'));
    await tester.pump();
    final tops = <double>[];
    for (var i = 0; i < 30; i++) {
      tops.add(tester.getTopLeft(rest).dy);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tops.last, lessThan(tops.first));
    for (var i = 1; i < tops.length; i++) {
      expect(tops[i], lessThanOrEqualTo(tops[i - 1]), reason: 'frame $i');
    }
  });

  testWidgets('a second tap on a row that is leaving does nothing', (
    tester,
  ) async {
    final toDos = some();
    await tester.pumpWidget(app(toDos));
    await tester.pumpAndSettle();
    await tester.tap(boxOf('Lift the boards'));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tap(boxOf('Lift the boards'));
    await tester.pumpAndSettle();
    expect(toDos.writes, 1);
    expect(toDos.done.keys, [boards]);
  });

  testWidgets('goes at once when motion is reduced', (tester) async {
    await tester.pumpWidget(app(some(), reduceMotion: true));
    await tester.pumpAndSettle();
    await tester.tap(boxOf('Lift the boards'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Lift the boards'), findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('one that is done is opened again', (tester) async {
    final toDos = some()..done[measurements] = DateTime(2026, 7, 22);
    await tester.pumpWidget(app(toDos));
    await tester.pumpAndSettle();
    expect(find.text('Send the measurements'), findsNothing);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(boxOf('Send the measurements'));
    await tester.pumpAndSettle();
    expect(toDos.done, isEmpty);
    expect(
      tester.widget<ToDoBox>(boxOf('Send the measurements')).done,
      isFalse,
    );
    expect(find.text('4 open'), findsOneWidget);
    expect(find.text('Done'), findsNothing);
  });

  testWidgets('a tick that could not be saved is taken back, and said', (
    tester,
  ) async {
    await tester.pumpWidget(app(some()..writeError = StateError('disk full')));
    await tester.pumpAndSettle();
    await tester.tap(boxOf('Lift the boards'));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't mark it as done. Try again."), findsOneWidget);
    expect(tester.widget<ToDoBox>(boxOf('Lift the boards')).done, isFalse);
    expect(find.text('4 open'), findsOneWidget);
  });

  group('Mark all as done', () {
    testWidgets('asks first, with the number', (tester) async {
      final toDos = some()..done[boards] = DateTime(2026, 7, 22);
      await tester.pumpWidget(app(toDos));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark all as done'));
      await tester.pumpAndSettle();
      expect(find.text('Mark 3 to-dos as done?'), findsOneWidget);
      await tester.tap(find.text('Keep open'));
      await tester.pumpAndSettle();
      expect(toDos.writes, 0);

      await tester.tap(find.text('Mark all as done'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark as done'));
      await tester.pumpAndSettle();
      expect(toDos.writes, 1);
      expect(toDos.done, hasLength(4));
      expect(find.text('Nothing open.'), findsOneWidget);
      expect(find.text('Mark all as done'), findsNothing);
      expect(find.text('4'), findsOneWidget);
    });

    testWidgets('says when it could not be saved', (tester) async {
      await tester.pumpWidget(
        app(some()..writeError = StateError('disk full')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark all as done'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark as done'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Nothing was changed'), findsOneWidget);
      expect(find.text('4 open'), findsOneWidget);
    });
  });

  testWidgets('the words lead to the summary they are from', (tester) async {
    await tester.pumpWidget(app(some()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lift the boards'));
    await tester.pumpAndSettle();
    final screen = tester.widget<MinuteDetailScreen>(
      find.byType(MinuteDetailScreen),
    );
    expect(screen.recording.id, 2);
    expect(screen.initialView, DetailView.summary);
  });

  group('from a recording, All to-dos', () {
    final note = toDoNote(1, 'Book it');
    final summary = Note(
      id: 9,
      uuid: 'n9',
      recordingId: 1,
      title: 'Summary',
      body: 'Short.',
      kind: NoteKind.summary,
      generatedBy: 'q',
      generatedAt: null,
      updatedAt: DateTime(2026, 7, 21),
    );

    /// How many lists there are, those under another page too.
    int lists() =>
        find.byType(ToDoScreen, skipOffstage: false).evaluate().length;

    Widget from(Widget home) => app(
      FakeToDos(notes: [note]),
      home: home,
      notes: [summary, note.note],
    );

    testWidgets('goes back to the list it was opened from', (tester) async {
      await tester.pumpWidget(
        from(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => openToDos(context),
              child: const Text('Start'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      // Twice, as a list that was gone back to is still the one beneath.
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Book it'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('All to-dos'));
        await tester.pumpAndSettle();
        expect(find.byType(ToDoScreen), findsOneWidget);
        expect(
          find.byType(MinuteDetailScreen, skipOffstage: false),
          findsNothing,
        );
        expect(lists(), 1);
      }
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Start'), findsOneWidget);
    });

    testWidgets('opens one when there is none, and one more after it was '
        'closed', (tester) async {
      await tester.pumpWidget(
        from(MinuteDetailScreen(recording: note.recording)),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('All to-dos'));
        await tester.pumpAndSettle();
        expect(find.byType(ToDoScreen), findsOneWidget);
        expect(lists(), 1);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(MinuteDetailScreen), findsOneWidget);
        expect(lists(), 0);
      }
    });
  });

  testWidgets('says where they come from while there are none', (tester) async {
    await tester.pumpWidget(app(FakeToDos()));
    await tester.pumpAndSettle();
    expect(find.text('No to-dos yet.'), findsOneWidget);
    expect(find.text('They come from your summaries.'), findsOneWidget);
    expect(find.textContaining('open'), findsNothing);
  });

  testWidgets('says when they cannot be read, and reads them again', (
    tester,
  ) async {
    final toDos = some()..readError = StateError('not a database');
    await tester.pumpWidget(app(toDos));
    await tester.pump();
    await tester.pump();
    expect(find.text('Your to-dos could not be read.'), findsOneWidget);
    toDos.readError = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Lift the boards'), findsOneWidget);
  });

  testWidgets('a screen reader hears whose it is, from where, and whether it '
      'is done', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(app(some()));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(
        RegExp(
          r'^Send the measurements\. Maya\. tonight\. Kitchen\. .*21.*\. '
          r'Not done$',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'^Book the room\. No name given\.')),
      findsOneWidget,
    );
    expect(
      tester.getSemantics(boxOf('Send the measurements')),
      isSemantics(
        label: 'Send the measurements',
        value: 'Not done',
        hasCheckedState: true,
        isChecked: false,
        hasTapAction: true,
      ),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    semantics.dispose();
  });

  testWidgets('fits a narrow phone with large text', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final scale in [1.5, 2.0]) {
      await tester.pumpWidget(app(some(), textScale: scale));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(ToDoBox).first).width,
        greaterThanOrEqualTo(MinuteMetrics.touchTarget),
      );
    }
  });
}
