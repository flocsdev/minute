# Audio capture

The canonical format everywhere in this app is **16 kHz · mono · float32**. Every downstream
consumer assumes it, and sherpa's models will produce plausible-looking garbage rather than an
error if given anything else.

---

## 1. `record` ^7.1.1

`record` 7 requires Flutter ≥ 3.44 / Dart ≥ 3.12 and supports `pcm16bits` streaming on both
platforms. There is no float32 stream from any Flutter package, so convert in Dart — it's trivial
and cheap:

```dart
// lib/features/capture/audio/pcm.dart
Float32List pcm16ToFloat32(Uint8List bytes) {
  final n = bytes.lengthInBytes >> 1;
  final src = bytes.buffer.asInt16List(bytes.offsetInBytes, n);  // host little-endian
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    out[i] = src[i] / 32768.0;
  }
  return out;
}
```

### Configuration

```dart
final config = RecordConfig(
  encoder: AudioEncoder.pcm16bits,
  sampleRate: 16000,
  numChannels: 1,
  echoCancel: false,          // M21: on iOS this is the voice-processing unit (phone-call path)
  noiseSuppress: false,       // M21: VOICE_RECOGNITION must arrive unprocessed; don't add it back
  autoGain: false,            // AGC wrecks speaker embeddings — keep it off; see §2a
  streamBufferSize: 4096,     // ~128 ms at 16 kHz mono s16
  audioInterruption: AudioInterruptionMode.pauseResume,
  androidConfig: const AndroidRecordConfig(
    audioSource: AndroidAudioSource.voiceRecognition,  // 16 kHz-native, predictable processing
    manageBluetooth: false,   // M21: SCO makes a headset's call mic the input
  ),
  iosConfig: const IosRecordConfig(
    categoryOptions: [
      IosAudioCategoryOption.mixWithOthers,                      // required with pauseResume
      // no allowBluetooth (M21): HFP input would make a headset the microphone
      IosAudioCategoryOption.allowBluetoothA2DP,
      IosAudioCategoryOption.overrideMutedMicrophoneInterruption, // iOS 14.5+
    ],
    allowHapticsAndSystemSoundsDuringRecording: true,   // a ring is not an interruption; answering is
  ),
);

// Register BEFORE startStream — see below.
await recorder.setOnConfigChanged(_onEffectiveConfig);   // see §2 — do not skip this
final Stream<Uint8List> pcm = await recorder.startStream(config);
```

**Corrected in Phase 1.** There is no `onConfigChanged` stream on `AudioRecorder`. The API is
`Future<void> setOnConfigChanged(void Function(RecordConfig)? callback)` — a callback setter over a
`MethodChannel`, registered once and cleared by passing null (`record` 7.1.1,
`record.dart:110`).

Two consequences the stream shape hides:

1. **It fires only when the platform disagreed** — the plugin's own doc comment says *"Only called
   when at least one field differs from what was requested."* Silence means the request was honored;
   there is no confirming callback to wait for. So the effective rate starts as the requested rate
   and is corrected if and when the callback arrives.
2. **It can fire after audio is already flowing.** The resampler therefore has to switch rate
   mid-stream rather than being constructed once with a known rate — which is the same capability
   the Bluetooth-mid-session gate in Phase 2 needs, so it costs nothing to have from the start.

`autoGain: false` deserves the comment it has. Automatic gain control continuously rescales the
signal, which is fine for intelligibility and actively harmful for speaker embeddings — the
embedder starts describing the AGC's behavior instead of the voice. Speech that arrives too quiet is
raised in the engine instead, in a way that does not do that: §2a.

**Comparing Android's microphone modes.** `--dart-define=MINUTE_ANDROID_SOURCE=camcorder|unprocessed|mic`
builds the app with another `AudioSource`; anything it does not know falls back to `voiceRecognition` and
says so in the log. The `input:` line names the source when it is not the default. It is there to be
measured with on a phone and goes away once one of them has won
([13-capture-quality-plan.md §6](13-capture-quality-plan.md)).

---

## 2. The sample-rate trap

**Do not assume the requested 16 kHz was honored.** The headline change in `record` 7.1.0 is that
platforms now eagerly clamp to device and codec capabilities and report the effective configuration
through `onConfigChanged`. Bluetooth SCO routes in particular commonly hand back 48 kHz.

