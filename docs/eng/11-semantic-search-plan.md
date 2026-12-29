# 11a · Semantic search for Ask: implementation plan

Status: **built 2026-10-07; reference check and S23 gate passed 2026-10-15 (§7). Compared with five
replacements on 2026-12-25 and kept (§7, *The replacement that did not happen*).** Written
the same day against
[`11-semantic-search.md`](11-semantic-search.md) and the code as of `8555a81`. Read that doc first:
this one does not repeat its *why*. It says what to build, in which files, in what order, and what
each step has to measure before the next one starts.

**Step 0 changed the model (§0.8).** The pinned llama.cpp cannot load EmbeddingGemma 2. The app
ships with **EmbeddingGemma v1 (300M)**, which it can load, and everything is built so v2 is a
catalog entry plus a re-embed once a `llama_cpp_dart` release carries a llama.cpp that knows it.
§0.9 records the three product decisions taken before building.

---

## 0. What reading the code changed

### 0.1 The embedder cannot share the LLM's engine, or its residency slot

Doc 11 §3 says the model "would load through the same runtime and the same `InferenceScheduler` LLM
slot as summaries". Neither works as written:

- `LlamaEngine.embed()` and `embedBatch()` require the engine to have been **spawned** with
  `ContextParams(embeddings: true)` and a pooling type. A generation engine cannot embed and an
  embedding engine cannot generate. The embedder is its own `LlamaEngine`, in its own worker
  isolate.
- `LocalLlmRuntime` "owns at most one loaded model" and unloads whatever is resident when a
  different model id is asked for (`local_llm_runtime.dart:261`). If the embedder went through it,
  every Ask would evict the answer model to embed the question, then reload a 1.3 GB GGUF to answer
  it. On the co-resident tier that is seconds of load for nothing.

So the embedder gets **its own runtime and its own residency slot** (`ModelSlot.embedding`). It
still shares the LLM's **queue**: `InferenceScheduler.withLlm` is what serialises llama.cpp work and
waits for the recogniser to go quiet, and an embedding batch competes for the same cores as a
generation. Separate memory accounting, one job at a time. §2, step 3 has the rules.

### 0.2 "It loads" is not "it is right"

EmbeddingGemma v1 is a Gemma 3 encoder followed by mean pooling and **two dense projection layers**.
llama.cpp's first support for it loaded the GGUF and returned vectors of the right width *without*
those projections. The vectors were wrong, nothing raised an error, and recall just got worse.
Pooling type, the missing projection, and the wrong task prefix all fail the same way.

So the step 0 gate is not "the file loads". It is "the vectors match the reference implementation
to cosine ≥ 0.99 on fixed sentences".

### 0.3 Matryoshka truncation has to re-normalise

`embed(normalize: true)` L2-normalises the **full-width** vector inside the worker. Truncating that
to 256 dimensions gives a vector whose norm is below 1, so a dot product stops being cosine. The
order has to be: full vector, truncate, re-normalise, store. Stored vectors are then unit length,
and search is a plain dot product.

### 0.4 `embedBatch` is one decode pass

It needs `nSeqMax ≥ texts.length` and, in practice, the batch's total tokens within `nBatch`. So
batches are sized by **token count**, not by passage count. A 45–60 s passage of speech is ~110–150
words, ~200 tokens *estimate*. With `nBatch: 2048` that is about eight passages per pass. Step 0
measures the real token counts.

### 0.5 The eval's recall would overstate passages

`measureQuery` (`test/support/agent_eval/retrieval.dart`) scores a hit by id against gold segments.
A passage covers ten or more segments, so a naive mapping counts every gold segment in it as found.
But `ArchiveAnswerer` does not show the whole archive to the model. It shows what fits in
`contextBudgetChars`, a third of which goes to recency. A gold line inside a passage that was cut by
the budget was never seen by the model.

The honest metric for this feature is **context recall**: is the gold `path:line` present in the
context string the answerer actually built? Step 1 adds it, and it becomes the gate metric for every
arm, keyword-only included. That way passages are not graded more leniently than segments.

### 0.6 Fusion already exists, in a simpler form

`ArchiveAnswerer._interleave` round-robins across the per-query hit lists. With two or three lists
of eight, reciprocal rank fusion (`Σ 1/(60 + rank)`) gives nearly the same order. The only thing it
adds is a boost for a hit that two lists agree on. That is a real difference, but it is small. Step 1
measures RRF against the existing interleave rather than assuming RRF is better. If they tie, keep
the interleave: it is already shipped and already measured.

### 0.7 Other things that fall out of the code

- **iOS gives a backgrounded app no GPU** (the `canRun` note in `bootstrap.dart`). `spawnLlamaEngine`
  sets `gpuLayers: 999`. A 270M encoder does not need Metal. Load the embedder with `gpuLayers: 0` on
  both platforms, so a drain still running when the app goes to the background does not fail
  partway. Step 6 checks the CPU speed is acceptable.
- **`cpuSupportsNativeLlama` applies to the embedder too.** It is the same dotprod `libllama.so`.
- **Unaligned BLOBs.** Decoding needs the `Uint8List.fromList` copy described in `05-data-layer.md`
  §2. Use the existing `decodeEmbedding`, not a fresh `Float32List.view`.
- **No `text` column** (CLAUDE.md). The passage text is not stored at all; see step 2.

### 0.8 Step 0, as far as the dev machine takes it

