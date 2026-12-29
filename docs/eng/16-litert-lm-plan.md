# 16 · The language model moves to LiteRT-LM: the plan

Status, 2026-12-25 (branch `litert-lm`): **the language model has moved, and the S23 has run it through
the app.** Steps 1 and 2 are built and tested on the dev machine. Step 3, device gate A, is **partly
run**: results in §5.4, what is still owed in §6.1.
Step 4 was measured and stopped by its own rule, so steps 5 and 6 do not happen: **llama.cpp stays,
for the search embedder only**. Step 8 is open. iOS has not been built. *Since then: built on 2026-12-28 and
tried by hand on an iPad Pro (M1), where it wrote a summary. Nothing was measured (§6.2).*

The plan is kept as it was written. Where it turned out differently, an *Outcome* follows it, and the
numbers are in §5. Decision record: [`decisions.md`](../decisions.md) M23–M29, D11 and T7. (The plan
first reserved M20–M23, but M20–M22 were already taken.) "D1" to "D11" below are this plan's own
numbers, not the decision log's.

## 0. Why

The app was parked because the reference phone, a Galaxy S23, struggled with the local language
model while Google's Edge Gallery ran Gemma on the same phone. The cause was the runtime, not the
phone. Measured on the S23 on 2026-12-24, same prompt as `LlmBenchmark` (about 690 tokens in, 128
greedy tokens out, context 4096), one run each:

| Runtime and model | Prefill tok/s | Decode tok/s | Process total | Load |
|---|---|---|---|---|
| llama.cpp, MiniCPM5 2B Q4_K_M (the shipping path) | 42 | 12.6 | +2.7 GB | 4.4 s |
| LiteRT-LM, Gemma 4 E2B, GPU | 312–317 | 24–25.5 | 2.6 GB (2.0 GB graphics) | 17.7 s cold, 7.2 s warm |
| LiteRT-LM, Gemma 4 E2B, CPU | 124 | 16.4 | 1.5 GB | 6.3 s |
| LiteRT-LM, LFM2.5 1.2B int4 (GPU refused, ran on CPU) | 121–128 | 30–32 | 1.5 GB | 9–12 s |
| LiteRT-LM, Qwen3.5 2B int8, CPU | 64 | 11.9 | 3.4 GB | 20.6 s |
| LiteRT-LM, Qwen3.5 2B int8, GPU | killed by lmkd during load | | | |

The llama.cpp row is a different model of similar size, from the October debug build. Answer
quality was not scored.

Two things follow. The switch is worth it. And **no LiteRT model is assumed to work**: one of four
was killed and one was refused by the GPU, so a model enters the catalog only with a row measured
on a phone.

## 1. What changes, in one paragraph

Text generation (summaries, on-demand cleanup, entity extraction, local Ask) moves from
`llama_cpp_dart` to LiteRT-LM through `flutter_edge_ai_litertlm`. Search by meaning moves from
EmbeddingGemma v1 on llama.cpp to EmbeddingGemma 2 on LiteRT. Then llama.cpp, its dotprod AAR, its
build scripts and everything that existed only to drive a raw-text GGUF session are deleted. One
LLM runtime, not two.

*Outcome:* the first sentence happened. The second and third did not: the embedder was compared, the
replacement missed the bar, and llama.cpp is still in the build for it (D1, D10, §5.2).

## 2. Decisions

**D1 · One runtime.** llama.cpp is removed, not kept beside LiteRT-LM. The GGUF models it would
keep are the ones that failed on the S23, and two runtimes means two native stacks and two memory
models in the scheduler. `LlmProvider` stays, so a GGUF engine can return if a model ever needs it.

> **Outcome: not achieved.** One runtime for *text generation*, yes: nothing that writes text loads a
> GGUF. But search by meaning still runs EmbeddingGemma 300M on llama.cpp (D10), so the package, its
> exact pin, the `hooks:` block, the dotprod AAR and `native_runtime.dart` all stay. The profile APK
> built on 2026-12-25 carries both engines: `libLiteRtLm.so` (25.6 MB, uncompressed) and llama.cpp's
> five libraries (6.6 MB together).

