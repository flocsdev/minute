import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/app/theme/tokens.dart';
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_transfers.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/capture/capture_session.dart';
import 'package:minute/features/cleanup/cleanup_service.dart';
import 'package:minute/features/cleanup/summary_service.dart';
import 'package:minute/features/export/export_service.dart';
import 'package:minute/features/index/index_service.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/library/retranscribe_controller.dart';
import 'package:minute/features/library/ui/archive_row.dart';
import 'package:minute/features/library/ui/minute_detail_screen.dart';
import 'package:minute/features/library/ui/minutes_screen.dart';
import 'package:minute/features/playback/playback_controller.dart';
import 'package:minute/features/settings/model_bundle.dart';
import 'package:minute/features/settings/settings_controller.dart';
import 'package:minute/features/todo/ui/to_do_screen.dart';
import 'package:minute/shared/widgets/readings.dart';
import 'package:minute/shared/widgets/utterance_strip.dart';

import '../../fixtures/mock_minutes.dart';
import '../../support/fake_model_server.dart';
import '../../support/fakes.dart';
import '../../support/index.dart';
import '../../support/readings.dart';
import '../../support/summaries.dart';
import '../../support/to_dos.dart';
import '../settings/settings_fixtures.dart';

/// The archive is overridden rather than backed by a real database:
/// `path_provider` has no implementation in a widget test, and drift's query
/// streams schedule a zero-duration timer when they are cancelled at unmount
/// that `flutter_test` reports as pending. The drift side is covered directly
/// in `test/core/db/database_test.dart`; what is under test here is the widget.
Widget _app({
  List<RecordingSummary> recordings = const [],
  double textScale = 1.0,
  bool reduceMotion = false,
  Map<int, SummaryState> summaryJobs = const {},
  List<UtteranceBounds> bounds = const [],
  ModelBundle? speech,
  List<WikiEntry> entries = const [],
  IndexState? index,
  Preferences preferences = const Preferences.empty(),
  FakeModelServer? server,
}) => ProviderScope(
  overrides: [
    fakeModelTransfers(),
    preferencesProvider.overrideWith((ref) => Stream.value(preferences)),
    ...(server ?? FakeModelServer()).overrides,
    recordingsProvider.overrideWith((ref) => Stream.value(recordings)),
    ...indexOverrides(entries: entries, state: index),
    toDoRepositoryProvider.overrideWithValue(FakeToDos()),
    utteranceBoundsProvider.overrideWith((ref, id) => Stream.value(bounds)),
    speechBundleProvider.overrideWith(
      (ref) => speech == null ? const Stream.empty() : Stream.value(speech),
    ),
    summaryControllerProvider.overrideWith(
      () => _FixedSummaryController(summaryJobs),
    ),
  ],
  child: _screen(textScale: textScale, reduceMotion: reduceMotion),
);

Widget _screen({double textScale = 1, bool reduceMotion = false}) => MediaQuery(
  data: MediaQueryData(
    textScaler: TextScaler.linear(textScale),
    disableAnimations: reduceMotion,
  ),
  child: MaterialApp(theme: MinuteTheme.light(), home: const MinutesScreen()),
);

class _NoCleanup extends CleanupController {
  @override
  Map<int, CleanupProgress> build() => const {};
}

class _FixedSummaryController extends SummaryController {
  _FixedSummaryController(this._jobs);

  final Map<int, SummaryState> _jobs;

  @override
  Map<int, SummaryState> build() => _jobs;
}

class _SummaryTaps extends _FixedSummaryController {
  _SummaryTaps(this._events) : super(const {});

  final List<String> _events;

  @override
  Future<void> summarize(
    int recordingId, {
    SummaryShape? as,
    SummaryPlace place = SummaryPlace.automatic,
  }) async => _events.add('summarize $recordingId ${place.name}');
}

/// Summaries that end when the test says, and as it says.
class _SummaryJobs extends _FixedSummaryController {
  _SummaryJobs() : super(const {});

  void end(int recordingId, AppFailure? failure) => state = {
    ...state,
    recordingId: SummaryState(
      recordingId: recordingId,
      status: failure == null ? SummaryStatus.done : SummaryStatus.failed,
      failure: failure,
    ),
  };

  /// What each one asked for is waiting on. One that is not here does not
  /// start.
  final Map<int, Completer<AppFailure?>> asked = {};

  @override
  Future<void> summarize(
    int recordingId, {
    SummaryShape? as,
    SummaryPlace place = SummaryPlace.automatic,
  }) async {
    final job = asked[recordingId];
    if (job == null) return;
    state = {
      ...state,
      recordingId: SummaryState(
        recordingId: recordingId,
        status: SummaryStatus.running,
      ),
    };
    end(recordingId, await job.future);
  }
}

class _Retranscribing extends RetranscribeController {
  @override
  Map<int, RetranscribeJob> build() => const {1: RetranscribeRunning()};
}

/// The recorder in one state.
class _Recorder extends CaptureController {
  _Recorder(this._state);

  final RecordUiState _state;

  @override
  RecordUiState build() => _state;
}

