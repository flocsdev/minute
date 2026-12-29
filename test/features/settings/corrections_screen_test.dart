/// Settings → Corrections: what is being changed in every new recording, and
/// how to stop it.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/settings/ui/corrections_screen.dart';

import 'settings_fixtures.dart';

/// The corrections table, in memory and in order.
class _Archive extends Fake implements RecordingRepository {
  _Archive([List<(String, String)> pairs = const []]) {
    for (final (index, (wrong, right)) in pairs.indexed) {
      _rows.add(
        CorrectionRow(
          id: index,
          wrong: wrong,
          right: right,
          hitCount: 0,
          createdAt: 0,
        ),
      );
    }
  }

  final List<CorrectionRow> _rows = [];
  final _changed = StreamController<void>.broadcast();

  Object? deleteError;
  Object? restoreError;

  List<Correction> get _all => [
    for (final row in _rows) Correction(wrong: row.wrong, right: row.right),
  ];

  @override
  Stream<List<Correction>> watchCorrections() async* {
    yield _all;
    yield* _changed.stream.map((_) => _all);
  }

  @override
  Future<CorrectionSnapshot?> deleteCorrection(String wrong) async {
    if (deleteError case final error?) throw error;
    final at = _rows.indexWhere((row) => row.wrong == wrong);
    if (at < 0) return null;
    final row = _rows.removeAt(at);
    _changed.add(null);
    return CorrectionSnapshot(row);
  }

  @override
  Future<void> restoreCorrection(CorrectionSnapshot snapshot) async {
    if (restoreError case final error?) throw error;
    _rows
      ..add(snapshot.row)
      ..sort((a, b) => a.id.compareTo(b.id));
    _changed.add(null);
  }
}

void main() {
  const pairs = [('dev rim', 'Devrim'), ('load baring', 'load-bearing')];

  Finder row(String wrong, String right) =>
      find.text('$wrong → $right', findRichText: true);
  final remove = find.byTooltip('Remove');

  Future<_Archive> open(
    WidgetTester tester, {
    List<(String, String)> corrections = pairs,
    double textScale = 1,
  }) async {
    final archive = _Archive(corrections);
    await pumpSettings(
      tester,
      settingsState(),
      home: const CorrectionsScreen(),
      archive: archive,
      textScale: textScale,
    );
    return archive;
  }

  group('the row in Settings', () {
    testWidgets('says how many there are, and leads to them', (tester) async {
      await pumpSettings(tester, settingsState(), archive: _Archive(pairs));
      expect(find.text('2 saved'), findsOneWidget);

      await tester.tap(find.text('Corrections'));
      await tester.pumpAndSettle();
      expect(row('dev rim', 'Devrim'), findsOneWidget);
    });

    testWidgets('or that there are none', (tester) async {
      await pumpSettings(tester, settingsState(), archive: _Archive());
      await tester.tap(find.text('Corrections'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'When you correct a word in a transcript, you can choose to always '
          'make that change. Those appear here.',
        ),
        findsOneWidget,
      );
      expect(remove, findsNothing);
    });
  });

  testWidgets('each one reads as heard and as written', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    expect(find.text('Changed in every new transcript.'), findsOneWidget);
    expect(
      find.bySemanticsLabel('“load baring” becomes “load-bearing”'),
      findsOneWidget,
    );
    expect(remove, findsNWidgets(2));
    expect(tester.getSize(remove.first).shortestSide, greaterThanOrEqualTo(48));
    semantics.dispose();
  });

  testWidgets('Remove takes it out at once, and Undo puts it back in its '
      'place', (tester) async {
    await open(tester);
    await tester.tap(remove.first);
    await tester.pumpAndSettle();
    expect(row('dev rim', 'Devrim'), findsNothing);
    expect(row('load baring', 'load-bearing'), findsOneWidget);
    expect(find.text('Removed “dev rim → Devrim”'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(row('dev rim', 'Devrim')).dy,
      lessThan(tester.getTopLeft(row('load baring', 'load-bearing')).dy),
    );
  });

  testWidgets('the bar leaves by itself', (tester) async {
    await open(tester);
    await tester.tap(remove.first);
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget);

    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('what could not be removed, or brought back, is said', (
    tester,
  ) async {
    final archive = await open(tester);
    archive.deleteError = StateError('locked');
    await tester.tap(remove.first);
    await tester.pumpAndSettle();
    expect(find.textContaining("Couldn't remove that."), findsOneWidget);
    expect(row('dev rim', 'Devrim'), findsOneWidget);

    archive
      ..deleteError = null
      ..restoreError = StateError('locked');
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    await tester.tap(remove.first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't bring that correction back."), findsOneWidget);
  });

  testWidgets('long ones wrap at 2.0x text scale', (tester) async {
    await open(
      tester,
      corrections: const [
        ('amaranta villa lobos the second', 'Amaranta Villalobos II'),
      ],
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
  });
}
