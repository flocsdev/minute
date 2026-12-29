/// Ask's state machine.
///
/// **Ask keeps its threads.** A question that got an answer is kept on this
/// phone with the answer, its tag and the steps it took, and the next question
/// asked from the same screen continues the thread: the answer routes are given
/// the turns before it (`follow_up.dart`). It used to be ephemeral by decision;
/// that decision is reversed in `docs/decisions.md` (D7), with what it costs.
///
/// Only a turn that wrote something is kept. A question that failed before any
/// answer arrived leaves no row behind — retrying it is one tap, and a history
/// of empty failures is noise the user would have to delete by hand.
///
/// **Token deltas do not go through Riverpod.** The precedent is already in the
/// codebase: `CaptureController.level` is a `ValueListenable<double>` handed
/// straight to `LevelMeter`, because a provider invalidation per audio buffer
/// would rebuild the tree eight times a second for nothing. Streaming tokens are
/// the same shape of problem. [AskState] carries the *phase*; [answer] carries
/// the *text*, and only the answer paragraph listens to it.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../core/logging.dart';
import '../agent_loop.dart';
import '../ask_threads.dart';

/// One line in the trail, as the UI shows it.
class TrailEntry {
  TrailEntry({
    required this.id,
    required this.summary,
    this.output,
    this.isError = false,
  });

  final String id;
  final String summary;

  /// Filled in when the tool returns. Null while it is still running, which is
  /// what the UI renders as in-progress.
  String? output;
  bool isError;

  /// As it is kept.
  AskStep get asStep =>
      AskStep(summary: summary, output: output, isError: isError);
}

sealed class AskState {
  const AskState();
}

/// No thread open: the history and the suggestions.
final class AskIdle extends AskState {
  const AskIdle();
}

/// No local model and no key. Two real routes, never a dead end.
final class AskUnavailable extends AskState {
  const AskUnavailable();
}

/// A thread is on screen.
///
/// [earlier] is every kept turn above the current one. [threadId] is null until
/// the first answer has been kept — a thread exists in the store only once it
/// has something in it.
sealed class AskInThread extends AskState {
  const AskInThread({this.threadId, this.title, this.earlier = const []});

  final int? threadId;
  final String? title;
  final List<SavedAskTurn> earlier;

  /// What is being asked now, or null in a thread that is only being read.
  String? get question;

  /// Whether [title] is the thread's first question, word for word. The screen
  /// then has it in its header, and does not set it out a second time.
  bool get titleIsFirstQuestion => switch (earlier.firstOrNull?.question ??
      question) {
    final first? => titleSays(title, first),
    null => false,
  };
}

/// A thread opened from the history, with nothing running.
final class AskViewing extends AskInThread {
  const AskViewing({
    required int super.threadId,
    required String super.title,
    required super.earlier,
  });

  @override
  String? get question => null;
}

/// The question is in, nothing has come back. On a local 4B the first tool call
/// can be 10–20 s away because of prefill, so this state has to be designed
/// rather than assumed away.
final class AskWorking extends AskInThread {
  const AskWorking({
    required this.question,
    required this.trail,
    this.status,
    super.threadId,
    super.title,
    super.earlier,
  });

  @override
  final String question;
  final List<TrailEntry> trail;

  /// "Synthesizing answer…" and similar.
  final String? status;
}

/// Answer text is arriving. The text itself is on the notifier, not here.
final class AskAnswering extends AskInThread {
  const AskAnswering({
    required this.question,
    required this.trail,
    this.provenance = defaultProvenance,
    super.threadId,
    super.title,
    super.earlier,
  });

  @override
  final String question;
  final List<TrailEntry> trail;

  /// The answer's tag — see [ArchiveAsker.provenance].
  final String provenance;
}

/// The tag for an answer whose route did not say. Local, because that is the
/// default route; an answer from elsewhere always says.
const String defaultProvenance = 'ANSWER · WRITTEN ON THIS DEVICE';

final class AskAnswered extends AskInThread {
  const AskAnswered({
    required this.question,
    required this.trail,
    required this.answeredAt,
    this.notice,
    this.provenance = defaultProvenance,
    super.threadId,
    super.title,
    super.earlier,
  });

