# Toolchain

Two decisions here are non-obvious. Both were forced by the package ecosystem when the project
started, and the ecosystem has since moved, so each section says what was true then, what was
checked again on 2026-12-26, and what still holds.

---

## 1. The SDK constraint is a floor: `^3.12.0`

`flutter create` wrote `sdk: ^3.13.0-282.1.beta`, because the project was started on the beta
channel. That was changed to **`^3.12.0`** for two reasons, and only the second still applies.

- **Then:** the lower bound sets the package's *language version*, and the `analyzer` that
  `build_runner` and `drift_dev` resolved to (13.3.x) did not recognize language version 3.13, so
  every code generator failed. This is no longer true: with `drift_dev` 2.36 and `analyzer` 14.8
  code generation was run at `sdk: ^3.14.0` and produced the same output.
- **Still:** a prerelease bound *requires* a prerelease SDK. A plain stable bound builds on any
  stable SDK at or above it.

So `^3.12.0` may be raised when the code needs a newer language feature, and for no other reason.
Raising it buys nothing by itself.

Local toolchain: Flutter **3.50.0**, channel **stable**, Dart **3.14.0**. The project was started
on the beta channel (3.47.0-0.1.pre) and no longer needs it. Native assets and Swift Package
Manager are both enabled by default, which is what makes `package:sqlite3`'s build hooks work.

---

## 2. The conventional codegen stack did not co-resolve

Every code generator pins a range of `analyzer`. When the stack was chosen those ranges were
disjoint, as the table shows. Checked again on 2026-12-26 with `flutter pub add --dry-run`:
`riverpod_generator` 4.0.10, `riverpod_lint` 3.2.0 and `freezed` 4.0.3 now resolve beside
`drift_dev` 2.36; `custom_lint` still does not. Resolution is all that was checked: none of them
was run. The choices below stand because the hand-written code works and one generator is one
thing that can break, no longer because the alternative is impossible.

The table as it was when the stack was chosen:

| Package | Latest | `analyzer` constraint | |
|---|---|---|---|
| `build_runner` | 2.15.2 | `>=13.3.0 <15.0.0` | ✅ |
| `drift_dev` | 2.34.5 | `^13.0.0` | ✅ |
| `json_serializable` | 6.14.0 | `>=10.0.0 <14.0.0` | ✅ |
| `freezed` | 3.2.5 | `>=9.0.0 <11.0.0` | ❌ two majors behind |
| `riverpod_generator` | 4.0.4 | `^12.0.0` | ❌ conflicts with `drift_dev` |
| `riverpod_lint` | 3.1.4 | `^12.0.0` | ❌ same |
| `custom_lint` | 0.8.1 (Sept 2025) | `^8.0.0` | ❌ no release in ten months |

At that time `drift_dev` and `riverpod_generator` could not be in the same pubspec: `^13` and
`^12` do not intersect.

### What that produces

- **Riverpod 3.3.x, providers hand-written.** No `riverpod_generator`, no `riverpod_lint`, no
  `custom_lint`. Riverpod 3's manual API (`Notifier`, `AsyncNotifier`, `.family`, `.autoDispose`) is
  ergonomic enough that the generator was buying convenience, not capability. Dropping it removes
  three packages from the conflict set.
- **No `freezed`.** Dart 3 sealed classes with exhaustive `switch`, patterns, and records cover
  every union type in this codebase — `LlmEvent`, `MessageBlock`, `QaEvent`, `CaptureState`. About
  eight classes need a hand-written `copyWith` and `==`. That is cheaper than pinning a
  `4.0.0-dev` prerelease.
- **Keep `drift_dev`.** This is the one place codegen genuinely earns its keep: typed queries,
  FTS5 joins that get type-checked, and generated stepwise migrations with generated migration
  tests. One generator on one analyzer range is a manageable blast radius.
- **Keep `json_serializable`** for the few JSON boundaries — the Anthropic API, the model catalog,
  tool-call arguments. It co-resolves cleanly.

### Discipline that follows

**Generated files are committed.** `*.g.dart`, `*.drift.dart`, and `drift_schemas/*.json` go in git.
A broken generator must never be able to block a build or a CI run.

