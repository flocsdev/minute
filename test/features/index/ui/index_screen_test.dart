/// The Index screen.
///
/// Every state in `docs/design/00-system.md`, plus the 1.5x variant the
/// accessibility gate (`docs/eng/07-testing.md` §5) requires of every screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/index/index_repository.dart';
import 'package:minute/features/index/index_service.dart';
import 'package:minute/features/index/ui/index_screen.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/settings/device_fit.dart';
import 'package:minute/shared/widgets/surfaces.dart';

import '../../../support/fake_model_server.dart';
import '../../../support/index.dart';

/// Only that there is one, and that it was asked.
class _Service extends Fake implements IndexService {
  int runs = 0;

  @override
  Future<Result<void>> run() async {
    runs++;
    return const Ok(null);
  }
}

/// The recordings nobody has read.
class _Unread extends Fake implements IndexRepository {
  _Unread(this.count);

  final int count;

  @override
  Future<List<int>> unindexedRecordingIds() async => [
    for (var id = 1; id <= count; id++) id,
  ];
}

void main() {
  late FakeModelServer server;
  setUp(() => server = FakeModelServer());

  Widget app({
    List<WikiEntry> entries = const [],
    int pendingSuggestions = 0,
    IndexState? state,
    IndexService? service,
    LlmReadiness readiness = LlmReadiness.ready,
    IndexWait? wait,
    double textScale = 1,
    Preferences preferences = const Preferences({}),
    int unread = 0,
  }) => ProviderScope(
    overrides: [
      preferencesProvider.overrideWith((ref) => Stream.value(preferences)),
      indexRepositoryProvider.overrideWithValue(_Unread(unread)),
      ...server.overrides,
      ...indexOverrides(
        entries: entries,
        pendingSuggestions: pendingSuggestions,
        state: state,
        service: service,
        wait: (ref) => wait,
      ),
      llmReadinessProvider.overrideWithValue(readiness),
    ],
    child: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: MaterialApp(
        theme: MinuteTheme.light(),
        home: const IndexScreen(),
      ),
    ),
  );

  group('empty', () {
    testWidgets('says how it fills', (tester) async {
      await tester.pumpWidget(app(service: _Service()));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'People and topics from your recordings appear here as you record.',
        ),
        findsOneWidget,
      );
      expect(find.text('Open Models'), findsNothing);
    });

    testWidgets('says when the phone has no room for a model, in the words '
        'the summaries use', (tester) async {
      await tester.pumpWidget(app(readiness: LlmReadiness.unsupportedDevice));
      await tester.pumpAndSettle();
      expect(find.text(summariesDoNotFit), findsOneWidget);
      expect(find.textContaining(worksWithoutSummaries), findsOneWidget);
      expect(find.text('Update'), findsNothing);
      expect(find.text('Open Models'), findsNothing);
    });

    testWidgets('leads to Models when the model is not there', (tester) async {
      await tester.pumpWidget(app(readiness: LlmReadiness.notDownloaded));
      await tester.pumpAndSettle();
      expect(
        find.text('Summaries need a model that is not on this phone yet.'),
        findsOneWidget,
      );
      expect(find.text('Update'), findsNothing);
      expect(
        tester.widget<ActionButton>(find.byType(ActionButton)).label,
        'Open Models',
      );
    });

    testWidgets('says what a busy phone is waiting for', (tester) async {
      final service = _Service();
      for (final (wait, until) in const [
        (IndexWait.recording, 'when the recording stops'),
        (IndexWait.transcription, 'when the transcript is finished'),
        (IndexWait.summary, 'when the summary is finished'),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(app(service: service, wait: wait));
        await tester.pumpAndSettle();
        expect(find.text('Update is available $until.'), findsOneWidget);
        await tester.tap(find.text('Update'));
      }
      expect(service.runs, 0);
    });

    testWidgets('claims nothing before the phone has answered', (tester) async {
      await tester.pumpWidget(app(readiness: LlmReadiness.checking));
      await tester.pumpAndSettle();
      expect(find.textContaining('appear here'), findsNothing);
      expect(find.textContaining('model'), findsNothing);
    });

    testWidgets('one list with nothing in it is not an empty index', (
      tester,
    ) async {
      await tester.pumpWidget(app(entries: [entryOf()]));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Projects'));
      await tester.pumpAndSettle();
      expect(find.text('No projects yet.'), findsOneWidget);
    });
  });

  group('Update', () {
    testWidgets('reads and writes everything', (tester) async {
      final service = _Service();
      await tester.pumpWidget(app(service: service, entries: [entryOf()]));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Update'));
      expect(service.runs, 1);
    });

    group('while transcripts are sent for it', () {
      Preferences on(OnlineProvider provider) => Preferences({
        PreferenceKey.onlineSummaries: 'true',
        PreferenceKey.onlineProvider: provider.stored,
        PreferenceKey.modelFor(provider): 'acme/large',
      });
      setUp(() async {
        await server.keyFor(openAiOrigin).write('sk-test');
        await server.keyFor(openRouterOrigin).write('sk-test');
      });

      testWidgets('asks first, naming who gets how many', (tester) async {
        final service = _Service();
        await tester.pumpWidget(
          app(
            service: service,
            preferences: on(OnlineProvider.openAi),
            unread: 12,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Update'));
        await tester.pumpAndSettle();
        expect(find.text('Send 12 recordings to OpenAI?'), findsOneWidget);
        expect(
          find.textContaining(
            'The whole transcript of each is sent to OpenAI (api.openai.com), '
            'with $sentWithTranscript. Audio never is.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(service.runs, 0);

        await tester.tap(find.text('Update'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Send'));
        await tester.pumpAndSettle();
        expect(service.runs, 1);
      });

      testWidgets('and says where OpenRouter passes them on, at 2.0x text', (
        tester,
      ) async {
        await tester.pumpWidget(
          app(
            service: _Service(),
            preferences: on(OnlineProvider.openRouter),
            unread: 1,
            textScale: 2,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Update'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Send 1 recording to OpenRouter?'), findsOneWidget);
        expect(find.textContaining('OpenRouter passes them on'), findsOneWidget);
      });

      testWidgets('does not ask when there is nothing to send', (tester) async {
        final service = _Service();
        await tester.pumpWidget(
          app(service: service, preferences: on(OnlineProvider.openAi)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Update'));
        await tester.pumpAndSettle();
        expect(service.runs, 1);
      });
    });

    testWidgets('does not ask while it is all done here', (tester) async {
      final service = _Service();
      await tester.pumpWidget(app(service: service, unread: 12));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      expect(service.runs, 1);
    });

    testWidgets('that failed says why, and can be tapped again', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          service: _Service(),
          entries: [entryOf()],
          state: const IndexState(
            phase: IndexPhase.failed,
            failure: AppFailure(FailureKind.outOfMemory, 'No room just now.'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('FAILED'), findsOneWidget);
      expect(find.text('No room just now.'), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);
    });

    testWidgets('stopped for a recording is not a failure', (tester) async {
      await tester.pumpWidget(
        app(
          service: _Service(),
          state: const IndexState(
            phase: IndexPhase.failed,
            failure: AppFailure(FailureKind.cancelled, 'Stopped.'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('STOPPED'), findsOneWidget);
      expect(find.text('FAILED'), findsNothing);
    });
  });

  group('the entry list', () {
    testWidgets('shows a name and its summary', (tester) async {
      await tester.pumpWidget(
        app(entries: [entryOf(summary: 'Owns the platform rollout.')]),
      );
      await tester.pumpAndSettle();

      expect(find.text('Maya Okonkwo'), findsOneWidget);
      expect(find.text('Owns the platform rollout.'), findsOneWidget);
    });

    testWidgets('an entry with no prose still lists', (tester) async {
      // The 4 GB tier's normal state: entries and sources, no generated text.
      await tester.pumpWidget(app(entries: [entryOf()]));
      await tester.pumpAndSettle();
      expect(find.text('Maya Okonkwo'), findsOneWidget);
    });

    testWidgets('a row announces as one sentence', (tester) async {
      // Three separate nodes per row makes the list unusable with a screen
      // reader.
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        app(entries: [entryOf(summary: 'Owns the rollout.')]),
      );
      await tester.pumpAndSettle();

      expect(
        find.bySemanticsLabel('Maya Okonkwo. Owns the rollout.'),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('segments', () {
    testWidgets('are people, projects and topics, and say which is chosen', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      for (final label in ['People', 'Projects', 'Topics']) {
        final segment = find.bySemanticsLabel(label);
        expect(
          tester.getSemantics(segment),
          isSemantics(
            isButton: true,
            isSelected: label == 'People',
            hasTapAction: true,
          ),
        );
        expect(tester.getSize(segment).height, greaterThanOrEqualTo(48));
      }
      handle.dispose();
    });

    testWidgets('an organisation is listed among the topics', (tester) async {
      await tester.pumpWidget(
        app(
          entries: [
            entryOf(name: 'Harbour Trust', kind: WikiKind.org),
            entryOf(id: 2, name: 'Drainage', kind: WikiKind.topic),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Topics'));
      await tester.pumpAndSettle();
      expect(find.text('Harbour Trust'), findsOneWidget);
      expect(find.text('Drainage'), findsOneWidget);
    });
  });

  group('building', () {
    testWidgets('names a real count and a unit', (tester) async {
      // The two-phase job is what makes the denominator real rather than an
      // estimate — reading finishes before any prose is written.
      await tester.pumpWidget(
        app(
          state: const IndexState(
            phase: IndexPhase.writing,
            done: 4,
            total: 11,
            unit: WikiKind.person,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('writing 4 of 11 people'), findsOneWidget);
    });

    testWidgets('says what it is doing during the reading pass', (tester) async {
      await tester.pumpWidget(
        app(
          state: const IndexState(
            phase: IndexPhase.reading,
            done: 2,
            total: 9,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('reading 2 of 9 recordings'), findsOneWidget);
    });

    testWidgets('says when it is the model it waits for', (tester) async {
      await tester.pumpWidget(
        app(
          state: const IndexState(
            phase: IndexPhase.reading,
            total: 1,
            loading: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('loading the model'), findsOneWidget);
    });

    testWidgets('hides the update control while a run is in flight',
        (tester) async {
      await tester.pumpWidget(
        app(
          state: const IndexState(
            phase: IndexPhase.reading,
            done: 1,
            total: 4,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Update'), findsNothing);
    });

    testWidgets('says when it is only catching up, which leaves the update '
        'control', (tester) async {
      final service = _Service();
      await tester.pumpWidget(
        app(
          service: service,
          state: const IndexState(
            phase: IndexPhase.reading,
            done: 3,
            total: 14,
            catchingUp: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('CATCHING UP'), findsOneWidget);
      expect(find.text('UPDATING'), findsNothing);
      expect(find.text('reading 3 of 14 recordings'), findsOneWidget);
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      expect(service.runs, 1);
    });
  });

  group('the merge banner', () {
    testWidgets('counts the questions waiting', (tester) async {
      await tester.pumpWidget(app(pendingSuggestions: 3));
      await tester.pumpAndSettle();
      expect(find.text('3 names to check'), findsOneWidget);
    });

    testWidgets('reads as a sentence when there is one', (tester) async {
      await tester.pumpWidget(app(pendingSuggestions: 1));
      await tester.pumpAndSettle();
      expect(find.text('1 name to check'), findsOneWidget);
    });

    testWidgets('is absent when nothing is pending', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.textContaining('to check'), findsNothing);
    });
  });

  group('accessibility', () {
    testWidgets('survives 1.5x and 2.0x text scale', (tester) async {
      // The gate: nothing truncated, clipped, or in a fixed-height container.
      for (final scale in [1.5, 2.0]) {
        await tester.pumpWidget(
          app(
            textScale: scale,
            pendingSuggestions: 2,
            entries: [
              entryOf(summary: 'Owns the platform rollout and the audit.'),
              entryOf(id: 2, name: 'Amaranta Villalobos-戸田'),
            ],
            state: const IndexState(
              phase: IndexPhase.writing,
              done: 4,
              total: 11,
              unit: WikiKind.person,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'at ${scale}x');
      }
    });

    testWidgets('has no cards and no shadows', (tester) async {
      await tester.pumpWidget(app(entries: [entryOf()]));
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
  });
}
