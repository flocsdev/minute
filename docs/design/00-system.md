# The design system

Executable version: [`lib/app/theme/tokens.dart`](../../lib/app/theme/tokens.dart). If this
document and that file disagree, **the file ships and this document is the bug.**

This replaces `01-language.md`, `02-screens.md`, and `03-motion.md`, which described a different
system — cream paper, oxblood, a display serif, and hairline rules everywhere. That system was
coherent and well argued, and it was also two of the most common generic-design defaults in a
trench coat: the "tasteful warmth" palette, and the tracked-caps-eyebrow editorial template. It
was replaced wholesale rather than adjusted.

---

## 1. The audit

**Inventory.** The domain's physical world is microphones, level meters, tally lights, timecode,
scrubbers, the mixing desk. Its modern reality is models resident in RAM, a scheduler swapping
them, a VAD gating chunks, diarization assigning turns.

**Vernacular and density.** People say *the tape*, *on the record*, *playback*, *a beat of
silence*, *crosstalk*, *turn*. They skim and scrub rather than read linearly, and they tolerate —
prefer — high density. Padding this out with whitespace would read as hiding something.

**The core object: the utterance.** A bounded block of speech with a start, an end, a speaker, and
words. This is not a metaphor chosen for looks. It is literally what the VAD emits, what the
recognizer consumes, what diarization labels, and what the agent retrieves. It is also how people
actually think about conversations: *the bit where she said the thing about Q3*.

**The colour bounding box.** Recording happens in meeting rooms and dim spaces; reading back
happens at night. State must be readable across a table. Body text needs 4.5:1, marks need 3:1,
and speaker colours must stay distinguishable in greyscale and under colour-blindness. These
constraints *filter*; they do not choose.

### Property, not object

The guard that matters most here. Every audio app draws a **waveform**, so a waveform is not
identity — and worse, it is not even useful: a waveform encodes amplitude, and nobody reading a
conversation back cares how loud it was.

What they want is the **structure**: who spoke, when, for how long, where the silences fell. That
is the domain's real information, and it is what this app draws.

---

## 2. Language: instrument · live · candid

| Word | What it decides |
|---|---|
| **instrument** | Every reading is monospaced, and nothing else is. Tight grid, small radii, high density, nothing decorated. Instruments are not blobby. |
| **live** | Motion is reserved for things that are actually happening. If something moves, the microphone is open or a model is working. There is no ambient motion in this app. |
| **candid** | The machine shows its own state — which model is loaded, how much memory is left, how far along it is. A cloud app *cannot* show this, which is what makes it unfakeable here. |

---

## 3. The signature element

**The utterance strip.** [`lib/shared/widgets/utterance_strip.dart`](../../lib/shared/widgets/utterance_strip.dart).

Time-proportional blocks of speech, coloured by speaker, with silence drawn to scale between
them. One idea at three sizes:

- **spark** — a row in the archive. What shape was this conversation, without opening it. Only where
  two speakers or more were told apart, or while the phone is still working on it (G16).
- **full** — a minute's header, doubling as the scrubber. The picture of the conversation is also
  how you move through it.
- **live** — growing in real time while recording, newest block pulsing.

The whole boldness budget is spent here. Everything else stays quiet, which is what pays for it.

Rules it must not break:

- **Time is the x-axis, always.** Evening out the blocks would make it a decoration of the data
  rather than a picture of it.
- **Colour is identity, never state** — except the block being recorded right now, which is
  `live`.

### The app icon: the dial

The strip bent into a ring, so that it reads as a clock face made of speech: meeting minutes, and a
minute of time. Three utterances run clockwise from twelve, two people taking turns, and the last
sixth of the ring is silence, drawn to scale like any other.

On a tile of 180 units the ring is centred at (90, 90), with radii 34 and 62. Positions are measured
along its centre line (radius 48, about 301.6 round), clockwise from twelve:

| | From | To | Colour |
|---|---|---|---|
| Speaker 1 | 6 | 110 | `#BFE0F4` |
| Speaker 2 | 122 | 192 | `#B4A4EE` |
| Speaker 1 | 204 | 256 | `#BFE0F4` |
| Silence | 256 | 6 | the background |

The gaps are 12. The ends are cut along the radius, with corners of 3, so they stay blocks and never
become pills. The background is `void`, `#0A0C0E`, flat, in light mode too: the icon has one look. No
letter, hand or centre dot is added to it.

The ring is centred by its circle and not by its weight. The silence moves the weight about 3% of the
tile down and to the right, but the outer edge is what the eye measures against the mask, and moving
the ring would make that edge uneven.

[`assets/brand/icon.svg`](../../assets/brand/icon.svg) is the only source. On a Mac,
`swift tool/render_app_icon.swift` writes everything else from it: the iOS set, Android's PNGs and its
three vectors, and both store images. The background is the one value it does not write. Change it
in the SVG and in `android/app/src/main/res/values/ic_launcher_background.xml`.