Add a CI job that runs `build_runner build` and diffs the result, so you discover ecosystem breakage
on a schedule rather than on a deadline.

**Note:** `--delete-conflicting-outputs` was removed in `build_runner` 2.15 and now warns. Everyone
types it from habit; it does nothing.

---

## 3. pubspec.yaml

```yaml
name: minute
description: "Record a conversation. Keep it, on your phone."
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: ^3.12.0          # a floor, never a prerelease — see §1

dependencies:
  flutter: {sdk: flutter}

  # state + navigation
  flutter_riverpod: ^3.3.2
  go_router: ^18.1.1

  # data
  drift: ^2.35.2
  sqlite3: ^3.7.1             # build hooks; FTS5 compiled in by default
  path: ^1.9.0
  path_provider: ^2.1.6

  # on-device ML
  sherpa_onnx: ^2.0.4         # ASR + VAD + speaker embeddings + diarization
  llama_cpp_dart: 0.9.0-dev.12 # EXACT pin — the search embedder only (M27)
  flutter_edge_ai: 2.9.6      # the language model runtime, LiteRT-LM (M23)
  flutter_edge_ai_litertlm: 1.25.2

  # audio + lifecycle
  record: ^7.2.0
  flutter_foreground_task: ^11.0.3
  audio_session: ^0.2.4       # observe while recording; configure only for playback (P8)
  just_audio: ^0.10.6         # a recording's own audio, from a local file (P8)
  permission_handler: ^13.0.2
  wakelock_plus: ^1.8.1

  # infrastructure
  dio: ^5.11.1                # the online model only
  background_downloader: ^9.6.4  # model downloads via the OS — decisions.md M10
  flutter_secure_storage: ^11.2.0
  crypto: ^3.0.6              # SHA-256 model verification
  share_plus: ^13.3.1         # export only; >=13 because of win32, see pubspec.yaml
  url_launcher: ^6.3.3        # one page, in the user's own browser
  cryptography: ^2.9.0        # backups only; pure Dart
  collection: ^1.19.0
  intl: ^0.20.0

dev_dependencies:
  flutter_test: {sdk: flutter}
  integration_test: {sdk: flutter}  # the device gates — 07-testing.md §3
  flutter_lints: ^6.0.0
  build_runner: ^2.16.1       # 2.17 needs build 5, which drift_dev allows from 2.36
  drift_dev: ^2.35.1
  json_serializable: ^6.15.2
  json_annotation: ^4.9.0

hooks:                        # replaces llama_cpp_dart's bundled AAR — §5, decision M14
  user_defines:
    llama_cpp_dart:
      android_aar: native/android/llama-cpp-dart-dotprod.aar
```

The file itself is the authority, and its comments carry the reasons. This copy was brought in line with
it on 2026-12-25.

### Deliberately absent

| Package | Why not |
|---|---|
| `drift_flutter` | Still depends on `sqlite3_flutter_libs`, whose latest release is literally `0.6.0+eol` with the description *"Not used anymore, update to version 3.x of package:sqlite3"*. Hand-roll the 20-line connection instead — see [05-data-layer.md](05-data-layer.md). |
| `freezed`, `riverpod_generator`, `riverpod_lint`, `custom_lint` | §2 |
| `whisper_ggml` / whisper.cpp FFI | Measured **51× slower** than sherpa-onnx on Android — see [03-ml-stack.md](03-ml-stack.md) |
| `flutter_edge_ai_builtin_ai`, `flutter_local_ai` | Removed on 2026-12-25 (decision M25). They reach Gemini Nano and Apple Foundation Models, and the versions that work with `flutter_edge_ai` 2.9 also contain a working cloud path, off only by default. The version the app had shipped linked Google's `datatransport` metrics transport through ML Kit. Not to come back without a network audit of the exact version. |
| `flutter_sound` | `record` covers the streaming case with a smaller surface |
| Analytics, crash reporting SDKs | Not yet. When added, it must not carry transcript or audio content, and it must be disclosed. |

---

## 4. build.yaml

```yaml
targets:
  $default:
    builders:
      drift_dev:
        options:
          sql:
            dialect: sqlite
            options:
              version: "3.53"
              modules: [fts5, json1]
```

