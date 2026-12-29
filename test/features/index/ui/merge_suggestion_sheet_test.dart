/// The merge confirmation flow, against a real database.
///
/// Real drift rather than a fake repository, because the thing worth proving
/// is what the *archive* looks like after each answer — that "Same person"
/// actually merges and "Different" is durable enough that the next indexing
/// run stays quiet. Every assertion reads the database directly.
///
/// The two *stream* providers are overridden even so, and the reason is the
/// harness rather than the code: a live drift query stream inside a widget
/// test never lets the tester reach an idle frame, so `pump` hangs. The
/// stream itself is well-behaved — one emission, none without a write — so
/// what is stubbed here is the plumbing, not the behaviour. Same convention
/// as `shell_test.dart` and `settings_screen_test.dart`.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/index/index_repository.dart';
import 'package:minute/features/index/ui/merge_suggestion_sheet.dart';
import 'package:minute/features/library/recording_repository.dart';

void main() {
  late AppDatabase db;
  late IndexRepository index;

  setUp(() {
    db = AppDatabase.memory();
    index = IndexRepository(db);

    // `Same person` awaits a haptic before it writes. Unmocked, the platform
    // channel never replies under the test binding and the write never runs —
    // so the test would report "nothing merged" for a reason that has nothing
    // to do with merging.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    await db.close();
  });

  /// A name no recording mentions is not worth a question, so each of
  /// [entries] is in one.
  Future<void> mention(List<int> entries) async {
    final recording = await DriftRecordingRepository(db).startRecording(
      uuid: 'r${entries.first}',
      title: 'Platform sync',
      startedAt: DateTime(2026, 7, 21),
      asrModelId: 'm',
      effectiveSampleRate: 16000,
    );
    for (final entry in entries) {
      await index.replaceLinksFor(
        entryId: entry,
        recordingId: recording.id,
        links: [
          PendingLink(
            recordingId: recording.id,
            occurredAt: 1764000000000,
            excerpt: 'M.O. is confirming with compliance.',
          ),
        ],
      );
    }
  }

  /// Maya Okonkwo, plus an "M.O." the resolver was unsure about.
  Future<({int target, int source})> pendingQuestion() async {
    final target = await index.createEntry(
      kind: WikiKind.person,
      canonicalName: 'Maya Okonkwo',
    );
    final source = await index.createEntry(
      kind: WikiKind.person,
      canonicalName: 'M.O.',
    );
    await mention([target, source]);
    await index.suggestMerge(
      targetEntryId: target,
      sourceEntryId: source,
      candidateName: 'M.O.',
      score: 0.9,
      reason: 'initials',
      excerpt: 'M.O. is confirming with compliance.',
    );
    return (target: target, source: source);
  }

  Widget app({double textScale = 1}) => ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      // Still the real repository against the real database — only the live
      // stream is replaced by a plain read.
      pendingSuggestionsProvider.overrideWith(
        (ref) => index.pendingSuggestions(),
      ),
      pendingSuggestionCountProvider.overrideWith(
        (ref) => const Stream<int>.empty(),
      ),
    ],
    child: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: MaterialApp(
        theme: MinuteTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showMergeSuggestionSheet(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> openSheet(WidgetTester tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('asks the question by name, with its evidence', (tester) async {
    await pendingQuestion();
    await openSheet(tester);

    expect(
      find.text("Is 'M.O.' the same person as Maya Okonkwo?"),
      findsOneWidget,
    );
    // A question about identity that does not show its working is asking the
    // user to trust a guess they cannot check.
    expect(find.text('M.O. is confirming with compliance.'), findsOneWidget);
  });

  testWidgets('offers exactly one primary action', (tester) async {
    // Decision G3: oxblood marks the one action that changes things, and there
    // is never more than one per screen.
    await pendingQuestion();
    await openSheet(tester);

    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.text('Same person'), findsOneWidget);
    expect(find.text('Different'), findsOneWidget);
  });

  testWidgets('"Same person" merges the two entries', (tester) async {
    await pendingQuestion();
    await openSheet(tester);

    await tester.tap(find.text('Same person'));
    await tester.pumpAndSettle();

    final entries = await db.select(db.wikiEntries).get();
    expect(entries, hasLength(1));
    expect(entries.single.canonicalName, 'Maya Okonkwo');
    // The absorbed name still resolves, so citations already written against
    // "M.O." do not dead-end.
    expect(await index.aliasesOf(entries.single.id), contains('M.O.'));
  });

  testWidgets('"Different" keeps them apart and is durable', (tester) async {
    // Not "ask me later". The rejected row stays, and the unique index on
    // wiki_suggestions is what stops the next run raising it again.
    await pendingQuestion();
    await openSheet(tester);

    await tester.tap(find.text('Different'));
    await tester.pumpAndSettle();

    expect(await db.select(db.wikiEntries).get(), hasLength(2));
    expect(await index.pendingSuggestions(), isEmpty);

    final rows = await db.select(db.wikiSuggestions).get();
    expect(rows.single.status, WikiSuggestionStatus.rejected);
    expect(rows.single.resolvedAt, isNotNull);
  });

  testWidgets('neither answer is silent — nothing merges without a tap',
      (tester) async {
    await pendingQuestion();
    await openSheet(tester);

    // Merely opening the sheet must change nothing.
    expect(await db.select(db.wikiEntries).get(), hasLength(2));
    expect(await index.pendingSuggestions(), hasLength(1));
  });

  testWidgets('says how many are waiting, and moves to the next',
      (tester) async {
    await pendingQuestion();
    final third = await index.createEntry(
      kind: WikiKind.person,
      canonicalName: 'M O',
    );
    await mention([third]);
    await index.suggestMerge(
      targetEntryId: third,
      candidateName: 'Em Oh',
      score: 0.93,
      reason: 'similar-name',
    );

    await openSheet(tester);
    expect(find.text('2 TO CHECK'), findsOneWidget);

    await tester.tap(find.text('Different'));
    await tester.pumpAndSettle();

    // The count drops rather than the sheet closing on the first answer.
    expect(find.text('2 TO CHECK'), findsNothing);
    expect(find.textContaining('the same person as'), findsOneWidget);
  });

  testWidgets('says so when there is nothing left to check', (tester) async {
    await openSheet(tester);
    expect(find.text('Nothing left to check.'), findsOneWidget);
  });

  testWidgets('survives 1.5x and 2.0x text scale', (tester) async {
    await pendingQuestion();
    for (final scale in [1.5, 2.0]) {
      await tester.pumpWidget(app(textScale: scale));
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'at ${scale}x');
    }
  });
}