On Android the 180 units are the 72 dp a launcher shows, so the ring is 49.6 dp across, inside the
66 dp every mask keeps. Themed icons use the same shape in one colour, where the gaps alone tell the
three blocks apart.

**In the status bar** the same three blocks are one white shape, 20 dp across on 24
(`ic_notification.xml`), because Android reads only the opacity of that icon and the launcher's is
opaque. Every notification Minute posts carries it: recording, the work after Stop, and a model
download, running or failed. What is happening is said in the notification's title, not by its icon.
The download's icons are replaced by resource name in `values/drawables.xml`, because the package that
posts it takes no icon from Dart.

**The launch screen is an empty page**: `void`, light or dark with the phone, and no logo of ours on
it, so the first frame changes nothing but what is written on the page. Android 12 and later put the
launcher icon on it themselves. The colour is `minute_void` on Android and `LaunchBackground` in the
iOS asset catalog, and `native_colors_test.dart` holds both equal to `tokens.dart`.

---

## 4. Colour

Full values in `tokens.dart`. The two rules that make it a system:

### Hue is reserved. Interaction is luminance.

A mixing desk is grey; the only coloured things on it are the meters. So this app has **no accent
colour**. The primary action is `bright` — simply the highest-contrast thing against the page,
which is white in dark mode and near-black in light mode.

Every hue on screen therefore means something is true about the machine or about who is talking.
If you reach for a hue to make something look important, **use luminance instead**.

### Chroma encodes category

State colours are saturated. Speaker colours are muted. That is what stops a speaker's colour from
ever being read as a warning.

| Token | Contract |
|---|---|
| `live` | The microphone is open, right now. Nothing else, ever. |
| `warn` | Approaching a limit — memory pressure, low storage, clipping input. |
| `alert` | This failed, or this destroys something. |
| `speakers` | Identity, by first-spoke order: eight people, then one entry for a voice nobody could identify. Muted, and alternating light and dark so consecutive blocks separate in greyscale. |

State is **never** communicated by colour alone — every state colour is accompanied by a word.

**Eight speakers, ordered for the first two.** Most recordings have two or three people, so the
list opens with three that are easy to tell apart: ice, lilac, sand. A ninth person starts the list
over. The greyscale order (light, dark, light, dark) holds across that wrap too, and light mode
keeps the same hues in the same order, each well above the ink in lightness: a speaker as dark as
the text stops being a colour.

| | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | unknown |
|---|---|---|---|---|---|---|---|---|---|
| dark | `#BFE0F4` | `#B4A4EE` | `#F0D2A8` | `#6FB4D8` | `#F0BAD2` | `#7F8EDC` | `#DCE0A0` | `#A884C8` | `#7A868F` |
| light | `#4C92BC` | `#7D5ECD` | `#B4822D` | `#226F8E` | `#C86A96` | `#404C9F` | `#818534` | `#7C4696` | `#6B757C` |

Both rules are enforced in [`test/app/theme/contrast_test.dart`](../../test/app/theme/contrast_test.dart),
along with every contrast floor.

### Dark is the designed state

Not an inversion. Recording happens in dim rooms and reading happens at night, so dark is where
the palette was designed and light was re-derived from it — cool grey, an instrument in a room,
never warm paper. The state hues are re-picked rather than reused, because the green that reads as
*live* on near-black fails the floor on near-white.

The dark surfaces are spaced so that a step can be seen, not only measured: `void` `#0A0C0E`,
`panel` `#151A1E`, `ridge` `#212930`, with `line` at `#37424A`. The ceiling on `ridge` is `mute`,
which is every hint in every field and has to keep 4.5:1 there.

---

## 5. Type

Two families, divided by function rather than decoration.

- **JetBrains Mono** — everything the machine measured or stamped: timecodes, durations, byte
  counts, memory readings, the recording readout, and the small labels and tags that name a section
  or a state.
- **Instrument Sans** — everything a person wrote, names or operates: headings, titles, speaker
  names, transcript body, controls.

Headings were mono until G11. A title is not a measurement. At display size the face read as a
developer tool, set a recording's name nearly a third wider, and left the timecodes beside it with
no voice of their own. Mono means *the machine measured this* only if nothing else uses it.

A third family would be a ransom note. Hierarchy comes from scale and weight inside the sans, not
from another face.

| Style | Face | Size / weight | For |
|---|---|---|---|
| `display` | sans | 28 / 600 | The screen title |
| `heading` | sans | 19 / 600 | The heading of a sheet or dialog |
| `title` | sans | 17 / 600 | The name of a thing in a list: a recording, a person, a thread, a file |
| `reading` | sans | 16 / 400 | Transcript body |
| `body`, `bodyStrong` | sans | 15 / 400, 600 | Controls, and the label of a setting |
| `secondary`, `secondaryStrong` | sans | 13 / 400, 600 | Quieter chrome; the strong one is a speaker's name above a turn |
| `readout` | mono | 52 / 300 | The elapsed time, once per screen |
| `reading_` | mono | 13 / 400 | Any measured value |
| `label` | mono | 12 / 500 | Section names, tags, tab names |

