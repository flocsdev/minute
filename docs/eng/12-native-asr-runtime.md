# 12 · Our own sherpa-onnx build: less memory, and the NPU

Status: **proposed, not started.** Written 2026-10-06 from a day of field failures on the Galaxy S23.
The implementation plan, and three corrections that came from reading the sources, are in
[`12-native-asr-runtime-plan.md`](12-native-asr-runtime-plan.md). The biggest: the arena *can* be
switched off from the app (§1 below), so the fork in §5 is now only needed for the NPU.
**Outcome (2026-10-07):** arena off for Qwen3-ASR (decision M16), the guard calibrated, and the NPU
spike a no-go on accuracy and speed. The fork does not happen. Plan §7 has the numbers.
One project, because both halves need the same thing: a sherpa-onnx native library we build
ourselves instead of the one the Flutter package ships. Numbers marked *estimate* are unmeasured.

---

## 1. Why

### The memory problem, measured

Importing a 14-minute file with **Qwen3-ASR 0.6B** selected, on the S23 (8 GB, Snapdragon 8 Gen 2),
debug build:

| Moment | Process memory |
|---|---|
| Decoding the file (transcode isolate) | ~570 MB, flat |
| Recogniser loaded | ~2.5 GB, a jump of ~2 GB |
| 30 s into transcription | 3.1 GB |
| Plateau | ~3.3 GB |
| Killed by `lmkd`, 3½ min in | 709 MB RSS + **2.94 GB swap**, at `oom_score_adj 0` (foreground) |

`dumpsys activity exit-info` showed three foreground `LOW_MEMORY` kills that day, all during a
transcription with Qwen3-ASR. The model is 942 MB on disk. All of the growth is native heap.

**Parakeet TDT 0.6B v3** (670 MB) imported the same kind of file without dying. That is why it is the
recogniser recommended for European languages today.

### Where the memory goes