  @override
  final String question;
  final List<TrailEntry> trail;

  /// The answer's tag — see [ArchiveAsker.provenance].
  final String provenance;

  /// When it was finished. What it cites is looked up in the archive as it was
  /// called then.
  final DateTime answeredAt;

  /// "Stopped after 15 steps", "Limited on this device" — shown alongside a
  /// real answer rather than instead of one.
  final String? notice;

  AskAnswered _keptIn({required int threadId, required String title}) =>
      AskAnswered(
        question: question,
        trail: trail,
        answeredAt: answeredAt,
        notice: notice,
        provenance: provenance,
        threadId: threadId,
        title: title,
        earlier: earlier,
      );

  AskAnswered _notKept(String reason) => AskAnswered(
    question: question,
    trail: trail,
    answeredAt: answeredAt,
    notice: notice == null ? reason : '$notice · $reason',
    provenance: provenance,
    threadId: threadId,
    title: title,
    earlier: earlier,
  );
}

final class AskFailed extends AskInThread {
  const AskFailed({
    required this.question,
    required this.message,
    super.threadId,
    super.title,
    super.earlier,
  });

  @override
  final String question;
  final String message;
}

/// The thread a run belongs to, captured when it starts.
typedef _Thread = ({int? id, String? title, List<SavedAskTurn> earlier});

class AskController extends Notifier<AskState> {
  /// The streaming answer. Rebuilt per token; watched only by the paragraph.
  final ValueNotifier<String> answer = ValueNotifier('');

  StreamSubscription<AgentEvent>? _run;
  AgentInterrupter? _interrupter;

  /// The running route's tag, held for the states built outside [ask].
  String _provenance = defaultProvenance;
  bool _onDevice = true;
  void Function()? _unregisterPreempt;

  /// The write of the most recent answer, while it is in flight. A follow-up
  /// waits for it, so the turn it continues from has a thread to land in.
  Future<SavedAskTurn?> _keeping = Future.value();

  /// Bumped by every run and every close, so a write that finishes after the
  /// user has moved on does not drag the screen back to it.
  int _generation = 0;

  @override
  AskState build() {
    ref.onDispose(() {
      _interrupter?.stop();
      unawaited(_run?.cancel());
      _unregisterPreempt?.call();
      answer.dispose();
    });
    return const AskIdle();
  }

  AskThreadRepository get _threads => ref.read(askThreadRepositoryProvider);

  /// True while a model is writing.
  bool get isGenerating => state is AskWorking || state is AskAnswering;

  /// Asks [question] — in the open thread, or in a new one when none is open.
  Future<void> ask(String question) async {
    if (question.trim().isEmpty) return;
    if (_run != null) _interrupter?.stop();
    await _run?.cancel();
    _run = null;
    final generation = ++_generation;

    final thread = await _continuing();
    if (generation != _generation) return;

    answer.value = '';
    final trail = <TrailEntry>[];
    state = AskWorking(
      question: question,
      trail: trail,
      threadId: thread.id,
      title: thread.title ?? threadTitleFor(question),
      earlier: thread.earlier,
    );

    final ArchiveAsker? asker;
    try {
      asker = await ref.read(archiveAskerProvider.future);
    } on Object catch (error) {
      state = _failed(thread, question, 'Ask could not start: $error');
      return;
    }
    if (generation != _generation) return;
    if (asker == null) {
      state = const AskUnavailable();
      return;
    }
    final provenance = _provenance = asker.provenance;
    _onDevice = asker.isOnDevice;

    final interrupter = _interrupter = AgentInterrupter();

    // Recording always wins. The loop checks this at each iteration boundary
    // and winds up through the synthesis fallback rather than being killed, so
    // work already paid for still produces an answer.
    _unregisterPreempt?.call();
    _unregisterPreempt = ref
        .read(inferenceSchedulerProvider)
        .onPreemptRequested(interrupter.preempt);

    String? notice;
    final history = [
      for (final turn in thread.earlier)
        PriorTurn(question: turn.question, answer: turn.answer),
    ];

    _run = asker
        .run(question, history: history, interrupter: interrupter)
        .listen(
          (event) {
            switch (event) {
              case AgentText(:final delta):
                answer.value += delta;
                if (state is! AskAnswering) {
                  state = AskAnswering(
                    question: question,
                    trail: trail,
                    provenance: provenance,
                    threadId: thread.id,
                    title: _titleOf(thread, question),
                    earlier: thread.earlier,
                  );
                }
              case AgentToolCall(:final id, :final summary):
                trail.add(TrailEntry(id: id, summary: summary));
                _refresh(thread, question, trail, notice);
              case AgentToolResult(:final id, :final output, :final isError):
                final entry = trail.where((e) => e.id == id).firstOrNull;
                entry
                  ?..output = output
                  ..isError = isError;
                _refresh(thread, question, trail, notice);
              case AgentStatus(:final message):
                notice = message;
                _refresh(thread, question, trail, notice);
              case AgentError(:final message):
                state = _failed(thread, question, message);
            }
          },
          onError: (Object error) {
            state = _failed(thread, question, 'Something went wrong: $error');
          },
          onDone: () {
            _unregisterPreempt?.call();
            _unregisterPreempt = null;
            _run = null;
            if (state is AskFailed) return;
            _finish(thread, question, trail, notice);
          },
        );
  }

