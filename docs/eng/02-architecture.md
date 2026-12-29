# Architecture

Feature-first modules, a thin domain layer where it earns its place, and a strict isolate topology.
The isolate rules are the part that is genuinely unusual about this app — get them wrong and the UI
janks or the process gets killed.

---

## 1. Layers

```
Presentation   Riverpod notifiers + widgets. UI state only. No business logic, no direct I/O.
Domain         Plain Dart services and pure algorithms. No Flutter imports. Fully unit-testable.
Data           Repositories over drift, the model catalog, secure storage, the clients of the online model.
```

Dependencies point inward. Presentation depends on domain; domain depends on nothing.

**Use cases are default-off.** A class that forwards one repository call is ceremony. Add one when
logic is shared by two or more notifiers, combines multiple sources, or is worth testing
independently of both UI and storage. In this codebase that threshold is met by exactly a few
things — the cleanup service, the agent loop, the wiki generator, the speaker resolver — and they
are services in their feature folder, not a `usecases/` directory.

**Repositories are the default for anything the app owns**, which here is everything: there is no
server. They return domain models, never drift row classes, and they expose reactive `Stream`s off
drift's `.watch()` so the UI has a single source of truth.

---

## 2. `lib/` layout

```
lib/
  main.dart
  app/
    minute_root.dart         holds the ProviderScope; a restore replaces it and starts again
    minute_app.dart          MaterialApp
    router.dart              go_router: shell route with the 2 destinations + record bar
    bootstrap.dart           DI wiring, isolate spawn, first-run checks, error zone
    theme/
      tokens.dart            colors, type, spacing — the executable design system
      theme.dart             ThemeData light/dark assembled from tokens

  core/
    db/
      database.dart          @DriftDatabase, schemaVersion, migrations
      connection.dart        hand-rolled LazyDatabase (no drift_flutter)
      tables/                recordings · segments · speakers · notes · wiki
                             ask_threads · models · corrections · settings
      search.drift           FTS5 DDL + typed queries
      daos/
    llm/
      llm_provider.dart      sealed LlmEvent / MessageBlock / ToolSpec  ← ported interface
      native_runtime.dart    what the bundled llama.cpp can load (the search embedder only)
      api_key_store.dart     keys in secure storage: Anthropic's, and one per server
      online_provider.dart   the providers of the online model: address, name, model list
      listed_model.dart      a model as a provider lists it: name, date, tool calling
      online_failure.dart    what went wrong online, worded once for all of them
      online_writer.dart     one text in, one out, for summaries and the Index read
      anthropic/             opt-in, with tool calling
      openai_compatible/     OpenAI, OpenRouter or a server the user entered, with tool calling;
                             server_address.dart is the one rule for which addresses may be used
      local/
        local_llm_runtime.dart        the seam: LlmEngineHost, LlmSessionHandle; one loaded model
        litert_engine_host.dart       LiteRT-LM behind it — the ONLY import of flutter_edge_ai
        llm_model_traits.dart         backend, family and measured footprint, for the catalog
        local_llm_provider.dart       LlmProvider over the seam; no tools
        scheduled_local_provider.dart the same, reserving through the scheduler per call
        llm_benchmark.dart            Measure on this phone
        embedding_runtime.dart        llama.cpp, for search by meaning — the ONLY import of
                                      llama_cpp_dart
    inference/
      inference_scheduler.dart        model residency: asr, llm and embedding slots
    models/
      model_catalog.dart     ids, urls, sizes, sha256, RAM requirements
      model_downloader.dart  where model files live
      model_transfers.dart   one job per model, progress, verify once — over transfer_engine.dart
      transfer_engine.dart   the OS transfer service (background URLSession / WorkManager)
      model_verifier.dart    ← ported: cheap size check + streaming SHA-256
      backup_exclusion.dart  iOS: keeps the language engine's caches out of iCloud backup
    isolates/
      isolate_channel.dart   typed request/response over SendPort
      transferable.dart
    memory_probe.dart        platform channel: os_proc_available_memory / ActivityManager
    result.dart · logging.dart · errors.dart

  features/
    capture/                 ← the hero flow
      audio/                 pcm.dart · resampler.dart · ring_buffer.dart · wav.dart
      asr/
        asr_engine.dart          interface
        sherpa_asr_isolate.dart  spawn + protocol
        sherpa_offline_engine.dart
        sherpa_streaming_engine.dart
        vad_segmenter.dart       tuning, the ring of captured audio, joining
        speech_finder.dart       where speech is, cut out of the captured audio
        speech_gain.dart         the detector's gain, and one gain per utterance
        chunk_pipeline.dart      ← ported (30 s disk-backed WAV)
      background/            foreground_service.dart · interruption_observer.dart
      capture_controller.dart    the state machine
      quick_start.dart           Record from outside the app (04-audio-capture.md §7)
      ui/                    recording_screen.dart · level_meter.dart
    calendar/                a recording named after its meeting (04-audio-capture.md §8)
      meeting_name.dart      which event it is, and the name; pure
      calendar_port.dart     the platform channel · calendar_namer.dart · calendar_names_controller.dart
    cleanup/
      cleanup_service.dart   incremental, per VAD segment
      prompts/               cleanup_prompt.dart · summary_prompt.dart · corrections_block.dart
      think_stripper.dart
    library/                 the archive: list + detail
    todo/                    every recording's to-dos as one list (decision D17)
      to_do.dart             the key a tick is stored under, whose a line is, what is open; pure
      to_do_repository.dart · ui/
    speakers/
      speaker_identity_resolver.dart   ← ported
      speaker_repository.dart · ui/
    wiki/
      wiki_generator.dart · alias_resolver.dart · ui/
    agent/
      agent_loop.dart        ← ported
      online_route.dart      who a text goes to when it leaves the phone, and what is missing
      agent_system_prompt.dart
      tools/
        tool_registry.dart · search_tool.dart · grep_tool.dart
        read_file_tool.dart · list_dir_tool.dart · write_file_tool.dart
        path_sandbox.dart    ← ported (virtual namespace)
      ui/
    settings/
      online_controller.dart sets the online model up, and checks it
      ui/                    settings_screen · models_screen · online_model_screen · privacy_screen …
      export/markdown_exporter.dart
    backup/                  one encrypted file out, one back in (10-import-export.md §6)
      backup_format.dart · backup_cipher.dart · backup_stream.dart · backup_job.dart
      backup_service.dart · backup_outlet.dart (where it goes) · restore_service.dart
      archive_swap.dart      puts a restored archive in place; runs at every launch
      ui/
    app_lock/                the phone's unlock before anything is shown (§6)
      app_lock.dart          the state machine: when it is locked, and what is over the app
      device_authenticator.dart  local_auth behind an interface
      app_window.dart        the recent-apps picture, and leaving the app (Android)
      app_lock_controller.dart   the setting
      ui/                    app_lock_gate.dart (over the navigator) · lock_cover.dart

  shared/
    motion.dart              the single reduced-motion helper
    widgets/ · formatters/ · extensions/
```

