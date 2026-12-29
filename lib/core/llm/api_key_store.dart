/// Where the user's API keys live.
///
/// The privacy claim is that nothing leaves the device except through the
/// online model the user set up. A key that leaks into a log, a crash report
/// or an iCloud keychain backup breaks that quietly, so the storage options here
/// are load-bearing rather than defaults.
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class ApiKeyStore {
  Future<String?> read();
  Future<void> write(String key);
  Future<void> clear();
  Future<bool> get hasKey;
}

class SecureApiKeyStore implements ApiKeyStore {
  SecureApiKeyStore(this._name, {FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            // `first_unlock_this_device` rather than `first_unlock`: the
            // `this_device` suffix is what keeps the item out of an iCloud
            // keychain backup, for the same reason decision D5 keeps the
            // database out of Documents. A key that syncs to Apple is a key
            // that left the device.
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
            // No `aOptions` here on purpose. The usual advice is
            // `encryptedSharedPreferences: true`, but flutter_secure_storage 10
            // deprecates it — Google deprecated the Jetpack Security library it
            // wrapped, the package migrates existing data to its own ciphers on
            // first access, and the parameter is now ignored. Passing it would
            // be a deprecation warning that reads like a security setting.
          );

  /// The key for the Anthropic API.
  SecureApiKeyStore.anthropic() : this('anthropic_api_key');

  /// The key for the server at [origin], and for no other. OpenAI and OpenRouter
  /// are such servers.
  ///
  /// The address is part of the name because a key belongs to whoever issued
  /// it. Under one name for all of them, changing the address, or restoring a
  /// backup that brings another, would hand the last server's key to the next.
  SecureApiKeyStore.server(String origin) : this('server_api_key:$origin');

  final FlutterSecureStorage _storage;

  /// What this key is stored under.
  final String _name;

  /// Read per request, never cached in provider state.
  ///
  /// A key held in a notifier is a key that appears in a state dump, a debug
  /// print of the container, or an error report that serializes provider state.
  /// Reading from the keychain each time costs microseconds and removes that
  /// whole class of leak.
  @override
  Future<String?> read() async {
    final value = await _storage.read(key: _name);
    return (value == null || value.isEmpty) ? null : value;
  }

  @override
  Future<void> write(String key) => _storage.write(key: _name, value: key.trim());

  @override
  Future<void> clear() => _storage.delete(key: _name);

  @override
  Future<bool> get hasKey async => await read() != null;
}

/// In-memory, for tests and for the settings screen's widget tests.
class InMemoryApiKeyStore implements ApiKeyStore {
  InMemoryApiKeyStore([this._value]);

  String? _value;

  @override
  Future<String?> read() async => _value;

  @override
  Future<void> write(String key) async => _value = key.trim();

  @override
  Future<void> clear() async => _value = null;

  @override
  Future<bool> get hasKey async => _value != null;
}