  /// Stops generation. Whatever was written is shown, and kept, with the
  /// notice "Stopped" beside it.
  void stop() {
    _interrupter?.stop();
    unawaited(_run?.cancel());
    _run = null;
    _unregisterPreempt?.call();
    _unregisterPreempt = null;

    if (state case AskAnswering(:final question, :final trail) ||
        AskWorking(:final question, :final trail)) {
      final current = state as AskInThread;
      _finish(
        (id: current.threadId, title: current.title, earlier: current.earlier),
        question,
        trail,
        'Stopped',
      );
    }
  }

  /// Opens a kept thread to read or continue.
  Future<void> open(int threadId) async {
    await close();
    final generation = _generation;
    final AskThread? thread;
    try {
      thread = await _threads.open(threadId);
    } on Object catch (error) {
      logWarning('ask', 'could not open thread $threadId', error);
      return;
    }
    if (generation != _generation || thread == null) return;
    if (thread.turns.isEmpty) return;
    state = AskViewing(
      threadId: thread.id,
      title: thread.title,
      earlier: thread.turns,
    );
  }

  /// Back to the history. A running answer is stopped first and kept with
  /// what it had written — leaving the thread is not the same as discarding it.
  Future<void> close() async {
    if (isGenerating) stop();
    _generation++;
    await _keeping;
    answer.value = '';
    state = const AskIdle();
  }

