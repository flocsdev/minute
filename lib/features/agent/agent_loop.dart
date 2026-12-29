/// The tool-calling loop, ported from `docs/eng/06-ported-logic.md` §2.
///
/// The pseudocode there is the specification and this implements it as written:
/// a bounded number of iterations, text block before tool-call blocks, tools run
/// **sequentially**, all results in **one** user message, and the synthesis
/// fallback guarded so it fires at most once and never without tools.
///
/// What the spec does not cover, and what this file adds:
///
/// * It runs over an [LlmConversation] rather than `LlmProvider.stream`, so
///   each iteration hands over only the new tool-result block.
/// * Tool results taper, because a flat budget overflows the window before the
///   iteration cap is reached.
/// * One interrupt flag with two outcomes: the user stopping, and a recording
///   starting. Recording always wins.
/// * It accumulates an [AgentRunRecord] alongside the event stream, because the
///   UI wants deltas and the eval harness wants a complete record, and having
///   the harness reassemble one from the other would give it a second copy of
///   the loop's state, free to drift.
library;

import 'dart:async';

import '../../core/llm/llm_provider.dart';
import '../../core/result.dart';
import 'agent_system_prompt.dart';
import 'agent_tier.dart';
import 'follow_up.dart';
import 'tools/tool_registry.dart';

export 'follow_up.dart' show PriorTurn;

/// What the loop emits as it works.
sealed class AgentEvent {
  const AgentEvent();
}

/// A fragment of the answer.
final class AgentText extends AgentEvent {
  const AgentText(this.delta);
  final String delta;
}

/// A tool is about to run. [summary] is one line, for the trail.
final class AgentToolCall extends AgentEvent {
  const AgentToolCall({
    required this.id,
    required this.name,
    required this.summary,
  });
  final String id;
  final String name;
  final String summary;
}

final class AgentToolResult extends AgentEvent {
  const AgentToolResult({
    required this.id,
    required this.output,
    required this.isError,
  });
  final String id;
  final String output;
  final bool isError;
}

/// Progress that is not answer text — "Synthesizing answer…", "Stopped".
final class AgentStatus extends AgentEvent {
  const AgentStatus(this.message);
  final String message;
}

final class AgentError extends AgentEvent {
  const AgentError(this.message);
  final String message;
}

/// Why a run ended.
enum AgentStopReason {
  answered,
  stoppedByUser,
  preemptedByRecording,
  iterationCap,
  maxTokens,
  failed,
}

/// One tool call, as the eval harness needs to see it.
class AgentCallRecord {
  const AgentCallRecord({
    required this.name,
    required this.arguments,
    required this.isError,
    required this.iteration,
  });

  final String name;
  final Map<String, Object?> arguments;
  final bool isError;
  final int iteration;
}

/// The complete record of a run, readable once the stream closes.
class AgentRunRecord {
  final List<AgentCallRecord> calls = [];
  final StringBuffer _answer = StringBuffer();

  int iterations = 0;
  bool usedSynthesisFallback = false;
  AgentStopReason stopReason = AgentStopReason.failed;
  Duration? timeToFirstToken;
  Duration wallClock = Duration.zero;

  String get answer => _answer.toString().trim();

  void appendAnswer(String delta) => _answer.write(delta);
}

/// Why the loop was interrupted.
enum AgentInterrupt {
  /// The user pressed Stop. Abandon; keep what was written.
  stopped,

  /// A recording started. Recording always wins — but an answer that has
  /// already done its searching is worth finishing, so this jumps to the
  /// synthesis fallback rather than discarding the work.
  preempted,
}

/// Set by the UI and by the scheduler; read by the loop at two points.
///
/// Cancelling a Dart subscription is not sufficient on its own — the `await
/// for` unwinds and `dispose` runs, but nothing guarantees the native decode
/// loop stops promptly. An explicit flag checked at an iteration boundary *and*
/// inside the token stream is what makes Stop responsive.
class AgentInterrupter {
  AgentInterrupt? _reason;
  final _stopped = Completer<void>();

