# Minute detail: what's here and what's happening

Status: **built**, 2026-10-07.
Layout reworked 2026-12-26 (§2.6): the two sections are now two views, one tap apart.
Scope: `lib/features/library/ui/minute_detail_screen.dart` and the state it reads. The archive
row (`minutes_screen.dart`) is touched only where it names the same states.

```
DESIGN BRIEF: someone reading back a conversation who wants to know what the phone has
              already done to it, what it is doing right now, and what they can ask for.
LANGUAGE:     instrument · live · candid →
              (1) each layer of the record is a section with a state word: SUMMARY · …,
                  TRANSCRIPT · …, so a glance tells you what is here
              (2) a working state is claimed only while a job is actually running, and it says
                  which step it is on (waiting, loading the model, writing part 2 of 5)
              (3) a missing summary is a button where the summary will go
```

---

## 1. Audit: how it was

Reported: *"I can write a summary, clean up, etc. but I don't know when it's happening or not,
or what's there. It says it's writing a summary by default, but it isn't."*

Every part of that report traces back to something in the code.

### 1.1 The screen showed a frozen copy of the recording

`MinuteDetailScreen` took a `Recording` in its constructor, copied from the archive row at the
moment of the tap, and never read it again. Everything that depends on `recording.state` stayed
as it was when the screen opened:

- Open a recording while it is `cleaning` and **CLEANING UP** stays up after cleanup has
  finished. The archive behind it called that state **SUMMARISING**, so the user saw "it's
  writing a summary" from both screens, while nothing was writing one.
- Open one while it is `transcribing` and, when the replay finishes, the screen switches to
  *"This recording has not been transcribed yet"*, with the transcript sitting right under it.
- *Rename* changed the archive and left the old title on this screen.

### 1.2 WRITING SUMMARY trusted an event that could be lost

The band showed whenever the last `SummaryState` in memory said `running`. Terminal events came
over a stream that `SummaryController` re-subscribes to every time `summaryServiceProvider`
rebuilds, for example when a model download finishes or the selection changes. A rebuild during a
job cancelled the old subscription, so the `done` event never arrived and the band stayed up for
the rest of the session. The busy check also ran *before* the summary check, so a summary that
had been written was hidden under a band claiming it was still being written.

There was a second false claim too. `running` was set before the job reached the LLM queue, so a
summary waiting behind an Ask answer or a replay said WRITING when it was really waiting for
the model.

### 1.3 Clean up with the model left no trace

`reclean` never moved the recording to `cleaning`, and the band only looked at the lifecycle.
Tapping it in the ⋯ menu changed nothing visible until segments quietly changed under the reader.
Its early failures (model not downloaded, no transcript) came back as a `Result` that the menu
ignored.

### 1.4 Nothing said what was already there

There was no way to tell whether the transcript had been through the model or only the rule
pass. A summary owed by the queue looked the same as one nobody had asked for. The no-summary
action was a line of text, which reads as a label more than a button. When the downloaded model
could not be parsed (`unsupportedModel`), the summary area was empty, with no explanation.

---

## 2. Plan

### 2.1 Read the row live

`recordingProvider(id)` comes from the archive stream that is already open behind this screen.
The detail screen watches it and uses the constructor copy only until the stream answers. The
domain `Recording` gains the two facts the screen needs to be honest: `llmModelId` (the model
pass ran) and `summaryPending` (the queue owes a summary).

### 2.2 The controller owns the job, and the service reports the step

`SummaryController.summarize` marks the job active before it awaits and sets the terminal state
itself, from the `Result` it gets back, in a `finally`. That way no stream event can strand it.
The service stream is now used only for progress inside a job:

| `SummaryStatus` | Means | Shown as |
|---|---|---|
| `waiting` | queued behind another LLM or ASR job | `SUMMARY · WAITING FOR THE MODEL` |
| `loading` | reserving memory and loading the model | `SUMMARY · LOADING THE MODEL` |
| `running` | generating, with `part`/`parts` on a long recording | `SUMMARY · WRITING · PART 2 OF 5` + determinate meter |
| `done` / `failed` | set by the controller, never by the stream | the summary, or the failure and Try again |

`CleanupController` does the same for a re-clean. It tracks which recordings it is cleaning, clears
an old failure when a new run starts, and turns an early `Err` into a failure on screen.

### 2.3 Two sections, each with a state word

```
SUMMARY · NOT WRITTEN                         TRANSCRIPT · AS TRANSCRIBED      Clean up
Written on this phone from the transcript.    Maya Okonkwo                    0:04
                                              │ …
[ Write summary ]
```

**SUMMARY** is always present and always in exactly one state. The derivation is plain Dart
(`minute_status.dart`), so every branch is unit-tested:

| State | Word | Body | Action |
|---|---|---|---|
| written | (panel tag) `MEETING SUMMARY`; general is plain `SUMMARY` | prose, the shape's list under its own tag, `TO DO`, and at the foot of the panel "Written on this device" | Change · ⋯ → Rewrite summary, Summarize as… |
| rewrite failed | `NOT REWRITTEN` (alert + word) above the old summary | the reason; "The summary below is the one from before." | Change · ⋯ → Rewrite summary |
| rewriting | working word above the old summary | old summary stays readable | — |
| waiting / loading / writing | see §2.2 | "The transcript is readable meanwhile." | — |
| owed by the queue | `QUEUED` | "It runs on its own next time Minute opens, or start it now." | **Write summary now** |
| not written | `NOT WRITTEN` | "Written on this phone from the transcript." then `As: Voice note · picked automatically` | **Write summary** · Change |
| failed | `FAILED` (alert + word) | the reason; transcript unchanged | **Try again** |
| waits on cleanup | `AFTER CLEANUP` | "Written once cleanup finishes." | — |
| waits on transcript | `AFTER TRANSCRIPTION` | "Written once the transcript is finished." | — |
| nothing to summarize | `NOTHING TO SUMMARIZE` | — | — |
| no model | `MODEL NOT DOWNLOADED` | names the model and its size | Open Settings |
| model unreadable | `MODEL NOT SUPPORTED` | "This version of Minute can't read it." | Open Settings |
| device too small | `NOT ON THIS DEVICE` | existing copy | — |
| still probing | label only | — | — |

The action is an `ActionButton`, which makes it the screen's one primary action. It only appears
in states that have no other primary.

**TRANSCRIPT** carries the transcript's own state in its heading, so the transcribing, cleanup,
and stalled states sit next to the text they describe:

| State | Word | Inline |
|---|---|---|
| deferred replay running | `TRANSCRIBING · 3 SEGMENTS` | meter |
| replay stalled | `NOT TRANSCRIBED` | existing block: Transcribe now / Export audio |
| transcription failed | `STOPPED` (alert) | existing block: audio is safe / Export audio |
| model cleanup running | `CLEANING UP · 3 OF 14` | determinate meter |
| cleanup failed | `CLEANUP STOPPED` (alert) | reason + Try again |
| model pass done | `CLEANED ON THIS DEVICE` | — |
| rule pass only | `AS TRANSCRIBED` | **Clean up** (quiet) when a model is ready |

### 2.4 Motion and feedback

Each section's body cross-fades between states (`MinuteMotion.local` in, a plain fade under
reduced motion). That orients the reader without moving the transcript. The meter is the only thing
that moves, and only while a job is running. Pressable already gives press feedback, so no
haptics are added.

A section's state never moves the reader between views: *Transcript* being cleaned while the
summary is on screen is found one tap away, not announced over the summary.

### 2.5 The archive row uses the same words

`cleaning` reads **CLEANING UP**, not SUMMARISING. A ready row whose summary job is active shows
**WRITING SUMMARY**, read from the same controller as the detail screen, so the two screens can't
disagree.

### 2.6 Two views and a pinned player

```
←                                    ⋯     app bar
Kitchen renovation with the builder        name, date, length, strip, legend: scroll away
Tuesday 21 July  ·  9 min
▇▇ ▇▇▇ ▇ ▇▇▇      ▇▇▇▇ ▇▇▇
[  Summary  |  Transcript  ]               pinned under the app bar
…
─────────────────────────────────────
▮▮  ↺10  ↻10              3:52 / 9:30     pinned, only when the audio is kept
```

- **Which view opens** is `defaultDetailView` in `minute_status.dart`: the summary when there is one
  or can be one; the transcript when no summary can exist here, or when transcription stopped or is
  still running. It is decided once. A summary finishing does not turn the page under a reader.
- **A place is kept per view** once the header is scrolled away. With the header showing, switching
  moves nothing above the control and starts the other view from its top.
- **The transcript is set in turns** (`transcript_turns.dart`): consecutive segments of one speaker
  are one paragraph, until someone else speaks, an interruption, more than 20 seconds of silence, or
  600 characters. A segment stays a thing of its own inside it: a tap plays from it, a long press
  opens what can be done with it (copy, play from here, correct), and the one being heard is marked
  with `line`. It was `ridge`, which in the light theme is a grey on a grey.
- **`focusSegmentId`** opens the transcript at a segment. `SliverListFrom` starts the list at that
  row without laying out the ones above it.
- **Your note** sits under the summary. It has a heading and no tag, because no machine wrote it.
- **Details** (⋯) holds what the meta line used to carry: models, language, sample rate, file size.

---

## 3. What was deliberately not done

- **Re-run actions stay in ⋯.** Rewrite summary and Clean up again are recovery tools. Putting
  them inline would give a finished record two more controls whose only job is undoing work
  that already succeeded.
- **No time estimates.** "About a minute" is not something this app measures, and a guess here
  would be the kind of claim §1 was about.
- **No persisted job state.** An in-flight job that dies with the process is still recoverable
  through the durable queue (`summaryPendingSince`), and the screen now shows that as QUEUED.
