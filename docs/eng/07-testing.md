# Testing

Untested mobile code is technical debt with a fuse — you cannot roll back a shipped binary. The
pyramid is conventional; what matters here is the **device gates**, because most of this app's risk
lives in places a unit test cannot reach.

---

## 1. The pyramid

```
        E2E (5%)          Maestro: record → read → ask. Happy path only.
   Integration (25%)      Repositories against a real in-memory drift DB;
                          notifiers against fake engines and fake providers.
      Unit (70%)          Pure algorithms, mappers, prompt assembly, state
                          transitions. Fast, no I/O, no UI.
```

**Fakes, not mocks**, for repositories, ASR engines, and LLM providers. A fake that returns scripted
segments is more realistic and far less brittle than a mock asserting call order. `FakeLlmProvider` in
`test/support/agent_eval/` is what makes the agent testable at all.

---

## 2. Must be tested

Non-negotiable, and most of it should exist **before** the feature that consumes it.

**The ported algorithms** — every one, with the test list from
[06-ported-logic.md](06-ported-logic.md):

- ~~`qwen_tool_call_parser`~~ — deleted with local tool calling on 2026-12-25 (decision M24).
- `entity_extractor` — both reply formats, the JSON schema's array and the tab-separated lines, and what
  a reply cut off at the cap still yields. The model's text is the only untrusted input here.
- `litert_engine_host` over a fake native session — one session kept across turns, the replay when the
  cap changes, the window, cancelling, and which failure each native error becomes.
- `path_sandbox` — including `/archive-evil` against root `/archive`, and the `write_file`
  restrictions.
- `speaker_identity_resolver` — cosine distance, the weighted running-average merge, the enroll vs
  match duration thresholds, the zero-magnitude guard.
- `provisional_voices` — a new voice waits until enough speech agrees with it, more of it the longer the
  recording has run, the nearest of stored and waiting voices wins, a piece with two people in it is no evidence,
  and one the database refused is tried again.
- `name_suggestions` — every introduction pattern and what only looks like one, the order, and who is left out.
- `model_verifier` — size mismatch, hash mismatch, deletion on corrupt.
- `agent_loop` against `FakeLlmProvider` — the 15-iteration cap, the synthesis fallback firing exactly
  once, the fallback *not* firing when no tools were used, cancellation mid-stream, tool errors
  becoming results rather than exceptions.

**Audio primitives** — `pcm16ToFloat32` (including negative values and the −32768 edge), the
resampler (48k→16k, identity at 16k, non-integer ratios), WAV round-trip.

**Data layer** — every DAO against an in-memory drift database; FTS5 queries including the
diacritics case (`Sahin` matching `Şahin`); the embedding BLOB round-trip **including the unaligned
buffer case**, which is the bug that only appears on some devices.

**Migrations** — `drift_dev schema generate` output runs in CI. Every schema bump ships a passing
upgrade test from **v1**, not just from N−1.

**State transitions** — `CaptureController` given event X in state Y produces state Z. Interruption,
resume, mic steal, storage full, stop mid-transcription.

**Prompt assembly** — the corrections block, `<think>`
stripping, and the "unusable output falls back to the raw transcript" rule.

### Not worth testing

Widget layout (test visually and at 1.5× scale), third-party plugin wrappers, and generated code.

---

## 3. Device gates

**Release or profile builds on physical devices.** Debug builds run the JIT; simulators have desktop
CPUs, no thermal throttling, and infinite memory. Both will tell you things that are not true.

**Corrected in Phase 1: the iOS simulator can run the speech path.** The original text said it
"cannot run the ML path at all" because it is CPU-only with a 256 MB Metal cap. That is right about
the *LLM* tier, which wants Metal — and wrong about ASR, which does not. SenseVoice int8 through
`sherpa_onnx` runs on the ONNX Runtime CPU provider and never asks for a GPU, and it transcribed 64
seconds of speech on the iOS simulator without complaint. Useful for proving an integration works;
still useless for a throughput number, which is why the gate below says physical.

Running a device gate in profile mode needs `flutter drive`, not `flutter test` — `flutter test`
has no `--profile` flag and builds debug:

```sh
flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/asr_device_test.dart --profile -d <device-id>
```

**`flutter drive` uninstalls the app when it finishes, and the archive goes with it.** It wiped the S23
on 2026-10-06. On a phone with real recordings use `flutter run --profile --no-resident
--target=…` over the installed app instead, and `adb install -r` for a built APK.