sherpa's models are 16 kHz-only and will not complain — they will transcribe nonsense.

So: **always run audio through the resampler**, unconditionally, as an identity operation when the
rates already match.

```dart
// lib/features/capture/audio/resampler.dart
class Resampler {
  Resampler({required int inputRate, int outputRate = 16000});
  Float32List process(Float32List input);   // identity when inputRate == outputRate
  void setInputRate(int rate);              // the platform can change its mind mid-stream
}
```

**Corrected in Phase 1: linear interpolation is not adequate here, and the reason is arithmetic.**
The original text said to upgrade to a windowed-sinc filter only if field recordings showed
aliasing. Measuring first was cheaper than waiting for a field report, and the result is not
marginal:

48000/16000 is exactly **3**. Every output sample lands on an input sample, the interpolation
fraction is always zero, and linear interpolation degenerates into raw decimation with no filtering
whatsoever. Measured on a synthetic sweep through a linear-interpolation resampler, tones at 10, 12,
15 and 20 kHz all reappeared **at unity gain**, folded into the speech band — a 15 kHz input coming
back as a full-amplitude 1 kHz tone. Straight into SenseVoice's filter bank, on precisely the
Bluetooth route the resampler exists to protect.

So the implementation is a windowed-sinc fractional-delay filter from a precomputed 128-phase table:
64 taps, Hamming window, cutoff at 0.48 of the lower Nyquist. The design was swept rather than
picked. Measured, 48 kHz in:

| | 32-tap Blackman @0.45 | **64-tap Hamming @0.48** |
|---|---|---|
| Passband 1–5 kHz | 0.00 to −0.48 dB | **±0.03 dB** |
| 6 kHz (fricatives) | −1.91 dB | **+0.02 dB** |
| 7 kHz | −5.10 dB | **−0.91 dB** |
| 9 kHz → folds to 7 kHz | −20 dB | **−60 dB** |
| 10–20 kHz rejection | −35 to −81 dB | **−64 to −83 dB** |

Cost is 64 multiply-adds per output sample — about 1 M/s at 16 kHz out, against the root isolate's
~1 ms per 128 ms budget. The 9 kHz row is the one that decided it: that content folds to 7 kHz,
just inside the band, and it is exactly what a phone mic in a room produces.

The filter is centred on the read position, so each call holds back half a kernel of lookahead and
emits it on the next one. Nothing is lost except the final half-kernel of a stream, which is under
a millisecond.

Log the effective configuration on every `recordings` row. When a field bug report says "the
transcript is gibberish", the first question is what rate the device actually gave us, and the
answer needs to already be in the database.

---

## 2a. Quiet speech

A phone on a table hears people at about −45 dBFS RMS with peaks at −25. The recognisers can live with
that. Silero cannot: it drops much of it before a recogniser is asked. So there are two gains, in
`speech_gain.dart`, and each audio goes to one place only (decision M30):

| | Who hears it | Gain |
|---|---|---|
| The detector's copy | Silero, nobody else | Per 512-sample window: −3 dBFS over the largest peak of the last 10 s, this window included. 0 to +30 dB, clipped |
| An utterance | Recogniser, turn splitter, speaker model | **One constant**: its own peak to −3 dBFS, at most +40 dB. Silence is left alone |
| The chunk WAVs | Playback, export, *Transcribe again*, Re-detect | None. Stored as captured |

- **The detector only says where.** `SpeechFinder` cuts each utterance, pre-roll included, out of a ring
  of the captured samples. The samples sherpa hands back are thrown away.
- **Why not one gain for both.** The detector's gain moves, and a speaker model that hears it describes
  the gain along with the voice. That is the same reason the platform's AGC is off.
- **The ring grows.** It holds about 14 s. While somebody is speaking nothing of theirs is overwritten, and
  it doubles instead, as sherpa's own buffer does for the same utterance; real meetings had some of 131 s
  (8 MB). It is back to 14 s for the next recording.
- **Buffers do not matter.** The detector gets whole 512-sample windows one at a time, so a live recording
  and a replay of its chunks are cut in the same places.
