/// Who gets to use the neural engine, and what is allowed to be resident.
///
/// Two native runtimes, one phone. A recogniser and a language model are both
/// allocations outside the Dart heap, and their combined footprint is what gets
/// the app killed on iOS
/// (`docs/eng/02-architecture.md` §4 rule 4). Everything that loads a model
/// goes through here.
///
/// **One model at a time, on every tier.** Recording, replay and diarization
/// claim the recogniser ([InferenceScheduler.claimRecogniser]) and no LLM job
/// starts while a claim is held. The tiers decide only what may *stay* loaded
/// while idle:
///
/// | Tier | Idle residency | LLM while recognising |
/// |---|---|---|
/// | ≥8 GB | both, while they fit together | no |
/// | 6 GB | one at a time | no |
/// | 4 GB | LLM never loads | — |
///
/// **What this is not.** It does not preempt. An ASR decode is synchronous
/// native code that cannot be interrupted, and a cleanup generation that is
/// already two seconds in is not worth discarding for a decode burst that lasts
/// forty milliseconds. [asrBusy] is a *start* gate: do not begin a generation
/// into a recognizer that is currently working.
library;

import 'dart:async';

import '../logging.dart';
import '../memory_probe.dart';
import '../result.dart';

/// The things that can hold a model.
enum ModelSlot {
  /// `sherpa_onnx`: the recognizer, the VAD, and later the speaker embedder.
  asr,

  /// LiteRT-LM: cleanup, summaries, the topic index and Ask.
  llm,

  /// `llama.cpp`: the embedding model search by meaning runs on. Its own slot
  /// because it is its own allocation in its own engine, but its work goes
  /// through [InferenceScheduler.withLlm], because it runs on the same cores
  /// (`docs/eng/11-semantic-search-plan.md` §0.1).
  embedding,
}

/// Frees a slot's model. Registered by whoever owns the runtime.
typedef SlotUnloader = Future<void> Function();

/// Arbitrates model residency and LLM start times.
class InferenceScheduler {
  InferenceScheduler({
    required MemoryProbe memoryProbe,
    this.tierOverride,
    this.asrIdleTimeout = const Duration(seconds: 20),
  }) : _probe = memoryProbe;

  final MemoryProbe _probe;

  /// Forces a tier regardless of what the device reports. Tests and the
  /// settings screen's "limited on this device" preview.
  final ResidencyTier? tierOverride;

  /// How long an LLM start will wait for the recognizer to go quiet.
  ///
  /// Bounded on purpose. A recognizer that never reports idle — a bug, or a
  /// continuous-speech recording with no gaps — must degrade to "cleanup runs
  /// anyway, a bit slower", not to "cleanup never runs".
  final Duration asrIdleTimeout;

  ResidencyTier? _tier;
  final Map<ModelSlot, SlotUnloader> _unloaders = {};

  /// What each loaded model costs. The recogniser's is asked for instead, once
  /// [trackRecogniser] was called.
  final Map<ModelSlot, ModelMemoryEstimate> _resident = {};

  /// What each model on its way into memory costs. See [loadInto].
  final Map<ModelSlot, ModelMemoryEstimate> _loading = {};

  /// Asks the recogniser what it holds. See [trackRecogniser].
  ModelMemoryEstimate? Function()? _loadedRecogniser;

  /// Recordings and replays that have the recogniser right now.
  int _recogniserClaims = 0;

  StreamSubscription<bool>? _asrActivity;
  bool _asrBusy = false;
  final List<Completer<void>> _idleWaiters = [];

  /// One LLM operation at a time. Two at once would compete for the same cores
  /// or GPU, and each would need a context of its own in memory.
  Future<void> _llmQueue = Future<void>.value();

  /// LLM jobs between the start and the end of their body. Read by an ASR
  /// reservation that may not wait: unloading the LLM under a running
  /// generation would pull the model out from under it.
  int _llmActive = 0;

  bool get isReady => _tier != null;

  /// What this device can hold. Probed once — it must not change between two
  /// launches of the same app on the same phone.
  ResidencyTier get tier {
    final tier = _tier;
    if (tier == null) {
      throw StateError('InferenceScheduler.start() has not completed');
    }
    return tier;
  }

  /// True when both models may be resident simultaneously.
  bool get coResident => tier == ResidencyTier.coResident;

