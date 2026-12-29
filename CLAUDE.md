# CLAUDE.md

Guidance for Claude Code (claude.ai/code) working in this repository.

## What this is

**Minute** is a Flutter app for iOS and Android that records conversations, transcribes them
on-device, cleans and summarizes them with a local LLM, and lets you ask questions across the
whole archive.

The name is a double meaning: *meeting minutes*, and *minute* = small, exact.

Minute is an **inspired fork** of Ghost Pepper, a macOS menu-bar dictation app. It is not a port —
Ghost Pepper's hero feature (global hotkey → transcribe → paste into the frontmost app) cannot
exist on mobile. What carried over is the thinking: several algorithms were translated deliberately
from Swift and are specified in full in [docs/eng/06-ported-logic.md](docs/eng/06-ported-logic.md).
The Swift source is *not* a dependency of this repo and you should not need to read it.

### The on-device guarantee is a product constraint, not an implementation detail

Speech recognition, text cleanup, speaker identification and search run on the device, always.
Summaries, the Index and Ask run there by default. The user can set up one **opt-in** online model:
Anthropic, OpenAI or OpenRouter with their own key, or a server they enter themselves (M35, M36). It
has two uses, each its own choice, and neither turns the other on. **Ask** sends a question and the
excerpts that answer it; `onlineRouteProvider` alone decides whether it is used. **Online summaries**
(M37, off by default) sends the **whole transcript of every recording**, unasked, with its name,
date, summary, the user's note and the speakers' names, for its summary and its Index read;
`onlineSummaryRouteProvider` alone says who receives it. Another provider or server address turns it
off: the yes was to one recipient. One recording can also be sent by hand from its menu. Those are
the only ways text leaves, and audio never does. When online summaries fail the phone writes them; a
failure on the phone never sends anything. Plain `http` goes only to the user's own network, and
`refusalFor` in `server_address.dart` is the only place that decides it. There is no platform speech
recognition in the app, and adding it would need the same warning, because Android's recognizer may
go to the cloud.

Adding a network call to capture, transcription, cleanup, storage, or search breaks the claim the
product is built on. If you think a feature needs one, stop and raise it. Whoever changes what the
Index read sends changes `sentWithTranscript` with it: every screen that discloses it reads that one
sentence, and no test compares the two. Ask `summaryReadinessProvider` before a summary;
`llmReadinessProvider` is about this phone's own model only. A new online failure gets its
`FailureKind` in `OnlineFailures.refused`: `engineFailed` spends one of a summary's three attempts,
`needsSetup` and `serviceBusy` do not.

## Build, run, test

```sh
flutter pub get
flutter run                                  # debug
flutter run --profile                        # ALWAYS use this to judge performance
flutter test
flutter analyze

dart run build_runner build   # after any drift/JSON change
dart run build_runner watch   # during development
```

Builds on the **stable** Flutter channel (local SDK is 3.50.0, Dart 3.14.0); it was started on
beta, which is no longer needed. The pubspec declares
`sdk: ^3.12.0`, which is a floor and not a pin: code generation also runs at `^3.14.0` now, so
raising it is allowed when a language feature needs it. Never write a prerelease SDK there. See
[docs/eng/01-toolchain.md](docs/eng/01-toolchain.md).

**Physical devices only for anything involving audio or ML.** The iOS simulator is CPU-only with a
256 MB Metal cap; debug builds run the JIT. Both will lie to you.

## Non-obvious rules

These will cost you a day each if you learn them the hard way.

**Codegen is deliberately minimal.** `drift_dev` + `json_serializable` only. `riverpod_generator`,
`riverpod_lint`, `freezed`, and `custom_lint` are *excluded on purpose*. They were first left out
because they could not resolve beside `drift_dev`; `custom_lint` still cannot, and the other three
now can (resolution checked 2026-12-26, never run here). They stay out by choice: Riverpod
providers are hand-written and union types use Dart 3 sealed classes, and one generator is one
thing that can break. Full matrix in
[docs/eng/01-toolchain.md](docs/eng/01-toolchain.md).

**Generated files are committed.** `*.g.dart`, `*.drift.dart`, and `drift_schemas/*.json` are in
git so a broken generator never blocks a build.

**`sherpa_onnx` is synchronous blocking FFI with per-isolate static state.** `initBindings()` must
be called inside *every* isolate that touches it, and it must never run on the root isolate. All
ASR lives in one long-lived spawned isolate.

