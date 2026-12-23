import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Hardware-backed API key vault (Android Keystore / iOS & iPadOS Keychain).
/// Keys are NEVER written to SQLite or plain JSON backups.
class AiKeyVault {
  AiKeyVault({
    FlutterSecureStorage? storage,
    Map<String, String>? inMemoryForTest,
  })  : _storage = storage ?? const FlutterSecureStorage(),
        _memory = inMemoryForTest;

  final FlutterSecureStorage _storage;
  final Map<String, String>? _memory;

  static const String _keyPrefix = 'marv_ai_key_';

  String _storageKey(String providerId) => '$_keyPrefix$providerId';

  Future<String?> readKey(String providerId) async {
    final key = _storageKey(providerId);
    if (_memory != null) return _memory[key];
    try {
      return await _storage.read(key: key);
    } catch (_) {
      return null;
    }
  }

  Future<void> writeKey(String providerId, String apiKey) async {
    final trimmed = apiKey.trim();
    final key = _storageKey(providerId);
    if (trimmed.isEmpty) {
      await deleteKey(providerId);
      return;
    }
    if (_memory != null) {
      _memory[key] = trimmed;
      return;
    }
    await _storage.write(key: key, value: trimmed);
  }

  Future<void> deleteKey(String providerId) async {
    final key = _storageKey(providerId);
    if (_memory != null) {
      _memory.remove(key);
      return;
    }
    try {
      await _storage.delete(key: key);
    } catch (_) {}
  }

  Future<Map<String, String>> readAllKeys() async {
    if (_memory != null) {
      return {
        for (final entry in _memory.entries)
          if (entry.key.startsWith(_keyPrefix) && entry.value.trim().isNotEmpty)
            entry.key.substring(_keyPrefix.length): entry.value,
      };
    }
    try {
      final all = await _storage.readAll();
      return {
        for (final entry in all.entries)
          if (entry.key.startsWith(_keyPrefix) && entry.value.trim().isNotEmpty)
            entry.key.substring(_keyPrefix.length): entry.value,
      };
    } catch (_) {
      return const {};
    }
  }
}