  /// True when the local LLM is available at all on this device.
  bool get llmAvailable => tier != ResidencyTier.none;

  bool get asrBusy => _asrBusy;

  Set<ModelSlot> get residentSlots =>
      Set.unmodifiable({for (final slot in ModelSlot.values) if (_holds(slot)) slot});

  /// True while a recording, a replay or diarization has the recogniser.
  ///
  /// **One model at a time, on every tier.** No LLM work starts while this is
  /// true — see [reserve]. The tiers still decide what may *stay* loaded while
  /// idle; nothing decides that both may *work* at once, because they contend
  /// for the same cores and only one of them can lose a recording.
  bool get recognising => _recogniserClaims > 0;

  /// Says the recogniser is in use until the returned function is called.
  ///
  /// Taken *before* the recogniser is reserved, not after it is loaded. A
  /// replay loads its model and only then begins its session, and an LLM job
  /// that reserved in that gap would unload the model the replay is about to
  /// feed. Released the moment the recogniser's work ends — before cleanup,
  /// which needs the LLM — and again, harmlessly, on every other way out.
  ///
  /// An LLM job that finds a claim is refused rather than made to wait. Every
  /// LLM job is either queued work that is drained again after transcription
  /// (the summary and search queues) or a question the user can ask again, and
  /// a refusal cannot deadlock against a claim holder waiting on the LLM queue
  /// to free the LLM.
  void Function() claimRecogniser() {
    _recogniserClaims++;
    var released = false;
    return () {
      if (released) return;
      released = true;
      _recogniserClaims--;
    };
  }

  /// Lets the scheduler ask the recogniser what its loaded model costs, null
  /// for none.
  ///
  /// The recogniser is loaded by whoever records or replays, not through a
  /// slot reservation that could [markResident] it, so nothing ever did: the
  /// slot read as empty, and the step that frees it for the LLM was a no-op on
  /// every tier. Asking the engine is the truth rather than bookkeeping that
  /// three call sites would have to remember. The cost is the engine's for the
  /// same reason: separating speakers and learning voices reserve the slot for
  /// models of their own, while the recogniser stays loaded.
  void trackRecogniser(ModelMemoryEstimate? Function() loaded) =>
      _loadedRecogniser = loaded;

  /// What the model in [slot] costs, loaded or still loading. Null when there
  /// is none.
  ///
  /// A recogniser that is still loading is not in it. Whoever loads one holds
  /// [claimRecogniser], and no LLM job starts under a claim.
  ModelMemoryEstimate? _costOf(ModelSlot slot) {
    final asked = _loadedRecogniser;
    if (slot == ModelSlot.asr && asked != null) return asked();
    return _loading[slot] ?? _resident[slot];
  }

  /// True when [slot] holds a model that has finished loading.
  bool _holds(ModelSlot slot) =>
      !_loading.containsKey(slot) && _costOf(slot) != null;

  /// Probes the device and begins watching the recognizer.
  Future<void> start({Stream<bool>? asrDecoding}) async {
    final reading = await _probe.read();
    _tier = tierOverride ?? reading.tier;
    logInfo('inference', 'tier ${_tier!.name} from $reading');

    await _asrActivity?.cancel();
    _asrActivity = asrDecoding?.listen(_onAsrActivity);
  }

  /// Registers how to free [slot].
  void registerUnloader(ModelSlot slot, SlotUnloader unload) =>
      _unloaders[slot] = unload;

  /// Called when a long-running LLM job should yield.
  ///
  /// [withLlm] serializes on one queue and does not preempt, so a
  /// fifteen-iteration agent run can hold it for minutes. An answer goes
  /// on while the other tab is in front, which means a user can start recording
  /// mid-answer — and then incremental cleanup is starved, and on a 6 GB
  /// device ASR cannot get its slot at all.
  ///
  /// **Recording always wins.** A killed process loses the recording in
  /// progress; an interrupted answer loses nothing that cannot be asked again.
  final Set<void Function()> _preemptListeners = {};

  /// Registers a callback invoked when [requestPreempt] fires. Returns a
  /// function that removes it — every registration must be undone, or a
  /// finished run keeps being told to stop.
  void Function() onPreemptRequested(void Function() listener) {
    _preemptListeners.add(listener);
    return () => _preemptListeners.remove(listener);
  }