**Never run ASR and LLM inference at the same time.** They contend for cores, and their combined
native memory is what gets the app killed on iOS. `InferenceScheduler` owns model residency and
unloads one slot to load the other. Go through it.

**Two language engines, and each has one job.** LiteRT-LM (`flutter_edge_ai`) writes every summary,
cleanup, entity list and local answer (M23). llama.cpp makes the vectors for search by meaning and
nothing else (M27), so the two `llama_cpp_dart` rules below are about the embedder.

**Only `litert_engine_host.dart` imports `flutter_edge_ai`, and models reach it only as a local file.**
Never call the package's own downloader: `ModelTransfers` is the one path that verifies a file. The
package also touches things that are ours, silently:
- On Android, five seconds after it starts, it deletes stale partial downloads lying directly in
  Application Support. Ours live in `<support>/model-downloads` for that reason. Do not move them up.
- It reads the shared downloader's stored updates, so `LiteRtLoader` starts `ModelTransfers` first.
- It writes caches beside the model, named after its file (788 MB for Gemma 4 E2B on the S23). They
  belong to the model: `ModelDownloader.engineCachesFor` counts them and `remove` deletes them.

None of these raises an error when it breaks. Re-read all three in the package's source on every
`flutter_edge_ai` bump. Both packages are pinned to exact versions, so a bump is always a deliberate edit to `pubspec.yaml`.

**Never re-add the built-in AI adapter** (`flutter_edge_ai_builtin_ai`, `flutter_local_ai`) without
auditing the exact version's network paths. The current ones carry Firebase AI and Private Cloud
Compute, off only by default, and the one Minute shipped linked Google's metrics transport (M25).

**`llama_cpp_dart` brings its own native binaries — do not add them again.** Since 0.9.0-dev.12 a
native-assets build hook extracts the `.so` files from the AAR inside the pub package (Android), and
a SwiftPM binary target pinned by checksum links `llama.xcframework` (iOS). Before that they were
vendored by a fetch script, a Gradle `implementation(files(...))` and a local podspec; all three are
gone, and putting any of them back ships every library twice — a `mergeNativeLibs` failure on
Android, a doubly embedded framework on iOS. After a bump, check that `libllama.so` is in the APK
and `llama.framework` is in `Runner.app/Frameworks`: a missing library compiles fine and fails as a
dlopen error inside the worker isolate.

**On Android the bundled AAR is *replaced*, not supplemented.** The `hooks:` block in `pubspec.yaml`
points the package's own build hook at `native/android/llama-cpp-dart-dotprod.aar`, built by
`tool/build_llama_aar.sh` from the same llama.cpp commit with ARMv8.2 dotprod (2.6× the prefill of
the bundled baseline build — decision M14). On every `llama_cpp_dart` bump: update `LLAMA_TAG` in
that script to the new pin, rebuild, and run it with `--verify` on a device. A mismatched commit
is a struct-layout mismatch that crashes in the worker isolate. `cpuSupportsNativeLlama` must
ship with this build; without it a CPU lacking dotprod dies with SIGILL.

**Keep one reply cap per LLM session.** LiteRT-LM fixes the cap when a session opens, so a turn with a
different `maxTokens` opens a new one and reads the whole history again. No local model calls tools:
`LocalLlmProvider.startConversation` throws, and the agent loop is the online model's (M24, M36).

**A language model's cost and backend are measured, never derived.** The same Gemma 4 E2B file takes
2.6 GB on the S23's GPU and 1.5 GB on its CPU, and Qwen3.5 2B on that GPU got the process killed. A
catalog entry carries an `LlmFootprint`; leave `measuredOn` null until *Measure on this phone* has run,
and keep an unmeasured model `offeredByDefault: false`. The S23 is the reference phone, not the
ceiling: larger models are listed for larger phones, labelled *not measured yet* (M26).

