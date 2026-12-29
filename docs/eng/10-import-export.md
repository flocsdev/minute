# 10 · Audio in, audio out, and the whole archive

Two features with one premise: the audio is the user's. A recording made somewhere else should be
able to become a minute, and a minute's audio should be able to leave as an ordinary file.

Neither touches the network. Import decodes with the platform's own codecs, on the device, and
the transcription after it is the same deferred replay a recording gets (`deferred_transcriber.dart`).
Export is a file handed to the system share sheet — the same mechanism, and the same consent
moment, as the Markdown export. A backup (§6) goes the same way out and through the same kind of
picker back in.

---

## 1. What the user sees

### Import

**Three ways in, one pipeline.**

| Entry | Where | Why there |
|---|---|---|
| Import button | Archive header, beside Settings | The archive is where finished conversations live; an import is one that finished elsewhere. Not the record bar: that is the one primary action, and an import is not urgent. |
| Empty state | Archive, first run | The first-run screen is where "I already have recordings" is most true. A `QuietAction`, under the existing copy. |
| Share sheet / *Open in* | Voice Memos, WhatsApp, Files, a recorder app | The file is already in front of the user in another app. Android: `ACTION_SEND` / `SEND_MULTIPLE` for `audio/*`. iOS: a `public.audio` document type, which puts Minute in the share sheet's app row. |

The picker accepts audio **and video** — a meeting often arrives as a Zoom or Teams `.mp4`, and
its soundtrack is the meeting. The share targets accept audio only: claiming `video/*` would put
Minute in the share sheet of every photo-library video, which is noise for the user.

**No confirmation step.** Choosing a file in the picker, or tapping *Minute* in a share sheet, is
the decision. A second "Import this file?" dialog would be a confirmation of a confirmation.

**The import tray.** Jobs appear at the top of the Archive, under the header, as one panel per
file. An imported conversation is filed under the date it was *recorded*, which may be weeks back
— so the tray is what keeps the work visible while the row itself may be far down the list.

```
┌───────────────────────────────────────────────────┐
│ READING                                     41 %  │   Tag + reading
│ Interview with Dana.m4a                           │   the file's own name
│ ▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬░░░░░░░░░░░░░░░░░░░░ │   WorkMeter, determinate
│ 0:25:31 of 1:02:10                       Cancel  │
└───────────────────────────────────────────────────┘
```

| Phase | Tag | Detail line | Action |
|---|---|---|---|
| Waiting | `WAITING` | *Waits for the recording to finish* / *Queued behind 2 files* | Cancel |
| Model | `DOWNLOADING MODEL` | `118 of 226 MB` | Cancel |
| Reading | `READING` | `0:25:31 of 1:02:10` | Cancel |
| Transcribing | `TRANSCRIBING` | `chunk 12 of 125` | Open |
| Filed | `FILED` | *Filed under Tue 3 Sep* | Open · Dismiss |
| Failed | `IMPORT FAILED` (`alert`) | the reason, in one sentence | Dismiss |

Every phase with a known total is determinate (`00-system.md` §8). No phase moves unless work is
happening — *live*. Failures say what is true and what survived: the original file was never
touched, Minute only ever had a copy.

A file the platform could not even copy — a share whose sender granted no read access, a cloud
provider that failed — is a panel too, `IMPORT FAILED · Couldn't open this file`, under its name
when the provider would say it and *A shared file* when not. A share that silently does nothing
is the worst possible answer to "did that work?"; the first emulator run did exactly that.

Three files or more: the first three are drawn, and a line under them says *and 4 more queued*.
The tray must never push the archive itself off the screen.

A share that arrives while the app is open switches to the Archive tab and returns to its root,
because the tray is where the answer to "did it work?" is.

### Imported minutes

They are minutes like any other. Two candid differences:

- The archive row's readings say `imported`, and the detail masthead says
  `imported · Interview with Dana.m4a`. Where a recording came from is a fact about it.
- The sample rate reading shows the *source* rate (`44100 Hz`), the same reading a resampled
  microphone recording shows. It is true, and it is what to look at if the transcript is poor.

### Export audio

| Entry | Condition |
|---|---|
| Detail overflow menu → **Export audio**, directly under *Export as Markdown* | the recording kept its audio |
| *Transcription stopped* band → **Export audio** | the recording kept its audio |
| *Not transcribed yet* panel → **Export audio** | the recording kept its audio |

