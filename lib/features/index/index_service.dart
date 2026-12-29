/// The background job that makes the index.
///
/// A sibling of `SummaryService` by design — the model is reserved, loaded and
/// marked resident inside each `withLlm` pass, the state stream is the same,
/// and so is dispose-in-`finally`. Anything that looks different from that file
/// should have a reason written next to it.
///
/// Two kinds of work, done at different times:
///
/// - **Reading** a recording finds who and what it mentions. When it is done
///   the entries exist, with their names and the places they are mentioned, and
///   can be listed and searched. It happens after every recording
///   ([IndexService.readOwed]), and for older ones a recording at a time while
///   the app is open and the phone has nothing else to do
///   ([IndexService.catchUp]).
/// - **Writing** gives an entry its prose, from what was read. An entry nobody
///   opens needs none, so it is written when one is opened
///   ([IndexService.regenerate]).
///
/// Reading follows the summary online when that is switched on (decision M37):
/// it sends the same transcript to the same model. Writing does not. It is about
/// what several recordings say, for a page somebody opened, and it stays on the
/// phone. Nor does catching up: nobody asked for it, and it would send an
/// archive.
///
/// *Update* ([IndexService.run]) does both for the whole archive, in **two
/// phases**, and that is what makes its progress honest. The screen says
/// "writing 4 of 11 people", and 11 is a real count rather than an
/// estimate precisely because every recording has been read before any prose is
/// written.
library;

import 'dart:async';

import '../../core/inference/inference_scheduler.dart';
import '../../core/llm/local/held_session.dart';
import '../../core/llm/local/local_llm_runtime.dart';
import '../../core/llm/online_writer.dart';
import '../../core/logging.dart';
import '../../core/result.dart';
import '../cleanup/online_summaries.dart';
import '../library/recording.dart';
import '../library/recording_repository.dart';
import 'alias_resolver.dart';
import 'entity_extractor.dart';
import 'extraction_prompt.dart';
import 'extraction_session.dart';
import 'index_repository.dart';

enum IndexPhase { idle, reading, writing, done, failed }

class IndexState {
  const IndexState({
    required this.phase,
    this.done = 0,
    this.total = 0,
    this.unit,
    this.loading = false,
    this.catchingUp = false,
    this.failure,
  });

  final IndexPhase phase;
  final int done;
  final int total;

  /// Which kind is being written, so the label can say "people" rather than
  /// "entries". Null while reading.
  final WikiKind? unit;

  /// True while the model is on its way into memory and nothing is being read
  /// or written yet.
  final bool loading;

  /// Older recordings are being read because the phone has the time, and not
  /// because of anything somebody did ([IndexService.catchUp]).
  final bool catchingUp;

  final AppFailure? failure;

  bool get isRunning =>
      phase == IndexPhase.reading || phase == IndexPhase.writing;

  /// Whether what somebody asks for now has to wait for it. Catching up makes
  /// way instead.
  bool get mustBeWaitedFor => isRunning && !catchingUp;

  IndexState _with({required bool loading}) => IndexState(
    phase: phase,
    done: done,
    total: total,
    unit: unit,
    loading: loading,
    catchingUp: catchingUp,
    failure: failure,
  );
}

/// How far writing one entry has got.
enum EntryStep {
  /// Something else has the model.
  waiting,
  loading,
  writing,
}

/// The prose pass's instructions, the same for every entry.
const String entryWriteInstructions = '''
You are writing one entry for a personal archive index. You are NOT a chatbot. Do not greet or explain.

You will be given a subject's name and a list of things said about it across several recorded conversations.

Write exactly two parts, separated by a line containing only ---

Part 1: one sentence, under 25 words, saying who or what this is.
Part 2: two to five short bullet lines, each starting with "- ", covering what the notes say.

Rules:
- Use ONLY the notes given. Never add background knowledge, never infer, never speculate.
- If the notes are thin, write less. Do not pad.
- No headings, no preamble, no closing remark.
''';

class IndexService {
  IndexService({
    required this.index,
    required this.library,
    required this.runtime,
    required this.scheduler,
    required this.modelConfig,
    this.findOnlineWriter = _neverOnline,
    this.userRequested = false,
    this.mayRead = _always,
    this.mayCatchUp = _always,
    this.resolver = const AliasResolver(),
  });

