# On-device ML stack

Three runtimes: **`sherpa_onnx`** for everything speech, **LiteRT-LM** for everything that writes text,
and **`llama_cpp_dart`** for one job, the vectors behind search by meaning. Each was chosen against
measured alternatives, and the reasoning is recorded here because the choices look arbitrary until you
see the numbers.

---

## 1. Speech — `sherpa_onnx` 2.0.4

Apache-2.0. One runtime covering four jobs that would otherwise need three packages:

| Capability | API |
|---|---|
| Offline (batch) recognition | `OfflineRecognizer` — Whisper, SenseVoice, Moonshine, Paraformer, NeMo, Canary, Qwen3-ASR, Zipformer CTC; token and segment timestamps |
| Streaming recognition | `OnlineRecognizer` + `OnlineStream` — zipformer transducer, paraformer, NeMo CTC |
| Voice activity detection | `VoiceActivityDetector`, `SileroVadModelConfig`, `CircularBuffer`, `SpeechSegment{samples, start}` |
| Speaker embeddings | `SpeakerEmbeddingExtractor` → `Float32List`; `SpeakerEmbeddingManager(dim)` with add/search/verify |
| Offline diarization | `OfflineSpeakerDiarization` (deferred — see §1.5) |
| Punctuation, denoising | `OfflinePunctuation`, `OfflineSpeechDenoiser` |

