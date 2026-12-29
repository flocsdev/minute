// DESIGN BRIEF: someone coming back to a conversation, for what came out of it
// or for the exact words, and deciding whether to trust the record of it.
// LANGUAGE: instrument · live · candid → set as a document, not a chat log:
// what came out first, the words one tap away, the player always in the same
// place, and what the phone has done to either said in its heading.

// Framework: Flutter
// Screen: Minute detail

/// **Job:** say what came out of a conversation, and let its words be read,
/// heard and trusted.
/// **Hero:** the summary, then the transcript.
///
/// The name and the shape of the conversation lead, and scroll away. Under them
/// one control switches between the two views and stays pinned, so changing
/// one's mind an hour into a transcript costs no scrolling. The player is
/// pinned to the bottom of both.
///
/// Every competing mobile transcription product renders a transcript as a chat
/// log. Setting it as a document is both truer to what a transcript *is* and
/// immediately attributable in a screenshot (`docs/design/00-system.md`).
///
/// Both layers carry their state in their heading — `SUMMARY  NOT WRITTEN`,
/// `TRANSCRIPT  CLEANING UP  3 OF 14` — so a glance answers what is here,
/// what is happening, and what can be asked for
/// (`docs/design/02-minute-detail-status.md`). Which state, and which view a
/// recording opens on, is decided in `minute_status.dart`; how the words are
/// grouped is in `transcript_turns.dart`. The files beside this one only draw
/// it.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/models/spoken_language.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/sliver_list_from.dart';
import '../../playback/ui/transport.dart';
import '../minute_status.dart';
import '../recording.dart';
import '../retranscribe_controller.dart';
import '../speaker_order.dart';
import '../transcript_turns.dart';
import 'detail_actions.dart';
import 'detail_masthead.dart';
import 'detail_menu.dart';
import 'detail_view_switch.dart';
import 'summary_view.dart';
import 'transcript_heading.dart';
import 'transcript_turn_row.dart';
import 'user_note.dart';

class MinuteDetailScreen extends ConsumerStatefulWidget {
  const MinuteDetailScreen({
    required this.recording,
    this.initialView,
    this.focusSegmentId,
    super.key,
  });

  /// The row as it was when the screen was pushed. Shown only until the live
  /// row arrives — see [recordingProvider].
  final Recording recording;

  /// The view to open on, or null for the one that suits the recording
  /// ([defaultDetailView]).
  final DetailView? initialView;

  /// Opens the transcript at this segment and points it out.
  final int? focusSegmentId;

  @override
  ConsumerState<MinuteDetailScreen> createState() => _MinuteDetailScreenState();
}