Without the `fts5` module declared, `drift_dev` cannot type-check the virtual-table queries in
`search.drift` and will report them as errors.

**Corrected in Phase 1 — it must be the `sql:` shape, not a top-level `sqlite:` block.** Both are
accepted by `build_runner build`, so the difference is invisible until you try to dump a schema.
`drift_dev schema dump` injects its own `sql: {dialects: […]}` into the options
(`drift_dev/src/services/schema/schema_isolate.dart:40`) and then rejects any config carrying both
`sql` and `sqlite` (`drift_dev/src/analysis/options.dart:247`):

```
The sqlite field cannot be used together the `sql` option. Try moving it to `sql.options`.
```

With the old shape, `dart run drift_dev schema dump` fails — which would make the committed schema
dumps that decision D4 rests on unobtainable, and the failure would surface at the first migration
rather than at the first commit.

The runtime SQLite that `package:sqlite3` 3.5.0 compiles is **3.53.3**, matching the declared
`version: "3.53"`. That is asserted in `test/core/db/database_test.dart` rather than trusted.

---

## 5. Android

`android/app/build.gradle.kts`:

```kotlin
android {
    compileSdk = 37            // permission_handler 13's AAR minimum; targetSdk stays 36
    ndkVersion = flutter.ndkVersion

    defaultConfig {
        applicationId = "dev.flocs.minute"
        minSdk = 30          // LiteRT-LM's native library does not load below it (T7)
        targetSdk = 36

        ndk {
            abiFilters += listOf("arm64-v8a")   // declares intent — see below
        }
    }
}
```

**Measured, not assumed — and the result was not what was expected.** A `flutter build apk
--release` on this configuration produced an APK containing **three** ABIs:

```
lib/arm64-v8a/     libapp libflutter libsqlite3 libonnxruntime libsherpa-onnx-{c,cxx}-api libdartjni
lib/armeabi-v7a/   (same set)
lib/x86_64/        (same set)
```

Three things follow, all of them corrections to the obvious assumption:

1. **`defaultConfig.ndk.abiFilters` does not filter the packaged APK here.** The Flutter Gradle
   plugin drives ABI selection and overrides it. The setting is kept because it declares intent and
   is what a reader looks for, but it is not the mechanism.
2. **`sherpa_onnx` 1.13.4 ships all three ABIs**, not arm64 only. The `sherpa_onnx_android_arm64`
   package name describes the *default* platform package, not the only one available.
3. `flutter build apk --release --target-platform android-arm64` restricts Flutter's own libraries
   (`libapp.so`, `libflutter.so`, `libsqlite3.so`) but **leaves plugin AAR jniLibs in all three
   ABIs**. It took the APK from 130 MB to 98 MB and did not make it single-ABI.

**So the actual mechanism is distribution-level:** ship an **app bundle** (`flutter build appbundle`)
and let Play deliver only the matching ABI per device, or use `--split-per-abi` for direct APK
distribution. Both are correct; the universal APK is only a problem for sideloading.

**Resolved in Phase 1 — `llama_cpp_dart` will never contribute a native library on its own.** The
Phase 1 release APK still contains no `libllama.so`, and the package's own README says why:

> The Dart package contains no native binaries — they're shipped per platform from GitHub Releases.

So this is by design, not a misconfiguration. Through 0.9.0-dev.9 it was manual work —
`tool/fetch_native_libs.sh`, a Gradle `implementation(files(...))` and a local podspec.

**Superseded in 0.9.0-dev.12: the package now carries its binaries.** All three of the above are
deleted, and re-adding any of them ships every library twice.

| Platform | Artifact | How it arrives | How the engine is spawned |
|---|---|---|---|
| Android | `llama-cpp-dart.aar` (CPU + mtmd, **arm64-v8a only**) | inside the pub package; the package's `hook/build.dart` extracts the five `.so` files as bundled code assets | `LlamaEngine.spawn(libraryPath: 'libllama.so')` — a basename, which Android resolves |
| iOS | `llama.xcframework` (`ios-arm64`, `ios-arm64-simulator`, `macos-arm64`), dynamic | SwiftPM binary target, URL + checksum pinned in the published package. **SwiftPM only** — the package does not support CocoaPods | `LlamaEngine.spawnFromProcess(...)` — `Runner` links `@rpath/llama.framework/llama`, so dyld has loaded it before Dart runs |

