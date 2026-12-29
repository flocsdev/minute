/// Writes the summary of a finished recording, in the shape that fits it, and
/// a title to go with it.
///
/// Explicitly *not* something the user waits on. A summary needs the whole
/// transcript read before its first word, so it is a background job
/// with visible progress, and the detail screen is useful the entire time it
/// runs (risk 4, mitigation 3).
///
/// It also runs after cleanup rather than beside it: summarizing the cleaned
/// text costs fewer tokens than summarizing `UM SO THE AUDIT` and produces a
/// better summary from the same model.
///
/// Recordings summarized before summaries came with a title are given one from
/// the summary they have, a few at a time ([SummaryService.nameOwed]).
///
/// The online model writes it instead when that is switched on, or for one
/// recording when somebody asks for that ([SummaryPlace], decision M37). It gets
/// the same instructions and its reply is read the same way. It takes no part in
/// the LLM queue and nothing in memory, so none of what [InferenceScheduler]
/// guards applies to it. When it fails, the phone writes the summary, if it can.
/// The other way round never happens: a transcript does not leave because this
/// phone had a bad moment.
library;

import 'dart:async';

import '../../core/inference/inference_scheduler.dart';
import '../../core/llm/local/held_session.dart';
import '../../core/llm/local/local_llm_runtime.dart';
import '../../core/llm/online_writer.dart';
import '../../core/logging.dart';
import '../../core/result.dart';
import '../library/recording.dart';
import '../library/recording_repository.dart';
import 'cleanup_prompt.dart';
import 'online_summaries.dart';
import 'summary_reply.dart';
import 'summary_shape.dart';

/// Where one summary is to be written.
enum SummaryPlace {
  /// As *Online summaries* says: by the online model while it is on, and on this
  /// phone while it is off or when that fails. What the queue does.
  automatic,

  /// Here, and nothing is sent, whatever the setting says.
  phone,

  /// By the online model, whatever the setting says. The phone does not step in
  /// when that fails: whoever chose it wants to know, and a summary it already
  /// has would be replaced by one nobody asked for.
  online,
}

/// Where a summary job stands.
///
/// Three working states, not one. A job that is queued behind an Ask answer
/// or a replay is not writing anything, and saying WRITING while it waits is
/// the claim the detail screen was caught making
/// (`docs/design/02-minute-detail-status.md` §1.2).
enum SummaryStatus {
  idle,

  /// Accepted, and waiting for the LLM queue (or for ASR to go idle).
  waiting,

  /// At the front of the queue: reserving memory and loading the model.
  loading,

  /// Generating. [SummaryState.part] says which pass on a long recording.
  running,

  done,
  failed,
}

class SummaryState {
  const SummaryState({
    required this.recordingId,
    required this.status,
    this.failure,
    this.part,
    this.parts,
    this.place = SummaryPlace.automatic,
  });

  final int recordingId;
  final SummaryStatus status;
  final AppFailure? failure;

  /// One-based pass number while [status] is `running`, and how many passes
  /// the job takes. Null for a recording short enough for one pass — there is
  /// no total to show then, and a meter must not invent one.
  final int? part;
  final int? parts;

  /// Where it was asked for, so trying again is asking there again.
  final SummaryPlace place;

  bool get isActive =>
      status == SummaryStatus.waiting ||
      status == SummaryStatus.loading ||
      status == SummaryStatus.running;
}

/// Generates a summary on demand.
class SummaryService {
  SummaryService({
    required this.repository,
    required this.runtime,
    required this.scheduler,
    required this.modelConfig,
    required this.preferredShape,
    this.findOnlineWriter = _neverOnline,
    this.onOnlineOutcome,
    this.userRequested = false,
  });

  final RecordingRepository repository;
  final LocalLlmRuntime runtime;
  final InferenceScheduler scheduler;

  /// The phone's own model, or null when it has none.
  final LlmModelConfig? modelConfig;

  /// What writes online, asked for before each request.
  final FindOnlineWriter findOnlineWriter;

  /// Told null when the online model wrote a summary, and what it refused one
  /// with when the user has to put that right and this phone steps in: the
  /// summary that follows does not show that anything is wrong.
  final void Function(AppFailure? refusal)? onOnlineOutcome;

  static Future<OnlineWriter?> _neverOnline({required bool asked}) async =>
      null;

