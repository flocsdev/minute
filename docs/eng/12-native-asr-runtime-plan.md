# 12a · Native ASR runtime: implementation plan

Status: **done, 2026-10-07.** Steps 0–3 are implemented. Step 2 is measured (§7, decision M16):
Qwen3-ASR loads with the arena off, and everything else keeps sherpa's defaults. Steps 4–5 were
not needed, because the growth was the arena and it plateaus. The step 6 NPU spike was a
**no-go**, so steps 7–8 do not happen (§7 says when to revisit). Written 2026-10-06 against
[`12-native-asr-runtime.md`](12-native-asr-runtime.md) and the code as of `45257ca`. Read that doc
first: this one does not repeat its *why*, it says what to build, in which files, in what order,
and what each step has to measure before the next one starts.

---

## 0. What reading the code changed

Five findings from reading the sources. The first one changes the shape of the whole project.

### 0.1 The arena can be switched off today, from Dart, with no fork

Doc 12 §1 says *"There is no way to switch the arena off from the app"*. For the version we ship,
that is wrong. `sherpa-onnx/csrc/session.cc` at tag **v1.13.8** (the version the lockfile resolves)
accepts a provider string of the form `provider_name[:config_path]`. The file has one `key=value`
per line and is read by `GetSessionOptionsImpl`:

```
EnableCpuMemArena=0         → sess_opts.DisableCpuMemArena()
EnableMemPattern=0          → sess_opts.DisableMemPattern()
SessionConfig.<ort key>=v   → sess_opts.AddConfigEntry("<ort key>", "v")
DEBUG=1                     → logs every key it read, to logcat
```

The shipped `libsherpa-onnx-c-api.so` contains these strings (`strings … | grep EnableCpuMemArena`).
The Dart binding passes `OfflineModelConfig.provider` to C unchanged (`offline_recognizer.dart:263`).
Qwen3-ASR (`offline-qwen3-asr-model.cc`), the NeMo transducer and Silero all build their sessions
through `GetSessionOptions(config)`. So **`provider: 'cpu:/path/to/ort-cpu.config'` turns the arena
off on Android and on iOS, from one line in `buildOfflineModelConfig`.**

That moves Phase 1 (measuring the arena) onto the phone itself, with no Python stand-in, and it
removes the reason Phase 2 existed. The only reason left to build sherpa-onnx ourselves is the NPU.

Two traps in that code path. Both are covered in §2.2:

- **A config path that does not open calls `SHERPA_ONNX_EXIT(-1)`.** That is a process exit, not
  an exception, so it kills a recording in progress. The file has to exist before we pass the path.
- Qwen3-ASR sets `is_cpu_provider_` by checking `provider == "cpu"`, and `"cpu:/…"` fails that
  check. The flag only gates a CUDA path (`!is_cpu_provider_ && IsCudaProvider(...)`), so today it
  does nothing. Other model families may compare the string the same way, so every catalog
  architecture gets a device test (§2.2, step 6).

### 0.2 The arena is one suspect among several

Going from 942 MB on disk to +2 GB at load is more than an arena that grows with activations.
Two other ONNX Runtime defaults duplicate the weights, and the config file can switch off both:

- **Weight prepacking.** The CPU kernels keep a second, re-laid-out copy of the weights of
  int8/fp32 MatMul nodes. Key: `session.disable_prepacking`.
- **Weights allocated in the arena.** Weights (*initializers*) come out of the arena too, and its
  default growth strategy rounds requests up to the next power of two. Key:
  `session.use_device_allocator_for_initializers`.

Both key names come from `onnxruntime_session_options_config_keys.h`. Check them against the header
of the onnxruntime version we ship (`strings` on `libonnxruntime.so` reports 1.28.2; confirm that)
before relying on them. Phase 1 below measures all of these, one at a time.

### 0.3 sherpa-onnx's NPU path does not go through onnxruntime

Doc 12 §6 cites the onnxruntime QNN execution provider's restrictions. sherpa-onnx does not use
that provider. `provider == "qnn"` goes to its own `*Qnn` implementations
(`offline-recognizer-impl.cc:189`), which call Qualcomm's QNN SDK directly with `libmodel.so` /
`model.bin`. Three consequences:

- The NPU path and the arena setting are **independent**. Neither one needs the other.
- The fixed-input-length limit is real, but it comes from QNN context binaries, not from
  onnxruntime. The conclusion in doc 12 holds; its source does not.
- At 1.13.8 the QNN settings (`qnn_config.backend_lib`, `system_lib`, `context_binary`) exist in
  the C++ config but **not in `c-api.h` and not in the Dart package**. Adding them changes C struct
  layouts. The Dart package then has to change in step, and the iOS framework has to be rebuilt to
  the same layout even though iOS has no NPU (§4.2). That is a much bigger fork than doc 12 assumed.

