import 'dart:async';

import 'package:minute/core/db/database.dart';

import 'preferences.dart';

/// Reads and writes user preferences.
///
/// An interface, not just the drift class, for the same reason every other
/// boundary here has one: the selection layer and the settings controller are
/// worth testing without a database, and a fake that is a `Map` is both faster
/// and more honest than a mock.
abstract interface class PreferencesStore {
  /// Emits the current snapshot immediately, then again on every write.
  ///
  /// The whole table, not a key at a time. There are fewer than a dozen rows,
  /// and one stream is what lets a Riverpod provider invalidate on any change
  /// without every consumer having to name the keys it cares about.
  Stream<Preferences> watch();

  Future<Preferences> read();

  Future<void> put(String key, String value);

  /// Restores a key to its default by removing the row.
  ///
  /// Distinct from writing the Automatic sentinel: this says "never chose",
  /// which is what a phone that predates the setting has.
  Future<void> remove(String key);
}

extension PreferencesStoreX on PreferencesStore {
  /// Stores where Ask's answers come from.
  ///
  /// The provider first. Settings from before it had a key of its own have it in
  /// the value this overwrites, and somebody who turns Ask back to the phone
  /// would find another provider the next time they go online.
  Future<void> putAgentBackend(AgentBackend backend) async {
    final provider = (await read()).onlineProvider;
    await put(PreferenceKey.onlineProvider, provider.stored);
    await put(PreferenceKey.agentBackend, backend.stored);
  }
}

/// The real one.
class DriftPreferencesStore implements PreferencesStore {
  DriftPreferencesStore(this._db);

  final AppDatabase _db;

  @override
  Stream<Preferences> watch() =>
      _db.select(_db.settings).watch().map(_toPreferences);

  @override
  Future<Preferences> read() async =>
      _toPreferences(await _db.select(_db.settings).get());

  @override
  Future<void> put(String key, String value) async {
    await _db
        .into(_db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: key,
            value: value,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
  }

  @override
  Future<void> remove(String key) async {
    await (_db.delete(_db.settings)..where((t) => t.key.equals(key))).go();
  }

  Preferences _toPreferences(List<SettingRow> rows) =>
      Preferences({for (final row in rows) row.key: row.value});
}

/// A `Map` with a stream on it. Tests only.
class InMemoryPreferencesStore implements PreferencesStore {
  InMemoryPreferencesStore([Map<String, String>? initial])
    : _values = {...?initial};

  final Map<String, String> _values;
  final StreamController<Preferences> _changes =
      StreamController<Preferences>.broadcast();

  @override
  Stream<Preferences> watch() async* {
    yield Preferences({..._values});
    yield* _changes.stream;
  }

  @override
  Future<Preferences> read() async => Preferences({..._values});

  @override
  Future<void> put(String key, String value) async {
    _values[key] = value;
    _emit();
  }

  @override
  Future<void> remove(String key) async {
    _values.remove(key);
    _emit();
  }

  void _emit() {
    if (!_changes.isClosed) _changes.add(Preferences({..._values}));
  }

  void dispose() => _changes.close();
}
