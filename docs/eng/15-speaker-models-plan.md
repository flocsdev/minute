# 15 · Speaker models — measured, and voices across models

The speaker models were measured for the first time, and the one that shipped could not tell
voices apart. It is retired. CAM++ zh-en replaces it as the default, TitaNet small is offered
beside it, and both carry thresholds from the measurement rather than a guess. Because a new
model knows none of the archive's voices, voices are now learned per model and can be taught to a
new one from kept audio. Re-detect speakers works on recorded meetings for the first time, and
asks how many people spoke. Decision M22 in [decisions.md](../decisions.md).

## 1. What was there

- **One speaker model**, CAM++ VoxCeleb (3D-Speaker, 29.6 MB), with a match threshold of 0.35
  that its own comment called "a considered guess, not a measurement", and a catalog width of
  192.
- **One segmentation model**, pyannote segmentation 3.0 int8 (1.5 MB), behind *Re-detect
  speakers* on a recording with kept audio.
- Profiles compared only within one `embeddingModelId`, so a model change would have silently
  forgotten everyone.

## 2. The eval

`tool/fetch_speaker_eval.sh` builds the set from LibriSpeech test-clean (CC BY 4.0, already
fetched for the ASR eval) with `tool/build_speaker_eval.py`; `tool/speaker_eval.dart` scores it on
the dev machine against the macOS sherpa library — the same sherpa-onnx code as the phone.

- **Verification** — 480 utterances, 40 speakers (12 each, 2–15 s, spread across chapters),
  every pair, at full length and cut to 3 s and 1.5 s from the middle, clean and with white noise
  at 15 dB. Equal-error rate, and the distance at which different people are judged the same voice
  1% and 0.1% of the time (*FMR*), with the share of one person's pairs split at that distance.
- **Separation** — eight synthetic meetings of 2, 3, 4 and 6 voices, ~4 minutes each: random
  turn-taking, a quarter of turns cut to a 0.8–2 s reply, one in ten overlapping the previous
  turn. Re-detect's own pipeline, given the speaker count and at clustering thresholds 0.3–0.9,
  scored as diarization error rate (missed + false alarm + confusion over reference speech, 10 ms
  frames, no collar, overlap counted, greedy mapping — which can only overstate it).

**What it is not.** LibriSpeech is read speech recorded at home. It is cleaner than a phone on a
table, nobody talks over anybody by more than a second and a half, and every voice is a stranger
to every model. The numbers rank models and set thresholds; they are not a promise about a room.

## 3. Results

Measured 2026-10-21 on an Apple-silicon Mac, sherpa-onnx 1.13.8. Raw output:
`build/speaker-eval/` (not in git); re-run with `tool/fetch_speaker_eval.sh` then
`dart run tool/speaker_eval.dart [--snr 15] [--diarize all]`.

### 3.1 Verification — is this the same voice?

Equal-error rate, full length / 3 s / 1.5 s. *FMR 0.1%* is the distance at which one
different-speaker pair in a thousand is merged; *split* is the share of same-speaker pairs farther
than that.

| Model | Size | Clean EER | 15 dB EER | FMR 0.1% (15 dB, full) · split | ms / utterance |
|---|---|---|---|---|---|
| **CAM++ VoxCeleb** (shipped) | 29.6 MB | **38.9** / 27.0 / 15.3 % | 39.4 / 31.6 / 20.0 % | 0.050 · 98 % | 135 |
| **CAM++ zh-en** (new default) | 28.3 MB | **0.82** / 1.05 / 2.32 % | 1.67 / 2.23 / 4.62 % | 0.473 · 9 % | 134 |
| TitaNet small | 40.3 MB | 1.40 / 1.52 / 2.75 % | 2.79 / 2.90 / 5.32 % | 0.438 · 13 % | 96 |
| ERes2NetV2 | 71.4 MB | 3.24 / 4.03 / 8.14 % | 5.44 / 7.05 / 13.2 % | 0.266 · 31 % | 728 |
| WeSpeaker ResNet34-LM | 26.5 MB | 11.6 / 13.8 / 21.7 % | — | — | 394 |
| WeSpeaker CAM++-LM | 29.3 MB | 47.4 / 35.8 / 37.4 % | — | — | 135 |

**The shipped model could not tell voices apart.** Its error *falls* as utterances get shorter,
and same- and different-speaker distances overlap almost completely (medians 0.38 and 0.60 at full
length, 0.15 and 0.25 at 3 s). At its threshold of 0.35 most different people at 3 s were the same
voice. It is not LibriSpeech: on sherpa-onnx's own speaker-ID test recordings (three Mandarin
speakers, 14 takes) two different people came out at 0.034 and one person's two takes at 0.923,
while CAM++ zh-en put every same-speaker pair under 0.35 and every different pair over 0.54. The
other 512-dim VoxCeleb export, WeSpeaker CAM++-LM, fails the same way; why both do in sherpa's
pipeline is not known, and nothing here depends on knowing. The catalog's 192 for it was wrong —
the file says 512.

**Thresholds** are the 15 dB FMR-0.1% distance, rounded toward splitting: noise moves different
people *closer*, so the clean figure (0.521 / 0.543) would merge more of them in a room. CAM++
zh-en **0.48**, TitaNet **0.44**. The resolver compares against a running profile rather than one
other utterance, which splits less than these pairwise figures say.

ERes2NetV2 is worse and 5× slower; the WeSpeaker models are worse. Not offered.

### 3.2 Separation — who spoke when?

Diarization error rate over the eight meetings (mean / worst), and voices found against the truth.
This table was measured with the **int8** segmentation file; §3.4 is why it is no longer shipped,
and the fp32 rows after the table are what the thresholds come from.

| Embedder | Clustering | Mean DER | Worst | Right number of voices |
|---|---|---|---|---|
| CAM++ VoxCeleb (shipped) | sherpa's 0.5 | **66.1 %** | 70.5 % | 0 of 8 (13–25 found) |
| CAM++ VoxCeleb | count given | 56.3 % | 66.2 % | 7 of 8 |
| **CAM++ zh-en** | sherpa's 0.5 | 42.6 % | 51.5 % | 0 of 8 |
| CAM++ zh-en | **0.9** (shipped) | **15.6 %** | 21.2 % | 2 of 8 |
| CAM++ zh-en | 1.0 | 15.2 % | 20.4 % | 5 of 8 |
| CAM++ zh-en | 1.1 | 18.9 % | 30.5 % | 3 of 8, the rest mostly too few |
| CAM++ zh-en | 1.2 | 48.0 % | 68.2 % | 0 of 8 — everyone merges |
| CAM++ zh-en | **count given** | **15.6 %** | 22.9 % | **7 of 8** |
| TitaNet small | sherpa's 0.5 | 38.4 % | 54.1 % | 0 of 8 |
| TitaNet small | **1.0** (shipped) | **14.7 %** | 22.9 % | 6 of 8 |
| TitaNet small | 1.2 | 38.2 % | 58.6 % | 1 of 8 |
| TitaNet small | count given | 14.6 % | 22.9 % | 8 of 8 |

With the **fp32** segmentation file the eval meetings score the same as with int8 when the count
is given (CAM++ 15.6%, TitaNet 15.0%), and the merging cliff moves to 1.1 for both:

| Embedder (fp32 segmentation) | 0.8 | **0.9** | 1.0 | 1.1 (worst meeting) | count given · right number |
|---|---|---|---|---|---|
| CAM++ zh-en | 22.0 % | **16.2 %** · 4 of 8 right | 15.9 % | 22.7 % (43.7 %) | 15.6 % · 6 of 8 |
| TitaNet small | 23.3 % | **14.1 %** · 2 of 8 right | 13.4 % | 19.0 % (43.7 %) | 15.0 % · 7 of 8 |

Both ship at **0.9**, one step back from the cliff. Real-time factor on the Mac 0.17 for CAM++
zh-en, 0.13 for TitaNet, with two threads.

- **Re-detect went from 66% to 16% error** — from the model and the threshold, before the count.
- **The clustering threshold has a cliff on the merging side** (1.1 with fp32), and noise moves
  voices toward it. Each model's threshold is one step back from its cliff: 0.9 for both.
  Over-splitting costs little error and one tap to merge; merging costs both.
- **The speaker count does not lower the error against a tuned threshold on clean audio — it gets
  the number of voices right.** That is all it does. On the twelve real meetings it puts more speech
  under the wrong person than *Not sure* and loses more people (§10.3), so since 2026-12-28 the sheet
  recommends *Not sure* and keeps the number for a result with too many voices or too few.
- 15% error remains with everything right. Most of it is the 0.8–2 s replies and the overlaps,
  which is where a phone in a room is worse, not better.

### 3.3 The isolates, for real

