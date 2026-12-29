import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/shared/formatters.dart';
import 'package:minute/shared/widgets/surfaces.dart';
import 'package:minute/features/settings/ui/models_screen.dart';
import 'package:minute/features/settings/ui/search_index_row.dart';

import 'settings_fixtures.dart';

/// Search by meaning in Settings: where it appears, what it says about the
/// archive, and what deleting it asks (`docs/eng/11-semantic-search-plan.md`
/// §0.9).
final _online = Preferences({
  PreferenceKey.agentBackend: AgentBackend.online.stored,
});

void main() {
  final withAsk = [present(lfm25_1_2b)];

  group('the Ask panel', () {
    testWidgets('offers the search model when Ask runs on this phone', (
      tester,
    ) async {
      await pumpSettings(tester, settingsState(statuses: withAsk));

      expect(find.text('No search model yet'), findsOneWidget);
      expect(
        find.textContaining('not the same thing said in other words'),
        findsOneWidget,
      );
      // Nothing to read yet, so no question about when to read it.
      expect(find.text('Older recordings'), findsNothing);
    });

    testWidgets('is absent when questions go online', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        settingsState(statuses: withAsk),
        preferences: _online,
        hasKey: true,
      );
      expect(find.text('No search model yet'), findsNothing);
    });

    testWidgets(
      'with the model here, says how much of the archive it has read',
      (tester) async {
        await pumpSettings(
          tester,
          settingsState(statuses: [...withAsk, present(embeddingGemma300mQ8)]),
          coverage: const EmbeddingCoverage(indexed: 412, total: 600),
        );

        expect(find.text('Older recordings'), findsOneWidget);
        expect(find.text('Read any time'), findsOneWidget);
        expect(
          find.text(
            '412 of 600 recordings searchable by meaning, the rest by keyword '
            'until then',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('the sheet states what each choice costs', (tester) async {
      await pumpSettings(
        tester,
        settingsState(statuses: [...withAsk, present(embeddingGemma300mQ8)]),
        preferences: const Preferences({
          PreferenceKey.searchBackfill: 'charging',
        }),
      );
      expect(find.text('Read while charging'), findsOneWidget);

      await tester.tap(find.text('Older recordings'));
      await tester.pumpAndSettle();

      expect(inSheet(find.text('Any time the app is open')), findsOneWidget);
      expect(
        inSheet(find.textContaining('below $backfillFloor% battery')),
        findsOneWidget,
      );
      expect(inSheet(find.text('Only while charging')), findsOneWidget);
    });
  });

  testWidgets('is not offered where no language model fits', (tester) async {
    // A 4 GB phone: Ask cannot answer on the device, so a search model would
    // be 318 MB that does nothing.
    await pumpSettings(
      tester,
      settingsState(
        statuses: [absent(lfm25_1_2b, available: false)],
        totalRamBytes: 3 * gb,
      ),
    );
    expect(find.text('No search model yet'), findsNothing);
  });

  group('the coverage line', () {
    test('counts, and says nothing about an empty archive', () {
      expect(SearchIndexRow.coverageNote(null), isNull);
      expect(
        SearchIndexRow.coverageNote(
          const EmbeddingCoverage(indexed: 0, total: 0),
        ),
        isNull,
      );
      expect(
        SearchIndexRow.coverageNote(
          const EmbeddingCoverage(indexed: 1, total: 1),
        ),
        'Your recording is searchable by meaning',
      );
    });
  });

  group('deleting the search model', () {
    Future<(StubController, FakeSearchIndex)> openDelete(
      WidgetTester tester, {
      int indexBytes = 3 << 20,
    }) async {
      final index = FakeSearchIndex(bytes: indexBytes);
      final controller = await pumpSettings(
        tester,
        settingsState(statuses: [...withAsk, present(embeddingGemma300mQ8)]),
        home: const ModelsScreen(),
        searchIndex: index,
      );
      await tester.tap(find.text('EmbeddingGemma'));
      await tester.pumpAndSettle();
      await tester.tap(
        inSheet(
          find.text('Delete ${formatBytes(embeddingGemma300mQ8.totalBytes)}'),
        ),
      );
      await tester.pumpAndSettle();
      return (controller, index);
    }

    testWidgets(
      'keeps the index by default, and says no other model can use it',
      (tester) async {
        final (controller, index) = await openDelete(tester);

        expect(
          find.textContaining('The search index (3.0 MB) is kept'),
          findsOneWidget,
        );
        expect(
          find.textContaining('No other model can use it'),
          findsOneWidget,
        );

        await tester.tap(
          find
              .widgetWithText(
                ActionButton,
                'Delete ${formatBytes(embeddingGemma300mQ8.totalBytes)}',
              )
              .last,
        );
        await tester.pumpAndSettle();

        expect(index.released, [false]);
        expect(controller.removed, [embeddingGemma300mQ8.id]);
      },
    );

    testWidgets('deletes the index too when asked', (tester) async {
      final (controller, index) = await openDelete(tester);

      await tester.tap(find.text('Also delete the 3.0 MB search index'));
      await tester.pumpAndSettle();

      expect(index.released, [true]);
      expect(controller.removed, [embeddingGemma300mQ8.id]);
    });

    testWidgets('an empty index is not offered for deletion', (tester) async {
      await openDelete(tester, indexBytes: 0);
      expect(find.textContaining('search index'), findsNothing);
    });
  });
}
