# Roadmap

Six phases. Each has a definition of done that is a **gate**, not a feeling — most of them are
measurements on a physical device.

**Where a phase actually stands is [07-testing.md §8](07-testing.md#8-measured-results)**, not here.
This file is the plan; the ledger there is the record, and it distinguishes a gate that passed from
one that has not been run. They are not the same thing, and code being written is neither.

Effort figures are relative to Phase 1, not calendar estimates.

---

## Phase 0 — Toolchain gate · effort 0.2

Make the project build with the real dependency set before writing a line of feature code.

- `pubspec.yaml` at `sdk: ^3.12.0` with the full dependency set
  ([01-toolchain.md §3](01-toolchain.md#3-pubspecyaml)).
- Strict `analysis_options.yaml`, `build.yaml` with the fts5 module.
- Android `minSdk 26` (30 since 2026-12-25, decision T7), `abiFilters`, manifest permissions and the foreground-service declaration.
- iOS `Info.plist` keys and `Runner.entitlements`, wired into the Xcode target.
- `lib/app/theme/tokens.dart` + `theme.dart` — the design system in executable form.
- `git init`, first commit.

**Done when:** a trivial drift database generates cleanly, `flutter analyze` is silent, and both
release builds succeed.

**Do not proceed until `build_runner` is green.** Everything downstream assumes codegen works, and
the analyzer conflict in [01-toolchain.md §2](01-toolchain.md#2-the-conventional-codegen-stack-does-not-co-resolve)
means "it'll probably be fine" is not available.

---

## Phase 1 — Walking skeleton · effort 1.0

The narrowest possible path through the two hardest integrations, on real hardware, in week one.

Press record → `record` pcm16 stream → resample → 30-second WAV chunks on disk → `sherpa_onnx`
offline SenseVoice in a spawned ASR isolate → segments into drift → a plain list showing the
transcript.

Deliberately absent: VAD, the LLM, the streaming preview, background recording, the model catalog
(hardcode one URL), and the design system beyond raw tokens.

**Why this shape:** it proves `sherpa_onnx` FFI inside an isolate and drift on build hooks — the two
things most likely to not work — before anything is built on top of them. If either fails, it fails
in week one when the plan can still change.

**Gate:** record 60 s of speech on a mid-range Android and a 6 GB iPhone; segments land with
plausible timestamps; **RTF ≤ 0.25 on both**. Physical devices only.

---

## Phase 2 — Capture that survives reality · effort 1.2

The difference between a demo and a recorder people trust with a meeting.

- Silero VAD segmentation; streaming preview tier + the `overlap_dedup` port.
- Android foreground service, iOS background audio, lock-screen surfaces.
- Interruption handling with explicit gap markers; the never-auto-resume rule.
- `onConfigChanged` handling and the unconditional resampler.
- Model catalog, resumable downloader, two-tier verifier.
- Pause/resume, recording states, failure recovery.
- **The design system lands here** — Minutes and Recording screens built properly from
  [design/00-system.md](../design/00-system.md), including their state matrices.

**Gates:** screen lock for 10 minutes · phone call mid-recording · both of those on a Xiaomi or
OnePlus · Bluetooth connect mid-session engaging the resampler. Details in
[07-testing.md §3](07-testing.md#3-device-gates).

The aggressive-OEM gate is the one that decides whether the no-op-TaskHandler architecture holds.
Run it here, not later, while the fallback is still a wiring change.

---

## Phase 3 — Cleanup and the local LLM · effort 2.0

- `llama_cpp_dart` integration behind `LlmProvider`.
- `QwenToolCallParser` **with its full test corpus** — written before anything depends on it.
- ChatML adapter, cleanup prompt, few-shots, corrections table, `<think>` stripping.
- The prefill session.
- `InferenceScheduler` and memory gating; `memory_probe` platform channel.
- **Incremental cleanup per VAD segment** — not a post-pass. This is a design constraint, not an
  optimization; see risk 4.
- Speaker embeddings and the identity resolver ride along here, since they share the ASR isolate.
- Minute detail screen.

**Gates:** the prefill A/B must show a material win, or the feature is deleted rather than carried.
No jetsam on a 6 GB iPhone with both models exercised in sequence.

**Superseded in part, 2026-12-25.** The first four bullets describe llama.cpp. The local language model
now runs on LiteRT-LM (see *The runtime change* below), and the tool-call parser, the ChatML adapter and
the prefill session are deleted, with the A/B that was to judge the last one. Cleanup runs after the
recording and is off by default (M13), so the incremental design is not what ships.

---

## Phase 4 — Archive and agent · effort 2.0

- FTS5 tables, triggers, and typed queries.
- All five tools, in-process, with the grep output contract reproduced exactly.
- `PathSandbox` over the virtual namespace.
- The 15-iteration agent loop with the synthesis fallback.
- Ask screen: streaming answers, collapsed tool cards, citations that jump to a timestamp.
- Anthropic opt-in tier with secure key storage.

**Build the eval harness first** ([07-testing.md §4](07-testing.md#4-the-agent-eval-harness--built-before-the-agent)).
Forty stratified questions and a programmatic grader. The result decides whether the local tier gets
the full loop or a single-shot degradation — and it is much cheaper to learn that before the UI is
built around a loop.

Ship the local agent gated at ≥6 GB RAM.

**Status: built, not yet measured.** All of the above is written, tested and committed. Two things
changed while building it, both recorded in [07-testing.md §4](07-testing.md#4-the-agent-eval-harness--built-before-the-agent):

- **Malformed-call rate is no longer the deciding metric.** `llama_cpp_dart` exposes GBNF grammars
  with lazy trigger patterns, so a grammar armed on `<tool_call>` makes malformed JSON structurally
  impossible. The gate moved to what a grammar cannot fix — right tool, sensible arguments, an
  answer that is both correct and cited.
- **There are two RAG baselines, not one.** Measured paraphrase recall is 13% for a naive query, so
  a baseline that issues one loses that stratum by construction and the loop would beat something
  nobody would ship. The steelman spends one LLM call rewriting the query first. If it matches the
  loop, ship it: one inference instead of fifteen, and nothing to hold together.

**Since then:** the steelman ships as local Ask (M11, October 2026), without the device run that was to
decide it. The grammar and the local half of the loop were deleted on 2026-12-25 (M24). The loop runs on
the Anthropic tier.

---

## Phase 5 — Index and polish · effort 1.0

- Auto-generated people / projects / topics entries with aliases and backlinks.
- The alias-merge confirmation flow (suggestions, never silent merges).
- Markdown export.
- Offline diarization as an upgrade for multi-speaker meetings.
- Platform-AI tier (Apple Foundation Models / Gemini Nano) for short-note cleanup on capable devices.
- Full accessibility pass and the pre-submission checklist.

**Status: built, not yet measured.** All six bullets are written, tested and committed — schema v5,
the indexer, the INDEX destination (since G15 a page of the Archive) and its merge flow, Markdown export, offline diarization, the
platform-AI tier. What the ledger says about Phases 3 and 4 applies here unchanged: none of this
phase's device gates have been run, and by the rule at the top of this file that means Phase 5 is
**not done**.

Four things changed while building it, all recorded in
[07-testing.md §8](07-testing.md#8-measured-results):

- **The accessibility gate is now half automated.** Every screen has 1.5× and 2.0× variants, the
  contrast audit is a test rather than a spreadsheet, and reduced motion renders. The manual
  VoiceOver/TalkBack pass is what remains, and it is the half that actually gates a release.
- **`--target-platform android-arm64` does not produce an arm64-only APK.** It restricts Flutter's
  own libraries and not a plugin AAR's `jniLibs`, so `libonnxruntime.so` still ships for three ABIs.
  Same shape as the `abiFilters` finding, and worth knowing before anyone reaches for it as the fix.
  The app bundle is the shipping artifact.
- **The iOS minimum moved 15.0 → 16.0**, forced by `flutter_gemma`'s own floor rather than by
  anything Apple Foundation Models needs — it wants iOS 26 regardless.
- **Two demand-gated bullets were built ahead of their demand.** `docs/decisions.md` files offline
  diarization under "revisit when multi-speaker meetings are the complaint" and the platform-AI tier
  under "worth adding once the local tier is solid". Both are off by default and degrade to the
  local path, but the local tier is still unmeasured and that ordering has not changed.
  *(2026-12-25: the platform-AI tier is removed, M25.)*

Since 2026-12-28 the Index also catches up with older recordings by itself while the app is open (G21). What that
costs in heat and battery is one of the gates that have not been run.

---

## The runtime change — LiteRT-LM · December 2026

Not a phase of the original plan. The local language model was too slow on the S23, and the runtime was
the reason. Plan, reasoning and results: [16-litert-lm-plan.md](16-litert-lm-plan.md).

- Built: LiteRT-LM behind the same provider seam; a catalog of three models with their footprints; the
  platform-AI tier and local tool calling removed; Android cloud backup off.
- Decided against, by a rule fixed beforehand: moving search by meaning off llama.cpp (M27).
- Speech, alongside it: the default model garbled English and was replaced; which one is the default now
  depends on the language (M28).
- Open: the rest of the catalog refresh (step 8), speech models included.

**Status: built, measured through the app on the S23 on 2026-12-25.** On the GPU: load 15.1 s cold and
8.2 s warm, prefill 282 tok/s, decode 19.4 tok/s, 2.5 GB of which 1.9 GB is graphics memory. That is a
little below the spike's figures, and why has not been investigated. The rest is in plan §5.4. By the rule
at the top of this file it is **not done** until device gate A has run in full; what is still owed is in
plan §6.1. iOS was built on 2026-12-28 and wrote a summary on an iPad Pro (M1), tried by hand; its gate
has not been run (plan §6.2).

---

## Next

- **Forget this voice.** A named voice can be renamed and merged, but not deleted: its profile stays
  on the phone until the app's data is cleared. People should be able to remove one person's voice
  and keep the rest of the archive. Its lines keep their text and lose their name.

---

## Sequencing notes

**What the ordering protects.** Phases 1 and 2 answer "can this app exist on a phone at all"; 3 and
4 answer "is the on-device intelligence good enough". Both questions have a real chance of a
disappointing answer, and both are answered before the surface area gets large enough to make
changing course expensive.

**What can be parallelized.** Design work on later screens can run alongside Phase 2–3 engineering;
the ported pure algorithms in [06-ported-logic.md](06-ported-logic.md) can be written and tested at
any point, since they have no dependencies at all.

**What must not be deferred.** Migrations (Phase 0), the incremental shape of cleanup (Phase 3), and
isolate-location-agnostic capture code (Phase 1). Each is cheap now and a rewrite later.