onnxruntime's **CPU memory arena** is on by default. It pre-allocates, grows in large steps to fit
the largest activations it has seen, and never returns memory to the system. A sherpa-onnx user
reports usage at about **2× the model file** (SenseVoice: 230 MB file, ~450 MB resident), and asked
for a switch to turn the arena off. The request was **closed as not planned**
([k2-fsa/sherpa-onnx#3032](https://github.com/k2-fsa/sherpa-onnx/issues/3032)).

The growth during a long transcription fits an arena sizing up to each new longest segment. That is
the likely explanation, **not yet measured**.

~~There is no way to switch the arena off from the app.~~ **Corrected:** there is. sherpa-onnx's
model config has no dedicated field, and onnxruntime's model-metadata options do not cover the
arena, but sherpa-onnx 1.13.8 accepts a provider string of the form `cpu:/path/to/file.config`,
and that file can set `EnableCpuMemArena=0`, `EnableMemPattern=0` and any onnxruntime session key
(`SessionConfig.<key>=<value>`). The Dart binding passes `provider` through unchanged. No build of
our own is needed for this half. See plan §0.1.

### The NPU

Every recent phone has a neural processor. sherpa-onnx can run some recognisers on **Qualcomm's**
(Hexagon, through Qualcomm's QNN runtime). The prebuilt libraries in the Flutter package are
compiled without that support, so the NPU also needs our own build.

## 2. What exists today

Native libraries the app ships through `sherpa_onnx` **1.13.8**, the version the lockfile resolves.
Decision M2 and the `pubspec.yaml` comment still say 1.13.4. Fix that drift before anything else in
this doc.

| Platform | Package | Files |
|---|---|---|
| Android arm64 | `sherpa_onnx_android_arm64` | `libsherpa-onnx-c-api.so` (4.5 MB), `libsherpa-onnx-cxx-api.so` (0.4 MB), `libonnxruntime.so` (22 MB) |
| iOS | `sherpa_onnx_ios` | `SherpaOnnxC.xcframework` (sherpa-onnx and onnxruntime together) |

The session options are set inside sherpa-onnx's C++ (`sherpa-onnx/csrc/session.cc`), so on Android
**only `libsherpa-onnx-c-api.so` needs rebuilding**. `libonnxruntime.so` ships unchanged, so the
onnxruntime version cannot drift from the one sherpa-onnx was built against. iOS bundles both into
one framework, so the whole framework is rebuilt.

## 3. Phase 0 — cheap fixes, no fork (do these regardless)

These pay off with or without the rest of this doc. The guard in particular is what keeps a phone
that is simply too small from being killed.

1. **Shorter segments for Qwen3-ASR.** Cap VAD segments at 10–12 s for this model instead of
   `VadTuning.maxSpeechDuration` (20 s). The arena only grows to the largest activation it has seen.
   The token limits (`maxTotalLen` 512, `maxNewTokens` 128) were chosen for 20 s, so they still fit.
2. **Recycle the recogniser during long replays.** Every N chunks (*estimate*: 10 chunks, ~5 min
   of audio), `DeferredTranscriber` unloads and reloads the engine at a chunk boundary, which
   discards the grown arena. Costs a model load (~4 s for Qwen3-ASR, measured). Do the cut where a
   gap marker would go, so no utterance straddles it.
3. **Memory guard.** Before loading a recogniser and between chunks, read the process's
   `VmRSS + VmSwap` and the device's available memory. If the next step would not fit, stop cleanly
   with the row left `transcribing` and say so in the tray and on the detail screen (*"This speech
   model needs more memory than the phone has free"*). `InferenceScheduler` already re-probes before
   LLM loads (CLAUDE.md). ASR loads currently are not checked at all.
4. **Per-chunk memory log.** Log `VmRSS`/`VmSwap` after every chunk of a replay. This tells
   "the arena grows and plateaus" apart from "it leaks per segment", and every later phase is
   measured with it.

## 4. Phase 1 — measure the arena (half a day, go/no-go)

On a Mac or Linux box with Python onnxruntime, at the same version as the shipped
`libonnxruntime.so`:

- load the Qwen3-ASR encoder/decoder and the Parakeet v3 encoder with `enable_cpu_mem_arena`
  **on** and **off**;
- run the same 20 s clip, then the same 10 clips in a row;
- record peak RSS and time per clip.

**Go** if arena-off saves **at least a third** of peak memory on Qwen3-ASR, for an acceptable slowdown
(arena-off means a system allocation per run; *estimate*: a few percent). **No-go** at ~10%: Phase 0
is then the whole answer.

## 5. Phase 2 — the fork (Android first)

1. **Build script.** `tool/build_sherpa_android.sh` in the style of `tool/build_llama_aar.sh`. Same
   sherpa-onnx tag as the resolved package, one patch adding `sess_opts.DisableCpuMemArena()` behind
   an environment variable (e.g. `SHERPA_ONNX_DISABLE_CPU_ARENA=1`), so arena-on and arena-off can be
   compared on a device without rebuilding. Build with `SHERPA_ONNX_ENABLE_QNN=ON` from the start (§6).
2. **Delivery.** A vendored copy of `sherpa_onnx_android_arm64` under `native/`, with the rebuilt
   `.so`, wired in through `dependency_overrides`. The same principle as the llama.cpp AAR (decision
   M14): **replace** the shipped library, never add a second copy.
3. **Verification.** `--verify` on a device: the library is in the APK, the Phase 0 per-chunk memory
   log shows the saving, and transcripts are byte-identical to the stock build on the same audio.
4. **Upkeep.** Every `sherpa_onnx` bump means updating the tag in the script, rebuilding and
   re-verifying. Write this into CLAUDE.md the way the llama.cpp rule is written, because a
   mismatched build fails inside the ASR isolate, not at compile time.
5. **iOS.** Rebuild `SherpaOnnxC.xcframework` the same way, once Android has proved the saving.
6. A decision-log entry (**M16**) records the measured saving and the reversal: delete the override
   and the stock library returns.

## 6. Phase 3 — the NPU

### How on-device compilation works

sherpa-onnx publishes Qualcomm NPU models in two forms
([docs](https://k2-fsa.github.io/sherpa/onnx/qnn/run-executables-on-your-phone.html),
[models](https://k2-fsa.github.io/sherpa/onnx/qnn/models.html)):

| Form | Chip-specific? | First start | Later starts |
|---|---|---|---|
| `libmodel.so` | **No** — *"the same `libmodel.so` can run on multiple Qualcomm chips"* | Compiled on the phone, *"about 20 seconds … only in the 1st run"*, writing `model.bin` | *"only about 1 second"* from the cached `model.bin` |
| `model.bin`, prebuilt | Yes — published for SM8350, SM8450, SM8475, SM8550, SM8650, SM8750, SM8850, QCS9100, SA8255, SA8295 | Fast | Fast |

That makes the plan **download one portable model, compile it on the phone, cache it**:

- **Eligibility.** `Build.SOC_MANUFACTURER == "QTI"` (Android 12+). `Build.SOC_MODEL` (e.g.
  `SM8550`) picks the Hexagon runtime libraries; the mapping (SM8550 → V73 and so on) needs checking
  against Qualcomm's list before it is written down as fact. The compile itself is the final test:
  if it fails, record that and stay on the CPU path. Never retry on every launch.
- **Cache key.** Model SHA-256 + `SOC_MODEL` + Qualcomm runtime version. A compiled `model.bin` is
  tied to all three, so an app update that changes the runtime libraries invalidates it.
- **UI.** Settings shows the NPU as a fact about this phone (*"Runs on the Hexagon NPU on this
  phone"*) and the one-time compile as a determinate step with real seconds. That is the *candid*
  rule (`00-system.md`).

### Constraints

1. **Fixed input lengths.** QNN context binaries are compiled for static shapes. (sherpa-onnx calls
   Qualcomm's QNN SDK directly rather than going through onnxruntime's QNN execution provider, so
   that provider's documentation is not the source here; the limit is the same.) sherpa-onnx exports each model at fixed lengths
   (5–30 s). Each VAD segment is padded up to the next length: wasted compute the NPU can afford.
2. **Statically quantised models only** (*"The QNN HTP backend only supports quantized models"*), so
   the existing int8 downloads cannot be reused. NPU models are separate files.
3. **Qualcomm on Android only.** iOS would go through onnxruntime's Core ML execution provider. Whether
   sherpa-onnx exposes that on iOS is **unverified**.
4. **Qualcomm runtime libraries ship in the app**: `libQnnHtp.so`, `libQnnHtpPrepare.so` (needed for
   the on-device compile), `libQnnSystem.so`, and one
   `libQnnHtpV*Stub.so` / `libQnnHtpV*Skel.so` pair per Hexagon generation. sherpa-onnx publishes them
   (`qnn-libs-2.40.0.251030`). **Qualcomm's redistribution terms have not been read yet.** Read them
   before any of this ships.

### Which recognisers exist as portable NPU models

From the [`asr-models-qnn` release](https://github.com/k2-fsa/sherpa-onnx/releases/tag/asr-models-qnn),
listed 2026-10-06:

| Model | Languages |
|---|---|
| SenseVoice (2024-07-17, 2025-09-09) | Chinese, English, Japanese, Korean, Cantonese |
| Parakeet **CTC** 0.6B | English |
| Whisper tiny / tiny.en | many / English |
| Paraformer, Zipformer CTC, X-ASR | Chinese (X-ASR: Chinese + English) |
| ReazonSpeech Zipformer | Japanese |

**Not available:** Parakeet TDT **v3** (the multilingual recogniser that works on the S23 today),
Qwen3-ASR, Whisper base/small, Moonshine. The chip-specific release also has
`parakeet-tdt_ctc-110m`, which is English.

### Steps

1. **Spike (1–2 days)**, on the Phase 2 build: run English Parakeet CTC 0.6B or SenseVoice on the S23's
   NPU. Compare speed (real-time factor), peak memory, battery drain over an hour of audio, and
   transcript accuracy against the CPU path on the same audio. **Go** if it is several times faster or
   clearly lighter at equal accuracy.
2. **Convert Parakeet TDT v3 ourselves**, only if the spike pays off. Done once, on a Linux x86 machine
   with Qualcomm's SDK: static quantisation calibrated on representative speech, fixed lengths,
   exported as a portable `libmodel.so`. sherpa-onnx has done this for two other Parakeet models, so
   there is a path. But re-quantising can cost accuracy, and that has to be measured per language
   before it replaces the CPU model.

## 7. Order

1. Phase 0: shorter segments, recycling, the guard, the per-chunk log.
2. Phase 1: half a day to measure the arena.
3. Phase 2: the fork, built with NPU support on.
4. Phase 3 step 1: the NPU spike.
5. Phase 3 step 2: Parakeet v3 on the NPU, if the spike justifies it.

Each step's measurement decides the next. None of them sends anything off the device. Model and
runtime downloads stay the only network use, verified by size and SHA-256 like every other model.
