# 13 · Capture quality, language, and playback — plan

Three complaints from use, one cause each, and the change for each. Decisions are logged as P8,
M20 and M21 in [decisions.md](../decisions.md). A fourth, later one is §6 (M30).

| Complaint | Cause found in the code | Change |
|---|---|---|
| "There is no way to listen to a recording" | No player exists. Audio is deleted at finalisation unless `recording.retain_audio` is set, and **no screen sets it** | A player on the detail screen, driven by the utterance strip; a *Keep audio* row in Settings |
| "The recording quality is poor" | Platform voice processing is switched on over a source that is supposed to be raw, and a connected headset silently becomes the microphone | Processing off, the phone's own microphone, and the input named on the recording screen |
| "Transcription keeps picking up random languages" | No recogniser is ever told the language, and every VAD segment — some 300 ms long — is decoded and language-identified on its own | A *Spoken language* setting for the models that accept one; short segments joined to the next before decoding |

---

## 1. Playback (P8)

**Where the audio comes from.** The chunk WAVs already on disk, stitched into one file by the
export's own `stitchWav` + `silenceFor` — interruptions come back as silence of their real length,
so every transcript timecode is the same instant in the player. Stitched once per visit to the
detail screen into `<temp>/playback/`, deleted when the screen goes away and on first use after a
launch. A stitched copy that outlived *Discard audio* would be audio the user was told was gone.

**Player.** `just_audio` over a local file — no network path exists for it to take. Behind a
`PlaybackEngine` interface so the controller is tested with a fake.

**Audio session.** `record` sets `playAndRecord` itself on every start (`record_ios`
`initAVAudioSession`), and that category routes playback to the earpiece. So playback configures
the session for speech playback before it plays, and only while nothing is recording — the rule in
`04-audio-capture.md` §3 (never configure the session while `record` owns it) still holds.
Starting a recording stops playback first.

**Controller.** `playbackControllerProvider`, an `autoDispose` family per recording: idle →
preparing → ready (position, duration, playing) | failed. Disposing it stops the player and deletes
the stitched file.

**Screen.**
- The strip gets `position` and `onSeek` — it was built as the scrubber and never wired.
- A transport line under it: play/pause, back 10 s, forward 10 s, `03:12 / 41:05` in mono
  (ten because Material has `replay_10` / `forward_10` and no fifteen).
- A transcript turn is a target: tap it to play from its start (the whole turn, because a
  timecode alone is 62×18 — under the 48 floor). The turn being heard has its timecode in
  `text` instead of `mute` — luminance, not hue.
- Audio not kept: no transport; the meta line already says *audio removed*.

**Settings.** *Keep audio · After transcription / Removed* in the Transcription panel, stating the
cost (≈115 MB an hour). Default unchanged (off).

## 2. Capture quality (M21)

| Setting | Was | Now | Why |
|---|---|---|---|
| `echoCancel` | true | **false** | iOS: switches on the voice-processing I/O unit — the phone-call path, tuned for a mouth at the microphone, which suppresses voices a metre away. Android: an `AcousticEchoCanceler` with nothing playing to cancel |
| `noiseSuppress` | true | **false** | Android's CDD requires `VOICE_RECOGNITION` to arrive *without* noise reduction; we were adding it back. Suppression artefacts cost modern ASR more than the noise does |
| Android `manageBluetooth` | true | **false** | Starts SCO when a headset is connected: the recording comes from the earbud's 8–16 kHz call microphone, which hears its wearer and no one else |
| iOS `allowBluetooth` | on | **off** | The same, on iOS (HFP input) |

The recording screen states the input under the meter — `PHONE MIC`, `WIRED MIC`, `USB MIC` — and
the measured rate when the resampler is engaged (`PHONE MIC · 48 kHz → 16 kHz`). iOS reads the
active route; Android reads the attached inputs and applies Android's own priority (USB, then
wired, then built-in), since `AudioRecord`'s routed device is not exposed by any plugin we use.

**Needs a device to confirm**, by ear, with §1: record the same room with the old and new
configuration and listen to both.

## 3. Language (M20)

**The setting.** `transcription.language`: `auto` or a language code. It reaches the recogniser
only where sherpa takes one:

| Recogniser | Can be told the language | How |
|---|---|---|
| Whisper base / small | yes (≈99 languages, not Cantonese) | `OfflineWhisperModelConfig.language` |
| SenseVoice | zh, en, ja, ko, yue | `OfflineSenseVoiceModelConfig.language` |
| Qwen3-ASR, Parakeet, Dolphin | **no** — sherpa 1.13.8 exposes no field | — |
| Moonshine (all) | English only, nothing to choose | — |

Where the pick cannot be honoured, the setting says so under the model, rather than appearing to
work. The language is part of the loaded recogniser's identity (`AsrModelPaths.loadKey`), so
changing it reloads the model at the next recording rather than being ignored.

**Joining short segments** (`SegmentJoiner`, in `vad_segmenter.dart`, pure). A segment under
1.5 s is held; if the next one starts within 1.0 s it is decoded together with it and the audio
between them. One held more than 1.0 s with no speech under way is decoded alone, as now. A gap
or the end of a recording releases it first, so words either side of an interruption never share
a segment. Why it helps every model, pinned or not: language identification and decoding both get
context, and a 300 ms "yeah" stops being a language-ID coin toss. What it costs: a back-channel
joined to the next speaker's turn takes that speaker's colour — under 1 s it was never attributed
anyway (`_minimumEmbedMs`).

**Fixed on the way.** The pre-roll lookup used VAD-relative positions as ring positions, which
stopped being the same thing after the first interruption — every utterance after a gap lost its
pre-roll. The engine now tracks where each VAD epoch starts in the ring.

## 4. Tests

- `spoken_language_test` — what each model does with each pick.
- `segment_joiner_test` — join, refuse (gap, length), expiry, flush, overlap.
- `playback_controller_test` — states, seek-before-ready, Record takes the session back, the
  stitched file deleted on dispose and swept after a crash; real stitching, fake player.
- `input_route_test` — Android priority and iOS route mapping.
- `offline_model_config_test` — SenseVoice gets the language; `loadKey` includes it.
- Existing engine/capture tests stay green; `FakeAsrEngine` follows the `loadedKey` rename.

## 5. Status

Implemented 2026-10-16. `flutter test`: 1720 passed, 1 skipped (1678 before; 42 new).
Not yet run on a device — the A/B listen in §2 and a pinned-language recording are owed.

On device (not runnable from CI): the A/B listen in §2, and one recording in a pinned language on
Whisper and on SenseVoice.

## 6. A phone on a table, and more than one language (M30)

Added 2026-12-25, after two real recordings on the S23 came out poor. Speech arrived at about −45 dBFS RMS,
peaks at −25, over noise at −59. Two causes, measured apart:

| Cause | Change |
|---|---|
| The voice detector does not hear quiet speech, so the words are never decoded | It listens to a copy raised by up to 30 dB; the audio transcribed is the captured one at one constant gain per utterance ([04-audio-capture.md §2a](04-audio-capture.md#2a-quiet-speech)) |
| The Parakeet v3 file writes invented English for Polish and Hungarian | Parakeet Ultra int8 is the default, and v3 is retired |

**The first real recording on the S23 with both was stopped by the memory guard.** The detector now takes
most pauses for speech, so utterances grew to 27 s, and a recogniser's memory grows with the longest one.
Since the same day no piece is longer than 16 s ([04-audio-capture.md §2b](04-audio-capture.md), M31), which
also took the table speech from 22.1% to 19.5% of words wrong on the Mac.

Results, and the rules they were judged by, are in [07-testing.md §8](07-testing.md#8-measured-results).
Capture itself is unchanged: voice processing and `autoGain` stay off (§2), and chunk WAVs hold what the
microphone gave.

**Owed on a phone**

1. Ultra, the gain and the 16 s cap on the S23, on the recording that was stopped and on a new one.
2. **Which microphone mode hears a table best.** `VOICE_RECOGNITION` was chosen for being unprocessed, not
   for being loud, and nobody has compared it. Build with
   `--dart-define=MINUTE_ANDROID_SOURCE=camcorder`, then `unprocessed`, then `mic`, then without it. Same
   room, phone in the same place, the same speech played from the same loudspeaker. Compare the
   `speech level` line and the transcripts; the `input:` line says which source a recording used. The winner
   becomes the default and the switch is removed. `UNPROCESSED` is optional for manufacturers.
3. More real recordings with several people and languages, to settle the detector's threshold: 0.7 was
   better on the synthetic audio and lost speech in the only real one.
