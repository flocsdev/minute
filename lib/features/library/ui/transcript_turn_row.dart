// DESIGN BRIEF: someone reading a conversation back, and stopping at a sentence
// to hear it again or take it with them.
// LANGUAGE: instrument · live · candid → set as a document: the speaker's name
// and a time over a paragraph, with their colour as a rule down its whole side.

// Framework: Flutter
// Screen: Minute detail → Transcript → its rows

/// One turn of the transcript, and the marker where it was interrupted.
///
/// A turn is one paragraph, but the segments in it stay separate things: a tap
/// plays from the one under the finger, a long press acts on that one, and the
/// one being heard is marked by itself.
library;

import 'dart:async';
import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/logging.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../playback/playback_controller.dart';
import '../recording.dart';
import '../transcript_turns.dart';
import 'correct_line_sheet.dart';
import 'detail_sections.dart';
import 'speaker_sheet.dart';

/// One segment to point out, and how strongly.
class SegmentMark {
  const SegmentMark(this.segmentId, this.strength);

  final int segmentId;

  /// 1 is marked, 0 is not.
  final Animation<double> strength;
}

class TranscriptTurnRow extends ConsumerStatefulWidget {
  const TranscriptTurnRow({
    required this.turn,
    this.playableIn,
    this.speaker,
    this.speakerIndex,
    this.showSpeakers = false,
    this.canCorrect = false,
    this.mark,
    super.key,
  });

  final TranscriptTurn turn;

  /// The recording whose audio this turn can play from, or null when the audio
  /// is not on the phone.
  final int? playableIn;

  final Speaker? speaker;

  /// First-spoke order, which is what picks the colour. Null when this turn was
  /// never attributed — drawn in the neutral speaker colour rather than hidden,
  /// because an unattributed turn still happened.
  final int? speakerIndex;

  /// False when nothing in this recording was attributed: no names, no rules,
  /// and the time stands alone.
  final bool showSpeakers;

  /// False while a job is still writing the transcript, and would write over
  /// the correction or take the line away from under it.
  final bool canCorrect;

  /// The segment the screen was opened at, when it is in this turn.
  final SegmentMark? mark;

  @override
  ConsumerState<TranscriptTurnRow> createState() => _TranscriptTurnRowState();
}

class _TranscriptTurnRowState extends ConsumerState<TranscriptTurnRow> {
  final _paragraph = GlobalKey();

  /// The segment its menu is open over.
  int? _held;

  TranscriptTurn get _turn => widget.turn;

  /// Which segment is under [global]. Anything above the paragraph is the
  /// turn's own line, and means its beginning.
  int _segmentAt(Offset global) {
    final box = _paragraph.currentContext?.findRenderObject();
    if (box is! RenderParagraph) return 0;
    final local = box.globalToLocal(global);
    if (local.dy < 0) return 0;
    return _turn.segmentAtCharacter(box.getPositionForOffset(local).offset);
  }

  void _playFrom(int index) {
    final recordingId = widget.playableIn;
    if (recordingId == null) return;
    unawaited(
      ref
          .read(playbackControllerProvider(recordingId).notifier)
          .playFrom(_turn.segments[index].start),
    );
  }