A name is shown as it was written. Caps belong to `label`, and a person is not a label.

Both are variable and **default to `wght 400`**, so every style declares its axes explicitly. This
is not pedantry: the previous system's display face defaulted to `opsz 9` and `wght 900`, so every
heading in the app rendered as caption-optical black-weight type. `opsz` does not follow
`fontSize` on its own.

Display type caps its scaling curve at 1.4×; body text scales without limit. No text container may
have a fixed height.

---

## 6. Shape and depth

**Radii: 2 / 6 / 12.** Chips and strip blocks, controls and rows, panels and sheets. Instruments
are sharp.

**Depth is exactly one grammar: surface tint steps.** `void` → `panel` → `ridge`. No shadows
outside modal sheets, which genuinely float.

Rules are now **rare and functional**. In the old system a hairline sat between every row, which
meant the rules carried no information — a separator that appears between all things says nothing
about any of them. Grouping is spacing plus tint steps; a rule appears only where two things would
otherwise be ambiguous.

---

## 7. Motion

Fast and damped. **Nothing overshoots** — overshoot implies play, play implies imprecision, and
imprecision is the wrong feeling for something whose job is keeping a faithful record.

| Situation | Treatment |
|---|---|
| Press | 120 ms scale to 0.97. Kept under reduced motion — it is feedback, not travel. |
| List entrance | 28 ms stagger, capped at 160 ms total, opacity + small rise. |
| Screen push | 280 ms in, 160 ms out. Exits are faster: arriving content is new information. |
| View switch | The arriving view fades in, 200 ms. The old one is gone at once and nothing slides. |
| Live recording | The strip's newest block breathes, 1400 ms, opacity only, never to zero. |
| Everything else | Nothing. |

The strip's pulse is the **only** looping animation in the app. Under reduced motion it stops and
the block stays drawn in `live` — the information survives, only the animation goes.

---

## 8. States are the design

Every screen renders empty, loading, error, offline, partial/edge, and success, or carries a
structured `// EMPTY STATE:` comment proving it was designed. Two standing rules:

- **Loading is a skeleton mirroring the real layout**, never a centred spinner.
- **Progress is determinate when the total is known.** An indeterminate shimmer where a real
  fraction exists is the interface pretending not to know something it knows, which is the
  opposite of *candid*.

---

## 9. Where the system lives in code

| File | What it holds |
|---|---|
| [`lib/app/theme/tokens.dart`](../../lib/app/theme/tokens.dart) | Colour, type, spacing, shape, metrics, motion |
| [`lib/app/theme/theme.dart`](../../lib/app/theme/theme.dart) | The Material overrides that keep Material from showing through |
| [`lib/shared/widgets/utterance_strip.dart`](../../lib/shared/widgets/utterance_strip.dart) | The signature element, at all three scales |
| [`lib/shared/widgets/surfaces.dart`](../../lib/shared/widgets/surfaces.dart) | `Panel`, `Rule`, `Tag`, `WorkMeter`, `ItemMark`, `ActionButton`, `QuietAction`, `InlineAction`, `ScreenHeader` |
| [`lib/shared/widgets/segmented_switch.dart`](../../lib/shared/widgets/segmented_switch.dart) | The choice between views of one thing: a recording's two, the three lists of people and topics |
| [`lib/shared/widgets/readings.dart`](../../lib/shared/widgets/readings.dart) | Small facts on one line, 20 dp apart, with nothing drawn between them. A line that does not fit breaks between two |
| [`lib/shared/widgets/record_bar.dart`](../../lib/shared/widgets/record_bar.dart) | The transport bar. Pinned over the recordings; on Ask only while there is a recording to report |
| [`lib/features/capture/ui/level_meter.dart`](../../lib/features/capture/ui/level_meter.dart) | The input meter — the one place amplitude is drawn |

There are exactly two buttons (`ActionButton`, `QuietAction`; `InlineAction` is the
second one set at the end of a line) and one authorship marker (`Tag`). A screen that needs a third of either is a screen whose hierarchy
has not been decided yet.

---

## 10. Microcopy

Buttons name outcomes and keep the same name through the whole flow. Destructive confirms name the
object and the amount — *Delete 2.0 GB of audio?*, never *Are you sure?*. Sizes are always real
numbers. Device gating is a fact about *this* device: *Needs a phone with 8 GB, this one has 6 GB*, never a
generic warning that applies to nobody in particular.

No text joins two facts with ` · `, and no other glyph takes its place. Facts that are readings
stand apart (`Readings`), facts that belong together are said in words (*Paused at 09:30*), and a
fact that is already on the screen is not said again. A chip holds one state and nothing else.