  static bool _always() => true;
  static Future<OnlineWriter?> _neverOnline({required bool asked}) async =>
      null;

  final IndexRepository index;
  final RecordingRepository library;
  final LocalLlmRuntime runtime;
  final InferenceScheduler scheduler;

  /// The phone's own model, or null when it has none.
  final LlmModelConfig? modelConfig;

  /// What reads online, asked for before each request.
  final FindOnlineWriter findOnlineWriter;

  /// True when the user named this model rather than inheriting the default.
  ///
  /// Forwarded to `InferenceScheduler.reserve`, where it clears the *policy*
  /// tier gate and nothing else. The live `fits()` probe still refuses a load
  /// that will not fit — a deliberate choice buys an honest attempt, not a
  /// suspension of physics.
  final bool userRequested;
  final AliasResolver resolver;

  /// Whether reading may *start* a recording now. Asked before each one by
  /// [readOwed] and [catchUp], which nobody is waiting for.
  final bool Function() mayRead;

  /// Whether [catchUp] may go on. Asked before every excerpt: it gives way to
  /// whatever has started since the last one.
  final bool Function() mayCatchUp;

  /// How many older recordings are read after a new one.
  ///
  /// Behind work the phone was awake for anyway, with the app closed too on
  /// Android, and online where that is what reads. Two is a few minutes on top
  /// of the summary at worst. The rest is for [catchUp], and *Update*.
  static const int backlogPerRecording = 2;

  final _states = StreamController<IndexState>.broadcast();
  IndexState _state = const IndexState(phase: IndexPhase.idle);

  /// One job at a time: reading, updating, or writing one entry.
  ///
  /// The model's own queue is not enough. Prose is written from the mentions
  /// there are, and mentions stored while it is being written would be older
  /// than prose that does not know them.
  Future<void> _lane = Future<void>.value();
  Future<Result<void>>? _update;
  Future<void>? _catchingUp;

  /// The turn [catchUp] has in the lane, or is waiting for.
  _Job? _catchUpJob;

  /// What [catchUp] could not read. It leaves them alone until the app is
  /// started again, or one of them would keep it from all the older ones.
  /// [readOwed] and [run] still try them.
  final _unreadable = <int>{};

  /// What the index is doing, starting with now: a screen opened halfway
  /// through a job has to say so before the next step of it.
  Stream<IndexState> get states => Stream.multi((listener) {
    listener.add(_state);
    final changes = _states.stream.listen(
      listener.add,
      onDone: listener.close,
    );
    listener.onCancel = changes.cancel;
  });

  /// Whether this phone can do the work itself, all of it.
  bool get isEnabled => _config != null;

  /// The phone's own model, when it may be loaded.
  LlmModelConfig? get _config =>
      scheduler.llmAvailable || userRequested ? modelConfig : null;

  static const _needsMemory = AppFailure(
    FailureKind.outOfMemory,
    'Writing index entries needs more memory than this device has.',
  );

  /// Reads every unindexed recording, then writes the prose that needs writing.
  /// A phone without a model of its own only reads, online.
  ///
  /// Idempotent while running: a second tap joins the run in flight.
  Future<Result<void>> run() =>
      _update ??= _run().whenComplete(() => _update = null);

  Future<Result<void>> _run() async {
    // Not a silent no-op: the caller shows this.
    if (!isEnabled && await _onlineWriter() == null) {
      return const Err(_needsMemory);
    }

    // It takes over at the next excerpt. The tap is answered now.
    if (_state.catchingUp) _emit(const IndexState(phase: IndexPhase.reading));

    final result = await _alone<Result<void>>((job) async {
      try {
        await _readPhase(job);
        if (isEnabled) await _writePhase(job);
        return const Ok(null);
      } on Object catch (error, stack) {
        return Err(
          _failureFor(
            error,
            stack,
            what: 'indexing run',
            otherwise: "Couldn't finish the index. Nothing was lost.",
          ),
        );
      }
    });
    _emit(
      result.isOk
          ? const IndexState(phase: IndexPhase.done)
          : IndexState(phase: IndexPhase.failed, failure: result.failureOrNull),
    );
    return result;
  }

