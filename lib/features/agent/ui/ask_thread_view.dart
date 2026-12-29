// Framework: Flutter
// Screen: Ask → an open thread

/// A thread: the kept turns, then the one being asked now.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/scroll_edge_fade.dart';
import '../../../shared/widgets/surfaces.dart';
import '../ask_step_words.dart';
import '../ask_threads.dart';
import '../cited_answer.dart';
import 'ask_answer.dart';
import 'ask_controller.dart';
import 'ask_steps_line.dart';

/// ## Where it opens
///
/// At the newest question, not at the top of the thread and not at the bottom
/// of its answer. A `CustomScrollView` centred on the newest turn puts that
/// question at the top of the viewport at offset zero, with the earlier turns
/// scrollable *upward* from it — no measuring, no jump after the first frame,
/// and a lazily built list never has to guess how tall the turns above are.
/// A follow-up becomes the new centre, so asking one moves the reader to it.
class AskThreadView extends ConsumerStatefulWidget {
  const AskThreadView({required this.state, super.key});

  final AskInThread state;

  @override
  ConsumerState<AskThreadView> createState() => _AskThreadViewState();
}

class _AskThreadViewState extends ConsumerState<AskThreadView> {
  final _scroll = ScrollController();
  final _centre = UniqueKey();

  @override
  void didUpdateWidget(AskThreadView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final now = widget.state;
    final before = oldWidget.state;

    // A new question: bring its top edge back to the top of the viewport. The
    // turn before it has just moved above the centre, so offset zero is where
    // the new question now starts.
    if (now is AskWorking && before is! AskWorking && _scroll.hasClients) {
      if (reduceMotion(context)) {
        _scroll.jumpTo(0);
      } else {
        unawaited(
          _scroll.animateTo(
            0,
            duration: MinuteMotion.screen,
            curve: MinuteMotion.enterCurve,
          ),
        );
      }
    }

    // Announced once, when it is whole. A live region that spoke every token
    // would make the screen unusable with a screen reader.
    if (now is AskAnswered && before is AskAnswering) {
      final words = CitedAnswer.of(_answer).words;
      if (words.isNotEmpty) {
        unawaited(
          SemanticsService.sendAnnouncement(
            View.of(context),
            words,
            Directionality.of(context),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// The newest answer, which the controller holds until the next question.
  String get _answer =>
      ref.read(askControllerProvider.notifier).answer.value;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;

    // The first question is not set out again under a header that says it.
    final inHeader = state.titleIsFirstQuestion;
    final asksFirst = inHeader && state.earlier.isEmpty;
    Widget kept(SavedAskTurn turn) => _KeptTurn(
      turn,
      key: ValueKey('kept-${turn.id}'),
      asked: !(inHeader && turn == state.earlier.first),
    );

    // In a thread opened from the history the newest kept turn is the centre;
    // while asking, the live turn is.
    final (above, latest) = switch (state) {
      AskViewing(:final earlier) => (
        earlier.sublist(0, earlier.length - 1),
        kept(earlier.last),
      ),
      AskWorking(:final question, :final trail, :final status) => (
        state.earlier,
        _Turn(
          question: asksFirst ? null : question,
          children: [
            AskWorkingLine(
              steps: [for (final entry in trail) entry.asStep],
              writing: false,
              status: status,
            ),
          ],
        ),
      ),
      AskAnswering(:final question, :final trail) => (
        state.earlier,
        _Turn(
          question: asksFirst ? null : question,
          children: [
            AskWorkingLine(
              steps: [for (final entry in trail) entry.asStep],
              writing: true,
            ),
            WritingAnswer(
              text: ref.read(askControllerProvider.notifier).answer,
            ),
          ],
        ),
      ),
      AskAnswered(
        :final question,
        :final trail,
        :final notice,
        :final provenance,
        :final answeredAt,
      ) =>
        (
          state.earlier,
          _Turn(
            question: asksFirst ? null : question,
            children: [
              ..._outcome(
                steps: [for (final entry in trail) entry.asStep],
                question: question,
                answer: _answer,
                at: answeredAt,
                provenance: provenance,
                notice: notice,
              ),
            ],
          ),
        ),
      AskFailed(:final question, :final message) => (
        state.earlier,
        _Turn(
          question: asksFirst ? null : question,
          children: [
            _NoAnswer(question: question, tag: "COULDN'T ANSWER", why: message),
          ],
        ),
      ),
    };

    // Newest first, because a sliver before the centre grows upward from it:
    // index 0 is the turn directly above the current one.
    final newestFirst = above.reversed.toList();

    return ScrollEdgeFade(
      child: CustomScrollView(
        controller: _scroll,
        center: _centre,
        slivers: [
          SliverList.builder(
            itemCount: newestFirst.length,
            itemBuilder: (context, index) => kept(newestFirst[index]),
          ),
          SliverPadding(
            key: _centre,
            padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
            sliver: SliverToBoxAdapter(child: latest),
          ),
        ],
      ),
    );
  }
}

/// What is under a question that is over: how it was looked for, and the answer
/// or why there is none.
List<Widget> _outcome({
  required List<AskStep> steps,
  required String question,
  required String answer,
  required DateTime at,
  required String provenance,
  required String? notice,
}) => [
  if (steps.isNotEmpty) AskStepsLine(steps: steps, at: at),
  if (answer.trim().isNotEmpty)
    WrittenAnswerPanel(
      text: answer,
      at: at,
      provenance: provenance,
      notice: notice,
    )
  else
    _NoAnswer(
      question: question,
      tag: wasStopped(notice) ? 'STOPPED' : 'NO ANSWER',
      why: noAnswerWords(notice),
      failed: false,
    ),
];

/// A question and what came of it. The same for one that is being asked and one
/// from last week.
class _Turn extends StatelessWidget {
  const _Turn({required this.question, required this.children});

  /// Null for the one that is in the header.
  final String? question;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    // A line of words brings space of its own above it. A panel does not.
    final startsWithPanel = switch (children.firstOrNull) {
      AskWorkingLine() || AskStepsLine() => false,
      _ => true,
    };
    return Padding(
      padding: EdgeInsets.only(
        top: question == null && !startsWithPanel
            ? MinuteSpace.xs
            : MinuteSpace.lg,
        bottom: MinuteSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (question case final question?) ...[
            _Question(question),
            if (startsWithPanel) const SizedBox(height: MinuteSpace.md),
          ],
          ...children,
        ],
      ),
    );
  }
}

class _KeptTurn extends StatelessWidget {
  const _KeptTurn(this.turn, {required this.asked, super.key});

  final SavedAskTurn turn;

  /// Whether to set out its question.
  final bool asked;

  @override
  Widget build(BuildContext context) => _Turn(
    question: asked ? turn.question : null,
    children: _outcome(
      steps: turn.trail,
      question: turn.question,
      answer: turn.answer,
      at: turn.askedAt,
      provenance: turn.provenance,
      notice: turn.notice,
    ),
  );
}

/// The question.
///
/// Not a chat bubble. A thread here is a record — question, working, tagged
/// answer, sources — and bubbles would set the model's answers as one side of a
/// conversation with a person, which is the one thing they must never be
/// mistaken for.
class _Question extends StatelessWidget {
  const _Question(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.gutter),
      child: Panel(
        child: Semantics(
          header: true,
          child: Text(
            text,
            style: MinuteType.body.copyWith(color: colors.text),
          ),
        ),
      ),
    );
  }
}

/// A question that has no answer, why, and the way to ask it again.
///
/// The field clears when a question is sent, and one without an answer is not
/// kept, so without this it would have to be typed again from memory.
class _NoAnswer extends ConsumerWidget {
  const _NoAnswer({
    required this.question,
    required this.tag,
    required this.why,
    this.failed = true,
  });

  final String question;
  final String tag;
  final String why;

  /// False when nothing went wrong, and somebody stopped it.
  final bool failed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.gutter),
      child: Panel(
        accent: failed ? colors.alert : null,
        // The action's own height is the space below it.
        padding: const EdgeInsets.fromLTRB(
          MinuteSpace.lg,
          MinuteSpace.lg,
          MinuteSpace.lg,
          MinuteSpace.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tag(tag, tone: failed ? colors.alert : null),
            const SizedBox(height: MinuteSpace.md),
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                why,
                style: MinuteType.body.copyWith(color: colors.text),
              ),
            ),
            const SizedBox(height: MinuteSpace.xs),
            QuietAction(
              label: 'Try again',
              onTap: () => unawaited(
                ref.read(askControllerProvider.notifier).ask(question),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