- **An interruption starts it over**: the gain's memory is emptied with the detector, and no pre-roll
  reaches back across the gap.
- **The limit of it.** Somebody quiet within 10 s of somebody loud is heard at the loud one's gain. And
  no gain brings back what the room's noise covered, so the "move the phone closer" advice stays.

After every transcribed recording the log says how loud its speech was, numbers only:
`speech level −45 dBFS rms, peak −25, gain up to +30 dB`.

## 2b. No piece longer than 16 seconds

With the gain the detector hears people without a pause for longer, and a recogniser's memory grows with the
longest piece it is given. On the S23 a replay was stopped after one chunk whose utterances were 22 to 27 s
long. So `SpeechFinder` hands on nothing longer than `VadTuning.maxSpanDuration`, 16 s, live, replayed or
imported (decision M31):

- **Two limits.** At 12 s sherpa starts to accept a shorter pause (`maxSpeechDuration`). It is not a cap, and
  real meetings gave 131 s. At 16 s `cappedSpans` cuts.
- **Where it cuts**: in the middle of the quietest 200 ms between 10 and 16 s, measured on the captured
  audio and not on the detector's copy, whose gain moves.
- **What it leaves**: the pieces follow each other sample for sample, with no pre-roll and no overlap. None is
  shorter than 1.5 s; if the rest would be, the cut moves earlier.
- **Order**: after joining, before levelling and before the turn splitter. So each piece has its own constant
  gain, and a join (12.25 s at most) is never cut apart again.

Voices are not affected by a cut in the middle of a sentence: both pieces are matched against the archive as
any other.

---

## 3. Background recording

**`record` 7 removed its Android background service.** From the v7.0.0 changelog: *"Android:
Breaking change — Remove background recording service."* The maintainer's own `doc/bg_recording.md`
states the recommended approach is an external package such as `flutter_foreground_task`.

### Android