- **EmbeddingGemma 2 is `general.architecture = gemma-embedding2`.** The shipped dotprod
  `libllama.so` (b10182) contains only `gemma-embedding`. Upstream added the v2 architecture on
  2026-10-06 (ggml-org/llama.cpp#30054), about two hundred builds past our pin and past both S23
  regressions in `pubspec.yaml`. `llama_cpp_dart` has no release after 0.9.0-dev.12, and its FFI
  structs and the iOS xcframework are tied to b10182. Rebuilding only the Android AAR at a newer
  commit is the struct-layout crash CLAUDE.md warns about. **So v2 cannot ship now.**
- **v1 can.** `gemma-embedding` is in the shipped library, and b10182's graph applies the model's
  `dense_2`/`dense_3` projections (`llama-graph.cpp`, `build_dense_out`), which settles the risk in
  0.2 for v1. Official GGUF: `ggml-org/embeddinggemma-300M-GGUF`, `embeddinggemma-300M-Q8_0.gguf`,
  333,590,944 bytes, SHA-256 `b5ce9d77…0d63`. 768 dimensions, Matryoshka down to 128, 2K context,
  100+ languages. Prefixes from its sentence-transformers config: `task: search result | query: `
  and `title: none | text: `, the same task-prompt scheme v2 uses.
- **Licence:** v1 is under the Gemma Terms of Use, not Apache 2.0. It is the one entry to re-check
  before a commercial release, like LFM2.5. v2 is Apache 2.0, which is one more reason to move to
  it.
- **v2's file, for when the bump comes:** `ggml-org/embeddinggemma-2-GGUF`,
  `embeddinggemma-2-Q8_0.gguf`, 309,855,456 bytes, SHA-256 `2188ac1d…9135`.
- **A model switch is designed in, not bolted on.** Vectors carry `model_id` and `dim` (D3), and
  a change of active key purges and re-queues (step 2). Moving to v2 is a catalog entry plus an
  archive re-embed that happens on its own.
- **Reference check:** `tool/build_llama_host.sh` builds b10182 as macOS dylibs, so `flutter test`
  runs the shipping Dart package against the real GGUF. Its vectors are compared with
  sentence-transformers on the ungated `unsloth/embeddinggemma-300m` safetensors (§7).

### 0.9 Decisions taken before building

1. **Deleting the model asks what to do with the index.** The delete confirm offers *Keep the
   search index* (the default) or delete it too, with its size. Keeping costs a few MB and means a
   re-download searches immediately. Other models **cannot** reuse the vectors: each model has its
   own vector space, and comparing across spaces gives confident nonsense (D3). So a *different*
   model always re-embeds. The confirm says that plainly.
2. **Titles are embedded; dates are not.** EmbeddingGemma's document prompt has a title slot
   (`title: … | text: …`), and a meeting title is often the best one-line statement of its topic.
   Renaming a recording re-queues it (a trigger). Dates stay out: embedding models do not do date
   arithmetic, and "last week" is answered by recency and the archive's own dates. Step 1 measures
   title against `none`, so the choice is checked rather than assumed.
3. **Backfill is a setting, defaulting to *Any time*.** New recordings are always indexed right after
   their summary. Older recordings follow a preference: *Any time the app is open* (default, pauses
   below 20% battery unless charging) or *Only while charging*. The default is *Any time* because
   the first thing someone does after downloading the model is ask a question, and an index that
   waits for the charger makes the feature look broken for a day. The cost per meeting-hour is small
   (§7), and anyone who minds can choose the charger.

### 0.10 The eval corpus is too small to discriminate

Six recordings, 27 lines. With eight hits and three recent recordings in a 5,000-character budget,
most of the archive reaches the prompt whatever the retrieval does. Step 1 therefore adds an
**opt-in haystack**: invented recordings dated January–May 2026, so recency and every existing
count stay unchanged. They contain near-miss topics and none of the unanswerable topics (budget,
headcount, customers, June, job titles, vendor pricing, databases, the Q4 roadmap). Step 1 also
adds a few non-English recordings with questions, including questions asked in English. Only the
semantic eval seeds the haystack; the aggregation questions count recordings, and stay on the
original six.

---

## 1. Order

| # | Step | Cost | Depends on | Decides |
|---|---|---|---|---|
| 0 | Model spike, on the dev machine and the S23 | 1–2 days | — | go / bump / fallback model |
| 1 | Offline retrieval eval: passages, vector fixtures, fusion, context recall | 2 days | 0 | the dimension, RRF vs interleave, whether the rewrite stays |
| 2 | Schema v10: `passage_embeddings`, `recordings.embedded_at`, triggers | 1 day | 1 | — |
| 3 | Catalog entry, `EmbeddingRuntime`, `ModelSlot.embedding` | 1½ days | 0 | — |
| 4 | `EmbeddingQueue`: drain after Stop, at launch, on resume; backfill | 1½ days | 2, 3 | — |
| 5 | `VectorIndex` isolate + `ArchiveAnswerer` integration | 2 days | 1, 4 | — |
| 6 | Settings row, Ask trail, coverage line | 1 day | 3, 4 | — |
| 7 | S23 device gate (profile build) | 1 day | 5, 6 | ships or not |
| 8 | Decision M15, docs, CLAUDE.md | ½ day | 7 | — |

About two weeks if step 0 says go with the pinned llama.cpp. **Step 0 can stop the project or
double it**, so nothing after it starts until it has an answer. Steps 2–3 can run in parallel once
step 1 has fixed the dimension.

---

## 2. Steps

### Step 0 · Model spike (no app code)

The question: can llama.cpp **b10182**, the build we ship, produce correct EmbeddingGemma 2
vectors, from a file we can pin?

1. **Find the file.** Look for an official GGUF from Google or `ggml-org`. Record the repo, file name,
   byte count and SHA-256 (the Git-LFS `oid`), the way `model_catalog.dart` does. An unofficial
   upload is **not pinned** (precedent: M8). If only unofficial GGUFs exist, convert one ourselves
   with `convert_hf_to_gguf.py` at the pinned tag from Google's safetensors. Then *we* are the
   source, the file is hosted somewhere we control, and that is a hosting question to raise before
   going on.
2. **Read the header.** Note `general.architecture` and look for that string in the shipped
   `libllama.so` (`strings … | grep`), the check the October catalog round did for every GGUF.
   v1's architecture is `gemma-embedding`. If v2 uses a new string, b10182 cannot load it.
3. **Build a host tool at the same commit.** Add `tool/embed_eval_corpus.sh`: it clones llama.cpp
   at `LLAMA_TAG` from `tool/build_llama_aar.sh` (one source of truth for the tag), builds
   `llama-embedding` for macOS, and runs it. The downloaded model goes in its own empty directory.
   This is a dev-machine tool, like `fetch_asr_eval.sh`.
4. **Check the vectors.** Write a small fixed sentence set (say 20 invented sentences, 5 of them
   non-English) to `test/support/agent_eval/embedding_reference.txt`. Embed them with Google's
   reference implementation (sentence-transformers, on the dev machine) and with the step 3 tool,
   both with the model card's exact prefixes. **Gate: cosine ≥ 0.99 for every sentence**, at full
   width and at every Matryoshka width step 1 will test. This catches a missing projection, the
   wrong pooling and the wrong prefix.
5. **Take the prefixes from the v2 model card, verbatim.** v1's were `task: search result | query: `
   for questions and `title: none | text: ` for documents. Do not assume v2 kept them. Put them in
   the catalog entry (step 3), never in a call site.
6. **On the S23** (profile build, a throwaway `integration_test`): spawn the engine with
   `embeddings: true`, `gpuLayers: 0`, `nCtx: 2048`, `nBatch: 2048`, `nSeqMax: 8`. Record load
   time, PSS after load, peak PSS while embedding 500 passages from the eval corpus, and
   passages/s. Compare a few vectors with the host's (cosine ≥ 0.99: dotprod kernels and
   quantisation must not move them).