/// An archive that changes when it is told to, and the list follows.
class _Archive extends Fake implements RecordingRepository {
  _Archive(this._rows, this.events);

  final List<RecordingSummary> _rows;
  final Set<int> _deleted = {};
  final List<String> events;
  final _changes = StreamController<List<RecordingSummary>>.broadcast();

  /// Set to make every write fail.
  Object? error;

  Stream<List<RecordingSummary>> watch() async* {
    yield _live;
    yield* _changes.stream;
  }

  List<RecordingSummary> get _live => [
    for (final row in _rows)
      if (!_deleted.contains(row.recording.id)) row,
  ];

  void _write(String event, void Function() change) {
    if (error case final error?) throw error;
    events.add(event);
    change();
    _changes.add(_live);
  }

  @override
  Future<void> softDelete(int recordingId) async =>
      _write('delete $recordingId', () => _deleted.add(recordingId));

  @override
  Future<void> restore(int recordingId) async =>
      _write('restore $recordingId', () => _deleted.remove(recordingId));

  @override
  Future<void> rename(int recordingId, String title) async => _write(
    'rename $recordingId "$title"',
    () {
      final at = _rows.indexWhere((row) => row.recording.id == recordingId);
      _rows[at] = summaryOf(id: recordingId, title: title);
    },
  );
}

class _Exports extends Fake implements ExportService {
  _Exports(this._events);

  final List<String> _events;

  /// Set to make every export fail.
  AppFailure? failure;

  Result<void> _done(String event) {
    _events.add(event);
    return switch (failure) {
      final failure? => Err(failure),
      null => const Ok(null),
    };
  }

  @override
  Future<Result<void>> exportRecording(int recordingId) async =>
      _done('markdown $recordingId');

  @override
  Future<Result<void>> exportAudio(
    int recordingId, {
    void Function(AudioExportSize size)? onPrepared,
  }) async => _done('audio $recordingId');
}

class _Playback extends PlaybackController {
  _Playback(super.recordingId, this._events);

  final List<String> _events;

  @override
  PlaybackState build() => const PlaybackIdle();

  @override
  Future<void> stop() async => _events.add('stop $recordingId');
}

/// The page itself: the search field scrolls too, sideways.
final Finder _page = find
    .descendant(
      of: find.byType(CustomScrollView),
      matching: find.byType(Scrollable),
    )
    .first;

/// One row in a given state, built from the fixture's first entry.
RecordingSummary _row(RecordingLifecycle state, {SummaryShape? shape}) {
  final base = mockMinutes.first.recording;
  return RecordingSummary(
    recording: Recording(
      id: base.id,
      uuid: base.uuid,
      title: base.title,
      startedAt: base.startedAt,
      endedAt: base.endedAt,
      duration: base.duration,
      kind: base.kind,
      audioPath: base.audioPath,
      audioRetained: base.audioRetained,
      asrModelId: base.asrModelId,
      effectiveSampleRate: base.effectiveSampleRate,
      state: state,
      errorMessage: null,
      summaryShape: shape,
    ),
    segmentCount: 12,
  );
}