---

## 3. Dependency injection

Riverpod, hand-written, wired in `bootstrap.dart`. Constructor injection everywhere below the
provider layer — no service locators, no singletons reached into directly.

```dart
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase(openConnection());
  ref.onDispose(db.close);
  return db;
});

final recordingRepositoryProvider = Provider<RecordingRepository>((ref) =>
    DriftRecordingRepository(ref.watch(appDatabaseProvider)));

final recordingsStreamProvider = StreamProvider<List<Recording>>((ref) =>
    ref.watch(recordingRepositoryProvider).watchAll());

class CaptureController extends AsyncNotifier<CaptureState> { ... }
final captureControllerProvider =
    AsyncNotifierProvider<CaptureController, CaptureState>(CaptureController.new);
```

Every provider that owns a resource registers `ref.onDispose`. Tests override providers with fakes
via `ProviderScope(overrides: [...])` — **fakes, not mocks**, for repositories and engines. A fake
`AsrEngine` that returns scripted segments is more realistic and far less brittle than a mock, and
`FakeLlmProvider` in `test/support/agent_eval/` is what makes the agent testable at all.

---

## 4. Isolate topology

This is the section to read twice.

```
┌─ Platform thread (Android UI thread / iOS main) ──────────────────────┐
│  record plugin: AudioRecord / AVAudioEngine tap                        │
│  → EventChannel → root isolate.  ~8 messages/sec × 4 KB. Negligible.   │
└────────────────────────────────────────────────────────────────────────┘
                              │ Uint8List (pcm16)
                              ▼
┌─ Root isolate (UI) ────────────────────────────────────────────────────┐
│  Riverpod graph · widgets · go_router                                  │
│  CaptureController: pcm16→f32, resample, ring buffer, chunk cutting    │
│  ▸ ONLY cheap per-buffer work here — must stay under ~1 ms per 128 ms  │
└────────────────────────────────────────────────────────────────────────┘
      │ TransferableTypedData      │ drift              │ SendPort
      ▼                            ▼                    ▼
┌─ ASR isolate ────────┐  ┌─ drift bg isolate ─┐  ┌─ embedder isolate ────┐
│ initBindings()       │  │ NativeDatabase      │  │ owned by llama_cpp_dart│
│ VoiceActivityDetector│  │  .createInBackground│  │ llama.cpp, CPU only:   │
│ OnlineRecognizer     │  │ all SQL + FTS5      │  │ search embeddings      │
│ OfflineRecognizer    │  └─────────────────────┘  │ (rule 3)               │
│ SpeakerEmbedding…    │                            └────────────────────────┘
│ WAV chunk writes     │
└──────────────────────┘
```