  /// The shape chosen in Settings, or null for Automatic.
  ///
  /// Asked for each summary rather than held: a service rebuilt because this
  /// changed would drop the progress of the summary it is writing.
  final Future<SummaryShape?> Function() preferredShape;

  /// True when the user named this model rather than inheriting the default.
  ///
  /// Forwarded to `InferenceScheduler.reserve`, where it clears the *policy*
  /// tier gate and nothing else. The live `fits()` probe still refuses a load
  /// that will not fit — a deliberate choice buys an honest attempt, not a
  /// suspension of physics.
  final bool userRequested;

  final _states = StreamController<SummaryState>.broadcast();

  /// The recordings being summarized, and where each was asked for.
  final Map<int, SummaryPlace> _running = {};

  Stream<SummaryState> get states => _states.stream;

  bool isRunningFor(int recordingId) => _running.containsKey(recordingId);

  /// Whether this phone can write one itself.
  bool get isEnabled => _onThisPhone.isOk;

  /// The phone's own model, or why it cannot write one.
  Result<LlmModelConfig> get _onThisPhone {
    if (!scheduler.llmAvailable) {
      return const Err(
        AppFailure(
          FailureKind.outOfMemory,
          'Summaries need more memory than this device has.',
        ),
      );
    }
    final config = modelConfig;
    return config == null
        ? const Err(
            AppFailure(
              FailureKind.modelMissing,
              'The summary model is not on this device yet.',
            ),
          )
        : Ok(config);
  }

  /// Summarizes [recordingId], replacing any summary it has.
  ///
  /// [as] is a shape just chosen for this rewrite. It is stored with the
  /// summary rather than before it, so a rewrite that fails leaves the old
  /// summary under its own name. Without it, [resolveShape] decides.
  ///
  /// Idempotent while running: a second tap on *Write summary* joins the job in
  /// flight rather than starting a competing one.
  Future<Result<void>> summarize(
    int recordingId, {
    SummaryShape? as,
    SummaryPlace place = SummaryPlace.automatic,
  }) async {
    if (_running.containsKey(recordingId)) return const Ok(null);

    _running[recordingId] = place;
    _emit(recordingId, SummaryStatus.waiting);

    final result = await _writeAt(place, recordingId, as);
    // One that was asked for online was not the queue's, and its failure says
    // nothing about the summary that may still be owed.
    if (result.isOk || place != SummaryPlace.online) {
      await _settleQueue(recordingId, result);
    }

    _emit(
      recordingId,
      result.isOk ? SummaryStatus.done : SummaryStatus.failed,
      failure: result.failureOrNull,
    );
    _running.remove(recordingId);
    return result;
  }

  Future<Result<void>> _writeAt(
    SummaryPlace place,
    int recordingId,
    SummaryShape? as,
  ) async {
    final here = _onThisPhone;
    final online = place == SummaryPlace.online;
    OnlineWriter? writer;
    if (place != SummaryPlace.phone) {
      try {
        writer = await findOnlineWriter(asked: online);
      } on Object catch (error, stack) {
        // Not known to be allowed, so it is not.
        logError('summary', 'no online model to be had', error, stack);
      }
    }

    if (writer != null) {
      final sent = await _run(recordingId, as, _Online(writer, asked: online));
      final failure = sent.failureOrNull;
      if (failure == null) onOnlineOutcome?.call(null);
      if (failure == null || online || !here.isOk) return sent;
      if (failure.kind == FailureKind.needsSetup) {
        onOnlineOutcome?.call(failure);
      }
      logInfo(
        'summary',
        'recording $recordingId: not written online '
            '(${failure.kind.name}), so on this phone',
      );
    } else if (online) {
      return const Err(
        AppFailure(
          FailureKind.needsSetup,
          'The online model is not set up. Set it up in Settings, under Ask.',
        ),
      );
    }

    return switch (here) {
      Ok(value: final config) => _run(recordingId, as, _OnThisPhone(config)),
      Err(:final failure) => Err(failure),
    };
  }