A Hexagon/OpenCL AAR also exists for Snapdragon; the README marks it as pending physical-device
validation, so the CPU AAR is the Phase 3 default.

Since 2026-12-25 llama.cpp runs only the search embedder. The language model's library arrives the same
way, through a build hook:

| Platform | Artifact | How it arrives |
|---|---|---|
| Android | `libLiteRtLm.so` and `libStreamProxy.so`, **arm64-v8a only** | the build hook of `litertlm_dart` (a dependency of `flutter_edge_ai_litertlm`) downloads an archive from the project's GitHub releases at build time and checks its SHA-256. A supported platform whose archive is missing or different fails the build |
| iOS | `LiteRtLm.framework` and `StreamProxy.framework`, `arm64` | the same hook. Built on 2026-12-28 and run the same day on an iPad Pro (M1), where it wrote a summary; nothing measured |

The profile APK of 2026-12-25 carries both engines for arm64: `libLiteRtLm.so` at 25.6 MB
uncompressed, more than `libonnxruntime.so` at 22.2 MB, and llama.cpp's five libraries at 6.6 MB.
`tool/check_apk_native_libs.sh` checks for `libllama.so` and `libonnxruntime.so` but **not** for
`libLiteRtLm.so`.

Note the ABI asymmetry this creates: `sherpa_onnx` ships all three ABIs while the llama AAR and
LiteRT-LM ship **arm64-v8a only**. On an armeabi-v7a or x86_64 device the app would have speech and no
language model. That is one more reason ABI restriction has to happen at distribution (T5) rather than being
left to chance.

`android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.RECORD_AUDIO" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MICROPHONE" />
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
<uses-permission android:name="android.permission.WAKE_LOCK" />
<uses-permission android:name="android.permission.READ_CALENDAR" />   <!-- opt-in; never WRITE -->
<uses-permission android:name="android.permission.INTERNET" />   <!-- model downloads only -->

<application ...>
    <!-- class name is fixed by flutter_foreground_task; do not rename -->
    <service
        android:name="com.pravera.flutter_foreground_task.service.ForegroundService"
        android:foregroundServiceType="microphone"
        android:exported="false" />
</application>
```

Also set `android:usesCleartextTraffic="false"`. It holds for native code: the downloader and the plugins.
Dart's own sockets do not read it, so it does not stop Ask from using a model server at home over plain
HTTP; `refusalFor` in `server_address.dart` decides that ([03-ml-stack.md](03-ml-stack.md) §2.5).

`android:allowBackup="false"` on `<application>` is part of the privacy claim (decision D11). The default
is on, and Auto Backup would copy the transcript database to the owner's Google account.

Runtime rules that will bite you, spelled out in [04-audio-capture.md](04-audio-capture.md): the
foreground service must be started while the app is in the foreground, and `POST_NOTIFICATIONS`
must be granted before it starts or it fails silently.

Release builds must not sign with the debug keystore — the stock `build.gradle.kts` does, and it's
marked TODO. Fix before the first internal distribution.

---

## 6. iOS

Deployment target **16.0**, set by `IPHONEOS_DEPLOYMENT_TARGET` in the Xcode project. It was raised from
the scaffold's 15.0 for `flutter_gemma`, which is gone. No plugin needs 16 now: the highest floor among
them is 15.0 (`flutter_edge_ai` 2.9.6). Left as it is, because the current app has not been tried at 15.

The scaffold already uses the new UIScene lifecycle — `SceneDelegate.swift` with `FlutterSceneDelegate`,
and `AppDelegate` implementing `FlutterImplicitEngineDelegate`. Leave that alone.

The signing team is not in the Xcode project. Copy `ios/Flutter/Signing.xcconfig.example` to
`ios/Flutter/Signing.xcconfig` (git ignores it) and put your team ID there; picking a team in Xcode's
Signing tab writes it back into `project.pbxproj`, so don't commit that.

`ios/Runner/Info.plist`:

```xml
<key>NSMicrophoneUsageDescription</key>
<string>Minute records conversations so it can transcribe them on this device. Audio never leaves your phone.</string>

<key>UIBackgroundModes</key>
<array>
  <string>audio</string>
</array>
```

The usage string is user-facing copy and gets read during App Review — it should state the purpose
*and* the privacy fact.

`ios/Runner/Runner.entitlements` (new file; must be added to the Xcode target's
`CODE_SIGN_ENTITLEMENTS` build setting for all configurations):

```xml
<key>com.apple.developer.kernel.increased-memory-limit</key>
<true/>
<key>com.apple.developer.kernel.extended-virtual-addressing</key>
<true/>
```

Both are free and require no Apple approval. Without the first, an ONNX speech model and a
3B-class LLM resident at the same time will be jetsam'd on 6 GB devices. They raise the ceiling;
they do not remove it, which is why `InferenceScheduler` still enforces one model slot at a time.

**The iOS project does not use CocoaPods**, and building it does not need CocoaPods installed. Every
plugin with native iOS code, `sherpa_onnx_ios` included, is a Swift package that Flutter lists in
`ios/Flutter/ephemeral/Packages`. The integration was removed on 2026-12-28: it installed only the
`Flutter` pod, and it stopped the build on a Mac without CocoaPods. If Flutter writes an `ios/Podfile`
again, a new or changed plugin has no Swift package. Look for that plugin before committing the file.

`flutter build ios --profile` succeeds with Xcode 27.0 (2026-12-28). `Runner.app/Frameworks` then holds
`llama`, `SherpaOnnxC` (onnxruntime is inside it), `LiteRtLm`, `StreamProxy`, `sqlite3` and `objective_c`,
beside Flutter's own `App` and `Flutter`. That app was installed on an iPad Pro (M1, iOS 27.3) the same day.
Tried by hand, these worked: a speech model download and about a minute recorded and transcribed, a summary,
app lock, calendar names and a backup. No iPhone has run it, and no device gate has been run on iOS
([07-testing.md §8](07-testing.md#8-measured-results)).

Everything in Application Support is backed up to iCloud unless a file is marked excluded. Model files are
marked by the downloader. The language engine's caches are marked after each load, over the
`dev.flocs.minute/backup` channel in `AppDelegate.swift`. Nobody has checked on a device that the files carry
the mark. The database is not marked: an open question in [`decisions.md`](../decisions.md).

---

## 7. analysis_options.yaml

Strict. The lint set is small and every entry is there for a reason.

```yaml
include: package:flutter_lints/flutter.yaml

analyzer:
  language:
    strict-casts: true
    strict-inference: true
    strict-raw-types: true
  errors:
    prefer_const_constructors: error   # the highest-leverage Flutter perf lint
    unawaited_futures: error           # a dropped Future is a dropped error path
    avoid_dynamic_calls: error
  exclude:
    - "**/*.g.dart"
    - "**/*.drift.dart"
    - "build/**"

linter:
  rules:
    - prefer_const_constructors
    - prefer_const_constructors_in_immutables
    - prefer_const_declarations
    - prefer_const_literals_to_create_immutables
    - unawaited_futures
    - avoid_dynamic_calls
    - always_declare_return_types
    - prefer_final_locals
    - use_super_parameters
    - cancel_subscriptions      # every stream we open must be closed
    - close_sinks
    - avoid_slow_async_io
    - sort_pub_dependencies
```

`prefer_const_constructors` as an **error** rather than a warning is deliberate: a `const` widget is
built once and never rebuilt, and it is the single highest-leverage performance change available in
Flutter. Making it advisory means it gets ignored.

`cancel_subscriptions` and `close_sinks` matter more here than in a typical app — this codebase runs
long-lived audio streams, isolate ports, and LLM token streams, and every one of them is a leak if
it outlives its screen.

---

## 8. Verifying the toolchain

Phase 0 is not done until all of these pass:

```sh
flutter pub get                                            # the real test of §2
dart run build_runner build   # must exit 0
flutter analyze                                            # must be clean
flutter test
flutter build apk --release
unzip -l build/app/outputs/flutter-apk/app-release.apk | grep 'lib/'   # three ABIs; see §5
flutter build ios --release --no-codesign
```