class _MinuteDetailScreenState extends ConsumerState<MinuteDetailScreen>
    with TickerProviderStateMixin {
  /// How long a segment the screen was opened at stays pointed out.
  static const Duration _markHold = Duration(milliseconds: 1500);

  final _scroll = ScrollController();
  final _masthead = GlobalKey();
  final _turnList = GlobalKey();

  /// The arriving view. What it replaces is gone at once: two half-transparent
  /// pages of text over each other can be read as neither.
  late final _arrival = AnimationController(
    vsync: this,
    duration: MinuteMotion.local,
    value: 1,
  );
  late final Animation<double> _arrivalOpacity = CurvedAnimation(
    parent: _arrival,
    curve: MinuteMotion.enterCurve,
  );

  late final _mark = AnimationController(
    vsync: this,
    duration: MinuteMotion.local,
    value: 1,
  );
  Timer? _markTimer;
  bool _focusShown = false;

  /// The view on screen. Null until it was asked for or could be decided, and
  /// from then on only the switch changes it: a summary finishing must not turn
  /// the page someone is reading.
  late DetailView? _view = widget.focusSegmentId == null
      ? widget.initialView
      : DetailView.transcript;

  /// Set by the switch when it is used with the masthead scrolled away: the
  /// scroll offset at which it is, which the arriving view has to be able to
  /// reach however short it is.
  double? _collapsedAt;

  /// Where each view was left, from [_collapsedAt] down.
  double _summaryPlace = 0;
  ListPlace? _transcriptPlace;
  bool _switched = false;

  @override
  void dispose() {
    _markTimer?.cancel();
    _mark.dispose();
    _arrival.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// How far the page scrolls before the switch is pinned.
  double get _mastheadHeight => switch (_masthead.currentContext
      ?.findRenderObject()) {
    RenderBox(hasSize: true, :final size) => size.height,
    _ => 0,
  };

  void _show(DetailView view) {
    final from = _view ?? DetailView.summary;
    if (view == from) return;

    final masthead = _mastheadHeight;
    final offset = _scroll.hasClients ? _scroll.offset : 0.0;
    final collapsed = offset >= masthead;

    switch (from) {
      case DetailView.summary:
        _summaryPlace = collapsed ? offset - masthead : 0;
      case DetailView.transcript:
        _transcriptPlace = SliverListFrom.topOf(_turnList.currentContext);
    }

    setState(() {
      _view = view;
      _collapsedAt = collapsed ? masthead : null;
      // With the masthead showing, it stays exactly where it is and the other
      // view starts under it. Only below it is there a place to go back to.
      if (!collapsed) _transcriptPlace = null;
      _switched = true;
    });
    if (collapsed) {
      // Before the next layout, which is the first that has the other view in
      // it. The transcript goes on from here to its own place by itself.
      _scroll.position.correctPixels(
        masthead + (view == DetailView.summary ? _summaryPlace : 0),
      );
    }
    unawaited(
      (_arrival..duration = enterDuration(context)).forward(from: 0),
    );
  }

  /// Runs once, after the frame that first shows the segment asked for.
  void _focusArrived() {
    if (!mounted) return;
    // Near the end there may not be a screenful below the segment. Landing
    // there now, rather than leaving it to a spring.
    final position = _scroll.position;
    if (position.pixels > position.maxScrollExtent) {
      position.jumpTo(position.maxScrollExtent);
    }
    // The list scrolled the page from inside a layout, which tells nobody.
    setState(() {});
    // Without motion there is no fade to say "this one": it stays marked until
    // the reader moves on ([_onScroll]).
    if (reduceMotion(context)) return;
    _markTimer = Timer(_markHold, () => unawaited(_mark.reverse()));
  }

  bool _onScroll(UserScrollNotification notification) {
    if (_focusShown && reduceMotion(context)) _mark.value = 0;
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final recording = ref.watch(recordingProvider(widget.recording.id)) ??
        widget.recording;
    final segments = ref.watch(segmentsProvider(recording.id));
    final notes = ref.watch(notesProvider(recording.id));
    final summaryJob = ref.watch(summaryStatusProvider(recording.id));
    final readiness = ref.watch(summaryReadinessProvider);
    final colors = MinuteTheme.colorsOf(context);

    final noteList = notes.value ?? const <Note>[];
    final summary = _noteOfKind(noteList, NoteKind.summary);
    final segmentList = segments.value ?? const <TranscriptSegment>[];
    final speakersNow = ref.watch(speakersInProvider(recording.id));
    final speakers = {
      for (final speaker in speakersNow.value ?? const <Speaker>[])
        speaker.id: speaker,
    };

    final transcript = transcriptStatusFor(
      recording: recording,
      segmentCount: segmentList.length,
      transcriptionRunning: ref.watch(
        transcriptionRunningProvider(recording.id),
      ),
      recleaning: ref.watch(cleanupRunningProvider(recording.id)),
      cleanup: ref.watch(cleanupStatusProvider(recording.id)),
      again: ref.watch(retranscribeProvider.select((m) => m[recording.id])),
    );

    // Transcribe again finished: the rows have already changed in place, and
    // this says what changed them. Success is the job disappearing; a
    // failure stays in the heading instead.
    ref.listen(retranscribeProvider.select((m) => m[recording.id]), (
      previous,
      next,
    ) {
      if (previous is! RetranscribeRunning || next != null) return;
      final code = previous.language;
      final done = code == null
          ? 'Transcribed again, with the language detected'
          : 'Transcribed again in ${spokenLanguageFor(code)?.name ?? code}';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(done)));
    });

    final beingRecorded = watchBeingRecorded(ref, recording);

    // Until both streams have answered, "no summary" and "no transcript" are
    // not facts yet. Saying nothing for a frame beats a Write summary button
    // that becomes a summary under the user's thumb.
    final slot = notes.hasValue && segments.hasValue
        ? summarySlotFor(
            recording: recording,
            summary: summary,
            points: _noteOfKind(noteList, NoteKind.keyPoints),
            actions: _noteOfKind(noteList, NoteKind.actionItems),
            job: summaryJob,
            readiness: readiness,
            transcript: transcript,
            hasTranscript: segmentList.any((s) => !s.isGap),
            beingRecorded: beingRecorded,
          )
        : const SummaryChecking();
    _view ??= defaultDetailView(slot: slot, transcript: transcript);

    final retranscribing = transcript is TranscriptRetranscribing;
    final transcriptSettled = isTranscriptSettled(
      recording,
      retranscribing: retranscribing,
    );
    final cleaning = transcript is TranscriptCleaning;
    final summaryActive = summaryJob?.isActive ?? false;
    // Not offered over a running job, which has already asked its question, or
    // where picking one could not be acted on.
    final rewritesAt = watchRewritePlace(ref);
    final canChangeShape =
        rewritesAt != null &&
        transcriptSettled &&
        !summaryActive &&
        !beingRecorded;

    final order = speakerOrder(segmentList.map((s) => s.speakerId));

    final view = _view ?? DetailView.summary;
    final content = switch (view) {
      DetailView.summary => <Widget>[
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SummarySection(
                recording: recording,
                slot: slot,
                onChangeShape: canChangeShape
                    ? () => chooseSummaryShape(
                        context,
                        ref,
                        recording,
                        hasSummary: summary != null,
                        rewritesAt: rewritesAt,
                      )
                    : null,
              ),
              // Not before the notes have been read: *Add a note* over one that
              // is there would replace it.
              if (notes.hasValue)
                UserNoteSection(
                  recordingId: recording.id,
                  note: _noteOfKind(noteList, NoteKind.userNote),
                ),
            ],
          ),
        ),
      ],
      DetailView.transcript => <Widget>[
        SliverToBoxAdapter(
          child: TranscriptHeading(
            recording: recording,
            status: transcript,
            // Offered only over something to clean that is all there, on a
            // device that can. The online model never cleans.
            canClean: ref.watch(llmReadinessProvider) == LlmReadiness.ready &&
                !beingRecorded &&
                segmentList.any((s) => !s.isGap),
          ),
        ),
        // Who is speaking decides how tall the rows are, so the list waits for
        // the names too, and a transcript opened at a line stays at it.
        _transcript(
          recording,
          speakersNow.hasValue || speakersNow.hasError
              ? segments
              : const AsyncLoading(),
          speakers,
          order,
          canCorrect: transcriptSettled && !cleaning,
        ),
      ],
    };

    return Scaffold(
      backgroundColor: colors.void_,
      appBar: AppBar(
        backgroundColor: colors.void_,
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back, size: 22),
          color: colors.text,
          tooltip: 'Back',
        ),
        actions: [
          DetailMenu(
            recording: recording,
            summary: summary,
            summaryActive: summaryActive,
            cleaning: cleaning,
            transcriptSettled: transcriptSettled,
            retranscribing: retranscribing,
          ),
        ],
      ),
      // The scaffold lays the page out above it, so it never covers a line, and
      // a SnackBar comes up over it.
      bottomNavigationBar: recording.audioRetained
          ? Transport(recordingId: recording.id, length: recording.duration)
          : null,
      body: SafeArea(
        top: false,
        child: NotificationListener<UserScrollNotification>(
          onNotification: _onScroll,
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverToBoxAdapter(
                child: DetailMasthead(
                  key: _masthead,
                  recording: recording,
                  segments: segmentList,
                  speakers: speakers,
                  speakerOrder: order,
                  beingRecorded: beingRecorded,
                ),
              ),
              PinnedHeaderSliver(
                child: ListenableBuilder(
                  listenable: _scroll,
                  builder: (context, _) => DetailViewSwitch(
                    selected: view,
                    onSelect: _show,
                    pinned: _scroll.hasClients && _scroll.offset > _mastheadHeight,
                  ),
                ),
              ),
              for (final sliver in content)
                SliverFadeTransition(opacity: _arrivalOpacity, sliver: sliver),
              const SliverToBoxAdapter(
                child: SizedBox(height: MinuteSpace.xxl),
              ),
              if (_collapsedAt case final collapsedAt?)
                _FillBelow(scrolledPast: collapsedAt),
            ],
          ),
        ),
      ),
    );
  }

  Widget _transcript(
    Recording recording,
    AsyncValue<List<TranscriptSegment>> segments,
    Map<int, Speaker> speakers,
    Map<int, int> order, {
    required bool canCorrect,
  }) {
    switch (segments) {
      case AsyncData(:final value):
        final items = transcriptItems(value);
        if (items.isEmpty) {
          return const SliverToBoxAdapter(child: NoTranscript());
        }

        final focusId = widget.focusSegmentId;
        final focused = focusId == null
            ? -1
            : items.indexWhere(
                (item) =>
                    item is TranscriptTurn &&
                    item.indexOfSegment(focusId) != null,
              );
        if (focused >= 0 && !_focusShown) {
          _focusShown = true;
          WidgetsBinding.instance.addPostFrameCallback((_) => _focusArrived());
        }

        // EDGE: 10,000 segments — virtualized, never a Column.
        return SliverListFrom.builder(
          key: _turnList,
          start: switch (_switched ? _transcriptPlace : null) {
            // A cleanup or a re-run may have left fewer rows than there were.
            final place? when place.index < items.length => place,
            _ when !_switched && focused >= 0 => ListPlace(focused),
            _ => null,
          },
          itemCount: items.length,
          itemBuilder: (context, index) => switch (items[index]) {
            final TranscriptGap gap => TranscriptGapRow(gap: gap),
            final TranscriptTurn turn => TranscriptTurnRow(
              turn: turn,
              playableIn: recording.audioRetained ? recording.id : null,
              speaker: speakers[turn.speakerId],
              speakerIndex: order[turn.speakerId],
              // NO SPEAKERS DETECTED: no names and no rules, and the body takes
              // the full measure. A voice note should not carry an empty
              // column.
              showSpeakers: speakers.isNotEmpty,
              canCorrect: canCorrect,
              mark: index == focused && focusId != null
                  ? SegmentMark(focusId, _mark)
                  : null,
            ),
          },
        );
      case AsyncError(:final error):
        return SliverToBoxAdapter(child: NoTranscript(detail: '$error'));
      case _:
        return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
  }

  static Note? _noteOfKind(List<Note> notes, NoteKind kind) {
    for (final note in notes) {
      if (note.kind == kind) return note;
    }
    return null;
  }
}

/// As much empty page as it takes for a short view to be scrolled past the
/// masthead, and none under a long one. Without it, switching to a two-line
/// summary from the middle of a transcript would pull the masthead back down.
class _FillBelow extends StatelessWidget {
  const _FillBelow({required this.scrolledPast});

  final double scrolledPast;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) => SliverToBoxAdapter(
      child: SizedBox(
        height: math.max(
          0,
          scrolledPast +
              constraints.viewportMainAxisExtent -
              constraints.precedingScrollExtent,
        ),
      ),
    ),
  );
}