### 0.4 ASR loads bypass `InferenceScheduler`

`DeferredTranscriber._run` calls `engine.load` directly (`deferred_transcriber.dart:244`), and so
does the live path. Only diarization reserves the ASR slot (`diarization_service.dart:94`). On top
of that, `reserve()` frees the other slot only in one direction: an LLM reservation unloads ASR on
the sequential tier, but an ASR reservation never unloads the LLM. So an import can start
Qwen3-ASR while MiniCPM5 2B is still resident from a summary, which was the state on the S23 on
the day of the kills.

### 0.5 Recycling the recogniser needs no gap marker

Doc 12 §3.2 says to cut *"where a gap marker would go, so no utterance straddles it."* It does not
have to. The VAD, `VadTimeline` and `PreRollBuffer` belong to the engine, not to the
recogniser, and `feedFile` decodes synchronously. Between two `feedFile` calls the recogniser holds
no state. Freeing it and rebuilding it there, with the VAD left alone, gives a transcript
byte-identical to the one without the recycle. No marker, no cut.

---

## 1. Restructured order

| # | Step | Cost | Depends on | Decides |
|---|---|---|---|---|
| 0 | Housekeeping: version drift, doc 12 corrections | 1 h | — | — |
| 1 | Process-memory instrumentation + per-chunk log | ½ day | 0 | everything after it is measured with this |
| 2 | ORT session config switch + on-device matrix | 1½ days | 1 | whether 4–5 are needed at all |
| 3 | ASR through the scheduler + memory guard | 2 days | 1 | — (ships regardless) |
| 4 | Per-model segment cap | ½ day | 2 | only if 2 leaves Qwen3-ASR over budget |
| 5 | Recogniser recycling | 1 day | 2 | only if 2 leaves a growth curve that does not plateau |
| 6 | NPU spike, outside the app | 2 days | — (parallel) | whether 7 happens |
| 7 | Own sherpa-onnx build with QNN | 1–2 weeks | 6 = go | — |
| 8 | Parakeet TDT v3 on the NPU | 1–2 weeks | 7 | — |

Steps 1–3 ship together as one PR. Step 6 needs nothing from the app and can run on the bench
while 1–3 are in review.

---

## 2. Steps 0–5: the CPU path

### Step 0 · Housekeeping

- `pubspec.yaml:30`: comment and constraint say `^1.13.4`, lockfile resolves **1.13.8**. Set
  `sherpa_onnx: ^1.13.8` so the config-file feature cannot silently resolve away. Update M2 and
  the two 1.13.4 references in M8.
- Doc 12: correct §1 "Where the memory goes" (0.1), the onnxruntime QNN citation in §6
  constraint 1 (0.3), and add `libQnnHtpPrepare.so` to §6 constraint 4. sherpa-onnx's own phone
  instructions push it, and on-device compilation needs it.

### Step 1 · Instrumentation

**New: `lib/core/process_memory.dart`**

```dart
class ProcessMemory {
  final int rssBytes, swapBytes, pssBytes, swapPssBytes, peakRssBytes;
}
abstract interface class ProcessMemoryReader { Future<ProcessMemory?> read(); }
```

- `ProcSelfReader` (Android): parses `/proc/self/smaps_rollup` (`Pss`, `SwapPss`, `Rss`, `Swap`)
  and `/proc/self/status` (`VmHWM`). Plain `dart:io`: no platform channel, works from any
  isolate, no Riverpod (CLAUDE.md, isolate-facing code). One read per 30 s chunk costs nothing
  measurable.
- **Log PSS + SwapPss, not just VmRSS + VmSwap.** zram swap is compressed, so `VmSwap` overstates
  physical cost by about 2–3×. `SwapPss` is what each page is really charged. Log both: the doc's
  figures used RSS+Swap, and later numbers have to be comparable with them.
- iOS: returns `null` for now. When needed, add `phys_footprint` (from `task_vm_info`) to the
  existing `dev.flocs.minute/memory` channel in `AppDelegate.swift`.
- Test: `test/core/process_memory_test.dart` parses a captured `smaps_rollup` fixture.

**Edit: `DeferredTranscriber`**: constructor-inject `ProcessMemoryReader?` and `MemoryProbe?`
(wired in `bootstrap.dart:436`). Log one line after `engine.load` and after every `feedFile`:

```
asr: chunk 12/28 pss 1843 MB swapPss 410 MB rss 1702 MB swap 1210 MB hwm 2210 MB avail 1.9 GB
```