  /// Reads [recordingId] if it is owed, then a few older ones that are
  /// ([backlogPerRecording]), newest first.
  ///
  /// For the end of a recording, not for a person who is waiting: it stops at
  /// the next excerpt when Record is pressed, and never reports a failure.
  /// Whatever it did not get to has no `indexedAt`, which is what being owed
  /// is, and the next recording's turn picks it up.
  Future<void> readOwed([int? recordingId]) async {
    if (!isEnabled && await _onlineWriter() == null) return;
    await _alone((job) async {
      final next = await index.nextUnread(
        first: recordingId,
        limit: 1 + backlogPerRecording,
      );
      final owed = next.contains(recordingId)
          ? next
          : next.take(backlogPerRecording).toList();
      final reader = _Reader(this, job);
      var started = false;
      try {
        for (final (position, id) in owed.indexed) {
          if (job.stopped || !mayRead()) break;
          started = true;
          _emit(
            IndexState(
              phase: IndexPhase.reading,
              done: position,
              total: owed.length,
            ),
          );
          try {
            await reader.read(id);
          } on AppFailure catch (failure) {
            // No room, a transcription, or a recording: true of the next one
            // as well.
            logInfo('index', 'recording $id not read: ${failure.message}');
            break;
          } on Object catch (error, stack) {
            logError('index', 'recording $id not read', error, stack);
          }
        }
      } finally {
        await reader.close();
        if (started) _emit(const IndexState(phase: IndexPhase.idle));
      }
    });
  }

  /// Reads what is owed, newest first, on this phone and never online.
  ///
  /// For when the app is open and the phone has nothing else to do. It ends when
  /// nothing is left, at the next excerpt after [mayCatchUp] says no or Record
  /// is pressed, and at the first failure: no room and a broken engine are true
  /// of the next recording as well. What it did not get to is still owed, and
  /// whoever calls this next goes on with it. Nothing here tries again by itself.
  ///
  /// It does nothing where reading would go online. *Update* asks before it
  /// sends an archive, and there is nobody here to ask.
  ///
  /// Never throws. A second call joins the one under way.
  Future<void> catchUp() =>
      _catchingUp ??= _catchUp().whenComplete(() => _catchingUp = null);

  Future<void> _catchUp() async {
    final seen = {..._unreadable};
    var read = 0;

    /// One turn in the lane. True when it left it to somebody who asked, and
    /// wants another behind them.
    Future<bool> turn(_Job job) async {
      final reader = _Reader(this, job, staysHere: true);
      try {
        while (true) {
          final owed = [
            for (final id in await index.nextUnread())
              if (!seen.contains(id)) id,
          ];
          if (owed.isEmpty) return false;
          if (await _onlineWriter() != null) return false;
          // Last, with nothing to wait for between the answer and the work.
          if (!isEnabled || !job.mayGoOn || !mayRead()) return job.gaveWay;

          _emit(
            IndexState(
              phase: IndexPhase.reading,
              done: read,
              total: read + owed.length,
              catchingUp: true,
            ),
          );
          final id = owed.first;
          try {
            await reader.read(id);
          } on Object catch (error, stack) {
            if (error is AppFailure) {
              logInfo('index', 'recording $id not read: ${error.message}');
            } else {
              logError('index', 'recording $id not read', error, stack);
            }
            // Stopped, or cut off by what stops it: iOS takes the graphics chip
            // from an app that leaves the front. Not the recording's fault.
            if (!job.mayGoOn) return job.gaveWay;
            if (error is! AppFailure ||
                error.kind == FailureKind.engineFailed) {
              _unreadable.add(id);
            }
            return false;
          }
          seen.add(id);
          read++;
        }
      } finally {
        // Not what an *Update* has said since.
        if (_state.catchingUp) _emit(const IndexState(phase: IndexPhase.idle));
        await reader.close();
      }
    }

    try {
      while (await _alone(turn, unasked: true)) {}
    } on Object catch (error, stack) {
      logError('index', 'could not catch up', error, stack);
    }
  }