**Never run ASR and LLM work without going through `InferenceScheduler`.** It owns the residency
tier (≥8 GB co-resident · 6 GB sequential · 4 GB no local LLM) and re-probes memory before every
load. On Android, co-resident means models stay loaded together only while the sum of their costs
plus `recognizerFloorBytes` fits `modelShareOfTotal` (M41): on the S23, Gemma 4 E2B and Parakeet do
not. The language and search models load only through `loadInto`, inside `withLlm`: it counts a
model from the moment its load starts, and a load anywhere else is one that Record, a replay or an
import cannot see or wait for. Refusing a load beats being killed — a killed process loses the recording in progress.
Recogniser loads reserve `ModelSlot.asr` too (`DeferredTranscriber`, `CaptureSession`), and a
replay is checked between chunks by `ReplayMemoryGuard`. A live recording that is refused falls
back to deferred capture. It is never refused outright.
A replay whose recogniser is already loaded skips the reservation, so nothing has unloaded the
language models for it: when the guard says memory is low, `DeferredTranscriber` calls
`freeForRecogniser`, looks again, and stops only if that was not enough. Stopping while Gemma
still held 2 GB is what left a recording untranscribed on the S23.
Anything that uses the recogniser takes `claimRecogniser()` *before* it reserves and releases it
when decoding ends, before cleanup: no LLM job starts while a claim is held, on any tier (M17).
An import takes it before it *reads* a file and unloads the language models; work nobody asked for
also asks `transcriptsAreBeingMade`, which is true until the last file is done. `MainActivity` stays
`singleTask`: with `singleTop` a share opens a second engine in the same process, and no claim
reaches across engines.
Pass `loaded: runtime.holds(config)` when reserving the LLM, or a resident model is counted twice.

**The ASR provider string carries an onnxruntime settings file, and a bad path ends the process.**
`provider: 'cpu:/…/ort-cpu-<profile>.config'` is how the memory arena is switched off
(`ort_session_profile.dart`; there is no field for it). If sherpa cannot open that file it calls
`exit(-1)`, which is not an exception, so only `resolveAsrProvider` may build that string, and
it checks the file exists inside the isolate right before the load. On every `sherpa_onnx` bump,
run `tool/check_sherpa_config_support.sh` and `integration_test/asr_memory_device_test.dart` with
the shipping profile. The logcat line `Provider config: EnableCpuMemArena=0` (debug builds) is the
proof that the setting is actually being read.

**A SQL column must never be named `text`.** `drift_dev schema generate` derives its Dart member
names from the SQL name and ignores the `getter_name` its own dump records, so a column called
`text` produces a field that collides with drift's `Table.text()` and the generated migration
snapshot does not compile. Schema v2 renamed `transcript_segments.text` to `raw_text` for exactly
this reason; see [test/db/generated_migrations/README.md](test/db/generated_migrations/README.md).

**Audio is 16 kHz mono float32 everywhere**, and the platform may not honor the requested rate.
Always pass audio through the resampler (it's an identity op when rates match). Skipping this
produces silently garbled transcripts on Bluetooth.

**Do not rely on `record`'s `onConfigChanged` for the capture rate.** No platform package emitted
it when capture was written. `record_android` does since 2.1, but only when the plugin itself
changed the configuration at start or moved to another device, never for a rate the platform
delivers without saying so. So
`CaptureSession` measures the real capture rate by counting samples against the clock over the first
two seconds and points the resampler itself. That check is the only thing standing between a phone
that quietly returns 48 kHz and a transcript of confident nonsense — the models are 16 kHz only and
report no error on wrong-rate input. The measurement starts over in `resume()`: paused time
counted as recording time measured a 16 kHz microphone at 8 kHz.

**A recording's length is its own timeline, never the clock.** `CaptureSession` stores the audio
captured plus the gaps written for interruptions. A user's Pause writes no gap, so clock time
between Record and Stop is longer than the transcript and the audio, and the strips are drawn
against this length.

**Whatever produces a transcript calls `runTranscriptFollowUp`.** It writes the owed summary, then
embeds the recording for search, then reads it into the Index (`IndexService.readOwed`: that
recording and at most two older owed ones), then releases the keep-alive claim. The rest of the backlog is read by
`IndexService.catchUp`, only while the app is in front: on this phone's own model and never online, one
recording at a time, stopping at the next excerpt for Record, a transcription, a summary, or the app
leaving the foreground. A failed Index read
is logged and stays owed; it never fails the follow-up. Stop, *Transcribe now* and
*Transcribe again* all use it; *Transcribe now* once did not, and its summary sat queued until the
app was restarted. Import does the same work once for a whole batch.

**Every replay goes through `DeferredTranscriber`, and Record holds it.** The live path, deferred
recordings and imports share one ASR isolate. `DeferredTranscriber` runs replays one at a time,
and `CaptureController.start` calls `hold()` so a replay stops at its next chunk and nothing
queued behind it starts mid-recording; Stop calls `release()`. A replay stopped this way returns
`FailureKind.cancelled` and leaves its row `transcribing` — owed, not failed. Calling the engine's
`feedFile` from anywhere else corrupts both transcripts without an error.

**All speech finding goes through `SpeechFinder`, and no piece longer than 16 s reaches the
recogniser.** Parakeet's memory grows with the longest piece it has decoded (1.28 GB after 5 s
pieces, 1.82 GB after 30 s, on the dev Mac), and on the S23 an uncapped replay was stopped by the
memory guard. `VadTuning.maxSpanDuration` is that cap and `cappedSpans` cuts at the quietest moment
before it (M31). A second path from microphone to recogniser has no cap and raises no error.

