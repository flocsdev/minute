/// *Tidy voices*: when the row is there, what it asks, and the way back.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/settings/ui/tidy_voices_row.dart';
import 'package:minute/features/speakers/stray_voices.dart';

import 'settings_fixtures.dart';

class _InUse extends Notifier<bool> {
  @override
  bool build() => false;

  void put({required bool inUse}) => state = inUse;
}

final _inUse = NotifierProvider<_InUse, bool>(_InUse.new);

StrayVoices _strays(
  int count, {
  Duration? floor = const Duration(seconds: 8),
}) => StrayVoices(ids: {for (var i = 0; i < count; i++) i}, floor: floor);

void main() {
  group('the words', () {
    test('several', () {
      final words = tidyWords(_strays(23));
      expect(words.answer, '23 heard for under 8 seconds');
      expect(words.action, 'Remove 23 voices');
      expect(
        words.what,
        'They were never named and each was heard for under 8 seconds in '
        'total. Their lines stay in the transcripts, without a name.',
      );
    });

    test('one', () {
      final words = tidyWords(_strays(1));
      expect(words.answer, '1 heard for under 8 seconds');
      expect(words.action, 'Remove 1 voice');
      expect(
        words.what,
        'It was never named and was heard for under 8 seconds in total. Its '
        'lines stay in the transcripts, without a name.',
      );
    });

    test('no one number to name', () {
      final words = tidyWords(_strays(5, floor: null));
      expect(words.answer, '5 heard for only a few seconds');
      expect(words.what, contains('heard for only a few seconds in total'));
    });
  });

  Future<void> open(
    WidgetTester tester,
    FakeVoiceTidier tidier, {
    bool Function(Ref ref)? voicesInUse,
  }) => pumpSettings(
    tester,
    settingsState(),
    tidier: tidier,
    voicesInUse: voicesInUse,
  );

  final row = find.text('Tidy voices');

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
  }

  testWidgets('no row when there is nothing to tidy', (tester) async {
    await open(tester, FakeVoiceTidier());
    expect(row, findsNothing);
  });

  testWidgets('no row while something is using the voices', (tester) async {
    await open(tester, FakeVoiceTidier(strays: 23), voicesInUse: (ref) => true);
    expect(row, findsNothing);
  });

  testWidgets('a screen reader hears the count on the row and on the button', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester, FakeVoiceTidier(strays: 23));
    expect(
      find.bySemanticsLabel(
        RegExp('^Tidy voices.*23 heard for under 8 seconds'),
      ),
      findsOneWidget,
    );
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Remove 23 voices'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('asks first, and Cancel removes nothing', (tester) async {
    final tidier = FakeVoiceTidier(strays: 23);
    await open(tester, tidier);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Remove 23 voices?'), findsOneWidget);
    expect(
      find.text('You can undo this until the message at the bottom goes away.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tidier.tidied, 0);
    expect(row, findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('removes them, and Undo brings them back', (tester) async {
    final tidier = FakeVoiceTidier(strays: 23);
    await open(tester, tidier);
    await confirm(tester);
    expect(find.text('23 voices removed'), findsOneWidget);
    expect(row, findsNothing);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(tidier.undone.single.count, 23);
    expect(find.text('23 heard for under 8 seconds'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('one voice is one voice', (tester) async {
    await open(tester, FakeVoiceTidier(strays: 1));
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Remove 1 voice?'), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('1 voice removed'), findsOneWidget);
  });

  testWidgets('a tidy that fails says so and offers no Undo', (tester) async {
    await open(tester, FakeVoiceTidier(strays: 23, tidyFails: true));
    await confirm(tester);
    expect(
      find.text("Couldn't remove the voices. Nothing was changed."),
      findsOneWidget,
    );
    expect(find.text('Undo'), findsNothing);
    expect(row, findsOneWidget);
  });

  testWidgets('an Undo that fails says so', (tester) async {
    await open(tester, FakeVoiceTidier(strays: 23, undoFails: true));
    await confirm(tester);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(
      find.text("Couldn't bring the voices back. Nothing was changed."),
      findsOneWidget,
    );
  });

  testWidgets('a job that starts behind the question wins, and says so', (
    tester,
  ) async {
    final tidier = FakeVoiceTidier(strays: 23);
    await open(tester, tidier, voicesInUse: (ref) => ref.watch(_inUse));
    await tester.tap(row);
    await tester.pumpAndSettle();

    ProviderScope.containerOf(
      tester.element(find.byType(AlertDialog)),
    ).read(_inUse.notifier).put(inUse: true);
    await tester.pumpAndSettle();
    expect(row, findsNothing);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(tidier.tidied, 0);
    expect(
      find.textContaining('Minute is working on a recording.'),
      findsOneWidget,
    );
  });
}
