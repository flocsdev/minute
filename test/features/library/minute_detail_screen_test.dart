/// The detail screen's state matrix.
///
/// The design rule under test throughout: a brass band claims a machine wrote
/// something. It may only appear when one has, or is doing so right now. An
/// empty brass band would be a lie told in the design system's own grammar
/// (`docs/design/00-system.md`).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/app/theme/tokens.dart';
import 'package:minute/shared/motion.dart';
import 'package:minute/shared/widgets/surfaces.dart';
import 'package:minute/shared/widgets/utterance_strip.dart';
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/capture/asr/deferred_transcriber.dart';
import 'package:minute/features/capture/background/recording_keep_alive.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/capture/capture_session.dart';
import 'package:minute/features/cleanup/cleanup_service.dart';
import 'package:minute/features/cleanup/summary_queue.dart';
import 'package:minute/features/cleanup/summary_service.dart';
import 'package:minute/features/cleanup/summary_shape.dart';
import 'package:minute/features/library/minute_status.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/library/ui/minute_detail_screen.dart';
import 'package:minute/features/library/ui/transcript_turn_row.dart';
import 'package:minute/features/playback/playback_controller.dart';
import 'package:minute/features/playback/ui/transport.dart';
import 'package:minute/features/todo/to_do.dart';
import 'package:minute/features/todo/ui/to_do_box.dart';
import 'package:minute/features/todo/ui/to_do_screen.dart';

import '../../support/fake_model_server.dart';
import '../../support/index.dart';
import '../../support/to_dos.dart';

/// The real controller subscribes to a `CleanupService` that needs a model on
/// disk. The screen is what is under test here.
class _StubCleanupController extends CleanupController {
  _StubCleanupController(this._state);

  final Map<int, CleanupProgress> _state;

  @override
  Map<int, CleanupProgress> build() => _state;

  @override
  Future<Result<void>> reclean(int recordingId) async {
    recleaned.add(recordingId);
    return const Ok(null);
  }

  final List<int> recleaned = <int>[];
}

/// The real controller subscribes to a `SummaryService` that needs a model on
/// disk; this one holds a fixed job state and records taps.
class _StubSummaryController extends SummaryController {
  _StubSummaryController(this._state);

  final Map<int, SummaryState> _state;

  @override
  Map<int, SummaryState> build() => _state;

  @override
  Future<void> summarize(
    int recordingId, {
    SummaryShape? as,
    SummaryPlace place = SummaryPlace.automatic,
  }) async {
    (place == SummaryPlace.online ? writtenOnline : written).add(recordingId);
    places.add(place);
    if (as != null) shapes.add(as);
  }

  final List<int> written = <int>[];
  final List<int> writtenOnline = <int>[];

  /// Where each was asked for.
  final List<SummaryPlace> places = [];

  /// The shapes a rewrite was asked for.
  final List<SummaryShape> shapes = [];

  /// A job the queue started by itself.
  void begin(SummaryState job) => state = {...state, job.recordingId: job};
}

/// One that fails as soon as it is asked for.
class _FailingSummaryController extends _StubSummaryController {
  _FailingSummaryController(this._failure) : super(const {});

  final AppFailure _failure;

  @override
  Future<void> summarize(
    int recordingId, {
    SummaryShape? as,
    SummaryPlace place = SummaryPlace.automatic,
  }) async => begin(
    SummaryState(
      recordingId: recordingId,
      status: SummaryStatus.failed,
      failure: _failure,
      place: place,
    ),
  );
}

/// The recorder in one state.
class _Recorder extends CaptureController {
  _Recorder(this._state);

  final RecordUiState _state;

  @override
  RecordUiState build() => _state;
}

/// A replay that ends as told. The screen reads its result, nothing else.
class _StubTranscriber extends Fake implements DeferredTranscriber {
  _StubTranscriber(this.result);

  final Result<void> result;

  @override
  Future<Result<void>> transcribe(
    int recordingId,
    AsrModelPaths modelPaths, {
    bool replace = false,
  }) async => result;
}

class _StubSummaryQueue extends Fake implements SummaryQueue {
  int drains = 0;

  @override
  Future<void> drain() async => drains++;
}

/// The archive as the menu sees it: what is deleted, and whose audio went.
class _Archive extends Fake implements RecordingRepository {
  /// Everything that happened, in order. Shared with [_StubPlayback].
  final List<String> events = [];

  /// Set to make every write fail.
  Object? error;

  void _write(String event) {
    if (error case final error?) throw error;
    events.add(event);
  }

  @override
  Future<void> softDelete(int recordingId) async =>
      _write('delete $recordingId');

  @override
  Future<void> restore(int recordingId) async => _write('restore $recordingId');

  @override
  Future<void> discardAudio(int recordingId) async =>
      _write('discard $recordingId');

  @override
  Future<void> setSummaryShape(int recordingId, SummaryShape shape) async =>
      _write('shape $recordingId ${shape.name}');

  @override
  Future<void> writeUserNote(int recordingId, String text) async =>
      _write('note $recordingId "$text"');

  @override
  Future<void> correctSegment({
    required int recordingId,
    required int segmentId,
    required String text,
  }) async => _write('correct $recordingId/$segmentId "$text"');

  @override
  Future<void> renameSpeaker(int speakerId, String name) async =>
      _write('rename $speakerId "$name"');

  @override
  Future<void> mergeSpeakers({
    required int fromId,
    required int intoId,
  }) async => _write('merge $fromId into $intoId');
}

/// Top to bottom, in the order given.
final Matcher isSorted = predicate<List<double>>(
  (at) => [
    for (var i = 1; i < at.length; i++) at[i] > at[i - 1],
  ].every((below) => below),
  'is in this order down the screen',
);

class _StubPlayback extends PlaybackController {
  _StubPlayback(this._events, super.recordingId);

  final List<String> _events;

  @override
  PlaybackState build() => const PlaybackIdle();

  @override
  Future<void> stop() async => _events.add('stop $recordingId');
}

/// A player that is somewhere, and remembers where it was sent.
class _LoadedPlayback extends PlaybackController {
  _LoadedPlayback(super.recordingId, {this.at});

  final Duration? at;
  final List<Duration?> played = [];

  @override
  PlaybackState build() => switch (at) {
    null => const PlaybackIdle(),
    final at => PlaybackReady(
      position: at,
      duration: const Duration(minutes: 42),
      playing: true,
    ),
  };

  @override
  Future<void> playFrom(Duration? at) async => played.add(at);

  void moveTo(Duration position) => state = PlaybackReady(
    position: position,
    duration: const Duration(minutes: 42),
    playing: true,
  );
}

/// A player asked for one line at a time, and for nothing else.
class _LinePlayback extends PlaybackController {
  _LinePlayback(super.recordingId);

  final List<PlayedLine> played = [];
  int stops = 0;

  @override
  PlaybackState build() => const PlaybackIdle();

  @override
  Future<void> playLine(PlayedLine line) async {
    played.add(line);
    at(line);
  }

  @override
  Future<void> stopLine() async {
    stops++;
    at(null, playing: false);
  }

  void at(PlayedLine? line, {bool playing = true}) => show(
    PlaybackReady(
      position: line?.from ?? Duration.zero,
      duration: const Duration(minutes: 42),
      playing: playing,
      line: line,
    ),
  );

  void show(PlaybackState next) => state = next;
}

Recording _recording({
  RecordingLifecycle state = RecordingLifecycle.ready,
  String? errorMessage,
  bool audioRetained = false,
  int? audioBytes,
  String? llmModelId,
  bool summaryPending = false,
  SummaryShape? summaryShape,
  Duration duration = const Duration(minutes: 42),
}) => Recording(
  id: 1,
  uuid: 'r1',
  title: 'Platform sync',
  startedAt: DateTime(2026, 7, 21, 14, 30),
  endedAt: DateTime(2026, 7, 21, 15, 12),
  duration: duration,
  kind: RecordingKind.meeting,
  audioPath: audioRetained ? '/tmp/audio.wav' : null,
  audioRetained: audioRetained,
  audioBytes: audioBytes,
  asrModelId: 'sensevoice-small-int8-2025-09-09',
  effectiveSampleRate: 16000,
  state: state,
  errorMessage: errorMessage,
  llmModelId: llmModelId,
  summaryPending: summaryPending,
  summaryShape: summaryShape,
);

TranscriptSegment _segment(
  int idx,
  String text, {
  String? cleaned,
  bool isGap = false,
  int? speakerId,
}) => TranscriptSegment(
  id: idx,
  recordingId: 1,
  idx: idx,
  start: Duration(seconds: idx * 30),
  end: Duration(seconds: idx * 30 + 28),
  text: text,
  cleanedText: cleaned,
  confidence: null,
  isGap: isGap,
  source: SegmentSource.offline,
  speakerId: speakerId,
);

Speaker _speaker(int id, String? name) => Speaker(
  id: id,
  uuid: 'spk-$id',
  displayName: name,
  isSelf: false,
  updateCount: 3,
  embeddingModelId: 'campplus-sv-en-voxceleb-16k',
);

Note _note(
  NoteKind kind,
  String body, {
  String? generatedBy,
  String? generatedOn,
  String? title,
}) => Note(
  id: kind.index,
  uuid: 'n${kind.index}',
  recordingId: 1,
  title: title ?? (kind == NoteKind.summary ? 'Summary' : 'To do'),
  body: body,
  kind: kind,
  generatedBy: generatedBy,
  generatedOn: generatedOn,
  generatedAt: generatedBy == null ? null : DateTime(2026, 7, 21, 15, 13),
  updatedAt: DateTime(2026, 7, 21, 15, 13),
);

Widget _app({
  Recording? recording,
  Recording? live,
  List<TranscriptSegment> segments = const [],
  List<Note> notes = const [],
  LlmReadiness readiness = LlmReadiness.ready,
  CleanupProgress? cleanup,
  List<Speaker> speakers = const [],

  /// Named voices this recording does not have.
  List<Speaker> known = const [],

  /// Who the Index found in the recording.
  Stream<List<EntryWithAliases>>? people,
  double textScale = 1.0,
  bool reduceMotion = false,
  bool transcriptionRunning = false,
  SummaryState? summaryJob,
  bool recleaning = false,
  _StubSummaryController? summaryController,
  _StubCleanupController? cleanupController,
  _StubTranscriber? transcriber,
  _StubSummaryQueue? summaryQueue,
  _Archive? archive,
  bool pushed = false,
  Preferences preferences = const Preferences.empty(),
  FakeModelServer? server,
  DetailView? view,
  int? focusSegmentId,
  PlaybackController Function()? playback,
  MediaQueryData media = const MediaQueryData(),
  FakeToDos? toDos,
  RecordUiState recorder = const RecordIdle(),
}) {
  final subject = recording ?? _recording();
  return ProviderScope(
    overrides: [
      // The live row. The screen re-reads it rather than trusting the copy it
      // was pushed with; here the copy *is* the live row.
      recordingProvider.overrideWith((ref, id) => live ?? subject),
      captureControllerProvider.overrideWith(() => _Recorder(recorder)),
      summaryControllerProvider.overrideWith(
        () =>
            summaryController ??
            _StubSummaryController(
              summaryJob == null ? const {} : {summaryJob.recordingId: summaryJob},
            ),
      ),
      cleanupRunningProvider.overrideWith((ref, id) => recleaning),
      preferencesProvider.overrideWith((ref) => Stream.value(preferences)),
      ...?server?.overrides,
      segmentsProvider.overrideWith((ref, id) => Stream.value(segments)),
      notesProvider.overrideWith((ref, id) => Stream.value(notes)),
      toDoRepositoryProvider.overrideWithValue(toDos ?? FakeToDos()),
      llmReadinessProvider.overrideWithValue(readiness),
      speakersInProvider.overrideWith((ref, id) => Stream.value(speakers)),
      allSpeakersProvider.overrideWith(
        (ref) => Stream.value([...speakers, ...known]),
      ),
      peopleInProvider.overrideWith(
        (ref, id) => people ?? Stream.value(const []),
      ),
      cleanupControllerProvider.overrideWith(
        () =>
            cleanupController ??
            _StubCleanupController(
              cleanup == null ? const {} : {cleanup.recordingId: cleanup},
            ),
      ),
      // `transcribing` means a deferred replay, and only a deferred replay.
      // Whether a job is actually behind it is the difference between showing
      // progress and offering to restart it.
      transcriptionRunningProvider.overrideWith(
        (ref, id) => transcriptionRunning,
      ),
      if (transcriber != null) ...[
        deferredTranscriberProvider.overrideWith((ref) async => transcriber),
        asrModelPathsProvider.overrideWith(
          (ref) async => AsrModelPaths.senseVoice(
            modelId: 'sensevoice-small-int8-2024-07-17',
            modelPath: '/models/model.int8.onnx',
            tokensPath: '/models/tokens.txt',
            vadModelPath: '/models/silero_vad.onnx',
          ),
        ),
        processingKeepAliveProvider.overrideWithValue(
          const NoopProcessingKeepAlive(),
        ),
        embeddingQueueProvider.overrideWith((ref) async => null),
      ],
      if (summaryQueue != null)
        summaryQueueProvider.overrideWithValue(summaryQueue),
      if (archive != null) ...[
        recordingRepositoryProvider.overrideWithValue(archive),
        if (playback == null)
          playbackControllerProvider(
            subject.id,
          ).overrideWith(() => _StubPlayback(archive.events, subject.id)),
      ],
      if (playback != null)
        playbackControllerProvider(subject.id).overrideWith(playback),
    ],
    child: MediaQuery(
      data: media.copyWith(
        textScaler: TextScaler.linear(textScale),
        disableAnimations: reduceMotion,
      ),
      child: MaterialApp(
        theme: MinuteTheme.light(),
        home: pushed
            ? _Library(recording: subject)
            : MinuteDetailScreen(
                recording: subject,
                initialView: view,
                focusSegmentId: focusSegmentId,
              ),
      ),
    ),
  );
}