The second and third are promises the design already made: the state matrix in
`minute_detail_screen.dart` has always said *transcription failed → Retry / Export audio*, and
the band says *Your audio is safe* without offering any way to take it.

**One WAV file**, `2026-09-03-interview-with-dana.wav`, handed to the share sheet. On iOS that
includes *Save to Files*; on Android, Drive, Quick Share, mail and the rest.

Minute appears in its own share sheet on Android, because it accepts shared audio. Choosing it
imports the exported file as a second minute. `share_plus` cannot exclude a component
(`EXTRA_EXCLUDE_COMPONENTS`); it is left as is rather than replaced with a hand-written share
intent for one edge.

While it is prepared a snackbar states the size: *Preparing 1:02:10 of audio · 119 MB*. Sizes are
always real numbers (`00-system.md` §10).

---

## 2. How it works

### Import pipeline

```
picker / share intent
   │  native: copy into <support>/imports/<id>/<original name>
   ▼
ImportStaging ──────────────── survives a killed process; the queue IS this directory
   │
ImportQueue (one job at a time, root isolate, plain Dart)
   │ 1. wait while a recording is active          (Recording always wins)
   │ 2. ensure the speech models                  (same ModelTransfers job as Record)
   │ 3. claim the recogniser, and unload the language models
   │ 4. transcode, in a spawned isolate:
   │      platform decoder ──pull──▶ PCM16 blocks at the source rate/channels
   │      → downmix → Resampler(→16 kHz) → ChunkPipeline(30 s) → chunk_NNNNN.wav
   │      written to <chunks>/<id>.partial, renamed to <chunks>/<id> when complete
   │ 5. recording row (uuid = job id, importedFrom = file name, state transcribing)
   │ 6. delete the staging copy
   │ 7. owe the summary
   │ 8. DeferredTranscriber.transcribe            (the deferred-capture replay, with its own claim)
   ▼
SummaryQueue.drain() once the import queue is empty
```

**No language model runs beside an import** (2026-12-28). An hour of audio takes minutes to read, and
in those minutes nothing holds the recogniser, so everything that waits its turn used to find the
phone free: a language model was loaded in the middle of an import on the S23, and Android killed
the app for memory. Two things stop that, and both are needed:

- **The claim** (`InferenceScheduler.claimRecogniser`) is taken for each file before it is read, and
  the language models are then unloaded, on every tier. While it is held no language model loads, not
  even for a question to Ask, which is told that memory is short, as during a transcription. The queue
  gives it up once the replay has been asked for, because the replay holds one of its own and gives
  that up before cleanup, which needs the language model.
- **`ImportQueue.isBusy`** is true from the moment a file is accepted until none is left. Summaries,
  names, search by meaning and the Index ask it through `transcriptsAreBeingMade` before they start,
  so nothing loads a model between two files, or while a file waits for its own. What is owed is done
  after the last file. At launch the app first looks at what there is to import, and starts what is
  owed after that.

The price is that a summary waits for the whole batch, and that an import waiting for a recording
to end holds back older summaries too.

**One copy of the app.** `MainActivity` is `singleTask` (2026-12-28). It was `singleTop`, and a share
sheet asks Android for a new task: a file shared while Minute was open in the background opened a
second `MainActivity`, with its own engine, in the same process. The claim and the queue above belong
to one engine, so neither copy saw the other's recogniser or language model. Now the share goes to the
copy that is there. The price: pressing Minute's icon while its file picker is open closes the picker.

**Why the decoder is pulled, not pushed.** The isolate asks for the next block and the platform
decodes it on a background task queue. That is backpressure for free: a push-based decoder runs
at 100× real time and would fill the Dart heap with an hour of audio before the resampler
caught up. It also means no intermediate full-length PCM file (345 MB for an hour at 48 kHz).

**Why the resampler runs in Dart, in an isolate.** Android has no public resampler, and the one
in `resampler.dart` was measured (see its header) — a second, platform-specific resampler would be
a second thing to be wrong. It runs in a spawned isolate because import runs it at ~100× real
time: on the root isolate that is most of the UI thread for the length of the read. The isolate
reaches the platform channel through `BackgroundIsolateBinaryMessenger`.