Local log only, nothing leaves the device.

**Measurement discipline:** every number from here on comes from a `flutter run --profile` build
on the S23, started cold, with the same 14-minute file and no LLM resident. The doc 12 figures come
from a debug build. Native heap does not depend on the JIT, but the Dart heap does, and so do the
transcode isolate's copies. Re-take the baseline in profile before comparing anything against it.

### Step 2 · ORT session config switch (this is the old Phase 1 and Phase 2)

**New: `lib/features/capture/asr/ort_session_profile.dart`**: pure, no FFI:

```dart
enum OrtSessionProfile { stock, arenaOff, arenaOffNoPattern, lean, leanest }

/// The file sherpa reads. `stock` returns null: no file, provider stays 'cpu'.
String? renderOrtConfig(OrtSessionProfile profile);
```

| Profile | Contents |
|---|---|
| `stock` | *(no file, `provider: 'cpu'`)* |
| `arenaOff` | `EnableCpuMemArena=0` |
| `arenaOffNoPattern` | + `EnableMemPattern=0` |
| `lean` | + `SessionConfig.session.use_device_allocator_for_initializers=1` |
| `leanest` | + `SessionConfig.session.disable_prepacking=1` |

**Writing the file, and the `exit(-1)` trap.**

1. The root isolate writes `<appSupport>/asr/ort-cpu-<profile>.config` at startup (write to temp,
   then rename). One file per profile, contents never edited in place, so a load never reads a
   half-written file.
2. The path travels in a new field, `AsrModelPaths.providerConfigPath`. It is a `String`, so the
   object stays sendable across the port.
3. **Inside the isolate**, immediately before `OfflineRecognizer(...)`,
   `SherpaOfflineEngine.load` checks `File(path).existsSync()`. If the file is missing, it falls
   back to `'cpu'` and logs a warning. The check sits next to the native call on purpose: a file
   deleted between startup and load must cost the setting, not the process.
4. Reject any path that contains `:` beyond the separator, or leading/trailing whitespace.
   `SplitProviderAndConfig` splits on the first `:` and trims. Our paths never contain either, so
   this is an assert plus a test, not runtime logic.

**Edit: `buildOfflineModelConfig`**: new parameter `String provider`, applied to every family
arm. Unit test: every architecture gets the provider string, and `stock` gives exactly `'cpu'`.
VAD and the speaker extractor keep `'cpu'`: both are tiny, and the matrix should change one thing.

**Choosing the profile without a rebuild:** `--dart-define=MINUTE_ORT_PROFILE=lean`, read once in
`bootstrap.dart`. Default `stock` until the matrix says otherwise. In debug builds, add `DEBUG=1`
to the file, so logcat proves sherpa read it. Do this the first time on the device: a profile
that silently did nothing would look like *"arena-off saves nothing"*.

**The matrix (on the S23, profile build).** Recognisers: Qwen3-ASR 0.6B, Parakeet TDT v3,
SenseVoice. Profiles: all five. Input: the 14-minute file. Record:

| Metric | Source |
|---|---|
| PSS after load | step 1 log, first line |
| Peak PSS + SwapPss over the replay | max over the chunk lines |
| Shape of the curve: plateau vs linear growth | the chunk lines, plotted |
| RTF | `deferred:` summary line |
| Transcript vs `stock` | `diff` of the exported transcript |

**Go / no-go, per recogniser:**

- **Transcripts.** `arenaOff`, `arenaOffNoPattern` and `lean` change allocation only, not
  arithmetic, so their output should be **byte-identical**. Any difference is a bug to understand
  before going further, not noise. `leanest` can pick different kernels, so tiny numeric drift is
  possible there. If its transcript differs, score both on the eval corpus (§5) and accept it only
  within +0.3 absolute WER.
- **Memory.** Doc 12's bar: at least **a third** off Qwen3-ASR's peak.
- **Speed.** An RTF slowdown of at most **10%**. Arena-off pays one system allocation per run;
  prepacking-off pays at every matmul, so expect `leanest` to be the slow one.
- Pick the **least aggressive** profile that clears the bar. If one profile clears it for every
  recogniser, it becomes the global default. Otherwise add `OrtSessionProfile? ortProfile` to
  `ModelSpec` and let the catalog choose per model.

**Decision log: M16.** Record the profile, the measured saving per recogniser, the RTF cost, and
the reversal (*free*: set the default back to `stock`). Doc 12's M16 (*"the fork"*) no longer
applies. The fork becomes M17, and only if step 6 says go.

**Upkeep, for CLAUDE.md** (worded like the llama.cpp rules):