/// Somewhere to have come from, and to land on when the screen closes.
class _Library extends StatelessWidget {
  const _Library({required this.recording});

  final Recording recording;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: TextButton(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MinuteDetailScreen(recording: recording),
        ),
      ),
      child: const Text('the archive'),
    ),
  );
}

/// Every brass-coloured `Text` on screen, which is how the "a machine wrote
/// this" mark is detected without depending on a specific label.
/// Every machine-authorship marker on screen.
///
/// The marker used to be a colour (brass). It is now a [Tag] — a mono label in
/// a chip — because the redesign reserves hue for machine *state* and speaker
/// identity, and "a model wrote this" is neither. A structural marker also
/// survives greyscale and a screenshot, which a tint never did.
Iterable<Tag> _machineMarkers(WidgetTester tester) =>
    tester.widgetList<Tag>(find.byType(Tag));


/// The name above a turn, which is the one that opens the rename sheet.
///
/// Scoped for the same reason as [_inSheet]: the legend under the strip writes
/// the same name the same way.
Finder _nameOverTurn(String name) => find.descendant(
  of: find.descendant(
    of: find.byType(TranscriptTurnRow),
    matching: find.byWidgetPredicate(
      (w) => w is Pressable && w.semanticLabel == 'Rename $name',
    ),
  ),
  matching: find.text(name),
);

/// Scopes a finder to the open speaker sheet.
///
/// The masthead now carries a speaker legend naming everyone in the recording,
/// so a bare `find.text('Maya Okonkwo')` matches the legend behind the sheet as
/// well as the merge option inside it. Ambiguous by design rather than by
/// accident — both are wanted on screen.
Finder _inSheet(String text) => find.descendant(
  of: find.byType(BottomSheet),
  matching: find.text(text),
);