  /// Runs [body] when no other index job is.
  ///
  /// [unasked] is [catchUp], which leaves the lane to anything else that wants
  /// it.
  Future<T> _alone<T>(
    Future<T> Function(_Job job) body, {
    bool unasked = false,
  }) async {
    // From here and not from its turn: Record stops what is waiting too.
    final _Job job;
    if (unasked) {
      job = _Job(isWelcome: () => !_states.isClosed && mayCatchUp());
      _catchUpJob = job;
    } else {
      job = _Job();
      _catchUpJob?.gaveWay = true;
    }
    final unsubscribe = scheduler.onPreemptRequested(() => job.stopped = true);
    final before = _lane;
    final done = Completer<void>();
    _lane = done.future;
    try {
      await before;
      return await body(job);
    } finally {
      unsubscribe();
      done.complete();
    }
  }

  /// Runs [body] with the model, or throws the [AppFailure] that says why not.
  ///
  /// Reserved and loaded for each pass, as a summary's are: the model is given
  /// up in between so that a question can be answered, and what ran meanwhile
  /// may have unloaded it. It is also what keeps a long job off a recogniser
  /// that has started since.
  Future<T> _pass<T>(
    _Job job,
    Future<T> Function(LlmEngineHost host, LlmModelConfig config) body, {
    required void Function({required bool loading}) onStep,
  }) => scheduler.withLlm(() async {
    job.throwIfStopped();
    final config = _config;
    if (config == null) throw _needsMemory;
    if (!runtime.holds(config)) onStep(loading: true);
    final loaded = await scheduler.loadInto(
      ModelSlot.llm,
      config.memoryEstimate(),
      () => runtime.load(config),
      userRequested: userRequested,
      loaded: runtime.holds(config),
    );
    final host = switch (loaded) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
    onStep(loading: false);
    return body(host, config);
  });

  /// Closing a session is the engine's work too, so it waits for its turn. One
  /// that was never opened, because there was no room, has nothing to wait for.
  Future<void> _close(bool isOpen, Future<void> Function() dispose) async {
    if (isOpen) await scheduler.withLlm(dispose);
  }

  void _stepOfRun({required bool loading}) {
    if (_state.loading != loading) _emit(_state._with(loading: loading));
  }

  AppFailure _failureFor(
    Object error,
    StackTrace stack, {
    required String what,
    required String otherwise,
  }) {
    if (error is AppFailure) return error;
    logError('index', '$what failed', error, stack);
    return AppFailure(FailureKind.engineFailed, otherwise, cause: error);
  }

  /// What may read online now, or null. Not being able to tell is not a yes.
  Future<OnlineWriter?> _onlineWriter() async {
    try {
      return await findOnlineWriter(asked: false);
    } on Object catch (error, stack) {
      logError('index', 'no online model to be had', error, stack);
      return null;
    }
  }

  /// Phase A. Every unindexed recording becomes candidates, links and questions.
  Future<void> _readPhase(_Job job) async {
    final pending = await index.unindexedRecordingIds();
    if (pending.isEmpty) return;

    _emit(IndexState(phase: IndexPhase.reading, total: pending.length));

    final reader = _Reader(this, job);
    try {
      await _readAll(pending, reader.read);
    } finally {
      await reader.close();
    }
  }

  Future<void> _readAll(
    List<int> pending,
    Future<void> Function(int recordingId) read,
  ) async {
    for (final (position, recordingId) in pending.indexed) {
      await read(recordingId);
      _emit(
        IndexState(
          phase: IndexPhase.reading,
          done: position + 1,
          total: pending.length,
        ),
      );
    }
  }

