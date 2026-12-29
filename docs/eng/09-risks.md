# Risks

Ranked by expected cost, which is roughly likelihood × how expensive the discovery is if it comes
late. Each has a mitigation that is a concrete action, not a hope.

---

## 1 · `llama_cpp_dart` bus factor and pre-1.0 churn

> **Much smaller since 2026-12-25.** Plan B below was taken: text generation runs on LiteRT-LM (M23).
> llama.cpp is left with the search embedder (M27), so a break here costs search by meaning, not
> summaries or answers, and one file, `embedding_runtime.dart`. The exact pin, the replaced AAR and the
> iOS release-URL exposure are unchanged. The risk that took its place is 11.

Single maintainer, ~300 stars, version `0.9.0-dev.12`. The README states the public API will likely
take one more breaking pass before 1.0. It is nonetheless the **only** real option for GGUF plus
KV-cache prefix reuse on Flutter mobile — `flutter_gemma` has neither.

**Mitigations**
- Pin the exact version. No caret.
- Every reference to the package lives behind `LlmProvider` — one file, `local_llama_provider.dart`.
  An API break is a day, not a month.
- ~~Vendor the release binaries into the repo.~~ Never actually done — the fetch script downloaded
  them per clone — and moot since dev.12 bundles them. Where that leaves the risk: **Android is
  safe**, because the AAR is inside the pub.dev archive, which is immutable. **iOS is not**: SwiftPM
  downloads the xcframework from the GitHub release URL in the package's `Package.swift`, so a
  deleted release breaks a clean iOS build (the checksum stops a *replaced* one). Same exposure as
  the script had; mirroring the zip is the fix if it ever matters.
- Keep `flutter_edge_ai` (was `flutter_gemma` 1.3.2) as a **tested** Plan B behind the same interface — not an aspiration, an
  actual implementation exercised in CI. Switching costs prefix caching and GGUF support, which is
  a real degradation, but it is survivable.

---

## 2 · The local agent may not be good enough at 4B

> **Settled by degrading, 2026-10 and 2026-12-25.** The pre-planned degradation below shipped as local
> Ask (M11), and the local loop's code was then removed (M24). What is left of the risk: nobody has scored
> how well Gemma 4 E2B or LFM2.5 writes that one answer.

Qwen3-4B-Q4 producing well-formed `<tool_call>` JSON across fifteen iterations over a 6,000-token
context, at roughly 10 tok/s with slow prefill, is the least certain claim in this plan. The parent
app had a desktop machine and a much larger model budget.