Manifest entries are in [01-toolchain.md §5](01-toolchain.md#5-android). Runtime rules that will
bite you:

- **The foreground service must be started while the app is in the foreground.** Android 14's
  `while-in-use` FGS-type check rejects a `microphone` service started from the background. Start it
  in the same user gesture as the record tap, *before* `startStream`.
- **`POST_NOTIFICATIONS` must be granted first** (Android 13+) or the service fails silently.
- `BOOT_COMPLETED` receivers may not start a `microphone` FGS → `autoRunOnBoot: false`.
- `allowWakeLock: true`, `allowWifiLock: false` — nothing here needs the network.

**Architecture choice, and it is a real fork in the road.** `flutter_foreground_task` runs its
`TaskHandler` in a *separate background FlutterEngine and isolate*, and the plugin's own reference
app puts the recorder inside it. **Don't do that.** Use the service purely as a process and
permission keep-alive with a no-op handler:

```dart
class KeepAliveHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime t, TaskStarter s) async {}
  @override
  void onRepeatEvent(DateTime t) {}
  @override
  Future<void> onDestroy(DateTime t, bool isTimeout) async {}
}
// started with ForegroundTaskEventAction.nothing()
```

The microphone background exemption is granted to the **process** by the existence of a running
`microphone`-typed foreground service. It does not matter which isolate holds the `AudioRecord`.
Keeping the recorder in the root isolate means one capture code path for both platforms instead of
two, and no `sendDataToMain` marshalling for every audio buffer.

Fall back to the in-handler design **only** if device testing shows the root engine being throttled
— which is a real possibility on aggressive OEM ROMs and is why
[02-architecture.md §4](02-architecture.md#4-isolate-topology) requires the capture pipeline to be
isolate-location-agnostic from day one. Validate this on a Xiaomi or OnePlus in Phase 2, not later.

### iOS

`UIBackgroundModes: [audio]` plus the microphone usage string
([01-toolchain.md §6](01-toolchain.md#6-ios)).

`record` 7 manages `AVAudioSession` itself — the `manageAudioSession` escape hatch was removed — and
v7 fixed respecting the system `shouldResume` flag on interruption. Use `audio_session` **only to
observe** `interruptionEventStream` and `becomingNoisyEventStream` so the UI can say "paused —
a phone call took the microphone". Configuring the category through `audio_session` would fight
`record` for ownership of the session.

**Playback is the one exception, and only while nothing records** (P8). `record` leaves the
category at `playAndRecord`, which plays through the earpiece, so the player sets spoken-audio
playback when it opens a file and deactivates the session when it closes — `record` sets its own
category again on every start. Deactivating matters on Android: the player's audio focus would
otherwise be lost to `record`'s focus request at the next Record, and `audio_session` reports that
loss on the same `interruptionEventStream` this section observes, pausing the new recording.
`CaptureController.start` awaits `PlaybackGuard.releaseForRecording()` before the microphone opens.

Also present the lock-screen surface: elapsed time and a stop control, so the user is never in a
state where the phone is recording and there's no visible way to stop it.

---

## 4. Interruption policy

Handled centrally in `CaptureController`, identically on both platforms.

1. **On interruption begin** — close the current chunk cleanly, flush it to WAV, and write a
   `transcript_segments` row with `isGap = true` carrying the start and end of the gap. The
   transcript renders `⟨ interrupted — 2 min 04 s ⟩`, never a silent splice. A transcript that
   quietly joins two sides of a two-minute hole is worse than no transcript, because it reads as
   continuous.
2. **Never auto-resume without a UI signal.** The user must press Resume. A recorder that silently
   restarts after a phone call is a privacy incident, regardless of what the OS permits.
3. **On resume failure** (the user took a twenty-minute call) — finalize the recording, notify, and
   offer "continue as a new recording".
4. **Android mic steal** — another app taking the input terminates the stream. Surfaces through
   `record`'s error stream; treat it exactly like an interruption.
5. **Route changes** (headphones unplugged, Bluetooth drops) — `becomingNoisyEventStream`. Recording
   continues on the new route; log the change against the recording, because the sample rate may
   have just changed underneath you (§2).
   Since `record` 7.2 the plugin has its own say when the *input* device goes: its default is to
   pause, which nothing in `CaptureSession` would notice. `RecordConfig.audioRouteChange` is set to
   `follow` so the phone's own microphone takes over. Not tried with real hardware.

**Wake lock:** hold `wakelock_plus` only while the recording screen is foregrounded, so the live
transcript doesn't dim during a meeting the user is watching. Release it in the background —
screen lock is fully supported and holding a wake lock there is just battery theft.

---

## 5. Chunking

Thirty-second chunks written to disk as WAV, ported from the parent app's meeting pipeline. The
motivation there was bounded memory; on mobile it matters more, not less.

- 30 s at 16 kHz mono float32 = 1.92 MB in flight; written as int16 that's ~960 KB per chunk.
- A 2-hour meeting is 240 chunks, ~230 MB of WAV.
- Use sherpa's own `writeWave()` from `wave_writer.dart` so the headers match what its `readWave()`
  expects — hand-rolled RIFF headers are a needless source of subtle bugs.
- Chunks go to `<Application Support>/recordings/<uuid>`, one directory per recording, from the first chunk
  on. Until 2026-12-25 that was the temporary directory, which Android empties when storage runs low
  ([05-data-layer.md §7](05-data-layer.md#7-where-the-audio-is), decision D12).
- **Retention:** *Keep audio* in Settings decides. Kept chunks stay as they are and are stitched when
  something plays or exports them; otherwise they are deleted once the transcript is committed. The Minute
  detail screen states which, because timecodes stop being tappable without audio.

Chunk index encodes position: chunk *n* starts at `n × 30 × 16000` samples. That relationship is
what lets the pipeline reconstruct a timeline-aligned buffer for post-hoc speaker attribution
without keeping the whole recording in memory.

---

## 6. Permissions

| Permission | When asked | If denied |
|---|---|---|
| Microphone | On the first press of Record, where the reason is obvious | App still opens. The record bar explains and routes to Settings — no dead end. |
| Notifications (Android 13+) | Before the first recording, with the honest reason: *"So recording keeps working when your screen is off"* | Recording still works in the foreground; background recording is unavailable and the app says so rather than failing mysteriously. |
| Calendar, reading only | When *Names from calendar* is turned on (§8), never by a recording | The setting stays off and its row says why. |

Never a permission wall before the value is visible. The first run (G14) asks for
no permission at all.

---

## 7. Record from outside the app

On Android (decision P10) and, with fewer ways in, on iOS (P13). None of them records by itself: each leaves a
request, and `RecordControl` presses Record.

### Android

Three things on the phone open Minute already recording:

| | What | Says |
|---|---|---|
| Launcher shortcut | `res/xml/shortcuts.xml`, on a long press of the icon | *Record* |
| Quick Settings tile | `RecordTileService` | *Record*; lit with *Recording*; *Paused* |
| Home-screen widget | `RecordWidgetProvider`, one cell, wider on request | *Record*; `live` with *Recording*; *Paused* |

**None of them records.** They bring the app to the front and press Record there. Android starts the
microphone's foreground service only for an app that is in front (§3), and a recorder that starts unseen is
not one this app wants. From the lock screen the tile asks for the unlock first. None of them stops a
recording either: while there is one, they open its screen.

```
shortcut · tile · widget
   └─ RecordActivity          no window, own task; QuickStart.request(), then MainActivity
        └─ MainActivity       onPostResume → "requested"
             └─ QuickStart    lib/features/capture/quick_start.dart; takes the request, once
                  └─ RecordControl    presses Record: the same path as a tap
```

| `dev.flocs.minute/quick_start` | |
|---|---|
| Dart → native | `takeRequest() → bool`, `report('idle' \| 'recording' \| 'paused')` |
| native → Dart | `requested` |

- **`RecordActivity` stands in front of `MainActivity`, and has to.** The launcher starts a static shortcut
  with `FLAG_ACTIVITY_CLEAR_TASK`, and that cannot be turned off. Aimed at `MainActivity`, *Record* pressed
  during a recording would destroy the activity, the Flutter engine and the recording. It also keeps the
  request out of `MainActivity`'s intent, from which Android recreates a killed task: the app opened from its
  icon the next day would start to record. And it is not exported, so no other app can start a recording.
- **One way to start.** `RecordControl` serves the requests, so models, permissions, the failure band and
  `PlaybackGuard` are the tap's own. It is mounted as long as the shell is, also under the keyboard, which only
  hides it. A request waits on the native side until it is there. During the first run it is dropped.
- **Where the user was.** The recording screen opens over any page. If the recording could not start, the app
  goes back to its first page, because the failure band is there and would otherwise be covered.
- **The state is a value in the process** (`object QuickStart`), not a preference: written to disk,
  "Recording" would outlive a process killed while recording. It is reset when the engine goes, because a
  recording goes with it.
- **The tile is not an *active* tile.** The system keeps an active tile's last state and shows it without
  asking. This one is asked each time the shade opens, so after a kill it says *Record*.
  `requestListeningState` does nothing for such a tile; while the shade is open it redraws itself.
- **The widget can be stale, and that is the one gap.** A launcher keeps what it was last given, so after a
  kill the widget says *Recording* until the app is next opened. Tapping it then opens the app and starts
  nothing: a widget that says *Recording* sends another action than one that says *Record*.

### iOS

| | What | Says |
|---|---|---|
| Home Screen quick action | `UIApplicationShortcutItems` in `Info.plist`, on a long press of the icon | *Record* |
| App Intent *Start recording* | `StartRecordingIntent`, offered by `MinuteShortcuts` in Shortcuts, Spotlight and Siri without setting anything up; it can be put on the Action button | *Record* |

```
quick action ─ QuickStartBridge ─┐    a scene delegate: at connection when cold, as an action when warm
App Intent ─── perform() ────────┤    iOS brings the app to the front (openAppWhenRun)
                                 └─ QuickStart.request()    ios/Runner/QuickStart.swift
                                      └─ app active → "requested"
                                           └─ QuickStart → RecordControl    as on Android
```

The channel and the Dart side are the same. What differs:

- **The request waits in `QuickStart`, a flag in the process and not in the bridge.** An intent can run before
  there is a Flutter engine, and the bridge is only made with one. Nothing is written to disk. Two presses
  before it is taken are one recording.
- **It is announced when the scene is active**, or at once when it already is. iOS opens the microphone only
  for an app in front. Flutter has by then sent `inactive`, on the way into the foreground, and that is where
  App lock falls: the lock is down before the request arrives, and the recording starts under the cover, as on
  Android. `resumed` may still be on its way, and nothing here waits for it. A request made *while* the Face ID
  prompt is up is announced when the prompt is gone, passed or not, because the prompt makes the app inactive.
- **A cold start is not announced to anyone.** Dart asks when `RecordControl` is mounted. With App lock on, that
  can be under the prompt, and the recording starts there.
- **The intent asks for the device to be unlocked** (`requiresLocalDeviceAuthentication`), as the tile does. The
  quick action needs no such thing: the Home Screen is behind the unlock.
- **Said to Siri during a recording, it interrupts that recording.** Siri takes the microphone, which is an
  interruption like any other (§4): a gap is written and the recording stays paused. The request then opens
  the recording screen, where *Resume* is, and never resumes by itself.
- **The system is told that the action exists, and nothing else.** The intent has no parameters and no result,
  and nothing is donated: no title, no transcript, no audio. What Siri does with the spoken phrase is Apple's,
  and outside this app.
- **`report` is accepted and dropped.** Nothing outside the app shows the recorder's state on iOS.

There is no Control Center control, no widget on the Home or Lock Screen, and no Live Activity. Each needs a
widget extension, a second target with its own signing, and an app group to know whether the microphone is open.

---

## 8. Names from the calendar

Decision P11. Off by default. A recording that starts in a meeting takes the meeting's name; without this it is
named by its time until a summary names it.

```
CaptureController.start
   ├─ session.start           the microphone is open, the row is written with its time as title
   └─ CalendarNamer.name      not awaited
        ├─ CalendarPort       the events between the start and 10 minutes later; 5 s to answer
        ├─ meetingNameAt      exactly one distinct meeting, or nothing
        └─ nameIfUnnamed      the statement a summary names with: only while `title_is_auto`
```

| `dev.flocs.minute/calendar` | |
|---|---|
| `events(fromMs, toMs)` | title, begin, end, all-day, declined, cancelled, for each event that overlaps the window. A recurring one is there once per time it takes place |
| `access()`, `requestAccess()` | `granted`, `denied` or `blocked`. Android only |

- **Which meeting.** One in progress (`begin <= start < end`), or one that begins within 10 minutes. All-day,
  declined, cancelled and untitled events are left out first. If one is left it gives the name, on one line and
  cut after a word at 80 characters. Two overlapping meetings, or one ending as the next is about to begin,
  give none.
- **One meeting in several calendars is one.** A work calendar and a shared one often hold the same event. Events
  with the same begin, the same end and the same title, whatever its spacing and capitals, count once. The same
  title at other times, or another title at the same times, is another meeting.
- **The recording never waits.** No calendar, no answer, no access or an error leaves the time as the name and a
  line in the log without the title. An answer that comes after Stop still names the recording; after Discard it
  finds no row, and after a rename it changes nothing.
- **A name is given once.** After the calendar, a summary does not rename it, for the reason in `title_is_auto`:
  archive paths are made of titles. An answer saved while it still had its time finds it by the old path
  (`mayHaveHadOtherNames`).
- **Android's permission is asked for by `Calendar.kt`.** `permission_handler` has no permission for reading
  alone: it refuses `calendarFullAccess` without asking unless the manifest declares `WRITE_CALENDAR`. Adding
  that line to get rid of the Kotlin would give Minute the right to change people's calendars.
- **Access can go while the setting is on**, in the phone's settings or because a backup was restored on a new
  phone. The row looks when Settings opens and when the app comes back to it, and says that recordings are named
  by their time. Nobody is asked anything during a recording.
- **The platforms differ.** Android reads only the calendars switched on in the calendar app; EventKit does not
  say which those are, so iOS reads all of them. iOS has no reading without writing either: its *full access* is
  the only one that shows events. Android does not tell a question that was closed from one refused for good, so
  both lead to the phone's settings.

Imports are not named this way; they carry the name of their file. The recording screen and the record bar show no
title, so the name is first seen in the list. The recording notification keeps the time: a meeting's name would
stand on the lock screen.

The iOS half was tried by hand on an iPad Pro (M1) on 2026-12-28, and a recording took its name from
the calendar. The rules above were not gone through one by one there, and no iPhone has run it.