  Future<Result<void>> _run(
    int recordingId,
    SummaryShape? as,
    _Writer writer,
  ) async {
    try {
      final recording = await repository.byId(recordingId);
      final segments = await repository.segmentsOf(recordingId);
      final transcript = _transcriptOf(segments);
      if (recording == null || transcript.isEmpty) {
        return const Err(
          AppFailure(
            FailureKind.engineFailed,
            'There is no transcript to summarize yet.',
          ),
        );
      }

      final (:shape, automatic: _) = resolveShape(
        chosen: as ?? recording.summaryShape,
        preferred: await preferredShape(),
        speakers: {for (final s in segments) ?s.speakerId}.length,
        duration: recording.duration,
      );

      final written = await _write(shape, transcript, recordingId, writer);
      if (written case Err(:final failure)) return Err(failure);
      final raw = written.valueOrNull ?? '';

      final cleaned = sanitizeCleanup(raw);
      final reply = cleaned == null ? null : parseSummary(cleaned, shape);
      // Nothing to put under SUMMARY is nothing to show, and storing it would
      // take the summary that is there away.
      if (reply == null || reply.prose.isEmpty) {
        return const Err(
          AppFailure(
            FailureKind.engineFailed,
            "The model didn't produce a usable summary.",
          ),
        );
      }

      final list = shape.list;
      await repository.replaceSummary(
        recordingId,
        NewSummary(
          shape: shape,
          title: reply.title,
          prose: reply.prose,
          list: list == null || reply.listItems.isEmpty
              ? null
              : (title: list.title, items: reply.listItems),
          toDos: reply.toDos,
          generatedBy: writer.modelId,
          generatedOn: writer.recipient,
        ),
      );

      logInfo(
        'summary',
        'recording $recordingId summarized as ${shape.name}',
      );
      return const Ok(null);
    } on Object catch (error, stack) {
      logError('summary', 'recording $recordingId failed', error, stack);
      return Err(
        AppFailure(
          FailureKind.engineFailed,
          "Couldn't write a summary. The transcript is unchanged.",
          cause: error,
        ),
      );
    }
  }

  /// Output budget for the summary itself.
  ///
  /// A title, a few sentences and the capped lists of a [SummaryShape] are
  /// meant to fit in this. It was 768, and a small model that ignores the
  /// format and keeps going spent all of it — tens of seconds of decode on a
  /// phone CPU — producing text the parser then had to throw away.
  static const int summaryTokens = 400;

  /// Output budget for one part's notes when a recording is summarized in
  /// parts.
  static const int notesTokens = 250;

  /// The transcript, summarized in one pass if it fits and in parts if not.
  ///
  /// A long recording gets notes per part, then one summary written from the
  /// notes — the same output contract either way.
  ///
  /// How much fits is guessed from the character count, and the guess is wrong
  /// for scripts that spend a token on every character. The session counts the
  /// real tokens and refuses before it generates anything, so a refusal costs
  /// little and the same transcript goes again in smaller parts.
  Future<Result<String>> _write(
    SummaryShape shape,
    String transcript,
    int recordingId,
    _Writer writer,
  ) async {
    var share = 1.0;
    while (true) {
      final result = await _writeWithin(
        share,
        shape,
        transcript,
        recordingId,
        writer,
      );
      if (result.failureOrNull is! LlmInputTooLong || share <= _smallestShare) {
        return result;
      }
      share /= 2;
      logInfo(
        'summary',
        'recording $recordingId: denser text than guessed; parts at $share '
            'of the usual size',
      );
    }
  }

  /// Under one character per token at [singlePassChars]'s three. Nothing the
  /// recognisers write is denser.
  static const double _smallestShare = 0.25;

  Future<Result<String>> _writeWithin(
    double share,
    SummaryShape shape,
    String transcript,
    int recordingId,
    _Writer writer,
  ) async {
    final single = (singlePassChars(writer.contextTokens) * share).round();
    if (transcript.length <= single) {
      return _pass(
        recordingId,
        writer,
        shape.prompt,
        transcript,
        summaryTokens,
      );
    }

    final parts = splitForSummary(
      transcript,
      maxChars: (partChars(writer.contextTokens) * share).round(),
    );
    logInfo(
      'summary',
      'recording $recordingId: ${transcript.length} chars in '
          '${parts.length} parts',
    );

    // One more pass than there are parts: the summary written from the notes.
    final passes = parts.length + 1;
    final notes = <String>[];
    for (final (index, part) in parts.indexed) {
      final result = await _pass(
        recordingId,
        writer,
        chunkNotesPrompt,
        'Part ${index + 1} of ${parts.length}:\n$part',
        notesTokens,
        part: index + 1,
        parts: passes,
      );
      if (result case Err(:final failure)) return Err(failure);
      final text = sanitizeCleanup(result.valueOrNull ?? '');
      if (text == null || _nothingNotable.hasMatch(text)) continue;
      notes.add('Part ${index + 1}:\n$text');
    }

    if (notes.isEmpty) {
      return const Err(
        AppFailure(
          FailureKind.engineFailed,
          "The model didn't produce a usable summary.",
        ),
      );
    }

    // Notes are short by construction; a recording long enough that even they
    // overflow keeps the most recent parts' worth that fit.
    var joined = notes.join('\n\n');
    if (joined.length > single) joined = joined.substring(joined.length - single);
    return _pass(
      recordingId,
      writer,
      shape.notesPrompt,
      joined,
      summaryTokens,
      part: passes,
      parts: passes,
    );
  }