void main() {
  group('no summary yet', () {
    testWidgets('offers to write one where the block will appear',
        (tester) async {
      await tester.pumpWidget(_app(segments: [_segment(0, 'THE AUDIT CLOSES')]));
      await tester.pumpAndSettle();

      expect(find.text('Write summary'), findsOneWidget);
    });

    testWidgets('renders no machine-authorship marker at all', (tester) async {
      // The rule: a band says a machine wrote something here. Before it has,
      // that is a lie in the design system's own grammar.
      await tester.pumpWidget(_app(segments: [_segment(0, 'THE AUDIT CLOSES')]));
      await tester.pumpAndSettle();

      expect(_machineMarkers(tester), isEmpty);
    });

    testWidgets('a device with no LLM is told plainly, with no dead action',
        (tester) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.summary,
          segments: [_segment(0, 'THE AUDIT CLOSES')],
          readiness: LlmReadiness.unsupportedDevice,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('more memory than this device has'),
          findsOneWidget);
      expect(find.textContaining('Recording and transcription work'),
          findsOneWidget);
      expect(find.text('Write summary'), findsNothing);
    });
  });

  group('summary present', () {
    testWidgets('marks generated text without tinting the body', (tester) async {
      await tester.pumpWidget(
        _app(
          segments: [_segment(0, 'THE AUDIT CLOSES')],
          notes: [
            _note(
              NoteKind.summary,
              'The audit closes on the 23rd.',
              generatedBy: 'qwen3-1.7b-q4-k-m',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SUMMARY'), findsOneWidget);
      expect(find.text('Written on this device'), findsOneWidget);

      // Brass at 4.31:1 fails the 4.5:1 body floor. The label may be brass;
      // the prose may not (decision G4).
      final body = tester.widget<Text>(
        find.text('The audit closes on the 23rd.'),
      );
      expect(body.style?.color, MinuteColors.light.text);
      expect(body.style?.color, isNot(MinuteColors.light.mute));
    });

    testWidgets('has a box in front of each to-do, and in front of nothing '
        'else', (tester) async {
      await tester.pumpWidget(
        _app(
          notes: [
            _note(NoteKind.summary, 'Short.', generatedBy: 'qwen3-1.7b-q4-k-m'),
            _note(
              NoteKind.keyPoints,
              'The audit moves',
              title: 'Decided',
              generatedBy: 'qwen3-1.7b-q4-k-m',
            ),
            _note(
              NoteKind.actionItems,
              'Devrim — confirm audit close date (Thu)\nMaya — brief the team',
              generatedBy: 'qwen3-1.7b-q4-k-m',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('TO DO'), findsOneWidget);
      // The line as the summary has it, with its name: nothing groups it here.
      expect(
        find.text('Devrim — confirm audit close date (Thu)'),
        findsOneWidget,
      );
      expect(find.text('Maya — brief the team'), findsOneWidget);
      expect(find.byType(ToDoBox), findsNWidgets(2));
    });

    testWidgets('a to-do is ticked off and opened again', (tester) async {
      final toDos = FakeToDos();
      await tester.pumpWidget(
        _app(
          toDos: toDos,
          notes: [
            _note(NoteKind.summary, 'Short.', generatedBy: 'q'),
            _note(NoteKind.actionItems, 'Tell Maya\nBook it', generatedBy: 'q'),
          ],
        ),
      );
      await tester.pumpAndSettle();
      Color? colorOf(String line) =>
          tester.widget<Text>(find.text(line)).style?.color;
      expect(colorOf('Book it'), MinuteColors.light.text);

      await tester.tap(find.byType(ToDoBox).last);
      await tester.pumpAndSettle();
      expect(toDos.done.keys, [toDoId(1, 'Book it')]);
      expect(tester.widget<ToDoBox>(find.byType(ToDoBox).last).done, isTrue);
      expect(tester.widget<ToDoBox>(find.byType(ToDoBox).first).done, isFalse);
      expect(colorOf('Book it'), MinuteColors.light.mute);

      await tester.tap(find.byType(ToDoBox).last);
      await tester.pumpAndSettle();
      expect(toDos.done, isEmpty);
      expect(colorOf('Book it'), MinuteColors.light.text);
    });

    testWidgets('a tick that could not be saved is not shown, and is said', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          toDos: FakeToDos()..writeError = StateError('disk full'),
          notes: [
            _note(NoteKind.summary, 'Short.', generatedBy: 'q'),
            _note(NoteKind.actionItems, 'Book it', generatedBy: 'q'),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ToDoBox));
      await tester.pumpAndSettle();
      expect(
        find.text("Couldn't mark it as done. Try again."),
        findsOneWidget,
      );
      expect(tester.widget<ToDoBox>(find.byType(ToDoBox)).done, isFalse);
    });

    testWidgets('leads to the to-dos of all recordings', (tester) async {
      await tester.pumpWidget(
        _app(
          notes: [
            _note(NoteKind.summary, 'Short.', generatedBy: 'q'),
            _note(NoteKind.actionItems, 'Book it', generatedBy: 'q'),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('All to-dos'));
      await tester.pumpAndSettle();
      expect(find.byType(ToDoScreen), findsOneWidget);
    });

    testWidgets('a screen reader hears a to-do once, as a checkbox', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          toDos: FakeToDos(done: {toDoId(1, 'Book it'): DateTime(2026, 7, 22)}),
          notes: [
            _note(NoteKind.summary, 'Short.', generatedBy: 'q'),
            _note(NoteKind.actionItems, 'Book it', generatedBy: 'q'),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Book it'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Book it')),
        isSemantics(hasCheckedState: true, isChecked: true, hasTapAction: true),
      );
      semantics.dispose();
    });

    testWidgets('a list item is marked on its first line, at any text size', (
      tester,
    ) async {
      const long =
          'The audit close date moves, and everyone who was planning around '
          'the old one is told by the finance team';
      for (final scale in [1.0, 2.0]) {
        await tester.pumpWidget(
          _app(
            textScale: scale,
            segments: [_segment(0, 'x')],
            notes: [
              _note(NoteKind.summary, 'Shipping slipped.', generatedBy: 'q'),
              _note(
                NoteKind.keyPoints,
                long,
                title: 'Decided',
                generatedBy: 'q',
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final item = find.text(long);
        final mark = find.descendant(
          of: find.ancestor(of: item, matching: find.byType(Row)).first,
          matching: find.byWidgetPredicate(
            (w) => w is Container && w.constraints?.maxWidth == 4,
          ),
        );
        expect(tester.getSize(mark), const Size(4, 4));
        final lineHeight = 16 * 1.55 * scale;
        expect(
          tester.getCenter(mark).dy - tester.getTopLeft(item).dy,
          closeTo(lineHeight / 2, 1),
          reason: 'at ${scale}x',
        );
      }
    });

    testWidgets('a to-do has its box on its first line, at any text size', (
      tester,
    ) async {
      const long =
          'Devrim — confirm the audit close date with the finance team, and '
          'tell everyone who was planning around the old one';
      for (final scale in [1.0, 2.0, 3.2]) {
        await tester.pumpWidget(
          _app(
            textScale: scale,
            segments: [_segment(0, 'x')],
            notes: [
              _note(NoteKind.summary, 'Shipping slipped.', generatedBy: 'q'),
              _note(NoteKind.actionItems, long, generatedBy: 'q'),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final box = tester.getSize(find.byType(ToDoBox));
        expect(box.width, greaterThanOrEqualTo(MinuteMetrics.touchTarget));
        expect(box.height, greaterThanOrEqualTo(MinuteMetrics.touchTarget));
        final lineHeight = 16 * 1.55 * scale;
        expect(
          tester.getCenter(find.byType(Checkbox)).dy -
              tester.getTopLeft(find.text(long)).dy,
          closeTo(lineHeight / 2, 1),
          reason: 'at ${scale}x',
        );
      }
    });

    testWidgets('a human-written note is not marked as generated',
        (tester) async {
      await tester.pumpWidget(
        _app(notes: [_note(NoteKind.summary, 'I typed this.')]),
      );
      await tester.pumpAndSettle();

      expect(find.text('SUMMARY'), findsOneWidget);
      expect(find.text('Written on this device'), findsNothing);
    });
  });

  group('summary shapes', () {
    final generated = [
      _note(NoteKind.summary, 'The pipe moves first.', generatedBy: 'q'),
      _note(
        NoteKind.keyPoints,
        'Move the pipe\nOrder the wide window',
        title: 'Decided',
        generatedBy: 'q',
      ),
      _note(NoteKind.actionItems, 'Maya — measure it', generatedBy: 'q'),
    ];
    final speech = [_segment(0, 'THE PIPE MOVES FIRST')];

    Finder option(String label) => _inSheet(label);

    testWidgets('the tag names the shape, and the list its own heading', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          recording: _recording(summaryShape: SummaryShape.meeting),
          segments: speech,
          notes: generated,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('MEETING SUMMARY'),
        findsOneWidget,
      );
      // Below everything it is true of, so it is in any screenshot of it.
      expect(
        tester.getTopLeft(find.text('Written on this device')).dy,
        greaterThan(tester.getBottomLeft(find.text('Maya — measure it')).dy),
      );
      expect(find.text('DECIDED'), findsOneWidget);
      expect(find.text('Order the wide window'), findsOneWidget);
      expect(find.text('TO DO'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('DECIDED')).dy,
        lessThan(tester.getTopLeft(find.text('TO DO')).dy),
      );
    });

    testWidgets('general is not a kind, and is not named', (tester) async {
      await tester.pumpWidget(
        _app(
          recording: _recording(summaryShape: SummaryShape.general),
          segments: speech,
          notes: [generated.first],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SUMMARY'), findsOneWidget);
      expect(find.text('Written on this device'), findsOneWidget);
      expect(find.text('TO DO'), findsNothing);
      expect(find.text('All to-dos'), findsNothing);
      expect(find.byType(ToDoBox), findsNothing);
    });

    testWidgets('another shape rewrites, and the same one does not', (
      tester,
    ) async {
      final controller = _StubSummaryController(const {});
      final archive = _Archive();
      await tester.pumpWidget(
        _app(
          recording: _recording(summaryShape: SummaryShape.meeting),
          segments: speech,
          notes: generated,
          summaryController: controller,
          archive: archive,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      expect(_inSheet('Summarize as'), findsOneWidget);
      expect(
        _inSheet('Another choice writes the summary again, on this phone.'),
        findsOneWidget,
      );
      for (final shape in SummaryShape.values) {
        expect(option(shape.label), findsOneWidget);
        expect(option(shape.description), findsOneWidget);
      }
      await tester.tap(option('Meeting'));
      await tester.pumpAndSettle();
      expect(controller.written, isEmpty);

      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      await tester.tap(option('Talk or lecture'));
      await tester.pumpAndSettle();
      expect(controller.shapes, [SummaryShape.talk]);
      // Stored with the summary it describes, not ahead of it.
      expect(archive.events, isEmpty);
    });

    testWidgets('one from before shapes marks none of them', (tester) async {
      final controller = _StubSummaryController(const {});
      await tester.pumpWidget(
        _app(segments: speech, notes: generated, summaryController: controller),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      expect(_inSheet('✓'), findsNothing);
      await tester.tap(option('General'));
      await tester.pumpAndSettle();
      expect(controller.shapes, [SummaryShape.general]);
    });

    testWidgets('is not offered while a summary is being written', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          segments: speech,
          notes: generated,
          summaryJob: const SummaryState(
            recordingId: 1,
            status: SummaryStatus.running,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Change'), findsNothing);

      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Summarize as…'), findsNothing);
    });

    testWidgets('is not offered where nothing can write one', (tester) async {
      await tester.pumpWidget(
        _app(
          segments: speech,
          notes: generated,
          readiness: LlmReadiness.notDownloaded,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Change'), findsNothing);
    });

    testWidgets('a rewrite that failed says so, over the old summary', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          segments: speech,
          notes: generated,
          summaryJob: const SummaryState(
            recordingId: 1,
            status: SummaryStatus.failed,
            failure: AppFailure(
              FailureKind.engineFailed,
              "The model didn't produce a usable summary.",
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('NOT REWRITTEN'), findsOneWidget);
      expect(find.textContaining("didn't produce a usable"), findsOneWidget);
      expect(find.text('The pipe moves first.'), findsOneWidget);
    });

    testWidgets('before it is written, says what it will be and who chose', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          recording: _recording(duration: const Duration(minutes: 2)),
          segments: speech,
          speakers: [_speaker(1, 'Maya')],
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('As: Voice note, picked automatically'),
        findsOneWidget,
      );
    });

    testWidgets('a default from Settings is not called automatic', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          segments: speech,
          preferences: const Preferences({
            PreferenceKey.summaryShape: 'interview',
          }),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('As: Interview'), findsOneWidget);
    });

    testWidgets('choosing before it is written only keeps the choice', (
      tester,
    ) async {
      final controller = _StubSummaryController(const {});
      final archive = _Archive();
      await tester.pumpWidget(
        _app(segments: speech, summaryController: controller, archive: archive),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      expect(find.textContaining('writes the summary again'), findsNothing);
      await tester.tap(option('Meeting'));
      await tester.pumpAndSettle();

      expect(archive.events, ['shape 1 meeting']);
      expect(controller.written, isEmpty);
    });

    testWidgets('a choice that could not be kept is said', (tester) async {
      await tester.pumpWidget(
        _app(segments: speech, archive: _Archive()..error = StateError('full')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      await tester.tap(option('Meeting'));
      await tester.pumpAndSettle();
      expect(find.textContaining("Couldn't save that choice"), findsOneWidget);
    });

    testWidgets('a job that began under the open sheet is not overruled', (
      tester,
    ) async {
      final controller = _StubSummaryController(const {});
      final archive = _Archive();
      await tester.pumpWidget(
        _app(segments: speech, summaryController: controller, archive: archive),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      controller.begin(
        const SummaryState(recordingId: 1, status: SummaryStatus.running),
      );
      await tester.tap(option('Meeting'));
      await tester.pumpAndSettle();

      expect(archive.events, isEmpty);
      expect(
        find.textContaining('A summary is being written now'),
        findsOneWidget,
      );
    });

    testWidgets('the menu opens the same sheet', (tester) async {
      final controller = _StubSummaryController(const {});
      await tester.pumpWidget(
        _app(
          recording: _recording(summaryShape: SummaryShape.talk),
          segments: speech,
          notes: generated,
          summaryController: controller,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Rewrite summary'), findsOneWidget);
      await tester.tap(find.text('Summarize as…'));
      await tester.pumpAndSettle();
      await tester.tap(option('Interview'));
      await tester.pumpAndSettle();
      expect(controller.shapes, [SummaryShape.interview]);
    });

    testWidgets('holds at 2.0x text, written or not', (tester) async {
      for (final notes in [generated, const <Note>[]]) {
        await tester.pumpWidget(
          _app(
            recording: _recording(summaryShape: SummaryShape.talk),
            segments: speech,
            notes: notes,
            textScale: 2,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final change = find.ancestor(
          of: find.text('Change'),
          matching: find.byType(Pressable),
        );
        expect(
          tester.getSize(change).height,
          greaterThanOrEqualTo(MinuteMetrics.touchTarget),
        );
      }
    });
  });

  group('the online model', () {
    final speech = [_segment(0, 'THE AUDIT CLOSES')];
    late FakeModelServer server;
    setUp(() => server = FakeModelServer());

    Future<_StubSummaryController> pump(
      WidgetTester tester, {
      bool hasKey = true,
      bool on = false,
      List<Note> notes = const [],
      LlmReadiness readiness = LlmReadiness.ready,
      Recording? recording,
      SummaryState? job,
    }) async {
      if (hasKey) await server.keyFor(openAiOrigin).write('sk-test');
      final controller = _StubSummaryController(job == null ? {} : {1: job});
      await tester.pumpWidget(
        _app(
          recording: recording,
          segments: speech,
          notes: notes,
          readiness: readiness,
          summaryController: controller,
          server: server,
          preferences: Preferences({
            if (on) PreferenceKey.onlineSummaries: 'true',
            PreferenceKey.onlineProvider: OnlineProvider.openAi.stored,
            PreferenceKey.modelFor(OnlineProvider.openAi): 'gpt-5.1',
          }),
        ),
      );
      await tester.pumpAndSettle();
      return controller;
    }

    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
    }

    testWidgets('is offered by name for one recording, setting on or off', (
      tester,
    ) async {
      for (final on in [false, true]) {
        final controller = await pump(tester, on: on);
        await openMenu(tester);
        await tester.tap(find.text('Summarize with OpenAI'));
        await tester.pumpAndSettle();
        expect(controller.writtenOnline, [1]);
        expect(controller.written, isEmpty);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('leaves the phone its own action, setting on or off, and that '
        'one says so', (tester) async {
      for (final on in [false, true]) {
        for (final notes in [
          const <Note>[],
          [_note(NoteKind.summary, 'It closes.')],
        ]) {
          final controller = await pump(tester, on: on, notes: notes);
          await openMenu(tester);
          await tester.tap(
            find.text(
              notes.isEmpty
                  ? 'Write summary on this phone'
                  : 'Rewrite summary on this phone',
            ),
          );
          await tester.pumpAndSettle();
          expect(controller.places, [SummaryPlace.phone]);
          await tester.pumpWidget(const SizedBox());
        }
      }
    });

    testWidgets('another shape is written on the phone, and online only where '
        'the phone cannot, which the sheet says', (tester) async {
      for (final (readiness, place, says) in [
        (
          LlmReadiness.ready,
          SummaryPlace.phone,
          'Another choice writes the summary again, on this phone.',
        ),
        (
          LlmReadiness.unsupportedDevice,
          SummaryPlace.online,
          'Another choice has OpenAI write the summary again, and sends it the '
              'whole transcript.',
        ),
      ]) {
        final controller = await pump(
          tester,
          on: true,
          readiness: readiness,
          notes: [_note(NoteKind.summary, 'It closes.')],
        );
        await openMenu(tester);
        await tester.tap(find.text('Summarize as…'));
        await tester.pumpAndSettle();
        expect(_inSheet(says), findsOneWidget);
        await tester.tap(_inSheet('Meeting'));
        await tester.pumpAndSettle();
        expect(controller.places, [place]);
        expect(controller.shapes, [SummaryShape.meeting]);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a failure that leaves it owed says that Minute tries again', (
      tester,
    ) async {
      const failed = SummaryState(
        recordingId: 1,
        status: SummaryStatus.failed,
        failure: AppFailure(
          FailureKind.needsSetup,
          'api.openai.com did not accept the API key. Replace it in Settings, '
              'under Ask.',
        ),
      );
      for (final owed in [true, false]) {
        await pump(
          tester,
          on: true,
          readiness: LlmReadiness.unsupportedDevice,
          recording: _recording(summaryPending: owed),
          job: failed,
        );
        expect(find.textContaining('Replace it in Settings'), findsOneWidget);
        expect(
          find.textContaining('Minute tries again by itself'),
          owed ? findsOneWidget : findsNothing,
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('is offered where the phone can write none', (tester) async {
      await pump(tester, readiness: LlmReadiness.unsupportedDevice);
      await openMenu(tester);
      expect(find.text('Summarize with OpenAI'), findsOneWidget);
      expect(find.textContaining('on this phone'), findsNothing);
      expect(find.text('Write summary'), findsNothing);
      expect(find.text('Clean up transcript'), findsNothing);
    });

    testWidgets('is not offered until it is set up', (tester) async {
      await pump(tester, hasKey: false);
      await openMenu(tester);
      expect(find.text('Summarize as…'), findsOneWidget);
      expect(find.textContaining('Summarize with'), findsNothing);
    });

    testWidgets('nor while a summary is being written', (tester) async {
      await tester.pumpWidget(const SizedBox());
      final controller = _StubSummaryController(const {
        1: SummaryState(recordingId: 1, status: SummaryStatus.running),
      });
      await server.keyFor(openAiOrigin).write('sk-test');
      await tester.pumpWidget(
        _app(
          segments: speech,
          summaryController: controller,
          server: server,
          reduceMotion: true,
          preferences: Preferences({
            PreferenceKey.onlineProvider: OnlineProvider.openAi.stored,
            PreferenceKey.modelFor(OnlineProvider.openAi): 'gpt-5.1',
          }),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byTooltip('More'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Export as Markdown'), findsOneWidget);
      expect(find.textContaining('Summarize with'), findsNothing);
    });

    testWidgets('a failure is said where the summary would be, and Try again '
        'asks it again', (tester) async {
      final controller = await pump(
        tester,
        readiness: LlmReadiness.unsupportedDevice,
        job: const SummaryState(
          recordingId: 1,
          status: SummaryStatus.failed,
          place: SummaryPlace.online,
          failure: AppFailure(
            FailureKind.networkUnavailable,
            "api.openai.com did not answer. Check the phone's connection.",
          ),
        ),
      );
      expect(find.textContaining('did not answer'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(controller.writtenOnline, [1]);
    });

    testWidgets('before there is a summary, says who will be sent the '
        'transcript', (tester) async {
      await pump(tester);
      expect(
        find.text('Written on this phone from the transcript.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await pump(tester, on: true, readiness: LlmReadiness.unsupportedDevice);
      expect(
        find.text('OpenAI writes it, and is sent the whole transcript.'),
        findsOneWidget,
      );
      expect(find.text('Write summary'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await pump(tester, on: true, recording: _recording(summaryPending: true));
      expect(
        find.textContaining('Queued. The transcript is sent to OpenAI'),
        findsOneWidget,
      );
    });

    testWidgets('a summary says who wrote it', (tester) async {
      for (final (by, place, says) in [
        ('gemma-4-e2b', null, 'Written on this device'),
        ('claude-sonnet-5', 'Anthropic', 'Written by Anthropic'),
        ('gpt-5.1', 'OpenAI', 'Written by gpt-5.1 on OpenAI'),
      ]) {
        await pump(
          tester,
          notes: [
            _note(
              NoteKind.summary,
              'It closes.',
              generatedBy: by,
              generatedOn: place,
            ),
          ],
        );
        expect(find.text(says), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('cleanup failed', () {
    // The recording stays `ready` when cleanup fails — the *transcript* is
    // ready, and cleanup is an enhancement layered over it. Without this band
    // a failed cleanup looks exactly like one that never ran, which is the
    // invisible-failure shape that cost a whole session of debugging.
    const failed = CleanupProgress(
      recordingId: 1,
      done: 2,
      total: 7,
      failure: AppFailure(
        FailureKind.engineFailed,
        "Couldn't clean up this recording. The transcript is unchanged.",
      ),
    );

    testWidgets('says what went wrong and offers a retry', (tester) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          segments: [_segment(0, 'UM SO THE AUDIT CLOSES')],
          cleanup: failed,
        ),
      );
      await tester.pumpAndSettle();

      // Named in the transcript's own heading, next to the lines it is about.
      expect(find.text('CLEANUP STOPPED'), findsOneWidget);
      expect(find.textContaining("Couldn't clean up this recording"),
          findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('the transcript is fully readable beneath it', (tester) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          segments: [
            _segment(0, 'UM SO THE AUDIT CLOSES'),
            _segment(1, 'AND MAYA WILL BRIEF THE TEAM'),
          ],
          cleanup: failed,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('UM SO THE AUDIT CLOSES AND MAYA WILL BRIEF THE TEAM'),
        findsOneWidget,
      );
    });

    testWidgets('Try again re-runs cleanup', (tester) async {
      final controller = _StubCleanupController({1: failed});
      await tester.pumpWidget(
        _app(view: DetailView.transcript, segments: [_segment(0, 'ONE')], cleanupController: controller),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(controller.recleaned, [1]);
    });

    testWidgets('stays with the transcript when a summary exists',
        (tester) async {
      // The summary and the cleanup are separate layers, each with its own
      // heading. A summary landing does not make the cleanup any less
      // stopped, and the failure no longer sits above the summary to be
      // mistaken for one about it.
      await tester.pumpWidget(
        _app(
          segments: [_segment(0, 'ONE')],
          cleanup: failed,
          notes: [
            _note(NoteKind.summary, 'It worked.', generatedBy: 'qwen3-1.7b-q4-k-m'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('It worked.'), findsOneWidget);
      expect(find.text('CLEANUP STOPPED'), findsNothing);

      await tester.tap(find.text('Transcript'));
      await tester.pumpAndSettle();
      expect(find.text('CLEANUP STOPPED'), findsOneWidget);
    });
  });

  group('a transcription that stopped without finishing', () {
    // Deferred capture leaves a recording in `transcribing` until the replay
    // finishes. An app killed in between leaves it there permanently, and the
    // screen used to claim work was happening forever.
    testWidgets('offers to run it, rather than claiming to be working',
        (tester) async {
      await tester.pumpWidget(
        _app(
          // Deferred capture always retains its audio — that is what makes a
          // stalled replay recoverable rather than a lost recording.
          recording: _recording(
            state: RecordingLifecycle.transcribing,
            audioRetained: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Transcribe now'), findsOneWidget);
      expect(find.textContaining('TRANSCRIBING'), findsNothing);
    });

    testWidgets('Transcribe now goes on to the summary it was owed',
        (tester) async {
      // It used to stop at the transcript, and the summary stayed "Queued"
      // until the app was opened again.
      final queue = _StubSummaryQueue();
      await tester.pumpWidget(
        _app(
          recording: _recording(
            state: RecordingLifecycle.transcribing,
            audioRetained: true,
            summaryPending: true,
          ),
          transcriber: _StubTranscriber(const Ok(null)),
          summaryQueue: queue,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Transcribe now'));
      await tester.pumpAndSettle();

      expect(queue.drains, 1);
    });

    testWidgets('Transcribe now says why it failed, and offers itself again',
        (tester) async {
      final queue = _StubSummaryQueue();
      await tester.pumpWidget(
        _app(
          recording: _recording(
            state: RecordingLifecycle.transcribing,
            audioRetained: true,
            summaryPending: true,
          ),
          transcriber: _StubTranscriber(
            const Err(
              AppFailure(
                FailureKind.engineFailed,
                'There is no audio to transcribe.',
              ),
            ),
          ),
          summaryQueue: queue,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Transcribe now'));
      await tester.pumpAndSettle();

      expect(find.text('There is no audio to transcribe.'), findsOneWidget);
      expect(find.text('Transcribe now'), findsOneWidget);
      expect(queue.drains, 0);
    });

    testWidgets('says so when the audio is gone, and offers nothing',
        (tester) async {
      // Without the audio there is nothing to run. An action that cannot work
      // is worse than none.
      await tester.pumpWidget(
        _app(
          recording: _recording(
            state: RecordingLifecycle.transcribing,
            audioRetained: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Transcribe now'), findsNothing);
      expect(find.textContaining('no longer on the device'), findsOneWidget);
    });
  });

  group('work in progress', () {
    testWidgets('transcribing counts what has landed so far', (tester) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          recording: _recording(state: RecordingLifecycle.transcribing),
          transcriptionRunning: true,
          segments: [
            _segment(0, 'ONE'),
            _segment(1, 'TWO'),
            _segment(2, 'THREE'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('TRANSCRIBING'), findsOneWidget);
      expect(find.text('3 SEGMENTS'), findsOneWidget);
      // The transcript below is readable throughout — the screen is useful
      // before it is complete.
      expect(find.text('ONE TWO THREE'), findsOneWidget);
    });

    testWidgets('cleaning counts real progress once the queue is known',
        (tester) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          recording: _recording(state: RecordingLifecycle.cleaning),
          segments: [_segment(0, 'ONE'), _segment(1, 'TWO')],
          cleanup: const CleanupProgress(recordingId: 1, done: 3, total: 14),
        ),
      );
      await tester.pumpAndSettle();

      // `3 OF 14` — the shape the spec asks for, and the only honest thing to
      // show while a queue is draining.
      expect(find.text('CLEANING UP'), findsOneWidget);
      expect(find.text('3 OF 14'), findsOneWidget);
    });

    testWidgets('cleaning says so and keeps the raw text readable',
        (tester) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          recording: _recording(state: RecordingLifecycle.cleaning),
          segments: [
            _segment(0, 'UM SO THE AUDIT', cleaned: 'The audit.'),
            _segment(1, 'AND MAYA WILL BRIEF'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('CLEANING UP'), findsOneWidget);
      // Cleaned where it got to, raw where it has not.
      expect(find.text('The audit. AND MAYA WILL BRIEF'), findsOneWidget);
    });
  });

  group('failure', () {
    testWidgets('transcription failure keeps the partial transcript',
        (tester) async {
      await tester.pumpWidget(
        _app(
          recording: _recording(
            state: RecordingLifecycle.failed,
            errorMessage: 'Transcription stopped after 3 of 14 segments.',
          ),
          segments: [_segment(0, 'WHAT WE GOT')],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Transcription stopped. Your audio is safe.'),
          findsOneWidget);
      expect(find.text('WHAT WE GOT'), findsOneWidget);
    });
  });

  group('speakers', () {
    testWidgets('names the voice above the line it said', (tester) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          segments: [_segment(0, 'THE AUDIT CLOSES', speakerId: 7)],
          speakers: [_speaker(7, 'Maya Okonkwo')],
        ),
      );
      await tester.pumpAndSettle();

      expect(_nameOverTurn('Maya Okonkwo'), findsOneWidget);
      expect(find.text('THE AUDIT CLOSES'), findsOneWidget);
    });

    testWidgets('is omitted entirely when nothing was attributed',
        (tester) async {
      // "A voice note shouldn't have an empty column."
      await tester.pumpWidget(
        _app(view: DetailView.transcript, segments: [_segment(0, 'JUST ME TALKING')]),
      );
      await tester.pumpAndSettle();

      expect(find.text('JUST ME TALKING'), findsOneWidget);
      // Nothing above it — the line is absent, not a blank or a stand-in.
      expect(find.text('Unknown speaker'), findsNothing);
      expect(
        tester
            .widgetList<Text>(find.byType(Text))
            .where((t) => t.style?.fontSize == MinuteType.secondaryStrong.fontSize)
            .where((t) => t.style?.fontWeight == FontWeight.w600),
        isEmpty,
      );
    });

    testWidgets('a generated placeholder reads dimmer than a chosen name',
        (tester) async {
      // The design has to be able to say "this is a guess". `Recognized Voice
      // 3` in the same weight as a real name would claim more than it knows.
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          segments: [
            _segment(0, 'ONE', speakerId: 7),
            _segment(1, 'TWO', speakerId: 8),
          ],
          speakers: [_speaker(7, 'Maya Okonkwo'), _speaker(8, 'Recognized Voice 2')],
        ),
      );
      await tester.pumpAndSettle();

      final named = tester.widget<Text>(_nameOverTurn('Maya Okonkwo'));
      final guessed = tester.widget<Text>(_nameOverTurn('Recognized Voice 2'));
      expect(named.style?.color, MinuteColors.light.text);
      expect(guessed.style?.color, MinuteColors.light.mute);
    });

    testWidgets('an unattributed segment among named ones shows no name',
        (tester) async {
      // Null is a real answer: too short to identify, left alone rather than
      // assigned to whoever was nearest.
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          segments: [
            _segment(0, 'NAMED', speakerId: 7),
            _segment(1, 'UNATTRIBUTED'),
          ],
          speakers: [_speaker(7, 'Maya Okonkwo')],
        ),
      );
      await tester.pumpAndSettle();

      expect(_nameOverTurn('Maya Okonkwo'), findsOneWidget);
      expect(find.text('UNATTRIBUTED'), findsOneWidget);
    });

    testWidgets('an uncomfortably long name wraps without squeezing the body',
        (tester) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          segments: [
            _segment(0, 'The migration cannot land before the audit closes.',
                speakerId: 7),
          ],
          speakers: [_speaker(7, 'Amaranta Villalobos-戸田 Okonkwo-Ferreira')],
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      // The body is under the name and not beside it, so it has the whole
      // measure but for the rule, and the time is still on the page.
      final body = tester.getTopLeft(
        find.text('The migration cannot land before the audit closes.'),
      );
      expect(body.dx, MinuteSpace.gutter + 2 + MinuteSpace.md);
      expect(tester.getTopRight(find.text('0:00')).dx, 800 - MinuteSpace.gutter);
    });

    testWidgets('tapping a name opens the rename sheet', (tester) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          segments: [_segment(0, 'ONE', speakerId: 7)],
          speakers: [_speaker(7, 'Recognized Voice 1')],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(_nameOverTurn('Recognized Voice 1'));
      await tester.pumpAndSettle();

      expect(find.text('Who is this?'), findsOneWidget);
      // Written the way it is over the turn that was tapped.
      expect(_inSheet('Recognized Voice 1'), findsOneWidget);
      // The copy says plainly that this was a guess.
      expect(find.textContaining('matched this voice on how it sounds'),
          findsOneWidget);
      expect(find.textContaining('applies everywhere'), findsOneWidget);
    });

    testWidgets('a name in the legend opens the same sheet', (tester) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.summary,
          segments: [
            _segment(0, 'ONE', speakerId: 7),
            _segment(1, 'TWO', speakerId: 8),
          ],
          speakers: [
            _speaker(7, 'Recognized Voice 1'),
            _speaker(8, 'Maya Okonkwo'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      for (final (label, name) in [
        ('Name Recognized Voice 1', 'Recognized Voice 1'),
        ('Rename Maya Okonkwo', 'Maya Okonkwo'),
      ]) {
        final entry = find.bySemanticsLabel(label);
        expect(
          tester.getSize(entry).height,
          greaterThanOrEqualTo(MinuteMetrics.touchTarget),
        );
        await tester.tap(entry);
        await tester.pumpAndSettle();

        expect(find.text('Who is this?'), findsOneWidget);
        expect(_inSheet(name), findsWidgets);

        Navigator.of(tester.element(find.text('Who is this?'))).pop();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('the sheet offers the other named speakers as a merge',
        (tester) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          segments: [
            _segment(0, 'ONE', speakerId: 7),
            _segment(1, 'TWO', speakerId: 8),
          ],
          speakers: [_speaker(7, 'Recognized Voice 1'), _speaker(8, 'Maya Okonkwo')],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(_nameOverTurn('Recognized Voice 1'));
      await tester.pumpAndSettle();

      expect(find.text('OR THE SAME PERSON AS'), findsOneWidget);
      expect(_inSheet('Maya Okonkwo'), findsOneWidget);
      // States the bias, so over-splitting reads as intended rather than broken.
      expect(
        find.textContaining('errs toward splitting one voice in two'),
        findsOneWidget,
      );
    });

    testWidgets('merging names both sides and warns it is one-way',
        (tester) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          segments: [
            _segment(0, 'ONE', speakerId: 7),
            _segment(1, 'TWO', speakerId: 8),
          ],
          speakers: [_speaker(7, 'Recognized Voice 1'), _speaker(8, 'Maya Okonkwo')],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(_nameOverTurn('Recognized Voice 1'));
      await tester.pumpAndSettle();
      await tester.tap(_inSheet('Maya Okonkwo'));
      await tester.pumpAndSettle();

      expect(
        find.text('Recognized Voice 1 and Maya Okonkwo — same person?'),
        findsOneWidget,
      );
      expect(find.textContaining('in every recording'), findsOneWidget);
      expect(find.text('Keep separate'), findsOneWidget);
      expect(find.text('Same person'), findsOneWidget);
    });
  });

  group('naming a voice', () {
    const said = 'NAMES SAID IN THIS RECORDING';
    final unnamed = _speaker(7, 'Recognized Voice 1');
    final segments = [
      _segment(0, 'Morning.', speakerId: 7),
      _segment(1, "Hi, I'm Dana from finance.", speakerId: 7),
      _segment(
        2,
        'Then Tomasz can say how the audit went last week.',
        speakerId: 7,
      ),
    ];
    final longest = (from: segments[2].start, to: segments[2].end);

    late _Archive archive;
    late _LinePlayback player;

    setUp(() {
      archive = _Archive();
      player = _LinePlayback(1);
    });

    /// Opens the sheet for [speaker] from the legend, so that no transcript is
    /// on the page behind it.
    Future<void> open(
      WidgetTester tester, {
      Speaker? speaker,
      List<String> names = const ['Dana', 'Tomasz'],
      Stream<List<EntryWithAliases>>? people,
      List<Speaker> known = const [],
      List<TranscriptSegment>? spoken,
      bool audioRetained = true,
      double textScale = 1,
      MediaQueryData media = const MediaQueryData(),
    }) async {
      final subject = speaker ?? unnamed;
      await tester.pumpWidget(
        _app(
          view: DetailView.summary,
          recording: _recording(audioRetained: audioRetained),
          segments: spoken ?? segments,
          speakers: [subject],
          known: known,
          people:
              people ??
              Stream.value([for (final name in names) personOf(name)]),
          archive: archive,
          playback: () => player,
          textScale: textScale,
          media: media,
        ),
      );
      await tester.pumpAndSettle();
      final name = find.text(subject.label).first;
      await tester.ensureVisible(name);
      await tester.pumpAndSettle();
      await tester.tap(name);
      await tester.pumpAndSettle();
    }

    Finder sheet() => find.byType(BottomSheet);
    Finder field() =>
        find.descendant(of: sheet(), matching: find.byType(TextField));

    bool typing(WidgetTester tester) => tester
        .state<EditableTextState>(
          find.descendant(of: field(), matching: find.byType(EditableText)),
        )
        .widget
        .focusNode
        .hasFocus;

    testWidgets('the names said are offered, and name nobody', (tester) async {
      await open(tester);

      expect(_inSheet(said), findsOneWidget);
      expect(_inSheet("“Hi, I'm Dana from finance.”"), findsOneWidget);
      expect([
        tester.getTopLeft(_inSheet('Dana')).dy,
        tester.getTopLeft(_inSheet('Tomasz')).dy,
        tester.getTopLeft(_inSheet('Save')).dy,
      ], isSorted);
      expect(tester.widget<TextField>(field()).controller?.text, isEmpty);
      expect(archive.events, isEmpty);
    });

    testWidgets('the names are targets that say what they do', (tester) async {
      await open(tester);

      for (final name in ['Dana', 'Tomasz']) {
        expect(
          tester.getSize(find.bySemanticsLabel('Name this voice $name')).height,
          greaterThanOrEqualTo(MinuteMetrics.touchTarget),
        );
      }
      expect(
        tester.getSemantics(find.bySemanticsLabel('Name this voice Dana')),
        isSemantics(
          label: 'Name this voice Dana',
          value: "“Hi, I'm Dana from finance.”",
          isButton: true,
          hasTapAction: true,
        ),
      );
    });

    testWidgets('one tap names the voice and closes the sheet', (tester) async {
      await open(tester);

      await tester.tap(_inSheet('Dana'));
      await tester.pumpAndSettle();

      expect(archive.events, ['rename 7 "Dana"']);
      expect(sheet(), findsNothing);
    });

    testWidgets('a name that is somebody already asks if it is them', (
      tester,
    ) async {
      await open(tester, known: [_speaker(8, 'dana')]);
      final dana = find.bySemanticsLabel('Name this voice Dana');

      await tester.tap(dana);
      await tester.pumpAndSettle();
      expect(find.textContaining('dana already exists'), findsOneWidget);

      await tester.tap(find.text('Keep separate'));
      await tester.pumpAndSettle();
      expect(archive.events, isEmpty);
      // Still there to be told apart: *Dana W*.
      expect(tester.widget<TextField>(field()).controller?.text, 'Dana');

      await tester.tap(dana);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Same person'));
      await tester.pumpAndSettle();
      expect(archive.events, ['merge 7 into 8']);
      expect(sheet(), findsNothing);
    });

    testWidgets('the names come by themselves once the recording is read', (
      tester,
    ) async {
      final people = StreamController<List<EntryWithAliases>>();
      addTearDown(people.close);
      people.add(const []);
      await open(tester, people: people.stream);
      expect(_inSheet(said), findsNothing);
      expect(_inSheet('Save'), findsOneWidget);
      expect(typing(tester), isTrue);

      people.add([personOf('Dana')]);
      await tester.pumpAndSettle();
      expect(_inSheet(said), findsOneWidget);
      expect(_inSheet('Dana'), findsOneWidget);
      // Somebody may be typing by now.
      expect(typing(tester), isTrue);
    });

    testWidgets('with names to tap, the keyboard waits for a tap', (
      tester,
    ) async {
      await open(tester);
      expect(typing(tester), isFalse);
      expect(tester.testTextInput.isVisible, isFalse);

      await tester.tap(field());
      await tester.pumpAndSettle();
      expect(typing(tester), isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
    });

    testWidgets('names that go away while it is open move nothing', (
      tester,
    ) async {
      final people = StreamController<List<EntryWithAliases>>();
      addTearDown(people.close);
      people.add([personOf('Dana')]);
      await open(tester, people: people.stream);
      expect(typing(tester), isFalse);

      people.add(const []);
      await tester.pumpAndSettle();
      expect(_inSheet(said), findsNothing);
      expect(typing(tester), isFalse);
    });

    for (final (why, people) in [
      ('nobody named was said', Stream.value([personOf('Ines')])),
      (
        'the names cannot be read',
        Stream<List<EntryWithAliases>>.error(StateError('disk full')),
      ),
    ]) {
      testWidgets('the field is ready to type in when $why', (tester) async {
        await open(tester, people: people);

        expect(_inSheet(said), findsNothing);
        expect(typing(tester), isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
      });
    }

    testWidgets('a rename is offered no names', (tester) async {
      await open(tester, speaker: _speaker(7, 'Maya Okonkwo'));

      expect(_inSheet(said), findsNothing);
      expect(_inSheet('Tomasz'), findsNothing);
      expect(
        tester.widget<TextField>(field()).controller?.text,
        'Maya Okonkwo',
      );
      expect(typing(tester), isTrue);
    });

    testWidgets('one that could not be saved says so and can be tried again', (
      tester,
    ) async {
      archive.error = StateError('disk full');
      await open(tester);

      await tester.tap(_inSheet('Dana'));
      await tester.pumpAndSettle();
      expect(find.textContaining("Couldn't save that"), findsOneWidget);

      archive.error = null;
      await tester.ensureVisible(_inSheet('Save'));
      await tester.tap(_inSheet('Save'));
      await tester.pumpAndSettle();
      expect(archive.events, ['rename 7 "Dana"']);
      expect(sheet(), findsNothing);
    });

    testWidgets('the voice is heard in its longest line, until a second tap', (
      tester,
    ) async {
      await open(tester);
      expect(
        _inSheet('“Then Tomasz can say how the audit went last week.”'),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Play this line'));
      await tester.pumpAndSettle();
      expect(player.played, [longest]);

      await tester.tap(find.byTooltip('Stop'));
      await tester.pumpAndSettle();
      expect(player.stops, 1);
      expect(find.byTooltip('Play this line'), findsOneWidget);
    });

    testWidgets('the recording playing is not the line playing', (
      tester,
    ) async {
      await open(tester);
      player.at(null);
      await tester.pumpAndSettle();

      expect(find.byTooltip('Play this line'), findsOneWidget);
    });

    testWidgets('the voice stops when the sheet closes', (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Play this line'));
      await tester.pumpAndSettle();

      await tester.tapAt(const Offset(400, 5));
      await tester.pumpAndSettle();
      expect(sheet(), findsNothing);
      expect(player.stops, 1);
    });

    testWidgets('says when the audio is prepared, and when it cannot be', (
      tester,
    ) async {
      await open(tester);

      player.show(const PlaybackPreparing());
      await tester.pumpAndSettle();
      expect(_inSheet('PREPARING AUDIO'), findsOneWidget);
      await tester.tap(find.byTooltip('Play this line'));
      expect(player.played, isEmpty);

      player.show(const PlaybackFailed("Couldn't play this recording."));
      await tester.pumpAndSettle();
      expect(_inSheet("Couldn't play this recording."), findsOneWidget);
      await tester.tap(find.byTooltip('Play this line'));
      expect(player.played, [longest]);
    });

    testWidgets('without audio the line is its words alone', (tester) async {
      await open(tester, audioRetained: false);

      expect(
        _inSheet('“Then Tomasz can say how the audit went last week.”'),
        findsOneWidget,
      );
      expect(find.byTooltip('Play this line'), findsNothing);
    });

    testWidgets('a voice with no words is not quoted', (tester) async {
      await open(tester, spoken: [_segment(0, '', speakerId: 7)]);

      expect(_inSheet('THIS VOICE SAID'), findsNothing);
      expect(_inSheet('Save'), findsOneWidget);
    });

    testWidgets('everything can be reached on a small phone, over the '
        'keyboard, with large text and many people', (tester) async {
      const phone = Size(360, 640);
      const keyboard = 280.0;
      tester.view
        ..physicalSize = phone
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const long = 'Amaranta Villalobos-戸田 Okonkwo-Ferreira';
      for (final scale in [1.0, 2.0]) {
        await tester.pumpWidget(const SizedBox());
        player = _LinePlayback(1);
        await open(
          tester,
          names: ['Dana', 'Tomasz', long, 'Ines'],
          spoken: [
            ...segments,
            _segment(3, 'And $long and Ines will join.', speakerId: 7),
          ],
          known: [for (var i = 0; i < 12; i++) _speaker(20 + i, 'Known $i')],
          textScale: scale,
          media: const MediaQueryData(
            size: phone,
            viewInsets: EdgeInsets.only(bottom: keyboard),
          ),
        );
        expect(tester.takeException(), isNull, reason: '${scale}x');
        // Where the keyboard comes up, the field is in sight.
        await tester.ensureVisible(field());
        await tester.tap(field());
        await tester.pumpAndSettle();
        expect(
          tester.getBottomLeft(field()).dy,
          lessThanOrEqualTo(phone.height - keyboard),
          reason: '${scale}x',
        );

        for (final label in ['Name this voice $long', 'Save', 'Known 11']) {
          final action = find.bySemanticsLabel(label);
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          expect(
            action.hitTestable(),
            findsOneWidget,
            reason: '$label ${scale}x',
          );
        }
        expect(tester.takeException(), isNull, reason: '${scale}x');
      }
    });
  });

  group('one person under two voices', () {
    final opened = _speaker(7, 'Recognized Voice 1');
    final other = _speaker(8, 'Recognized Voice 2');
    final maya = _speaker(9, 'Maya Okonkwo');

    late _Archive archive;
    late _LinePlayback player;

    setUp(() {
      archive = _Archive();
      player = _LinePlayback(1);
    });

    /// A second for each line.
    TranscriptSegment line(int idx, int? speaker, {int seconds = 1}) =>
        TranscriptSegment(
          id: idx,
          recordingId: 1,
          idx: idx,
          start: Duration(seconds: idx * 100),
          end: Duration(seconds: idx * 100 + seconds),
          text: 'LINE $idx',
          cleanedText: null,
          confidence: null,
          isGap: false,
          source: SegmentSource.offline,
          speakerId: speaker,
        );

    /// Opens the sheet of [speaker] from the legend.
    Future<void> open(
      WidgetTester tester, {
      required List<TranscriptSegment> segments,
      required List<Speaker> speakers,
      Speaker? speaker,
      List<Speaker> known = const [],
      bool audioRetained = true,
    }) async {
      tester.view
        ..physicalSize = const Size(412, 1600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          view: DetailView.summary,
          recording: _recording(audioRetained: audioRetained),
          segments: segments,
          speakers: speakers,
          known: known,
          archive: archive,
          playback: () => player,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text((speaker ?? opened).label).first);
      await tester.pumpAndSettle();
    }

    Finder row(Speaker speaker) =>
        find.bySemanticsLabel('The same person as ${speaker.label}');

    /// Says that [speaker] is the voice the sheet is about.
    Future<void> merge(WidgetTester tester, Speaker speaker) async {
      await tester.tap(row(speaker));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Same person'));
      await tester.pumpAndSettle();
    }

    testWidgets('the others here are listed, with how much each says', (
      tester,
    ) async {
      await open(
        tester,
        segments: [
          line(0, 7),
          line(1, 9, seconds: 80),
          line(2, 8, seconds: 20),
          line(3, 8, seconds: 25),
          line(4, null, seconds: 90),
        ],
        speakers: [opened, other, maya],
        known: [_speaker(20, 'Priya')],
      );

      expect(_inSheet('IN THIS RECORDING'), findsOneWidget);
      expect(row(opened), findsNothing);
      // As the legend has them: whoever spoke first is first.
      expect([
        tester.getTopLeft(_inSheet('IN THIS RECORDING')).dy,
        tester.getTopLeft(row(maya)).dy,
        tester.getTopLeft(row(other)).dy,
        tester.getTopLeft(_inSheet('OTHER NAMES YOU GAVE')).dy,
        tester.getTopLeft(_inSheet('Priya')).dy,
      ], isSorted);
      expect(
        tester.getSemantics(row(maya)),
        isSemantics(value: '1 min', isButton: true, hasTapAction: true),
      );
      expect(tester.getSemantics(row(other)), isSemantics(value: '45 s'));
      for (final voice in [maya, other]) {
        expect(
          tester.getSize(row(voice)).height,
          greaterThanOrEqualTo(MinuteMetrics.touchTarget),
        );
      }
      // Once each: a voice with a name is not said again below.
      expect(_inSheet('Maya Okonkwo'), findsOneWidget);
    });

    testWidgets('each has the colour it has in the recording', (tester) async {
      await open(
        tester,
        segments: [line(0, 7), line(1, 9), line(2, 8)],
        speakers: [opened, other, maya],
      );
      Color chipOf(Speaker speaker) => tester
          .widgetList<Container>(
            find.descendant(of: row(speaker), matching: find.byType(Container)),
          )
          .map((container) => container.decoration)
          .whereType<BoxDecoration>()
          .single
          .color!;
      expect(chipOf(maya), MinuteColors.light.speaker(1));
      expect(chipOf(other), MinuteColors.light.speaker(2));
    });

    testWidgets('a recording with one voice has no list', (tester) async {
      await open(
        tester,
        segments: [line(0, 7), line(1, null)],
        speakers: [opened],
        known: [_speaker(20, 'Priya')],
      );
      expect(_inSheet('IN THIS RECORDING'), findsNothing);
      expect(_inSheet('OTHER NAMES YOU GAVE'), findsNothing);
      expect(_inSheet('Priya'), findsOneWidget);
    });

    testWidgets('it asks first, and says who becomes whom', (tester) async {
      await open(
        tester,
        segments: [line(0, 7), line(1, 8, seconds: 5)],
        speakers: [opened, other],
      );
      await tester.tap(row(other));
      await tester.pumpAndSettle();
      expect(
        find.text('Recognized Voice 1 and Recognized Voice 2 — same person?'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Everything Recognized Voice 1 said becomes Recognized Voice 2',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Keep separate'));
      await tester.pumpAndSettle();
      expect(archive.events, isEmpty);
      expect(find.byType(BottomSheet), findsOneWidget);

      await merge(tester, other);
      expect(archive.events, ['merge 7 into 8']);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('of two without a name, the one that says more is kept', (
      tester,
    ) async {
      await open(
        tester,
        segments: [line(0, 7, seconds: 5), line(1, 8)],
        speakers: [opened, other],
      );
      await tester.tap(row(other));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'Everything Recognized Voice 2 said becomes Recognized Voice 1',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Same person'));
      await tester.pumpAndSettle();
      expect(archive.events, ['merge 8 into 7']);
    });

    testWidgets('one with a name is kept, however little it says', (
      tester,
    ) async {
      final segments = [line(0, 9), line(1, 8, seconds: 60)];
      final speakers = [maya, other];
      await open(
        tester,
        speaker: maya,
        segments: segments,
        speakers: speakers,
      );
      await merge(tester, other);
      expect(archive.events, ['merge 8 into 9']);

      archive.events.clear();
      await tester.pumpWidget(const SizedBox());
      player = _LinePlayback(1);
      await open(
        tester,
        speaker: other,
        segments: segments,
        speakers: speakers,
      );
      await merge(tester, maya);
      expect(archive.events, ['merge 8 into 9']);
    });

    testWidgets('one that could not be merged says so', (tester) async {
      archive.error = StateError('disk full');
      await open(
        tester,
        segments: [line(0, 7), line(1, 8)],
        speakers: [opened, other],
      );
      await merge(tester, other);
      expect(find.textContaining("Couldn't save that"), findsOneWidget);
    });

    testWidgets('another voice can be heard before saying it is the same', (
      tester,
    ) async {
      final segments = [line(0, 7), line(1, 8, seconds: 5)];
      await open(tester, segments: segments, speakers: [opened, other]);

      await tester.tap(find.byTooltip('Play Recognized Voice 2'));
      await tester.pumpAndSettle();
      expect(player.played, [(from: segments[1].start, to: segments[1].end)]);
      // The voice the sheet is about is not the one playing.
      expect(find.byTooltip('Play this line'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);

      await tester.tap(find.byTooltip('Stop'));
      await tester.pumpAndSettle();
      expect(player.stops, 1);
      expect(archive.events, isEmpty);
    });

    testWidgets('what the player has to say is said where it was asked', (
      tester,
    ) async {
      await open(
        tester,
        segments: [line(0, 7), line(1, 8)],
        speakers: [opened, other],
      );
      await tester.tap(find.byTooltip('Play Recognized Voice 2'));
      player.show(const PlaybackPreparing());
      await tester.pumpAndSettle();
      expect(_inSheet('THIS VOICE SAID'), findsOneWidget);
      expect(_inSheet('IN THIS RECORDING'), findsNothing);
      expect(_inSheet('PREPARING AUDIO'), findsOneWidget);

      player.show(const PlaybackFailed("Couldn't play this recording."));
      await tester.pumpAndSettle();
      final failure = _inSheet("Couldn't play this recording.");
      expect(failure, findsOneWidget);
      expect(
        tester.getTopLeft(failure).dy,
        greaterThan(tester.getTopLeft(row(other)).dy),
      );
    });

    testWidgets('without audio there is nothing to play', (tester) async {
      await open(
        tester,
        segments: [line(0, 7), line(1, 8)],
        speakers: [opened, other],
        audioRetained: false,
      );
      expect(row(other), findsOneWidget);
      expect(find.byTooltip('Play Recognized Voice 2'), findsNothing);
    });
  });

  group('transcript', () {
    testWidgets('renders a gap explicitly, never a silent splice',
        (tester) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          segments: [
            _segment(0, 'BEFORE THE CALL'),
            _segment(1, '', isGap: true),
            _segment(2, 'AFTER THE CALL'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('interrupted'), findsOneWidget);
    });

    testWidgets('prefers cleaned text once it exists', (tester) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          segments: [
            _segment(0, 'UM SO THE AUDIT CLOSES', cleaned: 'The audit closes.'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('The audit closes.'), findsOneWidget);
      expect(find.text('UM SO THE AUDIT CLOSES'), findsNothing);
    });

    testWidgets('an empty transcript says so rather than showing nothing',
        (tester) async {
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();

      expect(find.text('Nothing was transcribed.'), findsOneWidget);
    });
  });

  group('accessibility', () {
    testWidgets('survives 2.0x text scale', (tester) async {
      await tester.pumpWidget(
        _app(
          textScale: 2,
          segments: [_segment(0, 'THE AUDIT CLOSES ON THE TWENTY THIRD')],
          notes: [
            _note(
              NoteKind.summary,
              'The audit closes on the 23rd and Devrim is confirming.',
              generatedBy: 'qwen3-1.7b-q4-k-m',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('holds on a 360 dp phone, whatever the names and text size', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final scale in [1.0, 2.0]) {
        for (final view in DetailView.values) {
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(
            _app(
              view: view,
              textScale: scale,
              recording: _recording(
                audioRetained: true,
                duration: const Duration(hours: 2, minutes: 42),
              ),
              segments: [
                _segment(0, 'ONE', speakerId: 7),
                _segment(1, '', isGap: true),
                _segment(200, 'TWO', speakerId: 7),
              ],
              speakers: [
                _speaker(7, 'Amaranta Villalobos-戸田 Okonkwo-Ferreira'),
              ],
              notes: [
                _note(NoteKind.summary, 'Short.', generatedBy: 'q'),
                _note(NoteKind.userNote, 'Ask again.'),
              ],
            ),
          );
          await tester.pumpAndSettle();
          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, -5000),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$view at ${scale}x');
          expect(
            find.text(view == DetailView.summary ? 'Ask again.' : 'TWO')
                .hitTestable(),
            findsOneWidget,
            reason: 'the end is above the player, $view at ${scale}x',
          );
        }
      }
    });

    testWidgets('renders with reduced motion', (tester) async {
      await tester.pumpWidget(
        _app(
          reduceMotion: true,
          segments: [_segment(0, 'THE AUDIT CLOSES')],
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('the write-summary action clears the 48dp floor',
        (tester) async {
      await tester.pumpWidget(_app(segments: [_segment(0, 'ONE')]));
      await tester.pumpAndSettle();

      final size = tester.getSize(
        find.ancestor(
          of: find.text('Write summary'),
          matching: find.byType(Container),
        ).first,
      );
      expect(size.height, greaterThanOrEqualTo(MinuteMetrics.touchTarget));
    });
  });

  // `docs/design/02-minute-detail-status.md` — each case below is one of the
  // ways the screen said something was happening when it was not, or said
  // nothing about what was there.
  group('what is here, what is happening', () {
    testWidgets('shows the live row, not the copy it was pushed with',
        (tester) async {
      // Opened while cleaning; cleanup has since finished and the recording
      // was renamed. The copy said CLEANING UP for as long as it was open.
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          recording: _recording(state: RecordingLifecycle.cleaning),
          live: Recording(
            id: 1,
            uuid: 'r1',
            title: 'Audit close — platform sync',
            startedAt: DateTime(2026, 7, 21, 14, 30),
            endedAt: DateTime(2026, 7, 21, 15, 12),
            duration: const Duration(minutes: 42),
            kind: RecordingKind.meeting,
            audioPath: null,
            audioRetained: false,
            asrModelId: 'sensevoice-small-int8-2025-09-09',
            effectiveSampleRate: 16000,
            state: RecordingLifecycle.ready,
            errorMessage: null,
            llmModelId: 'qwen3-1.7b-q4-k-m',
          ),
          segments: [_segment(0, 'THE AUDIT CLOSES')],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('CLEANING UP'), findsNothing);
      expect(find.text('CLEANED ON THIS DEVICE'), findsOneWidget);
      expect(find.text('Audit close — platform sync'), findsOneWidget);
    });

    testWidgets('a written summary is never hidden behind a working band',
        (tester) async {
      await tester.pumpWidget(
        _app(
          segments: [_segment(0, 'ONE')],
          notes: [
            _note(NoteKind.summary, 'The audit closes on the 23rd.',
                generatedBy: 'qwen3-1.7b-q4-k-m'),
          ],
          summaryJob: const SummaryState(
            recordingId: 1,
            status: SummaryStatus.running,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('The audit closes on the 23rd.'), findsOneWidget);
      expect(find.text('REWRITING'), findsOneWidget);
      expect(find.text('WRITING SUMMARY'), findsNothing);
    });

    testWidgets('a job in the queue says it is waiting, not writing',
        (tester) async {
      await tester.pumpWidget(
        _app(
          segments: [_segment(0, 'ONE')],
          summaryJob: const SummaryState(
            recordingId: 1,
            status: SummaryStatus.waiting,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('WAITING FOR THE MODEL'), findsOneWidget);
      expect(find.textContaining('WRITING'), findsNothing);
      expect(find.text('Write summary'), findsNothing);
    });

    testWidgets('a long recording says which pass it is on', (tester) async {
      await tester.pumpWidget(
        _app(
          segments: [_segment(0, 'ONE')],
          summaryJob: const SummaryState(
            recordingId: 1,
            status: SummaryStatus.running,
            part: 2,
            parts: 5,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('WRITING PART 2 OF 5'), findsOneWidget);
    });

    testWidgets('no summary is a button, and the button starts one',
        (tester) async {
      final controller = _StubSummaryController(const {});
      await tester.pumpWidget(
        _app(
          segments: [_segment(0, 'THE AUDIT CLOSES')],
          summaryController: controller,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('NOT WRITTEN'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text('Write summary'),
          matching: find.byType(ActionButton),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Write summary'));
      await tester.pumpAndSettle();
      expect(controller.written, [1]);
    });

    testWidgets('a summary the queue owes says so', (tester) async {
      await tester.pumpWidget(
        _app(
          recording: _recording(summaryPending: true),
          segments: [_segment(0, 'ONE')],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('QUEUED'), findsOneWidget);
      expect(find.text('Write summary now'), findsOneWidget);
    });

    testWidgets('a failed summary names the failure and offers a retry',
        (tester) async {
      await tester.pumpWidget(
        _app(
          segments: [_segment(0, 'ONE')],
          summaryJob: const SummaryState(
            recordingId: 1,
            status: SummaryStatus.failed,
            failure: AppFailure(
              FailureKind.engineFailed,
              "The model didn't produce a usable summary.",
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // A word as well as the hue.
      final word = tester.widget<Text>(find.text('FAILED'));
      expect(word.style?.color, MinuteColors.light.alert);
      expect(find.text("The model didn't produce a usable summary."),
          findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('waits for cleanup instead of racing it', (tester) async {
      await tester.pumpWidget(
        _app(
          recording: _recording(
            state: RecordingLifecycle.cleaning,
            summaryPending: true,
          ),
          segments: [_segment(0, 'ONE')],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AFTER CLEANUP'), findsOneWidget);
      expect(find.text('Write summary'), findsNothing);
    });

    testWidgets('a model this build cannot read is explained, not blank',
        (tester) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.summary,
          segments: [_segment(0, 'ONE')],
          readiness: LlmReadiness.unsupportedModel,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MODEL NOT SUPPORTED'), findsOneWidget);
      expect(find.text('Choose a model'), findsOneWidget);
    });

    testWidgets('still probing shows the heading and no claim',
        (tester) async {
      await tester.pumpWidget(
        _app(
          segments: [_segment(0, 'ONE')],
          readiness: LlmReadiness.checking,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SUMMARY'), findsOneWidget);
      expect(find.text('Write summary'), findsNothing);
      expect(find.textContaining('memory'), findsNothing);
    });

    testWidgets('the transcript says whether the model has cleaned it',
        (tester) async {
      final controller = _StubCleanupController(const {});
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          segments: [_segment(0, 'UM SO THE AUDIT')],
          cleanupController: controller,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AS TRANSCRIBED'), findsOneWidget);
      await tester.tap(find.text('Clean up'));
      await tester.pumpAndSettle();
      expect(controller.recleaned, [1]);
    });

    testWidgets('an on-demand clean-up shows while it runs', (tester) async {
      // A re-clean never moves the recording to `cleaning`; this used to
      // change nothing on screen.
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          segments: [_segment(0, 'ONE'), _segment(1, 'TWO')],
          recleaning: true,
          cleanup: const CleanupProgress(recordingId: 1, done: 1, total: 2),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('CLEANING UP'), findsOneWidget);
      expect(find.text('1 OF 2'), findsOneWidget);
      expect(find.text('Clean up'), findsNothing);
    });

    testWidgets('no clean-up offer on a device without a model',
        (tester) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          segments: [_segment(0, 'ONE')],
          readiness: LlmReadiness.unsupportedDevice,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Clean up'), findsNothing);
      expect(find.text('AS TRANSCRIBED'), findsNothing);
    });

    testWidgets('headings and their actions survive 2.0x text scale',
        (tester) async {
      await tester.pumpWidget(
        _app(
          textScale: 2,
          recording: _recording(summaryPending: true),
          segments: [_segment(0, 'ONE')],
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Write summary now'), findsOneWidget);

      await tester.tap(find.text('Transcript'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Clean up'), findsOneWidget);
    });

    testWidgets('the inline clean-up action clears the 48dp floor',
        (tester) async {
      await tester.pumpWidget(_app(view: DetailView.transcript, segments: [_segment(0, 'ONE')]));
      await tester.pumpAndSettle();

      final size = tester.getSize(
        find.ancestor(
          of: find.text('Clean up'),
          matching: find.byType(Container),
        ).first,
      );
      expect(size.height, greaterThanOrEqualTo(MinuteMetrics.touchTarget));
      expect(size.width, greaterThanOrEqualTo(MinuteMetrics.touchTarget));
    });
  });

  group('the design grammar', () {
    testWidgets('there are no cards and no shadows', (tester) async {
      await tester.pumpWidget(
        _app(
          segments: [_segment(0, 'ONE')],
          notes: [
            _note(NoteKind.summary, 'Short.', generatedBy: 'qwen3-1.7b-q4-k-m'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Card), findsNothing);
      for (final material in tester.widgetList<Material>(
        find.byType(Material),
      )) {
        expect(material.elevation, 0);
      }
    });
  });

  group('throwing things away', () {
    const mebibyte = 1024 * 1024;

    Future<void> choose(WidgetTester tester, String action) async {
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }

    testWidgets('both destructive actions are in alert, and last', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          archive: _Archive(),
          recording: _recording(audioRetained: true),
          segments: [_segment(0, 'x')],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();

      final colors = MinuteTheme.colorsOf(
        tester.element(find.byType(MinuteDetailScreen)),
      );
      final items = [
        for (final item in tester.widgetList<PopupMenuItem<VoidCallback>>(
          find.byType(PopupMenuItem<VoidCallback>),
        ))
          item.child! as Text,
      ];
      expect(items.reversed.take(2).map((t) => t.data), [
        'Delete',
        'Discard audio',
      ]);
      for (final text in items) {
        final destructive = text.data == 'Delete' || text.data == 'Discard audio';
        expect(
          text.style?.color,
          destructive ? colors.alert : colors.text,
          reason: text.data,
        );
      }
    });

    testWidgets('Discard audio asks first, and says how much goes', (
      tester,
    ) async {
      final archive = _Archive();
      await tester.pumpWidget(
        _app(
          archive: archive,
          recording: _recording(
            audioRetained: true,
            audioBytes: 115 * mebibyte,
          ),
          segments: [_segment(0, 'x')],
        ),
      );
      await tester.pumpAndSettle();

      await choose(tester, 'Discard audio');
      expect(find.text('Discard 115 MB of audio?'), findsOneWidget);
      expect(find.textContaining("This can't be undone."), findsOneWidget);
      expect(archive.events, isEmpty);

      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(archive.events, isEmpty);

      await choose(tester, 'Discard audio');
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(archive.events, [
        'stop 1',
        'discard 1',
      ], reason: 'the player lets go before the files do');
    });

    testWidgets('an uncounted recording is asked about without a number', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          archive: _Archive(),
          recording: _recording(audioRetained: true),
          segments: [_segment(0, 'x')],
        ),
      );
      await tester.pumpAndSettle();
      await choose(tester, 'Discard audio');
      expect(find.text("Discard this recording's audio?"), findsOneWidget);
    });

    testWidgets('Delete goes back at once, and Undo brings it back', (
      tester,
    ) async {
      final archive = _Archive();
      await tester.pumpWidget(
        _app(archive: archive, pushed: true, segments: [_segment(0, 'x')]),
      );
      await tester.tap(find.text('the archive'));
      await tester.pumpAndSettle();

      await choose(tester, 'Delete');
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(MinuteDetailScreen), findsNothing);
      expect(find.text('the archive'), findsOneWidget);
      expect(find.text('Deleted “Platform sync”'), findsOneWidget);
      expect(archive.events, ['delete 1']);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(archive.events, ['delete 1', 'restore 1']);
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('the Undo leaves after a while', (tester) async {
      await tester.pumpWidget(
        _app(archive: _Archive(), pushed: true, segments: [_segment(0, 'x')]),
      );
      await tester.tap(find.text('the archive'));
      await tester.pumpAndSettle();
      await choose(tester, 'Delete');

      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Undo'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('a delete that fails stays here and says so', (tester) async {
      final archive = _Archive()..error = StateError('disk full');
      await tester.pumpWidget(
        _app(archive: archive, pushed: true, segments: [_segment(0, 'x')]),
      );
      await tester.tap(find.text('the archive'));
      await tester.pumpAndSettle();
      await choose(tester, 'Delete');

      expect(find.byType(MinuteDetailScreen), findsOneWidget);
      expect(find.textContaining("Couldn't delete"), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
    });
  });

  group('two views', () {
    final summary = _note(
      NoteKind.summary,
      'The audit closes.',
      generatedBy: 'q',
    );
    final long = [
      for (var i = 0; i < 300; i++)
        _segment(i, 'Sentence number $i.', speakerId: 7 + i % 2),
    ];
    final speakers = [_speaker(7, 'Maya'), _speaker(8, 'Devrim')];

    double offset(WidgetTester tester) => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          ).first,
        )
        .position
        .pixels;

    testWidgets('one tap apart, and only one of them on screen', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(segments: [_segment(0, 'ONE')], notes: [summary]),
      );
      await tester.pumpAndSettle();
      expect(find.text('The audit closes.'), findsOneWidget);
      expect(find.text('ONE'), findsNothing);
      expect(
        tester.getSemantics(find.text('Summary')),
        isSemantics(label: 'Summary', isSelected: true, hasTapAction: true),
      );

      await tester.tap(find.text('Transcript'));
      await tester.pumpAndSettle();
      expect(find.text('The audit closes.'), findsNothing);
      expect(find.text('ONE'), findsOneWidget);
      expect(
        tester.getSemantics(find.text('Transcript')),
        isSemantics(label: 'Transcript', isSelected: true, hasTapAction: true),
      );
      semantics.dispose();
    });

    testWidgets('the control works from a keyboard', (tester) async {
      await tester.pumpWidget(
        _app(segments: [_segment(0, 'ONE')], notes: [summary]),
      );
      await tester.pumpAndSettle();
      Focus.of(tester.element(find.text('Transcript'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('ONE'), findsOneWidget);
    });

    testWidgets('opens on the transcript when no summary can be written', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          segments: [_segment(0, 'ONE')],
          readiness: LlmReadiness.unsupportedDevice,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ONE'), findsOneWidget);
    });

    testWidgets('a summary arriving does not turn the page', (tester) async {
      await tester.pumpWidget(
        _app(
          segments: [_segment(0, 'ONE')],
          readiness: LlmReadiness.notDownloaded,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ONE'), findsOneWidget);

      await tester.pumpWidget(
        _app(segments: [_segment(0, 'ONE')], notes: [summary]),
      );
      await tester.pumpAndSettle();
      expect(find.text('ONE'), findsOneWidget);
    });

    testWidgets('the control stays, and each view keeps its place', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          segments: long,
          speakers: speakers,
          notes: [summary],
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
      await tester.pumpAndSettle();

      final control = tester.getTopLeft(find.text('Summary'));
      expect(control.dy, lessThan(120), reason: 'pinned under the app bar');
      final reading = find.textContaining('Sentence number').hitTestable();
      final line = tester.widget<Text>(reading.at(1)).data!;
      final place = tester.getTopLeft(find.text(line));

      await tester.tap(find.text('Summary'));
      await tester.pumpAndSettle();
      // A two-line summary, and still the header has not come back down.
      expect(tester.getTopLeft(find.text('Summary')), control);
      expect(find.text('The audit closes.').hitTestable(), findsOneWidget);

      await tester.tap(find.text('Transcript'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Summary')), control);
      expect(
        tester.getTopLeft(find.text(line)).dy,
        moreOrLessEquals(place.dy, epsilon: 0.5),
      );
    });

    testWidgets('with the header showing, switching moves nothing above', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(segments: long, speakers: speakers, notes: [summary]),
      );
      await tester.pumpAndSettle();
      final control = tester.getTopLeft(find.text('Summary'));
      await tester.tap(find.text('Transcript'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Summary')), control);
      expect(offset(tester), 0);
      expect(find.text('Sentence number 0.'), findsOneWidget);
    });

    testWidgets('opened at a segment, shows it at the top and points it out', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          focusSegmentId: 200,
          segments: long,
          speakers: speakers,
          notes: [summary],
        ),
      );
      await tester.pump();
      await tester.pump();

      final marked = MinuteColors.light.line;
      final line = find.text('Sentence number 200.');
      final ground = find.ancestor(of: line, matching: find.byType(CustomPaint));
      expect(line.hitTestable(), findsOneWidget);
      expect(find.text('Sentence number 199.').hitTestable(), findsNothing);
      expect(tester.renderObject(ground.first), paints..path(color: marked));

      await tester.pump(const Duration(milliseconds: 1400));
      expect(tester.renderObject(ground.first), paints..path(color: marked));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(tester.renderObject(ground.first), isNot(paints..path()));
    });

    testWidgets('without motion it stays pointed out until the page moves', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          focusSegmentId: 200,
          reduceMotion: true,
          segments: long,
          speakers: speakers,
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));

      final ground = find.ancestor(
        of: find.text('Sentence number 200.'),
        matching: find.byType(CustomPaint),
      );
      expect(
        tester.renderObject(ground.first),
        paints..path(color: MinuteColors.light.line),
      );
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -30));
      await tester.pumpAndSettle();
      expect(tester.renderObject(ground.first), isNot(paints..path()));
    });

    testWidgets('opened at the last segment, or at one that is gone', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(focusSegmentId: 299, segments: long, speakers: speakers),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sentence number 299.').hitTestable(), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        _app(focusSegmentId: 9999, segments: long, speakers: speakers),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sentence number 0.').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('hearing it', () {
    // One turn of three, so that what is played, copied and marked is a part.
    final turn = [
      _segment(0, 'First sentence.', speakerId: 7),
      _segment(1, 'Second sentence.', speakerId: 7),
      _segment(2, 'Third sentence.', speakerId: 7),
    ];
    const words = 'First sentence. Second sentence. Third sentence.';

    Widget app(_LoadedPlayback? player, {DetailView? view}) => _app(
      view: view ?? DetailView.transcript,
      recording: _recording(audioRetained: player != null),
      segments: turn,
      speakers: [_speaker(7, 'Maya')],
      playback: player == null ? null : () => player,
    );

    Offset over(WidgetTester tester, String part) {
      final paragraph = tester.renderObject<RenderParagraph>(find.text(words));
      final from = words.indexOf(part);
      final box = paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: from, extentOffset: from + part.length),
          )
          .first
          .toRect();
      return paragraph.localToGlobal(box.center);
    }

    testWidgets('the player is there in both views, over nothing', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(_LoadedPlayback(1), view: DetailView.summary),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Transport), findsOneWidget);
      await tester.tap(find.text('Transcript'));
      await tester.pumpAndSettle();
      expect(find.byType(Transport), findsOneWidget);
      expect(
        tester.getRect(find.byType(CustomScrollView)).bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(Transport)).top),
      );
    });

    testWidgets('without audio there is no player, and nothing plays', (
      tester,
    ) async {
      await tester.pumpWidget(app(null));
      await tester.pumpAndSettle();
      expect(find.byType(Transport), findsNothing);
      expect(find.textContaining('audio removed'), findsOneWidget);

      await tester.tapAt(over(tester, 'Second'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.longPressAt(over(tester, 'Second'));
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Play from here'), findsNothing);
    });

    testWidgets('a tap plays from the sentence under it', (tester) async {
      final player = _LoadedPlayback(1);
      await tester.pumpWidget(app(player));
      await tester.pumpAndSettle();

      await tester.tapAt(over(tester, 'Second'));
      await tester.tapAt(over(tester, 'Third'));
      await tester.tap(find.text('0:00').first);
      expect(player.played, const [
        Duration(seconds: 30),
        Duration(seconds: 60),
        Duration.zero,
      ]);
    });

    testWidgets('a long press copies that sentence, or plays from it', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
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
      final player = _LoadedPlayback(1);
      await tester.pumpWidget(app(player));
      await tester.pumpAndSettle();

      await tester.longPressAt(over(tester, 'Second'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(copied, 'Second sentence.');
      expect(find.text('Copied'), findsOneWidget);
      expect(player.played, isEmpty);

      await tester.longPressAt(over(tester, 'Third'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play from here'));
      await tester.pumpAndSettle();
      expect(player.played, const [Duration(seconds: 60)]);
    });

    testWidgets('a hold ends in correcting the sentence under it', (
      tester,
    ) async {
      final archive = _Archive();
      await tester.pumpWidget(
        _app(
          view: DetailView.transcript,
          recording: _recording(audioRetained: true),
          segments: turn,
          archive: archive,
        ),
      );
      await tester.pumpAndSettle();

      await tester.longPressAt(over(tester, 'Second'));
      await tester.pumpAndSettle();
      expect(
        [
          for (final label in ['Copy', 'Play from here', 'Correct…'])
            tester.getTopLeft(find.text(label)).dy,
        ],
        isSorted,
      );
      await tester.tap(find.text('Correct…'));
      await tester.pumpAndSettle();

      final field = find.byType(TextField);
      expect(
        tester.widget<TextField>(field).controller?.text,
        'Second sentence.',
      );
      await tester.enterText(field, 'Second sentences.');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(archive.events, ['correct 1/1 "Second sentences."']);
    });

    testWidgets('nothing is corrected under a job that rewrites it', (
      tester,
    ) async {
      for (final (why, screen) in [
        (
          'cleaned as it finishes',
          _app(
            view: DetailView.transcript,
            recording: _recording(state: RecordingLifecycle.cleaning),
            segments: turn,
          ),
        ),
        (
          'cleaned on request',
          _app(
            view: DetailView.transcript,
            segments: turn,
            recleaning: true,
            cleanup: const CleanupProgress(recordingId: 1, done: 1, total: 3),
          ),
        ),
        (
          'transcribed',
          _app(
            view: DetailView.transcript,
            recording: _recording(
              state: RecordingLifecycle.transcribing,
              audioRetained: true,
            ),
            segments: turn,
            transcriptionRunning: true,
          ),
        ),
      ]) {
        await tester.pumpWidget(screen);
        await tester.pump(const Duration(seconds: 1));
        await tester.longPressAt(over(tester, 'Second'));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Copy'), findsOneWidget, reason: why);
        expect(find.text('Correct…'), findsNothing, reason: why);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('marks the sentence being heard, and lights its time', (
      tester,
    ) async {
      final player = _LoadedPlayback(1, at: const Duration(seconds: 35));
      await tester.pumpWidget(app(player));
      await tester.pumpAndSettle();

      final ground = find
          .ancestor(of: find.text(words), matching: find.byType(CustomPaint))
          .first;
      Color? time() => tester.widget<Text>(find.text('0:00')).style?.color;

      expect(
        tester.renderObject(ground),
        paints
          ..path(
            color: MinuteColors.light.line,
            includes: [
              tester
                  .renderObject<RenderBox>(find.text(words))
                  .globalToLocal(over(tester, 'Second')),
            ],
            excludes: [
              tester
                  .renderObject<RenderBox>(find.text(words))
                  .globalToLocal(over(tester, 'First')),
            ],
          ),
      );
      expect(time(), MinuteColors.light.text);

      player.moveTo(const Duration(minutes: 5));
      await tester.pump();
      expect(tester.renderObject(ground), isNot(paints..path()));
      expect(time(), MinuteColors.light.mute);
    });

    testWidgets('a turn is read out as one thing, with what it can do', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(app(_LoadedPlayback(1)));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.text(words)),
        isSemantics(
          label: '0:00. Maya. $words',
          hasTapAction: true,
          onTapHint: 'play from here',
          customActions: const [
            CustomSemanticsAction(label: 'Copy'),
            CustomSemanticsAction(label: 'Correct “First sentence.”'),
            CustomSemanticsAction(label: 'Correct “Second sentence.”'),
            CustomSemanticsAction(label: 'Correct “Third sentence.”'),
            CustomSemanticsAction(label: 'Rename Maya'),
          ],
        ),
      );
      semantics.dispose();
    });
  });

  group('a note of one\'s own', () {
    final mine = _note(NoteKind.userNote, 'Ask again Thursday.');

    testWidgets('is offered, written and kept', (tester) async {
      final archive = _Archive();
      await tester.pumpWidget(
        _app(archive: archive, segments: [_segment(0, 'ONE')]),
      );
      await tester.pumpAndSettle();
      expect(find.text('YOUR NOTE'), findsNothing);

      await tester.tap(find.text('Add a note'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Ask again Friday.');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(archive.events, ['note 1 "Ask again Friday."']);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('is shown as theirs, and edited from what it says', (
      tester,
    ) async {
      final archive = _Archive();
      await tester.pumpWidget(
        _app(archive: archive, segments: [_segment(0, 'ONE')], notes: [mine]),
      );
      await tester.pumpAndSettle();
      expect(find.text('YOUR NOTE'), findsOneWidget);
      expect(find.text('Ask again Thursday.'), findsOneWidget);
      expect(_machineMarkers(tester), isEmpty);
      expect(find.text('Add a note'), findsNothing);

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'Ask again Thursday.',
      );
      await tester.enterText(find.byType(TextField), '');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(archive.events, ['note 1 ""'], reason: 'which deletes it');
    });

    testWidgets('Save over the same words writes nothing', (tester) async {
      final archive = _Archive();
      await tester.pumpWidget(
        _app(archive: archive, segments: [_segment(0, 'ONE')], notes: [mine]),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(archive.events, isEmpty);
    });

    testWidgets('Cancel keeps nothing, and a stray tap closes nothing', (
      tester,
    ) async {
      final archive = _Archive();
      await tester.pumpWidget(
        _app(archive: archive, segments: [_segment(0, 'ONE')]),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add a note'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Half a thou');
      await tester.tapAt(const Offset(400, 20));
      await tester.pumpAndSettle();
      expect(find.text('Half a thou'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(archive.events, isEmpty);
    });

    testWidgets('one that could not be kept is still in the sheet', (
      tester,
    ) async {
      final archive = _Archive()..error = StateError('disk full');
      await tester.pumpWidget(
        _app(archive: archive, segments: [_segment(0, 'ONE')]),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add a note'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Ask again.');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.textContaining("Couldn't save the note"), findsOneWidget);
      expect(find.text('Ask again.'), findsOneWidget);

      archive.error = null;
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(archive.events, ['note 1 "Ask again."']);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('a long one never pushes Save under the keyboard', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          media: const MediaQueryData(
            size: Size(360, 640),
            viewInsets: EdgeInsets.only(bottom: 280),
          ),
          archive: _Archive(),
          segments: [_segment(0, 'ONE')],
          notes: [_note(NoteKind.userNote, 'A line of it.\n' * 60)],
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.byType(ActionButton).last).bottom,
        lessThanOrEqualTo(640 - 280),
      );
    });
  });

  testWidgets('a summary from the menu that fails is explained in its place, and '
      'not in a bar as well', (tester) async {
    await tester.pumpWidget(
      _app(
        segments: [_segment(0, 'ONE')],
        summaryController: _FailingSummaryController(
          const AppFailure(FailureKind.engineFailed, 'It broke.'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Write summary').last);
    await tester.pumpAndSettle();
    expect(find.text('It broke.'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a recording without a length yet has its strip as long as what '
      'was said in it', (tester) async {
    await tester.pumpWidget(
      _app(
        recording: _recording(
          state: RecordingLifecycle.recording,
          duration: Duration.zero,
        ),
        segments: [_segment(0, 'ONE'), _segment(1, 'TWO')],
      ),
    );
    await tester.pumpAndSettle();
    final strip = tester.widget<UtteranceStrip>(find.byType(UtteranceStrip));
    expect(strip.utterances, hasLength(2));
    expect(strip.total, strip.utterances.last.end);
  });

  testWidgets('while it is being recorded, a summary waits for the end of it', (
    tester,
  ) async {
    Future<void> pump(RecordUiState recorder) async {
      await tester.pumpWidget(
        _app(
          recording: _recording(state: RecordingLifecycle.recording),
          segments: [_segment(0, 'ONE')],
          view: DetailView.summary,
          recorder: recorder,
        ),
      );
      await tester.pumpAndSettle();
    }

    await pump(
      const RecordCapturing(
        CaptureState(status: CaptureStatus.recording, recordingId: 1),
      ),
    );
    expect(
      find.text('Written once the transcript is finished.'),
      findsOneWidget,
    );
    expect(find.text('Write summary'), findsNothing);
    expect(find.text('Change'), findsNothing);
    expect(find.text('Add a note'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    // The app was killed in the middle of it, and there is no more to come.
    await pump(const RecordIdle());
    expect(find.text('Write summary'), findsOneWidget);
    expect(find.text('Change'), findsOneWidget);
  });

  testWidgets('while it is being recorded, its page says nothing of its length '
      'or its audio, and offers no cleanup', (tester) async {
    Future<void> pump(RecordUiState recorder) async {
      await tester.pumpWidget(
        _app(
          recording: _recording(
            state: RecordingLifecycle.recording,
            duration: Duration.zero,
          ),
          segments: [_segment(0, 'ONE')],
          view: DetailView.transcript,
          recorder: recorder,
        ),
      );
      await tester.pumpAndSettle();
    }

    await pump(
      const RecordCapturing(
        CaptureState(status: CaptureStatus.recording, recordingId: 1),
      ),
    );
    expect(find.text('Tuesday 21 July'), findsOneWidget);
    expect(find.text('< 1 min'), findsNothing);
    expect(find.text('audio removed'), findsNothing);
    expect(find.text('TRANSCRIPT'), findsOneWidget);
    expect(find.text('ONE'), findsOneWidget);
    expect(find.text('AS TRANSCRIBED'), findsNothing);
    expect(find.text('Clean up'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    // The app was killed in the middle of it: what there is can be cleaned up.
    await pump(const RecordIdle());
    expect(find.text('Clean up'), findsOneWidget);
  });

  testWidgets('while it is being recorded, the menu has only what does not end '
      'it or need the end of it', (tester) async {
    Future<List<String?>> offered(RecordUiState recorder) async {
      await tester.pumpWidget(
        _app(
          recording: _recording(state: RecordingLifecycle.recording),
          segments: [_segment(0, 'ONE')],
          recorder: recorder,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      final labels = [
        for (final item in tester.widgetList<PopupMenuItem<VoidCallback>>(
          find.byType(PopupMenuItem<VoidCallback>),
        ))
          (item.child as Text?)?.data,
      ];
      await tester.pumpWidget(const SizedBox());
      return labels;
    }

    const made = ['Rename', 'Details', 'Export as Markdown'];
    expect(
      await offered(
        const RecordCapturing(
          CaptureState(status: CaptureStatus.recording, recordingId: 1),
        ),
      ),
      made,
    );
    expect(await offered(const RecordIdle()), [
      ...made,
      'Write summary',
      'Summarize as…',
      'Clean up transcript',
      'Delete',
    ], reason: 'the app was killed in the middle of it');
  });

  testWidgets('Details opens from the menu, right after Rename', (
    tester,
  ) async {
    await tester.pumpWidget(_app(segments: [_segment(0, 'ONE')]));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<PopupMenuItem<VoidCallback>>(find.byType(PopupMenuItem<VoidCallback>))
          .map((item) => (item.child! as Text).data)
          .take(2),
      ['Rename', 'Details'],
    );
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    expect(_inSheet('Recorded'), findsOneWidget);
    expect(_inSheet('Tuesday 21 July 2026, 14:30'), findsOneWidget);
    expect(_inSheet('Not kept'), findsOneWidget);
  });

  testWidgets('a copied summary keeps its lines apart', (tester) async {
    await tester.pumpWidget(
      _app(
        segments: [_segment(0, 'ONE')],
        notes: [
          _note(NoteKind.summary, 'The audit closes.', generatedBy: 'q'),
          _note(NoteKind.actionItems, 'Tell Maya\nBook it', generatedBy: 'q'),
        ],
      ),
    );
    await tester.pumpAndSettle();
    String? selected;
    final region = tester.state<SelectableRegionState>(
      find.byType(SelectableRegion),
    );
    region.selectAll();
    await tester.pump();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          selected = (call.arguments as Map)['text'] as String;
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
    Actions.invoke(
      tester.element(find.text('The audit closes.')),
      CopySelectionTextIntent.copy,
    );
    await tester.pumpAndSettle();
    expect(selected, 'The audit closes.\nTO DO\nTell Maya\nBook it');
  });
}
