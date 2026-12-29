import 'package:drift/drift.dart';

/// User choices that are not implied by a file on disk.
///
/// For four phases this table did not exist, and that was the right call while
/// it lasted: the model download *was* the setting, because each capability had
/// exactly one model and fetching it was the only question worth asking. That
/// stops being true the moment two downloaded models compete for one job — a
/// phone with both Qwen3 1.7B and 4B present has no way to say which one should
/// clean a transcript, and the automatic answer (the largest that fits) is
/// wrong on any device where the largest is too slow to be useful.
///
/// Key/value rather than a column per setting. There are fewer than a dozen
/// rows, every one of them is a short string, and a new preference must not
/// cost a schema migration — the migration discipline in decision D4 is
/// expensive precisely because it is honest, and spending it on "the user
/// picked a different summariser" would be spending it badly.
///
/// The keys themselves live in `lib/core/settings/preferences.dart` as const
/// strings. They are persisted, so a key may be added or abandoned but never
/// renamed — the same rule [ModelKind] carries, for the same reason.
@DataClassName('SettingRow')
class Settings extends Table {
  /// One of the `PreferenceKey` constants. Never a user-supplied string.
  TextColumn get key => text()();

  /// Opaque to this layer. Interpreting it is `Preferences`' job, and an
  /// unreadable value must degrade to the default rather than throw — a
  /// preference row is never worth failing a launch over.
  TextColumn get value => text()();

  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}