  /// Asks every long-running LLM job to wind up. Called when capture starts.
  ///
  /// Advisory rather than forcible: the agent loop finishes its current
  /// iteration and synthesizes, which takes seconds rather than the minutes a
  /// full run would. Forcing it would drop work already paid for.
  void requestPreempt() {
    if (_preemptListeners.isEmpty) return;
    logInfo('inference', 'preempt requested — recording takes priority');
    for (final listener in {..._preemptListeners}) {
      listener();
    }
  }

  /// Reserves room for the LLM or the embedder and loads it with [load], or
  /// says why there is no room.
  ///
  /// [cost] counts from here on, not from when the load is done: loading takes
  /// seconds, and a recogniser that looked meanwhile found the slot empty and
  /// loaded beside it. A load that fails or throws gives the cost back, and with
  /// it whatever the slot held before, which the runtime unloaded first.
  ///
  /// **Only from inside [withLlm].** A load cannot be stopped, so what needs the
  /// model gone queues its unload behind the job that is loading it.
  Future<Result<T>> loadInto<T>(
    ModelSlot slot,
    ModelMemoryEstimate cost,
    Future<Result<T>> Function() load, {
    bool userRequested = false,
    bool loaded = false,
  }) async {
    final room = await reserve(
      slot,
      cost,
      userRequested: userRequested,
      loaded: loaded,
    );
    if (room case Err(:final failure)) return Err(failure);
    // Asked again, with nothing awaited before the cost counts: a recording may
    // have claimed the recogniser while the memory was read. It looks at what is
    // loaded only after its claim, so one of the two always sees the other.
    if (slot == ModelSlot.llm && recognising) return const Err(_recogniserInUse);

    _loading[slot] = cost;
    var isLoaded = false;
    try {
      final result = await load();
      isLoaded = result.isOk;
      return result;
    } finally {
      _loading.remove(slot);
      if (isLoaded) {
        markResident(slot, cost);
      } else {
        markFreed(slot);
      }
    }
  }

  /// `outOfMemory`, because that is how the queues already read "the phone is
  /// busy, try later": a summary refused with it stays owed and spends no
  /// attempt, and is drained again once transcription is done.
  static const _recogniserInUse = AppFailure(
    FailureKind.outOfMemory,
    'Transcription is using the memory right now. Try again when it '
    'finishes.',
  );

  /// Records that [slot] now holds a model of [cost]. For [loadInto], and for a
  /// test that loads by itself.
  void markResident(ModelSlot slot, ModelMemoryEstimate cost) =>
      _resident[slot] = cost;

  void markFreed(ModelSlot slot) => _resident.remove(slot);

  /// Checks whether [needed] bytes can be loaded right now.
  ///
  /// The recogniser's loads ask here. The LLM's and the embedder's go through
  /// [loadInto], which asks and then counts them.
  ///
  /// Re-probed on every call rather than cached: the answer changes when
  /// another app comes to the foreground, and a stale yes is a kill.
  ///
  /// Two gates, and only one of them is negotiable. The tier check below is
  /// *policy* — a statement about what this class of device is expected to
  /// manage — and [userRequested] clears it, because a user who deliberately
  /// pinned a model has asked to find out whether it runs. The `fits()` check
  /// further down is *physics*, read from a live probe, and nothing clears it:
  /// it is what stands between this app and a jetsam kill, and a killed process
  /// loses the recording in progress.
  ///
  /// The recogniser has its own rules — see [_reserveRecognizer], and
  /// [mayWaitForLlm] there.
  ///
  /// For the LLM, three more:
  ///
  /// - **Nothing starts while the recogniser is [recognising]**, on any tier.
  /// - **[loaded] skips the probe.** A model already in memory needs none, and
  ///   probing would charge it twice — once as used, once as about to be. A
  ///   long summary reserves before every part, and its own model was enough
  ///   to refuse the next one.
  /// - **An idle recogniser makes room.** Below [ResidencyTier.coResident] it
  ///   always goes first; on co-resident it stays while both fit together, and
  ///   goes when they do not, before anything is refused. See
  ///   [_maySitBeside].
  Future<Result<void>> reserve(
    ModelSlot slot,
    ModelMemoryEstimate needed, {
    bool userRequested = false,
    bool mayWaitForLlm = true,
    bool loaded = false,
  }) async {
    if (slot == ModelSlot.asr) {
      return _reserveRecognizer(needed, mayWaitForLlm: mayWaitForLlm);
    }
    if (slot == ModelSlot.embedding) {
      return loaded ? const Ok(null) : _reserveEmbedder(needed);
    }

    if (!llmAvailable && !userRequested) {
      return const Err(
        AppFailure(
          FailureKind.outOfMemory,
          'This device does not have enough memory to run cleanup on device.',
        ),
      );
    }

    if (recognising) {
      logInfo('inference', 'not loading the LLM: the recogniser is in use');
      return const Err(_recogniserInUse);
    }

    if (loaded) return const Ok(null);

    // On the sequential tier the other slot has to go first, or the check below
    // is answered against memory that is about to be needed twice.
    if (!coResident) await _freeIdleRecogniser();

    var reading = await _probe.read();
    if (!(_maySitBeside(slot, needed, reading) && reading.fits(needed)) &&
        await _freeIdleRecogniser()) {
      reading = await _probe.read();
    }
    if (!reading.fits(needed)) {
      // Both halves, not just the total: which one failed is the difference
      // between "this phone is busy right now" and "this model does not fit
      // here", and the old single figure could not tell them apart.
      logWarning(
        'inference',
        'refusing to load ${slot.name}: needs ${_mb(needed.residentBytes)} MB '
            'resident + ${_mb(needed.mappedBytes)} MB mapped, '
            '${_mb(reading.availableBytes)} MB available',
      );
      return Err(
        AppFailure(
          FailureKind.outOfMemory,
          'Not enough free memory to load this model right now.',
          cause: '$reading, needed $needed',
        ),
      );
    }
    return const Ok(null);
  }