**Only the voice detector hears the moving gain.** `DetectorGain` raises quiet audio for the copy
Silero reads, window by window. Everything decoded, embedded, split or stored is the captured span
times one constant (`spanGain`); the chunk WAVs are as captured. Feeding the gain-ridden copy to a
model pumps the noise floor between words, and the platform's own `autoGain` stays off (M30).

**A segment is a piece of an utterance, not the utterance.** `TurnSplitter` cuts where the voice
changes, so one stretch of speech can become several segments with different speakers (M29).
`turnSplitThreshold` is measured per speaker model with `tool/turn_split_eval.dart` and never
copied from another model; `null` means that model does not split.

**sherpa's speaker code ends the process on audio it does not like, and `exit` is not an
exception.** The diarizer does it when the last window is short: every call pads with
`fillLastWindow` first. TitaNet does it past about 123 s: nothing embeds more than
`maxEmbeddedSeconds` (20 s), and longer audio goes through `middleOf`.

**Kept audio lives in `<Application Support>/recordings/<uuid>`, and `AudioHome` is the only thing
that decides that path.** It used to sit in the cache directory, which Android may clear at any
time; `AudioHome.open` moves old recordings in at launch and repairs their paths (D12). Nothing
cleans this directory for you, so "Discard audio" has to delete the files itself.

**Anything new that belongs to the archive and is not a row has to be added to the backup.** A backup
is the database and `recordings/`, named in `BackupEntry`, copied by `BackupService` and swapped by
`ArchiveSwap`. A new directory in Application Support is left out of every backup, and left behind by
every restore, without an error (D15). And nothing may open the database before
`settleArchive` has run in `main`: a restore cut short has the database lying in `restore/`, and
opening would create an empty one in its place.

**`toDoLineKey` never changes.** A to-do is a line of a summary and only its tick is stored (`done_to_dos`,
D17), under that function's result. A different result for the same line raises no error and reopens every
finished to-do in every archive and backup. Names and dates on the To do list are parsed for display and
never stored, so those rules can change.

**Search vectors are only comparable within one `modelId@dim`.** Every stored vector is cut to
the catalog's `storedDim` and *then* re-normalised (`toStoredVector`), and every search filters on
the active key; a model or width change purges and re-queues the archive by itself. Changing the
task prompts in `EmbeddingFormat`, the passage cutter or the title rule changes every vector
without changing the model — run `tool/embed_eval_corpus.sh`, re-run
`semantic_retrieval_test.dart`, and bump `EmbeddingFormat.revision`, which is part of the key, so
the archive re-embeds. A prompt mistake
raises no error; recall just drops. Re-queueing is the database's job (`embeddings.drift`
triggers), never Dart's: do not add `embedded_at` writes at edit sites.

**A new search model has to beat a rule written before it was measured** (M27): overall recall at least
the shipping model's minus 1 point, no question group more than 3 points below, under 60 s per
meeting-hour on the dev Mac. The 120 questions in `test/support/agent_eval/retrieval_questions.dart`
are frozen, and no test enforces that: never edit a question, or lower `shippingFloors` in
`semantic_retrieval_test.dart`, to make a model pass.

**The model cleanup prompt is measured, not edited.** `basePrompt` and `correctionsBlock` are Minute's own
text since M39. A change to either is run against the 36 lines in `test/support/cleanup_eval/` with
`integration_test/cleanup_eval_device_test.dart` and has to pass M39's rule. The lines are frozen, and no test
enforces that: never edit a line or its reference to make a prompt pass, and never put one of them, or a near
copy, in the prompt's examples.

