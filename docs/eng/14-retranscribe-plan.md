# 14 · Transcribe again — plan

A finished recording whose audio is kept can be transcribed again, with a language chosen for
that recording alone. **The current transcript stays until the new one is complete**, and is
replaced in one transaction. Decisions P9 and D10 in [decisions.md](../decisions.md).

Why: the recordings made before the *Spoken language* setting (doc 13 §3) are the ones whose
transcripts wander between languages, and keeping their audio is only worth something if it can
be read again.

## 1. What already exists

`DeferredTranscriber.transcribe(recordingId, paths)` replays a recording's chunks through the
recogniser. It is the recovery path for a deferred recording that never finished: it sets the row
to `transcribing`, **deletes the segments first**, then writes each new segment as it is decoded,
with rule cleanup, speaker attribution and model cleanup running on the way. Right for a
recording with no transcript; wrong for replacing a good one, because a replay stopped halfway —
by memory, by Record — leaves half a transcript.

## 2. The swap

A second mode, `transcribe(..., replace: true)`:

| | First transcription (today) | Transcribe again |
|---|---|---|
| Row state during the run | `transcribing` | stays `ready` — nothing is owed if the process dies |
| Old segments | deleted before the run | untouched until the run succeeds |
| New segments | written as decoded | **held in memory**, with their speaker embeddings |
| Stopped (Record, memory, error) | left owed | discarded; *the transcript is unchanged* |
| Nothing recognised | an empty transcript | refused; the old one stays |

**In memory, not in a staging table.** An hour is about a thousand short rows and a thousand
192-float embeddings — well under a megabyte. A staging table would need its own migration,
cleanup after a crash, and a guarantee that no reader (search, Ask, export, the embedding
triggers) ever sees it. Memory needs none of that: if the process dies, the old transcript is
simply still there. The cost is that a killed re-run starts over, which a re-run can afford.

**The swap**, `RecordingRepository.replaceTranscript`, one transaction:

1. delete the recording's segments — FTS and embedding triggers fire, wiki links cascade;
2. insert the new ones, each with its carried-over speaker (§3);
3. replace the recording's `speaker_samples` with the new run's embeddings, when there are any;
4. on the recording: `asr_model_id` and `asr_language` to what produced it, `llm_model_id` to
   null (the new text is not model-cleaned), `indexed_at` to null (re-index — its links went with
   the old segments).

Search re-queues itself (`embeddings.drift` triggers clear `embedded_at`) — nothing in Dart writes
it, per CLAUDE.md.

After the swap, on the new rows: rule cleanup; model cleanup only if *Clean up after every
recording* is on (as for any recording); the summary is owed again through `SummaryQueue`, then
the recording is embedded for search.

## 3. Speakers carry over by time

Running `SpeakerAttributor` again would update every matched voice profile a second time with the
same audio and could enrol duplicate *Recognized Voice* placeholders. Instead the speakers of the
old segments are carried over (`carrySpeakers`, pure): **a new segment takes the speaker whose old
segments overlap it most, if together they cover at least half of it or at least half of one of
them lies in it.** Names, merges and corrections survive, because they live on speakers, not
segments.

The condition is from 2026-12-28 (`carriedOverlapShare`). Before, any overlap was enough, so a line
that nobody had been matched to came back under its neighbour's name because the new cut landed a
moment earlier. **The half is a choice, not a measurement**: the same words cut twice share nearly
all of themselves, and what the rule is there to refuse is a sliver. Where the speaker with most of
a new segment has too little of it, it has no name, and does not go to somebody with less.

If the old transcript had no attribution at all — no speaker model when it was made — the new
segments are attributed normally, which is the same first-time learning any recording does.

## 4. The language

`recordings.asr_language` (schema **v11**, nullable): the code the recogniser was told, or null
for detected. Written by every path that transcribes — live capture, deferred replay, import, and
this. Shown in the detail meta line when set (`German`), so a reader can tell a pinned transcript
from a guessed one.

The sheet's language starts at the recording's own, else the Settings value, and is used for this
run only — it never changes Settings. It reaches the recogniser through `languagePinFor`, so a
model that cannot be told one is said to be guessing, exactly as on the Settings row.

## 5. Screen

**⋯ → Transcribe again…** — offered when the audio is kept, the recording is `ready`, and nothing
is transcribing or cleaning it.

The sheet (one primary action, `bright`):

```
Transcribe again
Now · Parakeet · language detected

Model       Whisper small          (change it in Settings)
Language    German               ›

The current transcript stays until the new one is finished.
Replaced · the model's cleanup · the summary, written again
Kept · speaker names, matched by time

[ Transcribe again ]
```

No second confirmation dialog: nothing is lost unless the run succeeds, and the sheet already
states what is replaced, with a specific verb on the button.

While it runs, the old transcript stays readable under `TRANSCRIPT · TRANSCRIBING AGAIN · 3 OF 14`
with the job meter. Failure: `TRANSCRIPT · NOT REPLACED` in `alert`, the reason, *The transcript is
unchanged*, and *Try again*. Success: the rows change in place and a snackbar says what happened
(`Transcribed again · German`).

The job is wired by `RetranscribeController` (per-recording job state; holds the processing
keep-alive so Android does not freeze it mid-run).

## 6. Tests

- `carry_speakers_test` — most overlap wins, ties, no overlap, slivers and gaps never carry.
- `deferred_transcriber_test` (replace mode) — old rows untouched until success; a stopped or
  empty run leaves them; the state never leaves `ready`; speakers carried; first-time attribution
  when there was none.
- `recording_repository` — `replaceTranscript` is atomic, FTS finds the new text and not the old,
  `embedded_at` and `indexed_at` cleared, samples replaced.
- `migration_test` — v10 → v11 keeps rows; `asr_language` null for all of them.
- `retranscribe_controller_test` — running → done / failed, summary owed on success only.
- `minute_status_test` — the two new states.

## 7. Status

Implemented 2026-10-21. `flutter test`: 1752 passed, 1 skipped, 1 failing — the SQLite version
check in `database_test.dart`, which fails because the dependency bump moved `sqlite3` to 3.7.1
(SQLite 3.54) while `drift_dev` 2.35.1 can type-check against 3.53 at most. Not caused by this
work and not fixable from `build.yaml`.

Deviations from the plan, decided while building:
- `RetranscribeJob` lives in its own pure file so `minute_status.dart` can read it without
  depending on the controller.
- *Re-detect speakers* and *Discard audio* are hidden while a re-run reads the audio.
- The language picker the Settings row used is now `showSpokenLanguagePicker`, shared with the
  sheet.

Not yet run on a device.