> **The ASR provider string carries an onnxruntime config file, and a bad path exits the process.**
> `cpu:/…/ort-cpu-<profile>.config` reaches sherpa's `GetSessionOptionsImpl`; if the file does not
> open, sherpa calls `exit(-1)`. That is why `SherpaOfflineEngine.load` checks the file exists
> before passing the path. On every `sherpa_onnx` bump, run `tool/check_sherpa_config_support.sh`
> (greps the new `.so` for `EnableCpuMemArena`) and the provider device test.

**Device test:** add to `integration_test/asr_device_test.dart`. Load **every** offline
architecture in the catalog with the chosen profile and compare the transcript of one fixture
utterance with `stock`. This is the guard against a family that does `provider == "cpu"`
somewhere the CUDA gate does not cover.

### Step 3 · ASR goes through the scheduler, and the memory guard

Ships whatever step 2 finds. It is what stops a phone that is simply too small from getting killed.

**Catalog:** `ModelSpec.asrResidentBytes`, the measured peak PSS+SwapPss from step 2 with the
chosen profile. For a recogniser that has not been measured yet, use 2.2× its file size (the
upstream report doc 12 cites, plus margin), and mark it `// estimate` in the catalog.

**`InferenceScheduler.reserve(ModelSlot.asr, …)`**

- On a tier other than `coResident`, unload the LLM first: the mirror of what `reserve(llm)` does
  today.
- On `coResident`, when the probe says the recogniser does not fit and the LLM is resident,
  unload the LLM and probe again before refusing. The LLM must not be torn down under a running
  generation. Add `Future<void> whenLlmIdle()` (it waits for `_llmQueue`) and await it before
  the unload. The summary queue already defers to `DeferredTranscriber.isBusy`, so in practice the
  wait is short.

**Call sites**

| Caller | Before | After |
|---|---|---|
| `DeferredTranscriber._run` | `engine.load` | `reserve` → if refused: `FailureKind.outOfMemory`, row **left `transcribing`**, no load |
| Live capture (`CaptureSession.start`, `capture_session.dart:366`) | `engine.load` | `reserve` → if refused: **take the existing `_isDeferred` branch** (`prepareRetention`, no model), never refuse to record |

The live-path fallback is the important one. A recording that cannot be transcribed live is still
a recording, and deferred capture already exists for exactly this case. Tell the user with a word
next to the `warn` colour, never the colour alone: *"Recording to transcribe later: not enough
free memory for the speech model right now."*

**Between chunks.** `DeferredTranscriber` checks `_headroom()` after each `feedFile`:

- reads `MemoryProbe.read()` (system-wide `availMem − threshold`, already in `MainActivity.kt`)
  and the step 1 process reading;
- projects the next chunk's growth as 1.5× the largest delta of the last three chunks;
- if `available − projected < 300 MB`, throws `_OutOfMemory` (since 2026-12-25 only after unloading
  the language models did not help, see §7). Calibrate the 300 MB floor
  from step 2's measurements. It is a starting value, not a fact.

`_OutOfMemory` is handled like `_Yielded`. Call `endRecording()` and leave the row
`transcribing`, because the audio is intact and the transcription is still owed. Return
`Err(FailureKind.outOfMemory, "This speech model needs more memory than the phone has free. The
audio is safe — try again with fewer apps open, or choose a smaller model.")`. This is **not** the
generic catch, which resets the row to `ready`.

**UI:** `ImportQueue` maps `outOfMemory` to a failed phase that shows that message. The detail
screen already treats `transcribing` with no running job as owed (`minute_detail_screen.dart:191`)
and offers *Transcribe now*. Check that its copy reads right next to the new message.

**Nothing retries on its own.** `ImportQueue.recover()` does not re-run replays
(`import_queue.dart:283`), so a kill cannot turn into a crash loop at launch. Keep it that way.

**Tests** (`test/features/capture/deferred_transcriber_test.dart`, fake engine + fake probe):

- reserve refused → `engine.load` never called, state `transcribing`, kind `outOfMemory`;
- probe availability shrinks per chunk → stops after chunk *k*, `endRecording` called, segments
  up to *k* written, state `transcribing`;
- `reserve(asr)` on the sequential tier unloads the LLM; on `coResident` it unloads only when the
  first probe fails (`test/core/inference/`).

### Step 4 · Per-model segment cap (only if step 2 leaves Qwen3-ASR over budget)

- `ModelSpec.maxSegmentSeconds` (null = `VadTuning.maxSpeechDuration`). Set **12** for Qwen3-ASR.
- It travels in `AsrModelPaths`. `SherpaOfflineEngine.load` builds the Silero config with
  `min(tuning.maxSpeechDuration, cap)`. `PreRollBuffer` and the VAD buffer stay sized for the
  global 20 s, so nothing has to shrink.