Platform packages: `sherpa_onnx_ios` (xcframework, 31.2 MB archive) and
`sherpa_onnx_android_arm64` (10.1 MB archive). Note that despite the package name, the Android build
ships `armeabi-v7a` and `x86_64` libraries too — measured in
[01-toolchain.md §5](01-toolchain.md#5-android), which also covers how ABI restriction actually
works here.

### 1.1 The measurement that decided it

Real-device benchmark on a Samsung Galaxy S10 (Snapdragon 855, 2019 — a fair proxy for a mid-range
2026 Android), sherpa-onnx engine, RTF = seconds of compute per second of audio:

| Model | Params | Size | RTF |
|---|---|---|---|
| Moonshine Tiny | 27 M | ~125 MB | **0.05** |
| SenseVoice Small int8 | 234 M | ~240 MB | **0.06** |
| Whisper Tiny | 39 M | ~100 MB | 0.07 |
| Whisper Base | 74 M | ~160 MB | 0.13 |
| Parakeet TDT 0.6B v3 | 600 M | ~671 MB | 0.09 |

The same benchmark measured **Whisper Tiny at 0.55 tok/s through whisper.cpp versus 27.08 tok/s
through sherpa-onnx on the same Android device — a 51× gap.** That single number eliminates
`whisper_ggml` and every other whisper.cpp-via-FFI option on Android, and it's why the app does not
carry a second native inference runtime for speech.

iPhone: an A12X-class iPad reached 37 tok/s on Moonshine Tiny; an A18/A19 is 3–5× that. Expect
**RTF ≤ 0.03 on any iPhone from the last four years.**

Practical consequence: a 30-minute meeting transcribes in roughly **2 minutes on mid-range Android**
and **40 seconds on a modern iPhone**. That comfortably supports "stop recording, put the phone
down, the summary is ready."

### 1.2 Primary path — offline recognizer driven by VAD

The main transcription path is `OfflineRecognizer` over segments cut by Silero VAD. Not the
streaming recognizer.

- Accuracy is materially better than streaming zipformer, and it is also *faster* per second of
  audio.
- VAD produces natural, punctuation-aligned boundaries with real start times — the shape the
  `transcript_segments` table wants. It hears silence, not people, so an utterance it closes can hold
  two voices. Since 2026-12-25 (M29) one of 4 s or more is cut again where the voice changes, and
  **a segment is a piece of an utterance, not always a whole one**: §1.5.
- **The detector hears a louder copy than the recogniser does** (`speech_finder.dart`, `speech_gain.dart`,
  decision M30). It is only asked where speech is; the audio decoded and embedded is the captured one,
  raised by one constant per utterance. How and why: [04-audio-capture.md §2a](04-audio-capture.md#2a-quiet-speech).
- It means the sliding-window overlap machinery is **not needed on the main path**. That machinery
  exists in the parent app because Apple's transcriber had no VAD; carrying it over as the primary
  strategy would be porting a workaround. It was ported once for a streaming tier, never used, and
  removed on 2026-12-27.

### 1.3 Live-preview tier

`OnlineRecognizer` with `streaming-zipformer-en-kroko` (57 MB) runs **concurrently** with the VAD and
drives the live transcript on the recording screen. Its output is provisional: rendered in `slate`,
never persisted. When the VAD closes a segment, the offline result **replaces** that span, settles
to `ink`, and that is what is written to the database.

This two-tier arrangement is what makes the hero screen feel immediate while keeping the stored
record accurate. The user can see the distinction, which is the honest version of the trick.

### 1.4 Model catalog

All downloaded on demand, never bundled. Ten ASR entries now, and two retired ones (`asrCatalog` in
[`model_catalog.dart`](../../lib/core/models/model_catalog.dart)) rather than one model covering
everything — no single family has the language reach and the accuracy and the size.

**The default depends on the language** (`defaultAsrFor`, decision M28): the user's *Spoken language*, or
the phone's own language while that is Automatic. The first of these that covers it and fits the phone:
Parakeet, SenseVoice, Whisper small, Whisper base, Dolphin; SenseVoice if none does. Dolphin is last
because nobody has measured it here: it is for Arabic, Hindi and the like on a phone too small for either
Whisper. Record and import fetch it when
no speech model is on the phone, Settings suggests it first, and Automatic prefers it among the models that
are downloaded. If it is not one of them, Automatic takes the largest that covers the language, and only
when none does, the largest of all.

| Tier | Model | Download | RAM floor | Notes |
|---|---|---|---|---|
| Floor | Moonshine v2 Tiny en (2026-02-27) | 44 MB | none | English only. Two graphs (encoder + merged decoder). The smallest speech model. |
| Tiny | Moonshine Tiny en | 124 MB | none | English only, fastest, weakest. The 4 GB-device option. |
| Small | Moonshine v2 Base en (2026-02-27) | 141 MB | none | English only. Half of v1 Base's size for the same job. |
| Accuracy | Moonshine Base en | 287 MB | none | English only, meaningfully lower WER than Tiny, same four-graph shape. |
| Catch-all | Whisper base int8 | 161 MB | 4 GB | ~99 languages via auto-detect, slower and less exact than the others. Default for the rest of the languages where small does not fit. |
| **Default**, every other language | Whisper small int8 | 375 MB | 5 GB | Same language set as base, lower WER, more than double the size. |
| **Default**, zh/yue/ja/ko, and English under 5 GB | SenseVoice Small int8 (2024-07-17) | 240 MB | none | zh/en/ja/ko/yue, inverse text normalization and punctuation built in. English WER 4.5%. |
| **Retired** | SenseVoice Small int8 (2025-09-09) | 237 MB | none | Garbles English, WER 15.6%: behaves as a Cantonese-tuned model ([07-testing.md §8](07-testing.md#8-measured-results)) |
| Coverage | Dolphin small CTC (2025-04-02) | 250 MB | none | 40 Eastern languages + 22 Chinese dialects — Vietnamese, Thai, Indonesian, Bengali, Urdu among them. CTC only, no autoregressive decoder. |
| **Default**, 25 European languages, English included | Parakeet Ultra 0.6B int8 | 672 MB | 5 GB | Parakeet v3 trained further by Moondream; same architecture and speed. WER on clean read English, Polish and Hungarian 5.8, 6.3 and 11.8%; the other 22 languages are not measured. Writes case, punctuation and digits itself. Not run on a phone yet; v3, the same size, peaked at ~1.0–1.2 GB on the S23. **CC BY 4.0: credit Moondream (`moondream/parakeet-ultra`) and NVIDIA (`nvidia/parakeet-tdt-0.6b-v3`).** |
| **Retired** | Parakeet TDT 0.6B v3 int8 | 670 MB | 5 GB | A poor quantisation: writes invented English over quiet speech in other languages (decision M30, [07-testing.md §8](07-testing.md#8-measured-results)). CC BY 4.0, NVIDIA. |
| Widest | Qwen3-ASR 0.6B int8 (2026-03-25) | 987 MB | 8 GB class | 28 languages + 22 Chinese dialects, automatic language ID. Its makers claim Polish and Hungarian too; over quiet speech it got 82% and 97% of those words wrong, so it is not chosen for them. 0.6B LLM decoder, read into heap. |
| Live preview | streaming-zipformer-en-kroko | 57 MB | — | Never persisted |
| VAD | `silero_vad.onnx` | ~2 MB | — | Always required |
| Speaker (default) | `3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx` | 28.3 MB | — | CAM++ zh-en, 192-dim |
| Speaker | `nemo_en_titanet_small.onnx` | 40.3 MB | — | TitaNet small, 192-dim, faster |
| Speaker (**retired**) | `3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx` | 29.6 MB | — | CAM++ VoxCeleb, 512-dim; measured unable to tell voices apart — see §1.5 |

**Not in the catalog: Cohere Transcribe** (2B, 14 languages, top of the Open ASR leaderboard in
March 2026, official sherpa export). It has no language identification and sherpa refuses every
segment without a language; the app has no spoken-language setting to supply one. Add that setting
first.

**Fallback tier:** `speech_to_text` ^7.4.0 over `SFSpeechRecognizer` / Android `SpeechRecognizer`,
behind the same `AsrEngine` interface. It serves the 4 GB device and the user who won't download
166 MB before seeing the app work. **On Android this may send audio to Google's servers**, so it is
opt-in with an explicit warning — never a silent default. See decision M6 in
[../decisions.md](../decisions.md).

### 1.5 Speaker identity

`SpeakerEmbeddingExtractor` runs on each segment of at least 1 second, on at most 20 s from its
middle, at the one gain its utterance was raised by (§1.2). The resulting `Float32List` goes into the
ported resolver ([06-ported-logic.md §5](06-ported-logic.md#5-speaker-identity-resolution)).

**An utterance is cut where the voice changes before it is decoded** (`turn_splitter.dart`,
`span_transcriber.dart`, decision M29). Inside the ASR isolate, pyannote segmentation, the speaker model
and sherpa's clustering listen to each utterance of 4 s or more; every piece of at least 1.5 s becomes its
own segment, with its own text and embedding. The voice numbers the detector gives are thrown away:
identity stays with the resolver. It runs for live recordings and replays alike, needs the segmentation
file and a `ModelSpec.turnSplitThreshold`, and is off without either. Which it is, is in the log:
`turn splitting on (threshold 0.8)` or `turn splitting off:` and the reason. Not separated: replies under
1.5 s, and people talking at once. Method, results and limits are in
[15-speaker-models-plan.md §6](15-speaker-models-plan.md#6-cutting-an-utterance-where-the-voice-changes).

Do **not** use `SpeakerEmbeddingManager` as the store of record — it is an in-memory native
structure with no persistence. Use it as a hot index rebuilt from the database at session start;
the database is the truth.

**Every threshold is per model and measured** — `ModelSpec.matchDistanceThreshold` (a voice
across recordings) and `ModelSpec.clusterThreshold` (voices within one, for Re-detect speakers),
both from `tool/speaker_eval.dart`, `ModelSpec.turnSplitThreshold` (voices within one utterance)
from `tool/turn_split_eval.dart`, and `ModelSpec.minimumEnrollEvidence`, `minimumEnrollShare` and
`ignoresMixedPieces` (what makes a new voice) from `tool/voice_evidence_eval.dart`, on the sets
`tool/fetch_speaker_eval.sh` builds. A threshold carried across a model swap is worse than none. The plan, the eval and its results are
[15-speaker-models-plan.md](15-speaker-models-plan.md) (decision M22).

**The model that shipped first, CAM++ VoxCeleb, could not tell voices apart.** Its equal-error
rate on the eval set was 39%, and on sherpa-onnx's own speaker test recordings two different
people came out closer than one person's two takes. It is retired: kept in the catalog so its file
is recognised and deletable, never offered, never selected, no threshold. The catalog also said
192-dim; the file is 512.

**Voices are learned per model.** `speakers.embedding` is the running profile in
`speakers.embeddingModelId`'s space; any other space is the mean of the voice's
`speaker_samples` there (`speakerProfilesIn`). A model change therefore forgets nobody who has
samples in the new space, and *Learn voices again* (Settings → Speakers → Voices) writes those
samples from kept audio. Two profiles from different spaces are never averaged, even when they
share a width.

**Re-detect speakers** (offline diarization) is a menu action on a recording with kept audio. It
assembles the chunks on the transcript's timeline (gaps back as silence), runs pyannote
segmentation (**fp32** — the int8 file missed most speech in a real noisy recording) + the selected
embedder + sherpa's clustering, told the speaker count when the user
gives it, and embeds each turn itself rather than relying on samples from capture time. Not told, it
leaves only voices with a share of the recording (M42).

### 1.6 Usage rules

- **`initBindings()` is per-isolate static state.** Call it inside every isolate that touches
  sherpa, as the first thing that isolate does.
- **The API is synchronous blocking FFI.** It never runs on the root isolate.
- Models are 16 kHz only. Audio at any other rate produces plausible-looking garbage rather than an
  error — which is why the resampler in [04-audio-capture.md](04-audio-capture.md) is mandatory and
  unconditional.

---

## 2. Language — LiteRT-LM through `flutter_edge_ai`

`flutter_edge_ai` 2.9.6 and `flutter_edge_ai_litertlm` 1.25.2, MIT, one publisher. Google's LiteRT-LM
runtime over FFI, `.litertlm` files, GPU or CPU. It writes summaries, cleanup, entity extraction and
local Ask (decision M23). llama.cpp stays in the app for the search embedder only: §2.3a, M27.

**Measured through the app on the S23 on 2026-12-25**, on the GPU: load 15.1 s cold and 8.2 s warm,
prefill 282 tok/s, decode 19.4 tok/s, 2.5 GB of which 1.9 GB is graphics memory. The speeds below come
from a throwaway spike the day before; the app's are a little below them, and why has not been
investigated. The rest is in [16-litert-lm-plan.md](16-litert-lm-plan.md) §5.4, and what is still owed
in §6.1. On iOS it has written a summary on an iPad Pro (M1), tried by hand on 2026-12-28; nothing has
been measured there, and no iPhone has run it.

### 2.1 The measurement that decided it

Galaxy S23, 2026-12-24, about 690 tokens in, 128 out, one run each:

| Runtime and model | Prefill tok/s | Decode tok/s | Memory |
|---|---|---|---|
| llama.cpp, MiniCPM5 2B Q4_K_M (October debug build) | 41.9 | 12.6 | +2.7 GB |
| **LiteRT-LM, Gemma 4 E2B, GPU** | **312–317** | **24–25.5** | 2.6 GB, 2.0 GB of it graphics |
| LiteRT-LM, Gemma 4 E2B, CPU | 123.6 | 16.4 | 1.5 GB |
| LiteRT-LM, LFM2.5 1.2B int4, CPU (the GPU refused it) | 121–128 | 30–32 | ~1.5 GB |
| LiteRT-LM, Qwen3.5 2B int8, CPU | 64.3 | 11.9 | 3.4 GB |
| LiteRT-LM, Qwen3.5 2B int8, GPU | killed during load | | |

The llama.cpp row is a different model of similar size. Answer quality was not scored. Loads are slow
and get faster: Gemma 4 E2B took 17.7 s the first time and 7.2 s after that, because the engine keeps
caches (§2.2).

**A LiteRT model is not assumed to work.** Three were tried on the S23's GPU: one ran, one was refused
and one got the process killed. Another phone's GPU may refuse a different one.

### 2.2 The seam, and what the package does on its own

`local_llm_runtime.dart` names no engine. It speaks in messages: `LlmEngineHost.createSession(system,
history, jsonSchema)`, then `LlmSessionHandle.complete(input)`, one user turn at a time. The engine
applies the model's own chat template. `litert_engine_host.dart` is the only file that imports
`flutter_edge_ai`, and four rules live there:

- **A model arrives as a local file.** `installModel(...).fromFile(path)` registers a path and copies
  nothing. The package can download models; Minute never asks it to, so every file is fetched and
  verified by one code path (§3).
- **The GPU is asked for, not assumed.** The package tries the preferred backend and falls back to the
  CPU. `activeBackend` says what ran, and *Measure on this phone* prints it.
- **Decoding is greedy** (`topK: 1`, repetition penalty 1.1). Every job condenses or reproduces text
  that exists.
- **A native session's reply cap is fixed when it opens.** A different cap, or a turn that did not end
  cleanly, opens a new session and replays the finished turns, which is prefill again. Keep one cap
  per session. History that leaves no room for the next turn is dropped; input that does not fit even
  then fails with `LlmInputTooLong`, and summaries and extraction answer it with smaller parts.

**A JSON schema is a request.** Entity extraction asks for one (`entitySchema`). Whether the engine
can hold a reply to it depends on the model, the backend and the phone, so `LlmSchemaException` is an
ordinary answer: `ExtractionSession` goes on in tab-separated lines, and `parseEntities` reads both.

**Two side effects of the package**, both read from its source (2.9.5; the files involved are byte-identical in
2.9.6) and both to be read again on every bump:

- On Android, five seconds after it initialises, it deletes stale partial downloads lying directly in
  Application Support that it does not recognise. Ours are kept in `<support>/model-downloads`, and
  `ModelTransfers` is attached to the OS transfer service before the package starts.
- It writes caches directly into Application Support, named after the model file: 788 MB for Gemma 4
  E2B on the S23. `ModelDownloader.engineCachesFor` counts and deletes them with their model.

**What went with llama.cpp here.** The previous version of this section was about reusing a KV cache:
warming the static prompt while the user was still speaking, and never using a chat class that cleared
the cache on every turn. Both answered a 42 tok/s prefill and a raw-text session. `PrefillSession`,
the prompt templates, the GBNF grammars and local tool calling are deleted (M23, M24).

**No platform-AI tier.** Gemini Nano and Apple Foundation Models were tier 0 until December 2026. The
packages that reach them now carry a cloud path that is off only by default (M25). Do not add them
back without auditing what they can send and what they link.

### 2.3 Models

`llmCatalog` in [`model_catalog.dart`](../../lib/core/models/model_catalog.dart), all pinned to a
Hugging Face revision. The Gemma 4 E2B file on `main` has already changed since the one measured.

| Model | Download | Runs on | For | Loaded cost in the catalog | Measured |
|---|---|---|---|---|---|
| LFM2.5 1.2B Instruct int4 | 0.74 GB | CPU | 6 GB class | 600 MB + 750 MB | Galaxy S23, 2026-12-24 |
| **Gemma 4 E2B** | **2.59 GB** | GPU | **8 GB class, default** | 672 MB + 2,000 MB | Galaxy S23, 2026-12-24 |
| Gemma 4 E4B | 3.66 GB | GPU | 12 GB class | 900 MB + 3,000 MB, an estimate | **Not measured.** Listed, never suggested |

*Loaded cost* is `LlmFootprint`: what the process itself holds, plus what sits outside it (graphics
memory and weight caches). Settings prints the total and either where it was measured or *not measured
yet*. **The S23 is the reference phone, not the ceiling** (M26): larger models are offered to larger
phones, labelled as unmeasured until someone has run them there.

Automatic uses the largest language model on the phone that clears its floor, so a downloaded E4B is
used on a 12 GB phone even though it is never suggested. LFM2.5 is under the LFM Open License, not
Apache: free below US$10M annual revenue, and the entry to re-check before a commercial release.

Fourteen GGUF language models are retired (`retiredLlmCatalog`). They stay in the catalog so that a
file already on a phone is named, counted and deletable. An unfinished download of one is dropped at
launch.

Context is 4096 for every role (`llmContextTokensFor`, M12). Model cleanup is off by default (M13).
**Local Ask is one search and one answer** (`ArchiveAnswerer`, M11); the agent loop runs on the
online tier only (§2.5), and `LocalLlmProvider.startConversation` throws.

### 2.3a Search by meaning — EmbeddingGemma 300M on llama.cpp

`llama_cpp_dart` 0.9.0-dev.12, MIT, pinned exactly, llama.cpp b10182. The only thing in the app that
still runs on it; Android ships the dotprod build of its libraries (M14), and a CPU without dotprod is
refused search by meaning. The engine is spawned with `embeddings: true`, mean pooling, CPU only
(`gpuLayers: 0`, so a backgrounded iOS app can still use it), a 1,024-token context shared by a
batch of up to four passages, and llama.cpp's weight repacking off (it doubled the memory; measured
on the S23, plan §7). `EmbeddingRuntime` owns it; `InferenceScheduler` gives it its own slot,
`ModelSlot.embedding`. It never evicts the LLM, it goes first when the recogniser needs room, and
it is released after five idle minutes. Its work runs inside `withLlm`, so it never overlaps a
decode or a generation. v1 rather than EmbeddingGemma 2 because b10182 does not know
`gemma-embedding2` (decision M15). Vectors are stored at 256 of 768 dimensions, truncated then
re-normalised. Measured results and choices: `docs/eng/11-semantic-search-plan.md` §7.

Moving it to LiteRT was measured on 2026-12-25, and none of five candidates passed the rule set
beforehand (M27, [16-litert-lm-plan.md](16-litert-lm-plan.md) §5.2). A replacement has to pass the same
rule.

### 2.4 Device gating

Probe available memory through `core/memory_probe.dart` (`os_proc_available_memory()` on iOS,
`ActivityManager.MemoryInfo` on Android) **before every model load**, and gate features by total RAM:

| Device class | Local language model | Local Ask |
|---|---|---|
| 12 GB and up | Gemma 4 E2B suggested; E4B offered, not measured | One search, one answer |
| 8 GB | Gemma 4 E2B | One search, one answer |
| 6 GB | LFM2.5 1.2B | One search, one answer |
| 4 GB | None. Rule-based cleanup still runs | **Not offered.** FTS5 keyword search and the online routes instead |

The floors are written in the bytes a phone reports, which is less than it is sold with: 4.8, 6.8 and
10.8 GB (`model_catalog.dart`). `AgentTier` shapes the online loop only.

Refusing with a clear message beats being killed by the OS — a killed process loses the recording
in progress. Honesty here is a feature, not an apology.

**One model at a time, on every tier** (decision M17). Recording, replay and diarization each take
`InferenceScheduler.claimRecogniser()` before they reserve the recogniser and release it when the
recogniser's work ends — before cleanup, which needs the LLM. No LLM job starts while a claim is
held; it is refused as `outOfMemory`, which the summary queue reads as "owed, try later". An idle
recogniser is unloaded when the LLM needs room; the tiers only decide what may *stay* resident
while idle (≥8 GB: both, if they fit together, below). Cleanup never runs during the recording; the code path that
could (`cleanDuringRecording`) is deleted.

**The live check** (`MemoryReading.fits`, decision M18). iOS: resident half × 1.35 and the whole
load within `os_proc_available_memory`. Android: the resident half within `availMem − threshold`
(no multiplier — the threshold already is the margin), never below 300 MB, and the whole load within
60% of total RAM. A model already loaded is not probed for again. For a language model the resident
half and the rest come from its catalog footprint (§2.3), not from a formula.

**Two models together** (`MemoryReading.fitTogether`, decision M41). The check above looks at one model,
and on an 8 GB Android phone each of two can pass it alone. So on the ≥8 GB tier a model is loaded beside
others only while the sum of their costs, plus the 300 MB floor, is within the same 60% of total RAM. The
sum is the incoming model and whatever the other slots hold: the language model, the search model, and the
recogniser with the turn splitter loaded beside it. When it does not fit, the other model is unloaded first,
as on the 6 GB tier. In MB, from the catalog's figures, with CAM++ as the speaker model:

| Phone | At most, together | Pair | Sum | Both stay |
|---|---|---|---|---|
| Galaxy S23, reports 6.91 GB | 3,943 (4,243 − 300) | Gemma 4 E2B + Parakeet, the defaults | 4,198 | **No** |
| | | Gemma 4 E2B + Qwen3-ASR | 4,329 | No |
| | | Gemma 4 E2B + SenseVoice | 3,291 | Yes |
| | | LFM2.5 1.2B + Qwen3-ASR | 3,007 | Yes |
| 12 GB, reports 10.8 GB or more | 6,335 (6,635 − 300) | Gemma 4 E4B + Qwen3-ASR | 5,557 | Yes |

- **The search model never costs the language model its place.** When three are too many, the idle recogniser
  goes, whichever of the other two is being loaded.
- **A model counts from the moment its load is granted**, not from when it is done: Gemma takes 7 to 18 s to
  load, right after a recording, and the next one often starts in that time. Every load of the language model
  and the search model goes through `InferenceScheduler.loadInto`, inside `withLlm`. A load that fails gives its
  cost back. A load cannot be stopped, so a replay or an import, which need the model gone on every tier, wait
  for the job that is loading it and then have it unloaded.
- **Record does not wait.** A language model that is loading or generating cannot be unloaded, and when the
  recogniser does not fit beside it the recording is captured now and transcribed after. On the 6 GB tier the
  recogniser still loads beside it, as before.
- **iOS has no such rule and needs none.** `os_proc_available_memory` is what this process may still allocate,
  so a loaded model is already out of it, and adding its cost would count it twice. Android's `availMem` is the
  whole phone's, and the 60% is a share of the total, which nothing loaded is taken from.
- **Separating speakers and learning voices are not in the sum in full.** They load models of their own while
  the recogniser may still be loaded, and are counted in its place, not beside it.
- The log says when a pair is declined, on `minute.inference`: `not to be loaded together: llm 2672 MB + asr
  1526 MB, of 4243 MB with 300 MB to spare`.

**Measured, not guessed** (decision M19). Settings → Models → a language model → *Measure on this
phone* runs a cold load, a fixed prompt and 128 tokens through the scheduler, and prints load time,
prefill and decode speed, the backend that ran, the process's peak growth and, on Android, the graphics
memory it took, beside the footprint above. `/proc` does not show graphics memory, which for Gemma 4
E2B is three quarters of the cost.

### 2.5 Online tier

One online model, from one provider at a time (decision M36). `AgentLoop` runs it for Ask over the
`LlmProvider` interface, and it can write summaries as well (below). Opt-in, keys in
`flutter_secure_storage`, and the Privacy screen states what leaves the device while it is on.
*Automatic* uses it only on a phone with too little memory for a model of its own, and only when it is
fully set up. `onlineRouteProvider` is the one place that says whether Ask uses it and with whom. Ask
never falls back to another route: what is missing or unreachable is said.

The providers are one enum, `OnlineProvider`. **Read on 2026-12-27 in each provider's own documentation;
each address was also asked once without a key, which is what the last column says:**

| Provider | Base address | Models | Without a key |
|---|---|---|---|
| Anthropic | `https://api.anthropic.com/v1` | `GET models`, `x-api-key` and `anthropic-version`; 20 in a page unless told otherwise, the next with `after_id` | 401 |
| OpenAI | `https://api.openai.com/v1` | `GET models`, `Authorization: Bearer`; up to 10,000 in a page, the next with `after`. Lists models of every kind | 401 |
| OpenRouter | `https://openrouter.ai/api/v1` | `GET models/user`, `Authorization: Bearer`; all of them when no limit is given | 401. **`GET models` answers 200 without one**, so it cannot check a key |
| My own server | entered by the user | `GET models`, a key only if it wants one | |

Sources: platform.claude.com/docs/en/api/models/list, developers.openai.com/api/reference/resources/models/methods/list,
openrouter.ai/docs/api/reference/authentication and its *List models* and *List models filtered by user
provider preferences* pages. OpenRouter hands a question on to the company that runs the model
(openrouter.ai/docs/guides/privacy/provider-logging), and Privacy says so. No provider has been called
with a real key.

**Which models there are is the provider's to say** (decision M38). `OpenAiCompatibleClient.models` asks
all four, Anthropic included, follows `has_more` and `last_id`, and returns `ListedModel`s. A page that
fails fails the list: half of one would say that a model is gone. No id is written in `lib/`, and
`listed_model_test.dart` looks for one. What each of them says about a model, read on 2026-12-27:

| Provider | Name | Date | Tool calling |
|---|---|---|---|
| Anthropic | `display_name` | `created_at`, when it was released; the epoch when that is not known | not stated |
| OpenAI | none, the id alone | `created`, when it was made | not stated, nor which can chat |
| OpenRouter | `name` | `created`, when it was **added to OpenRouter** | `supported_parameters` has `tools` or not |
| My own server | none | `created` is ignored: the file's date on Ollama, the time of the request on llama.cpp | not stated |

OpenRouter also gives `endpoints`, the paths that serve a model. One without `/chat/completions` (its
batch variants) is left out. Its public list had 496 models that day, 439 of them with `tools`, and was not
in order of date. Sources beside the ones above: openrouter.ai/docs/guides/overview/models and
openrouter.ai/openapi.json, docs.ollama.com/api/openai-compatibility, `server-context.cpp` in llama.cpp.

The list is fetched by `OnlineController` when the Online model screen opens with a complete key or
address (`look`), on *Check*, and after a new key or address; it is kept in memory only. The name of a
chosen model is stored under its id (`PreferenceKey.onlineModelName`).

**Summaries and the Index read** (decision M37). Off by default and separate from Ask.
`onlineSummaryRouteProvider` says who is sent transcripts; `findOnlineWriterProvider` gives the services
an `OnlineWriter`, or null, and is asked again before every request. `SummaryService` and `IndexService`
use the prompts, the parts and the parsers they use on the phone, reserve nothing from
`InferenceScheduler`, and hold no claim: no local inference runs. A failure falls back to the phone, never
the other way. `SummaryPlace` says where one summary is asked for: `automatic` follows the setting and is
what the queue uses, `phone` and `online` are the two actions in a recording's menu and ignore it.
`summaryReadinessProvider` is what to ask before a summary; `llmReadinessProvider` is about
the phone alone and stays the question for cleanup and for the prose of an Index entry.

**What reads a recording for the Index**, and where (decisions G15, G21):

| | Reads | Online |
|---|---|---|
| `readOwed`, the end of `runTranscriptFollowUp` | the new recording and at most two older ones | when Online summaries is on |
| `catchUp`, with the app in front | all that is owed, newest first, no prose | **never**: where reading would go online it does nothing |
| `run`, the *Update* button | all that is owed, then the prose, on the phone | when Online summaries is on, after a question that says how many are sent |

All three share one lane, one job at a time, and stop at the next excerpt for Record. `catchUp` also makes way
for the other two and for an entry somebody opened, and asks `mayCatchUpNow` before every excerpt.

| | Text in one request | Why |
|---|---|---|
| Anthropic, OpenAI, OpenRouter | as for a 64,000-token context, about three and a half hours of speech | Half of what their usual models read, for languages that spend a token on every character. A refusal as too long (413, or a 400 that says so) halves the parts, as a too-long input does on the phone |
| My own server | as for 4,096, what the phone's model gets | Its context is unknown, and Ollama cuts the start off without saying so. The model sheet asks for 8,000, which leaves half for a model that thinks |
| The Index read, anywhere | 6,000 characters | The prompt asks for eight names at most from each excerpt |

What a refusal means for a summary that is owed (`OnlineFailures.refused`):

| | Kind | Spends one of the three attempts |
|---|---|---|
| 401, 402, 403, a 404 for the model, a redirect, a key that cannot be read | `needsSetup` | no; tried again when the setup changes (`AppShell`) |
| 429, 529, 502 to 504, and 500 from a provider in the list | `serviceBusy` | no |
| No answer, a bad certificate, an address without the API | `networkUnavailable` | no |
| 400, 413 after the smallest parts, 422, 500 from an own server, an unusable reply | `engineFailed` | yes: it may fail at this text every time |

The reply cap is 16,000 tokens (`OnlineWriter.replyTokens`), far more than a summary, because the
thinking of Claude and of reasoning models counts against it.

**Anthropic.** `AnthropicProvider` over Dio: `POST /v1/messages` with SSE streaming,
`anthropic-version: 2023-06-01`, and `cache_control: {"type": "ephemeral"}` on the system block.

**All the others** (decision M35). `OpenAiCompatibleProvider` over the Chat Completions API. For the
user's own server (LM Studio, Ollama or llama.cpp on their computer, or another hosted service) there are
three values: a base address, an optional key, and a model id picked from its list or typed.
Every request, that one included, passes `refusalFor` (`server_address.dart`): `https` anywhere, `http`
only on the user's own network, which includes 100.64.0.0/10, the range Tailscale gives out. Redirects
are not followed, because they would be a way around it. The key is stored per origin, so a new address
never receives the old one's key. Over Tailscale use the 100.x address or the short name of the computer:
its full name (`studio.example.ts.net`) has dots, so `http` to it is refused.

**`refusalFor` is the only thing that decides about plain HTTP, and that rests on reading the engine.**
`usesCleartextTraffic` stays `false` and there is no App Transport Security exception, so native code (the
downloader, the plugins) stays on `https`. Dart's sockets are expected to ignore both. Read on 2026-12-27
in the source of the engine this app builds with (Flutter `ab2912035e1`): `hooks.dart` can refuse `http`
in `dart:io`, but only when told to, and neither platform tells it.
`FlutterApplicationInfo.java` carries an empty policy, and `FlutterDartProject.mm` sets
`may_insecurely_connect_to_all_domains = true` with the comment *"Disabled in #72723. Re-enable in
#54448"*. **It has to be confirmed on a phone against a server at home** ([07-testing.md](07-testing.md)
§8, *A server at home*), and looked at again on a Flutter upgrade: if that check comes back, a server at
home stops answering. iOS asks for access to the local network whatever the socket, which is what
`NSLocalNetworkUsageDescription` is for.

What is sent is what they all take. **Read in documentation and source in December 2026; no server was
called with a question:**

| | What it says | Where |
|---|---|---|
| Ollama | Takes `tools`, `max_tokens` and `stream_options.include_usage`; ignores the key; refuses a replayed tool call whose arguments are not JSON; puts thinking in `reasoning` | docs.ollama.com/api/openai-compatibility, `openai/openai.go` |
| LM Studio | Lists `max_tokens`; `stream_options` since 0.3.18; later chunks of a tool call carry a null id and name; a call it cannot parse arrives as text; a path without `/v1` answers **200** with `{"error": …}` | lmstudio.ai/docs (OpenAI compatibility, tools, authentication), changelog |
| llama.cpp server | `/v1/models`, `--api-key`; `--jinja` for tools | its README |
| OpenAI | `max_tokens` is deprecated and refused by the reasoning models | openapi.yaml |
| DeepSeek | `reasoning_content` has to come back with a tool result | api-docs.deepseek.com |
| Gemini, compatible endpoint | A thought signature in `extra_content` has to come back | **forum and GitHub reports only** |

So no `max_tokens` (no field for it that all accept) and no `stream_options` (nothing shows the counts)
is sent. `extra_content` and `reasoning_content` are echoed back when a server sends them.

**The model has to call tools.** When a server refuses the `tools` parameter, or the answer is a tool
call written as text, the user is told to choose a model that supports tool calling. There is no parser
for calls written as text. The model sheet advises a context of 8,000 tokens or more: that is an
estimate from the size of the prompt and a few tool results, not a measurement.

**Android 17.** With `targetSdk` 37 an app needs the `ACCESS_LOCAL_NETWORK` runtime permission to
reach the local network, raw sockets included, and a refused connection looks like a timeout
(developer.android.com/privacy-and-security/local-network-permission). At 36 it is granted with
`INTERNET`. Raising `targetSdk` has to add the request, or a server at home stops answering.

---

## 3. Model download and verification

Every model file is fetched at runtime and verified in two tiers — the pattern is ported and
specified in [06-ported-logic.md §7](06-ported-logic.md#7-two-tier-model-verification).

- Cheap tier: exact byte-count match. Fast enough to run on every settings-screen render.
- Full tier: streaming SHA-256 in 4 MB chunks, run before first load. Mismatch deletes the file.

Downloads run in the OS, not in the app (decision M10): background `URLSession` on iOS, WorkManager's
user-initiated data transfer on Android. They continue with the screen locked, retry and resume a
dropped connection on their own, and survive the app being suspended; one finished while the app
was dead is picked up and verified at the next launch. `ModelTransfers` owns every download — a
second request for the same model joins the job in flight — coalesces progress to a few updates a
second for the one row that shows it, and runs the full-tier hash once, on a background isolate. A
model the `models` table records as verified is never hashed again. Real byte counts, cancellable.
Progressive by feature: Record
fetches only the voice activity detector and the *selected* recogniser — the default for the language
(§1.4) when nothing is downloaded or chosen — and the LLM only when the user first asks for a summary or an answer.
Speaker models are a Settings download; a deleted model is never fetched again behind the user's
back. Selection follows the files on disk (`ModelRegistry.changes`), so a recogniser downloaded or
deleted mid-session is what the next recording uses, without a restart. A corrupt 2.6 GB file that only
fails when the engine opens it is a terrible experience, and the verifier exists to make that impossible.

On Android a file that is still arriving is kept in `<support>/model-downloads`, not directly in
Application Support, because the language engine's package clears stale partials from there (§2.2).