  AgentInterrupt? get reason => _reason;
  bool get isInterrupted => _reason != null;

  /// Completes when the user stops, for whoever is waiting on a model that has
  /// nothing to say yet and so gives no event to check the flag at.
  Future<void> get stopped => _stopped.future;

  void stop() {
    _reason ??= AgentInterrupt.stopped;
    if (!_stopped.isCompleted) _stopped.complete();
  }

  void preempt() => _reason ??= AgentInterrupt.preempted;
}

/// Something that answers a question about the archive as a stream of events.
///
/// Two of these exist, and which one runs is decided by the provider, not the
/// screen: [AgentLoop] lets the model choose its own searches, and
/// `ArchiveAnswerer` searches once and answers once. The Ask screen renders
/// both the same way, and says which one wrote the answer (§4.4 of
/// `docs/eng/07-testing.md`: *the UI says which is running*).
abstract interface class ArchiveAsker {
  /// Who wrote the answer and where, as the answer's tag shows it.
  String get provenance;

  /// False when the answer is written off this phone. Kept with the answer, so
  /// a thread in the history can say so on its row.
  bool get isOnDevice;

  /// Answers [question]. [history] is the thread so far, oldest first — empty
  /// for a question that starts one.
  Stream<AgentEvent> run(
    String question, {
    List<PriorTurn> history = const [],
    AgentInterrupter? interrupter,
  });
}

class AgentLoop implements ArchiveAsker {
  AgentLoop({
    required this.provider,
    required this.registry,
    required this.tier,
    this.onlineWriter,
    this.now = DateTime.now,
  });

  final LlmProvider provider;
  final ToolRegistry registry;
  final AgentTier tier;

  /// Who writes the answers when it is not this phone, as their tag names it:
  /// [anthropicWriter], or [serverWriter].
  final String? onlineWriter;

  final DateTime Function() now;

  /// The record for the most recent [run]. Populated as the run proceeds, so a
  /// run that is stopped early still leaves everything it had.
  AgentRunRecord get lastRun => _record;
  AgentRunRecord _record = AgentRunRecord();

  @override
  String get provenance => provider.isLocal
      ? 'ANSWER · WRITTEN ON THIS DEVICE'
      : 'ANSWER · WRITTEN BY ${onlineWriter ?? 'A MODEL'}';

  @override
  bool get isOnDevice => provider.isLocal;