- **The cost is accuracy, not memory.** More cuts land mid-sentence, and Qwen3-ASR loses the
  context on both sides of each one. Score 12 s against 20 s on the eval corpus. Accept only within
  +0.5 absolute WER. If that fails, try 15 s before dropping the idea.
- Update the comment at `sherpa_offline_engine.dart:147`: the token limits were sized for 20 s and
  still fit a shorter segment.

### Step 5 · Recogniser recycling (only if the curve keeps growing after step 2)

A curve that still climbs with the arena off is not the arena. It means sherpa or our code leaks
something per segment, and recycling only hides that. Before building this, spend an hour
bisecting: replay one 20 s clip 50 times and see whether memory grows per decode or per new
longest input.

If recycling is still the right fix:

- New request `_RecycleRequest` in `sherpa_asr_isolate.dart` and `AsrEngine.recycleRecognizer()`.
  It frees and rebuilds **only** `_recognizer`, with the same config, provider and paths. VAD,
  timeline, pre-roll and speaker extractor are untouched (0.5).
- `DeferredTranscriber` calls it when PSS has grown more than *X* MB since load. Pick *X* from the
  step 1 curves. Growth is a better trigger than a fixed chunk count, because an import of
  continuous speech and one of a quiet room grow at different speeds.
- Test with the fake engine that recycling between chunks leaves the emitted segments unchanged.
  On the device, check that a forced recycle every chunk produces a transcript byte-identical to
  none.
- Check that freeing the memory actually returns it. Android's scudo allocator returns large
  frees to the system, but measure PSS before and after one recycle rather than assume it.

---

## 3. Step 6: NPU spike, outside the app

No app code, and nothing from steps 1–5 is needed. The question to answer: on the S23's Hexagon,
is a portable NPU recogniser enough faster or lighter to be worth a fork?

**Setup**

1. `adb shell getprop ro.soc.model`: expect `SM8550`. Check the Hexagon generation (V73 expected)
   against Qualcomm's table and note the source.
2. From the `asr-models-qnn` release: portable `libmodel.so` for **SenseVoice (2025-09-09)** and
   **Parakeet CTC 0.6B (English)**, plus the `qnn-libs-2.40.0.251030` set: `libQnnHtp.so`,
   `libQnnHtpPrepare.so`, `libQnnSystem.so`, `libQnnHtpV73Stub.so`, `libQnnHtpV73Skel.so`.
   Each download goes in its own empty directory, and you check the SHA-256 against the release
   page.
3. A QNN-enabled `sherpa-onnx-offline` for Android: sherpa's published build if one exists for
   1.13.x, otherwise build it once with `SHERPA_ONNX_ENABLE_QNN=ON` and `QNN_SDK_ROOT` set (the
   CMake errors out without it). Run it under `adb shell` with `--provider=qnn`,
   `--sense-voice.qnn-backend-lib`, `--sense-voice.qnn-system-lib` and
   `--sense-voice.qnn-context-binary` as in sherpa's phone instructions, with
   `ADSP_LIBRARY_PATH` pointing at the skel directory.

**Measure, NPU vs the CPU int8 model of the same family on the same audio**

| Metric | How |
|---|---|
| First-run compile time, warm start time | wall clock, first run vs second (cached `model.bin`) |
| RTF | the tool's own report, on the eval corpus |
| Peak memory | `dumpsys meminfo <pid>` sampled, or `/proc/<pid>/smaps_rollup` |
| Energy | 1 h of audio on loop, screen off, same starting temperature, charge-counter delta from `dumpsys batterystats` |
| Accuracy | WER on the eval corpus, per language the model claims |
| Padding waste | the fixed input lengths against a histogram of real VAD segment lengths (computed on the phone from your own `transcript_segments`, never exported) |

**Go** if, at WER within +0.5 absolute: **≥3× faster** RTF, or **≥40% lower** peak memory, with
energy no worse. Anything less is **no-go**. Record it in doc 12 and stop here. The CPU path with
the step 2 profile is then the whole answer.

**Two blockers to settle before anything in-app**, even on a go:

1. **Qualcomm's redistribution terms** for the QNN runtime libraries (doc 12 already flags this).
2. **Google Play's rule against downloading executable code.** Play's Device and Network Abuse
   policy forbids an app from downloading native code outside Play. `libmodel.so` is a native
   shared object that gets `dlopen`ed, so *"download one portable model"* (doc 12 §6) is likely a
   policy violation as written. The compliant options:
   - ship `libmodel.so` and the QNN libraries in a **Play Feature Delivery** module installed
     only on QTI devices;
   - or download the **chip-specific `model.bin`** context binaries instead. These are data, not
     code, but they exist only for the listed SoCs.

   Settle this before step 7 starts. It decides the delivery design.