The language model is not in the drawing because it has no long-lived isolate, ours or its own. LiteRT-LM
generates on its library's native threads and streams text back to the root isolate through
FFI callbacks (rule 3).

### The rules

**1. `sherpa_onnx` never runs on the root isolate.** Its FFI is synchronous and blocking, and
`initBindings()` installs a *per-isolate static* binding table. Spawn one long-lived ASR isolate
with `Isolate.spawn` — **not** `Isolate.run`, because model load is expensive and must persist
across recordings — and call `initBindings()` inside it as the first thing it does.

**2. Move audio, don't copy it.** Cross-port sends copy by default. Use
`TransferableTypedData.fromList([samples.buffer.asUint8List()])`, which transfers ownership. At 30-second
chunks (1.92 MB as float32) this is the difference between a hitch and nothing.

**3. Neither language engine is wrapped in an isolate of ours.** *LiteRT-LM* (text): `litertlm_dart` puts
the calls that block, creating an engine among them, on short-lived isolates of its own, and generation
runs on native threads. `LiteRtSession` lives on the root isolate and only awaits. Read from the package's
source (0.21.0); UI smoothness during a load has not been measured on a phone.
*`llama_cpp_dart`* (the search embedder) owns its own worker isolate. On iOS use `spawnFromProcess` — the
xcframework is embedded and signed, so the symbols are already in the process. On Android use
`spawn(libraryPath: 'libllama.so')`.

**4. Never run ASR and LLM inference concurrently.** They contend for the same cores, and — worse —
their combined native resident memory is what triggers jetsam on iOS. Everything goes through a
single `InferenceScheduler` that owns model residency:

```dart
abstract interface class InferenceScheduler {
  Future<T> withSlot<T>(ModelSlot slot, Future<T> Function() body);
  Future<void> unload(ModelSlot slot);
  Future<int> availableMemoryBytes();
}
enum ModelSlot { asr, llm, embedding }
```