**Mitigations**
- **Build the eval harness before the agent** — 25 fixed questions, expected tool sequences, measured
  malformed-call rate ([07-testing.md §4](07-testing.md#4-the-agent-eval-harness--built-before-the-agent)).
- Keep the synthesis fallback from
  [06-ported-logic.md §2](06-ported-logic.md#2-agent-loop) — it exists exactly for weak models.
- Teach the model to prefer `search` (one BM25 call) over `grep`; fewer, simpler tool calls means
  fewer chances to malform one.
- **Pre-planned degradation:** local tier becomes single-shot RAG (retrieve → stuff → answer, no
  loop), full agent stays on the Anthropic tier, and the UI says which is running. Decide this from
  the harness numbers in Phase 4, before the Ask screen is built around a loop.

A reliable simple thing beats an ambitious thing that fails four times in ten.

---

## 3 · iOS jetsam

> **Numbers changed 2026-12-25.** The language models are now Gemma 4 E2B (672 MB in the process, about
> 2 GB outside it, S23) and LFM2.5 1.2B (600 + 750 MB, S23). Neither has been loaded on an iPhone, and
> the graphics share is not readable on iOS. The third mitigation below named models that are retired.

A speech model (~250 MB resident) plus Qwen3-4B-Q4 (~2.7 GB with q8_0 KV) co-resident will be killed
on a 6 GB iPhone even with the `increased-memory-limit` entitlement. A kill during a recording loses
the recording, which is the worst failure this app has.

**Mitigations**
- `InferenceScheduler` enforces one model slot at a time with explicit unload.
- Probe `os_proc_available_memory()` before every load and **refuse with a clear message** rather
  than attempting it. Refusing is a bad experience; being killed is a data-loss event.
- Default to Qwen3 1.7B; 4B is opt-in with a stated requirement.
- Chunks are already on disk, so a kill mid-recording loses at most the current 30 seconds — make
  sure that stays true as the pipeline grows.
- Test on a 6 GB iPhone 15/16 base. A Pro Max has headroom your users don't.

---

## 4 · Prefill latency, not decode, is the felt cost

> **Answered by the runtime, on one phone.** Gemma 4 E2B reads 312–317 tok/s on the S23's GPU against 42
> for llama.cpp (spike, 2026-12-24). On the CPU it reads 124, so a phone whose GPU refuses it still waits
> (risk 12). The first two mitigations below are gone from the code: cleanup runs after the recording and
> is off by default (M13).

A 6,000-token prefill on a 4B at mobile speeds is 20–60 seconds before the first token appears. The
prefill trick only hides the *static* system prefix; the transcript itself is dynamic and has to be
prefilled at generation time.

**Mitigations**
- **Clean per VAD segment as the recording proceeds.** By the time the user stops, everything but the
  last segment is already cleaned and already in the KV cache. This turns a 60-second wait into
  roughly three seconds.
- This is a **design constraint, not an optimization**: build the cleanup service incremental from
  the start. Retrofitting it onto a batch design is a rewrite.
- Summaries, which genuinely need the whole transcript, run as an explicit background job with
  visible progress — not something the user waits on.

---

## 5 · Codegen breakage on a moving beta channel

The analyzer constraint matrix is disjoint *today*
([01-toolchain.md §2](01-toolchain.md#2-the-conventional-codegen-stack-does-not-co-resolve)). A
Flutter beta bump can rearrange it, and the failure mode is "nothing builds".

**Mitigations**
- One generator family only: `drift_dev` + `json_serializable`.
- Pin `build_runner`, `drift_dev`, and `analyzer` exactly.
- Keep `sdk: ^3.12.0` so the project doesn't *require* beta.
- **Commit generated files** so a broken generator never blocks a build or a CI run.
- A CI job that regenerates and diffs — discover breakage on a schedule, not on a deadline.

---

## 6 · Android audio-format surprises

`record` 7 clamps to device capability. Bluetooth SCO routes, OEM quirks, and the
`voiceRecognition` source can hand back 48 kHz or apply AGC that ruins speaker embeddings. sherpa's
models are 16 kHz-only and produce *plausible garbage* rather than an error — the worst kind of
failure, because it looks like the model is bad.

**Mitigations**
- Always read `onConfigChanged`; always run the resampler, unconditionally.
- `autoGain: false`.
- Log the effective config on every `recordings` row so field reports are diagnosable without a
  repro.
- Test on at least one Samsung and one Xiaomi, with and without a Bluetooth headset.

---

## 7 · Speaker identity false merges

The 0.45 cosine threshold was tuned for a different embedder. CAM++ 192-dim on one second of
phone-mic audio in a room with background noise will merge people who shouldn't be merged, and the
error compounds — a bad merge poisons the running-average embedding.

**Mitigations**
- Re-tune the threshold for CAM++ during Phase 3; store it per-model in the catalog, not as a global.
- Require **≥2 s to enroll** a new speaker while keeping 1 s to match — creating a false identity is
  more expensive than failing to attribute a segment. Since M33 a new speaker also needs as much speech
  behind it as the model was measured to need (8 s for CAM++).
- Keep `speaker_samples` as an audit trail so the archive can be re-clustered offline when the
  threshold changes.
- **Treat auto-attribution as a suggestion in the UI**, always renameable, splittable, mergeable.
  Never present it as fact.

---

## 8 · Download weight and first-run drop-off

Binaries add ~18 MB to the install. Then the default configuration is 166 MB (speech) + 30 MB
(speaker) + 2 MB (VAD) + 1.1 GB (LLM). That is a lot to ask before the app has proven anything.

**Mitigations**
- **Progressive download tied to feature unlock**: speech model on first record, LLM only when the
  user first asks for a summary or an answer. Nobody downloads 1.1 GB to try a voice memo.
- Real sizes shown, always; declining is a supported path. The first run (G14, G20) offers the speech,
  summary and search models, in one tap that says how much it will fetch, and starts none by itself. *Not now*
  goes on without them. The speaker models come with speech there.
- The `Try without downloading` route through the platform recognizer, with its cloud warning.
- The two-tier verifier matters here: a corrupt 2.6 GB download that only fails when the engine opens it,
  after a ten-minute wait, is a user you have lost.

> **Sizes, 2026-12-25:** the language model is now 0.74 GB (6 GB phones) or 2.59 GB (8 GB phones), and it
> takes more once used (risk 13). LiteRT-LM's library adds 25.6 MB uncompressed to the arm64 install.
> The first speech download depends on the language (M28): 639 MiB for European languages, 228 MiB for
> Chinese, Japanese and Korean.

---

## 9 · Foreground-service isolate coupling

If the no-op-`TaskHandler` approach turns out to be throttled on some OEM ROM, the entire capture
pipeline has to move into the foreground-service isolate.

**Mitigations**
- `CaptureController` and the ASR isolate protocol are **isolate-location-agnostic from day one** —
  no Riverpod reads, no `BuildContext`, communication only over ports. Then the move is wiring, not
  a rewrite.
- Validate on a Xiaomi or OnePlus in **Phase 2**, while that is still true and while the fallback is
  still cheap.

---

## 10 · The name

"Minute" is a common word and almost certainly collides on both app stores, and it is
search-hostile.

**Mitigations**
- Check availability before any store presence exists — the bundle id `dev.flocs.minute` is already
  set, and changing it after a release is painful.
- The wordmark can stay *Minute* while the store listing carries a longer form.
- This is cheap to resolve now and expensive later; do it before the first TestFlight build.

---

*Risks 11 to 14 were added on 2026-12-25 with LiteRT-LM. They are not ranked against the ten above.*

## 11 · One vendor for the language engine

`flutter_edge_ai`, `flutter_edge_ai_litertlm` and `litertlm_dart` come from one maintainer. The native
library is not in the pub archive: a build hook downloads it from that project's GitHub releases, with a
pinned checksum. A deleted release breaks a clean build on **both** platforms. The checksum means a
*replaced* one also breaks the build rather than getting in.

**Mitigations**
- One file imports the package, `litert_engine_host.dart`, behind `LlmEngineHost`. The runtime under it is
  Google's and Apache-licensed, so another binding is possible.
- The pins are exact (`2.9.6`, `1.25.2`), so a bump is a deliberate edit to `pubspec.yaml`. A bump means
  re-reading the package's side effects: risks 13 and 14, and whether it has gained any network path.
- Mirroring the library archive is the fix if it ever matters. Not done.

---

## 12 · A GPU that refuses, or kills

Whether a model runs on a phone's GPU is not knowable from the model or the phone's name. Of three tried on
one S23, one ran, one was refused, and one took the process down during load. Every speed that justified
this runtime is a GPU number from that phone.

**Mitigations**
- A refusal falls back to the CPU inside the package, and *Measure on this phone* prints which one ran.
- The catalog states a backend per model: LFM2.5 asks for the CPU from the start.
- **A kill has no fallback.** The live memory check before a load is what stands against it, and the
  recording is safe because no language model loads while the recogniser is claimed (M17).
- A model that has been measured on no phone says so in Settings and is never suggested (M26).

---

## 13 · Storage the user did not agree to

LiteRT-LM writes caches beside the model: 788 MB for Gemma 4 E2B on the S23, on top of a 2.59 GB download.
The download screen states the download. The reference phone's storage is nearly full.

**Mitigations**
- Settings counts the caches with their model, and deleting the model deletes them.
- They are found by name: files directly in Application Support that begin with the model's file name. If a
  bump changes the naming, they become invisible again. Check on every bump.
- On iOS they are marked excluded from backup after a load. Built, and a model has been loaded on an iPad
  Pro (M1, 2026-12-28), but nobody has checked that the files carry the mark.
- **Open:** nothing warns before the first load, and what happens when the disk fills during it is not
  known.

---

## 14 · The engine's package tidies files it does not own

On Android, five seconds after it initialises, `flutter_edge_ai` (read at 2.9.5, unchanged in 2.9.6) deletes stale partial downloads lying
directly in Application Support that it does not recognise, and it reads the same downloader's stored
updates that `ModelTransfers` depends on. A paused 2.6 GB download would restart from zero, with no error
anywhere.

**Mitigations**
- Partials are kept in `<support>/model-downloads`, which the sweep does not look into, and a test pins
  that. `ModelTransfers` starts before the package does, and a test pins that too.
- Neither has been watched on a phone: device gate A, check 3 ([16-litert-lm-plan.md](16-litert-lm-plan.md)
  §6.1).
