import 'package:flutter/foundation.dart';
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

  final storageWarning = ValueNotifier<String?>(null);

  Future<void> write(String key, String value) async {
    try {
      await writePersistent(key, value);
    } catch (_) {
      storageWarning.value = 'Secure storage failed. Keep this app open, check device storage and sign in again.';
      throw StateError(storageWarning.value!);
    }
  }

  Future<String?> read(String key) async {
    try {
      return await readPersistent(key);
    } catch (_) {
      storageWarning.value = 'Cannot read secure storage. Unlock this device and restart the app.';
      return null;
    }
  }

  Future<void> delete(String key) async {
    _memoryFallback.remove(key);
    if (useMemoryOnly) return;
    try {
      await _storage.delete(key: key);
    } catch (_) {
      storageWarning.value = 'Local data could not be removed. Keep this device secure and ask the administrator to revoke access.';
      rethrow;
    }
  }

  Future<void> clearAll() async {
    _memoryFallback.clear();
    if (useMemoryOnly) return;
    try {
      await _storage.deleteAll();
      storageWarning.value = null;
    } catch (_) {
      storageWarning.value = 'Device sign-out incomplete. Keep this device secure and ask the administrator to revoke access.';
      rethrow;
    }
  }
}