---

## 4. Steps 7–8: the fork (only on a spike go)

### 4.1 Prefer an upstream bump to a fork

First check whether a sherpa-onnx release after 1.13.8 exposes `qnn_config` in `c-api.h` *and* in
the Dart package. If it does, step 7 becomes a version bump plus our own QNN-enabled Android build
of that version. If it does not, consider proposing the C API/Dart exposure upstream before
carrying a patch. The patch is small, but we would then have to maintain a Dart binding fork
forever.

### 4.2 If we fork, it covers three artifacts, not one

1. **`tool/build_sherpa_android.sh`**, in the style of `build_llama_aar.sh`: `SHERPA_TAG` equal to
   the lockfile version, `SHERPA_ONNX_ENABLE_QNN=ON`, `QNN_SDK_ROOT` required (and named as a
   manual prerequisite, since the QAIRT SDK sits behind a Qualcomm licence click-through),
   `-Wl,-z,max-page-size=16384` (Play requires 16 KB page alignment for new builds, and llama's
   script already does this), and `llvm-strip`. Only `libsherpa-onnx-c-api.so` is replaced;
   `libonnxruntime.so` ships unchanged (doc 12 §2). `--verify` runs the step 2 device test, plus one
   QNN decode on the connected phone.
2. **A C API patch** that adds the QNN fields to the structs of the families we use.
3. **A vendored `sherpa_onnx` Dart package** whose FFI structs match the patch, plus the vendored
   `sherpa_onnx_android_arm64` with the rebuilt `.so`. Both go under `native/`, wired in through
   `dependency_overrides`.
4. **The iOS `SherpaOnnxC.xcframework`, rebuilt with the same C API patch.** iOS has no QNN, but
   the Dart package is shared across platforms. If iOS keeps the stock framework, its structs do
   not match the Dart layout, and every config write corrupts memory with no error. This is not
   optional.

Upkeep goes into CLAUDE.md the way the llama.cpp rule is written: on every bump, update the tag,
rebuild both platforms, re-run `--verify`. A layout mismatch fails inside the ASR isolate, not at
compile time.

### 4.3 App integration

- **Eligibility:** `Build.SOC_MANUFACTURER == "QTI"` and `Build.SOC_MODEL` (API 31+), read over
  the existing memory channel. Unknown SoC → CPU path. A failed compile is persisted as
  `npuUnavailable(reason, socModel, runtimeVersion)` and never retried until one of those changes.
- **Cache key:** model SHA-256 + `SOC_MODEL` + QNN runtime version, as doc 12 says. Store compiled
  `model.bin` under `<appSupport>/asr/qnn/<key>/`.
- **Compile through `InferenceScheduler`:** compilation uses memory too, so it reserves the ASR
  slot like a load. It never runs while Record holds the recogniser (`DeferredTranscriber.hold`).
- **Fixed lengths:** in `SherpaOfflineEngine._drainVad`, a VAD segment longer than the largest
  exported length is split at the VAD's quietest frame inside the window rather than truncated.
- **UI** (doc 12 §6): the NPU appears as a fact about this phone, and the one-time compile as a
  determinate step with real seconds.
- `catalog`: NPU models are separate `ModelSpec`s (different files, static quantisation), with
  `requiresNpu: true`, hidden on non-QTI devices.

### 4.4 Step 8: Parakeet TDT v3

1.13.8 already contains `OfflineRecognizerParakeetTdtQnnImpl`, so the runtime path exists. What
is missing is the converted model. As doc 12 §6 says: static quantisation calibrated on
representative multilingual speech, fixed lengths, a portable `libmodel.so`. Done once, on Linux
x86 with the QAIRT SDK. Gate it per language on the eval corpus against the CPU int8 model.
Re-quantisation is where accuracy goes, so the bar is +0.5 absolute WER **per language**, not on
average.

---

## 5. Eval corpus (needed by steps 2, 4, 6, 8)

None exists today. Build it once:

- **Sources:** LibriSpeech `test-clean` (English) and FLEURS test sets (CC BY 4.0) for the
  languages Parakeet v3 and Qwen3-ASR claim. Concatenate them into ~15-minute "meetings" with
  1–4 s silences between utterances, so the VAD and segment lengths behave as they do in real use.
- **Kept out of git** (CLAUDE.md: no audio in the repo). `tool/fetch_asr_eval.sh` downloads,
  checks SHA-256 and assembles the meetings. It is the only network use, on the dev machine.