  @override
  Stream<AgentEvent> run(
    String question, {
    List<PriorTurn> history = const [],
    AgentInterrupter? interrupter,
  }) async* {
    final interrupt = interrupter ?? AgentInterrupter();
    final record = _record = AgentRunRecord();
    final started = now();

    final system = agentSystemPrompt(tier);
    final conversation = await provider.startConversation(
      system: system,
      tools: registry.specs,
    );

    // The date lives here rather than in the system block: the system block must
    // be byte-identical across turns to stay cached, and a date is not.
    //
    // A follow-up carries the thread as text in the same block rather than as
    // replayed turns: the tool calls and results that produced the earlier
    // answers are not kept, and replaying answers without them would show the
    // model conclusions with no working — which it is told never to trust.
    var pending = <ContentBlock>[
      TextBlock(followUpTurn(todayLine(started), question, history)),
    ];

    var hasUsedTools = false;
    var didSynthesisFallback = false;
    var resultIndex = 0;
    // Sticky: once a recording has taken priority, the run's outcome is
    // "preempted" even though the synthesis turn that follows ends normally.
    // Without this the reason is overwritten by the wind-up and the eval
    // reports a clean answer where a recording actually interrupted one.
    var wasPreempted = false;

    try {
      for (var iteration = 0; iteration < tier.maxIterations; iteration++) {
        if (interrupt.isInterrupted) {
          final handled = _handleInterrupt(
            interrupt,
            record,
            didSynthesisFallback: didSynthesisFallback,
            hasUsedTools: hasUsedTools,
          );
          yield* Stream.fromIterable(handled.events);
          if (!handled.continueRunning) return;
          didSynthesisFallback = true;
          wasPreempted = true;
          pending = [const TextBlock(synthesisPrompt)];
        }

        record.iterations = iteration + 1;

        final answerText = StringBuffer();
        final pendingCalls = <ToolUseBlock>[];
        var stopReason = LlmStopReason.endTurn;

        try {
          await for (final event in _untilStopped(
            conversation.turn(appended: pending),
            interrupt,
          )) {
            if (interrupt.reason == AgentInterrupt.stopped) {
              record.stopReason = AgentStopReason.stoppedByUser;
              yield const AgentStatus('Stopped');
              return;
            }
            switch (event) {
              case LlmTextDelta(:final text):
                record.timeToFirstToken ??= now().difference(started);
                answerText.write(text);
                record.appendAnswer(text);
                yield AgentText(text);
              case LlmToolUse(:final block):
                pendingCalls.add(block);
              case LlmStop(:final reason):
                stopReason = reason;
            }
          }
        } on AppFailure catch (failure) {
          // Written to be read as it is.
          record.stopReason = AgentStopReason.failed;
          yield AgentError(failure.message);
          return;
        } on Object catch (error) {
          record.stopReason = AgentStopReason.failed;
          yield AgentError('The model failed: $error');
          return;
        }

        if (interrupt.reason == AgentInterrupt.stopped) {
          record.stopReason = AgentStopReason.stoppedByUser;
          yield const AgentStatus('Stopped');
          return;
        }

        if (pendingCalls.isNotEmpty) {
          hasUsedTools = true;
          final results = <ContentBlock>[];

          // Sequentially, not concurrently: on a phone they contend for the
          // same database, and the ordering matters for the model's reasoning.
          for (final call in pendingCalls) {
            yield AgentToolCall(
              id: call.id,
              name: call.name,
              summary: _summarize(call),
            );

            final outcome = await registry.run(call.name, call.input);
            record.calls.add(
              AgentCallRecord(
                name: call.name,
                arguments: call.input,
                isError: outcome.isError,
                iteration: iteration,
              ),
            );

            final budget = tier.resultBudget(resultIndex++);
            final output = _cap(outcome.output, budget);

            yield AgentToolResult(
              id: call.id,
              output: output,
              isError: outcome.isError,
            );
            results.add(
              ToolResultBlock(
                toolUseId: call.id,
                output: output,
                isError: outcome.isError,
              ),
            );
          }

          // All results in ONE user message.
          pending = results;
          continue;
        }

        switch (stopReason) {
          case LlmStopReason.endTurn:
            // The synthesis fallback, for a model that calls tools, reads the
            // results, and then stops without writing anything. Guarded
            // so it fires once, and skipped when no tools were used — the model
            // genuinely had nothing to find, and nudging it would only invite a
            // hallucination.
            if (answerText.isEmpty && hasUsedTools && !didSynthesisFallback) {
              didSynthesisFallback = true;
              record.usedSynthesisFallback = true;
              pending = [const TextBlock(synthesisPrompt)];
              yield const AgentStatus('Synthesizing answer…');
              continue;
            }
            record.stopReason = wasPreempted
                ? AgentStopReason.preemptedByRecording
                : AgentStopReason.answered;
            return;
          case LlmStopReason.maxTokens:
            record.stopReason = AgentStopReason.maxTokens;
            yield const AgentError(
              'The answer was cut off before it finished.',
            );
            return;
          case LlmStopReason.toolUse:
            // A tool-use stop with no calls parsed means the turn claimed a
            // call the parser could not read. Ending here rather than looping
            // avoids spending the whole budget on the same broken turn.
            record.stopReason = wasPreempted
                ? AgentStopReason.preemptedByRecording
                : AgentStopReason.answered;
            return;
          case LlmStopReason.cancelled:
            record.stopReason = AgentStopReason.stoppedByUser;
            yield const AgentStatus('Stopped');
            return;
        }
      }

      record.stopReason = AgentStopReason.iterationCap;
      yield AgentStatus('Stopped after ${tier.maxIterations} steps');
    } finally {
      record.wallClock = now().difference(started);
      await conversation.dispose();
    }
  }