**D2 · The seam becomes message-level.** LiteRT-LM applies the chat template itself; there is no
raw-text session. `LlmEngineHost.createSession` takes the system instruction, sampling and an
optional JSON schema; `LlmSessionHandle.complete(input)` sends one user turn and streams text.
This is the shape every consumer already used through `PrefillSession`, so `PrefillSession`,
`PromptTemplate`, `prompt_render.dart` and the leaked llama types (`SamplerParams`,
`GenerationEvent`, `ContextShift`, `GrammarConfig`) all go. The prefill A/B gate goes with them:
its premise was a slow prefill.

**D3 · Local tool calling is deleted.** Local Ask has been one search and one answer since M11;
the agent loop runs on the Anthropic tier only. `LocalLlmConversation`, `QwenToolCallParser`,
`tool_grammar.dart` and the local arms of `agent_device_test.dart` served only the retired local
loop. `LocalLlmProvider.startConversation` throws `UnsupportedError`. If a local loop returns, it
uses Gemma 4's native function calling, not a ported ChatML adapter.

**D4 · GBNF becomes JSON Schema.** Entity extraction constrains output with
`ResponseFormat.jsonSchema`. If the model refuses the schema (`refusalFor`), extraction falls back
to unconstrained output through the existing tolerant parser; it never fails the job.

**D5 · Our downloader stays in charge.** Models are still fetched by `ModelTransfers` and verified
by size and SHA-256, then handed to LiteRT with `installModel(...).fromFile(path)`. Nothing is
downloaded through `flutter_edge_ai`, so the on-device audit stays a single code path. Assets are
pinned to a Hugging Face **revision**, never `main`: the Gemma 4 E2B file on `main` has already
changed since the revision measured here.

**D6 · The catalog is what was measured.**

| Model | File | Backend | Floor | Role |
|---|---|---|---|---|
| Gemma 4 E2B | `gemma-4-E2B-it.litertlm` @ `b3ca0d2f`, 2.59 GB | GPU, CPU fallback | 8 GB class | Default |
| LFM2.5 1.2B Instruct int4 | `LFM2.5-1.2B-Instruct_int4.litertlm` @ `9d37139c`, 0.74 GB | CPU | 6 GB class | Small option; LFM Open License |