void main() {
  group('empty', () {
        testWidgets('teaches rather than apologizing', (tester) async {
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();

      expect(find.text('Nothing recorded yet.'), findsOneWidget);
      expect(
        find.textContaining('transcribed on this phone'),
        findsOneWidget,
        reason: 'the empty state states the privacy fact, not an apology',
      );
    });

    testWidgets('does not promise that nothing is uploaded while transcripts '
        'are', (tester) async {
      final server = FakeModelServer();
      await server.keyFor(openAiOrigin).write('sk-test');
      final settings = {
        PreferenceKey.onlineProvider: OnlineProvider.openAi.stored,
        PreferenceKey.modelFor(OnlineProvider.openAi): 'gpt-5.1',
      };
      await tester.pumpWidget(
        _app(server: server, preferences: Preferences(settings)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('nothing uploaded'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      await tester.pumpWidget(
        _app(
          server: server,
          preferences: Preferences({
            ...settings,
            PreferenceKey.onlineSummaries: 'true',
          }),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('nothing uploaded'), findsNothing);
      expect(
        find.textContaining('then sent to OpenAI for its summary'),
        findsOneWidget,
      );
    });

    testWidgets('promises a recording only when Record would make one', (
      tester,
    ) async {
      const spec = parakeetTdt06bUltraInt8;
      Future<void> open(ModelTile tile) async {
        await tester.pumpWidget(_app(speech: ModelBundle([tile])));
        await tester.pumpAndSettle();
      }

      await open(ModelTile(status: present(spec)));
      expect(find.textContaining('Press Record to capture'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      await open(ModelTile(status: absent(spec)));
      expect(find.textContaining('not on this phone yet'), findsOneWidget);
      expect(find.textContaining('(640 MB)'), findsOneWidget);
      expect(find.textContaining('Press Record to capture'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      await open(
        ModelTile.overlay(
          ModelTile(status: absent(spec)),
          const ModelDownload(
            spec: spec,
            phase: DownloadPhase.downloading,
            receivedBytes: 1,
          ),
        ),
      );
      expect(find.textContaining('still downloading'), findsOneWidget);
    });

    // The record bar moved to `AppShell`, where it is pinned above the tab bar
    // and therefore present on every destination. A screen that owned its own
    // gave Minutes two of them once the shell landed, and Ask none — so its
    // tests moved to shell_test.dart with it.
  });

  group('populated', () {
    testWidgets('groups under date headers', (tester) async {
      await tester.pumpWidget(_app(recordings: mockMinutes));
      await tester.pumpAndSettle();

      expect(find.text('TUESDAY 21 JULY'), findsOneWidget);
      expect(find.text('MONDAY 20 JULY'), findsOneWidget);
    });

    testWidgets('durations read as scanning values, not clocks',
        (tester) async {
      await tester.pumpWidget(_app(recordings: mockMinutes));
      await tester.pumpAndSettle();

      expect(findReadings(['14:05', '42 min']), findsOneWidget);
      expect(findReadings(['12:40', '6 min']), findsOneWidget);
    });

    testWidgets('an uncomfortably long title wraps to two lines and stops',
        (tester) async {
      await tester.pumpWidget(_app(recordings: mockMinutes));
      await tester.pumpAndSettle();

      final title = tester.widget<Text>(
        find.textContaining('Q3 audit readiness review'),
      );
      expect(title.maxLines, 2);
      expect(title.overflow, TextOverflow.ellipsis);
    });

    testWidgets('a single-word title gets no special case', (tester) async {
      await tester.pumpWidget(_app(recordings: mockMinutes));
      await tester.pumpAndSettle();
      // Below the fold, where a row is not built until it is scrolled to.
      await tester.scrollUntilVisible(
        find.text('Tuesday'),
        200,
        scrollable: _page,
      );
      await tester.pumpAndSettle();
      expect(find.text('Tuesday'), findsOneWidget);
    });

    testWidgets('a row is its name, what it was about, its shape and its '
        'readings, on one edge', (tester) async {
      await tester.pumpWidget(
        _app(
          recordings: [
            summaryOf(
              id: 1,
              gist: 'The wall comes out before the floor goes down.',
              shape: SummaryShape.voiceNote,
              speakerCount: 2,
              importedFrom: 'kitchen.m4a',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final parts = [
        find.text('Kitchen renovation'),
        find.text('The wall comes out before the floor goes down.'),
        find.byType(UtteranceStrip),
        findReadings(['14:05', '9 min', 'voice note', 'imported']),
      ];
      var above = 0.0;
      for (final part in parts) {
        final rect = tester.getRect(part);
        expect(rect.left, MinuteSpace.gutter);
        expect(rect.top, greaterThan(above));
        above = rect.top;
      }
      final gist = tester.widget<Text>(parts[1]);
      expect(gist.maxLines, 2);
      expect(gist.overflow, TextOverflow.ellipsis);
    });

    testWidgets('without a summary nothing stands in for the gist', (
      tester,
    ) async {
      await tester.pumpWidget(_app(recordings: [summaryOf(id: 1)]));
      await tester.pumpAndSettle();
      final row = find.byType(ArchiveRow);
      final below = find.descendant(
        of: row,
        matching: find.byWidgetPredicate(
          (widget) => widget is Text || widget is Readings,
        ),
      );
      expect(
        [
          for (final element in below.evaluate())
            if (element.findAncestorWidgetOfExactType<Readings>() == null)
              element.widget.runtimeType,
        ],
        [Text, Readings],
        reason: 'the title and the readings',
      );
    });

    testWidgets('one that is still called by its time is led by what it was '
        'about', (tester) async {
      final handle = tester.ensureSemantics();
      const about = 'The wall comes out before the floor goes down.';
      await tester.pumpWidget(
        _app(
          recordings: [
            summaryOf(
              id: 1,
              title: '2026-07-21 14:05',
              titleIsAuto: true,
              gist: about,
            ),
            summaryOf(id: 2, title: '2026-07-21 14:05', titleIsAuto: true),
            summaryOf(id: 3, gist: about),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('2026'), findsNothing);
      final [lead, under] = tester.widgetList<Text>(find.text(about)).toList();
      expect(lead.maxLines, 3);
      // A sentence, set as one: not in the weight of a name.
      expect(lead.style?.fontSize, MinuteType.body.fontSize);
      expect(under.style?.fontSize, MinuteType.secondary.fontSize);
      expect(find.text('Recording'), findsOneWidget);
      for (final said in [
        '$about, 9 min, Tuesday 21 July at 14:05',
        'Recording, 9 min, Tuesday 21 July at 14:05',
      ]) {
        expect(find.bySemanticsLabel(said), findsOneWidget);
      }

      // The detail screen is headed with the timestamp: only a name travels.
      expect(tester.widget<Hero>(find.byType(Hero)).tag, 'minute-title-3');
      handle.dispose();
    });

    testWidgets('one voice makes no strip, and the row closes up', (
      tester,
    ) async {
      Future<double> heightWith(int speakers) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          _app(recordings: [summaryOf(id: 1, speakerCount: speakers)]),
        );
        await tester.pumpAndSettle();
        expect(
          find.byType(UtteranceStrip),
          speakers > 1 ? findsOneWidget : findsNothing,
        );
        return tester.getSize(find.byType(ArchiveRow)).height;
      }

      final withStrip = await heightWith(2);
      final without = await heightWith(1);
      expect(without, lessThan(withStrip - MinuteMetrics.sparkHeight));
      expect(await heightWith(0), without);
      expect(without, greaterThanOrEqualTo(MinuteMetrics.touchTarget));
    });

    testWidgets('while it records only the tag is in colour, and its strip is '
        'as long as what was said', (tester) async {
      await tester.pumpWidget(
        _app(
          recordings: [
            summaryOf(
              id: 1,
              state: RecordingLifecycle.recording,
              // As it is in the archive until it is stopped.
              duration: Duration.zero,
            ),
          ],
          bounds: const [
            UtteranceBounds(
              start: Duration(seconds: 3),
              end: Duration(minutes: 4),
              speakerId: null,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('RECORDING'), findsOneWidget);
      expect(find.text('8 turns'), findsOneWidget);
      final colors = MinuteTheme.colorsOf(
        tester.element(find.byType(ArchiveRow)),
      );
      expect(tester.widget<Text>(find.text('14:05')).style?.color, colors.mute);
      expect(
        tester.widget<UtteranceStrip>(find.byType(UtteranceStrip)).total,
        const Duration(minutes: 4),
      );
    });

    testWidgets('a non-ASCII title renders intact', (tester) async {
      await tester.pumpWidget(_app(recordings: mockMinutes));
      await tester.pumpAndSettle();
      expect(find.text('1:1 with Amaranta Villalobos-戸田'), findsOneWidget);
    });

    testWidgets('a failed recording says the audio is kept', (tester) async {
      // Isolated: a builder-backed list does not build off-screen rows, and
      // the failed entry sits below the fold in the full fixture.
      await tester.pumpWidget(
        _app(
          recordings: mockMinutes
              .where((s) => s.recording.state == RecordingLifecycle.failed)
              .toList(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('TRANSCRIPTION FAILED'), findsOneWidget);
    });

    testWidgets('a transcribing recording shows an honest count',
        (tester) async {
      // A vague shimmer would imply we don't know how far along we are, and
      // we do.
      await tester.pumpWidget(
        _app(
          recordings: mockMinutes
              .where(
                (s) => s.recording.state == RecordingLifecycle.transcribing,
              )
              .toList(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('7 turns'), findsOneWidget);
    });

    testWidgets('a kind of conversation is named, and general is not one', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          recordings: [
            _row(RecordingLifecycle.ready, shape: SummaryShape.interview),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(
        findReadings(['14:05', '42 min', 'interview']),
        findsOneWidget,
      );

      for (final shape in [null, SummaryShape.general]) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          _app(recordings: [_row(RecordingLifecycle.ready, shape: shape)]),
        );
        await tester.pumpAndSettle();
        expect(findReadings(['14:05', '42 min']), findsOneWidget);
      }
    });

    testWidgets('cleaning reads as cleaning, not as a summary', (tester) async {
      // It said SUMMARISING, and sent people into a recording to look for a
      // summary nothing was writing.
      await tester.pumpWidget(
        _app(recordings: [_row(RecordingLifecycle.cleaning)]),
      );
      await tester.pumpAndSettle();
      expect(find.text('CLEANING UP'), findsOneWidget);
      expect(find.textContaining('SUMMAR'), findsNothing);
    });

    testWidgets('says WRITING SUMMARY only while a job is active',
        (tester) async {
      final row = _row(RecordingLifecycle.ready);
      final id = row.recording.id;

      await tester.pumpWidget(
        _app(
          recordings: [row],
          summaryJobs: {
            id: SummaryState(recordingId: id, status: SummaryStatus.running),
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('WRITING SUMMARY'), findsOneWidget);
    });

    testWidgets('a finished summary job leaves no working tag',
        (tester) async {
      final row = _row(RecordingLifecycle.ready);
      final id = row.recording.id;

      await tester.pumpWidget(
        _app(
          recordings: [row],
          summaryJobs: {
            id: SummaryState(recordingId: id, status: SummaryStatus.done),
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('WRITING SUMMARY'), findsNothing);
    });

    testWidgets('a row is one merged screen-reader announcement',
        (tester) async {
      await tester.pumpWidget(
        _app(
          recordings: [
            summaryOf(
              id: 1,
              gist: 'The wall comes out.',
              shape: SummaryShape.meeting,
            ),
            summaryOf(id: 2, title: 'Standup', state: RecordingLifecycle.failed),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final handle = tester.ensureSemantics();
      expect(
        tester.getSemantics(
          find.bySemanticsLabel(
            'Kitchen renovation, The wall comes out., 9 min, meeting, '
            'Tuesday 21 July at 14:05',
          ),
        ),
        isSemantics(isButton: true, hasTapAction: true),
      );
      expect(
        find.bySemanticsLabel(
          'Standup, 9 min, Tuesday 21 July at 14:05, transcription failed, '
          'audio kept',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('holding a recording', () {
    late List<String> events;
    late _Exports exports;
    setUp(() {
      events = [];
      exports = _Exports(events);
    });

    Future<_Archive> open(
      WidgetTester tester,
      List<RecordingSummary> recordings, {
      LlmReadiness readiness = LlmReadiness.ready,
      Map<int, SummaryState>? jobs,
      SummaryController Function()? summaries,
      List<Note> notes = const [],
      List<TranscriptSegment> segments = const [],
      FakeModelServer? server,
      Preferences preferences = const Preferences.empty(),
      double textScale = 1,
      List<Override> also = const [],
    }) async {
      final archive = _Archive([...recordings], events);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fakeModelTransfers(),
            ...(server ?? FakeModelServer()).overrides,
            ...indexOverrides(),
            preferencesProvider.overrideWith(
              (ref) => Stream.value(preferences),
            ),
            utteranceBoundsProvider.overrideWith(
              (ref, id) => Stream.value(const []),
            ),
            speakersInProvider.overrideWith((ref, id) => Stream.value(const [])),
            cleanupControllerProvider.overrideWith(_NoCleanup.new),
            deferredTranscriberProvider.overrideWith((ref) async => null),
            llmReadinessProvider.overrideWithValue(readiness),
            recordingsProvider.overrideWith((ref) => archive.watch()),
            recordingRepositoryProvider.overrideWithValue(archive),
            exportServiceProvider.overrideWithValue(exports),
            notesProvider.overrideWith((ref, id) => Stream.value(notes)),
            segmentsProvider.overrideWith((ref, id) => Stream.value(segments)),
            playbackControllerProvider.overrideWith2(
              (id) => _Playback(id, events),
            ),
            summaryControllerProvider.overrideWith(
              summaries ??
                  () => jobs == null
                      ? _SummaryTaps(events)
                      : _FixedSummaryController(jobs),
            ),
            ...also,
          ],
          child: _screen(textScale: textScale),
        ),
      );
      await tester.pumpAndSettle();
      return archive;
    }

    Future<void> hold(WidgetTester tester, String name) async {
      await tester.longPress(find.text(name));
      await tester.pumpAndSettle();
    }

    Future<void> choose(WidgetTester tester, String action) async {
      await hold(tester, 'Kitchen renovation');
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }

    final items = find.byType(PopupMenuItem<VoidCallback>);
    List<String?> offered(WidgetTester tester) => [
      for (final item in tester.widgetList<PopupMenuItem<VoidCallback>>(items))
        (item.child as Text?)?.data,
    ];

    /// The ground a held row stands on.
    Color? ground(WidgetTester tester, String name) {
      final row = tester.widget<AnimatedContainer>(
        find
            .ancestor(
              of: find.text(name),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      return (row.decoration as BoxDecoration?)?.color;
    }

    final done = summaryOf(id: 1, gist: 'It closes.', audioRetained: true);

    testWidgets('offers what finishes by itself, by what there is of it', (
      tester,
    ) async {
      const first = ['Rename', 'Details', 'Export as Markdown'];
      const running = {
        1: SummaryState(recordingId: 1, status: SummaryStatus.running),
      };
      final notSummarised = summaryOf(id: 1, audioRetained: true);
      for (final (why, row, jobs, also, rest) in [
        (
          'all of it there',
          done,
          null,
          const <Override>[],
          ['Export audio', 'Rewrite summary', 'Delete'],
        ),
        (
          'no audio kept',
          summaryOf(id: 1, gist: 'It closes.'),
          null,
          const <Override>[],
          ['Rewrite summary', 'Delete'],
        ),
        (
          'still transcribing',
          summaryOf(
            id: 1,
            audioRetained: true,
            state: RecordingLifecycle.transcribing,
          ),
          null,
          const <Override>[],
          ['Export audio', 'Delete'],
        ),
        (
          'no summary',
          notSummarised,
          null,
          const <Override>[],
          ['Export audio', 'Write summary', 'Delete'],
        ),
        (
          'a summary on its way',
          notSummarised,
          running,
          const <Override>[],
          ['Export audio', 'Delete'],
        ),
        (
          'being transcribed again',
          done,
          null,
          [retranscribeProvider.overrideWith(_Retranscribing.new)],
          ['Export audio', 'Delete'],
        ),
      ]) {
        await open(tester, [row], jobs: jobs, also: also);
        await hold(tester, 'Kitchen renovation');
        expect(offered(tester), [...first, ...rest], reason: why);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('offers neither Delete nor a summary while it is being made', (
      tester,
    ) async {
      final unfinished = summaryOf(id: 1, state: RecordingLifecycle.recording);
      const made = ['Rename', 'Details', 'Export as Markdown'];
      for (final (why, recorder, rest) in [
        (
          'the microphone is open for it',
          const RecordCapturing(
            CaptureState(status: CaptureStatus.recording, recordingId: 1),
          ),
          const <String>[],
        ),
        // Nothing sets such a row right, so it has to be possible to delete it.
        (
          'the app was killed in the middle of it',
          const RecordIdle(),
          const ['Write summary', 'Delete'],
        ),
      ]) {
        await open(
          tester,
          [unfinished],
          also: [
            captureControllerProvider.overrideWith(() => _Recorder(recorder)),
          ],
        );
        await hold(tester, 'Kitchen renovation');
        expect(offered(tester), [...made, ...rest], reason: why);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('offers no summary where nothing can write one', (
      tester,
    ) async {
      await open(tester, [done], readiness: LlmReadiness.unsupportedDevice);
      await hold(tester, 'Kitchen renovation');
      expect(offered(tester), [
        'Rename',
        'Details',
        'Export as Markdown',
        'Export audio',
        'Delete',
      ]);
    });

    testWidgets('names the online model, and fits a narrow phone with large '
        'text', (tester) async {
      tester.view
        ..physicalSize = const Size(360, 720)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final server = FakeModelServer();
      await server.keyFor(openAiOrigin).write('sk-test');
      await open(
        tester,
        [done],
        server: server,
        textScale: 2,
        preferences: Preferences({
          PreferenceKey.onlineProvider: OnlineProvider.openAi.stored,
          PreferenceKey.modelFor(OnlineProvider.openAi): 'gpt-5.1',
        }),
      );
      await hold(tester, 'Kitchen renovation');
      expect(tester.takeException(), isNull);
      expect(find.text('Rewrite summary on this phone'), findsOneWidget);
      final wrapped = tester.getRect(
        find.text('Rewrite summary on this phone'),
      );
      expect(
        tester.getRect(find.text('Summarize with OpenAI')).top - wrapped.bottom,
        greaterThanOrEqualTo(MinuteSpace.lg),
        reason: 'two labels of two lines each have to read as two',
      );
      await tester.tap(find.text('Summarize with OpenAI'));
      await tester.pumpAndSettle();
      expect(events, ['summarize 1 online']);
    });

    testWidgets('each does what it says', (tester) async {
      await open(tester, [done]);
      for (final (action, event) in [
        ('Export as Markdown', 'markdown 1'),
        ('Export audio', 'audio 1'),
        ('Rewrite summary', 'summarize 1 phone'),
      ]) {
        events.clear();
        await choose(tester, action);
        expect(events, [event]);
        expect(items, findsNothing);
      }
    });

    testWidgets('an export that fails says so', (tester) async {
      exports.failure = const AppFailure(FailureKind.io, 'No room for it.');
      await open(tester, [done]);
      await choose(tester, 'Export as Markdown');
      expect(find.text('No room for it.'), findsOneWidget);
    });

    group('a summary asked for here that fails', () {
      final bar = find.byType(SnackBar);
      String? said(WidgetTester tester) =>
          (tester.widget<SnackBar>(bar).content as Text).data;

      testWidgets("says so once, with the recording's name and the words of its "
          'own screen', (tester) async {
        final notSummarised = summaryOf(id: 1);
        for (final (row, action, failure, words) in [
          (
            notSummarised,
            'Write summary',
            const AppFailure(FailureKind.engineFailed, 'It broke.'),
            '“Kitchen renovation” was not summarized. It broke.',
          ),
          (
            done,
            'Rewrite summary',
            const AppFailure(FailureKind.needsSetup, 'The key was refused.'),
            '“Kitchen renovation” was not summarized again. '
                'The key was refused.',
          ),
          (
            notSummarised,
            'Write summary',
            const AppFailure(FailureKind.serviceBusy, 'Too much to do.'),
            '“Kitchen renovation” was not summarized. Too much to do.',
          ),
          (
            notSummarised,
            'Write summary',
            const AppFailure(FailureKind.cancelled, 'The model was changed.'),
            '“Kitchen renovation” was not summarized. The model was changed.',
          ),
        ]) {
          final jobs = _SummaryJobs();
          final job = jobs.asked[1] = Completer();
          await open(tester, [row], summaries: () => jobs);
          await choose(tester, action);
          expect(bar, findsNothing, reason: 'it is being written');

          job.complete(failure);
          await tester.pumpAndSettle();
          expect(said(tester), words);

          await tester.pump(const Duration(seconds: 5));
          await tester.pumpAndSettle();
          expect(bar, findsNothing, reason: 'and it is not said again');
          await tester.pumpWidget(const SizedBox());
        }
      });

      testWidgets('says so when its row has been scrolled away', (
        tester,
      ) async {
        final jobs = _SummaryJobs();
        final job = jobs.asked[1] = Completer();
        await open(tester, [
          summaryOf(id: 1),
          for (var id = 2; id < 40; id++) summaryOf(id: id, title: 'Walk $id'),
        ], summaries: () => jobs);
        await choose(tester, 'Write summary');
        await tester.drag(_page, const Offset(0, -3000));
        await tester.pumpAndSettle();
        expect(find.text('Kitchen renovation'), findsNothing);

        job.complete(const AppFailure(FailureKind.engineFailed, 'It broke.'));
        await tester.pumpAndSettle();
        expect(said(tester), contains('“Kitchen renovation”'));
      });

      testWidgets('is said of the real job too', (tester) async {
        await open(
          tester,
          [summaryOf(id: 1)],
          summaries: SummaryController.new,
          also: [summaryServiceProvider.overrideWith((ref) async => null)],
        );
        await choose(tester, 'Write summary');
        expect(
          said(tester),
          '“Kitchen renovation” was not summarized. '
          'The summary model is not on this device yet.',
        );
      });

      testWidgets('is not said of one nobody asked for here, nor of one that '
          'did not start', (tester) async {
        const broke = AppFailure(FailureKind.engineFailed, 'It broke.');
        final jobs = _SummaryJobs();
        await open(tester, [summaryOf(id: 1)], summaries: () => jobs);
        // The queue's.
        jobs.end(1, broke);
        await tester.pumpAndSettle();
        expect(bar, findsNothing);

        // Its failure is still there, and is not the answer to this tap.
        await choose(tester, 'Write summary');
        expect(bar, findsNothing);

        final written = jobs.asked[1] = Completer();
        await choose(tester, 'Write summary');
        written.complete(null);
        await tester.pumpAndSettle();
        expect(bar, findsNothing);
      });
    });

    testWidgets('Details reads what the list does not have', (tester) async {
      await open(
        tester,
        [done],
        notes: [
          Note(
            id: 1,
            uuid: 'n1',
            recordingId: 1,
            title: 'Summary',
            body: 'It closes.',
            kind: NoteKind.summary,
            generatedBy: 'gpt-5.1',
            generatedOn: 'OpenAI',
            generatedAt: DateTime(2026, 7, 21, 15),
            updatedAt: DateTime(2026, 7, 21, 15),
          ),
        ],
      );
      await choose(tester, 'Details');
      expect(find.text('Imported from'), findsNothing);
      expect(find.text('Tuesday 21 July 2026, 14:05'), findsOneWidget);
      expect(find.textContaining('on OpenAI'), findsOneWidget);
    });

    testWidgets('Rename changes the row where it is', (tester) async {
      final archive = await open(tester, [done]);
      await choose(tester, 'Rename');
      final field = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(
        tester.widget<TextField>(field).controller?.text,
        'Kitchen renovation',
      );
      await tester.enterText(field, 'The new kitchen');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(events, ['rename 1 "The new kitchen"']);
      expect(find.text('The new kitchen'), findsOneWidget);
      expect(find.byType(MinuteDetailScreen), findsNothing);

      archive.error = StateError('disk full');
      await hold(tester, 'The new kitchen');
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(field, 'Another');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.textContaining("Couldn't rename"), findsOneWidget);
      expect(find.text('The new kitchen'), findsOneWidget);
    });

    testWidgets('Delete takes the row away at once, and Undo brings it back', (
      tester,
    ) async {
      await open(tester, [done, summaryOf(id: 2, title: 'Standup')]);
      await choose(tester, 'Delete');
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(MinutesScreen), findsOneWidget);
      expect(find.text('Kitchen renovation'), findsNothing);
      expect(find.text('Standup'), findsOneWidget);
      expect(find.text('Deleted “Kitchen renovation”'), findsOneWidget);
      expect(events, ['stop 1', 'delete 1']);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(events, ['stop 1', 'delete 1', 'restore 1']);
      expect(find.text('Kitchen renovation'), findsOneWidget);
    });

    testWidgets('a delete that fails leaves the row and says so', (
      tester,
    ) async {
      final archive = await open(tester, [done]);
      archive.error = StateError('disk full');
      await choose(tester, 'Delete');
      expect(find.text('Kitchen renovation'), findsOneWidget);
      expect(find.textContaining("Couldn't delete"), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('marks the row its menu is of, and answers the hold once', (
      tester,
    ) async {
      final felt = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await open(tester, [done, summaryOf(id: 2, title: 'Standup')]);

      await hold(tester, 'Kitchen renovation');
      expect(tester.getSize(items.first).height, MinuteMetrics.touchTarget);
      final ridge = MinuteTheme.colorsOf(
        tester.element(find.byType(MinutesScreen)),
      ).ridge;
      expect(felt, hasLength(1));
      expect(ground(tester, 'Kitchen renovation'), ridge);
      expect(ground(tester, 'Standup')?.a, 0);

      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(items, findsNothing);
      expect(ground(tester, 'Kitchen renovation')?.a, 0);
      expect(events, isEmpty);
    });

    testWidgets('a tap still opens it, and a scroll opens nothing', (
      tester,
    ) async {
      await open(tester, [
        done,
        for (var id = 2; id < 20; id++) summaryOf(id: id, title: 'Standup $id'),
      ]);
      final finger = await tester.startGesture(
        tester.getCenter(find.text('Standup 4')),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await finger.moveBy(const Offset(0, -60));
      await tester.pump(const Duration(seconds: 1));
      await finger.up();
      await tester.pumpAndSettle();
      expect(items, findsNothing);
      expect(find.byType(MinuteDetailScreen), findsNothing);

      await tester.tap(find.text('Standup 4'));
      await tester.pumpAndSettle();
      expect(items, findsNothing);
      expect(find.byType(MinuteDetailScreen), findsOneWidget);
    });

    testWidgets('a screen reader has the same actions on the row', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(tester, [done]);
      final row = tester.getSemantics(
        find.bySemanticsLabel(RegExp('^Kitchen renovation, It closes.')),
      );
      const labels = [
        'Rename',
        'Details',
        'Export as Markdown',
        'Export audio',
        'Rewrite summary',
        'Delete',
      ];
      expect(
        row,
        isSemantics(
          isButton: true,
          hasTapAction: true,
          customActions: [
            for (final label in labels) CustomSemanticsAction(label: label),
          ],
        ),
      );

      tester.binding.performSemanticsAction(
        SemanticsActionEvent(
          type: SemanticsAction.customAction,
          viewId: tester.view.viewId,
          nodeId: row.id,
          arguments: CustomSemanticsAction.getIdentifier(
            const CustomSemanticsAction(label: 'Delete'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(events, ['stop 1', 'delete 1']);
      handle.dispose();
    });
  });

  group('people and topics', () {
    final button = find.byTooltip('People and topics');

    testWidgets('have a button once there are any', (tester) async {
      await tester.pumpWidget(_app(recordings: mockMinutes));
      await tester.pumpAndSettle();
      expect(button, findsNothing);
      await tester.pumpWidget(const SizedBox());

      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          recordings: mockMinutes,
          entries: [entryOf(kind: WikiKind.topic, name: 'Harbour')],
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      expect(
        tester.getCenter(button).dx,
        lessThan(tester.getCenter(find.byTooltip('Import audio')).dx),
        reason: 'the first of the four',
      );
      expect(
        tester.getSemantics(button),
        isSemantics(
          tooltip: 'People and topics',
          isButton: true,
          hasTapAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('and while the first are being read', (tester) async {
      await tester.pumpWidget(
        _app(
          recordings: mockMinutes,
          index: const IndexState(phase: IndexPhase.reading, total: 1),
        ),
      );
      await tester.pumpAndSettle();
      expect(button, findsOneWidget);
    });
  });

  testWidgets('the to-dos have a button before there are any', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('To do'));
    await tester.pumpAndSettle();
    expect(find.byType(ToDoScreen), findsOneWidget);
  });

  testWidgets('the header fits a narrow phone with large text: its name on one '
      'line, and the ways out apart and big enough', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        recordings: mockMinutes,
        entries: [entryOf(kind: WikiKind.topic, name: 'Harbour')],
        textScale: 2,
      ),
    );
    await tester.pumpAndSettle();

    final title = find.text('Recordings');
    expect(tester.renderObject<RenderParagraph>(title).didExceedMaxLines, isFalse);
    expect(
      tester
          .renderObject<RenderParagraph>(title)
          .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 'Recordings'.length),
          ),
      hasLength(1),
    );
    var right = tester.getRect(title).right;
    for (final label in [
      'People and topics',
      'To do',
      'Import audio',
      'Settings',
    ]) {
      final rect = tester.getRect(find.byTooltip(label));
      expect(rect.left, greaterThanOrEqualTo(right));
      expect(rect.shortestSide, greaterThanOrEqualTo(48));
      right = rect.right;
    }
    expect(right, lessThanOrEqualTo(360));
  });

  group('accessibility', () {
    testWidgets('survives 1.5x text scale', (tester) async {
      // Part of the definition of done for every screen, not an audit after.
      await tester.pumpWidget(_app(recordings: mockMinutes, textScale: 1.5));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('survives 2.0x text scale', (tester) async {
      await tester.pumpWidget(_app(recordings: mockMinutes, textScale: 2.0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders with reduced motion', (tester) async {
      await tester.pumpWidget(
        _app(recordings: mockMinutes, reduceMotion: true),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Platform sync'), findsOneWidget);
    });

testWidgets('there are no cards and no shadows', (tester) async {
      // Depth is surface tint steps. This is the strongest defence against
      // the floating-cards-on-white look every generated UI converges on.
      await tester.pumpWidget(_app(recordings: mockMinutes));
      await tester.pumpAndSettle();

      expect(find.byType(Card), findsNothing);
      final decorated = tester.widgetList<Container>(find.byType(Container));
      for (final container in decorated) {
        final decoration = container.decoration;
        if (decoration is BoxDecoration) {
          expect(
            decoration.boxShadow,
            anyOf(isNull, isEmpty),
            reason: 'no shadows outside modal sheets',
          );
        }
      }
    });

    testWidgets('grouping is carried by surface steps, not by rules', (
      tester,
    ) async {
      // The depth grammar changed with the redesign, and this is the
      // assertion that pins it. Previously a hairline sat between every row,
      // which meant the rules carried no information — a separator that
      // appears between all things says nothing about any of them. Grouping
      // is now spacing plus the `panel`/`ridge` tint steps, so the archive
      // list draws no dividers at all.
      await tester.pumpWidget(_app(recordings: mockMinutes));
      await tester.pumpAndSettle();
      expect(find.byType(Divider), findsNothing);
    });
  });
}