  /// Whether [needed] may be loaded into [slot] while everything in the other
  /// slots stays, loaded or still loading.
  ///
  /// Only co-resident asks: the tiers below unload before they load. What is in
  /// [slot] itself is not counted, because the load replaces it.
  bool _maySitBeside(
    ModelSlot slot,
    ModelMemoryEstimate needed,
    MemoryReading reading,
  ) {
    if (_tier != ResidencyTier.coResident) return true;
    final together = {
      slot: needed,
      for (final other in ModelSlot.values)
        if (other != slot) other: ?_costOf(other),
    };
    if (together.length == 1 || reading.fitTogether(together.values)) {
      return true;
    }
    final models = [
      for (final MapEntry(key: slot, value: cost) in together.entries)
        '${slot.name} ${_mb(cost.totalBytes)} MB',
    ].join(' + ');
    final share = reading.totalBytes * MemoryReading.modelShareOfTotal;
    logInfo(
      'inference',
      'not to be loaded together: $models, of ${_mb(share.round())} MB with '
          '${_mb(MemoryReading.recognizerFloorBytes)} MB to spare',
    );
    return false;
  }

  /// Makes room for a recogniser, unloading the LLM if that is what it takes.
  ///
  /// The mirror of the LLM path, which was the only direction that existed:
  /// an LLM reservation freed the recogniser on the sequential tier, and a
  /// recogniser reservation freed nothing — so an import could start
  /// Qwen3-ASR beside a summary model still resident from a minute earlier.
  ///
  /// - Below [ResidencyTier.coResident] the LLM always goes first, as the
  ///   recogniser always goes first for the LLM.
  /// - On [ResidencyTier.coResident] both may stay, until the recogniser does
  ///   not fit, by itself or beside the LLM — then the LLM goes and the probe
  ///   is asked again before anything is refused.
  ///
  /// [mayWaitForLlm] false is for Record. A replay can wait for an answer to
  /// finish before taking the memory; a recording cannot, and is better served
  /// by a refusal it can route around (capture to disk, transcribe after) than
  /// by a wait of unknown length with the user watching. So it is also refused
  /// when an LLM that is generating, or still loading, would have to stay beside
  /// it and the two do not fit together. Below co-resident it is not: there the recogniser still
  /// loads beside that LLM when the probe has room for it.
  Future<Result<void>> _reserveRecognizer(
    ModelMemoryEstimate needed, {
    required bool mayWaitForLlm,
  }) async {
    final tier = _tier;
    if (tier != null && tier != ResidencyTier.coResident) {
      await freeForRecogniser(mayWaitForLlm: mayWaitForLlm);
    } else {
      // The search model goes on every tier: it is the cheapest thing to
      // reload and the least needed while a recogniser is wanted.
      await _freeLlmSlot(ModelSlot.embedding, mayWait: mayWaitForLlm);
    }

    var reading = await _probe.read();
    var beside = _maySitBeside(ModelSlot.asr, needed, reading);
    if (!(beside && reading.fitsRecognizer(needed)) &&
        await freeForRecogniser(mayWaitForLlm: mayWaitForLlm)) {
      reading = await _probe.read();
      beside = _maySitBeside(ModelSlot.asr, needed, reading);
    }

    if (!reading.fitsRecognizer(needed) || (!beside && !mayWaitForLlm)) {
      logWarning(
        'inference',
        'refusing to load asr: needs ${_mb(needed.totalBytes)} MB, '
            '$reading',
      );
      return Err(
        AppFailure(
          FailureKind.outOfMemory,
          'Not enough free memory to load the speech model right now.',
          cause: '$reading, needed $needed',
        ),
      );
    }
    return const Ok(null);
  }