**Why the platform returns interleaved PCM16 at the source format.** The decoder's own output
format is only known after it has decoded something (HE-AAC reports 22.05 kHz in the container
and decodes to 44.1 kHz). Every block carries its rate and channel count, and the Dart side
follows changes the same way `Resampler.setInputRate` follows a headset arriving mid-recording.

**Decoders.** Android: `MediaExtractor` + `MediaCodec`, first audio track, PCM16 requested and
float converted if a decoder ignores the request. iOS: `AVAssetReader` + `AVAssetReaderTrackOutput`
with linear PCM16 output settings. Both read whatever the OS can decode: AAC/M4A, MP3, WAV, FLAC,
AMR, and the soundtrack of MP4/MOV. Ogg Opus (WhatsApp voice notes) decodes on Android and does not
on iOS — the failure says so in those words.

**Why the chunk WAVs are written by hand.** Chunks are written in the transcode isolate, which has
no reason to load sherpa's native bindings. A 16 kHz mono PCM16 RIFF header is 44 fixed bytes;
`wav.dart` writes it and parses it, and is tested against both. `SherpaOfflineEngine.feedFile` now
rejects any WAV that is not 16 kHz — before this it fed whatever it was given to a model that
reports no error on wrong-rate input.

**A job finds its own staging directory with `ImportStaging.find`, never `pending`.** `pending`
sweeps away every directory without a finished copy, which at launch is right and mid-run would
delete the next file the user picked while the platform is still copying it.

**Durability.** The staging directory is the queue. A job is created by a directory appearing and
finished by it disappearing, after the row exists:

| Killed during | On next launch |
|---|---|
| copy into staging | partial copy: the directory is re-queued and fails cleanly, or succeeds |
| transcode | the `.partial` directory is deleted and the job runs again from staging |
| between row and staging delete | the row's uuid is found; staging is deleted, nothing re-runs |
| transcription | the row is `transcribing` with audio on disk — the existing *Transcribe now* path |

**Recording always wins.** `CaptureController.start` asks `DeferredTranscriber.yieldEngine()`
before it loads anything. A running replay stops at the next chunk boundary and leaves its row in
`transcribing`; the import queue puts the job back to *waiting* and resumes it after Stop. Without
this, Record during an import shared the ASR isolate with a replay and corrupted both.

**Summaries wait for transcription.** `SummaryQueue.canRun` now also requires that no deferred
transcription is running. A drain kicked off by the app resuming used to be able to load the LLM
while a replay held the recogniser — on the 6 GB tier the scheduler unloads ASR to make room,
mid-replay.

**Keep-alive.** The import queue holds `ProcessingKeepAlive` from the moment a job is added — the
user is in the app then, which is when Android allows a `dataSync` service to start — and hands
it to the summary drain at the end, as `CaptureController.stop` does.

**Schema v9.** `recordings.imported_from` (nullable text): the original file name, null for
everything recorded in the app.

**Where the date comes from.** Container metadata (`AVAsset.creationDate`,
`METADATA_KEY_DATE`) → the file's modification time as reported by the picker → the time of
import. Voice Memos and most recorder apps write the first; WhatsApp writes none.

### Audio export

```
chunk_00000.wav … chunk_NNNNN.wav   (+ gap segments from the transcript)
   │  in an isolate: parse each header, stream the PCM, insert silence for every gap
   ▼
<tmp>/minute-export/2026-09-03-interview-with-dana.wav  →  share sheet
```

**Gaps become silence of their real length.** Interruptions are stored as gap segments on the
recording's timeline. The exported file puts that much silence back, so a timecode in the transcript
— or in the exported Markdown — is the same position in the exported audio. The alternative, a
silent splice, is the thing the Markdown export already refuses to do (`markdown_export.dart`), and
the strip draws silence to scale for the same reason. The cost is bytes: an hour-long interruption is
115 MB of silence. Rare, and honest.

**WAV, not AAC.** The app keeps 16 kHz mono PCM16, so WAV is lossless with respect to what exists,
opens everywhere, and needs no encoder. 1.9 MB a minute. An AAC export would be a native encoder
on each platform to save space on a file the user is choosing to take.

**Temporary directory, like the Markdown export.** An export is a handoff, not a second copy.

---

## 3. Native surface

Two channels per platform.