**Outcomes**

- **Go:** b10182 matches the reference. Continue.
- **Bump needed:** the architecture or a layer is missing at b10182. This is no longer this
  project's decision. It is a llama.cpp bump, which means rebuilding the dotprod AAR (M14) and
  re-measuring the two S23 regressions noted in `pubspec.yaml`. Plan and measure it on its own,
  then come back.
- **Fallback model**, if a bump is refused: EmbeddingGemma v1 (308M, loads at b10182 *estimate*).
  Its licence is the Gemma Terms of Use, not Apache 2.0, so read it before adopting it. Or
  Qwen3-Embedding 0.6B (Apache 2.0, `qwen3` graph, already in the build), at roughly twice the size.
  Either one goes through the same step 0 gate.

**Write it down** in §7 of this file, with the numbers, whatever the outcome.

### Step 1 · Offline retrieval eval

Everything here runs in `flutter test` on the host with **no model loaded**. The vectors come from a
committed fixture. That is allowed because the corpus is invented (CLAUDE.md forbids user data,
not fixture vectors of invented text).

**New: `lib/features/search/passages.dart`** (pure, no I/O). It ships, and the eval uses the same
code:

```dart
class Passage {
  final int recordingId;
  final int fromSegmentId, toSegmentId;   // inclusive, by idx order
  final int startMs, endMs;
  final int? noteId;                      // set for a summary/action-items note
  final String body;                      // what gets embedded; never stored
}

List<Passage> passagesFor(List<TranscriptSegment> segments, List<Note> notes,
    {PassageTuning tuning = const PassageTuning()});
```

- Cut on segment boundaries. Target 45 s, hard cap 60 s **and** ~900 characters, whichever comes
  first. Overlap by one segment. Body is `coalesce(cleaned, raw)`, the same text FTS indexes.
- **A gap segment (`isGap`) is a hard boundary.** Never embed across an interruption.
- **No speaker names in the body.** A rename would make every passage stale. Names are also exactly
  what keyword search is good at and embeddings blur.
- A trailing passage under ~80 characters merges into the one before it. Filler ("ok", "yeah, bye")
  embeds close to everything.
- Each `summary` and `actionItems` note is one passage. `userNote` is too. `cleanup` notes are not:
  they duplicate the transcript.
- Unit tests: boundaries, overlap, gap split, short-tail merge, empty transcript, a 40-minute
  monologue with no VAD gaps (one segment longer than the cap becomes its own passage, never split
  mid-segment).

**New: vector fixtures.** `tool/embed_eval_corpus.sh` (step 0) also writes
`test/support/agent_eval/vectors/<modelId>.json`: one full-width vector per corpus passage and per
question, keyed by a hash of the exact body string, prefixes included. A test fails if a corpus or
question edit leaves a body without a vector. That forces a regeneration rather than a silently
partial eval.

**New: `test/support/agent_eval/semantic.dart`.** A `FixtureEmbedder` (look up by hash, truncate,
re-normalise) and brute-force top-k. Identical to what ships except for where the vectors come from.

**Edit: `retrieval.dart`**, add context recall (0.5):

- Factor the context assembly out of `ArchiveAnswerer` into a function the eval can call with no
  LLM: `buildArchiveContext(hits, recentPaths, cited, budget, archive)`. `ArchiveAnswerer._context`
  becomes a call to it, so the eval measures the code that ships.
- `contextRecall(question, contextString)`: the fraction of gold locations whose rendered
  `path:line` appears in the context. Gold notes and wiki entries match on path.

**Arms**, each with context recall and hit rate per stratum:

| Arm | Lists fused |
|---|---|
| `kw` | keyword query |
| `kw+rw` | keyword + model rewrite: **what ships today** (rewrite strings come from a committed recording of one real run, so CI needs no model) |
| `kw+sem` | keyword + semantic |
| `kw+rw+sem` | all three |

Then, for the winning arm: dimension 768 / 256 / 128, and `_interleave` vs RRF.

**Pre-registered before any number is seen**, written into this section in the PR that adds the
harness:

- `paraphrase`: the chosen arm beats `kw+rw` by **more than two questions' worth** of context
  recall. The stratum is small, so one question is several points of noise. Report n next to every
  percentage.
- `lexical`: **no question that `kw+rw` answers is lost.** Count questions, not a mean.
- `unanswerable`: semantic search always returns *something*, which is a new way to bait a guess.
  Record what lands in the context for these and check the abstention rate in the answer-level eval
  before shipping.
- **Dimension:** the smallest one within one question of 768 on every stratum.
- **The rewrite:** if `kw+sem` ≥ `kw+rw+sem` within one question, drop the rewrite when semantic
  search is available. That saves a model generation per Ask, so the feature makes Ask *faster*.

**Corpus additions, written before running anything** (the rule in `questions.dart`): the corpus is
English. Add two or three invented recordings in other languages the catalog's recognisers cover,
plus questions about them, at least one asked in English about a non-English recording. This is
doc 11's open question 4, and it costs nothing at this stage.

### Step 2 · Schema v10

**New table `passage_embeddings`** (`lib/core/db/tables/passage_embeddings.dart`):

```
passage_embeddings  id
                    recording_id FK→recordings ON DELETE CASCADE
                    note_id?     FK→notes ON DELETE CASCADE
                    segment_from? · segment_to?      -- segment ids, inclusive; null for a note
                    start_ms · end_ms
                    vector BLOB · dim INT · model_id TEXT
                    created_at
                    INDEX (recording_id) · INDEX (model_id)
```

No body column: the text is re-rendered from segments when a hit is shown, so there is one copy of
every word, and no column can be called `text`.

**`recordings.embedded_at`**, nullable INT: the work queue, the same shape as `indexed_at`. Added
with **no backfill**. NULL means "owed", which is true of every existing recording. Unlike D6's
summaries, owing the whole archive is right here: the point of the feature is to search the old
recordings. The drain only runs once the model is downloaded, so an install that never opts in
pays nothing.

**Triggers set `embedded_at = NULL`**, so no code path can forget to:

- `AFTER UPDATE OF raw_text, cleaned_text ON transcript_segments`
- `AFTER INSERT / DELETE ON transcript_segments`
- `AFTER INSERT / UPDATE OF body, title / DELETE ON notes` where `recording_id IS NOT NULL`

Cleanup updates segments during a recording, so these fire often and cheaply. The queue only drains
`ready` recordings, so nothing is embedded twice mid-recording.

**Migration `from9To10`**: create the table and indexes, add the column, create the triggers.
Then the usual: `schema dump`, `schema steps`, `schema generate --data-classes --companions`, commit
all three. Tests:

- the generated migration test, v9 → v10;
- **upgrade with rows**: a v9 database holding recordings and segments migrates with every
  recording `embedded_at IS NULL` and no rows in `passage_embeddings`;
- trigger tests: editing a segment, regenerating a summary, and deleting a note each re-queue
  exactly their recording;
- cascade: purging a recording deletes its passages.

**Changing model or dimension** is not a migration. The active key (`modelId@dim`) is kept in
`settings`. On mismatch at launch: `DELETE FROM passage_embeddings WHERE model_id != ? OR dim != ?`,
then `UPDATE recordings SET embedded_at = NULL`. Search also filters on the key, so a half-finished
switch can never compare across vector spaces (D3).

### Step 3 · Catalog, runtime, scheduler

**Catalog** (`model_catalog.dart`):

- `ModelKind.embedding`, appended. It is persisted by name, so it is added, never renamed.
- `ModelSpec` gains `embeddingPrompts` (`queryPrefix`, `documentPrefix`) and `embeddingDims` (the
  stored width chosen in step 1). Reuse `embeddingDim` for the native width and `llmArchitecture`
  for the GGUF header check.
- One entry, `embeddingGemma2Text`, with the step 0 URL, bytes and SHA-256. `minRamBytes` comes from
  the step 0 measurement. Expected: low enough for the 4 GB tier (see §4).
- `ModelRole.embedding` in `model_selection.dart`. **Not** in `requiredForRecording`, and never
  auto-downloaded: the download is the opt-in, like speaker separation.

**New: `lib/core/llm/local/embedding_runtime.dart`**. It mirrors `LocalLlmRuntime`'s shape and
stays testable without a GGUF:

```dart
abstract interface class EmbedderHost {
  int get nativeDim;
  Future<List<Float32List>> embedBatch(List<String> texts); // full width, normalised
  Future<void> dispose();
}

class EmbeddingRuntime {
  Future<Result<EmbedderHost>> load(EmbedderConfig config); // shared in-flight load, as LocalLlmRuntime
  Future<void> unload();
}

/// Truncate to [dim], then re-normalise (0.3). The only place a stored vector is made.
Float32List toStoredVector(Float32List full, int dim);
```

`spawnEmbedder` sets `embeddings: true`, `poolingType` as step 0 found correct (expected `mean`),
`gpuLayers: 0`, `nCtx`/`nBatch`/`nSeqMax` from step 0, and goes through `cpuSupportsNativeLlama`
and `classifyLlamaLoadError` like the LLM. Batching by token budget (0.4) lives here, so callers
pass any number of texts.

**Scheduler** (`inference_scheduler.dart`):

- `ModelSlot.embedding`. `reserve(embedding)` probes like the LLM path, with a
  `ModelMemoryEstimate` from step 0 (mapped weights + resident buffers).
- **It never evicts the LLM.** On the sequential tier, if the embedder does not fit beside a
  resident LLM, the reservation is refused. The drain waits for another time; Ask falls back to
  keywords for that question. Reloading a 1.3 GB answer model to make room for a 200 MB helper
  is the wrong trade.
- `_reserveRecognizer` frees the embedder exactly as it frees the LLM, including the `mayWait`
  rule for Record.