  Future<void> _readOne(int recordingId, EntityExtractor extractor) async {
    final recording = await library.byId(recordingId);
    if (recording == null) return;

    final segments = await library.segmentsOf(recordingId);
    final notes = await library.notesOf(recordingId);

    // Read once, not once per segment. Same argument `speakerProfiles()` makes
    // for the capture path: a query inside a per-utterance loop is a round trip
    // inside a per-utterance loop.
    final speakers = {
      for (final profile in await library.speakerProfiles())
        profile.speaker.id: profile.speaker,
    };

    final input = ExtractionInput(
      recordingId: recordingId,
      title: recording.title,
      startedAt: recording.startedAt,
      summaryText: notes.map((n) => n.body).join('\n\n'),
      segments: [
        for (final segment in segments)
          if (!segment.isGap)
            ExtractionSegment(
              id: segment.id,
              idx: segment.idx,
              startMs: segment.start.inMilliseconds,
              text: segment.displayText,
              speakerId: segment.speakerId,
              speakerName: _speakerName(segment.speakerId, speakers),
            ),
      ],
    );

    // Nothing is stored before all of it has been read, so a reading that was
    // stopped leaves the recording owed and the index as it was.
    final candidates = await extractor.extract(input);
    await index.transaction(() => _store(recording, candidates));
  }

  Future<void> _store(
    Recording recording,
    List<EntityCandidate> candidates,
  ) async {
    final recordingId = recording.id;
    await index.clearLinksOf(recordingId);
    final entries = await index.existingEntries();
    final startedAt = recording.startedAt.millisecondsSinceEpoch;

    for (final candidate in candidates) {
      final rejected = await index.rejectedNamesFor(candidate.normalizedName);
      final resolution = resolver.resolve(
        candidate,
        entries,
        rejectedAgainst: rejected,
      );

      final entryId = switch (resolution) {
        LinkToEntry(:final entryId, :final newAlias) => await () async {
          if (newAlias != null) await index.addAlias(entryId, newAlias);
          return entryId;
        }(),
        CreateEntry() => await index.createEntry(
          kind: candidate.kind,
          canonicalName: candidate.surfaceName,
          speakerId: candidate.speakerId,
        ),
        CreateAndSuggestMerge(:final targetEntryId, :final score, :final reason) =>
          await () async {
            final created = await index.createEntry(
              kind: candidate.kind,
              canonicalName: candidate.surfaceName,
              speakerId: candidate.speakerId,
            );
            await index.suggestMerge(
              targetEntryId: targetEntryId,
              sourceEntryId: created,
              candidateName: candidate.surfaceName,
              score: score,
              reason: reason,
              evidenceRecordingId: recordingId,
              excerpt: candidate.excerpt,
            );
            return created;
          }(),
      };

      await index.replaceLinksFor(
        entryId: entryId,
        recordingId: recordingId,
        links: [
          PendingLink(
            recordingId: recordingId,
            segmentId: candidate.segmentId,
            excerpt: candidate.excerpt,
            relevance: candidate.relevance,
            occurredAt: startedAt + (candidate.startMs ?? 0),
          ),
        ],
      );
    }

    await index.markIndexed(recordingId);
  }

  /// Phase B. Prose for every entry that trails the archive.
  Future<void> _writePhase(_Job job) async {
    final watermark = await index.newestRecordingId();
    final needing = await index.entriesNeedingProse(watermark);
    if (needing.isEmpty) return;

    final session = _proseSession();
    try {
      // Grouped by kind so the label can name a unit and the count resets —
      // "4 of 11 people", not "4 of 37 entries".
      for (final kind in WikiKind.values) {
        final ofKind = needing.where((e) => e.kind == kind).toList();
        if (ofKind.isEmpty) continue;

        for (final (position, entry) in ofKind.indexed) {
          _emit(
            IndexState(
              phase: IndexPhase.writing,
              done: position,
              total: ofKind.length,
              unit: kind,
            ),
          );
          // One the model has nothing to say about is left as it was, and is
          // not a reason to stop writing the rest.
          await _writeOne(job, entry, session, watermark, onStep: _stepOfRun);
        }
        _emit(
          IndexState(
            phase: IndexPhase.writing,
            done: ofKind.length,
            total: ofKind.length,
            unit: kind,
          ),
        );
      }
    } finally {
      await _close(session.isOpen, session.dispose);
    }
  }

  static HeldSession _proseSession() => HeldSession(
    (host) => host.createSession(system: entryWriteInstructions),
  );