  /// Renames a kept thread — the open one or any in the history.
  Future<void> renameThread(int threadId, String title) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    await _keeping;
    await _threads.rename(threadId, trimmed);
    state = switch (state) {
      AskViewing(threadId: final open?, :final earlier) when open == threadId =>
        AskViewing(threadId: threadId, title: trimmed, earlier: earlier),
      final AskAnswered answered when answered.threadId == threadId =>
        answered._keptIn(threadId: threadId, title: trimmed),
      final other => other,
    };
  }

  /// Deletes a thread, closing it first if it is the one on screen. Returns
  /// what was deleted, for Undo.
  Future<AskThreadSnapshot?> delete(int threadId) async {
    // The open thread's newest answer may still be on its way to disk. Waiting
    // for it is what keeps a delete from being followed by the write that
    // recreates the thread.
    await _keeping;
    if (state case AskInThread(threadId: final open?) when open == threadId) {
      await close();
    }
    return _threads.delete(threadId);
  }

  Future<void> restore(AskThreadSnapshot snapshot) =>
      _threads.restore(snapshot);

  Future<int> deleteAll() async {
    await close();
    return _threads.deleteAll();
  }

  /// The thread the next question continues: the open one with its newest
  /// answer included, or a new one.
  Future<_Thread> _continuing() async {
    final current = state;
    final kept = await _keeping;
    _keeping = Future.value();
    return switch (current) {
      AskViewing(:final threadId, :final title, :final earlier) => (
        id: threadId,
        title: title,
        earlier: earlier,
      ),
      AskAnswered(:final earlier, :final title) => (
        id: kept?.threadId ?? current.threadId,
        title: title,
        earlier: [...earlier, ?(kept ?? _unkept(current))],
      ),
      AskInThread(:final threadId, :final title, :final earlier) => (
        id: threadId,
        title: title,
        earlier: earlier,
      ),
      AskIdle() || AskUnavailable() => (
        id: null,
        title: null,
        earlier: const <SavedAskTurn>[],
      ),
    };
  }

  /// An answer the store refused, carried in memory so it stays on screen and
  /// in the follow-up's context. Its notice already says it was not kept.
  SavedAskTurn? _unkept(AskAnswered turn) {
    final text = answer.value;
    if (text.trim().isEmpty) return null;
    return SavedAskTurn(
      id: -1,
      threadId: turn.threadId ?? -1,
      position: turn.earlier.length,
      question: turn.question,
      answer: text,
      provenance: turn.provenance,
      offDevice: !_onDevice,
      askedAt: turn.answeredAt,
      notice: turn.notice,
      trail: [for (final entry in turn.trail) entry.asStep],
    );
  }

  /// Shows the answer as finished and keeps it.
  void _finish(
    _Thread thread,
    String question,
    List<TrailEntry> trail,
    String? notice,
  ) {
    final text = answer.value;
    final answered = AskAnswered(
      question: question,
      trail: List.of(trail),
      answeredAt: DateTime.now(),
      notice: notice,
      provenance: _provenance,
      threadId: thread.id,
      title: _titleOf(thread, question),
      earlier: thread.earlier,
    );
    state = answered;
    if (text.trim().isEmpty) return;

    final generation = _generation;
    _keeping = _keep(answered, text, thread.id).then((kept) {
      if (generation != _generation || !identical(state, answered)) {
        return kept;
      }
      state = kept == null
          ? answered._notKept('Not kept')
          : answered._keptIn(
              threadId: kept.threadId,
              title: answered.title ?? threadTitleFor(question),
            );
      return kept;
    });
  }

  Future<SavedAskTurn?> _keep(AskAnswered turn, String text, int? threadId) {
    return _threads
        .record(
          NewAskTurn(
            question: turn.question,
            answer: text,
            provenance: turn.provenance,
            offDevice: !_onDevice,
            notice: turn.notice,
            trail: [for (final entry in turn.trail) entry.asStep],
          ),
          threadId: threadId,
        )
        .then<SavedAskTurn?>((kept) => kept)
        .catchError((Object error) {
          // The answer is still on screen; only the history lost it, and the
          // notice says so rather than pretending it was kept.
          logWarning('ask', 'could not keep the answer', error);
          return null;
        });
  }

  void _refresh(
    _Thread thread,
    String question,
    List<TrailEntry> trail,
    String? notice,
  ) {
    // A new list each time: Riverpod compares by identity, and mutating in
    // place would leave the UI showing a stale trail.
    final snapshot = List<TrailEntry>.of(trail);
    final title = _titleOf(thread, question);
    state = answer.value.isEmpty
        ? AskWorking(
            question: question,
            trail: snapshot,
            status: notice,
            threadId: thread.id,
            title: title,
            earlier: thread.earlier,
          )
        : AskAnswering(
            question: question,
            trail: snapshot,
            provenance: _provenance,
            threadId: thread.id,
            title: title,
            earlier: thread.earlier,
          );
  }

  AskFailed _failed(_Thread thread, String question, String message) =>
      AskFailed(
        question: question,
        message: message,
        threadId: thread.id,
        title: _titleOf(thread, question),
        earlier: thread.earlier,
      );

  static String _titleOf(_Thread thread, String question) =>
      thread.title ?? threadTitleFor(question);
}

final askControllerProvider = NotifierProvider<AskController, AskState>(
  AskController.new,
);
