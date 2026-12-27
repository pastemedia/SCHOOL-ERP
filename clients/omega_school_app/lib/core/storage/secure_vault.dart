import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Platform-protected credential storage (Android Keystore, iOS Keychain, Windows Credential Manager).
/// Falls back to in-memory storage safely in headless widget tests.
class SecureVault {
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  final Map<String, String> _memoryFallback = {};
  final bool useMemoryOnly;

  SecureVault({this.useMemoryOnly = false});

  // A live draft must survive process exit. Never downgrade it to a RAM-only save.
  Future<void> writePersistent(String key, String value) async {
    if (useMemoryOnly) {
      _memoryFallback[key] = value;
      return;
    }
    await _storage.write(key: key, value: value);
    _memoryFallback.remove(key);
  }

  Future<String?> readPersistent(String key) =>
      useMemoryOnly ? Future.value(_memoryFallback[key]) : _storage.read(key: key);

  Future<void> write(String key, String value) async {
    if (useMemoryOnly) {
      _memoryFallback[key] = value;
      return;
    }
    try {
      await _storage.write(key: key, value: value);
    } catch (_) {
      _memoryFallback[key] = value;
    }
  }

  Future<String?> read(String key) async {
    if (useMemoryOnly) return _memoryFallback[key];
    try {
      return await _storage.read(key: key) ?? _memoryFallback[key];
    } catch (_) {
      return _memoryFallback[key];
    }
  }

  Future<void> delete(String key) async {
    _memoryFallback.remove(key);
    if (useMemoryOnly) return;
    try {
      await _storage.delete(key: key);
    } catch (_) {
      // Ignore on unsupported test runners
    }
  }

  Future<void> clearAll() async {
    _memoryFallback.clear();
    if (useMemoryOnly) return;
    try {
      await _storage.deleteAll();
    } catch (_) {
      // Ignore on unsupported test runners
    }
  }
}