- **Scoring:** a pure-Dart WER (word-level edit distance after lower-casing and stripping
  punctuation) in `test/support/wer.dart`, unit-tested against hand-computed examples. Run it on
  transcripts pulled from the device. No model runs on the host.
- Report WER per language with the utterance count. On a single 15-minute set, a difference under
  ~0.3 absolute is noise. Say so rather than ranking on it.

---

## 6. What this plan does not change

- Nothing sends audio or text off the device. Model and QNN-library downloads stay the only
  network use, verified by size and SHA-256, and the eval corpus is fetched on the dev machine.
- `DeferredTranscriber` is still the only caller of `feedFile`. Record still wins through `hold()`.
- ASR and LLM still never run at the same time. Step 3 tightens that rule: today an ASR load can
  still happen beside a resident LLM.

---

## 7. Results (2026-10-07)

Step 2's matrix on the Galaxy S23 (SM-S911B), profile build, run with `flutter run --no-resident`
over `librispeech-clean-15min` (78 utterances, 31 chunks, 1855 words), one process per setting,
no LLM resident. Footprint is PSS + SwapPss from `/proc/self/smaps_rollup`.

**Qwen3-ASR 0.6B int8**

| Profile | After load | Peak | Growth, 1st half · 2nd half | RTF | WER | Transcript |
|---|---|---|---|---|---|---|
| `stock` | 1519 MB | **2526 MB** | +692 · +4 MB | 0.348 | 2.80% | `042f1a7e…` |
| `arenaOff` | 1537 MB | **1537 MB** | −54 · +14 MB | 0.398 | 2.80% | identical |
| `arenaOffNoPattern` | 1429 MB | 1467 MB | +7 · −3 MB | 0.393 | 2.80% | identical |
| `lean` | 1532 MB | 1532 MB | −17 · +14 MB | 0.395 | 2.80% | identical |
| `leanest` | 1512 MB | — | — | chunks 21–64 s | — | did not finish |

What it says:

- **The growth is the arena, and it plateaus.** Stock loads at the same 1.5 GB as arena-off, then
  grows a gigabyte in the first half of the replay and nothing in the second: sizing to the longest
  segment so far. Arena-off is flat. There is no per-segment leak, so **step 5 (recycling) is not
  needed** for this model.
- **Turning the arena off saves 39% of peak** at no cost in output. The transcripts are
  byte-identical.
- **The price is 13.5% speed**, above the 10% this plan guessed at. Accepted (M16): a gigabyte is
  the difference between this model fitting and being killed, and 35 s more on a 14-minute import
  is not.
- `EnableMemPattern=0` and weights outside the arena are within run-to-run noise once the arena is
  off. `leanest` (no prepacking) made chunks 2–6× slower and is ruled out.
- **Shipped:** Qwen3-ASR's catalog entry sets `ortProfile: arenaOff` and `asrResidentBytes: 1540 MB`.
  Everything else stays on sherpa's defaults.
- **Step 4 (segment cap) is not needed** for Qwen3-ASR: with the arena off, segment length no
  longer shows up in the footprint at all.

**Parakeet TDT v3 int8**: two runs of `stock` and `arenaOff`, phone kept awake. A first `lean`
and `leanest` ran with the screen locked and were throttled, so those speeds are discarded and the
profiles rerun.

| Profile | After load | Peak (run 1 · run 2) | Growth, 1st half · 2nd half | RTF (run 1 · run 2) | Transcript |
|---|---|---|---|---|---|
| `stock` | ~890 MB | 1136 · 1178 MB | +210 · +4 MB | 0.055 · 0.074 | `48d53dfe…` |
| `arenaOff` | ~960 MB | 1023 · 1004 MB | +35 · +11 MB | 0.062 · 0.082 | identical |
| `arenaOffNoPattern` | 964 MB | 1025 MB | +29 · +8 MB | 0.067 | identical |
| `lean` | 966 MB | 987 MB | +26 · +9 MB | 0.066 | identical |
| `leanest` | 881 MB | 896 · 940 MB | — | 0.159 · 0.128 | identical |

- Same shape as Qwen3-ASR, a fifth of the size: the arena grows ~220 MB and plateaus.
- Arena-off saves **~12%** (~145 MB) for an **11–13%** slowdown, paired run against run. Absolute
  RTF drifts between runs (the phone warms while charging), so compare within a pair.
- **Parakeet keeps sherpa's defaults.** The saving is under the one-third bar. Qwen3-ASR was given
  leeway on speed because its saving was a gigabyte, and Parakeet's is not.
- **Lesson for the next run:** keep the screen on (`stay awake while charging`). A locked phone
  throttles a foreground app 2–4× and makes RTF meaningless.
