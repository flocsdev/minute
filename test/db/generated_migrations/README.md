# Generated schema snapshots

Produced from the committed dumps in `drift_schemas/`. Regenerate with:

```sh
dart run build_runner build
dart run drift_dev schema dump lib/core/db/database.dart drift_schemas/
dart run drift_dev schema steps drift_schemas/ lib/core/db/schema_versions.dart
mkdir -p test/db/generated_migrations
dart run drift_dev schema generate --data-classes --companions \
  drift_schemas/ test/db/generated_migrations/
```

`--data-classes --companions` is not optional: without them the snapshots have no
`Insertable`, and `test/core/db/migration_test.dart` cannot write rows through the
*old* schema — which is the only way to prove real data survives an upgrade.

## The two hand-patches in here

Both are undone by re-running the generator. `flutter analyze` catches both
immediately and names the line — reapply them, do not work around them.

### 1. `schema_v1.dart` — the `text` column

`drift_dev` 2.34.5 names each column's Dart field after its **SQL** name and ignores
the `getter_name` its own dump records. Schema v1 had a column literally called
`text`, so the snapshot declares a field `text` on a class that extends `Table` —
which already has a `text()` column builder. The file does not compile:

```
error • Class 'TranscriptSegments' can't define field 'text' and have method
'Table.text' with the same name • schema_v1.dart:795 • conflicting_field_and_method
```

Two lines are renamed to `rawText`, keeping the SQL string `'text'`:

- the `late final GeneratedColumn<String>` declaration
- its entry in `$columns`

Nothing else. The `text` fields on `TranscriptSegmentsData` and
`TranscriptSegmentsCompanion` are correct as generated — those classes do not extend
`Table`, so there is no collision.

Schema v2 renamed the column to `raw_text` precisely so this never recurs; v1 is
history and cannot be changed.

### 2. `schema_v4.dart` — the view's raw `Query?`

Schema v4 introduced the first view (`segment_content`, which feeds the FTS5
external-content table). drift generates `Query? get query => null;` for it — a raw
type, which `strict-raw-types: true` in `analysis_options.yaml` reports as a warning:

```
warning • The generic type 'Query<HasResultSet, dynamic>?' should have explicit type
arguments but doesn't • schema_v4.dart:1882 • strict_raw_type
```

drift already writes `// ignore_for_file: type=lint,unused_import` at the top of the
file. `strict_raw_type` comes from a language setting rather than the lint set, so
`type=lint` does not cover it. Append it to drift's own line:

```dart
// ignore_for_file: type=lint,unused_import,strict_raw_type
```

The same declaration exists in `lib/core/db/database.g.dart` and needs nothing,
because `**/*.g.dart` is excluded from analysis wholesale. These snapshots are not,
and should not be — the v1 collision above is a compile error worth catching in
`analyze` rather than discovering when the test suite fails to build. Every future
schema version carrying a view will need this same line.