  /// True when [entry] was written. False leaves it as it was.
  Future<bool> _writeOne(
    _Job job,
    WikiEntry entry,
    HeldSession session,
    int watermark, {
    required void Function({required bool loading}) onStep,
  }) async {
    final mentions = await index.mentionsOf(entry.id, limit: 12);
    if (mentions.isEmpty) return false;

    final notes = mentions
        .map((m) => '- ${m.recordingTitle}: ${m.excerpt}')
        .join('\n');
    final prompt = '${entry.canonicalName}\n\n$notes';

    final (raw, writtenBy) = await _pass(
      job,
      (host, config) async => (
        await (await session.on(host)).complete(prompt, maxTokens: 384).join(),
        config.modelId,
      ),
      onStep: onStep,
    );

    final (summary, body) = _splitEntry(raw);
    // A model that produced nothing usable leaves the entry as it was rather
    // than blanking prose somebody may already be reading.
    if (summary.isEmpty && body.isEmpty) return false;

    await index.writeGenerated(
      entryId: entry.id,
      summary: summary,
      body: body,
      generatedBy: writtenBy,
      sourceWatermark: watermark,
    );
    return true;
  }

  /// Links every existing entry against recordings nobody has indexed.
  ///
  /// The 4 GB path, and the only one that runs without a model. It creates
  /// person entries from named speakers and refreshes backlinks by FTS-matching
  /// each entry's names — so the Index screen on a 4 GB phone shows real
  /// entries with real sources and no generated prose, which
  /// `renderWikiDocument` handles without a special case.
  Future<Result<void>> relinkOnly() => _alone((_) async {
    try {
      final pending = await index.unindexedRecordingIds();
      _emit(IndexState(phase: IndexPhase.reading, total: pending.length));

      // Never calls `complete`, so the extractor's LLM path is unreachable
      // here by construction rather than by a flag.
      final extractor = EntityExtractor(
        complete: (chunk, {int maxTokens = 384}) async => '',
      );
      await _readAll(pending, (id) => _readOne(id, extractor));

      _emit(const IndexState(phase: IndexPhase.done));
      return const Ok(null);
    } on Object catch (error, stack) {
      final failure = _failureFor(
        error,
        stack,
        what: 'relink',
        otherwise: "Couldn't update the index.",
      );
      _emit(IndexState(phase: IndexPhase.failed, failure: failure));
      return Err(failure);
    }
  });

  /// Rewrites one entry on demand.
  ///
  /// [force] is what the confirmation behind *Update* passes on a hand-edited
  /// entry. Without it a hand-written entry is left alone, because prose is
  /// authorship and the indexer does not get to overwrite authorship.
  ///
  /// [onStep] says how far it has got. It is not part of [states], which is
  /// about the whole index.
  Future<Result<void>> regenerate(
    int entryId, {
    bool force = false,
    void Function(EntryStep step)? onStep,
  }) async {
    if (!isEnabled) return const Err(_needsMemory);

    onStep?.call(EntryStep.waiting);
    return _alone((job) async {
      final session = _proseSession();
      try {
        // Before the mentions are read: a recording that arrives while this is
        // being written is one it was written without.
        final watermark = await index.newestRecordingId();
        final detail = await index.detail(entryId);
        if (detail == null) return const Ok(null);
        if (!detail.entry.autoGenerated && !force) return const Ok(null);

        final written = await _writeOne(
          job,
          detail.entry,
          session,
          watermark,
          onStep: ({required loading}) => onStep?.call(
            loading ? EntryStep.loading : EntryStep.writing,
          ),
        );
        return written || detail.mentions.isEmpty
            ? const Ok(null)
            : const Err(
                AppFailure(
                  FailureKind.engineFailed,
                  "The model didn't produce anything usable.",
                ),
              );
      } on Object catch (error, stack) {
        return Err(
          _failureFor(
            error,
            stack,
            what: 'writing entry $entryId',
            otherwise: "Couldn't write this entry.",
          ),
        );
      } finally {
        await _close(session.isOpen, session.dispose);
      }
    });
  }