  Future<Result<String>> _pass(
    int recordingId,
    _Writer writer,
    String prompt,
    String input,
    int maxTokens, {
    int? part,
    int? parts,
  }) => switch (writer) {
    _OnThisPhone(:final config) => _passHere(
      recordingId,
      config,
      prompt,
      input,
      maxTokens,
      part: part,
      parts: parts,
    ),
    _Online() => _passOnline(
      recordingId,
      writer,
      prompt,
      input,
      part: part,
      parts: parts,
    ),
  };

  /// One request to the online model.
  ///
  /// Whether it may still be sent is asked before each, not once per summary: a
  /// long recording goes in several, and turning the setting off, or choosing
  /// another provider, has to hold for the next.
  Future<Result<String>> _passOnline(
    int recordingId,
    _Online online,
    String prompt,
    String input, {
    int? part,
    int? parts,
  }) async {
    final now = await findOnlineWriter(asked: online.asked);
    if (!online.writer.isStill(now)) {
      return const Err(
        AppFailure(
          FailureKind.cancelled,
          'The online model was changed while this was being written.',
        ),
      );
    }
    _emit(recordingId, SummaryStatus.running, part: part, parts: parts);
    return online.writer.reply(system: prompt, input: input);
  }

  /// One generation, with the model reserved and loaded for it.
  ///
  /// Per pass rather than once per summary: the LLM queue is released between
  /// parts so a question asked meanwhile is not stuck behind a long meeting,
  /// and whatever ran in between may have unloaded or swapped the model.
  ///
  /// Reports each step as it is reached rather than up front: `loading` only
  /// once the queue is ours and the model is not already resident, `running`
  /// only once a session exists to generate with.
  Future<Result<String>> _passHere(
    int recordingId,
    LlmModelConfig config,
    String prompt,
    String input,
    int maxTokens, {
    int? part,
    int? parts,
  }) =>
      scheduler.withLlm(() async {
        if (!scheduler.residentSlots.contains(ModelSlot.llm)) {
          _emit(recordingId, SummaryStatus.loading);
        }
        final LlmEngineHost host;
        switch (await _loadModel(config)) {
          case Ok(:final value):
            host = value;
          case Err(:final failure):
            return Err(failure);
        }
        _emit(recordingId, SummaryStatus.running, part: part, parts: parts);

        final session = await host.createSession(system: prompt);
        try {
          final text = await session.complete(input, maxTokens: maxTokens).join();
          logInfo('summary', 'pass: ${session.lastTiming}');
          return Ok(text);
        } on LlmInputTooLong catch (failure) {
          return Err(failure);
        } finally {
          await session.dispose();
        }
      });

  /// The model, reserved and in memory. Only from inside
  /// [InferenceScheduler.withLlm].
  Future<Result<LlmEngineHost>> _loadModel(LlmModelConfig config) =>
      scheduler.loadInto(
        ModelSlot.llm,
        config.memoryEstimate(),
        () => runtime.load(config),
        userRequested: userRequested,
        loaded: runtime.holds(config),
      );

  /// How many recordings are given a name after a new one.
  ///
  /// Each is a few seconds: a summary to read and a line to write. *Rewrite
  /// summary* names one at once for somebody who will not wait its turn.
  static const int namesPerRecording = 3;

  /// Output budget for a name. Eight words are half of it in English.
  static const int titleTokens = 40;

  /// Recordings the model was asked to name since the app started.
  ///
  /// One it finds no name for keeps its timestamp, which is what being owed is.
  /// Without this it would be the first one asked about after every recording,
  /// and get the same answer: the model is greedy, and the summary has not
  /// changed.
  final Set<int> _asked = <int>{};
  Future<void>? _naming;