  ({List<AgentEvent> events, bool continueRunning}) _handleInterrupt(
    AgentInterrupter interrupt,
    AgentRunRecord record, {
    required bool didSynthesisFallback,
    required bool hasUsedTools,
  }) {
    switch (interrupt.reason!) {
      case AgentInterrupt.stopped:
        record.stopReason = AgentStopReason.stoppedByUser;
        return (events: [const AgentStatus('Stopped')], continueRunning: false);
      case AgentInterrupt.preempted:
        record.stopReason = AgentStopReason.preemptedByRecording;
        // Only worth synthesizing if there is something to synthesize from, and
        // only once.
        if (!hasUsedTools || didSynthesisFallback) {
          return (
            events: [const AgentStatus('Stopped — recording started')],
            continueRunning: false,
          );
        }
        record.usedSynthesisFallback = true;
        return (
          events: [
            const AgentStatus('Recording started — wrapping up'),
          ],
          continueRunning: true,
        );
    }
  }

  /// [turn], which ends when the user stops, whatever it was waiting for.
  ///
  /// Cancelling the subscription to [run] does not do it: a generator unwinds at
  /// its next event, and a model reading a long prompt has none for minutes. A
  /// server would work on all that time, and its owner would hear it.
  static Stream<LlmEvent> _untilStopped(
    Stream<LlmEvent> turn,
    AgentInterrupter interrupt,
  ) {
    StreamSubscription<LlmEvent>? reading;
    final events = StreamController<LlmEvent>();
    void end() {
      reading?.cancel().ignore();
      if (!events.isClosed) unawaited(events.close());
    }

    events
      ..onListen = () {
        reading = turn.listen(
          events.add,
          onError: events.addError,
          onDone: () => unawaited(events.close()),
        );
        unawaited(interrupt.stopped.then((_) => end()));
      }
      ..onPause = (() => reading?.pause())
      ..onResume = (() => reading?.resume())
      ..onCancel = () => reading?.cancel();
    return events.stream;
  }

  /// One line for the trail. The UI shows this collapsed; the raw output is
  /// behind the disclosure.
  static String _summarize(ToolUseBlock call) {
    final argument = call.input['query'] ??
        call.input['pattern'] ??
        call.input['path'] ??
        call.input['name'];
    return argument == null ? call.name : '${call.name} "$argument"';
  }

  /// The taper. Applied here rather than in a provider because the
  /// budget depends on how far into the run we are, which only the loop knows.
  static String _cap(String output, int limit) {
    if (output.length <= limit) return output;
    final dropped = output.length - limit;
    return '${output.substring(0, limit)}\n…[truncated $dropped characters]';
  }
}

/// Who wrote an answer that came from the Anthropic API. Kept with every such
/// answer, and read back out of the archive: never reword it.
const String anthropicWriter = 'ANTHROPIC';

/// Who wrote one that came from anywhere else. [host] is the name of the
/// provider, or the address of the user's own server.
String serverWriter({required String model, required String host}) =>
    '$model ON $host';

/// The loop's first user turn: the date, the thread so far, and the question.
String followUpTurn(String today, String question, List<PriorTurn> history) {
  if (history.isEmpty) return '$today\n\n$question';
  return '$today\n\n'
      'Earlier in this conversation. It is context for what the question '
      'refers to, not a source — search again before you rely on any of it:\n'
      '${renderPriorTurns(history)}\n\n'
      'Follow-up question: $question';
}