**The S23 is the reference phone, not the ceiling** (owner's direction, 2026-12-25). The table
above is what the S23 runs well and what an 8 GB phone gets by default. Larger models for 12 GB
and 16 GB phones belong in the catalog too, even though the S23 cannot measure them. What protects
a phone we have not tested is the device, not a table: the RAM floor hides what cannot fit, the
scheduler's live check refuses a load that would not fit right now, and *Measure on this phone*
tells the owner what a model costs on their hardware. Each entry says whether its figures were
measured, and on what, or are the publisher's.

Every GGUF entry is retired. An installed GGUF is listed as retired (`retiredBecause`) so its file
can be deleted from Settings; a recording that names one still resolves through `catalogSpecFor`.
Gemma 4 E4B and the NPU builds are candidates, not entries, until measured.

> **As built:** three entries. E4B went in under the paragraph above rather than this sentence:
> `gemma-4-E4B-it.litertlm` @ `2eee7ac3`, 3.66 GB, GPU, 12 GB class, footprint an estimate, labelled
> *not measured yet* and never suggested (`offeredByDefault: false`). Automatic does use it once
> someone has downloaded it, because it takes the largest file present. Fourteen GGUF language models
> are retired. LFM2.5 *is* suggested, on 6 GB phones, although its licence is not Apache; that
> reverses a rule in M9 and is recorded in M26.

**D7 · Memory is measured per model, not derived.** `LlmModelConfig.memoryEstimate` drops the
KV-per-token formula (a llama.cpp constant). Each LLM spec carries a measured footprint: what the
process itself grows by (resident; the live check applies to it) and what sits outside it (GPU
memory and mapped weights; bounded by a share of total RAM as today). `LlmBenchmark` reports both,
reading graphics memory through the memory-probe channel. One model at a time (M17) is unchanged.

> **As built:** `LlmFootprint` in `llm_model_traits.dart`: `residentBytes`, `outsideBytes` and
> `measuredOn`, null when the figures are an estimate. Settings prints which it is. The resident half
> of Gemma 4 E2B is 672 MB, against about 480 MB for the GGUF models under the old formula, so the
> live check asks for more free memory than it did. Whether an S23 with a few apps open passes it is
> one of the things gate A has to answer.

**D8 · Android minimum is API 30.** LiteRT-LM's native library does not load below it. Android
8–10 phones with 6 GB or more are rare enough to drop. *Done:* `minSdk = 30` (T7).

**D9 · `flutter_edge_ai` moves to 2.9 and the platform-AI tier is removed.** The LiteRT engine
needs core 2.9. The built-in adapter (`flutter_edge_ai_builtin_ai`, Gemini Nano and Apple
Foundation Models) cannot follow it and stay private: the audit on 2026-12-25 found that its 0.5
and 0.6 lines require `flutter_local_ai` 0.6, which contains a working cloud path (Firebase AI on
Android, Private Cloud Compute on Apple) that is off only by a default. The 0.4 line has no cloud
code but is a dead branch. The same audit found that the tier *as shipped today* pulls Google's
metrics transport (`datatransport-cct`) into the app through ML Kit. The tier was off by default,
built ahead of demand, and a 2 GB-class model on the GPU now covers what it was for. So
`flutter_edge_ai_builtin_ai`, `flutter_local_ai` and `PlatformAiCleaner` go, and the built APK is
checked for the absence of `datatransport` and `mlkit`. (*Checked 2026-12-25:* the profile APK's dex
files contain no `datatransport`, `mlkit` or `firebase` string.) An Apple Foundation Models tier can return
through a direct platform channel if an iPhone ever shows the need.

**D10 · Search by meaning moves to EmbeddingGemma 2 (text, 270M) on LiteRT.** Apache 2.0,
ungated, 165 MB. It is a different vector space, so the embedding key changes and the archive
re-embeds by itself. Stored width and task prompts are chosen by re-running the retrieval eval, not
copied from v1. If recall on the eval falls below v1's recorded figures, this step stops and
llama.cpp stays for embeddings only until it is resolved.

> **Outcome: stopped, 2026-12-25.** The original eval could not separate two embedding models (three
> to eight questions a group), so it was grown to 120 questions first, and the rule for replacing v1
> was fixed before any candidate was measured. Five candidates ran. None passed. EmbeddingGemma 2
> without titles at 512 dimensions came closest and lost multi-hop recall. Table and rule in §5.2.
> `EmbeddingFormat`, the embedding key and the archive's vectors are unchanged.

**D11 · iOS is built, not claimed.** The same code runs on iOS (GPU through Metal, CPU fallback).
No iPhone has run Minute, so nothing here is called verified on iOS. Known open point: a
backgrounded iOS app cannot use the GPU; the engine's CPU fallback is the expected path and must be
checked on a device.

> *Outcome, 2026-12-28.* An iPad Pro (M1) has run it and wrote a summary, tried by hand. Still no iPhone,
> and the open point is still open: §6.2.

## 3. Steps

Each step ends with `flutter analyze`, `flutter test`, and where it touches the device path a
profile build installed over the app with `adb install -r` (never `flutter drive`).

1. **Dependencies.** Core 2.9, built-in adapter 0.6, `flutter_local_ai` re-audited, `minSdk 30`,
   `PlatformAiCleaner` on the non-deprecated session API. The app compiles and tests pass again.
   — *Done, differently: the re-audit removed the built-in adapter instead (D9).*
2. **Runtime and provider.** New seam (D2), `LiteRtEngineHost`, `LocalLlmRuntime` and
   `LocalLlmProvider` over it, consumers moved off `PrefillSession`, entity schema (D4), deletions
   (D2, D3). Catalog entries (D6), footprint (D7), benchmark updated. The spike file is deleted.
   — *Done.*
3. **Device gate A.** On the S23: download Gemma 4 E2B through the app, run *Measure on this
   phone*, summarise a real recording, ask one question, extract entities. Numbers into
   `07-testing.md` §8. — ***Partly run,*** *2026-12-25, on a synthetic recording rather than a real one.
   Results in §5.4; the checks still owed are in §6.1.*
4. **Embeddings.** `EmbedderHost` over LiteRT, EmbeddingGemma 2 in the catalog, eval re-run,
   `EmbeddingFormat` revised (D10). — *The eval was grown and re-run; v1 stays. Nothing else in this
   step was built.*
5. **Removal.** `llama_cpp_dart`, the `hooks:` block, `native/android/`, `tool/build_llama_*`,
   `tool/bench_llama_android.sh`, `native_runtime.dart`'s llama guards, SwiftPM pin notes. Check
   the APK no longer carries `libllama.so`. — *Does not happen while step 4 stands. `libllama.so`
   in the APK is correct.*
6. **Device gate B.** Re-embed the archive on the S23, one semantic question answered, APK size
   recorded. — *Does not happen: the vectors did not change.*
7. **Docs.** `decisions.md` M20–M23, `03-ml-stack.md` §2, `01-toolchain.md`, `09-risks.md` risk 1,
   `07-testing.md` ledger, `CLAUDE.md` rules that name llama.cpp. — *Docs done, 2026-12-25. `CLAUDE.md`
   is not changed: the new text is written and waits for the owner's approval.*

8. **Catalog refresh, every category** (asked for on 2026-12-25; after the switch, one category at
   a time). The rule from §0 applies to all four: a model enters with a row measured on the S23.
   Older models are not kept for compatibility: one is retired outright when a newer one measures
   better at its size, or when it only runs on something being removed. — *Open. Gemma 4 E4B is
   already listed, for the 12 GB class, as not measured: D6 now allows that, and it supersedes the
   "a row measured on the S23" rule for models the S23 cannot hold.*
   - *Language:* Gemma 4 E4B (GPU, 12 GB class and whether 8 GB holds it), Qwen3.5 0.8B and
     LFM2.5 350M as bottom rungs, LFM2.5 2.6B, and the newest LiteRT builds at the time.
   - *Embeddings:* settled by step 4 for now: v1 stays. A new candidate has to pass the rule in §5.2.
   - *Speech:* `sherpa_onnx` is at 1.13.8 with 2.0.4 available. A major bump: read its changelog,
     re-run `tool/check_sherpa_config_support.sh` and `asr_memory_device_test.dart`, then measure
     the recognisers it adds against the WER set (`tool/score_wer.dart`) at two or three sizes.
     — *Partly done, on 1.13.8: the default was measured, found garbling English and replaced (M28).
     The version bump was done on 2026-12-26 (2.0.4): the config check passes, and speed and memory
     on the S23 match 1.13.8 back to back. `asr_memory_device_test.dart` was not run, because
     `flutter drive` uninstalls the app. Still open: the recognisers it adds, and WER in any
     language but English.*
   - *Speakers:* new embedding models only through `tool/speaker_eval.dart`, thresholds measured
     per model, never copied.

## 4. What is deliberately not done

- No local agent loop on Gemma's function calling. M11 stands until someone measures it.
- No NPU builds. They need Qualcomm's runtime bundled (about 83 MB) and a per-chip file.
- No second engine "just in case". (llama.cpp did not stay for that reason. It stays because the
  embedder on it finds more than the ones measured against it.)
- No iOS claim.

## 5. Measured results

### 5.1 The language runtime, on the S23

Galaxy S23 (SM-S911B, Snapdragon 8 Gen 2, 8 GB), 2026-12-24, one run per row. About 690 tokens in,
128 greedy tokens out, context 4096: `LlmBenchmark`'s prompt. **Taken by a throwaway spike that is
since deleted, not by the code that ships.** Gate A repeats the catalog's two measured rows with
that code: the Gemma 4 E2B GPU row is in §5.4, the LFM2.5 row is still owed.

| Runtime and model | Backend | Load | Prefill tok/s | Decode tok/s | Memory |
|---|---|---|---|---|---|
| llama.cpp, MiniCPM5 2B Q4_K_M | CPU | 4.4 s | 41.9 | 12.6 | +2.7 GB |
| LiteRT-LM, Gemma 4 E2B | GPU | 17.7 s cold, 7.2 s warm | 312–317 | 24–25.5 | 2.6 GB, 2.0 GB of it graphics |
| LiteRT-LM, Gemma 4 E2B | CPU | 6.3 s | 123.6 | 16.4 | 1.5 GB |
| LiteRT-LM, LFM2.5 1.2B int4 | CPU (GPU refused) | 9–12 s | 121–128 | 30–32 | ~1.5 GB |
| LiteRT-LM, Qwen3.5 2B int8 | CPU | 20.6 s | 64.3 | 11.9 | 3.4 GB |
| LiteRT-LM, Qwen3.5 2B int8 | GPU | killed by lmkd during load | — | — | — |

- **The llama.cpp row is not like for like.** It is the app's own benchmark from an October 2026
  debug build, a different model of similar size, and growth rather than a process total.
- **Answer quality was not scored** for any row.
- Three LiteRT models were tried on the GPU: one ran, one was refused, one was killed. (§0 says "one of
  four"; it counts the llama.cpp model.)
- *Cold* is the first load ever, which builds the engine's caches; *warm* finds them (§5.3).
- Gemma 4 E4B: **not measured** anywhere. Its catalog footprint (900 MB + 3,000 MB) is an estimate
  from the file and from what E2B costs.

### 5.2 The embedder comparison, on the dev machine

2026-12-25, Apple M3 Pro. Context recall as in
[`11-semantic-search-plan.md`](11-semantic-search-plan.md) §7: is the gold line in the prompt the
answer is written from? Keywords plus meaning, interleaved, recency on. 120 questions: the first 30
plus 90 written from the corpus text alone before any model embedded a word of them, then frozen
(`test/support/agent_eval/retrieval_questions.dart`, SHA-256
`c37294b7d65789f74eb120f8b5b2ab6779a2fc6ef1c2ded35f0249e71ac28405`).

**The rule, fixed before measuring.** Replace A only if all three hold: overall recall is at least A
minus 1 point; no group is more than 3 points below A; a meeting-hour embeds in under 60 s on the
dev Mac.

Cells are questions with any gold in the prompt, then mean recall in percent. n = 20 · 30 · 30 ·
20 · 20 · 120.

| Arm | Lexical | Paraphrase | Multi-hop | Cross-lingual | Same language | Overall |
|---|---|---|---|---|---|---|
| Keywords only | 20, 100 | 5, 11.7 | 28, 71.7 | 1, 5.0 | 10, 50.0 | 64, 46.7 |
| **A · EmbeddingGemma 300M Q8, llama.cpp, titles, 256 (ships)** | 20, 100 | 27, 78.9 | 29, 92.2 | 18, 90.0 | 19, 95.0 | **113, 90.3** |
| B · EmbeddingGemma 2 text 270M, LiteRT, titles, 256 | 20, 100 | 26, 76.7 | 30, 91.7 | 17, 85.0 | 18, 90.0 | 111, 87.9 |
| C · the same, no titles, 256 | 20, 100 | 28, 84.4 | 29, 83.9 | 17, 85.0 | 19, 95.0 | 113, 88.8 |
| D · the same, no titles, 512 | 20, 100 | 27, 82.8 | 30, 86.1 | 18, 90.0 | 19, 95.0 | 114, 89.7 |
| E · LFM2.5-Embedding-350M, 1024 | 20, 100 | 24, 68.9 | 28, 81.7 | 12, 55.8 | 16, 80.0 | 100, 76.9 |
| F · granite-embedding-311m-multilingual-r2, 256 | 20, 100 | 27, 78.3 | 29, 81.7 | 18, 88.3 | 19, 95.0 | 113, 87.2 |

| Seconds per meeting-hour (376 passages) | A | EmbeddingGemma 2 | E | F |
|---|---|---|---|---|
| M3 Pro | 11.2 | 19.3 | 11.6 | 7.3 |

- **None passed.** B, C, E and F miss the overall bar. D clears it (−0.6) and fails the group bar on
  multi-hop (−6.1).
- **120 questions do not separate D from A overall.** The 95% bootstrap interval on the difference is
  −5.1 to +3.9 points. This says "not shown to be as good", not "shown to be worse". A re-embed of
  every archive is not worth paying for that.
- **What the tree can reproduce:** the keywords and A rows (`semantic_retrieval_test.dart`, re-run
  2026-12-25). The vectors of B to F were not committed.
- The October run embedded the same 376 passages with A in 4.7 s on the Mac
  ([`11-semantic-search-plan.md`](11-semantic-search-plan.md) §7), against 11.2 s here. Nobody has looked
  into the difference. Compare within this table only.
- **No candidate ran on a phone.** The rule is about recall first, so nothing got that far.

Two routes were closed before this table. *EmbeddingGemma 300M as `.tflite`*, the same model on the
new runtime: the official files are gated, one text took about 0.56 s on the M3 Pro (about 210 s per
meeting-hour), and one multi-hop passage was lost. *Qwen3-Embedding-0.6B-LiteRT*: its graph expects
ready-made token embeddings, not text.

The retrieval test now holds the shipping model to per-group floors, derived from row A. Before, it
compared only against keywords, and a weaker embedder passed as long as it beat them.

### 5.3 Three things the engine's package does that nothing warns about

Read from the source of `flutter_edge_ai` 2.9.5 and handled in the code; 2.9.6 leaves those files
byte-identical. Only the second has been
looked at on a phone since (§5.4).

1. **It sweeps partial downloads that are not its own.** On Android, five seconds after it
   initialises, it deletes `background_downloader` temp files lying directly in Application Support
   when nothing is downloading, no resume record of its own claims them, and they have not been
   touched for ten minutes. That describes a paused model download of ours. It also replays the
   downloader's stored updates, and one it collects first never reaches `ModelTransfers`. So partials
   live one directory down, in `<support>/model-downloads`, where the sweep does not look, and
   `LiteRtLoader` attaches `ModelTransfers` before it initialises the package.
2. **Its caches are large, and they are nobody's.** It writes them directly into Application Support
   under names that begin with the model's file name: 788 MB for Gemma 4 E2B on the S23. Unhandled,
   deleting a 2.6 GB model left them behind and Settings under-reported what a model takes.
   `ModelDownloader.engineCachesFor` finds them; the registry counts them with the model and `remove`
   deletes them with it. On iOS that directory is backed up, so each load marks them excluded
   (`backup_exclusion.dart`; built since, and the mark itself not checked: §6.2). *The app run on the GPU
   left one cache file of 16 MB, not 788 MB, and deleting the model removed it (§5.4).*
3. **A session's reply cap is fixed when it opens, and history is replayed.** The seam gives the cap
   per turn. `LiteRtSession` therefore opens the native session on the first turn, and opens a new
   one with the finished turns replayed when the cap changes or a turn did not end cleanly. A replay
   is prefill again, so a job should keep one cap per session. A turn whose reply was empty cannot be
   replayed and is skipped. When history leaves no room for the next turn it is dropped whole, and
   input that does not fit even then fails with `LlmInputTooLong`, which summaries and extraction
   answer by sending smaller parts.

### 5.4 The app run, on the S23

2026-12-25, Galaxy S23 (SM-S911B, 8 GB, Android SDK 37), profile build, fresh install. This is the code
that ships. The recording was an 82 s English conversation in two voices, **made with a speech
synthesiser**: no real recording was on the phone. One run each.

| Gemma 4 E2B, *Measure on this phone* | This run | For comparison |
|---|---|---|
| Backend | asked for GPU, ran on GPU | GPU in the spike |
| Load, cold | 15.1 s | 17.7 s in the spike |
| Load, next launch, warm cache | 8.2 s | 7.2 s in the spike |
| Prefill | 282.3 tok/s (706 tokens) | 312–317 in the spike |
| Decode | 19.4 tok/s | 24–25.5 in the spike |
| Process growth | 689 MB | 672 MB in the catalog |
| Graphics memory | 1,917 MB | 2,000 MB in the catalog |

Settings showed 2.5 GB measured against 2.6 GB estimated. Prefill and decode came out below the spike;
nobody has looked into why.

- **Download.** 2.4 GB through the app, complete and verified in under a minute. The model and the stored
  measurement both survived an `adb install -r` of a newer build.
- **Import.** 3 chunks, SenseVoice at RTF 0.043. Total PSS was 559 MB with the recogniser loaded and
  667 MB during the chunks.
- **Summary.** 528 tokens in, first token after 3,721 ms, 164 tokens out in 9,972 ms (26.1 tok/s). The
  summary and the action list were correct, apart from words the recogniser got wrong.
- **Clean up.** 4 of 4 segments in about 25 s. Well-formed prose that repaired most recogniser errors. It
  dropped one detail the recogniser had garbled ("the fourteenth").
- **Ask.** A correct answer with citations, found by keywords and meaning. Stop in the middle of an answer
  ended the generation at once and showed "Stopped"; the app stayed up and the next request worked.
- **Search embedder** (llama.cpp, unchanged). Loaded in 1,365 ms, 6 passages in 5,471 ms.
- **Index.** Update extracted two people and wrote their pages. The log line `extracting without a schema`
  did not appear, but the device log had been cleared around that time, so **the schema path is not
  proven**.
- **Memory.** After a summary, a question and an index update, with the language model and the embedder
  both resident: 3.6 GB total PSS, of which 2.09 GB graphics and 1.1 GB swap. The app was not killed.
- **Engine cache.** One file, `gemma-4-E2B-it.litertlm_…_mldrift_program_cache.bin`, 16 MB, directly in the
  app's files folder. The 788 MB seen in the spike did not appear on the GPU path. Deleting the model
  removed the model file and this cache.

**Found and fixed.**

1. *Two downloads failed their checksum.* Upstream had uploaded CAM++ and Parakeet again on `main`. Every
   catalog URL is now pinned to a commit, and a test enforces it. (D5 had asked for this only of the
   LiteRT models.)
2. *Deleting a loaded model left it in memory.* 25 s after Delete, the process still held 2.08 GB of
   graphics memory and 3.48 GB total PSS, and would have until another load evicted the model or the app
   restarted. Delete now unloads the model first, through the scheduler, when it is the one loaded
   (`model_removal.dart`). Covered by unit tests, and watched on the phone in the second run below.

**Found on the speech side**, outside this rework. The speech was synthetic, so on its own this was
indicative only.

- *Fixed since; see the second run below.* SenseVoice with Language on Automatic wrote the English audio in
  upper case, with misspellings and with Chinese numerals for spoken numbers ("四千" for four thousand).
  Real speech on the dev Mac showed the same: 15.63% WER, against 4.53% for the older export and 2.48% for
  Parakeet ([`07-testing.md`](07-testing.md) §8). That export is retired and the default speech model now
  depends on the language (M28).
- *Fixed since; splitting has run on the phone, speaker naming is not verified there.* All 11 utterances, from two different voices, were attributed to
  one speaker (4 segments, CAM++ distances 0.025–0.066). A line could hold both voices and got one label.
  An utterance is now cut where the voice changes (M29); measured on real meetings in
  [15-speaker-models-plan.md](15-speaker-models-plan.md) §6. Replies under 1.5 s still stay with their
  neighbour.

**The second run, 2026-12-25.** Same phone, profile build, installed with `adb install -r`, data kept. The
test file was a synthetic two-voice English recording of 82.7 s and 11 turns, text-to-speech, invented
content. One run each.

- **Speech model.** Settings showed "Speech model retired" with "Download Parakeet · 639 MB". The download
  finished and verified in under 40 s, and Automatic then selected Parakeet. Gemma 4 E2B (2.4 GB) was
  downloaded again, and the segmentation file (5.7 MB) from Models > Voices.
- ***Transcribe again***, Parakeet TDT 0.6B v3 int8 with turn splitting (CAM++, 0.8). Models ready in
  3,338 ms. 11 segments from 3 chunks, where the SenseVoice 2025-09-09 run had given 4. RTF 0.080 with
  splitting included; splitting took 14,028 ms over 83,083 ms of speech (0.17 s per second). Total PSS
  1,097 MB loaded, 1,254 and 1,357 MB at chunks 1 and 2.
- **A fresh import** of the same file: 11 segments, RTF 0.099, splitting 16,089 ms (0.19 s per second),
  PSS 1,156 to 1,215 MB with about 600 MB swapped.
- **Summary** of the Parakeet transcript: names and numbers right, in digits (4200 euros, January 14th,
  the 18th, 300 kilos, Saturday February 6th), where the summary of the SenseVoice 2025-09-09 transcript
  had spelled-out, partly wrong figures. Gemma loaded in 15,569 ms on the GPU; 498 tok in, first token
  after 2,145 ms, 168 tok out at 24.3 tok/s (21.8 on a second run).
- **Delete** of the loaded Gemma 4 E2B logged `unloaded gemma-4-e2b-it-litert`, `unloaded llm` and
  `removed gemma-4-e2b-it-litert`. Within 8 s graphics memory went from 1.98 GB to 99 MB and total PSS
  from 4.05 GB to 1.96 GB.
- **Memory.** With Gemma, the embedder and the recogniser all having run, total PSS reached 4.06 GB
  (graphics 1.97 GB, swap PSS 1.55 to 2.06 GB). The app was not killed.
- **Speaker naming was not verified.** All 11 pieces matched the one voice already on the phone. Why this
  file cannot test it is in [15-speaker-models-plan.md](15-speaker-models-plan.md) §6.8.

## 6. Still owed

### 6.1 Device gate A: partly run

Run on 2026-12-25 on the S23 with Gemma 4 E2B and a synthetic recording; results in §5.4. On the list
below that settles **check 10**, and the Gemma 4 E2B half of **checks 2 and 4**. Checks 6, 7, 8 and 11 ran
in part. A second run the same day settled **check 11's** memory half (§5.4). **Still owed:**

- A real recorded conversation, with the microphone and live transcription, and a summary asked for while a
  recording is in progress. Memory under record and summarise, and check 9. Whether turn splitting keeps up
  live, and speaker naming with a clean voice list.
- The upgrade (check 1). It was a fresh install, so no retired GGUF model was on the phone to be listed or
  deleted.
- Pausing and resuming a download midway, and the sweep (check 3).
- LFM2.5 1.2B on the CPU through the app (its half of checks 2 and 4).
- The live check with other apps open (check 5). No result was recorded.
- The repetition-penalty check on a long input, and a summary long enough to be written in parts
  (check 6).
- A follow-up question (check 7). No result was recorded.
- Proof of the schema path in extraction (check 8): the same update with the log kept.

The checks as first written. On the S23, a profile build over the installed app with `adb install -r`.
**Never `flutter drive`**: it uninstalls the app and takes the archive with it. The numbers go into §5.4
and [`07-testing.md`](07-testing.md) §8.

1. **The upgrade.** The archive is intact. An installed GGUF language model reads `RETIRED`, can be
   deleted, and a pin to it falls back out loud.
2. **Download** Gemma 4 E2B and LFM2.5 1.2B through Settings. Both arrive and verify.
3. **The sweep.** Interrupt the E2B download, leave it for more than ten minutes, load LFM2.5, wait
   past five seconds, resume. It continues from where it was rather than starting again.
4. ***Measure on this phone*** for both. E2B reports the GPU and LFM2.5 the CPU. Load, prefill,
   decode, process growth and graphics memory go beside §5.1 and beside the catalog's footprints
   (672 MB + 2,000 MB; 600 MB + 750 MB). A footprint that is wrong is corrected in the catalog.
5. **The live check at rest.** With several ordinary apps open, is E2B's 672 MB accepted or refused?
6. **Summarise** a short recording and one long enough to be written in parts.
7. **Ask** one question and one follow-up, on the local route.
8. **Entities.** Index a recording. Does the engine hold the reply to the JSON schema, or does the log
   say `extracting without a schema`?
9. **Record wins.** Press Record right after a summary. The LLM unloads, its graphics memory comes
   back, and the recording starts.
10. **Cancel** an answer halfway, then ask again.
11. **Delete** E2B. Settings showed the size with caches, and no file named after the model is left in
    the app's files directory.

### 6.2 iOS: built, not measured

From the move to LiteRT-LM until 2026-12-28 it was not built, because the project needed CocoaPods and the
dev Mac has none. With CocoaPods removed, `flutter build ios --profile` succeeds. That build ran on an iPad
Pro (M1, iOS 27.3) the same day, and the language model wrote a summary, tried by hand. It ran on the GPU: the engine's `mldrift` weight and program caches (741 MB and 30 MB) were written in Application Support in the minute the summary was made, read from the device's file listing, not from a log.

Owed: on an iPhone, a load on Metal, the CPU fallback with the app in the background (D11), and proof that
the cache files carry the excluded-from-backup mark. *Measure on this phone* has not run on any iOS device.

### 6.3 The catalog refresh

Step 8, all of it. For language models that includes a phone of the 12 GB class to measure Gemma 4
E4B on. For speech and speakers, the two findings at the end of §5.4 were checked on real speech and
acted on (M28, M29). Both have now run on the S23 on synthetic English speech (§5.4). Still owed on a
phone: a live recording, speaker naming, WER, any language but English, and TitaNet.

### 6.4 Parakeet Ultra, the gain, and the microphone mode

Added the same day, after real recordings from a table came out poor (M30). Both changes were measured on
the Mac only. Owed on the S23:

- **Parakeet Ultra and the gain together.** Tried on the S23 with a real recording of 138 s: the memory guard
  stopped it after the first chunk. Since then no piece is longer than 16 s (M31), measured on the Mac only.
  Owed: that recording to its end, the memory after every chunk, speed with turn splitting, and the
  transcript of a quiet recording in more than one language. A phone with v3 has to show "Speech model
  retired", say that it invented English, and offer the 640 MB download.
- **What the memory guard should expect.** It stops at 1.5 times the largest of the last three jumps. With
  pieces capped, the first chunk is the only jump there is ([07-testing.md §8](07-testing.md)). A better
  estimate needs the growth of a 16 s piece measured on the phone.
- **Kept audio in its new home** (D12): the move on a phone that has kept and owed recordings, and the
  backup mark on an iPhone.
- **The comparison of Android microphone modes** with `MINUTE_ANDROID_SOURCE`, as described in
  [13-capture-quality-plan.md §6](13-capture-quality-plan.md).
