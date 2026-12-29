# Settings revamp — audit and UX plan

Status: **built**, 2026-10-06. Phases 1–3 shipped; phase 4 (free disk space) is deferred. Where
the build departs from this plan, §7 says how and why.
Scope: `lib/features/settings/ui/` — the Settings index, the model picker sheet, and Downloads.
Storage and Privacy are touched only where they connect to these three.

```
DESIGN BRIEF: someone who wants to know what this phone will do with their next recording,
              and to change one part of it without learning a package manager first.
LANGUAGE:     instrument · live · candid →
              (1) groups are panels (tint steps), not hairlines
              (2) a model is a named thing with a state word, not grey text at the end of a row
              (3) the picker shows what you can use now, and gets you the rest from where you are
```

---

## 1. Audit — how it is now

The writing in these screens is good. Every row states a real answer and every gate is a fact
about this phone. The problem is the **layout**: the content is honest, but the structure does
not show which parts belong together or which part matters.

### 1.1 Groups are invisible because every row has a rule

`SectionHeader` is an 11 pt grey mono label above a full-width `Rule`. Every row underneath
(`ModelPickerRow`, `SettingsNavRow`, `CaptureModeRow`, `CleanupModeRow`, `AskBackendRow`,
`AnthropicModelRow`) ends with its own `Rule.inset()`. So a section break is a hairline, and
so is the gap between two rows in the same section. The only thing that tells them apart is
16 px of indent.

This breaks the system's own rule (`00-system.md` §6): *"a separator that appears between all
things says nothing about any of them. Grouping is spacing plus tint steps."* `Panel` exists for
exactly this purpose, and no settings screen uses it.

Spacing does not help either. A section adds 24 px above its header, but every row already has
12 px of vertical padding, so the gap between groups is not much bigger than the gap inside one.
Squint at the screen and you see one long list.

### 1.2 Every row has the same shape, whatever it does

There are three kinds of row, and they all render through the same `settingRowBody`: a 15 pt
label, a 13 pt grey answer aligned right, and a `›`.

| Kind | Examples | What the user needs to see |
|---|---|---|
| Model | Transcription, Speaker recognition, Cleanup, Summaries, On-device model | **which model** does the job, and whether it was chosen or picked automatically |
| Mode | Transcription happens, Model cleanup, Answers come from | a short answer to a *when* or *where* question |
| Door | Storage, Downloads, Privacy | a summary, plus a way into another screen |

Because all three look the same, two near-identical pairs end up stacked together:
`Transcription` / `Transcription happens`, and `Cleanup` / `Model cleanup`. From the labels
alone you cannot tell which one picks a model and which one picks a time.

### 1.3 The model name is the quietest thing on the row

The model name is the fact this whole surface exists to show, and it renders in
`MinuteType.secondary` (13 pt) in `mute`, right-aligned, often after "Automatic · ". The job
label, which never changes, gets the stronger 15 pt `text` colour. The hierarchy is the wrong
way round.

### 1.4 You cannot tell what is downloaded

On Downloads, the only difference between a model on the phone and one that is not:

- a `✓` in `mute`, the same colour and size as the byte count next to it
- the button underneath says `Delete` instead of `Download`

The byte count is `spec.totalBytes` in both cases, so "1.1 GB" can mean "taking up 1.1 GB" or
"would cost 1.1 GB", and nothing says which. A model that is too big for this phone dims its name
to `mute`, which is the same grey every subtitle already uses. **No row states its condition in
words**, which goes against the system's rule that state is never carried by colour alone (and
here there is not even a colour).

The list is in catalog order, split by kind: 11 speech, 2 voice, and 14 language models plus the
platform row. Downloaded, available and impossible models are interleaved. To answer "what do I
have?" you have to read all 28 rows.

### 1.5 Nothing says which model is in use, and Delete does not ask