- **All embedding work runs inside `withLlm`.** It waits for the recogniser to go idle and never
  overlaps a generation. That puts it on the same queue as summaries, and the order is decided in
  step 4.
- The embedder stays resident for an idle period after use (5 min, *estimate*, tuned in step 7) so
  consecutive Ask questions do not each pay a load. The timer is the scheduler's, not the runtime's.

Tests (`test/core/inference/`): an ASR reservation unloads the embedder; an embedding reservation
on the sequential tier with the LLM resident and a failing probe refuses without unloading the LLM;
embedding work queued behind a generation starts only after it ends.

### Step 4 · `EmbeddingQueue`

**New: `lib/features/search/embedding_queue.dart`**, the `SummaryQueue` pattern (plain Dart,
injected collaborators, `drain()` joins a running drain):

```
drain():
  while canRun():
    next = newest ready recording with embedded_at IS NULL     -- newest first
    passages = passagesFor(segments, notes)
    for batch in passages (token-budgeted):
      if preempted or !canRun(): stop          -- checked between batches, never mid-batch
      vectors = scheduler.withLlm(() => runtime.embedBatch(prefixed(batch)))
    in one transaction: DELETE old rows for the recording; INSERT new; SET embedded_at = now
```

- **One transaction per recording.** A recording is never half-embedded on disk. A killed process
  leaves `embedded_at` NULL and the old rows in place, and the next drain redoes that recording.
- **Newest first**, so search improves where people ask most (recent meetings) while a backfill is
  still running. A partly covered archive is fine: keyword search still covers everything.
- **When it drains:** after Stop, *after* the summary (the summary is what the user is waiting
  for, and it is itself embedded as a passage). Also at launch and on resume. Same `canRun` as
  summaries, plus "the embedding model is on disk".
- **No foreground service for backfill.** Summaries earned one (D6) because the user is waiting.
  A backfill of hundreds of hours is background CPU nobody asked for at that moment. Drain while
  the app is in front, plus the recording just finished under the keep-alive that is already held.
  The backfill policy is the user's (§0.9 item 3): *Any time* pauses below 20% unless charging;
  *Only while charging* waits for the charger. Battery state comes from the existing
  `dev.flocs.minute/memory` channel (one more field read, no permission).
- `requestPreempt` (Record) stops it at the next batch boundary.
- Tests with a fake runtime: the order, transactional replace, preempt between batches, a failed
  batch leaving the recording owed with an attempt counted (bounded at three, like summaries), and
  a running drain picking up a recording that becomes owed during it.

### Step 5 · Search and Ask

**New: `lib/features/search/vector_index.dart`**: a long-lived isolate that owns the vectors.

- It holds one contiguous `Float32List` (n × dim) plus a parallel id table, loaded from a drift
  `serializableConnection()` opened **inside** the isolate. No 7–70 MB copy crosses a port per
  query.
- Refreshed by delta: rows with `id > watermark`, and a full reload when a recording is re-embedded
  or purged. The root isolate sends a "dirty" ping off a `watch()` on `passage_embeddings`.
- `search(queryVector, k, allowedRecordingIds?)` → top-k `(passageId, score)` by dot product. Soft-
  deleted recordings are filtered by the caller's id set, the same rule FTS applies with
  `r.deleted_at IS NULL`.
- Brute force, as doc 11 says. Log the query time. If it ever exceeds ~50 ms on the S23, that is
  the measurement that justifies int8 or an index. Until then, neither.

**Edit: `archive_repository.dart`**: `semanticSearch(Float32List query, {int limit})` resolves
passage ids into `ArchiveHit`s with a new anchor:

```dart
final class PassageAnchor extends LineAnchor {
  final int recordingId, fromSegmentId, toSegmentId;
}
```

Note passages resolve to the note's path, exactly as FTS note hits do.

**Edit: `archive_answerer.dart`**