`test/features/speakers/speaker_isolates_host_test.dart` runs the app's own `diarize` and
`embedVoices` against real sherpa over a four-minute meeting cut into thirty-second chunks: three
voices found when told three, the last turn at the end of the last chunk, and one voice's lines
closer to each other than to anyone else's. Skipped unless the eval set is on disk.

### 3.4 On the phone, with a real recording

On the S23 (2026-10-21), the one recording on the phone: a 13.9-minute conversation imported from a
48 kHz voice memo, two or three people around a phone, steady background noise. Its first nine
chunks had been deleted by the OS (§5), so 9.5 of its 13.9 minutes of audio were left.

| Segmentation | Speech found in the transcribed lines | Lines attributable (≥ 60% one voice) | Attributed on the phone |
|---|---|---|---|
| int8 (shipped until now) | 19 % | 4 of 33 | 4 |
| int8, audio +6 / +12 dB | 20 / 21 % | 4 of 33 | — |
| **fp32** | **97 %** | 19 of 33 | **26 (told 2 people)** |

The int8 file found no speech at all in whole thirty-second chunks that Silero heard as 97–99%
speech and the transcript has at two to three words a second — and boosting the level did not help,
so it is not loudness. The fp32 file found it. On the clean eval meetings the two score the same
(§3.2), which is why the eval alone never showed it. **Re-detect now ships fp32 (6.0 MB); int8 is
retired.** Left to decide (*Not sure*), CAM++ split this recording into 24 clusters: on noisy
far-field audio the threshold from read speech over-splits badly, which is what the count is for.

Timing, profile build, 14 minutes of timeline: **147 s with two threads, 116 s with four** (same
result). Four ship: nothing else may run beside it (M17). About a minute and a half per ten
minutes of audio; the sheet says so.

Both clusters matched the two voices CAM++ had enrolled from the other recording on the phone,
within the 0.48 match threshold — recognition across recordings, on the phone, in the new space.

## 4. What changed

**Catalog** (`model_catalog.dart`). `pyannoteSegmentation` (fp32) replaces the int8 file, which is
retired the same way (§3.4). `camPlusPlusZhEn` (default) and `titaNetSmall`, each with a
`matchDistanceThreshold` and a `clusterThreshold` from §3. `camPlusPlusVoxCeleb` keeps its id with
`retiredBecause` set and no threshold: a copy on a phone is recognised, labelled `RETIRED` on the
Models screen and deletable, never offered for download, never chosen by Automatic, and a pin to it
falls back with *The model you chose was retired*. With only the retired model on the phone, the
Speakers row reads *Speaker model retired* and offers the replacement. `speakerCatalog` is in
preference order, and **Automatic picks speakers by that order, never by size** — a bigger file
arriving must not make the archive forget everyone.

**Voices across models** (`RecordingRepository.speakerProfilesIn`). A voice learned by the model
in use contributes its stored profile; a voice learned by another contributes the mean of its
samples in this space, if it has any. The attributor and Re-detect both read this. Matching a
voice through its samples moves its stored profile to the model in use (the old space is rebuilt
from its samples if that model is chosen again). `mergeSpeakers` no longer averages two profiles
from different spaces — CAM++ and TitaNet are both 192-dim, so the old code would have produced a
vector describing nobody without an error. *Transcribe again* replaces a recording's samples in
its own model's space only.

**Learn voices again** (`voice_learning_service.dart`, Settings → Speakers → *Voices*). For every
voice the selected model has no profile for: the recordings that kept their audio and have that
voice in them, newest first; up to six of its longest lines (≥ 2 s) per recording and 24 in all;
embedded in a short-lived isolate through the scheduler's recogniser claim. The lines were
attributed by the old model, which often merged people, so a voice's new samples are kept only
when most of them sit within the new model's threshold of the most typical one (the medoid —
the mean of two people is near both of them). It stops at the next recording if Record is
pressed, and says so; running it again picks up what is still unknown. Nothing is overwritten.

**Re-detect speakers** (`diarization_service.dart`, `diarization_isolate.dart`).

- **It never worked on a recorded meeting.** Kept audio is a directory of chunk WAVs, and the
  directory was handed to `readWave`. Its tests injected a fake isolate, which never read audio.
  The isolate now assembles the chunks on the transcript's timeline with every interruption put
  back as silence (`recording_timeline.dart`, the same rule as audio export), and
  `speaker_isolates_host_test.dart` runs the real isolate over chunked audio on the dev machine.
- **Each turn is embedded from the audio**, in the selected model's space. Clusters used to be
  described by the samples the recording collected while it was captured — none, if no speaker
  model was on the phone then, and in the old model's space if one was.
- **The speaker count** goes to sherpa's clustering when the user gives it; otherwise the model's
  own `clusterThreshold`. The scheduler is told the whole recording's float samples, held twice.
- The turns replace the recording's samples in the selected model's space.

**The Re-detect sheet** (`redetect_sheet.dart`). *Now · 3 voices in this recording*; the model;
the hero, **How many people spoke?** — *Not sure* · 1–8 as one-tap chips, selected by luminance;
under it, what the answer does (*Not sure* is the one it recommends, §10.4); what is replaced
(who said each line) and kept (names, words); one bright button. While it runs, a snackbar says
*Listening for who spoke…*, then the outcome.

**The Voices row** (`voices_row.dart`). Hidden with no speaker model or no voices. Otherwise one of:
*5 voices known to CAM++ · 3 named* · *4 voices CAM++ doesn't know yet · 2 you named* with *Learn
them from kept audio* · *Learning voices · 3 of 12 recordings* · *Learned 3 voices from 12
recordings* with the reason the rest were not · *Stopped for a recording* with *Continue* ·
`FAILED` and the reason in `alert`. The picker's sheet for speakers says, before a switch, that
each model learns voices its own way.

## 5. Not done