- **The guard's 300 MB floor.** Nothing in this matrix came near it, because no LLM was resident. To
  calibrate it, replay Qwen3-ASR stock with MiniCPM5 2B loaded (`MINUTE_PRELOAD_LLM`).

**The guard's floor, calibrated.** Qwen3-ASR replayed beside a resident MiniCPM5 2B, the field
condition:

| Pair | Outcome | Available during the replay |
|---|---|---|
| Qwen3-ASR `stock` + MiniCPM5 2B | **killed** by lmkd after chunk 6, thrashing (3 GB swap, 75 s per chunk) | 318–463 MB |
| Qwen3-ASR `arenaOff` + MiniCPM5 2B | completes, transcript identical, RTF 0.37 | 706–853 MB |
| Parakeet `stock` + MiniCPM5 2B | completes, RTF 0.059 | ~1.1 GB |

Replaying `ReplayMemoryGuard`'s rule over these curves: at a 300 MB floor it stops the killed pair
at chunk 1, five chunks before the kill, and stops none of the pairs that survived. It would also
stop stock Qwen3-ASR without an LLM at chunk 2, a run that survived, but that configuration no
longer ships. The floor stays at 300 MB, now as a measurement rather than a guess.

**Low memory unloads the language models first** (2026-12-25). On the S23 the guard stopped a Parakeet
Ultra replay after chunk 1 of 2, with 461 MB available, while Gemma 4 E2B was still loaded in the same
process. The recogniser was already loaded, so `DeferredTranscriber` reserved nothing, and the
reservation was the only step that unloaded the language model. Now a low reading calls
`InferenceScheduler.freeForRecogniser`, which unloads the search model and the language model, and the
guard looks again. The replay stops only if memory is still low or nothing was loaded. The second look
replaces the last recorded footprint, so the next chunk's growth is measured from the smaller process.
The unload waits for a generation in progress, but Record ends that wait. **Not measured:** the phone
with this change.

**Step 6, the NPU spike: no-go** (2026-10-07). This is `tool/npu_spike.sh`, re-runnable.

sherpa publishes **Parakeet TDT 0.6B v3 as a portable NPU model** (`asr-models-qnn-2`, three
`.so` graphs, fixed lengths 3–30 s), so step 8's conversion was not needed to test it. There is
no prebuilt QNN tool for Android, but sherpa publishes Qualcomm's headers and runtime
(`qnn-include`/`qnn-libs-2.40.0.251030`, no licence file in either), so the tool was built from
v1.13.8 without the Qualcomm SDK. Its `libonnxruntime.so` is byte-identical to the one the app
ships. Run over adb in `/data/local/tmp`, outside the app, against the same model on the CPU
through the same tool, same VAD, same 15-minute set, 2 threads:

| | VAD cap | RTF | Peak RSS | WER | Utterances lost |
|---|---|---|---|---|---|
| CPU int8 | 20 s | 0.062 | 1023 MB | 3.83% | — |
| NPU, 20 s graphs | 20 s | 0.112 | 1241 MB | 13.48% | 11 of 108 |
| CPU int8 | 10 s | 0.060 | 1002 MB | 3.88% | — |
| NPU, 10 s graphs | 10 s | **0.045** | 1215 MB | **10.57%** | 6 of 108, plus truncation |

First start compiles the graphs to `model.bin` in ~15–50 s, at a peak of 2.5–3 GB RSS.

- **Speed: 1.3× at best** (10 s graphs), against a 3× bar. With 20 s graphs every utterance is
  padded to 20 s and the NPU is 1.8× *slower* than the CPU. The median utterance is 4.5 s.
- **Memory: 21% more**, not 40% less.
- **Accuracy is the disqualifier.** The NPU decoder returns empty text for whole utterances of every
  length, 1–17 s. Where it does return text, the text is as good as the CPU's. This looks like the
  static quantisation or a bug in sherpa's QNN TDT path, not truncation (the 10 s graphs also
  truncate the few segments the VAD lets past 10 s).
- Energy was not measured: the phone was on USB power. It would not change the verdict.

**So steps 7–8 do not happen.** Revisit if a sherpa release fixes the empty utterances *and* a run
of `tool/npu_spike.sh` shows ≥3× at equal WER. Even then, two blockers from §3 stand before
anything ships: the portable model is native code (`.so`), which Play forbids downloading at
runtime, and Qualcomm's terms for the runtime have not been read.

**Side result:** the app's 250 ms pre-roll (`VadTuning.preRollDuration`) is worth 1 point of WER.
The same Parakeet through the bare tool, with no pre-roll, deletes 22 words against the app's 8
(3.83% against 2.80%).