**Speaker thresholds are measured, per model, and voices live in one model's space.** A new
speaker model needs `matchDistanceThreshold` and `clusterThreshold` from `tool/speaker_eval.dart`
— never copied from another model; `null` refuses attribution, which is the point. Profiles are
compared only within one `embeddingModelId` (`speakerProfilesIn`), and two spaces must never be
averaged: CAM++ and TitaNet are both 192-dim, so a cross-space merge raises no error and produces
a vector that describes nobody. Automatic never switches the speaker model by size
(`speakerCatalog` order) — a switch makes the archive forget everyone until *Learn voices again*
runs.

**A new voice is provisional until enough speech agrees on it.** `ProvisionalVoices` holds it in
memory and its lines have no name; at `ModelSpec.minimumEnrollEvidence` or `minimumEnrollShare` of
the speech heard so far, whichever is more (8 s or 3 % for CAM++), the speaker, its samples and all
its lines are written in one transaction (M33, M40). With `ignoresMixedPieces`, a piece whose two
halves are further apart than `matchDistanceThreshold` founds nobody and counts towards nobody; it
passed only together with the share, so switch both off or neither. All three are measured per
speaker model with `tool/voice_evidence_eval.dart` and its written rule, never copied; a `null`
floor enrols on one 2 s piece. Never enrol from a single piece elsewhere: that made 132 voices for 46
people. Re-detect founds a voice only when both its lines and its stored samples reach the fixed
floor, which keeps it from making one *Tidy voices* would remove (M34). On *Not sure*, every voice
it leaves, matched or new, also needs `minimumEnrollShare` of the speech it attributed, except one a
person named or the owner's own; told a number, it does not (M42). That rule is `redetectedVoices`,
measured with `tool/voice_evidence_eval.dart --redetect true`. *Not sure* is what the Re-detect
sheet recommends: a number forces that many groups and puts more speech under the wrong person. Re-detect replaces the speaker of every line through `replaceVoices`, and deletes an unnamed
voice nobody hears any more only while no other job holds voices by id.
`tool/eval_support.dart` repeats the catalog's numbers, and a test holds them equal.

**A player must give the audio session back before Record opens the microphone.** Playback sets
the session to spoken-audio playback (`record` leaves `playAndRecord`, which plays through the
earpiece). On Android the player also holds audio focus, and when `record` requests focus the
loss arrives on `audio_session`'s `interruptionEventStream` — the stream `CaptureSession` treats
as "something took the microphone", so the new recording pauses itself. `CaptureController.start`
awaits `PlaybackGuard.releaseForRecording()` right before `session.start`; anything else that
plays audio must register with the guard.

**Every recording starts at `RecordControl`, and the shell never unmounts it.** The launcher shortcut, the
Quick Settings tile and the widget only leave a request, which `QuickStart` hands to the control; it then does
what a tap does. Calling `CaptureController.start` from anywhere else skips the guard against a second press
and the recording screen. Taking the control out of the tree (it is `Offstage` under the keyboard) loses
requests without an error. On iOS the icon's *Record* action and the *Start recording* App Intent leave their
request in `ios/Runner/QuickStart.swift`, and `perform()` must never start capture itself (P13). On the Android side, never aim an entry point at `MainActivity`: a launcher starts a
static shortcut with `CLEAR_TASK`, which ends a recording in progress. They go through `RecordActivity`.

**Minute reads the calendar and must not be able to write to it.** `Calendar.kt` asks for `READ_CALENDAR`
itself, because `permission_handler` refuses to ask unless the manifest also declares `WRITE_CALENDAR`,
and it refuses without an error. Do not switch to it and do not add that line. Nothing of an event is
stored or logged except the one title that becomes a recording's name (P11).

**Nothing is drawn above `AppLockGate`, and `MainActivity` stays a `FlutterFragmentActivity`.** The
gate sits in `MaterialApp.builder` so every route, sheet and dialog is under the lock's cover; a
second navigator or overlay above it is readable while Minute is locked, and `LockCover` is never a
`Scaffold`. `local_auth`'s prompt is a fragment, so the activity cannot go back to `FlutterActivity`,
and because the engine's fragment resumes after the activity, a fast-start request is announced in
`onPostResume`, never `onResume`. None of these raises an error when broken (P12).

**Never auto-resume a recording after an interruption without a UI signal.** A recorder that
silently restarts after a phone call is a privacy incident. Write an explicit gap marker instead.
An unplugged microphone is not an interruption: `audioRouteChange` is `follow`, so capture moves
to the phone's own microphone. `record`'s default there is `pause`, and `CaptureSession` does not
listen for a pause the plugin decides on, so the default would stop the audio under a screen that
still says Recording.