  /// Room for the embedding model, or a refusal. The LLM never goes for it.
  ///
  /// The embedder is a few hundred megabytes and the question it serves is
  /// optional: Ask still answers from keywords and recency without it. Evicting
  /// a resident answer model to fit it would trade a reload of gigabytes for a
  /// helper. So it loads beside whatever is resident if the live probe says it
  /// fits, and is refused otherwise; the caller treats a refusal as "not right
  /// now".
  ///
  /// An idle recogniser does go when the embedder would make the loaded models
  /// too many together. One that is in use stays: that could cost a recording.
  Future<Result<void>> _reserveEmbedder(ModelMemoryEstimate needed) async {
    var reading = await _probe.read();
    if (!_maySitBeside(ModelSlot.embedding, needed, reading) &&
        await _freeIdleRecogniser()) {
      reading = await _probe.read();
    }
    if (reading.fits(needed)) return const Ok(null);
    logWarning(
      'inference',
      'refusing to load the search model: needs '
          '${_mb(needed.residentBytes)} MB resident + '
          '${_mb(needed.mappedBytes)} MB mapped, '
          '${_mb(reading.availableBytes)} MB available',
    );
    return Err(
      AppFailure(
        FailureKind.outOfMemory,
        'Not enough free memory for the search model right now.',
        cause: '$reading, needed $needed',
      ),
    );
  }

  /// Unloads the recogniser for the LLM, unless something is using it. True
  /// when this freed it.
  Future<bool> _freeIdleRecogniser() async {
    if (recognising || !_holds(ModelSlot.asr)) return false;
    await unload(ModelSlot.asr);
    return !_holds(ModelSlot.asr);
  }

  /// Unloads the search model and the LLM to make room for the recogniser.
  /// True when that freed at least one of them.
  ///
  /// For a reservation, and for a replay that runs low between chunks. The
  /// second needs it because a recogniser that is already loaded reserves
  /// nothing, so nothing else would have unloaded the LLM beside it.
  ///
  /// **Safe to await while holding [claimRecogniser].** With [mayWaitForLlm]
  /// the unload waits for two things, and neither waits for the claim. An LLM
  /// job that reserves under a claim is refused rather than queued, so the
  /// queue always drains. And the recogniser's busy signal ends with every
  /// decode, so between chunks it is quiet, or about to be.
  ///
  /// It can still take as long as the generation in progress, which may be a
  /// minute. A caller that Record waits for must be able to stop waiting; the
  /// unload then happens later, which is harmless.
  Future<bool> freeForRecogniser({required bool mayWaitForLlm}) async {
    var freed = false;
    for (final slot in const [ModelSlot.embedding, ModelSlot.llm]) {
      if (_costOf(slot) == null) continue;
      if (await _freeLlmSlot(slot, mayWait: mayWaitForLlm)) freed = true;
    }
    return freed;
  }

  /// Unloads [slot], the LLM or the embedder, without pulling it out
  /// from under a running job. True when nothing is left in it.
  ///
  /// Waiting goes through the LLM queue rather than around it: the unload runs
  /// as a job of its own, after whatever is loading or generating now and before
  /// anything queued later, so it can never land in the middle of either.
  Future<bool> _freeLlmSlot(ModelSlot slot, {required bool mayWait}) async {
    if (_costOf(slot) == null) return true;
    if (mayWait) {
      await withLlm(() => unload(slot));
    } else if (_llmActive == 0) {
      await unload(slot);
    }
    return _costOf(slot) == null;
  }