  Future<void> _copy(String text) async {
    final messenger = ScaffoldMessenger.of(context);
    String said;
    try {
      await Clipboard.setData(ClipboardData(text: text));
      said = 'Copied';
    } on Object catch (error, stack) {
      logError('library', 'could not copy from a transcript', error, stack);
      said = "Couldn't copy that. Try again.";
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(said)));
  }

  /// What can be done with segment [index]. A list, so another action is
  /// another entry.
  List<MenuAction> _actionsOn(int index) => [
    MenuAction('Copy', () => unawaited(_copy(_turn.textAt(index)))),
    if (widget.playableIn != null)
      MenuAction('Play from here', () => _playFrom(index)),
    if (widget.canCorrect)
      MenuAction('Correct…', () => _correct(_turn.segments[index])),
  ];

  void _correct(TranscriptSegment segment) =>
      unawaited(showCorrectLineSheet(context, segment: segment));

  Future<void> _openMenu(Offset global) async {
    final index = _segmentAt(global);

    // The segment stays marked while its menu is open: the paragraph does not
    // show where one segment ends and the next begins, and *Copy* has to say
    // of what.
    setState(() => _held = index);
    final act = await showMenuAt(context, global, _actionsOn(index));
    if (!mounted) return;
    setState(() => _held = null);
    act?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final recordingId = widget.playableIn;
    final speaker = widget.showSpeakers ? widget.speaker : null;

    // Selected per row, so a playhead moving inside one segment rebuilds
    // nothing, and crossing into the next rebuilds one turn or two.
    final heard = recordingId == null
        ? null
        : ref.watch(
            playbackControllerProvider(
              recordingId,
            ).select((s) => _turn.segmentHeardAt(s.playhead)),
          );

    final time = Text(
      formatTimecodeShort(_turn.start),
      // Luminance, not hue: the turn being heard steps up to `text`.
      style: MinuteType.reading_.copyWith(
        color: heard == null ? colors.mute : colors.text,
      ),
    );

    return Semantics(
      container: true,
      label: [
        formatTimecodeShort(_turn.start),
        ?speaker?.label,
        _turn.text,
      ].join('. '),
      onTap: recordingId == null ? null : () => _playFrom(0),
      onTapHint: recordingId == null ? null : 'play from here',
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Copy'): () =>
            unawaited(_copy(_turn.text)),
        // The menu belongs to the line under the finger, which this node
        // cannot tell, so each line is an action and says which one it is.
        if (widget.canCorrect)
          for (final (index, segment) in _turn.segments.indexed)
            CustomSemanticsAction(
              label: _turn.segments.length == 1
                  ? 'Correct this line'
                  : 'Correct “${_opening(_turn.textAt(index))}”',
            ): () =>
                _correct(segment),
        // The name is a target of its own on screen, and this node covers it.
        if (speaker != null)
          CustomSemanticsAction(label: 'Rename ${speaker.label}'): () =>
              unawaited(
                showSpeakerSheet(
                  context,
                  ref,
                  speaker,
                  recordingId: _turn.recordingId,
                ),
              ),
      },
      excludeSemantics: true,
      // The whole turn is the target, down to the space around the words. No
      // press scaling: a paragraph shrinking under the thumb is a lot of
      // motion for "start here"; the mark and the playhead arriving are the
      // confirmation. The speaker's name keeps its own tap, as the innermost.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: recordingId == null
            ? null
            : (details) => _playFrom(_segmentAt(details.globalPosition)),
        onLongPressStart: (details) =>
            unawaited(_openMenu(details.globalPosition)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            MinuteSpace.gutter,
            0,
            MinuteSpace.gutter,
            MinuteSpace.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.showSpeakers)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    // A long name wraps in what the time leaves over, so the
                    // time is always there.
                    Expanded(
                      child: speaker == null
                          ? const SizedBox.shrink()
                          : _SpeakerName(
                              speaker: speaker,
                              recordingId: _turn.recordingId,
                            ),
                    ),
                    const SizedBox(width: MinuteSpace.md),
                    Padding(padding: _headerPadding, child: time),
                  ],
                )
              else
                Padding(padding: _headerPadding, child: time),
              Container(
                // The speaker's colour, as a rule down the turn.
                //
                // This is what ties the transcript to the strip above it: the
                // block and the paragraph carry the same colour, so following
                // one person through a conversation is following a colour down
                // the page. It is a rule and not a tint on the text, because
                // muted speaker colours cannot carry body copy at 4.5:1.
                decoration: widget.showSpeakers
                    ? BoxDecoration(
                        border: Border(
                          left: BorderSide(
                            color: colors.speaker(widget.speakerIndex),
                            width: 2,
                          ),
                        ),
                      )
                    : null,
                padding: widget.showSpeakers
                    ? const EdgeInsets.only(left: MinuteSpace.md)
                    : EdgeInsets.zero,
                child: _words(colors, heard),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _words(MinuteColors colors, int? heard) {
    final mark = widget.mark;
    final markedIndex = _turn.indexOfSegment(mark?.segmentId);

    return CustomPaint(
      painter: _MarkPainter(
        paragraph: _paragraph,
        // Not `ridge`, one step off the page: in daylight that is a grey on a
        // grey, and this has to be found at a glance while listening. It is
        // also what selected text sits on.
        color: colors.line,
        marked: {
          for (final index in {?heard, ?_held}) _turn.charactersOf(index),
        },
        fading: markedIndex == null ? null : _turn.charactersOf(markedIndex),
        strength: mark?.strength ?? kAlwaysDismissedAnimation,
      ),
      child: Text(
        _turn.text,
        key: _paragraph,
        style: MinuteType.reading.copyWith(color: colors.text),
      ),
    );
  }
}

/// The first few words of a line, enough to know it by.
String _opening(String line) {
  const words = 6;
  final all = line.split(' ');
  return all.length <= words ? line : '${all.take(words).join(' ')}…';
}

