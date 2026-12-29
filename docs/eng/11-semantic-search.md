# 11 · Semantic search for Ask (EmbeddingGemma 2)

Status: **built, 2026-10-07, with EmbeddingGemma v1** (decision M15); device gate passed 2026-10-15;
EmbeddingGemma 2 measured on LiteRT on 2026-12-25 and not adopted (M27). Written
2026-10-06 as the proposal and kept as it was. Where it turned out differently, the implementation
plan says so: [`11-semantic-search-plan.md`](11-semantic-search-plan.md). In short: the pinned
llama.cpp cannot load v2, so v1 ships (§0.8 there); the embedder needs its own engine and residency
slot and shares only the LLM's queue, which corrects §3 below (§0.1 there); passages are ~250–450
characters, not 45–60 s, because the Ask prompt is shared (§7 there).

---

## 1. The problem

Local Ask finds its context with words, not meaning (decision M11): an FTS5 keyword query, one
model-written rewrite of the question, and the most recent recordings included unconditionally.
Recency is in there because *"what was the last meeting about"* shares no words with any meeting.
The same gap hurts every question phrased differently from how it was said:

- *"when did we talk about money problems"* does not match a meeting where someone said *"the
  budget is over by forty thousand"*;
- *"who's worried about the launch"* does not match *"I don't think we'll make the date"*.

Retrieval is the ceiling on everything downstream. If the right minute is never in the context, no
prompt and no model can answer from it (`test/support/agent_eval/retrieval.dart` says the same at
more length).

## 2. The model

**EmbeddingGemma 2**, released by Google on 2026-10-06
([announcement](https://blog.google/innovation-and-ai/technology/developers-tools/embeddinggemma-2/)).
Apache 2.0.

| | |
|---|---|
| What it does | Embeddings — vectors for search, retrieval and routing. **Not transcription.** |
| Size | 740M in all, modular: **270M for text only**, plus optional vision (170M) and audio (300M) encoders |
| Memory (Google's figure, quantised, Pixel 11 Pro) | ~191 MB for text only · ~567 MB with every encoder |
| Context | 8K tokens (or ~5.5 min of audio) |
| Dimensions | Matryoshka: the vector can be truncated to a fraction of its width with graceful loss |
| Runtimes | llama.cpp, LiteRT, MediaPipe, transformers.js, and others |

Only the text model is in scope. The audio encoder produces vectors, not words. It cannot replace
the recogniser, and embedding audio directly would duplicate what the transcript already carries.

## 3. Why it fits this app

- **No new runtime.** `llama_cpp_dart` 0.9.0-dev.12 already exposes `embed()` and `embedBatch()` on
  its engine (`lib/src/isolate/engine.dart`). The model would load through the same runtime and the
  same `InferenceScheduler` LLM slot as summaries (the CLAUDE.md rule).
- **Small enough to swap.** ~190 MB *estimate* loads and unloads around the summary model, rather
  than competing with it for residency.
- **Nothing leaves the device.** Embeddings are computed and stored locally. The only network use is
  the model download, verified by size and SHA-256 like every other model.
- **Storage is already designed.** Decision D3 stores float32 vectors as raw little-endian BLOBs,
  always with `embeddingDim` and `embeddingModelId`. That model id is what lets a later embedder swap
  invalidate old vectors instead of silently comparing across vector spaces.

## 4. Sketch

**What gets embedded.** Passages, not segments. A VAD segment is a few seconds and too small to carry
a topic. A passage is ~45–60 s of consecutive transcript, cut on segment boundaries, overlapping by
one segment. Each summary note is embedded as its own passage too: summaries are the densest
statement of what a minute was about. *Estimate:* ~60–80 passages per hour of speech.

**When.** After a recording is `ready`, as a per-row work queue (an `embeddedAt` column), the same
shape as `indexedAt` and `summaryPendingSince` (D6), so it survives the process being killed.
Drained only when no ASR or LLM work is running. Re-embedding one recording is an `UPDATE`.

**Storage.** A `passage_embeddings` table: `recordingId`, `startMs`, `endMs`, `noteId?`, `vector BLOB`,
`dim`, `modelId`. **No column may be named `text`** (CLAUDE.md). *Estimate* at 256 dims × float32:
1 KB per passage, so ~70 KB per meeting-hour and ~70 MB for 1,000 hours. Int8 quantisation would
quarter that if it ever matters.

**Search.** Brute-force cosine similarity, in an isolate, over every vector. 60k passages × 256 dims
is ~15M multiply-adds, which is milliseconds. No vector index until a measurement says one is needed.

**Fusing with keywords.** Keep FTS5. Run both, merge with reciprocal rank fusion
(`score = Σ 1/(60 + rank)`), then apply `ArchiveAnswerer`'s existing excerpt budget. Keywords still
win on names, numbers and exact phrases, which embeddings blur.

**Questions get their own prefix.** EmbeddingGemma uses task prompts (a query prefix vs a document
prefix). Use the ones from the model card exactly; mixing them up costs recall and raises no error.

## 5. Open questions — answer these first

1. **Does the pinned llama.cpp load it?** `llama_cpp_dart` pins llama.cpp b10182, held back on
   purpose (two measured CPU regressions on the S23, see the `pubspec.yaml` comment). EmbeddingGemma 2
   came out after that pin and may need a newer architecture. If it does, a bump means rebuilding
   the dotprod AAR (`tool/build_llama_aar.sh`, decision M14) and re-measuring those regressions. That
   could be the largest cost of the whole feature.
2. **Is there an official GGUF?** Pin its SHA-256 the way `model_catalog.dart` does. Unofficial
   uploads are not pinned (the precedent is M8, where unofficial Qwen3-ASR exports were refused).
3. **Which dimension?** Measure recall at 768, 256 and 128 on the eval corpus. Matryoshka makes this
   a truncation, not a new model.
4. **Multilingual quality** in the languages users actually record in. The archive is not English-only.

## 6. What "done" means

- **Recall@10 rises** on `test/support/agent_eval/` (`retrieval.dart`, `questions.dart`) against the
  keyword-only baseline in `rag_baseline.dart`, measured with the same corpus and questions.
  Paraphrased questions are the target. Exact-phrase questions must **not** regress.
- **The S23 device gate** (`07-testing.md`, profile build): embedding an hour of transcript takes
  under a minute *estimate*, peak native memory stays under ~300 MB *estimate*, and nothing runs at
  the same time as ASR.
- **Settings shows it** like every other model: its size, its download, and *not compatible with this
  device* when it does not fit.
- A decision-log entry (search, as **M15**) records what was measured and what it costs to reverse.

## 7. Not in scope

- The audio and vision encoders.
- Embedding Ask's own history (D7 keeps answers out of the agent's reach; the same reasoning applies).
- Letting the Anthropic tier use these vectors. Its retrieval can stay as it is.