## Design system

Three personality words — **instrument · live · candid** — and they are the tiebreaker for every
visual decision. Full derivation in [docs/design/00-system.md](docs/design/00-system.md); tokens
are executable in [lib/app/theme/tokens.dart](lib/app/theme/tokens.dart).

**The signature element is the utterance strip** — time-proportional blocks of speech, coloured by
speaker, silence drawn to scale. It is the app's whole boldness budget, spent in one place. Not a
waveform: a waveform encodes amplitude, and nobody reading a conversation back cares how loud it
was. The strip encodes structure, which is the question people actually have.

Two palette rules that are bugs when broken:

**Hue is reserved; interaction is luminance.** There is no accent colour. The primary action is
`bright` — the highest-contrast thing against the page. Every hue on screen therefore means
something is true about the machine or about who is talking. If you want something to look
important, spend luminance, not hue.

**Chroma encodes category.** State colours are saturated, speaker colours are muted, so a person
is never mistaken for a warning.

| Token | Means | Never |
|---|---|---|
| `live` | The microphone is open, right now | Anything else, ever |
| `warn` | Approaching a limit — memory, storage, clipping | Mildly interesting |
| `alert` | This failed, or this destroys something | Emphasis |
| `bright` | The one primary action on this screen | More than one per screen |

State is never communicated by colour alone — every state colour is accompanied by a word.

Depth is **surface tint steps** (`void` → `panel` → `ridge`), no shadows outside modal sheets.
Rules are rare and functional: a separator that appears between all things says nothing about any
of them. Type is **JetBrains Mono** for machine readings and small labels only, and
**Instrument Sans** for headings, titles, names, transcript body and controls. Both are variable and default to `wght 400`,
so every style must declare its axes — see the note in `00-system.md` §5 about what happens when
it does not.

## Where things are

```
docs/decisions.md            every decision, why, and what it costs to reverse — read this first
docs/design/00-system.md     the audit, the language, palette, type, depth, motion, states
docs/eng/01-toolchain.md     SDK constraint, codegen matrix, platform config
docs/eng/02-architecture.md  layers, lib/ tree, isolate topology
docs/eng/03-ml-stack.md      sherpa_onnx, LiteRT-LM, llama.cpp (embedder), models, device gating
docs/eng/04-audio-capture.md record config, background, interruptions, chunking
docs/eng/05-data-layer.md    drift schema, FTS5, agent tool backing, migrations
docs/eng/06-ported-logic.md  full algorithm specs for everything carried over from Swift
docs/eng/07-testing.md       test strategy + per-phase device gates
docs/eng/08-roadmap.md       phases and what "done" means for each
docs/eng/09-risks.md         ranked risks and their mitigations
docs/eng/10-import-export.md audio import (picker, share sheet) and audio export
docs/eng/11-semantic-search.md  search by meaning for Ask: the proposal (EmbeddingGemma)
docs/eng/11-semantic-search-plan.md  its plan, the decisions (§0.8–0.10) and the measured results (§7)
docs/eng/12-native-asr-runtime.md  ASR memory: arena off for Qwen3-ASR (M16); NPU spike no-go
docs/eng/12-native-asr-runtime-plan.md  its plan, and the measured results (§7)
docs/eng/13-capture-quality-plan.md  playback, capture without voice processing, spoken language
docs/eng/14-retranscribe-plan.md  transcribe again: the in-memory swap, speakers carried by time
docs/eng/15-speaker-models-plan.md  speaker models measured, voices across models, Re-detect
docs/eng/16-litert-lm-plan.md  the language model on LiteRT-LM: plan, outcomes (§5), what is owed (§6)
```

## Conventions

- **Feature-first** under `lib/features/<feature>/`, with shared infrastructure in `lib/core/`.
  Business logic goes in plain testable Dart classes; Riverpod notifiers are the wiring layer.
- **No business logic in widgets.** No `Future`s fired without a failure path. No force-unwraps
  (`!`) on nullable values in production paths.
- **Isolate-facing code must be location-agnostic** — no Riverpod reads, no `BuildContext`,
  communicate only over ports. This is what keeps the Android foreground-service fallback
  (docs/eng/04) a wiring change rather than a rewrite.
- **Never commit user data.** No recordings, transcripts, model files, or `.sqlite` files. Test
  fixtures use invented names.
- **Model files never go in git.** They are downloaded at runtime and verified by size + SHA-256.