/// The ground behind some of a paragraph's words.
///
/// Drawn here and not as the text's own background, which is only as tall as
/// the letters' line box and leaves a hairline of page between two lines.
class _MarkPainter extends CustomPainter {
  _MarkPainter({
    required this.paragraph,
    required this.color,
    required this.marked,
    required this.fading,
    required this.strength,
  }) : super(repaint: strength);

  final GlobalKey paragraph;
  final Color color;

  /// The characters marked outright.
  final Set<TextRange> marked;

  /// The characters marked as strongly as [strength] says.
  final TextRange? fading;
  final Animation<double> strength;

  @override
  void paint(Canvas canvas, Size size) {
    final text = paragraph.currentContext?.findRenderObject();
    if (text is! RenderParagraph) return;
    for (final range in marked) {
      _paintRange(canvas, text, range, color);
    }
    if (fading case final range? when !marked.contains(range)) {
      _paintRange(
        canvas,
        text,
        range,
        color.withValues(alpha: color.a * strength.value),
      );
    }
  }

  void _paintRange(
    Canvas canvas,
    RenderParagraph text,
    TextRange range,
    Color color,
  ) {
    if (color.a == 0) return;
    // One path, so that where two lines meet nothing is drawn twice.
    var ground = Path();
    double? above;
    for (final box in text.getBoxesForSelection(
      TextSelection(baseOffset: range.start, extentOffset: range.end),
      boxHeightStyle: BoxHeightStyle.includeLineSpacingMiddle,
    )) {
      final rect = box.toRect();
      // Up to the line above, over what the line boxes leave between them.
      final top = above != null && rect.top >= above - 1 ? above : rect.top;
      ground = Path.combine(
        PathOperation.union,
        ground,
        Path()..addRect(Rect.fromLTRB(rect.left, top, rect.right, rect.bottom)),
      );
      above = rect.bottom;
    }
    canvas.drawPath(ground, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.color != color ||
      old.fading != fading ||
      old.strength != strength ||
      !setEquals(old.marked, marked);
}

/// Above the words, and most of the space between one turn and the next. It is
/// inside the header so that a name, which is a target, is not a 20 dp one.
const EdgeInsets _headerPadding = EdgeInsets.only(
  top: MinuteSpace.md,
  bottom: MinuteSpace.xs,
);

/// A speaker's name, and the way into correcting it.
///
/// Attribution is a suggestion, so the name is always a target: tapping it
/// opens the rename sheet, and renaming onto an existing name is how two
/// voices that are one person get merged.
class _SpeakerName extends ConsumerWidget {
  const _SpeakerName({required this.speaker, required this.recordingId});

  final Speaker speaker;
  final int recordingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    return Align(
      alignment: Alignment.topLeft,
      heightFactor: 1,
      child: Pressable(
        onTap: () => unawaited(
          showSpeakerSheet(context, ref, speaker, recordingId: recordingId),
        ),
        semanticLabel: 'Rename ${speaker.label}',
        child: Padding(
          padding: _headerPadding,
          child: Text(
            speaker.label,
            style: MinuteType.secondaryStrong.copyWith(
              // A generated placeholder is dimmer than a name a person chose.
              // The design has to be able to say "this is a guess".
              color: speaker.isNamed ? colors.text : colors.mute,
            ),
          ),
        ),
      ),
    );
  }
}

/// An explicit gap, never a silent splice.
class TranscriptGapRow extends StatelessWidget {
  const TranscriptGapRow({required this.gap, super.key});

  final TranscriptGap gap;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: MinuteSpace.gutter,
        vertical: MinuteSpace.lg,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            const Expanded(child: Rule()),
            // Capped, so large text wraps between the rules and does not push
            // them off the page.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: constraints.maxWidth - MinuteSpace.xxxl,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.md),
                child: Text(
                  formatInterruption(gap.length),
                  textAlign: TextAlign.center,
                  style: MinuteType.label.copyWith(color: colors.warn),
                ),
              ),
            ),
            const Expanded(child: Rule()),
          ],
        ),
      ),
    );
  }
}

/// NOTHING TO READ: said, never an empty page.
class NoTranscript extends StatelessWidget {
  const NoTranscript({this.detail, super.key});

  final String? detail;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.gutter),
      child: Text(
        detail == null ? 'Nothing was transcribed.' : 'Could not read: $detail',
        style: MinuteType.readingItalic.copyWith(color: colors.mute),
      ),
    );
  }
}