  /// Names the newest recordings that are still called by their timestamp and
  /// have a summary to be named from, at most [namesPerRecording].
  ///
  /// For the end of a recording, not for a person who is waiting: it asks
  /// [mayStart] before each one, stops when Record is pressed, and never
  /// reports a failure. Joins a run already under way. On this phone or not at
  /// all: the setting is about new transcripts, and these are old ones.
  Future<void> nameOwed({required bool Function() mayStart}) =>
      _naming ??= _nameOwed(mayStart).whenComplete(() => _naming = null);

  Future<void> _nameOwed(bool Function() mayStart) async {
    final config = modelConfig;
    if (!isEnabled || config == null) return;
    final owed = await repository.unnamed(
      limit: namesPerRecording,
      except: _asked,
    );
    if (owed.isEmpty) return;

    var stopped = false;
    final unsubscribe = scheduler.onPreemptRequested(() => stopped = true);
    // One for all of them, with a reply cap no other job has.
    final session = HeldSession(
      (host) => host.createSession(system: namingPrompt),
    );
    try {
      for (final id in owed) {
        if (stopped || !mayStart()) break;
        try {
          final answer = await _askForName(
            id,
            config,
            session,
            () => stopped,
          );
          if (answer case Err(:final failure)) {
            // No room, a transcription, or a recording: true of the next one
            // as well, and nothing about this one.
            logInfo('summary', 'recording $id not named: ${failure.message}');
            break;
          }
          _asked.add(id);
          final title = parseTitle(sanitizeCleanup(answer.valueOrNull ?? '') ?? '');
          if (title == null) {
            logInfo('summary', 'recording $id: no usable name in the reply');
            continue;
          }
          await repository.nameIfUnnamed(id, title);
        } on Object catch (error, stack) {
          _asked.add(id);
          logError('summary', 'recording $id not named', error, stack);
        }
      }
    } finally {
      unsubscribe();
      if (session.isOpen) await scheduler.withLlm(session.dispose);
    }
  }

  Future<Result<String>> _askForName(
    int recordingId,
    LlmModelConfig config,
    HeldSession held,
    bool Function() isStopped,
  ) async {
    final summary = [
      for (final note in await repository.notesOf(recordingId))
        if (note.isGenerated &&
            (note.kind == NoteKind.summary || note.kind == NoteKind.keyPoints))
          note.body,
    ].join('\n\n');

    return scheduler.withLlm(() async {
      // Asked again now that it is its turn: loading a model into a recording
      // that has begun is the one thing this must not do.
      if (isStopped()) {
        return const Err(
          AppFailure(FailureKind.cancelled, 'Stopped for a recording.'),
        );
      }
      final LlmEngineHost host;
      switch (await _loadModel(config)) {
        case Ok(:final value):
          host = value;
        case Err(:final failure):
          return Err(failure);
      }
      final session = await held.on(host);
      // Or the last recording's name and people are there to be borrowed from.
      await session.reset();
      final name = await session
          .complete(summary, maxTokens: titleTokens)
          .join();
      logInfo('summary', 'name: ${session.lastTiming}');
      return Ok(name);
    });
  }

  static final RegExp _nothingNotable = RegExp(
    r'^\W*nothing notable\W*$',
    caseSensitive: false,
  );

  /// How many failed attempts before a recording stops being owed a summary.
  ///
  /// Enough to ride out a bad moment — the app frozen mid-generation, a model
  /// swapped underneath — and few enough that a recording this model cannot
  /// summarize is not retried on every launch for the life of the install.
  static const int maxAttempts = 3;

  /// Updates the durable queue (`recordings.summaryPendingSince`) after a run.
  ///
  /// Only a failure of the work itself is an attempt. Running out of memory is
  /// not one: it says the phone was busy, not that this recording cannot be
  /// summarized, and the next launch or return to the app is a fair time to try
  /// again. Neither is an online model that could not be reached, wants a key or
  /// credit first, has too much to do, or was changed on the way, or having no
  /// model at all.
  Future<void> _settleQueue(int recordingId, Result<void> result) async {
    try {
      switch (result) {
        case Ok():
          await repository.clearSummaryPending(recordingId);
        case Err(:final failure) when _saysNothingOfTheRecording(failure):
          break;
        case Err():
          final attempts = await repository.recordSummaryFailure(recordingId);
          if (attempts >= maxAttempts) {
            logWarning(
              'summary',
              'recording $recordingId: giving up after $attempts attempts',
            );
            await repository.clearSummaryPending(recordingId);
          }
      }
    } on Object catch (error) {
      // The summary itself is already written or already failed; a queue that
      // could not be updated means at worst one extra attempt later.
      logWarning('summary', 'queue update for $recordingId failed', error);
    }
  }