| Channel | Thread | Methods |
|---|---|---|
| `dev.flocs.minute/audio_files` | platform main | `pick(destDir) → [file]`, `pickBackup(destDir) → [file]` (one file of any type), `takeShared(destDir) → [file]`; native → Dart `sharedAvailable` |
| `dev.flocs.minute/audio_decoder` | background task queue | `open(path) → {handle, durationMs, createdAtMs?}`, `read(handle) → {pcm, sampleRate, channels, positionMs}?`, `close(handle)` |

`dev.flocs.minute/backup_files` (Android, `BackupFiles.kt`): `create(name) → {uri, name, onThisPhone}` or
null, `write(uri, path) → name`, `cancel`, `discard(uri) → gone`; native → Dart `written(bytes)`. A channel
of its own, because `audio_files` already has its one Dart handler.

`storage` on `dev.flocs.minute/memory` answers the free bytes, for a backup and a restore.

`file` is `{path, name, modifiedAtMs?}`. Copies run off the main thread on both platforms. On iOS a
file arriving through *Open in* is first placed in `Documents/Inbox`, which is user-visible and
backed up — it is moved into staging and the Inbox copy deleted at once (decision D5).

No new pub dependencies. `file_picker` and `receive_sharing_intent` were considered; the first
would add a picker the app needs only for one call, the second needs an iOS share extension
target. The decoder had to be native code either way.

---

## 4. Verified

- Unit and widget tests: `test/features/import/`, `test/features/export/audio_export_test.dart`,
  `test/features/capture/wav_test.dart`, the hold/lane cases in `deferred_capture_test.dart`, and
  the v8 → v9 migration.
- Android emulator (arm64, API 36), debug build: a 16.7 s AAC `.m4a` at 22.05 kHz stereo picked
  through DocumentsUI → one 16 kHz chunk → Moonshine Base transcribed it correctly → filed under
  the file's date. Export produced a 534,070-byte WAV (16.69 s) and opened the share sheet. A share
  without a read grant showed *IMPORT FAILED*.
- iOS: compiles (`flutter build ios --no-codesign`). **Import not yet run on a device** — the picker,
  *Open in Minute* (cold and warm), and `AVAssetReader` decode need a pass on the iPad.
- **Not yet run on the S23**, which disconnected mid-session. The device gate for import is a
  one-hour recording: read time, peak memory during the transcode isolate, and that the meter
  never stalls the UI (`flutter run --profile`).

## 5. Not in this round

- **Bulk audio export** from Storage. One minute's audio is a deliberate act with a known size; a
  whole archive's is gigabytes through a share sheet. It wants a folder picker and a progress
  screen of its own.
- **Saving an exported WAV straight to a folder on Android**, as a backup is (§6). The share sheet covers
  Drive and Files apps that accept `ACTION_SEND`; a *Save to…* action is the next step if users
  ask for it.
- **An iOS share extension.** The document-type route needs no second target and no app group.
  It does mean Minute appears as *Open in Minute* in the share sheet's app row rather than as an
  action.

---

## 6. Backup and restore

Settings → Backup. The decision and what it costs is D15; the code is `lib/features/backup/`.

**In the file:** `minute.sqlite` and, unless left out, `recordings/<uuid>/…`. The settings travel with
the database. **Not in it:** models, API keys, import staging, caches, and recordings that
are deleted but could still be undone. Anything new that is part of the archive and is not a row has
to be added to `BackupEntry`, to `ArchiveSwap` and to `BackupService`, or it is missing from every
backup without an error.

### The file

`Minute backup 2026-12-27.minutebackup`. Integers are big-endian.

| Part | Bytes | |
|---|---|---|
| Magic | 8 | `MINUTEBK` |
| Format version, KDF id | 1 + 1 | 1 and 1 (Argon2id) |
| KDF memory (KiB), iterations, parallelism | 4 + 4 + 1 | bounded when read, so a made-up header cannot ask for the phone's whole memory |
| Chunk size | 4 | 1 MiB |
| Salt | 16 | random, so every file has its own key |
| Chunks | size + 16 | XChaCha20-Poly1305; the last may be shorter |

The header is 39 bytes and is the associated data of every chunk. A chunk's nonce is its number and a
flag that says whether it is the last, so a chunk that is changed, moved, repeated or missing does not
open, and neither does a file that ends early.