- ~~Kept audio is in the cache directory, and Android deletes it.~~ **Fixed 2026-12-25** (decision D12,
  [05-data-layer.md §7](05-data-layer.md#7-where-the-audio-is)). Found on the phone: the one recording had lost
  its first nine chunks (4½ minutes) on 2026-10-19. What is lost stays lost. Re-detect and *Learn voices
  again* read a missing chunk as thirty seconds of silence in its place (`keptChunks`), so the rest stays
  aligned with the transcript; playback and audio export do not, and would play the rest early.

- **A real room.** Thresholds come from read speech. Record three to five people around a phone,
  label the turns, and re-run `tool/speaker_eval.dart` on it before trusting the error rates.
- **On the phone, still open.** §3.4 ran Re-detect on the S23. Not yet: the retired VoxCeleb model
  on the phone (it was never downloaded there), *Learn voices again* against real voices (none were
  unknown), and an hour-long recording's peak memory. `integration_test/asr_device_test.dart`'s
  speaker gate uses the default model; ask before running it — `flutter drive` uninstalls the app.
- **Better segmentation.** Nothing sherpa-onnx loads beats pyannote 3.0 under a licence the app
  can ship: Rev's reverb-diarization v1/v2 are non-commercial; pyannote community-1's gains are
  mostly its VBx clustering, which sherpa does not have; NVIDIA's Streaming Sortformer is not in
  sherpa and stops at four speakers. Revisit when sherpa adds one.

## 6. Cutting an utterance where the voice changes

Added 2026-12-25, decision M29. A transcript segment was one Silero utterance, which ends on 0.5 s of
silence. Two people answering each other often leave less, so both ended up in one line, under one name,
with one embedding made of both. On the S23 all 11 utterances of a two-voice recording got one speaker
([16-litert-lm-plan.md](16-litert-lm-plan.md) §5.4). Re-detect could repair that afterwards for a recording
that kept its audio; nothing prevented it.

### 6.1 What it does

`turn_splitter.dart`, called from `span_transcriber.dart` in the ASR isolate, for live recordings and
replays alike:

1. An utterance of 4 s or more goes to sherpa's diarizer: pyannote segmentation 3.0, the speaker model in
   use, and clustering at that model's `turnSplitThreshold`.
2. The turns become one line of voices. One spoken inside another is dropped, overlapping ones meet in the
   middle, the shortest under 1.5 s is folded into its nearest neighbour, and repeats of a voice merge.
3. If two or more are left, the utterance is cut in the middle of each gap. Every piece is decoded,
   embedded and stored as a segment of its own.

The diarizer's voice numbers are thrown away. Who a piece belongs to is decided by `speaker_resolver.dart`
exactly as before.

It is on when the speaker model has a measured `turnSplitThreshold` and the segmentation file is there.
Downloading a speaker model from Settings now brings that file (6 MB). Without it, or if it fails to load,
utterances stay whole and the log says why. A phone that already has a speaker model and not the file
keeps whole utterances until the file is downloaded from the Models screen.

### 6.2 The eval, and the rule

`tool/turn_split_eval.dart` runs the app's own voice-detector settings, pre-roll, joining, splitter and
resolver over real meetings: the [AMI corpus](https://groups.inf.ed.ac.uk/ami/corpus/) (CC BY 4.0), four
people in a room, the first 15 minutes of each, with BUT's reference turns. The thresholds come from the
**table microphone**, which is nearest to a phone on a table. §2's meetings are stitched from read
speech, so they were not used to choose anything.

- **Recall**: changes of voice with a cut within 0.5 s, of those a cut could make (both voices still 1.5 s
  long after folding).
- **Off target**: cuts with no change within 0.5 s, or with the same main speaker on both sides, per minute
  of speech in which one person talks. **Halved** is the part with the same main speaker on both sides: one
  person's sentence cut in two. The rest are real changes cut in the wrong place.
- **Purity**: the share of speech that belongs to its segment's main voice.
- **Label error**: diarization error rate of the finished lines, under the names the resolver gave them.

**The rule, written down before any number was seen:** per model, the threshold with the highest recall on
four development meetings (ES2011a, IS1008a, TS3004a, IB4001) with at most 0.5 cuts a minute off target
and more right cuts than wrong ones. It then has to meet both limits on four other meetings, or the model
gets `null`.

### 6.3 Results

Dev Mac, sherpa-onnx 1.13.8, 2026-12-25. Table microphone, development meetings:

| Model | Threshold | Recall | Right · wrong cuts | Off target / min | Halved / min | Purity | Label error |
|---|---|---|---|---|---|---|---|
| CAM++ zh-en | no cutting | 0 % | – | – | – | 85.8 % | 49.7 % |
| | 0.4 | 54 % | 53 · 24 | 0.75 | 0.31 | 96.3 % | 41.2 % |
| | 0.5 | 55 % | 54 · 22 | 0.69 | 0.28 | 96.3 % | 41.2 % |
| | 0.6 | 55 % | 54 · 20 | 0.63 | 0.25 | 96.3 % | 41.2 % |
| | 0.7 | 53 % | 52 · 16 | 0.50 | 0.09 | 96.3 % | 40.5 % |
| | **0.8** | **55 %** | **54 · 11** | **0.35** | **0.00** | **96.3 %** | **40.5 %** |
| | 0.9 | 45 % | 43 · 10 | 0.31 | 0.00 | 94.4 % | 41.7 % |
| TitaNet small | no cutting | 0 % | – | – | – | 85.8 % | 54.6 % |
| | 0.4 | 54 % | 52 · 30 | 0.94 | 0.44 | 96.4 % | 45.1 % |
| | 0.5 | 55 % | 53 · 24 | 0.75 | 0.28 | 96.3 % | 45.2 % |
| | 0.6 | 55 % | 53 · 20 | 0.63 | 0.19 | 96.4 % | 45.3 % |
| | 0.7 | 57 % | 55 · 18 | 0.57 | 0.13 | 96.4 % | 45.2 % |
| | **0.8** | **55 %** | **53 · 11** | **0.35** | **0.00** | **95.8 %** | **45.4 %** |
| | 0.9 | 52 % | 50 · 8 | 0.25 | 0.00 | 94.7 % | 46.6 % |

The rule picks 0.8 for both. **On the second four meetings (ES2004a, IS1009a, TS3003a, EN2002a) both
failed it**, at 0.8 and at the thresholds either side of it:

| Model | Threshold | Recall | Right · wrong cuts | Off target / min | Halved / min | Purity | Label error |
|---|---|---|---|---|---|---|---|
| CAM++ zh-en | no cutting | 0 % | – | – | – | 85.1 % | 53.9 % |
| | 0.7 | 50 % | 61 · 35 | 1.21 | 0.48 | 96.1 % | 46.7 % |
| | 0.8 | 50 % | 60 · 31 | **1.07** | 0.45 | 95.1 % | 47.6 % |
| | 0.9 | 40 % | 50 · 20 | 0.69 | 0.31 | 93.3 % | 48.4 % |
| TitaNet small | no cutting | 0 % | – | – | – | 85.1 % | 55.7 % |
| | 0.7 | 50 % | 62 · 36 | 1.25 | 0.38 | 96.1 % | 49.7 % |
| | 0.8 | 50 % | 60 · 32 | **1.11** | 0.28 | 95.9 % | 48.5 % |
| | 0.9 | 41 % | 51 · 26 | 0.90 | 0.24 | 93.9 % | 51.0 % |

**The rule was then changed, once, after seeing that.** By the letter of the first rule both models get
`null`. More than half of the wrong cuts had different people on their two sides: a real change, cut more than
0.5 s off. And the finished labels were better at every threshold. So the limit of 0.5 a minute was moved to
*halved* cuts, "more right than wrong" stayed as strict as it was, and a third condition was added: label
error lower than without cutting. 0.8 was kept and nothing else was tuned. The new rule was written down
before four further meetings were scored, with `null` for any miss:

| Model | Fresh meetings (ES2004b, IS1009b, TS3003b, EN2002b) | Recall | Right · wrong cuts | Off target / min | Halved / min | Purity | Label error |
|---|---|---|---|---|---|---|---|
| CAM++ zh-en | no cutting | 0 % | – | – | – | 92.0 % | 37.0 % |
| | **0.8** | 35 % | 22 · 20 | 0.54 | **0.24** | 97.7 % | **35.4 %** |
| TitaNet small | no cutting | 0 % | – | – | – | 92.0 % | 40.4 % |
| | **0.8** | 37 % | 21 · 17 | 0.46 | **0.22** | 97.6 % | **35.8 %** |

Both pass the second rule, CAM++ narrowly on right against wrong. How far to trust that:

- The second rule was written knowing it would have passed the meetings the first one failed. Only the
  fresh four test it, and they have few changes to find: 42 and 38 cuts in all.
- They are not strangers either. Each is a later session of a meeting series already used, with the same
  people in the same room.
- Under the first rule CAM++ would have failed here too, at 0.54, and TitaNet passed at 0.46.

What holds in every set is the direction: purity up by 3 to 12 points and label error down, by 1.6 to
14.6 points. It holds for the headset recordings and the read speech as well, at 0.8:

| Set | Model | Recall | Right · wrong cuts | Halved / min | Purity | Label error |
|---|---|---|---|---|---|---|
| Headsets, development | CAM++ | 58 % | 77 · 19 | 0.13 | 84.9 → 95.6 % | 40.0 → 29.4 % |
| | TitaNet | 57 % | 76 · 17 | 0.16 | 84.9 → 95.5 % | 46.0 → 31.5 % |
| Headsets, second four | CAM++ | 50 % | 76 · 30 | 0.14 | 83.6 → 95.3 % | 39.0 → 29.2 % |
| | TitaNet | 52 % | 77 · 27 | 0.14 | 83.6 → 94.6 % | 40.7 → 33.2 % |
| Headsets, fresh | CAM++ | 40 % | 37 · 32 | 0.27 | 91.9 → 97.1 % | 28.3 → 25.3 % |
| | TitaNet | 44 % | 38 · 33 | 0.29 | 91.9 → 97.3 % | 30.1 → 25.4 % |
| §2's stitched meetings | CAM++ | 70 % | 17 · 0 | 0.00 | 95.5 → 98.6 % | 14.8 → 11.8 % |
| | TitaNet | 74 % | 18 · 0 | 0.00 | 95.5 → 98.7 % | 15.9 → 12.3 % |

**What it costs the transcript.** Shorter pieces are matched on their own, so a recording gains names:
over the twelve table-microphone meetings, all with four people, so 48 voices in truth, CAM++ found 72
without cutting and 96 with it, TitaNet 116 and 160. One TitaNet meeting went from 18 to 28.

**The other two numbers.** *4 s*, the shortest utterance listened to: two pieces of 1.5 s with a pause and
the pre-roll are about that long, and 3 s instead found one more change over the first eight meetings.
*1.5 s*, the shortest piece, is the joiner's own (`VadTuning.minDecodeDuration`): 2 s lost 4 to 7 points of
recall for almost no fewer wrong cuts.

### 6.4 Cost

**Time**, on the Mac with two threads and nothing else running: 0.042 s per second of speech with CAM++,
0.037 with TitaNet.

**On a phone**, the estimate before any run was 0.17 to 0.21, at four to five times slower. The S23 measured
0.17 and 0.19 with CAM++ on a replay and an import (§6.8); live recording and TitaNet are not measured.
Beside the slowest recogniser measured on the S23, Qwen3-ASR at 0.37 to 0.40, that adds up to about 0.6 s
per second of speech, and beside Parakeet (0.06 to 0.08) to under 0.3, so live transcription should keep
up. A line appears later by the same share of its length: up to about 4 s after a 20 s utterance. If a
phone does fall behind, the way out is to stop listening for changes while utterances are waiting and
leave those to *Transcribe again*. That is not built.

**Memory**, on the Mac, growth of the process footprint after twenty spans of up to 20 s: 117 MB with
CAM++, 223 MB with TitaNet. The diarizer loads its own copy of the speaker model. It is
`ModelSpec.turnSplitResidentBytes`, and the scheduler is asked for it together with the recogniser.

**int8 segmentation** is no faster and finds less: recall 46 % and 45 %, against 55 % for both. fp32 stays
(§3.4).

### 6.5 The recording that started this

Two synthetic voices taking eleven turns with 0.3 s between them, made with the Mac's own voices because
the phone's file was not kept: one voice found without cutting (CAM++), and at 0.8 every change cut and
both voices named, with either model. At 0.9 neither made a single cut. Through the real engine
and isolate it gave eleven segments, one per turn, with all the words right.

### 6.6 Found on the way

- **TitaNet ended the process on an utterance over 122.9 s.** Its file holds a table of 12,288 frames, and
  onnxruntime throws where nothing catches it. The 20 s in `VadTuning.maxSpeechDuration` is not a hard cap:
  the twelve meetings gave utterances of up to 131 s. The engine embedded whole utterances, so this
  could already happen before anything was cut. Every embedding is now made from at most 20 s, from the
  middle (`maxEmbeddedSeconds`), as Re-detect already did.
- **Changing the speaker model while a recogniser was loaded had no effect until it was unloaded**, and new
  voices were filed under the new model while described by the old. The voice models are now part of what
  identifies a loaded recogniser (`AsrModelPaths.loadKey`).
- **A voice heard at the very end of an utterance could end the process** (found 2026-12-25, with the gain of
  §6.9). sherpa's diarizer fills its last 10 s window with silence. A voice the model hears mostly in that
  silence has too little real audio to describe, and sherpa calls `exit(-1)`, which Dart cannot catch: the
  recording being made goes with it. It needs an utterance over 10 s, and it happened on one of the second
  four meetings. The splitter now fills that window itself (`fillLastWindow`), so no voice can lie past the
  end. *Not fixed:* Re-detect hands sherpa a whole recording in the same way
  (`diarization_isolate.dart`), and one with an unlucky last second would close the app.
- *Not fixed:* Moonshine v2 Tiny returns nothing for an utterance of about 21 s, and its words are lost.
- *Not fixed:* when an utterance is ended for length, the next one starts about 0.2 s before it ends, so a
  word can be written twice.

### 6.7 What it does not do, and what is not measured

- **Short replies.** A "yes" under 1.5 s stays with its neighbour, and the joiner still attaches a short
  utterance to the one after it. Counting those, about a quarter of all changes in the table-microphone
  meetings are cut.
- **People talking at once.** Overlapped speech goes to one of them.
- **A phone.** Only CAM++, on synthetic speech, replayed and imported (§6.8). A live recording, speaker
  naming, TitaNet and memory while recording are owed in [07-testing.md](07-testing.md) §8.
- **Recognition.** Whether shorter pieces change the word error rate was not measured.
- **Any language but English**, and any room but AMI's. Pyannote segmentation was, as far as we know,
  trained on other AMI meetings among much else, so these numbers may flatter it.

### 6.8 On the S23, 2026-12-25

A synthetic two-voice English file, 82.7 s and 11 turns, made with text-to-speech. Parakeet, CAM++ at 0.8,
one run each.

- ***Transcribe again*** gave 11 segments. Splitting took 14,028 ms over 83,083 ms of speech (0.17 s per
  second), and a fresh import took 16,089 ms (0.19). The whole process peaked at 1,357 MB PSS in the
  replay and 1,215 MB in the import; the splitter's own share was not separated.
- **Speaker naming was not verified.** All 11 pieces matched the one voice already on the phone, at
  distances 0.22 to 0.35 against CAM++'s match threshold of 0.48. That profile had been enrolled earlier
  from unsplit segments holding both synthetic voices, and the two voices are close, so this file cannot
  test naming.
- *Transcribe again* carries speaker names across by time (the log said 11 speakers carried), so an old
  recording keeps its old names after splitting.
- **Re-detect speakers** (cluster threshold 0.9) found 1 voice across the 11 segments, as it did on the Mac.
- **Still owed:** a real conversation recorded with the microphone, starting from a clean voice list.

### 6.9 With the voice detector's gain, 2026-12-25

The detector now hears a raised copy and finds more speech (M30,
[04-audio-capture.md §2a](04-audio-capture.md#2a-quiet-speech)), so the splitter gets other, longer spans.
The far sets of §6.3 again, on the Mac, at the shipping 0.8. In brackets, the values from §6.3:

| Meetings, table microphone | Model | Right · wrong cuts | Halved / min | Purity | Label error, no cutting → 0.8 |
|---|---|---|---|---|---|
| Development | CAM++ | 72 · 21 (54 · 11) | 0.05 (0.00) | 95.0 % | 46.0 → 36.1 % (49.7 → 40.5) |
| | TitaNet | 74 · 22 (53 · 11) | 0.05 (0.00) | 95.2 % | 48.5 → 37.4 % (54.6 → 45.4) |
| Second four | CAM++ | 60 · 39 (60 · 31) | 0.44 (0.45) | 95.6 % | 48.0 → 40.3 % (53.9 → 47.6) |
| | TitaNet | 64 · 36 (60 · 32) | 0.35 (0.28) | 95.8 % | 46.9 → 39.8 % (55.7 → 48.5) |
| Fresh | CAM++ | 31 · 24 (22 · 20) | 0.30 (0.24) | 97.0 % | 30.7 → 28.0 % (37.0 → 35.4) |
| | TitaNet | 28 · 26 (21 · 17) | 0.27 (0.22) | 96.9 % | 35.7 → 29.9 % (40.4 → 35.8) |

0.8 still meets the second rule of §6.3 in every set, TitaNet narrowly on the fresh one. Other thresholds
were not tried again. Label error is 4 to 9 points lower than before the gain, with the same cutting.

**The cost: more voices that are nobody.** Over the twelve meetings, 48 voices in truth, CAM++ now finds
123 (96 before) and TitaNet 245 (160). Not looked into: it may be the extra quiet speech, now short pieces
of its own, that matches no one. *Re-detect* is the repair, for a recording that kept its audio.

### 6.10 With no piece longer than 16 seconds, 2026-12-25

Utterances are now cut at 16 s before the splitter hears them, and sherpa looks for a shorter pause from 12 s
on (M31, [04-audio-capture.md §2b](04-audio-capture.md)). The far sets again, on the Mac, at 0.8. In brackets,
the values from §6.9:

| Meetings, table microphone | Model | Right · wrong cuts | Halved / min | Purity | Label error, no cutting → 0.8 |
|---|---|---|---|---|---|
| Development | CAM++ | 51 · 15 (72 · 21) | 0.11 (0.05) | 94.5 % | 42.6 → 38.4 % (46.0 → 36.1) |
| | TitaNet | 50 · 16 (74 · 22) | 0.11 (0.05) | 94.5 % | 47.6 → 39.6 % (48.5 → 37.4) |
| Second four | CAM++ | 45 · 35 (60 · 39) | 0.41 (0.44) | 95.0 % | 43.6 → 40.0 % (48.0 → 40.3) |
| | TitaNet | 48 · 33 (64 · 36) | 0.38 (0.35) | 95.3 % | 46.8 → 40.2 % (46.9 → 39.8) |
| Fresh | CAM++ | 26 · 21 (31 · 24) | 0.25 (0.30) | 97.1 % | 30.5 → 27.7 % (30.7 → 28.0) |
| | TitaNet | 26 · 23 (28 · 26) | 0.25 (0.27) | 97.1 % | 33.9 → 29.8 % (35.7 → 29.9) |

**0.8 still meets the second rule of §6.3 for both models, in every set**, the headset ones included (28 · 23
cuts at worst, at most 0.29 halved a minute, 2.1 to 8.7 points less label error). TitaNet is narrow on the
fresh one again. There is less left to cut, because a shorter utterance holds fewer changes of voice. The one
loss is on the development meetings, 2 points more label error than in §6.9.

**What these columns do not show:** cuts made for length are not counted, neither as right nor as wrong. And
the number of voices rose a little more: over the twelve meetings, 48 in truth, CAM++ finds 136 (123 in §6.9)
and TitaNet 256 (245). With sherpa's limit left at 20 s and the same cap, both models pass the rule as well,
and no label error differs by more than half a point.

## 7. On sherpa-onnx 2.0.4, 2026-12-26

Everything above was measured on 1.13.8. The move to 2.0.4 was measured back to back on the Mac: two
checkouts that differ only in that version, the same commands, fp32 segmentation. The 1.13.8 side reproduced
the tables above to the last digit.

**Identical, bit for bit:** all 480 voice vectors of each checkout (so every number in §3.1, and both
`matchDistanceThreshold`s), every span `SpeechFinder` finds, and the "no cutting" rows of §6. onnxruntime is
the same 1.28.2 in both packages. What changed is sherpa's own clustering, which now merges more at every
threshold.

**Separation, eight meetings, 1.13.8 → 2.0.4 (TitaNet's left side is §3.2):**

| Embedder | 0.8 | **0.9** (shipped) | 1.0 | 1.1 (worst meeting) | count given · right number |
|---|---|---|---|---|---|
| CAM++ zh-en | 22.0 → 14.2 % | **16.2 → 13.9 %** · 4 → 7 of 8 right | 15.9 → 16.3 % | 22.7 → 34.5 % (55.3 %) | 15.6 → 13.1 % · 5 → 8 of 8 |
| TitaNet small | 23.3 → 14.1 % | **14.1 → 13.6 %** · 2 → 5 of 8 right | 13.4 → 13.4 % | 19.0 → 29.6 % (54.2 %) | 15.0 → 13.0 % · 7 → 8 of 8 |

With noise added at 15 dB, CAM++ at 0.9 goes from 21.3 % to 13.5 %. **Both stay at 0.9.** It is now the
lowest error for CAM++, and the cliff is still at 1.1 but steeper, so 1.0 is no longer a safe second choice:
CAM++ already finds too few voices there in three meetings of eight.

**Turn splitting at 0.8, table microphone.** CAM++ is 1.13.8 → 2.0.4; TitaNet's left side is §6.10:

| Meetings | Model | Right · wrong cuts | Halved / min | Label error, no cutting → 0.8 |
|---|---|---|---|---|
| Development | CAM++ | 51 · 15 → 44 · 13 | 0.11 → 0.11 | 42.6 → 38.8 % (was 38.4) |
| | TitaNet | 50 · 16 → 46 · 12 | 0.11 → 0.11 | 47.6 → 41.0 % (was 39.6) |
| Second four | CAM++ | 45 · 35 → 31 · 22 | 0.41 → 0.23 | 43.6 → 40.8 % (was 40.0) |
| | TitaNet | 48 · 33 → 38 · 23 | 0.38 → 0.26 | 46.8 → 41.6 % (was 40.2) |
| Fresh | CAM++ | 26 · 21 → 24 · 14 | 0.25 → 0.17 | 30.5 → 28.1 % (was 27.7) |
| | TitaNet | 26 · 23 → 24 · 16 | 0.25 → 0.20 | 33.9 → 29.7 % (was 29.8) |

2.0.4 cuts less: fewer right cuts, fewer wrong ones, fewer utterances halved, and up to 1.4 points more label
error. **0.8 still meets the second rule of §6.3 for both models in all three sets, and stays.** It is not a
plain shift of scale: for CAM++, 0.7 on 2.0.4 is close to 0.8 on 1.13.8 on the development meetings and not
on the second four, so there is no lower threshold that buys the old behaviour back.

**Recognition.** Parakeet Ultra int8 on 15 minutes of LibriSpeech clean, through the app's own span finding:
2.53 % word error in both versions, the same speed. A few lines differ in spelling and punctuation only
("defence" → "defense"), which is the likely reason a summary of the same recording came out a few tokens shorter.

**Not measured on 2.0.4:** the headset sets and noisy turn splitting; the quiet and multilingual tables of
M30 and M31; Qwen3-ASR; anything of this on a phone (there, speed and memory were compared on the S23 and
were the same). Upstream says the diarizer now skips a voice with too little audio instead of exiting. That
exit did not reproduce on 1.13.8 with the 16 s cap either, so `fillLastWindow` stays.

## 8. How much speech makes a new voice

Added 2026-12-26, decision M33. §6.9 and §6.10 left a cost standing: more and more voices that are nobody.
In use it reads as *the same person keeps coming back as a new voice*, and this is where that came from.

### 8.1 What was wrong

One piece of 2 s or more that matched nobody was enrolled at once, for good. Every short piece that missed its
own speaker made a person. Over the twelve table-microphone meetings, each heard with an empty archive, CAM++
made **132 voices for 46 people**.

A throwaway analysis of the same meetings, whose scripts were not kept, says why: at 2 to 3 s about one piece in
five misses the profile of the person speaking, and 67 of the 132 voices were never heard a second time. It also
tried the other ways out. Raising the match threshold, matching the nearest single sample, clustering a recording
before naming anybody and merging voices that end up close each put more speech under somebody else's name, which
is the expensive error. So the distances were not touched.

### 8.2 What it does

`provisional_voices.dart`, used by `SpeakerAttributor` for live recordings, replays and imports alike:

1. A piece of 2 s or more that matches nobody starts a **provisional** voice, held in memory. Nothing is
   stored, and its line has no name.
2. Every later piece is compared with stored and provisional voices together, and the nearest wins. A piece
   nearest to a provisional one is averaged into it.
3. When a provisional voice has the model's `minimumEnrollEvidence` behind it, in one piece or several, it is
   enrolled: the speaker, a sample of every piece and the name on every one of their lines, in one transaction.
   If that fails, nothing of it is left, and the next piece that agrees tries again.
4. Voices still provisional when the next recording begins are forgotten. Their lines stay without a name.

So somebody new is nameless for their first few lines while recording, and then all of those lines get the name
at once. Somebody already known is recognised from the first line, as before.

### 8.3 The eval, and the rule

`tool/voice_evidence_eval.dart` runs the app's own span finding, turn splitting and `ProvisionalVoices` over the
twelve meetings, alone and with one archive carried from meeting to meeting. Only the second shows whether
somebody comes back as themselves. The columns are explained at the top of the tool.

**The rule, written in the tool before it was run:** per model, on the table microphone, the smallest floor of
4, 6, 8, 10 and 12 s for which (a) somebody already known is given a new voice in at most 10 % of the meetings
they come back to, one archive through all twelve; (b) the seconds under the wrong person are at most 0.3 points
above having no floor; (c) the seconds without a name stay under 10 %; (b) and (c) both alone and carried. A
model that no floor passes for gets `null`, and one piece enrols as before. The rule was not blind: a throwaway
analysis of the same meetings had already been seen when it was written.

Dev Mac, sherpa-onnx 2.0.4, 2026-12-26. **Every meeting alone:**

| Model | Floor | Voices (46 people) | Names per recording (3.8 people) | Right voice | Split off | Wrong person | No name | Lost |
|---|---|---|---|---|---|---|---|---|
| CAM++ zh-en | none | 132 | 11.0 | 85.9 % | 6.4 % | 5.9 % | 1.7 % | 0 |
| | 4 s | 74 | 6.2 | 85.9 % | 4.7 % | 5.9 % | 3.5 % | 1 |
| | 6 s | 64 | 5.3 | 85.8 % | 4.3 % | 5.9 % | 4.0 % | 1 |
| | **8 s** | **56** | **4.7** | **85.6 %** | **4.0 %** | **5.8 %** | **4.6 %** | **2** |
| | 10 s | 55 | 4.6 | 85.6 % | 3.9 % | 5.8 % | 4.7 % | 2 |
| | 12 s | 51 | 4.3 | 85.6 % | 3.5 % | 5.7 % | 5.2 % | 2 |
| TitaNet small | **none** | 236 | 19.7 | 84.5 % | 10.3 % | 2.9 % | 2.3 % | 0 |
| | 4 s | 96 | 8.0 | 84.4 % | 5.8 % | 2.9 % | 6.8 % | 0 |
| | 6 s | 71 | 5.9 | 84.3 % | 4.7 % | 2.9 % | 8.1 % | 0 |
| | 8 s | 59 | 4.9 | 84.1 % | 3.9 % | 2.8 % | 9.1 % | 1 |
| | 10 s | 55 | 4.6 | 84.1 % | 3.5 % | 2.8 % | 9.6 % | 1 |
| | 12 s | 53 | 4.4 | 84.1 % | 3.2 % | 2.8 % | 9.9 % | 1 |

*Lost*: people with 20 s of speech or more and no voice of their own at the end.

**One archive through all twelve, five orders summed** (155 people), and the four a/b pairs, two sessions with the
same people:

| Model | Floor | Voices | Split off | Wrong person | No name | Lost | Known person given a new voice | The same, a/b pairs |
|---|---|---|---|---|---|---|---|---|
| CAM++ zh-en | none | 493 | 5.2 % | 7.4 % | 1.6 % | 0 | 39 of 71 · 55 % | 9 of 14 |
| | 4 s | 238 | 3.6 % | 7.3 % | 3.2 % | 3 | 18 of 70 · 26 % | 4 of 14 |
| | 6 s | 201 | 3.4 % | 7.3 % | 3.6 % | 4 | 9 of 66 · 14 % | 2 of 13 |
| | **8 s** | **172** | **3.0 %** | **7.3 %** | **4.2 %** | **8** | **3 of 64 · 5 %** | **2 of 12** |
| | 10 s | 173 | 3.0 % | 7.3 % | 4.2 % | 7 | 3 of 64 · 5 % | 2 of 12 |
| | 12 s | 166 | 2.7 % | 7.1 % | 4.3 % | 8 | 3 of 65 · 5 % | 1 of 12 |
| TitaNet small | **none** | 1026 | 10.0 % | 3.6 % | 2.1 % | 0 | 63 of 75 · 84 % | 13 of 14 |
| | 4 s | 395 | 5.9 % | 3.4 % | 6.4 % | 0 | 43 of 75 · 57 % | 9 of 14 |
| | 6 s | 270 | 4.7 % | 3.3 % | 7.8 % | 0 | 28 of 71 · 39 % | 5 of 13 |
| | 8 s | 221 | 4.0 % | 3.3 % | 8.8 % | 5 | 24 of 67 · 36 % | 4 of 12 |
| | 10 s | 204 | 3.6 % | 3.3 % | 9.1 % | 5 | 20 of 67 · 30 % | 3 of 12 |
| | 12 s | 199 | 3.4 % | 3.3 % | 9.3 % | 5 | 20 of 67 · 30 % | 2 of 12 |

**CAM++ gets 8 s.** 4 and 6 s fail (a), and 10 and 12 s gain nothing.

**TitaNet gets `null`.** Every floor passes (b) and (c), and none passes (a). It splits people more at its own
match distance, and a second voice of the same person can gather twelve seconds too. By every column a floor would
still be better for it than none, so the rule and not the measurement is what keeps it out. Whether (a) should be
another number for TitaNet is an open question for the owner; it was not moved after the fact.

**The headsets of the same meetings**, for comparison only (`--mic close`): CAM++ goes from 88 voices to 49 at 8 s,
and from 45 % to 4 % new voices for known people, with 2.6 % of the seconds nameless and the wrong person at 4.9 %
against 4.8 %. TitaNet meets all three conditions there from 10 s on, just (9.9 %).

### 8.4 What it costs, and what it does not show

- **More speech without a name**: 4.6 % of the seconds against 1.7 %. Somebody who says less than eight seconds in
  a recording, and is new, is never named in it. Neither is a voice note shorter than that.
- **Two people in 46 end without a voice** although they spoke for 20 s or more: their pieces never agreed closely
  enough. Before, they had several voices each.
- The wrong-person seconds do not move, and most of what is still split off comes from people with two well-heard
  voices. That is the match distance and the microphone, and it is what merging two voices by hand is for.
- Under (a) the *pairs* do worse than the twelve, 2 of 12, on too few to say more.
- Counted without transcribing: a piece the recogniser finds no words in is never stored in the app and counts here.
  Four-person meetings, fifteen minutes each, in English, the same twelve everything else was tuned on. Not
  measured: a phone, a conversation of two.

**Turn splitting again**, since the label error of §6 depends on who gets a voice. CAM++ with the floor, no cutting
→ 0.8: 42.1 → 38.1 % label error on the development meetings, 43.3 → 40.6 % on the second four, 30.0 → 27.5 % on
the fresh ones (§7: 42.6 → 38.8, 43.6 → 40.8, 30.5 → 28.1). 0.8 still has less label error than no cutting in all three sets, and the cuts are those of §7.
TitaNet reproduces §7 to the last digit.

### 8.5 Re-detect speakers

A cluster under the floor may still be recognised as somebody known, and no longer founds a voice. It has to reach
the floor twice: in the transcript lines it is given, and in what is stored as its samples, which is its turns of a
second or more. `tool/speaker_eval.dart --min-cluster 8` scores the separation again by that rule, as if nobody were
known, with the lines made by the app's own `SpeechFinder` and `TurnSplitter`. CAM++, diarization error rate:

| Meetings | Not sure (0.9) | with the floor | Voices found, before → after | Count given | with the floor |
|---|---|---|---|---|---|
| Synthetic, eight | 13.94 % | 13.94 % | 29 → 29 (30 in truth) | 13.12 % | 13.12 % |
| Table microphone, development | 34.20 % | 33.91 % | 25 → 22 (16) | 23.83 % | 23.83 % |
| Second four | 28.58 % | 28.02 % | 21 → 17 (16) | 33.02 % | 33.22 % |
| Fresh | 21.93 % | 21.53 % | 21 → 16 (16) | 23.41 % | 23.20 % |

*Not sure* has less error with the floor in every real set, with 55 voices found instead of 67 for 48 people. What it
costs: in one meeting of the second four somebody with 7.9 s of lines, and 18 s of samples, is left without a name,
which is why that row is worse with the count given.

**Why both.** The lines are the stricter measure, because a cluster gets only the lines it covers most of. The
samples are what *Tidy voices* counts (§8.6), so a voice founded here is never one it offers to remove. Counting the
samples alone would be enough for that, and lets in eight clusters the lines hold back:

| Meetings | Not sure, floor on lines | on samples | Voices, lines · samples | Count given, lines | on samples |
|---|---|---|---|---|---|
| Synthetic, eight | 13.94 % | 13.94 % | 29 · 29 (30) | 13.12 % | 13.12 % |
| Table microphone, development | 33.91 % | 34.20 % | 22 · 24 (16) | 23.83 % | 23.83 % |
| Second four | 28.02 % | 28.45 % | 17 · 20 (16) | 33.22 % | 33.02 % |
| Fresh | 21.53 % | 21.78 % | 16 · 19 (16) | 23.20 % | 23.20 % |

No cluster in the twenty meetings had eight seconds of lines and less than that in samples, so here asking for both
gives the results of the lines alone. The second half of the rule is for the recording where one does.

Since 2026-12-28 a Re-detect also takes the old names away (§9.7), and on *Not sure* every voice it leaves needs a
share of the recording as well (§10).

### 8.6 Voices from before

Added 2026-12-26, decision M34. The floor holds back new voices. The ones a single piece founded before it are
still in the archive, still compared with everything that is said, and *Tidy voices* (Settings → Speakers) removes
them. `stray_voices.dart` says which they are, for the count and the removal alike; `voice_tidier.dart` does it.

**Removed**, all of this being true: nobody named it, it is not the owner's own, its speaker model has a
`minimumEnrollEvidence`, and its samples hold less speech than that. The speech is what the samples of one model
add up to, taking the model that has the most. *Learn voices again* samples the same speech again in another
space, so adding the spaces up would count it twice; and the profile's own space alone would miss what the model
before it heard.

**Kept** whatever its length: a voice without a single sample, which cannot be measured, and one that an index
entry or a question about one points at.

Its lines stay, without a name. Search does not notice: the vectors and the text index hold no speaker, and the
trigger that queues a recording for embedding listens to the text only.

**It is offered and never runs by itself.** The count is on the row and again in the question, and *Undo* puts the
same rows back under the same ids for as long as its message is on screen. It is not offered during a recording, a
replay, Re-detect or *Learn voices again*.

**Known, and left as it is:** when Re-detect recognises a voice nobody named, its turns replace the samples that voice
had from the recording. One that was just over the floor can end under it, and is then counted. That is about voices
already there; one Re-detect has just founded has the floor in its samples (§8.5).

**Measured** on the eval archive by the investigation behind §8, not on a phone. One archive through the twelve
meetings, CAM++, enrolled the old way:

| | Before | After |
|---|---|---|
| Voices, for 31 people | 102 | 39 |
| Speech without a name | 1.6 % | 3.9 % |
| Speech under the wrong person | unchanged | unchanged |

One person loses the only voice they had.

## 9. A longer recording, and two people in one piece

Added 2026-12-28, decision M40.

### 9.1 What was wrong

A 19-minute recording of three people, imported on a phone, came back with seven voices. The floor of §8 had
worked as built: each of the four extra voices had its eight seconds. Two things let them reach it.

- **Eight seconds are rare in a short recording and not in a long one.** Every few minutes some short pieces that
  missed their own speaker agree with each other. The longer it runs, the more of them there are, and the floor
  stayed where it was.
- **Two people in one piece.** Where the turn splitter misses a change of voice (§6.7), the piece is embedded whole,
  and the average of two people is neither of them. Such averages agree with each other. The largest of the four
  extra voices was made of pieces like that.

And running Re-detect on it, told that there were three, still left five names in the transcript (§9.7).

### 9.2 What it does

Two additions to §8.2, in the same `provisional_voices.dart`:

1. **The floor rises with the recording.** A new voice needs `minimumEnrollEvidence` or `minimumEnrollShare` of the
   speech heard so far, whichever is more: 8 s or 3 % for CAM++. They meet at 4 minutes 27 seconds of speech. The
   speech heard so far is every piece of a second or more that has a voice in it, whoever it turned out to be, the
   one being decided included. It starts over with every recording.
2. **A piece with two people in it is no evidence.** A piece of four seconds or more is also embedded in two halves
   (`halvesApart`), in the speech isolate, beside its own embedding. If the halves are further apart than
   `matchDistanceThreshold`, the distance at which two voices are two people, the piece is *mixed*. It is compared
   with the stored voices like any other, and a match counts as one. Otherwise it founds no voice and adds nothing
   to a provisional one. If a provisional voice is near enough, the piece follows it: when that voice is enrolled,
   the line gets the name, and no sample of it is kept.

No new distance had to be chosen. `ModelSpec.ignoresMixedPieces` says for which models the second one was measured
and passed, and the pass is only run for those.

Re-detect uses neither. It has heard the whole recording before it names anybody, it embeds turns rather than lines,
and it can be told how many people there were. Its floor is the eight seconds of §8.5, where it was measured. The
share was then measured for it too, for another purpose: §10.

### 9.3 The eval, and the rule

`tool/voice_evidence_eval.dart`, the twelve meetings of §8.3. **The rule**, against 8 s alone, on the table
microphone, each condition alone and carried: (a) and (c) as in §8.3; (b) the seconds under the wrong person at most
0.3 points above; (d) no more people lost. It was not blind: throwaway scripts had tried the variants on the same
meetings and on the recording of §9.1, and had chosen the 3 % from 2, 3 and 5. The app's own code gives the same
numbers.

Dev Mac, sherpa-onnx 2.0.4, CAM++ zh-en. **Every meeting alone** (46 people):

| A new voice needs | Voices | Names per recording (3.8 people) | Right voice | Split off | Wrong person | No name | Lost |
|---|---|---|---|---|---|---|---|
| 8 s (M33) | 56 | 4.7 | 85.63 % | 4.00 % | 5.78 % | 4.59 % | 2 |
| 8 s, 2 % | 54 | 4.5 | 85.63 % | 3.76 % | 5.78 % | 4.83 % | 2 |
| 8 s, 3 % | 52 | 4.3 | 85.63 % | 3.58 % | 5.58 % | 5.22 % | 2 |
| 8 s, 5 % | 49 | 4.1 | 85.28 % | 3.18 % | 5.42 % | 6.12 % | 3 |
| 8 s, unmixed | 53 | 4.4 | 85.26 % | 3.52 % | 5.34 % | 5.88 % | 2 |
| 8 s, 2 %, unmixed | 50 | 4.2 | 85.47 % | 3.06 % | 5.25 % | 6.22 % | 2 |
| **8 s, 3 %, unmixed** | **49** | **4.1** | **85.47 %** | **2.80 %** | **5.25 %** | **6.48 %** | **2** |
| 8 s, 5 %, unmixed | 47 | 3.9 | 85.03 % | 2.69 % | 5.31 % | 6.97 % | 3 |

**One archive through all twelve, five orders summed** (155 people), and the four a/b pairs:

| A new voice needs | Voices | Split off | Wrong person | No name | Lost | Known person given a new voice | The same, a/b pairs | Rule |
|---|---|---|---|---|---|---|---|---|
| 8 s (M33) | 172 | 2.97 % | 7.34 % | 4.15 % | 8 | 3 of 64 · 5 % | 2 of 12 | |
| 8 s, 2 % | 170 | 2.84 % | 7.25 % | 4.34 % | 6 | 1 of 64 · 2 % | 2 of 12 | passes |
| 8 s, 3 % | 170 | 2.81 % | 7.16 % | 4.39 % | 6 | 2 of 64 · 3 % | 2 of 12 | passes |
| 8 s, 5 % | 156 | 2.46 % | 6.99 % | 5.30 % | 15 | 4 of 64 · 6 % | 3 of 12 | fails (d) |
| 8 s, unmixed | 167 | 2.67 % | 6.55 % | 5.04 % | 9 | 4 of 65 · 6 % | 2 of 12 | fails (d) |
| 8 s, 2 %, unmixed | 169 | 2.51 % | 6.39 % | 5.25 % | 7 | 4 of 65 · 6 % | 2 of 12 | passes |
| **8 s, 3 %, unmixed** | **167** | **2.33 %** | **6.41 %** | **5.36 %** | **7** | **4 of 65 · 6 %** | **2 of 12** | **passes** |
| 8 s, 5 %, unmixed | 153 | 2.18 % | 6.43 % | 6.04 % | 15 | 4 of 65 · 6 % | 2 of 12 | fails (d) |

**Leaving mixed pieces out does not pass alone**: one person more is lost carried, 9 against 8. Only with the share
does it pass. Set the share to null and `ignoresMixedPieces` has to be looked at again.

**The headsets of the same meetings** (`--mic close`), for comparison:

| | A new voice needs | Voices | Split off | Wrong person | No name | Lost | Known person given a new voice |
|---|---|---|---|---|---|---|---|
| Alone | 8 s | 49 | 0.82 % | 4.23 % | 2.59 % | 1 | |
| | 8 s, 3 % | 48 | 0.77 % | 4.23 % | 2.64 % | 1 | |
| | **8 s, 3 %, unmixed** | **45** | **0.35 %** | **4.50 %** | **4.33 %** | **1** | |
| Carried | 8 s | 163 | 1.21 % | 4.87 % | 2.52 % | 10 | 3 of 71 · 4 % |
| | 8 s, 3 % | 162 | 1.13 % | 4.86 % | 2.53 % | 10 | 3 of 71 · 4 % |
| | **8 s, 3 %, unmixed** | **146** | **0.71 %** | **4.89 %** | **3.83 %** | **10** | **0 of 71** |

Alone, the wrong person goes *up* there by 0.27 points, just inside what the rule would allow, and it is leaving the
mixed pieces out that does it.

**The label error of §6 barely moves, and not one way.** Table microphone, cut at 0.8, §8.4 → now: 38.1 → 37.0 % on
the development meetings, 40.6 → 41.5 % on the second four, 27.5 → 27.6 % on the fresh ones. It counts a line
without a name as an error, so what is gained in right names is paid back in missing ones. Cutting still has less
label error than not cutting in all three sets (39.8, 46.1 and 29.3 % without).

### 9.4 TitaNet small gets neither

Without a floor there is nothing for a share to raise. Leaving mixed pieces out was measured: 236 voices become 200
alone and 1026 become 872 carried, with less speech under the wrong person (2.94 → 2.72 % and 3.60 → 2.99 %). But
speech without a name goes from 2.29 to 9.07 % alone and from 2.13 to 7.71 % carried, and a known person is still
given a new voice in 80 % of the meetings they come back to, so (a) fails as it does without. A mixed piece can only
get its name later from a voice that waits, and with no floor nobody does.

### 9.5 The recording that started this

The same 19-minute recording of three people through the app's own span finding, turn splitting and
`ProvisionalVoices` on the dev Mac, counting the pieces the phone had stored a line for:

| A new voice needs | Voices | Seconds under each | Without a name |
|---|---|---|---|
| 8 s (M33) | 7 | 110 · 466 · 150 · 52 · 11 · 22 · 20 | 51 s |
| 8 s, 3 % | 4 | 110 · 466 · 150 · 52 | 104 s |
| 8 s, unmixed | 5 | 143 · 478 · 162 · 11 · 22 | 64 s |
| **8 s, 3 %, unmixed** | **3** | **143 · 478 · 162** | **97 s** |

Of 83 pieces long enough to ask, 28 were mixed. **This is not independent proof.** The recording was in view when the
3 % was chosen.

### 9.6 What it costs, and what it does not show

- **More speech without a name**: 6.5 % of the seconds alone against 4.6 %, 5.4 against 4.2 % carried.
- **Somebody who joins late has to say more.** After an hour of speech 3 % is 1 minute 48 seconds. Somebody new who
  says less than that by then is never named in it. One already known is recognised at once, as before.
- **No meeting here is longer than fifteen minutes**, and the share matters most in the longer ones. That it is right
  for an hour is an assumption.
- **A third pass of the speaker model.** Embedding the halves took 540 ms for each minute of that recording on the
  dev Mac, one thread, beside 655 ms for the pieces and 780 ms for cutting them. Not timed on a phone.
- The pieces are counted as in §8.4, without transcribing.

### 9.7 Re-detect leaves no old names

*Bug.* Re-detect gave its voices to the lines they covered and left every other line under the voice it had before.
So a recording that was told it held three people went on showing two more. And a voice nobody had named stayed in
the archive, matching, after its last line and sample were gone.

`RecordingRepository.replaceVoices` now writes the whole result in one transaction. Every line of the recording is
cleared, the voices that were found get theirs, and then every voice that nobody named, is not the owner's own, and
has no line and no sample in any recording is deleted. *Heard nowhere* is one definition (`unheard_voices.dart`),
shared with `RecordingEraser` ([05-data-layer.md §8](05-data-layer.md#8-what-deleting-forgets)).

- **A voice with a name is never deleted here**, unlike when a recording is deleted for good.
- **A run that recognises nobody changes nothing**, and says so.
- **While a recording, a replay or *Learn voices again* runs**, no voice is deleted: each of them holds the archive's
  voices by id and writes to them later. The next Re-detect of any recording takes what was left.
- An index entry that pointed at a deleted voice loses the link and stays.
- Lines the user had put right by hand are replaced too. The sheet says so before it starts: *who said each line*.

### 9.8 Tried, and left out

All on the same meetings, by the throwaway scripts, against 8 s alone (wrong person 5.78 % alone and 7.34 % carried,
2 and 8 people lost):

| | Voices, alone · carried | Wrong person | Lost | |
|---|---|---|---|---|
| Merging voices within 0.48 of each other when a recording ends | 31 · 77 | 17.86 % · 34.32 % | 12 · 68 | Puts two of the three people of §9.5 under one name |
| A stored voice before a provisional one, whichever is nearer | 49 · 152 | 7.81 % · 8.55 % | 3 · 16 | |
| Dissolving, at the end, new voices with less than 3 % | 48 · 164 | 5.55 % · 6.63 % | 2 · 7 | Passes, and so does it with the mixed pieces left out. Not taken: names that were on the screen would go when the recording stops |

*Tidy voices* running by itself (§8.6) would remove nothing: every one of those voices had its eight seconds.

## 10. What Re-detect leaves in a recording

Added 2026-12-28, decision M42.

### 10.1 What was wrong

The 19-minute recording of three people (§9.1) still had more than three voices after Re-detect on *Not sure*, and a
recording of an hour had too many as well. The floor of §8.5 is only asked of a voice Re-detect *founds*. A cluster
that matches a voice the archive already has takes it, however short it is. So a wrong voice that an earlier version
had stored needed only one small cluster near it to stay in the transcript, and a voice that is in a transcript is
never deleted.

### 10.2 What it does

On *Not sure*, every voice Re-detect leaves, one it matched or one it founds, holds at least `minimumEnrollShare` of
the speech it attributed in that recording: 3 % for CAM++. *Attributed* is every line that went to a cluster, whether
or not the cluster turned out to be somebody. Two clusters that match one stored voice count together. Below the share
the lines have no name. They are not given to the next nearest voice: that measured no better, and it is a guess about
who spoke. A new voice needs the eight seconds of §8.5 as well, as before.

- **A voice somebody named, or the owner's own, is exempt** (`Speaker.isVouchedFor`). It may be somebody who said one
  sentence, and a person has said who it is. **Not measured**: no voice in the eval has a name.
- **Told how many people there were, the share is not asked.** The answer is that many groups, small ones too.
- **A model without a share is not asked for one.** TitaNet small has none, so nothing changes for it.
- A voice nobody named that was heard only here goes from the archive with its last line (§9.7).

The whole decision is `redetectedVoices`, plain Dart without a database, and the eval runs that function.

### 10.3 The eval, and the rule

`tool/voice_evidence_eval.dart --redetect true`: the twelve meetings of §8.3, each heard as the app ships and then put
through Re-detect, before the next one begins. **The rule** is that of §9.3 with *Not sure* without a share as what it
is compared to: (a) somebody known gets a new voice in at most 10 % of the meetings they come back to; (b) the wrong
person at most 0.3 points above; (c) under 10 % without a name; (d) no more people lost. It was not blind: throwaway
scripts had chosen 3 % on the same meetings. The app's own code gives the same numbers.

Dev Mac, sherpa-onnx 2.0.4, CAM++ zh-en, table microphone. **Every meeting alone** (46 people):

| Re-detect was told | Voices | Names per recording (3.8 people) | Right voice | Split off | Wrong person | No name | Lost | Rule |
|---|---|---|---|---|---|---|---|---|
| *no Re-detect* | 49 | 4.1 | 85.47 % | 2.80 % | 5.25 % | 6.48 % | 2 | |
| Not sure, no share | 46 | 3.8 | 86.71 % | 2.35 % | 5.84 % | 5.10 % | 2 | |
| Not sure, 2 % | 45 | 3.8 | 86.71 % | 2.31 % | 5.84 % | 5.14 % | 2 | passes |
| **Not sure, 3 %** | **44** | **3.7** | **86.71 %** | **2.17 %** | **5.84 %** | **5.28 %** | **2** | **passes** |
| Not sure, 5 % | 41 | 3.4 | 86.17 % | 1.99 % | 5.74 % | 6.09 % | 3 | fails (d) |
| How many | 42 | 3.5 | 84.26 % | 3.15 % | 7.91 % | 4.68 % | 4 | |

**One archive through all twelve, five orders summed** (155 people):

| Re-detect was told | Voices | Names per recording (3.8 people) | Right voice | Split off | Wrong person | No name | Lost | Known person given a new voice |
|---|---|---|---|---|---|---|---|---|
| *no Re-detect* | 167 | 5.4 | 85.90 % | 2.33 % | 6.41 % | 5.36 % | 7 | 4 of 65 · 6 % |
| Not sure, no share | 161 | 4.0 | 86.56 % | 2.12 % | 6.30 % | 5.02 % | 5 | 5 of 64 · 8 % |
| Not sure, 2 % | 160 | 3.8 | 86.47 % | 2.15 % | 6.22 % | 5.16 % | 5 | 5 of 64 · 8 % |
| **Not sure, 3 %** | **155** | **3.6** | **86.51 %** | **2.01 %** | **6.14 %** | **5.34 %** | **5** | **4 of 64 · 6 %** |
| Not sure, 5 % | 148 | 3.4 | 86.16 % | 1.94 % | 5.81 % | 6.09 % | 10 | 2 of 62 · 3 % |
| How many | 155 | 3.6 | 84.09 % | 2.63 % | 8.60 % | 4.68 % | 9 | 4 of 59 · 7 % |

The four a/b pairs say the same: 20 → 18 voices for 16 people, 6.62 → 6.39 % under the wrong person, 4.06 → 4.45 %
without a name, nobody lost.

**Two real recordings**, replayed on the dev Mac through the app's own `DiarizationService`, with the voices the
phone's archive had:

| | Voices, without → with the share | Without a name |
|---|---|---|
| 19 minutes, three people | 4 → 3 | 105 → 119 s |
| an hour | 5 → 4 | 351 → 370 s |

The first has the right number now. How many people spoke in the second was not counted, so four is fewer and not known to be
right. Neither is independent proof: both were in view when the rule was chosen.

### 10.4 The number of people

The sheet used to say that a number gets the voices right. By the seconds it does not: it puts 7.91 % under the wrong
person against 5.84 %, and loses four people against two; carried, 8.60 against 6.14 % and nine against five. It
forces that many groups, and where one person has two of them two others share one. So *Not sure*, which was always
selected first, is also what the sheet recommends, and a number is for a result with too many voices or too few.

### 10.5 What it costs, and what it does not show

- **Somebody who says less than 3 % of a recording has no voice in it** on *Not sure*, unless they were named before.
  That is 1 minute 48 seconds of an hour of speech. A number brings them back, or naming them by hand.
- **More speech without a name**: 0.2 points alone and 0.3 carried. In the two recordings it is 14 and 19 seconds
  more, and most of what is nameless there was so before.
- **It is near an edge.** 5 % loses one person more alone and five more carried.
- The meetings are fifteen minutes long, with four people each. An hour is an assumption here too.

### 10.6 The same person in one tap

**An archive that has wrong voices in it is repaired by hand**: Re-detect the recording, then say which voices are one
person. Nothing above takes a wrong profile out of an archive where it is still heard, and nothing that would do it by
itself measured well (§10.7).

Saying so meant typing the other's name, or finding it among every name in the archive, and two voices nobody had
named had no way at all. The sheet of a voice now lists the other voices of the same recording first, each with its
colour, how much it says there and its longest line to listen to. A tap asks the question there already was. The one
with a name is kept; of two without one, the one that says more in that recording (`mergeOf`). Minute lists and never
suggests: it does not say which are likely to be the same.

### 10.7 Tried, and left out

By throwaway scripts on the same meetings:

- **Averaging the profiles again from what Re-detect heard**: more people are lost, 5 → 9 carried, so (d) fails.
- **Offering a merge where two profiles are close**: 18 % of the offers are wrong at a distance of 0.30 and 40 % at
  0.35. At 0.25 it finds at most 26 % of the people who have two voices.
- **A stored voice earning its place in every live recording too**: passes. Not taken, because names that are on the
  screen would go when the recording stops, as in §9.8.