- New optional collaborator `QueryEmbedder? embedder` (null on devices without the model, which is
  today's behaviour, byte for byte).
- Step 2, Queries: embed the question with the **query** prefix, inside `withLlm` like every other
  llama.cpp call. Shown in the trail as its own step: `AgentToolCall(name: 'search', summary:
  'search by meaning')`, because the trail promises to show every step.
- A follow-up embeds the follow-up question alone. If step 1's follow-up questions show that loses
  the referent, embed `earlier question + question` instead. That is decided by measurement, not
  here.
- Fusion: step 1's winner (interleave or RRF). The rewrite runs or not as step 1 decided.
- Context: `PassageAnchor` renders the passage's lines, centred on the segment with the most budget
  left over if it does not fit whole. Lines already shown are skipped by the existing `seen` set.
- An embedder that refuses (memory) or fails is a **miss, not a failed answer**, the rule the FTS
  path already follows. The trail says "meaning search unavailable right now" and the answer is
  written from keywords and recency.
- `provenance` stays honest about what ran: `ONE SEARCH` becomes `KEYWORDS + MEANING` when the
  semantic list contributed.

Recency stays unconditional. Embeddings do not answer "what was the last meeting about" either.

### Step 6 · UI

Per `docs/design/00-system.md`: state is a word, hue is reserved, no new colour.

- **Settings → Models**, a new row in the Ask panel: *Search by meaning*, its size, its state word
  from `model_state_line.dart`, *Not compatible with this device* below its floor. The subtitle says
  what it does and what it does not: "Finds conversations that say the same thing in other words.
  Runs on this phone."
- **Coverage line** under the row while a backfill runs, in JetBrains Mono: `412 / 600 recordings`.
  A watch over `count(embedded_at IS NOT NULL)`. Nothing animates.
- **Deleting the model asks about the index** (§0.9 item 1): *Keep the search index · 4.2 MB*
  is the default; *Delete it too* removes the rows. The confirm says a different model cannot use
  them.
- **Older recordings** row (§0.9 item 3): *Any time* / *Only while charging*.
- No Ask toggle. If the model is there, Ask uses it.

Widget tests: the row's four states, the coverage line appearing and disappearing.

### Step 7 · S23 device gate (profile build, `07-testing.md`)

`integration_test/semantic_device_test.dart`. Phone kept awake (the M16 lesson: a locked phone
throttles 2–4×). It **does not use `flutter drive`** (it uninstalls the app; see memory).

| Measure | Bar | Source |
|---|---|---|
| Embedding one hour of transcript | < 60 s *estimate* | drain log |
| Peak PSS + SwapPss while draining | < 300 MB over baseline *estimate* | `ProcSelfMemoryReader` |
| Embedder load, cold | < 1 s *estimate* | runtime log |
| Ask: time to first answer token, `kw+rw` vs the chosen arm | chosen arm not slower; faster if the rewrite was dropped | trail timestamps |
| Vector search, 10k passages | < 50 ms | `VectorIndex` log |
| Device vs host vectors | cosine ≥ 0.99 | 20 reference sentences |
| Nothing overlaps ASR | zero embedding batches logged between ASR `busy` and `idle` | scheduler log |
| Record during a backfill | the drain stops at the next batch; recording starts normally | manual, logcat |

Also run one Ask with Qwen3-ASR + MiniCPM5 2B resident (the M16 calibration pair): the embedder
must either fit or be refused cleanly, never trigger lmkd.

### Step 8 · Record it

- **M15** in `docs/decisions.md`: model, dimension, fusion, rewrite kept or dropped, the measured
  recall per stratum with n, the device numbers, and the reversal (*cheap*: drop the role and the
  answerer falls back to today's path; the table stays and costs disk until the model is deleted).
- Move the semantic search bullet out of *Deliberately deferred*.
- Doc 11: status, and correct §3's "same LLM slot" (0.1).
- `05-data-layer.md` §2: the new table and column. `03-ml-stack.md`: the embedder.
- **CLAUDE.md** gets one rule, worded like the others:

  > **Embedding vectors are only comparable within one `modelId@dim`.** Every stored vector is
  > truncated *then* re-normalised (`toStoredVector`), and every search filters on the active key.
  > Changing the model, the dimension, or the task prefixes means re-embedding the archive. A
  > prefix change is the dangerous one: nothing errors, recall just drops. On every `llama_cpp_dart`
  > bump, re-run the step 0 reference check (`tool/embed_eval_corpus.sh --verify`).

---

## 3. Risks, ranked

1. **Silently wrong vectors** (0.2): a missing layer, the wrong pooling, swapped prefixes. Mitigated
   by the reference check in step 0, repeated on the device in step 7 and on every bump.
2. **The pinned llama.cpp cannot load v2.** Then the cost is a bump measured on its own, or a
   fallback model. Known before any app code is written.
3. **Semantic hits push exact matches out of the budget.** Eight slots and a char budget are shared.
   The `lexical` gate counts questions so this cannot hide in a mean.
4. **Backfill heat and battery** on a large archive. Newest first, foreground only, battery floor,
   preemptible. Measured in step 7 on the biggest real archive available.
5. **Unanswerable questions get plausible context.** Watched in step 1 and in the answer-level eval.
   The answer prompt's abstention rule is unchanged and has to hold.
6. **A small eval.** Forty questions, a handful per stratum. Every result is reported with n, and
   a difference of one question is reported as noise.

## 4. Not in this plan, worth noting

- **The 4 GB tier has no local LLM but could run the embedder.** A search-only Ask (ranked passages,
  no written answer) would serve those phones better than keywords alone. That is a product
  decision; it reuses everything here.
- Int8 vectors, a vector index, re-ranking. Each waits for a measurement that asks for it.
- The audio and vision encoders, embedding Ask history, and the Anthropic tier (doc 11 §7).

## 5. What this plan does not change

- Nothing leaves the device. The model download, verified by size and SHA-256, is the only network
  use. The reference vectors are computed on the dev machine from invented text.
- ASR and llama.cpp work still never overlap. Embedding goes through `withLlm`, and Record still
  wins through `requestPreempt` and `hold()`.
- A device without the model runs today's Ask, unchanged.

## 6. Open questions for review

All three are answered in §0.9: keep the index by default and ask at delete time; embed titles,
not dates; backfill is a setting that defaults to *Any time*.

## 7. Results (2026-10-07)

### Built

| Step | Where | State |
|---|---|---|
| 0 | `tool/build_llama_host.sh`, `tool/embed_eval_corpus.sh`, `tool/embedding_reference.py` | v2 cannot load at b10182 (§0.8); v1 loads, and its vectors come from the app's own runtime on the host |
| 1 | `test/features/agent/eval/semantic_retrieval_test.dart`, `test/support/agent_eval/{haystack,context_recall,semantic_corpus,vector_fixture}.dart` | done, gates pass in CI with no model |
| 2 | `passage_embeddings`, `recordings.embedded_at`, `embeddings.drift` (7 triggers), `from9To10` | done, migration tests with rows |
| 3 | `embeddingGemma300mQ8`, `ModelKind.embedding`, `ModelRole.search`, `EmbeddingRuntime`, `ModelSlot.embedding` | done |
| 4 | `EmbeddingQueue`, `EmbeddingRepository`, `PowerProbe` (+ `power` on the memory channel, both platforms) | done |
| 5 | `IsolatePassageIndex`, `ArchiveSemanticRetriever`, `ArchiveAnswerer.semantic` | done |
| 6 | *Search by meaning* row, *Older recordings* row, delete confirm | done |
| 7 | `integration_test/semantic_device_test.dart` | run on the S23, 2026-10-15 (below) |

### What changed while building

- **The vector space id carries a revision.** Rows store `embeddinggemma-300m-q8-0~r1`, not the bare
  catalog id: a change to a prompt, the title rule or the cutter changes every vector while the
  model stays the same, so `EmbeddingFormat.revision` is part of the key and a bump re-embeds.
  Bumping the catalog id instead would also move the model's download directory.
- **The index isolate is fed by the root, not by its own connection.** Step 5 planned a drift
  `serializableConnection()` inside the worker. Loading through the root and moving the rows as
  `TransferableTypedData` was simpler and keeps the one-connection rule obvious. The worker
  receives only deltas, unless rows were deleted. Revisit only if a profile shows the load on the
  UI isolate.
- **A recording is marked in progress (`embedded_at = 0`) while it is embedded.** The triggers clear
  any non-null value, so an edit during the run turns the mark back to NULL, and `replacePassages`
  refuses to stamp it. A killed process leaves `0`, which counts as owed.
- **Settings' empty row says "No search model yet"**, like the other empty rows.

### Retrieval: context recall on the corpus plus the haystack

Context recall: is the gold `path:line` in the prompt the answer is written from (§0.5)? Recency
is on, budget 5,000 characters, eight hits per list, interleaved. One question is 12 points in a
stratum of eight and 33 points in a stratum of three. Rank on question counts; treat percentages as
colour.

| Questions | Keywords | Keywords + meaning (shipping) |
|---|---|---|
| lexical (8) | 8/8 · 100% | 8/8 · 100% |
| paraphrase (8) | 4/8 · 31% | **7/8 · 69%** |
| multi-hop (8) | 8/8 · 60% | 8/8 · **94%** |
| English question, other-language recording (3) | 1/3 | **3/3** |
| same-language, non-English (3) | 2/3 | 3/3 |

Without recency (search alone): paraphrase 2/8 → 6/8, multi-hop 7/8 → 8/8.

**Choices this table made, all from pre-defined variants:**

- **Passage size: short (250–450 characters, 30 s).** At 400–700, multi-hop question M2 lost its
  only answer: meaning hits used the budget keyword hits needed. Short is the only 256-wide variant
  that loses nothing anywhere. Picked on the same 46 questions it is scored on, so the margin is
  one question. The mechanism (budget crowding) is the reason to believe it, not the number.
- **Titles: yes.** At 256 dimensions, titles are the difference between 2/3 and 3/3 cross-language.
- **Width: 256.** The smallest width within one question of 768 everywhere. At 128,
  cross-language falls to 2/3.
- **Fusion: interleave.** Reciprocal rank fusion gives identical results on every row.
- **The rewrite stays.** No recorded rewrites exist to measure `kw+rw` against, so dropping it
  would be a guess. It is the first thing to measure on the device eval.

**Unanswerable questions.** Meaning search returns the topically nearest passages, which for
"What is the budget for the platform migration?" is the platform syncs — the same recordings
keyword search returns for "migration". Best scores: 0.45–0.64 for unanswerable questions, 0.42–0.59
for answerable paraphrases. **They overlap completely, so no similarity floor can separate them.**
The answer prompt's abstention rule is still the guard. The device agent eval should check that
abstention holds with the extra context.

### Host numbers (M-series Mac, CPU, for orientation only)

- llama.cpp b10182 loads `embeddinggemma-300M-Q8_0.gguf` through `spawnEmbedder` with a
  61 MiB compute buffer. 376 eval texts in 4.7 s (80/s).
- Fixture: 444 texts, 690 KB as float16.

### The S23 gate (2026-10-15)

Galaxy S23 (SM-S911B), profile build, on the charger with the screen kept on, one process per
setting. *Footprint* is PSS + SwapPss from `/proc/self/smaps_rollup`; the process starts at ~130 MB.
An "hour" is 376 passages of the eval corpus, about 54,000 characters of speech.

| Repack | Context · batch | Load (PSS) | Peak footprint | RSS high-water | Meeting-hour | Question |
|---|---|---|---|---|---|---|
| on | 2048 · 8 (as first built) | +684 MB | 1,134 MB | 1,456 MB | 16.2 s | 18 ms |
| off | 2048 · 8 | +375 MB | 696 MB | 1,166 MB | 27.8 s | 36 ms |
| **off** | **1024 · 4 (shipping)** | **+371 MB** | **592 · 676 MB** (two runs) | **862 · 905 MB** | **34.9 · 31.8 s** | **41 · 43 ms** |
| on | 1024 · 4 | +677 MB | 992 MB | 1,070 MB | 24.7 s | 29 ms |

- **Phone vs host vectors: 0.9997** worst cosine on the reference sentences, in every run. The
  phone's dotprod build computes the same vectors the eval was scored on.
- **Weight repacking was the memory.** llama.cpp's ARM repack keeps a heap copy of the weights
  (`ModelParams.useExtraBufts`): ~310 MB. Turning it off costs 1.4–1.7× in speed, which this
  workload can spare. **Shipped off** (`EmbedderConfig.repackWeights`).
- **The batch shape was the spikes.** The compute graph is sized for the whole token budget, so
  2048 · 8 spiked RSS ~300 MB above 1024 · 4. Passages are ~100–150 tokens, so 1,024 is plenty.
  **Shipped 1024 · 4.**
- **Against the bars:** a meeting-hour in **32–35 s** (bar: < 60 s). Load **0.37 s**. A question
  in **~42 ms**. 10,000 passages searched in **7.5 ms** (bar: 50 ms; no index needed). Peak
  footprint ~460–540 MB over the starting process. 333 MB of that is the mapped model file, which
  the OS can evict; the resident part is ~110–200 MB. The `EmbedderConfig.memoryEstimate` is now
  160 MB resident + the mapped file, from these numbers. The plan's "~300 MB" bar was written
  before anyone knew a third of the cost would be file-backed. Against resident memory it is met;
  against the whole footprint it is not, and this table is the record of that.
- **An ANR in run 3 was the harness, not the app.** *Input dispatching timed out (Application does
  not have a focused window)*: the test drew no frame, so its window never took focus, and a touch
  on the black screen had nowhere to go. The test now draws a frame first
  (`asr_memory_device_test.dart` has the same shape and the same exposure). No ANR in the rerun.
- **The real app, on the real archive** (one 13-minute recording, 35 passages): read in 6.5 s
  after launch, with the archive scrolled during the read. No ANR, no jank visible.
  *Older recordings* reported it covered.

### The replacement that did not happen (2026-12-25)

The language model moved to LiteRT-LM ([`16-litert-lm-plan.md`](16-litert-lm-plan.md)), and the embedder
was meant to follow so that llama.cpp could go. It was measured, and it stayed (decision M27).

**The question set was grown first.** Strata of eight and three cannot tell two embedding models apart:
the 256-wide variants above differ by one question. 90 questions and six more multilingual recordings
were written from the corpus text alone, before any model embedded a word of them, and then frozen
(`test/support/agent_eval/retrieval_questions.dart`, SHA-256
`c37294b7d65789f74eb120f8b5b2ab6779a2fc6ef1c2ded35f0249e71ac28405`). With the first 30 that is 120:
lexical 20, paraphrase 30, multi-hop 30, cross-lingual 20, same language 20. "Frozen" is a rule, not a
check: no test compares the hash.

**The rule was fixed before measuring.** Replace the shipping model only if overall recall is at least
its own minus 1 point, **and** no group is more than 3 points below it, **and** a meeting-hour embeds in
under 60 s on the dev Mac.

Same measure and settings as above, recency on. Questions with any gold in the prompt, then mean recall
in percent. Apple M3 Pro, 2026-12-25.

| Arm | Lexical | Paraphrase | Multi-hop | Cross-lingual | Same language | Overall | s per meeting-hour |
|---|---|---|---|---|---|---|---|
| Keywords only | 20, 100 | 5, 11.7 | 28, 71.7 | 1, 5.0 | 10, 50.0 | 64, 46.7 | — |
| **A · EmbeddingGemma 300M Q8, llama.cpp, titles, 256 (ships)** | 20, 100 | 27, 78.9 | 29, 92.2 | 18, 90.0 | 19, 95.0 | **113, 90.3** | 11.2 |
| B · EmbeddingGemma 2 text 270M, LiteRT, titles, 256 | 20, 100 | 26, 76.7 | 30, 91.7 | 17, 85.0 | 18, 90.0 | 111, 87.9 | 19.3 |
| C · the same, no titles, 256 | 20, 100 | 28, 84.4 | 29, 83.9 | 17, 85.0 | 19, 95.0 | 113, 88.8 | 19.3 |
| D · the same, no titles, 512 | 20, 100 | 27, 82.8 | 30, 86.1 | 18, 90.0 | 19, 95.0 | 114, 89.7 | 19.3 |
| E · LFM2.5-Embedding-350M, 1024 | 20, 100 | 24, 68.9 | 28, 81.7 | 12, 55.8 | 16, 80.0 | 100, 76.9 | 11.6 |
| F · granite-embedding-311m-multilingual-r2, 256 | 20, 100 | 27, 78.3 | 29, 81.7 | 18, 88.3 | 19, 95.0 | 113, 87.2 | 7.3 |

- **None passed.** D came closest: −0.6 overall, inside the bar, and −6.1 on multi-hop, outside it.
- **It is not proof that A is better.** The 95% bootstrap interval on D minus A overall is −5.1 to +3.9.
  120 questions do not separate them, and an unproven gain does not pay for re-embedding every archive.
- **Meaning search earns more than the first table showed.** Keywords alone answer 5 of 30 paraphrases and
  1 of 20 questions asked in another language; with A it is 27 and 18.
- Closed before the table: EmbeddingGemma 300M as `.tflite` on LiteRT (official files gated, about 0.56 s
  per text and 210 s per meeting-hour on the M3 Pro, one multi-hop passage lost), and
  Qwen3-Embedding-0.6B-LiteRT (its graph expects ready-made token embeddings).
- The keywords and A rows re-run from the tree. The vectors of B to F were not committed.

**The floors.** `semantic_retrieval_test.dart` used to compare the shipping model with keywords only, so a
much weaker embedder would have passed. `shippingFloors` now holds each group to row A, rounded down:
lexical 20 questions and 100%, paraphrase 27 and 78.8, multi-hop 29 and 92.2, cross-lingual 18 and 90,
same language 19 and 95. A deliberate change of model or passage format that passes the rule moves them.
Nothing else should.

### Still to do

1. ~~Reference check~~ **Passed (2026-10-15).** sentence-transformers on the original weights
   (`unsloth/embeddinggemma-300m`, document prompt) against the vectors the app's own runtime makes
   at b10182: worst cosine **0.9996** at 768 and 512, **0.9997** at 256 and 128, over 20 sentences
   in English, German, Spanish, Hungarian, Chinese and Japanese. The dense projections are applied,
   and the pooling and prompts are right. Re-run with `tool/embed_eval_corpus.sh --verify`.
2. ~~The S23 gate~~ **Run 2026-10-15**; see *The S23 gate* below.
3. **Answer-level eval on the device**: does abstention on the unanswerable stratum hold, and does
   `kw+sem` without the rewrite match `kw+rw+sem`?
4. **EmbeddingGemma 2** when `llama_cpp_dart` carries a llama.cpp past #30054 (decision log,
   *Deliberately deferred*). On LiteRT it was measured and did not pass (above); on llama.cpp it is
   unmeasured, and faces the same rule.