Downloads never says *"this is what Transcription uses"*. `_ModelActions` calls
`controller.remove(spec)` directly, with no confirmation. One tap deletes the model a job is
running on, and the user only finds out on the next recording. `00-system.md` §10 requires
destructive confirms to name the object and the amount. This one names nothing.

### 1.6 The picker shows everything and can do nothing about it

`showModelPickerSheet` lists `state.candidatesFor(role)`, which is every catalog entry of that
kind. (The getter's doc comment says *"the downloaded models"*; the code returns all of them.)
For Cleanup, Summaries and Ask that is Automatic plus 14 language models. On an 8 GB phone most
of them are disabled: either *"Download first · 1.1 GB"* or *"Not compatible with this device"*.

- **Dead end.** "Download first" points to a different screen, two levels up and one across,
  with no link. To use a model you have to close the sheet, go back, open Downloads, find the
  row among 28, download it, go back, and open the picker again.
- **Disabled rows look like enabled ones.** A disabled title drops to `mute`, which is the colour
  of every enabled row's detail line. Usable and unusable options look alike.
- **The selection is hard to see.** The tick is a `✓` in `mute` at 13 pt, and the selected row is
  not tinted or given a heavier weight.
- **The sheet is too short.** It is not `isScrollControlled`, so Flutter caps it at 9/16 of the
  screen. Fifteen options scroll inside a half-height window.

### 1.7 Ask is spread out, and one line points to something that is not there

- `AnthropicModelRow` always shows, even when answers come from the device and no key is stored.
- `AskBackendRow`'s note reads *"No API key stored · add one **below**"*. Nothing below takes a
  key. The key field is on the Privacy screen, three rows further down and one level deeper.
- Cleanup, Summaries and Ask all choose from the same 14 language models, but they sit in two
  different sections. Nothing tells you that picking three different models means three
  downloads and three separate loads.

### 1.8 Smaller things

- **Loading** returns a `SettingsSubScreen` with no children, so the screen is blank for a moment
  and then everything appears at once. `00-system.md` §8 says to use a skeleton.
- **Title jump.** The 30 pt display title is followed directly by rows of 15 pt text, and the
  11 pt section labels in between are too small to count as a middle level. There are two levels
  of hierarchy where three are needed.
- **No version** under About, which is the first thing a bug report asks for.

### 1.9 What to keep

Every sentence of copy, the device-gating wording in `device_fit.dart`, the rule that a row shows
the resolved answer ("Automatic · SenseVoice") rather than the bare setting, Storage and Privacy
showing their answer on the row, and the split between the index and the file list. The
structure needs to change; the voice does not.

---

## 2. Principles for the revamp

1. **Panels group, rules separate.** A section is a `Panel` (one tint step up from `void_`).
   Inside a panel, a hairline sits only between two tappable rows. There are no rules between
   panels. The space between panels (24) must be clearly bigger than the space inside one (12).
2. **Each row kind gets its own shape** (§3.2), so a model row is recognisable before you read it.
3. **Every model has one state word,** built in one place and used identically on the index, in
   the picker and on the Models screen (§3.4). This is the `device_fit.dart` approach extended
   from one sentence to the full set of states.
4. **The picker leads with what you can use now** and offers the next step from inside the sheet.
   Nothing is hidden. Models this phone cannot run move one door away and are counted, not
   deleted from view.
5. **Interaction is luminance.** "Selected" and "in use" are shown with `text` against `mute`, a
   heavier weight, and a `ridge` tint. No hue. `live` stays reserved for the microphone.

> **A deliberate override.** `model_picker.dart` currently says *"Nothing is hidden. A model that
> is not downloaded is listed and disabled."* The reason behind it, that the user should know the
> model exists and what it would cost, still applies. This plan meets it with a counted link
> (*"9 more models · 4 too large for this phone ›"*) instead of fourteen disabled rows. The fact
> stays visible; the clutter goes.

---

## 3. The plan

### 3.1 Settings index: five panels, in the order a recording travels

Group by stage of the pipeline rather than by "models" against "other". The order is the order
the work happens to a recording, so the screen reads as a description of what the app does.

```
Settings                                         ← display, unchanged
8 GB phone · 3.4 GB of models · 1.2 GB audio      ← reading_, mute: the candid one-liner

TRANSCRIPTION ─────────────────────────────────── label, mute, NO rule
┌────────────────────────────────────────────────┐ Panel
│ Parakeet                            AUTO   ›   │ model row (§3.2)
│ 25 European languages · 640 MB                 │
│ ─────────────────────────────────────────────  │
│ Runs              While recording          ›   │ mode row
└────────────────────────────────────────────────┘
                                                  ← 24 px
SPEAKERS
┌────────────────────────────────────────────────┐
│ Speaker recognition                 AUTO   ›   │
│ Tells voices apart · 28 MB                     │
└────────────────────────────────────────────────┘

CLEANUP & SUMMARIES
┌────────────────────────────────────────────────┐
│ Qwen3.5 2B                          AUTO   ›   │ ← one row while both jobs use the same model
│ Cleanup and summaries · 1.3 GB                 │
│ ─────────────────────────────────────────────  │
│ Rewrite transcripts  When you ask          ›   │
└────────────────────────────────────────────────┘

ASK
┌────────────────────────────────────────────────┐
│ Answers from      On this device           ›   │
│ ─────────────────────────────────────────────  │
│ Qwen3.5 2B                     SAME AS ABOVE › │ ← only the relevant model row
└────────────────────────────────────────────────┘

THIS PHONE
┌────────────────────────────────────────────────┐
│ Models            4 on phone · 3.4 GB      ›   │ ← was "Downloads"
│ Storage           4.6 GB                   ›   │
│ Privacy           Nothing is uploaded      ›   │
└────────────────────────────────────────────────┘

Minute 0.9.0 (142) — meeting minutes, and minute as in small and exact.
```

Decisions:

- **The cleanup and summary models share one row while they agree.** The row's sheet has a
  third option, *"Use a different model for summaries"*. Picking it splits the row into two,
  labelled `Cleanup` and `Summaries`. Most people never split them. Those who do are told it
  costs a second load.
- **Rename the mode rows to verbs** so they cannot be confused with model rows:
  `Transcription happens` → `Runs`, and `Model cleanup` → `Rewrite transcripts`. The panel heading
  now supplies the subject, so the labels can be shorter.
- **Ask shows one model row, chosen by backend.** On this device: the local model row
  (`SAME AS ABOVE` when it matches cleanup). Anthropic: `Anthropic model` plus an
  `API key · Stored / Not stored ›` row that opens the key sheet directly. The "add one below"
  copy becomes true. *(Since M36 online is one row, `Online model`, that opens a screen with the
  provider, its key and its model.)*
- **"Downloads" becomes "Models".** The answer counts what is useful (`4 on phone · 3.4 GB`)
  instead of `4 of 27 models kept`, a total nobody is collecting toward.
- **The one-liner under the title** is the candid summary the index never had: RAM tier, model
  bytes and audio bytes, all already in `SettingsState`.

### 3.2 Three row shapes

| Shape | Line 1 | Line 2 | Trailing | Used for |
|---|---|---|---|---|
| **Model** | model name, `bodyStrong` / `text` | subtitle · size, `secondary` / `mute`, size in `reading_` | origin `Tag` (`AUTO` / `CHOSEN`) + `›` | anything that picks a model |
| **Mode** | label, `body` / `mute` | none | answer `body` / `text` + `›` | Runs, Rewrite transcripts, Answers from |
| **Door** | label, `body` / `text` | none | answer `secondary` / `mute` + `›` | Models, Storage, Privacy |

The model row is two lines and leads with the name, so it is the only shape that is tall and
heavy. That alone makes the four model rows stand out from the rest without a single new colour.
A mode row inverts the luminance (grey label, white answer) because the answer is what you came
to read.

A model row's warnings (`warningLine`) become a third line in `warn` **plus a word**, for
example `ABOVE RATING · needs 8 GB, this phone has 6 GB`, because this is the "approaching a
limit" case `warn` exists for. The missing-pin case stays `mute`: it is a fact that has already
been handled, not a limit coming up.

At ≥1.3× text scale, the trailing tag moves under the name rather than squeezing it, using the
same measured breakpoint `settingRowBody` already uses.

### 3.3 The picker sheet: what you have, what you can get, everything else

```
╭────────────────────────────────────────────────╮
│                     ───                        │
│ Transcription                                  │ heading
│ Turns speech into text, on this phone.         │ secondary
│                                                │
│ ON THIS PHONE                                  │ label
│ ▌Automatic                                ✓    │ ← ridge tint + bodyStrong + text-colour tick
│ ▌Picks Parakeet for this phone                 │
│  Parakeet                          640 MB      │
│  25 European languages                         │
│  SenseVoice                        228 MB      │
│  Chinese · Japanese · Korean · English         │
│                                                │
│ GET ANOTHER                                    │ label
│  Moonshine v2 Base                 Download    │ QuietAction, size on line 2
│  English only · accurate for its size · 61 MB  │
│  Whisper small                     ▬▬▬▬▬──     │ WorkMeter in place
│  212 MB of 358 MB                              │
│                                                │
│ All speech models · 4 too large for this phone ›│ → Models, filtered to Speech
╰────────────────────────────────────────────────╯
```

- **ON THIS PHONE**: Automatic plus every downloaded model this phone can run. All of them can be
  selected. A model already used by another job says so: `Also used by Summaries`.
- **GET ANOTHER**: models this phone can run that are not downloaded, capped at **three**. They
  are sorted the way `selectModel` would rank them for this phone, so the first one is the one
  Automatic would choose if it were present. Each has an inline `Download` that goes through
  `ModelTransfers`, the same path as today. Progress is a `WorkMeter` with the real byte counts,
  watched per row from `modelDownloadsProvider` as `ModelFileRow` already does.
- **When a download finishes and verifies,** the row moves up into ON THIS PHONE (a size
  transition with a cross-fade, §4) and reads `Ready · tap to use`. **It is not selected
  automatically.** If the job's model changed by itself while the user was looking elsewhere,
  that would be the silent switch the rest of the app works hard to avoid.
- **The footer link** opens Models filtered to this kind. It states the count of models this phone
  cannot run, so they are mentioned without taking fourteen rows.
- **Sheet mechanics:** `isScrollControlled: true` inside a `DraggableScrollableSheet` (initial
  0.6, max 0.92), so a long list opens at a usable height and drags to full. The title stays
  pinned.
- **Selected row:** `ridge` background, `bodyStrong`, and a tick in `text`. The tick carries the
  "selected" semantics label it already has.

**Empty case (nothing downloaded for this job):** ON THIS PHONE shows only Automatic, reading
`Nothing on this phone yet`, and the first GET ANOTHER row gets the sheet's one `ActionButton`:
`Download SenseVoice · 228 MB`. This is the only place the picker uses `bright`, because here
downloading really is the one thing to do.

### 3.4 One state vocabulary

A new `model_state_line.dart` (next to `device_fit.dart`) returns a `(word, detail, tone)` for a
tile. All three surfaces render it with `Tag`, so the same model is described the same way
everywhere.

| State | Tag | Detail (mono where it is a number) | Tone |
|---|---|---|---|
| In use | `IN USE` | `Transcription · Summaries` | `text` (luminance, not hue) |
| On phone, idle | `ON PHONE` | `1.1 GB` | `mute` |
| Not downloaded | none | `1.1 GB to download` | `mute` |
| Downloading | `DOWNLOADING` | `412 MB of 1.1 GB` + `WorkMeter` | `mute` |
| Waiting for network | `WAITING` | `Carries on when you're back online` | `mute` |
| Checking | `CHECKING` | `Verifying 1.1 GB` | `mute` |
| Failed | `FAILED` | the error · `412 MB kept, will resume` | `alert` |
| Corrupt | `DAMAGED` | `Download again · 1.1 GB` | `alert` |
| Too large | `TOO LARGE` | `incompatibleLine(...)` (unchanged) | `mute` |
| This build can't run it | `NOT YET` | `This version can't run it · kept for a later update` | `mute` |

Two rules: **the byte count always says what it measures** ("on phone", "to download", "of"),
and **every tag is a word**, so the table still works in greyscale and with a screen reader.

### 3.5 Models (was Downloads): sorted by state, not by catalog

```
Models
3.4 GB on this phone · 41 GB free                ← hero: reading_ at heading size

[ All ]  Speech   Voices   Language              ← filter; the picker's link pre-selects one

ON THIS PHONE · 4                                 Panel
  Parakeet                       IN USE   640 MB
  Transcription
  Qwen3.5 2B                     IN USE   1.3 GB
  Cleanup · Summaries · Ask
  SenseVoice                     ON PHONE 228 MB
  Voice activity detection       IN USE     2 MB
  Always needed while recording

DOWNLOADING · 1                                   Panel (only while non-empty)
  Whisper small        ▬▬▬▬▬▬────  212 of 358 MB   Cancel

AVAILABLE · 13                                    Panel
  …sorted by fit for this phone, then size

TOO LARGE FOR THIS PHONE · 6                 ›    collapsed by default
```

- **The hero is the total,** as `_Total` already argues, now with free space next to it. That
  needs a small disk-free probe, the one new platform call in this plan. Until it exists, show the
  total alone.
- **A row opens a detail sheet** (name, what it is for, size, state, which jobs use it, the RAM
  floor against this phone, and the actions). The list stays scannable instead of carrying a
  button on every one of 27 rows.
- **Delete confirms, names the object and the amount, and says what happens next:**
  > **Delete Parakeet · 640 MB?**
  > Transcription will switch to SenseVoice. Transcripts are never deleted.
  > `[Delete 640 MB]` (destructive)   `Keep`

  If it is the last model that can do a job: *"Transcription will stop working until you download
  another speech model."* The fallback is computed by calling `selectModel` with that tile
  removed; it is the same pure function, so no new logic is needed.
- *(Removed on 2026-12-25 with the tier itself, decision M25.)* **The platform AI row** joins ON THIS PHONE when ready (`0 MB · built into this device`) and
  AVAILABLE when the system can still fetch it.

### 3.6 States for every surface

| Surface | Loading | Empty | Error | Edge |
|---|---|---|---|---|
| Index | Panel skeletons at the real heights (no blank flash) | Fresh install: Transcription panel says `No speech model yet` and holds the screen's one `ActionButton` | unchanged copy, inside a panel | 4 GB phone: Cleanup panel says `This phone runs cleanup with rules only` instead of a dead picker |
| Picker | n/a (opens with data) | §3.3 empty case | inline `FAILED` row, retry in place | 2.0× text: rows stack; sheet drags to full height |
| Models | row skeletons under the hero | n/a (the catalog is never empty) | unchanged | Long name (`Qwen3-ASR · 30 languages and 22 Chinese dialects`) wraps; size never truncates |

---

## 4. Motion

Fast and damped, in the existing `motion.dart` vocabulary. Only things that are happening move.

| Moment | Treatment | Purpose |
|---|---|---|
| Row press | existing `Pressable` 0.97 / 120 ms | confirm |
| Picker opens | standard modal sheet | orient |
| Download progress | `WorkMeter` fill, no shimmer | live, candid |
| Download verified → row moves to ON THIS PHONE | `AnimatedSize` + 160 ms cross-fade; light haptic on arrival | connect: the thing you fetched is now usable |
| Selection change | tick and tint cross-fade 120 ms; the index row's name cross-fades on return | confirm |
| Panels first appear | none; Settings is not an entrance | no motion without a reason |

Under reduced motion, the row move becomes an instant re-sort with the cross-fade kept, and the
haptic stays.

---

## 5. Build order

Each phase ships on its own and leaves the app coherent.

**Phase 1: structure (no new data).**
`settings_parts.dart`: add `SettingsGroup` (label + `Panel` + inner rules only between rows),
drop the per-row `Rule.inset()` from the shared rows, and split `settingRowBody` into the three
shapes. `settings_screen.dart`: regroup into the five panels, rename the mode rows, add the
one-liner and the version. `ask_backend_row.dart`: show only the relevant model row and fix the
"add one below" copy. Add panel skeletons for loading.

**Phase 2: state vocabulary and Models.**
`model_state_line.dart` (§3.4) and an `inUseBy(modelId)` getter on `SettingsState`, derived from
`selections`. Rebuild `downloads_screen.dart` as Models: state sections, filter, detail sheet, and
a delete confirm with the computed fallback. Fix `candidatesFor`'s doc comment, or rename the
getter to what it actually returns.

**Phase 3: the picker.**
Split `showModelPickerSheet` into ON THIS PHONE / GET ANOTHER / footer, with inline download and
the `Ready · tap to use` hand-off, the draggable sheet, and the selected-row treatment. Also the
cleanup/summary shared row and its "Use a different model for summaries" split.

**Phase 4: optional.** The disk-free probe for the Models hero.

**Tests:** `test/features/settings/` already has `settings_screen_test.dart` and
`model_picker_test.dart`. Add: the picker lists only downloaded and compatible models under ON THIS
PHONE; GET ANOTHER is capped at three and excludes models that are too large; delete shows the
fallback model's name; the index renders at 2.0× text scale without overflow; and a contrast test
for `Tag` in `text` tone on `panel`.

---

## 6. Open questions

1. **Should the cleanup and summary rows merge?** This assumes most people use one language model
   for both. If people already split them often, keep two rows and add `SAME AS CLEANUP` instead.
2. **`Ready · tap to use` or `Download and use`?** The second removes a tap but switches the model
   when a background download finishes, possibly minutes later. This plan picks the explicit tap.
3. **Free disk space** needs a platform channel on both OSes. Worth adding, or is the total
   enough?

---

## 7. As built

The three open questions were settled with this plan's defaults: cleanup and summaries share a row
while their stored choices agree, a fetched model says `Ready · tap to use` and is never selected
for the user, and there is no free-space reading yet.

Where the code differs from the text above:

- **No version under About.** The app has no `package_info_plus`, and adding a plugin for one line
  was not worth a native dependency. The line is still worth adding when something else needs the
  plugin.
- **`DOWNLOADING` does not repeat the byte count.** The figure sits under the progress rule beside
  it, and the first build showed it twice. The state line says instead what the rule cannot: the
  transfer belongs to the OS and carries on if you leave the screen.
- **Ask does not offer a second download of the cleanup model.** On a fresh phone, its row says
  `Uses the cleanup model once one is downloaded` rather than adding a second button for the same
  file.
- **Delete is honest about Record.** Record fetches the voice detector and the chosen recogniser
  before it starts (`requiredModelsProvider`). So deleting the last speech model says *"Record will
  download SenseVoice again before the next recording"*, not that transcription stops.
- **Settings sheets are sized from their own layout constraints,** not from `MediaQuery`, so a
  sheet capped at 92% is capped against the space it actually has.

Where it lives: `settings_parts.dart` (group, row shapes, sheet frame, download control),
`model_state_line.dart` (the vocabulary), `model_picker.dart`, `models_screen.dart` (was
`downloads_screen.dart`), and the `usableFor` / `obtainableFor` / `afterDeleting` helpers on
`SettingsState`. The tests are in `test/features/settings/`.