Inside: a manifest (JSON: versions, `schemaVersion`, date, recordings, audio or not, total bytes), then
one entry per file, its name and length before its bytes. The manifest is in the first chunk: a wrong
passphrase and a backup from a newer Minute are both known before anything large is read. A damaged first
chunk cannot be told from a wrong passphrase.

Reading, ciphering and writing run in a spawned isolate with up to four more for the cipher, and never
hold more than a few chunks. 89 MB/s each way on the dev Mac (M3 Pro, 256 MB, key derivation and disk
included). **Not measured on a phone.**

### Making one

`VACUUM INTO` copies the database while the app goes on using it. The copy is opened once, to erase
recordings on their way out (`RecordingEraser`), encrypted, and deleted before the file is handed over.
Only a recording in progress stands in the way. Where the file goes is `BackupOutlet`:

**Android:** passphrase, then the system's *Save to* screen (`ACTION_CREATE_DOCUMENT`), then the work.
Backing out of the picker has cost a typed passphrase and nothing else. The other order would leave an
empty document behind whenever the passphrase was given up. The finished file is copied to the document off
the main thread, synced, and read back for its length from the document itself, never from the size the
provider reports, which can lag. The screen then names the file as the provider does, which may be
`… (1).minutebackup`, and says so when it is on this phone.

The document exists, empty, from the moment it is picked. `BackupFiles.kt` notes it as unfinished in
preferences, so a failure, a cancel, or the next launch after a killed process deletes it. A document that
already held something was picked to be overwritten, and is noted only when writing begins: a run that ends
before that leaves the older backup alone. After that the older one is gone either way. A provider that
does not delete leaves a cut-short file, and the message says so.

**iOS:** the share sheet, at the end. Closed without a choice, the backup is deleted and does not count.
The app is not told where the file went, so it asks the user to check that it arrived.

**Room.** Checked once the place is known: the archive, plus the larger moment beside it, plus 32 MB. That is
the archive again if the backup is kept on this phone, and the copy of the database if not. *On this phone*
means the providers for Downloads and for shared storage; a third-party provider that keeps its files here
is not recognised, and running out then is reported when it happens.

### Restoring one

```
pick → passphrase → manifest → what it holds, what goes → confirm
   │  nothing on the phone has changed up to here
   ▼
<support>/restore/staged     decrypted, every chunk verified, database migrated,
   │                         audio paths and model rows made to fit this phone
   ▼  engines unloaded, ProviderScope gone, database closed
write  restore/ready         the manifest; from here a killed process is finished at the next launch
move   recordings, minute.sqlite, -wal, -shm  →  restore/replaced
move   the staged ones in, the database last
rename restore/ready → done  (undone, if everything was put back)
delete staged, replaced, then the flag
```

`ArchiveSwap.settle` runs in `main` before anything can open the database. It reads what is left to do
from which files exist, as `AudioHome` does. `done` and `undone` are for the user: a launch that finds one, or
that finishes the swap itself, opens on the same *Restored* or *Not restored* page the running app shows. A move that fails puts everything back. If that fails too,
the app stays shut with *Try again*, because opening would make an empty database in the gap.

Refused while recording, transcribing, summarizing, importing, learning voices, or downloading a model:
each would finish its work into an archive that has just gone.

**On a new phone** the first page of the set-up has *I have a backup*, which runs the same
`restoreFromBackup`. With no recordings here the last question says what the backup holds and nothing about
loss. The restored archive has been set up before, so the app opens on it (`launchDestination`). Its models
are not here yet, and Record leads to them like on any phone without one.

- **Without audio**, every recording that had some goes through `discardAudio`, so it reads as one whose
  audio was deleted, and one that still owed a transcript stops owing it.
- **Models:** this phone's own `models` rows are kept. A selected model that is not here is the
  *missing model* the settings already handle.

### Verified

`test/features/backup/`, `test/app/minute_root_test.dart`, and the `backup-*` renders. The Android side
compiles, and `BackupFiles.kt` has no test of its own: which providers delete, truncate and report a name
is known only from Android's documentation. **Not run on any phone.** On iOS it is built, and a backup was
made by hand on an iPad Pro (M1) on 2026-12-28. **A restore has not been run there**, so the iOS picker has
not been used, and what the free-space call answers was not looked at.