  final Map<ModelSlot, Timer> _idleTimers = {};

  /// Unloads [slot] once it has gone [after] without another call to this.
  ///
  /// For the search model, which is asked for in bursts — a few questions in
  /// a row, a drain of the archive — and is worth keeping between them, but
  /// not for the rest of the session. The unload queues behind LLM work like
  /// any other job, so it never lands mid-embedding.
  void releaseWhenIdle(ModelSlot slot, Duration after) {
    _idleTimers.remove(slot)?.cancel();
    _idleTimers[slot] = Timer(after, () {
      _idleTimers.remove(slot);
      unawaited(withLlm(() => unload(slot)));
    });
  }

  /// What this process could still allocate, right now.
  ///
  /// Always a fresh probe. A cached figure is wrong the moment another app
  /// comes to the foreground, and this number's only job is to be right at the
  /// instant a model is about to be loaded.
  Future<int> availableMemoryBytes() async =>
      (await _probe.read()).availableBytes;

  /// Frees [slot] if anything is registered for it.
  Future<void> unload(ModelSlot slot) async {
    final unloader = _unloaders[slot];
    if (unloader == null || !_holds(slot)) return;
    await unloader();
    _resident.remove(slot);
    logInfo('inference', 'unloaded ${slot.name}');
  }

  /// Runs [body] with exclusive use of the LLM.
  ///
  /// Serializes against other LLM work, and waits for the recognizer to go
  /// quiet before starting. Failures inside [body] propagate to the caller but
  /// never wedge the queue.
  Future<T> withLlm<T>(Future<T> Function() body) {
    final completer = Completer<T>();

    _llmQueue = _llmQueue.then((_) async {
      _llmActive++;
      try {
        await _awaitAsrIdle();
        completer.complete(await body());
      } on Object catch (error, stack) {
        completer.completeError(error, stack);
      } finally {
        _llmActive--;
      }
    });

    return completer.future;
  }

  /// [withLlm] for work that streams.
  ///
  /// The queue is held from the first listen until [body]'s stream is done —
  /// or until the listener cancels, which is what Stop does. Without the cancel
  /// path an abandoned answer would hold the LLM until its token cap, and every
  /// cleanup and summary queued behind it would wait for text nobody reads.
  ///
  /// [body] is not called until the queue is reached, so nothing it does — a
  /// session created, a prompt appended — can overlap another LLM job.
  Stream<T> streamWithLlm<T>(Stream<T> Function() body) {
    late final StreamController<T> controller;
    // A listener that gives up while still queued must not leave [body] to run
    // later for nobody.
    var cancelled = false;
    controller = StreamController<T>(
      onCancel: () => cancelled = true,
      onListen: () {
        unawaited(
          withLlm(() async {
            if (cancelled) return;
            // `addStream` completes when the source finishes *or* when the
            // listener cancels, so either way the queue is released here.
            await controller.addStream(body(), cancelOnError: true);
          }).then(
            (_) => controller.close(),
            onError: (Object error, StackTrace stack) {
              if (controller.isClosed) return;
              controller.addError(error, stack);
              unawaited(controller.close());
            },
          ),
        );
      },
    );
    return controller.stream;
  }

  /// Blocks until the recognizer is not mid-decode, or the timeout expires.
  Future<void> _awaitAsrIdle() async {
    if (!_asrBusy) return;

    final waiter = Completer<void>();
    _idleWaiters.add(waiter);
    await waiter.future.timeout(
      asrIdleTimeout,
      onTimeout: () {
        _idleWaiters.remove(waiter);
        logWarning(
          'inference',
          'recognizer never went idle within ${asrIdleTimeout.inSeconds} s; '
              'starting cleanup anyway',
        );
      },
    );
  }

  void _onAsrActivity(bool busy) {
    _asrBusy = busy;
    if (busy) return;

    final waiters = List.of(_idleWaiters);
    _idleWaiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) waiter.complete();
    }
  }

  Future<void> dispose() async {
    for (final timer in _idleTimers.values) {
      timer.cancel();
    }
    _idleTimers.clear();
    await _asrActivity?.cancel();
    _asrActivity = null;
    // Anything blocked on an idle window is released rather than left hanging
    // on a scheduler that is going away.
    _onAsrActivity(false);
  }

  static String _mb(int bytes) => (bytes >> 20).toString();
}