The interface above is the original sketch; the real one also has `reserve`, `loadInto`,
`claimRecogniser` and `withLlm` ([03-ml-stack.md §2.4](03-ml-stack.md#24-device-gating)). Embedding runs inside `withLlm`, so
the two language engines never work at the same time either.

It serializes work, unloads the other slot when memory is tight, and refuses a load with a clear
error when `availableMemoryBytes()` says it won't fit. Refusing beats being killed: a killed process
loses the recording.

**5. drift gets its own isolate for free** via `NativeDatabase.createInBackground`. Never open a
second connection to the same file from the ASR isolate. Either send results back to the root
isolate to write, or hand the ASR isolate a `db.serializableConnection()` if segment-insert volume
justifies it.

**6. Platform channels run on the platform/main thread.** Any custom channel — `memory_probe`, a
future Apple Foundation Models bridge — must either be trivially fast or use
`makeBackgroundTaskQueue()`. (`graphics`, on the memory channel, takes tens of milliseconds, so
`MainActivity` runs it on its own thread.) This is also the underlying reason an FFI engine is a better
fit here than a `MethodChannel`-based plugin for a 30-second generation.

**7. Isolate-facing code is location-agnostic.** No Riverpod reads, no `BuildContext`, no plugin
calls that assume the root isolate. Communicate only over ports. This is what keeps the Android
foreground-service fallback in [04-audio-capture.md](04-audio-capture.md) a wiring change instead of
a rewrite. If capture ever does move into the foreground-service isolate, it will need
`RootIsolateToken` + `BackgroundIsolateBinaryMessenger.ensureInitialized(token)`, and the entry
point must be annotated `@pragma('vm:entry-point')`.

---

## 5. Error handling

- Repositories and services return `Result<T>` (`sealed class Result<T> { Ok<T> | Err<T> }`).
  Exceptions do not cross into presentation.
- Errors are typed by what the user can do about them, not by where they came from:
  `OutOfMemory` · `ModelMissing` · `ModelCorrupt` · `PermissionDenied` · `AudioRouteLost` ·
  `StorageFull` · `NetworkUnavailable` (downloads only) · `ProviderFailed`. Each maps to a specific
  piece of microcopy and a specific recovery action from
  [design/00-system.md](../design/00-system.md).
- **Nothing about a failure ever discards a recording.** Transcription failure keeps the audio;
  cleanup failure keeps the transcript. The layers degrade independently and say which one failed.
- Isolate failures surface as `Err`, never as an unhandled exception that kills the isolate
  silently. Every spawned isolate has an `onError` port wired to the logger.
- `runZonedGuarded` in `bootstrap.dart` catches what escapes; in debug it rethrows so you see it.

---

## 6. App lock

Decision P12. A cover over the whole app until the phone's own unlock is passed. **It hides the app; it
does not encrypt anything**, and no text in the app may suggest that it does.

```
MinuteRoot        owns the one AppLock, passes it lifecycle events and Back; outlives a restore
  └─ MinuteApp    MaterialApp.builder
       └─ AppLockGate    [ the navigator, out of reach · LockCover ]
```

- **`AppLock` is plain Dart.** The authenticator, the window and the clock are passed in. It locks at a cold
  start, and on the way back from more than 60 s out of sight (`hidden` or `paused`; `inactive` alone never
  locks). Until the setting has been read there is an empty page, so nothing shows before it is known
  whether it may.
- **One prompt per lock.** It is raised when the cover is up and the app is in front. After that only a tap on
  *Unlock* raises one. The prompt itself sends the app through `inactive`, so raising it on every `resumed`
  would never end.
- **It fails open where shutting would keep the owner out:** no screen lock on the phone (said once), or a
  setting that could not be read (logged). Every other error stays locked, with a sentence and *Unlock*.
  Without a screen lock the setting can be turned off without a pass, on the phone's word at that moment and
  not on what the screen last showed.
- **What happens under the cover goes on**: a recording, and Record pressed outside the app, which
  `RecordControl` serves as always. The cover shows *Recording* or *Paused* and the time, and nothing else
  about it. A start that fails under it is said there as *Not recording. Unlock to see why.*: the reason is on
  the page underneath, and whoever pressed Record would think they were being recorded. A recording that ends by
  itself is said as *The recording has ended. Unlock to see it.*, also when it ended while the app was away:
  the lock falls on the way back, so most of them end before it does.
- **Android.** `dev.flocs.minute/app_lock` has `conceal(bool)` and `leave()`. The first is
  `setRecentsScreenshotEnabled` from Android 13 and `FLAG_SECURE` before it, which also blocks screenshots.
- **iOS.** The switcher photographs what is on screen, so the cover is drawn, without *Locked*, as soon as the
  app is `inactive`.

What breaks it without an error:

- **Nothing goes above `AppLockGate`.** A widget put around it in the builder can be seen while locked. The
  system's own sheets (share, file picker) are above everything on iOS and cannot be covered.
- **`LockCover` is not a `Scaffold`.** The messenger shows a snack bar on every one there is, and those of the
  page underneath can name a recording.
- **`MinuteRoot` observes the binding before `MaterialApp` does.** Observers are asked about Back in that
  order; the other way round, Back on the cover closes the page underneath.
- **`MainActivity` stays a `FlutterFragmentActivity`.** `local_auth` needs one; without it every unlock fails.
  Flutter resumes with its fragment, after the activity, so *requested* is announced in `onPostResume`.
