# Fonts

Two families, both variable, both bundled and declared in `pubspec.yaml`. The division is by
function (see [docs/design/00-system.md §5](../../docs/design/00-system.md)).

| Files | Family | Carries |
|---|---|---|
| `JetBrainsMono-Variable.ttf`, `JetBrainsMono-Italic-Variable.ttf` | `JetBrainsMono` | Readings and small labels: timecodes, durations, byte counts, state words |
| `InstrumentSans-Variable.ttf`, `InstrumentSans-Italic-Variable.ttf` | `InstrumentSans` | Everything else: titles, names, transcript text, controls |

Both default to `wght 400`, so a style has to declare its weight as a font variation. The styles are
in [lib/app/theme/tokens.dart](../../lib/app/theme/tokens.dart); use those, not the families.

Both come from [google/fonts](https://github.com/google/fonts) under the SIL Open Font License 1.1.

Do **not** add the `google_fonts` package. It fetches fonts over the network at runtime, which breaks
the on-device guarantee and fails on a first launch offline.