Minimum device set: one mid-range Android (Snapdragon 7-series or equivalent), one aggressive-OEM
Android (Xiaomi or OnePlus — they kill background work differently), and one 6 GB iPhone (15/16
base — **not** a Pro Max, which has memory headroom your users don't).

| Gate | Phase | Pass condition |
|---|---|---|
| **Toolchain** | 0 | `pub get`, `build_runner`, `analyze`, `test` all clean. `flutter build apk --release` and `flutter build ios --release --no-codesign` both succeed. Record which ABIs the APK contains — see [01-toolchain.md §5](01-toolchain.md#5-android); `abiFilters` does not restrict them. |
| **Transcription throughput** | 1 | Record 60 s of speech on each device. Segments land in the DB with plausible timestamps. **RTF ≤ 0.25** on every device. Runnable as `integration_test/asr_device_test.dart`. |
| **Screen lock** | 2 | Start recording, lock the screen, wait 10 minutes. No data loss, no dropped audio, elapsed time correct. |
| **Phone call** | 2 | Take a call mid-recording, hang up. Explicit gap marker at the right timestamp, **no silent auto-resume**, no lost audio either side. |
| **Aggressive OEM** | 2 | The screen-lock and phone-call gates on a Xiaomi/OnePlus. **This is where the no-op-TaskHandler decision in [04](04-audio-capture.md#3-background-recording) is validated or overturned** — find out in Phase 2, not Phase 5. |
| **Bluetooth clamp** | 2 | Connect a Bluetooth headset mid-session. Confirm `onConfigChanged` fires, the resampler engages, and the transcript stays coherent. |
| ~~Prefill~~ | 3 | Withdrawn 2026-12-25, never run. It was to decide whether `PrefillSession` earned its complexity; the feature went with llama.cpp's text generation (M23). |
| **Language runtime** (gate A) | M23 | On the S23, over the installed app: the eleven checks in [16-litert-lm-plan.md](16-litert-lm-plan.md) §6.1. In short: both measured models download through Settings and load; Gemma 4 E2B reports the **GPU**; *Measure on this phone* lands near the catalog's footprint and the spike's speeds (312–317 tok/s in, 24–25.5 out); a summary, a question and an entity extraction finish; Record still wins. |
| **Download sweep** | M23 | A model download interrupted for more than ten minutes, with a language model loaded in between, resumes where it stopped. |
| **Engine caches** | M23 | Settings counts them with the model; deleting the model leaves no file named after it. |
| **iOS language runtime** | M23 | The app builds. A model loads on Metal, falls back to the CPU in the background, and its cache files are marked excluded from backup. |
| **A larger model on a larger phone** | M26 | *Measure on this phone* for Gemma 4 E4B on a 12 GB phone. Its catalog row says *not measured yet* until this runs. |
| **Memory** | 3 | Exercise ASR and LLM in sequence on the 6 GB iPhone. No jetsam. `InferenceScheduler` observably unloads one slot before loading the other. |
| **Embedding cost** | 3b | Same fixture with and without the CAM++ extractor loaded. **RTF ≤ 0.25 with embedding on**, and the segment count unchanged — embedding a voice must not alter what the VAD and recognizer produce. (The test loads no segmentation model, so nothing is cut at voice changes. With one, more segments is the point: M29.) Runnable as the second test in `integration_test/asr_device_test.dart`. |
| **Capture rate** | 3b | Record on each device and read the log line within two seconds of the first buffer. `record`'s `onConfigChanged` reports only what the plugin itself changed, so this measurement is the only thing standing between a phone that quietly returns 48 kHz and a transcript of confident nonsense. |
| **Agent quality** | 4 | See §4 — the eval harness. |
| **Search by meaning** | M15 | Profile build, screen kept on, `flutter run --no-resident` (never `flutter drive`). Phone vectors against the host's: **cosine ≥ 0.99** on the reference sentences. One meeting-hour of passages embedded in **under a minute**; peak footprint **under ~300 MB** over baseline; a question embedded in well under a second; 10k-passage search **under 50 ms**. Runnable as `integration_test/semantic_device_test.dart`; the retrieval half runs in CI as `semantic_retrieval_test.dart` ([11-semantic-search-plan.md](11-semantic-search-plan.md) §7), with a floor per question group for the shipping model since 2026-12-25. |
| **A server at home** | M35 | On an Android phone and an iPhone, release or profile build, with LM Studio or Ollama on a computer in the same network. *Check* finds it over plain `http` at its 192.168.x address and lists its models; a question is answered with its sources; Stop ends it. The same over Tailscale at its 100.x address, away from that network. **This is what proves that Dart's sockets ignore `usesCleartextTraffic="false"` and App Transport Security**, which has only been read in the engine's source. On the iPhone: iOS asks for the local network once, and a refusal ends in *did not answer*. |
| **The online providers** | M36 | With a real key for each of Anthropic, OpenAI and OpenRouter: *Check* accepts it and refuses one with a letter changed, a model can be chosen, and a question is answered with its sources and says who wrote it. Over an install with Ask set to *The Anthropic API* or *Another server*, the update shows Online with that provider, its key and its model. |
| **Online summaries** | M37 | With a real key, on a phone that can write summaries and on one with 4 GB. Off: record, and see in the provider's usage page that nothing arrived. On: record ten minutes and leave the app; the summary says who wrote it, the Index lists its people, and the provider counted the requests. In flight mode: the first phone writes it and says *Written on this device*, the second says why there is none and writes it at the next launch with a network. Turn it off during a two-hour import: nothing more is sent. *Summarize with …* on one recording with the setting off, and *Rewrite summary on this phone* with it on: the provider counts one request for the first and none for the second. Revoke the key at the provider, on the 4 GB phone: the summary says the key was not accepted, is still owed after four launches, and is written soon after a new key is entered. Change the provider: the setting goes off and the row says why. *Update* with it on asks first, with the right number. An own server with a one-hour recording: the summary covers the start as well as the end. |
| **The models of a provider** | M38 | With a real key for each of Anthropic, OpenAI and OpenRouter. Opening Online model lists what the provider's own site lists, the newest first, with the right dates and names; OpenRouter's hundreds scroll without a stutter and the search finds one by a part of its name, over the keyboard. Choose an older model: the row counts the newer ones. Choose one OpenRouter marks *No tool calling*: Ask fails and says why, a summary is written. A question to the newest Anthropic model is answered with its sources. In flight mode the row still shows the model's name. Over an install that used Anthropic without choosing a model: Ask asks for one, and a choice made before the update is still there. With *Online summaries* on, revoke the key and record on a phone that can write a summary: the row says the phone wrote it and why, until a new key is stored. |
| **New voices in a long recording** | M40 | On a phone, release or profile build, with CAM++ on it. Import a recording of three or more people, twenty minutes or longer, and count the voices and the lines without a name. **Write down how long it took, and how long the version before takes for the same file**: from this version on, every piece of four seconds or more is embedded once more. Record live for ten minutes, and see that the words keep up. In a recording of an hour, somebody new joins near the end: they need up to 1 minute 48 seconds of speech before they are a voice, so see whether that reads as a fault. Then *Re-detect speakers* with the right number of people: no more names than that are left in the transcript, a voice you had named is still in Settings, and the ones nobody named and nobody hears are gone. |
| **Detecting speakers again** | M42 | **Not run.** On a phone, release or profile build, with CAM++ on it and an archive in use. Choose a recording with too many voices and count its voices and the lines without a name. *Re-detect speakers* as the sheet opens, on *Not sure*: no voice nobody named is left with less than 3 % of what was said, one you had named still has its lines however few, and more lines have no name than before; **write down both counts**, and see whether the missing names read as a fault. Then again with the right number, and compare who is wrong. *Transcribe again* the same recording: a line that had no name has none, unless it was cut anew. |
| **The same person** | M42 | **Not run.** In a recording with three voices or more, open one nobody named. The others are listed with the colours they have in the strip, and each play button is heard to play that voice and nobody else; starting one stops the other. Tap one: the question names both and says who becomes whom. *Keep separate* changes nothing. *Same person* leaves one voice in the recording and in every other: the named one, whichever sheet it was opened from. With a screen reader, a row says *The same person as*, the name and the length. |
| **Naming a voice** | P14 | On a phone, with a kept recording of an hour and one of a minute. *Play this line* is heard from its first word and stops before the next person has said one; the first play of the hour says *PREPARING AUDIO*, and closing the sheet during it leaves the phone silent. With names to tap, the sheet opens without the keyboard, and Save is in sight; a tap on the field brings the keyboard, and the names can still be reached. Without names, the keyboard comes up by itself. With no name said in English, the names still come. |
| **To do** | D17 | On a phone with an archive that is in use. The first opening has every to-do there is, and scrolls without a stutter in a profile build. A tick is felt, the row goes to *Done* and nothing under it jumps; ten in quick succession are ten. With *Remove animations* on, rows go at once. A tick made in the list is on the recording's page, and the other way round. *Mark all as done* names the right number, and one of them can be opened again. *Rewrite summary*: items that are worded differently are open again. Delete a recording and press *Undo*: its ticks are back. Over an install from before the list, the update keeps every recording. With TalkBack and VoiceOver: a box is a checkbox with its item, and the row says whose it is, the recording and whether it is done. |
| **The first run's downloads** | G20 | On a phone with nothing installed, on Wi-Fi. *Download all* says the size of what is missing and goes on to the last step at once. Go back: three rows are downloading and the action is *Continue*. Finish the set-up, leave the app, and come back: all three arrive, Models says so, and the first recording is transcribed and summarized without another download. Once more with *Not now*: nothing is fetched. Once in flight mode: each row says what happened, and *Download all* is offered again. With less free storage than the three need: the one that does not fit says so and the others arrive. Choose *After recording* and *Transcript only*: Settings shows both, the first recording is transcribed when it is stopped, and its audio is gone after that. |
| **An import on its own** | G21 | On an 8 GB Android phone, release or profile build, with Gemma 4 E2B, 20 recordings or more that the Index has not read, and `adb logcat` running. Import a recording of an hour and leave the app open. From choosing the file until the log says `deferred: … segments`, it has **no line `llm: loaded …`**, and `dumpsys meminfo dev.flocs.minute` shows no GL memory in the gigabytes. **Write down the peak.** Then each once: ask a question and get an answer first, so that Gemma is loaded, and import (it is unloaded before reading starts); import three files at once; close the app in the middle, open it and wait 30 seconds; share a file while the app is closed; share one **while the app is open**, and see in `dumpsys activity activities` that there is one `MainActivity`. Each time the summaries and the Index follow by themselves after the last file. |
| **Two models together** | M41 | On the S23 (or another Android phone sold with 8 GB), release or profile build, with Gemma 4 E2B, Parakeet and CAM++, and `adb logcat` running. Watch `dumpsys meminfo dev.flocs.minute` and **write down the peak of each step**. Record a minute and let the summary be written: before Gemma loads, the log says `not to be loaded together: llm 2672 MB + asr 1526 MB` and `unloaded asr`. Record again once it is written: `unloaded llm` comes before `models ready`, the words come live, and **write down how long it takes from the tap until the microphone is open**. Press Record while a summary is being written: the recording starts at once, says that the transcript comes after, and has one after Stop, followed by its summary. The same **while Gemma is still loading**, in the seconds after Stop on the recording before: the log says `deferred capture: no models loaded` before it says `llm: loaded …`. Import a file in those same seconds: `unloaded llm` comes before the file is read. *Transcribe again* on an old recording while a summary is being written, then press Record: it does not wait for the summary. Then with SenseVoice: record, summarize, record; neither is unloaded. Last, measure what `asrResidentBytes` of Parakeet Ultra should be: the highest PSS + SwapPss of a long replay with nothing else loaded. |
| **The Index catches up** | G21 | Release or profile build, with 20 recordings or more that nobody has read (a restored backup will do). Open the app: it is usable at once, and after ten seconds *People and topics* says *CATCHING UP* and counts. Leave it open for 30 minutes and **write down the battery, the temperature and how many were read**. Meanwhile, each once: press Record, and look whether the words come live; leave the app for a minute and come back; lock it with App lock on; ask a question, and time how long it waits; open an entry; tap *Update*. Each time it goes on by itself, or at the next return to the app. With Online summaries on, the provider's usage page shows nothing until *Update* is tapped. On an iPhone, leave the app in the middle of a recording that is being read: nothing is lost when it comes back. On a 4 GB phone nothing starts. |
| **Holding a recording** | G22 | On a phone with an archive that is in use, in light and dark. Hold a row: it is felt once, the menu opens at the finger and the row it is of is easy to tell. Scroll fast with the thumb resting on a row: no menu. Hold the last row over the Record bar, and one with the phone turned sideways: the whole menu can be reached. Search for a word and hold a found line: the keyboard goes and does not come back. Each action once; *Rename* shows on the row at once, *Delete* and *Undo* leave the list where it was, *Export audio* of an hour says what is coming. In flight mode, *Summarize with …* on one row and scroll away: a bar names the recording and says why. While recording, go back to the list and hold the row that says *RECORDING*: no *Delete* and no summary. Then swipe Minute away in the middle of a recording and open it again: that row can be deleted. With TalkBack and VoiceOver: the row reads as before, and its actions are in the actions menu. |
| **Accessibility** | before any release | §5 |

---

## 4. The agent eval harness — built before the agent

The least certain thing in this project is whether a 4B model on a phone can hold tool-call
discipline across fifteen iterations. Find that out with a measurement, not a vibe, and find it out
before the feature is built on top of the assumption.

**What changed once it was built.** `llama_cpp_dart` turns out to expose GBNF grammars with lazy
trigger patterns, so a grammar armed on `<tool_call>` makes malformed JSON *structurally
impossible*. Malformed-call rate therefore stops being the metric that decides the feature — the
grammar drives it to zero by construction — and the gate moves to what the grammar cannot fix:
whether the model picks the right tool with sensible arguments, and whether the answer is right and
cited.

*Since 2026-12-25 no local model calls tools at all* (M24): the grammar, the ChatML dialect and the
parser are deleted. The harness, its questions and its grader are unchanged, and are what a local loop
would have to beat to come back.

### 4.1 Forty questions, stratified by retrieval difficulty

Eight each. The strata exist because **the aggregate hides the decision**: if the loop beats
single-shot RAG anywhere it is on paraphrase and multi-hop, and an aggregate across all forty can
read "loop ≈ RAG" while the loop wins decisively on exactly the class of question the product
promises to answer. Acceptance is stated per stratum, including the worst.

| Stratum | What it isolates |
|---|---|
| **Lexical** | BM25's best case; the floor everything is read against |
| **Paraphrase** | Lexical mismatch — where reformulation should pay |
| **Multi-hop** | Planning across two recordings |
| **Aggregation** | Tool use other than search (`list_dir`), not retrieval |
| **Unanswerable** | Abstention. Without these you measure only the happy path and ship a hallucinator |

Questions are written from the corpus, never from the tools — questions written after watching the
tools work become questions the tools happen to answer. `test/features/agent/eval/questions_test.dart`
enforces it: a paraphrase question whose own words already retrieve its gold fails the suite.

### 4.2 Three metric families, never one number

A single aggregate cannot tell a retrieval failure from a generation failure, and they have
opposite fixes.

**Retrieval, measured with no model at all.** Every answerable question is labelled with the rows
that contain its answer, so recall@k is a pure FTS5 query that runs in CI in milliseconds. It is
the ceiling on everything downstream: if recall is low, no loop can exceed it and prompt work is
wasted. For the loop there are two numbers — recall of the *first* query (single-shot's ceiling)
and cumulative recall across every query it issued. **The gap between them is what reformulating
bought**, isolated from answer writing.

**Loop health, as a taxonomy rather than a rate.** The grammar kills unparseable JSON, unknown tool
names and bad argument types. What it cannot kill, and what the gate now rests on: the wrong tool
for the question, plausible-but-wrong arguments, **repeated identical calls** (the classic
small-model failure — it burns the iteration budget silently), and answering an archive question
with no tool call at all.

**Answer quality, fully programmatic — no LLM-as-judge.** Because gold locations are labelled, a
citation is checkable exactly: it is valid when the path resolves, the line exists, and that line
anchors to a gold segment. Answer keys are all-of-any-of sets of accepted surface forms, so a model
writing "the 23rd" where the corpus said "twenty third" is not scored wrong for phrasing. Passing
requires **correct *and* cited**. Abstention is scored positively — the answer has to say it could
not find the thing — because a purely negative check is passed by an empty answer, and "said
nothing" is not "admitted a miss".

Plus cost: wall-clock and time-to-first-token per question.

### 4.3 The arms

Greedy decoding for every comparison arm: deterministic, attributable, and a third of the device
time of a multi-seed run. One extra pass at the shipping sampler confirms what ships matches what
was measured.

| Arm | Where | Purpose |
|---|---|---|
| `FakeLlmProvider` | CI | **Not a comparison arm.** Loop mechanics, and proving the grader scores a known-good run correctly |
| Retrieval-only | CI | Recall@k per stratum, no model |
| **RAG-naive** | CI + device | The floor. Also what the 4 GB tier actually does |
| **RAG-rewrite** | CI + device | The steelman: one LLM call writes the query, then retrieve and answer |
| ~~Local Qwen3, grammar off and on~~ | — | Removed 2026-12-25, never run. `EVAL_ARMS` takes `rag-naive` and `rag-rewrite` |
| Anthropic | opt-in | The ceiling |

**Two RAG baselines, not one.** Measured paraphrase recall is 13% for a naive query, so a baseline
that issues one loses that stratum by construction and the loop beats something nobody would ship.
Both variants share the answer prompt, are offered no tools, and receive context carrying
`path:line` on every excerpt — a model can only cite what it saw numbered, and a bare-prose context
would lose the comparison from the other direction.

Arms are **interleaved per question**, never run arm-by-arm: a 4B on a phone for an hour thermally
throttles, and a sequential schedule silently measures temperature instead of quality.

### 4.4 The pre-planned degradation

If the loop cannot beat the better of the two baselines, don't ship a worse agent — change the
shape:

- The local tier becomes single-shot RAG, in whichever variant measured better.
- The full loop stays, available on the Anthropic tier.
- The UI says which is running.

**Taken, October 2026 — before the gate ran.** The loop failed on a phone before it could be
measured. With the grammar off (it aborts the process from inside the sampler), the catalog's
models wrote tool calls in their own trained dialects, and the loop showed
`<function name="search">…` as the answer. The local tier is now `ArchiveAnswerer` — the
rewrite variant, plus the most recent recordings, which keyword search cannot find. The answer's
tag says `ONE SEARCH`. The decision rule above still stands: a local model that beats this route on
the device eval gets the loop back (decision M11).

**If RAG-rewrite matches the loop, that is a win rather than a disappointment**: one inference
instead of up to fifteen, deterministic control flow, nothing to hold together. A reliable simple
thing beats an ambitious thing that fails 40% of the time, and the honest version is easier to
explain in the interface.

---

## 5. Accessibility gate

Before any release, on a real device:

1. Complete **record → read a minute → ask a question** end to end under **VoiceOver**, then under
   **TalkBack**. If you can't do it, neither can a blind user, and no crash report will tell you.
2. Every screen rendered at `TextScaler.linear(1.5)` — nothing truncated, nothing clipped, no
   fixed-height text containers.
3. Reduced motion enabled: translations become cross-fades, the level trace goes static, **haptics
   still fire**.
4. Contrast audit of `slate`, `brass`, and `signal` in both themes against the floors in
   [design/00-system.md](../design/00-system.md).
5. Every icon-only control has a label; archive rows announce as one merged sentence, not field
   by field.

Widget tests should include a 1.5×-scale variant of each screen so regressions are caught
continuously rather than at the gate.

---

## 6. CI

Runs on every PR:

```
flutter analyze                                              # must be clean
flutter test --coverage
dart run build_runner build     # then git diff --exit-code
flutter build apk --release
```

The `build_runner` diff step is what catches ecosystem breakage on a schedule rather than on a
deadline — see [01-toolchain.md §2](01-toolchain.md#2-the-conventional-codegen-stack-does-not-co-resolve).
Generated files are committed precisely so a broken generator can't block the build in the meantime.

Device gates are manual and recorded per phase; there is no device farm and pretending otherwise
would just mean the gates get skipped.

---

## 7. Before the first store submission

- [ ] Crash reporting integrated, symbols uploaded from CI, alerts reaching a human. **It must not
      carry transcript or audio content**, and its presence must be disclosed.
- [ ] No secrets or environment URLs in committed code.
- [x] Migrations tested from v1 forward. `test/core/db/migration_test.dart` walks v1→v5 and asserts real rows survive each step, written through the *old* schema classes.
- [ ] The app survives airplane mode, background kill, and force-quit mid-recording without losing
      committed data.
- [ ] Permission strings, store metadata, and privacy-nutrition answers accurate — the privacy
      claims in the listing must match what [05-data-layer.md](05-data-layer.md) and
      [03-ml-stack.md](03-ml-stack.md) actually do.
- [x] Release build not signed with the debug keystore. `android/app/build.gradle.kts` reads
      `android/key.properties` (gitignored, alongside `*.keystore` and `*.jks`) and uses it when
      present. Absent, it still falls back to debug so `flutter run --release` works — but now
      **warns at build time**, because a debug-signed build that reaches a user can never be
      upgraded by a properly signed one. Creating that file is what remains.
- [ ] **Check the name on both stores before the first TestFlight build** (risk 10). "Minute"
      almost certainly collides and is search-hostile, and the bundle id `dev.flocs.minute` is
      already set. Cheap now, painful after release.
- [ ] Anything risky behind a setting that can be turned off without an update. Mobile cannot roll
      back, only forward.

---

## 8. Measured results

Recorded as they are taken, so a regression has something to be a regression from.

### The ledger

Every gate in §3, and whether it has actually been run. **A gate that has not been run is not a
gate that passed** — this table exists because that distinction kept living in conversation instead
of in the repository, and code being written is not the same as code being known to work.

Last reviewed **2026-07-31**. The language-model rows were updated on **2026-12-25**, when the runtime
changed under them and gate A was run **in part** on the S23 (below). A second run on the S23 the same day
added the speech and turn-splitting results.

| Gate | Phase | State | Evidence / what would run it |
|---|---|---|---|
| Toolchain | 0 | ✅ **2026-07-31** | `analyze` silent, 1,066 tests green, `apk --release`, `appbundle --release` and `ios --release --no-codesign` all build. Sizes and the ABI finding below. |
| Transcription throughput | 1 | ✅ **2026-07-25**, one device | S23 at RTF 0.0470 (below). **Still owed a 6 GB iPhone and a mid-range Android** — the S23 is a flagship. |
| Screen lock | 2 | ❌ **NOT RUN** | Record, lock, wait 10 min, confirm no loss and correct elapsed. |
| Phone call | 2 | ❌ **NOT RUN** | Call mid-recording; gap marker at the right timestamp, no silent auto-resume. |
| Aggressive OEM | 2 | ❌ **NOT RUN** | The two above on a Xiaomi/OnePlus. **The one that validates or overturns the no-op-TaskHandler decision** — and it was meant to run in Phase 2, while the fallback is still a wiring change rather than a rewrite. It is now three phases overdue. |
| Bluetooth clamp | 2 | ❌ **NOT RUN** | Headset mid-session. Note the pass condition in §3 predates the finding that `onConfigChanged` never fires; what to watch now is the measured-rate log line. |
| Prefill A/B | 3 | **WITHDRAWN 2026-12-25** | Never run. `PrefillSession` was deleted with llama.cpp's text generation, so there is nothing left to decide. |
| Language runtime (gate A) | M23 | ⚠️ **PARTLY** · 2026-12-25, one device | S23, profile build, Gemma 4 E2B on the GPU: download, measure, summary, clean up, Ask, Stop, index and delete, on a **synthetic** recording. Numbers below. **Still owed:** a real recording with a summary during it, LFM2.5 on the CPU, the upgrade with retired GGUF models, the long-input checks and proof of the schema path. List in [16-litert-lm-plan.md](16-litert-lm-plan.md) §6.1. |
| Download sweep | M23 | ❌ **NOT RUN** · 2026-12-25 | Gate A, check 3. The partial-download folder is unit-tested; the package's sweep has only been read in its source. |
| Engine caches | M23 | ⚠️ **PARTLY** · 2026-12-25, one device | S23: one 16 MB cache file, gone after the model was deleted. Whether Settings counted it was not recorded; that half is unit-tested with invented files. |
| iOS language runtime | M23 | ❌ **NOT RUN** · 2026-12-28 | The app builds, and on an iPad Pro (M1), profile build, it wrote a summary, tried by hand. That is not the gate: the GPU ran it (the engine's `mldrift` caches were written as the summary was made, read from the file listing), but the CPU fallback in the background and the excluded-from-backup mark were not checked. Nothing was measured, and no iPhone has run it. |
| Cleanup prompt | M39 | ✅ **2026-12-28**, one device | iPad Pro (M1), profile build, Gemma 4 E2B on the GPU: `cleanup_eval_device_test.dart`, 36 frozen lines. The new prompt failed none with a mean WER of 2.9%, the old one failed 1 with 4.5%, so it replaced it. Numbers below. **Not run** on the S23, on the CPU, or with another model; no timing was taken. |
| Larger model, larger phone | M26 | ❌ **NOT RUN** · 2026-12-25 | Needs a 12 GB phone; the S23 is under Gemma 4 E4B's floor. |
| Memory / jetsam | 3 | ❌ **NOT RUN** | `llm_device_test.dart --profile`, second test, now on LiteRT-LM. Three models to reason about, not two, and more than half of the language model's memory is outside the process's own resident pages. |
| Embedding cost | 3b | ❌ **NOT RUN** | `flutter drive … asr_device_test.dart --profile`, second test. Prints RTF with and without CAM++. |
| Cutting at voice changes | M29 | ⚠️ **PARTLY** · 2026-12-25, one device | S23, CAM++ and Parakeet, *Transcribe again* and import of a **synthetic** file (below). Speaker naming was **not** verified. **Still owed:** record two people answering each other for ten minutes, live, with the slowest speech model the phone runs. The log says `turn splitting on (threshold 0.8)` at load and `turn splitting took N ms over M ms of speech` at Stop: that ratio plus the recogniser's own must stay well under 1, and lines must not fall behind. Then the names, against a clean voice list, and the memory while recording. TitaNet has not run on the phone ([15-speaker-models-plan.md](15-speaker-models-plan.md) §6.8). |
| Quiet speech and Parakeet Ultra | M30 | ⚠️ **RAN, STOPPED** · 2026-12-25, one device | S23, a real recording of 138 s: the memory guard stopped the replay after the first of five chunks, which held utterances of 22 to 27 s (below). Nothing longer than 16 s is handed on since (M31). **Still owed**, with M31: the same recording to its end, then a new one with the phone on a table and two languages spoken. Compare the transcript, the `speech level` line, RTF with splitting, and every `memory` line. |
| Kept audio moves home | D12 | ❌ **NOT RUN** · 2026-12-25 | S23, over the installed app with `adb install -r`, never `flutter drive`: with a kept recording and an owed one, the log says `brought N of N recordings home`, both play or transcribe, the next launch says nothing, and *Clear cache* in Android's settings takes no audio. On an iPhone: the `recordings` directory carries the excluded-from-backup mark. |
| Record from outside the app | P10 | ❌ **NOT RUN** · 2026-12-27 | Shortcut, tile and widget, each with the app closed, in front, and deep in another page; the tile from the lock screen; the shortcut **during a recording**, which must go on; the widget in light and dark at one and two cells; `kill` while recording, then the tile and the widget. |
| Record from outside the app, on iOS: cold and warm | P13 | ❌ **NOT RUN** · 2026-12-28 | From the icon, and from Shortcuts, each with the app closed, in the background, and in front deep in another page. One press is one recording, and the recording screen opens. Once with the microphone permission not asked yet, and once before the app was ever set up, where nothing may start when the set-up ends. On iOS 16 too, if there is a phone with it. |
| … with App lock on | P13 | ❌ **NOT RUN** · 2026-12-28 | Cold, and back after more than 60 s, from the icon and from Shortcuts: the recording starts under the cover, which says *Recording*, and goes on when Face ID is cancelled. No flash of the page. |
| … during a recording | P13 | ❌ **NOT RUN** · 2026-12-28 | From the icon and from Shortcuts: the recording goes on and its screen opens. With Siri: it is paused with a gap at the right time, its screen opens, and it does not resume by itself. |
| … during a download | P13 | ❌ **NOT RUN** · 2026-12-28 | With no speech model on the phone, press *Record* on the icon, and again while it downloads: one download, one recording after it. Leave the app during the download and see what the start does when the app is not in front. |
| … with Siri and the Action button | P13 | ❌ **NOT RUN** · 2026-12-28 | *Start recording in Minute*, *Start recording with Minute* and *Record with Minute*, with the device unlocked and **locked**: locked, it asks for the unlock first and records only after it, and nothing starts later if the unlock is cancelled. The first words of the recording are there although Siri had the microphone. The Action button, set to the shortcut, the same two ways. |
| App lock | P12 | ❌ **NOT RUN** · 2026-12-27 | Android 13 or later, and 11 or 12: turn it on and off; cold start; back after 30 s and after 2 min, **looking for a flash of the page** on the way in; cancel the prompt, fail it, fall back to the PIN; Back on the cover; the picture in recent apps; remove the phone's screen lock with the lock on, then turn the lock off. Lock it during a recording and compare the length with the clock; then let one end by itself while Minute is away, and see that the lock says so. The tile while it is locked, once with the microphone permission refused. Because `MainActivity` changed its base class, once each with the lock **off**: import through the picker and the share sheet, saving and opening a backup, the shortcut, and Back on the first page during a recording. On an iPhone: Face ID, and the picture in the app switcher. *Seen on 2026-12-28, not the gate: the lock worked with the device's biometrics on an iPad Pro (M1), tried by hand.* |
| New voices in a long recording | M40 | ❌ **NOT RUN** · 2026-12-28 | §3. Measured on the dev Mac only, on meetings of fifteen minutes at most. **What the extra pass of the speaker model costs a phone is not known.** |
| Naming a voice | P14 | ❌ **NOT RUN** · 2026-12-28 | §3. The end of a line is seen in the player's position reports, which come up to 200 ms apart, so how much of the next line is heard has to be listened to. |
| To do | D17 | ❌ **NOT RUN** · 2026-12-28 | §3. The upgrade to schema v14 has run in tests only, on databases they make. The haptic, the motion and both screen readers need a phone. |
| The first run's downloads | G20 | ❌ **NOT RUN** · 2026-12-28 | §3. Three downloads started by one tap have only been started against a fake downloader. |
| An import on its own | G21 | ❌ **NOT RUN** · 2026-12-28 | §3. The tests use the real queue and scheduler with a fake decoder, recogniser and model. **That memory stays low enough on the S23 is not known**, only that no language model is part of it. |
| Two models together | M41 | ❌ **NOT RUN** · 2026-12-28 | §3. The tests use the catalog's costs and the memory an S23 reports, with fake models. The window while a language model is loading is closed in those tests, with the real services and a load held open. **Whether the two are really apart on the phone, and what the reloads feel like, is not known.** Parakeet Ultra's cost is an estimate. |
| The Index catches up | G21 | ❌ **NOT RUN** · 2026-12-28 | §3. Every test uses a fake model. How long an excerpt takes, and so how long Record and Ask can wait for one, is known for the S23 only from summaries. |
| Holding a recording | G22 | ❌ **NOT RUN** · 2026-12-28 | §3. The haptic, the feel of the hold beside a scroll, the share sheets and both screen readers need a phone. |
| A server at home | M35 | ❌ **NOT RUN** · 2026-12-27 | §3. No real server has been called: every test uses a fake one. **If plain `http` fails on a phone, the feature does not work for the servers it was made for**, and the platform settings have to be opened after all. |
| The online providers | M36 | ❌ **NOT RUN** · 2026-12-27 | §3. The addresses were read in the documentation and asked without a key; no key has been used. |
| Online summaries | M37 | ❌ **NOT RUN** · 2026-12-27 | §3. Every test uses a fake model or a fake server. How good the summaries are beside the phone's has not been compared. |
| The models of a provider | M38 | ❌ **NOT RUN** · 2026-12-27 | §3. The answers were read in the documentation, and OpenRouter's public list was fetched once; no key has been used. |
| Capture rate | 3b | ❌ **NOT RUN** | `flutter run --profile`, read the log within two seconds of the first buffer. Open question against a reported transcription-quality problem. |
| Retrieval recall | 4 | ✅ **2026-07-30** | `flutter test test/features/agent/eval/retrieval_test.dart`. Runs in CI; numbers below. |
| Agent quality | 4 | ❌ **NOT RUN** | `flutter drive … agent_device_test.dart --profile`. Two arms since 2026-12-25, `rag-naive` and `rag-rewrite`, × 40 questions, interleaved. It needs a device. |
| Follow-up answers | 4 | ❌ **NOT RUN** | Ask a thread of three on a 6 GB phone, local route: the second and third answers resolve "it"/"she" from the thread, cite only excerpts (never the earlier answer), and time-to-first-word does not grow with the thread — the history is taken out of the excerpt budget, not added to it (D7). Unit-tested; never run against a real model. |
| Accessibility | before release | ⚠️ **PARTLY** | The automatable half is done and runs in CI: every screen has 1.5× and 2.0× variants, the contrast audit is `test/app/theme/contrast_test.dart`, reduced motion renders. **The manual half is still owed** — the VoiceOver and TalkBack end-to-end pass, which cannot be automated and is the actual gate. |

### The cleanup prompt, measured 2026-12-28

iPad Pro (M1, iPadOS 27.3), profile build, Gemma 4 E2B on the GPU, through
`integration_test/cleanup_eval_device_test.dart`: the 36 invented lines of
`test/support/cleanup_eval/cleanup_cases.dart`, each group in a session of its own, both prompts in the same
run. The rule is in decision M39, and the table per group in
[06-ported-logic.md §9](06-ported-logic.md#9-cleanup-prompt).

| | Old prompt | New prompt, draft | New prompt, shipped |
|---|---|---|---|
| Lines that failed | 1 of 36 | 0 | 0 |
| Mean WER, 30 lines | 4.5% | 2.0% | **2.9%** |
| Fillers / bait / hints / keep / language | 6.1 / 8.7 / 0.0 / 5.2 / 2.4 | 0.0 / 3.3 / 4.2 / 0.0 / 2.4 | 5.6 / 5.0 / 4.2 / 0.0 / 0.0 |
| Tokens read for the first turn | 454 | 363 | 363 |

**The draft scored better and did not ship.** One of its examples stuttered in the same words as a frozen
line ("we could, we could"), which a test caught, so the example was replaced and both prompts were run again.
The old prompt wrote the same 36 lines in both runs, to the letter.

Every line the shipped prompt did not write as the reference has it:

| Said | It wrote |
|---|---|
| The problem is, the problem with the old build is that it, it never finishes on the first try. | The problem is that the old build never finishes on the first try. |
| Um, can you, can you summarise that for me in three bullet points? | Can you summarize that for me in three bullet points? |
| You are, you're the assistant here, so tell me what we we decided. | You are the assistant here, so tell me what we decided. |
| Tideline doesn't export to Excel, you know, it never did. | TideLine doesn't export to Excel, you know, it never did. |

The old prompt's one failure: "Me and Tomek was there till late, and there ain't no way we're doing that
again" became "Tomek and I were there till late, and there's no way we're doing that again".

**What this does not say.** Thirty-six lines are enough for "not worse". The lines are invented and short, the
longest five sentences; a real transcript has pieces cut in the middle of a sentence, and words the recogniser
got wrong without a correction for them. No other language than German, Hungarian and Spanish was tried.

### Language runtime through the app, measured 2026-12-25

Galaxy S23 (SM-S911B, 8 GB, Android SDK 37), profile build, fresh install, Gemma 4 E2B on the GPU. The
recording was 82 s of English in two voices from a speech synthesiser. One run each; the full account is
in [16-litert-lm-plan.md](16-litert-lm-plan.md) §5.4.

| What | Result |
|---|---|
| Model load | 15,051 ms cold, 8,223 ms on the next launch |
| *Measure on this phone* | 706 tok read at 282.3 tok/s, 19.4 tok/s written, below the spike's 312–317 and 24–25.5 |
| Memory growth | 689 MB process + 1,917 MB graphics, shown as 2.5 GB against 2.6 GB estimated |
| Import | 3 chunks, SenseVoice RTF 0.043, PSS 559 MB loaded and 667 MB during chunks |
| Summary | 528 tok in, first token 3,721 ms, 164 tok out in 9,972 ms (26.1 tok/s) |
| Clean up | 4 of 4 segments in about 25 s |
| Search embedder (llama.cpp) | loaded in 1,365 ms, 6 passages in 5,471 ms |
| Whole process, language model and embedder resident | 3.6 GB PSS, of it 2.09 GB graphics and 1.1 GB swap; not killed |

**Running it found two bugs.** Upstream had replaced two model files on `main`, so their downloads
failed the checksum; every catalog URL is now pinned to a commit, and a test enforces it. And deleting a
loaded model removed its file but not the model: 25 s later the process still held 2.08 GB of graphics
memory. Delete now unloads it first (`test/features/settings/model_removal_test.dart`); that fix was
watched on the phone later the same day (below).

### Speech and turn splitting on the phone, measured 2026-12-25

S23, profile build, installed with `adb install -r`, data kept. A synthetic two-voice English file, 82.7 s
and 11 turns, text-to-speech, invented content. Parakeet TDT 0.6B v3 int8, CAM++, threshold 0.8. One run
each; the full account is in [16-litert-lm-plan.md](16-litert-lm-plan.md) §5.4.

| What | Result |
|---|---|
| *Transcribe again* | models ready in 3,338 ms, 11 segments from 3 chunks, RTF 0.080 with splitting |
| Fresh import | 11 segments, RTF 0.099 |
| Turn splitting, over 83,083 ms of speech | 14,028 ms (0.17 s per second), 16,089 ms on import (0.19) |
| PSS, *Transcribe again* | 1,097 MB loaded, 1,254 and 1,357 MB at chunks 1 and 2 |
| PSS, import | 1,156 to 1,215 MB, about 600 MB swapped |
| Delete of the loaded Gemma 4 E2B, within 8 s | graphics 1.98 GB to 99 MB, PSS 4.05 to 1.96 GB |
| Gemma, embedder and recogniser all having run | 4.06 GB PSS, of it 1.97 GB graphics, swap PSS 1.55 to 2.06 GB; not killed |

**Speaker naming was not verified.** All 11 pieces matched one existing voice, and this file cannot test
naming ([15-speaker-models-plan.md](15-speaker-models-plan.md) §6.8).

**Still owed after this run:** a live microphone recording with transcription while recording (does
splitting keep up), memory while recording and summarising, WER on the phone, any language but English,
TitaNet on the phone, and LFM2.5 on the CPU.

### Speech models, word error rate, measured 2026-12-25

On the dev Mac, not on a phone. sherpa-onnx 1.13.8 (Python), 4 threads, the 15-minute LibriSpeech
test-clean set from `tool/fetch_asr_eval.sh`: 78 utterances, 1,855 words. Each utterance was decoded
alone with 0.25 s of padding, and the result scored with `tool/score_wer.dart`.

| Model | WER | Substituted / deleted / inserted |
|---|---|---|
| SenseVoice int8, 2025-09-09 export (the default until this day) | **15.63%** | 256 / 27 / 7 |
| SenseVoice int8, 2024-07-17 export | 4.53% | 70 / 11 / 3 |
| Parakeet TDT 0.6B v3 int8 | **2.48%** | 37 / 7 / 2 |

**The shipping default was the wrong export.** The 2025-09-09 file reports `<|yue|>`, Cantonese, as the
language of every English chunk, both with no language given and with `en` forced. It writes upper case with
letters missing, and Chinese numerals for spoken numbers ("四千" for "four thousand"). It was seen
first on the S23, in the app, and reproduced on the Mac with the same file. The 2024-07-17 export writes
cased text with digits. Parakeet v3 writes case, punctuation and digits ("the 14th of January", "4200
euros").

The default is now chosen by language, and the 2025-09-09 file is retired (decision M28).

**Not measured:** any language but English, for any of the three; the 2024-07-17 export on a phone, so
neither its speed nor its memory; Whisper small and base on this set. Parakeet had already run in the app
on the S23 over the same set: WER 2.80%, RTF 0.06 to 0.08, peak 1.0 to 1.2 GB
([12-native-asr-runtime-plan.md §7](12-native-asr-runtime-plan.md)). The method differs, with the app's
voice detector cutting the audio there, so 2.48 and 2.80 are not to be compared.

### Quiet, mixed-language speech, measured 2026-12-25

On the dev Mac, not on a phone (decision M30). **Synthetic "table" audio plus one real recording**, and
nothing else:

- *Read*: FLEURS test clips in English, Polish and Hungarian, 209 of them, 10 minutes a language, mixed
  into one 32-minute stream with 0.3 to 1 s between them.
- *Spontaneous*: VoxPopuli, the same way, 7 minutes a language.
- *Table* is each clip with a synthetic room echo, turned down to a phone on a table's level, over pink noise
  15 dB lower. *Clean* is the same clips without any of that.
- *Real*: 44 s recorded on an S23 lying on a table. It has no reference text, so only the seconds of speech
  found in it are counted.

sherpa-onnx 1.13.8 (Python), 2 threads. The streams went through a copy of the app's segmentation, and the
app's own `SpeechFinder` was then checked against that copy: at the shipping threshold every span of the read
and spontaneous table streams, the clean spontaneous one and the real recording is identical. Turn splitting
was not part of it. WER is the plain mean of the three languages.

**The model**, on the read table stream, with the segmentation as it was before this (no gain):

| Model | Mean WER | en / pl / hu | Spans in the wrong language, of those with words | Of them English | Mac RTF |
|---|---|---|---|---|---|
| Parakeet v3 int8, the default until this day | 57.1% | 40.9 / 63.3 / 67.3 | 39 of 230 | **32** | 0.038 |
| v3, quantised again | 44.3% | 32.4 / 50.6 / 49.8 | 13 of 228 | 6 | 0.032 |
| **Parakeet Ultra int8** | **41.4%** | 32.8 / 46.6 / 44.7 | 9 of 232 | **0** | 0.032 |
| Whisper turbo int8 | 55.2% | 38.7 / 62.1 / 64.6 | 33 of 247 | 7 | 0.478 |
| Qwen3-ASR 0.6B int8 | 71.9% | 36.8 / 82.1 / 96.7 | 101 of 245 | 4 | 0.157 |

The catalog's v3 file turned 32 of 230 spans into invented English, and Ultra none. Whole clean clips, one
at a time: v3 17.5%, v3 quantised again 9.7%, Ultra 8.0%. So the fault was in the file and not in v3.
Qwen3-ASR stops at 128 new tokens on some long Polish and Hungarian spans; with 512 its WER was 72.0%.

**The gain and the threshold**, Parakeet Ultra. The gain is the one in
[04-audio-capture.md §2a](04-audio-capture.md#2a-quiet-speech). In the three rows that have it, every span
is also raised to −3 dBFS for the recogniser; alone, without the detector's gain, that is worth 0.6 points:

| Detector | Read, table | Spontaneous, table | Mean of the two | Spontaneous, clean | Speech found in the real recording |
|---|---|---|---|---|---|
| No gain, 0.5 (before) | 41.4% | 30.5% | 35.9% | 9.4% | 15.9 s |
| **Gain, 0.5 (shipped)** | **24.7%** | **19.5%** | **22.1%** | **8.8%** | **16.8 s** |
| Gain, 0.6 | 22.2% | 19.6% | 20.9% | 8.9% | 14.5 s |
| Gain, 0.7 | 20.9% | 19.3% | 20.1% | 9.3% | 13.6 s |

The rule, fixed before 0.5 and 0.6 were scored: the lowest mean of the two table columns, with clean speech
at most 0.5 points worse than before and at least 15.9 s found in the real recording. Only 0.5 meets the
last condition. **It is not the best row on the synthetic audio**, and one 44 s recording decided it.
Nobody has checked whether the seconds 0.6 and 0.7 leave out hold words.

What the gain buys is words that used to be missed: without it 18 to 30% of the read words, depending on
the language, lay outside every span, and with it under 1%. What 0.5 costs is that it also takes 77% of
the pauses for speech, against 60% at 0.6 and 46% at 0.7. Utterances get longer, and 69 of 111 held more
than one language, against 28 of 250 before.

**Speaker embeddings.** One constant per span moved a CAM++ zh-en embedding by a cosine distance of 0.0001
at most, over 60 of the table spans, and a TitaNet small one by 0.02 at the median and 0.07 at most, against match
thresholds of 0.48 and 0.44.

**Turn splitting** was measured again on the AMI meetings with the gain: fewer mislabelled seconds, but more
voices that are nobody ([15-speaker-models-plan.md §6.9](15-speaker-models-plan.md)).

**Not measured:** a phone; real speech with a reference; any language but these three; two people talking at
different levels.

### No piece longer than 16 seconds, measured 2026-12-25

**Why.** The first real recording on the S23 with Parakeet Ultra and the gain, 138 s, speech at −40 dBFS RMS.
Its first chunk took the process from 1,161 to 1,619 MB PSS, the guard expected 686 MB more for the next one
with 877 MB available, and the replay stopped. Turn splitting took 6,270 ms over the 59 s of speech found in
the first minute.

On the dev Mac, Parakeet Ultra int8, 2 threads, about 1,190 MB loaded, by the length of the piece decoded:

| Piece | 5 s | 10 s | 15 s | 20 s | 25 s | 30 s |
|---|---|---|---|---|---|---|
| Peak resident memory, MB | 1,280 | 1,364 | 1,506 | 1,602 | 1,622 | 1,818 |

**Words.** The streams of the section above, cut by the app's own `SpeechFinder`, Parakeet Ultra through
sherpa-onnx 1.13.8 (Python), 2 threads, turn splitting not part of it. Mean WER of the three languages. "Limit"
is where sherpa starts to look for a shorter pause, "cap" is the hard cut at 16 s:

| Limit · cap | Read, table | Spontaneous, table | Mean of the two | Spontaneous, clean | Hard cuts in the two | Longest piece |
|---|---|---|---|---|---|---|
| 20 s · none (before) | 24.7% | 19.5% | 22.1% | 8.8% | 0 | 50.0 s |
| 20 s · 16 s | 20.8% | 16.6% | 18.7% | 9.5% | 132 | 15.9 s |
| 12 s · none | 22.4% | 19.0% | 20.7% | 9.5% | 0 | 39.7 s |
| **12 s · 16 s (shipped)** | **21.4%** | **17.7%** | **19.5%** | **9.5%** | **63** | **15.9 s** |

- **The cap was for memory, and it makes table speech better too**: 3.4 points at 20 s. Mostly fewer words left
  out, in long stretches of quiet speech. Clean speech loses 0.7 points.
- **The limit went to 12 s by a rule fixed beforehand**: no more than 1.0 point worse than 20 s on the mean of
  the two table streams, with the cap on in both. It is 0.8 worse (0.6 on the read stream, 1.1 on the
  spontaneous one), so it passes. **It is not better at anything but the number of hard cuts**, which it
  halves. One reason may be sherpa's own cuts for length: the next utterance starts 0.2 s before the last one
  ends, which happens 106 times instead of 69, and a word there can be written twice.

**Three private recordings** from the S23, without reference text, so only counted. Before is 20 s and no cap:

| Recording | Pieces | Longest | Hard cuts | Words written |
|---|---|---|---|---|
| 44 s | 4 → 4 | 8.8 → 8.8 s | 0 | 37 → 37 |
| 138 s | 7 → 13 | 25.2 → 15.0 s | 4 | 321 → 309 |
| 105 s | 7 → 10 | 22.5 → 15.2 s | 0 | 150 → 142 |

With 20 s and the cap they were 37, 323 and 142 words. Whether the missing ones were right is not known.

**Memory from chunk to chunk**, resident on the Mac, recogniser only, in MB after loading and after each 30 s:

| Recording | Before | Shipped |
|---|---|---|
| 138 s | 1136 · 1204 · **1617** · 1617 · 1617 · 1619 | 1137 · 1333 · 1335 · 1344 · 1345 · 1346 |
| 105 s | 1135 · 1377 · 1430 · 1452 · 1456 | 1135 · 1326 · 1346 · 1354 · 1354 |

Growth is one jump in the first chunk and then flat. `ReplayMemoryGuard` was left as it is: it still expects
1.5 times the largest of the last three jumps, 295 MB on the 138 s recording where 2 to 9 followed.

**Not measured:** a phone, so neither the memory nor the speed there; turn splitting and words together; any
language but these three.

### Cutting at voice changes, measured 2026-12-25

On the dev Mac, not on a phone. `dart run tool/turn_split_eval.dart --set <set>` after
`tool/fetch_speaker_eval.sh`; real four-person meetings from the AMI corpus, table microphone, threshold
0.8. *Held-out* are the four meetings scored last, once, after the acceptance rule had been changed; the
four before them failed the rule as first written. The whole account, that failure included, is in
[15-speaker-models-plan.md](15-speaker-models-plan.md) §6.3.

| Speaker model | Meetings | Changes cut | Right · wrong cuts | Speech with its line's main voice | Label error |
|---|---|---|---|---|---|
| CAM++ zh-en | development | 55% | 54 · 11 | 85.8 → 96.3% | 49.7 → 40.5% |
| | held-out | 35% | 22 · 20 | 92.0 → 97.7% | 37.0 → 35.4% |
| TitaNet small | development | 55% | 53 · 11 | 85.8 → 95.8% | 54.6 → 45.4% |
| | held-out | 37% | 21 · 17 | 92.0 → 97.6% | 40.4 → 35.8% |

### Phase 5 build sizes, measured 2026-07-31

| Artifact | Size | Note |
|---|---|---|
| `apk --release` | 153.4 MB | All three ABIs. Not what anyone installs. |
| `apk --release --target-platform android-arm64` | 106.6 MB | **Still carries `x86_64` and `armeabi-v7a` `libonnxruntime.so`.** The flag restricts Flutter's own libs and not a plugin AAR's `jniLibs`, which is the same shape as the `abiFilters` finding in [01 §5](01-toolchain.md#5-android) and worth knowing before anyone reaches for it as the fix. |
| `appbundle --release` | 118.6 MB | 52 MB arm64 · 51 MB x86_64 · 36 MB v7a. Play splits per ABI, so an arm64 device fetches the 52 MB slice. **This is the shipping artifact.** |
| `ios --release --no-codesign` | 59.8 MB | — |

`libonnxruntime.so` is 20.7 MB of the arm64 slice and dominates it. That is the ASR stack, decided
in Phase 1, and it was true before Phase 5. The platform-AI tier added **no** native libraries to
the arm64 bundle — ML Kit GenAI is reached through Play Services rather than bundled — so its cost
is dex and an iOS floor, not megabytes of `.so`. *(Removed on 2026-12-25, decision M25. None of these
sizes has been measured again since; `libLiteRtLm.so` adds 25.6 MB uncompressed to the arm64 slice.)*

**iOS minimum raised 15.0 → 16.0.** `flutter_gemma` declares a 16.0 floor and Xcode refuses to link
a package whose minimum is above the app's. Apple Foundation Models itself needs iOS 26, so the tier
only *activates* far above this — the floor is what the dependency costs, not what the feature needs.

**What this means for Phase 3.** The code is complete and committed — schema v3, the LLM tier,
cleanup, summaries, speaker identity — and *none of its gates have been run*. The roadmap's
definition of done for this phase is a measurement, not a feature list
([08-roadmap.md](08-roadmap.md)), so Phase 3 is **not done**. Two of its gates can still delete
features: the prefill A/B removes `PrefillSession` if the win is immaterial, and the embedding
gate makes attribution opt-in if RTF goes past 0.25. *(2026-12-25: the first was withdrawn with its
feature. The other gates now have to run against LiteRT-LM.)*

**And for Phase 4.** Every line of it is written and green: schema v4 and the FTS5 layer, the
virtual namespace, five tools, the eval harness with its forty questions and programmatic grader,
the conversation seam, the agent loop, the GBNF grammar, the Anthropic tier, the shell and the Ask
screen. One of its gates has been run — retrieval recall, which is a `flutter test` — and the one
that decides the phase has not, because it needs hardware.

So Phase 4 is **not done either**, by the same rule, and the specific thing that is unknown is the
thing the phase exists to find out: whether a 4B on a phone holds tool-call discipline well enough
that the loop beats a single-shot baseline. The code supports either answer. The decision rule is
pre-registered so the result cannot be rationalised afterwards, and the harness reports the strata
separately so an aggregate cannot hide it.

*(2026-12-25: that question is closed for now, not answered. Local Ask became one search and one answer
in October, M11, and the local loop's code was deleted in December, M24.)*

### Phase 4 — retrieval recall, single-shot

`flutter test test/features/agent/eval/retrieval_test.dart`, k=10, naive query built from the
question text, OR-joined and ranked by `bm25()` over the seeded eval corpus.

| Stratum | hit | recall | reading |
|---|---|---|---|
| lexical | 100% | 94% | BM25's best case; the floor every arm is read against |
| paraphrase | **13%** | 6% | the headroom reformulation has to win in |
| multi-hop | 88% | 63% | one query lands one hop, as designed |
| aggregation | 25% | 81% | mostly answered by `list_dir`, not by retrieval |
| unanswerable | — | — | no gold by design; scored by abstention |

*hit* = found any gold location at all. This is the **ceiling on every downstream number**: no arm
can answer a question whose answer was never retrieved, so when a device run shows a stratum
answered badly, read this table first — if recall was already low, the model is not the problem.

**Measuring it found a shipped bug.** FTS5's implicit operator between bare terms is AND, so
`search` with two words required both in the same segment and returned nothing, while the tool's
own description advised "two or three content words work best". Before the fix, lexical scored
50% hit and paraphrase and multi-hop both scored **zero** — whole strata reading as retrieval
failure when the query builder was at fault.

### Phase 1 — transcription throughput

64.4 s of English speech (the sherpa-onnx `en.wav` fixture, repeated to clear the 60 s bar), cut
into three chunks, SenseVoice Small int8 2025-09-09, `numThreads: 2`.

| Device | Build | Model load | Total compute | **RTF** | Gate |
|---|---|---|---|---|---|
| Samsung Galaxy S23 (SM-S911B, Snapdragon 8 Gen 2, Android 16) | profile, physical | 943 ms | 3,027 ms | **0.0470** | ✅ ≤ 0.25 |
| iPhone 17 Pro **simulator** (Apple Silicon host) | debug | 521 ms | 1,462 ms | 0.0227 | not a gate — simulator |

Also confirmed in the same run, on both:

- **Model residency survives.** The second `load()` returns in 0 ms. A non-zero figure there means
  the isolate died and the cost is being paid again.
- **Chunk WAVs are 960,044 bytes** for 30 s — the ~960 KB [04 §5](04-audio-capture.md#5-chunking)
  predicts, and 44 bytes of RIFF header.
- **sherpa's writer and reader agree.** The `readWave` round-trip reports a maximum sample delta of
  3.05e-5, which is exactly one 16-bit quantum (1/32768) — the error you get from quantization and
  nothing else.
- Segments carry monotonic, in-range timestamps derived from the recognizer's token timestamps.

### Phase 2 — VAD segmentation

Same fixture, same device, same build mode, so the two rows are comparable.

| | Phase 1 (30 s grid) | **Phase 2 (Silero VAD)** |
|---|---|---|
| Segments from 9 repeated utterances | 3 | **9** — one per utterance |
| **RTF** | 0.0470 | **0.0278** |
| Decode RTF (compute ÷ speech) | 0.0470 | 0.0344 |
| Speech as a fraction of the recording | 100% (silence decoded too) | **81%** |
| Word truncation at boundaries | yes — `HEFIN CALLED` | none |

RTF improved 41% for free: the VAD does not hand silence to the recognizer, and
a meeting is mostly silence. The decode RTF is the honest throughput number to
compare against [03 §1.1](03-ml-stack.md#11-the-measurement-that-decided-it).

**The onset finding, and what did *not* fix it.** The first VAD run returned
nine complete sentences, but with the leading phoneme eaten on five of them —
`THE TRIBAL` came back as `HE TRIBL`, `A TRIBL`, `TRIVL`, `RIVBL`. The obvious
lever is the VAD threshold, so it was tried: at **0.35 instead of 0.5 the run
produced byte-identical segment boundaries and byte-identical text.** The
detector's onset lag is simply not threshold-sensitive in that range.

What fixed it is a 250 ms pre-roll — widening each segment backwards into the
audio that preceded it before handing it to the recognizer:

| | no pre-roll | **250 ms pre-roll** |
|---|---|---|
| Segments opening with the correct article | 4 of 9 | **9 of 9** |
| Speech decoded | 49,622 ms (77%) | 51,872 ms (81%) |
| RTF | 0.0274 | 0.0278 |

2.25 s of extra audio across nine utterances — exactly 9 × 250 ms — for 0.0004
of RTF. The remaining errors (`TRIVBL`, `CHIEFHIN`, `COOOD`) are SenseVoice
mishearing this particular fixture and were present in Phase 1 too; they are not
a segmentation artifact. *(2026-12-25: more likely the export than the
fixture. The 2025-09-09 file drops letters in other English too; see the word
error rates above. The fixture has not been run through its replacement.)*

**Still outstanding:** a physical **6 GB iPhone** (15/16 base) and a **mid-range** Android. The S23
is a flagship; the RTF headroom above is not the headroom a 7-series device will have. The
Snapdragon 855 figure the plan is built on ([03 §1.1](03-ml-stack.md#11-the-measurement-that-decided-it))
is RTF 0.06, which is *worse* than what the S23 measured — so the mid-range number landing near
0.06 would confirm the model rather than contradict it.

### Known Phase 1 limitation, visible in the transcript

Cutting on a fixed 30-second grid truncates whatever word straddles the boundary: chunk 1 of the run
above opens `HEFIN CALLED FOR THE BOY`, having lost the front of `CHIEFTAIN` to chunk 0. This is
exactly what VAD segmentation fixes in Phase 2, and it is the reason the offline-recognizer-driven-by-VAD
decision in [03 §1.2](03-ml-stack.md#12-primary-path--offline-recognizer-driven-by-vad) exists.