  /// The speaker's name, but only if a person chose it.
  ///
  /// `Speaker.isNamed` is the existing rule for that and this defers to it
  /// rather than re-deriving the placeholder pattern — two copies of "what
  /// counts as a real name" would drift, and the direction it would drift is
  /// toward the archive inventing people (risk 7).
  String? _speakerName(int? speakerId, Map<int, Speaker> speakers) {
    if (speakerId == null) return null;
    final speaker = speakers[speakerId];
    return speaker != null && speaker.isNamed ? speaker.displayName : null;
  }

  /// Splits the model's two parts on the `---` line.
  ///
  /// A model that ignored the separator still produces something usable: the
  /// whole output becomes the body and the first sentence the summary.
  static (String, String) _splitEntry(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return ('', '');

    final lines = text.split('\n');
    final divider = lines.indexWhere((l) => l.trim() == '---');
    if (divider == -1) {
      final firstStop = text.indexOf('. ');
      final summary = firstStop == -1
          ? text.split('\n').first.trim()
          : text.substring(0, firstStop + 1);
      return (summary, text);
    }

    return (
      lines.take(divider).join(' ').trim(),
      lines.skip(divider + 1).join('\n').trim(),
    );
  }

  void _emit(IndexState state) {
    if (_states.isClosed) return;
    _state = state;
    _states.add(state);
  }

  Future<void> dispose() => _states.close();
}

/// One turn in [IndexService]'s lane.
class _Job {
  _Job({this.isWelcome = IndexService._always});

  /// Whether the phone still has the time for it.
  final bool Function() isWelcome;

  /// Record was pressed. The job ends before its next pass.
  bool stopped = false;

  /// Somebody asked for another job. This one ends before its next pass.
  bool gaveWay = false;

  bool get mayGoOn => !stopped && !gaveWay && isWelcome();

  void throwIfStopped() {
    if (stopped) {
      throw const AppFailure(
        FailureKind.cancelled,
        'Stopped for a recording. Nothing was lost.',
      );
    }
    if (!mayGoOn) {
      throw const AppFailure(
        FailureKind.cancelled,
        'Stopped for something else. Nothing was lost.',
      );
    }
  }
}

/// Reads the recordings of one job: online while that is switched on and works,
/// and otherwise on this phone.
class _Reader {
  /// [staysHere] is a reader that never asks for the online model.
  _Reader(this._service, this._job, {bool staysHere = false})
    : _stayHere = staysHere;

  final IndexService _service;
  final _Job _job;

  /// One session for every recording in the job, so the instructions are read
  /// once.
  final _session = ExtractionSession();

  /// Everything from here on is read on this phone. After the online model
  /// failed too: what refused one recording would most likely refuse the next, a
  /// minute later each time.
  bool _stayHere;

  /// Throws the [AppFailure] that says why [recordingId] was not read.
  Future<void> read(int recordingId) async {
    final writer = _stayHere ? null : await _service._onlineWriter();
    if (writer != null) {
      try {
        return await _service._readOne(recordingId, _online(writer));
      } on AppFailure catch (failure) {
        if (_job.stopped || !_service.isEnabled) rethrow;
        _stayHere = true;
        logInfo(
          'index',
          'recording $recordingId: not read online (${failure.kind.name}), '
              'so on this phone',
        );
      }
    }
    await _service._readOne(recordingId, _onThisPhone());
  }

  /// The same excerpts as on the phone. The instructions ask for eight names at
  /// most from each, so larger ones would find fewer.
  EntityExtractor _online(OnlineWriter writer) => EntityExtractor(
    complete: (chunk, {int maxTokens = 384}) async {
      _job.throwIfStopped();
      // Asked before each: turning it off holds for the next request.
      if (!writer.isStill(await _service._onlineWriter())) {
        throw const AppFailure(
          FailureKind.cancelled,
          'The online model was changed while recordings were being read.',
        );
      }
      return switch (await writer.reply(
        system: entityLineInstructions,
        input: chunk,
      )) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
    },
  );

  EntityExtractor _onThisPhone() => EntityExtractor(
    complete: (chunk, {int maxTokens = 384}) => _service._pass(
      _job,
      (host, _) => _session.complete(host, chunk, maxTokens: maxTokens),
      onStep: _service._stepOfRun,
    ),
  );

  Future<void> close() => _service._close(_session.isOpen, _session.dispose);
}