  static bool _saysNothingOfTheRecording(AppFailure failure) =>
      switch (failure.kind) {
        FailureKind.outOfMemory ||
        FailureKind.networkUnavailable ||
        FailureKind.needsSetup ||
        FailureKind.serviceBusy ||
        FailureKind.modelMissing ||
        FailureKind.cancelled => true,
        _ => false,
      };

  /// The cleaned transcript, falling back per segment to the raw text.
  ///
  /// Gaps are rendered rather than skipped: a summary built from a transcript
  /// that silently joins two sides of a two-minute hole reads as continuous,
  /// and the model will happily invent the bridge.
  static String _transcriptOf(List<TranscriptSegment> segments) {
    final buffer = StringBuffer();
    for (final segment in segments) {
      if (segment.isGap) {
        buffer.writeln('[recording interrupted]');
        continue;
      }
      final text = segment.displayText.trim();
      if (text.isNotEmpty) buffer.writeln(text);
    }
    return buffer.toString().trim();
  }

  void _emit(
    int recordingId,
    SummaryStatus status, {
    AppFailure? failure,
    int? part,
    int? parts,
  }) {
    if (_states.isClosed) return;
    _states.add(
      SummaryState(
        recordingId: recordingId,
        status: status,
        failure: failure,
        part: part,
        parts: parts,
        place: _running[recordingId] ?? SummaryPlace.automatic,
      ),
    );
  }

  Future<void> dispose() async {
    if (!_states.isClosed) await _states.close();
  }
}

/// What writes one summary.
sealed class _Writer {
  const _Writer();

  String get modelId;

  /// Null for this phone. See `Notes.generatedOn`.
  String? get recipient;

  int get contextTokens;
}

final class _OnThisPhone extends _Writer {
  const _OnThisPhone(this.config);

  final LlmModelConfig config;

  @override
  String get modelId => config.modelId;
  @override
  String? get recipient => null;
  @override
  int get contextTokens => config.contextTokens;
}

final class _Online extends _Writer {
  const _Online(this.writer, {required this.asked});

  final OnlineWriter writer;

  /// Chosen for this recording, rather than by the setting.
  final bool asked;

  @override
  String get modelId => writer.modelId;
  @override
  String get recipient => writer.recipient;
  @override
  int get contextTokens => writer.contextTokens;
}

/// Transcript characters one summary pass can take in a [contextTokens]
/// window.
///
/// What is left after the instructions (~300 tokens), the summary's own output
/// and a margin, at three characters per token — transcribed speech tokenizes
/// worse than prose, and a pass that turns out too long has to be done again.
int singlePassChars(int contextTokens) =>
    ((contextTokens - 300 - SummaryService.summaryTokens - 200) * 3)
        .clamp(1000, 1 << 20);

/// Characters per part when a transcript is summarized in parts.
int partChars(int contextTokens) =>
    ((contextTokens - 300 - SummaryService.notesTokens - 200) * 3)
        .clamp(1000, 1 << 20);

/// Splits [transcript] into parts of at most [maxChars], on line boundaries.
///
/// A line is one utterance, and cutting one in half hands each part half a
/// sentence. Only a single line longer than a whole part is cut, at a space.
List<String> splitForSummary(String transcript, {required int maxChars}) {
  final parts = <String>[];
  final current = StringBuffer();

  void flush() {
    if (current.isEmpty) return;
    parts.add(current.toString().trimRight());
    current.clear();
  }

  for (var line in transcript.split('\n')) {
    while (line.length > maxChars) {
      flush();
      var cut = line.lastIndexOf(' ', maxChars);
      if (cut <= 0) cut = maxChars;
      parts.add(line.substring(0, cut).trim());
      line = line.substring(cut).trimLeft();
    }
    if (current.length + line.length + 1 > maxChars) flush();
    current.writeln(line);
  }
  flush();
  return parts;
}

