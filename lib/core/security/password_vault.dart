import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../database/marv_database.dart';
import '../models/browser_models.dart';
import '../utils/url_utils.dart';

/// Hardware-backed AES-256-GCM password vault.
///
/// The 256-bit master key lives strictly in Android Keystore / iOS Keychain
/// (`flutter_secure_storage`). Each saved login password is encrypted with a
/// unique 12-byte random nonce before being stored in SQLite (`saved_logins`).
class PasswordVault {
  PasswordVault({
    FlutterSecureStorage? storage,
    Map<String, String>? inMemoryForTest,
  })  : _storage = storage ?? const FlutterSecureStorage(),
        _memory = inMemoryForTest;

  final FlutterSecureStorage _storage;
  final Map<String, String>? _memory;
  static const String _masterKeyStorageKey = 'marv_pw_vault_master_key_v1';
  static const _uuid = Uuid();
  final _aes = AesGcm.with256bits();

  Future<SecretKey> _getOrCreateMasterKey() async {
    String? encoded;
    if (_memory != null) {
      encoded = _memory[_masterKeyStorageKey];
    } else {
      try {
        encoded = await _storage.read(key: _masterKeyStorageKey);
      } catch (_) {}
    }

    if (encoded != null && encoded.isNotEmpty) {
      final bytes = base64Decode(encoded);
      if (bytes.length == 32) {
        return SecretKey(bytes);
      }
    }

    final rng = Random.secure();
    final keyBytes = List<int>.generate(32, (_) => rng.nextInt(256));
    final b64 = base64Encode(keyBytes);
    if (_memory != null) {
      _memory[_masterKeyStorageKey] = b64;
    } else {
      await _storage.write(key: _masterKeyStorageKey, value: b64);
    }
    return SecretKey(keyBytes);
  }

  /// Encrypts and upserts a login, deduplicating by (domain, username).
  Future<SavedLoginRecord> saveLogin(
    MarvDatabase db, {
    String? id,
    required String originUrl,
    String? title,
    required String username,
    required String password,
    String notes = '',
  }) async {
    final normalizedUrl = originUrl.trim();
    final host = UrlUtils.extractHost(normalizedUrl).isNotEmpty
        ? UrlUtils.extractHost(normalizedUrl)
        : normalizedUrl.toLowerCase();
    final displayTitle = (title != null && title.trim().isNotEmpty)
        ? title.trim()
        : (UrlUtils.displayDomain(normalizedUrl).isNotEmpty
            ? UrlUtils.displayDomain(normalizedUrl)
            : host);

    final existing = id == null
        ? await db.findSavedLoginByDomainAndUser(host, username.trim())
        : null;

    final masterKey = await _getOrCreateMasterKey();
    final rng = Random.secure();
    final nonce = List<int>.generate(12, (_) => rng.nextInt(256));
    final box = await _aes.encrypt(
      utf8.encode(password),
      secretKey: masterKey,
      nonce: nonce,
    );

    final now = DateTime.now().millisecondsSinceEpoch;
    final record = SavedLoginRecord(
      id: id ?? existing?.id ?? _uuid.v4(),
      originUrl: normalizedUrl,
      domain: host,
      title: displayTitle,
      username: username.trim(),
      encryptedPassword: base64Encode(box.cipherText),
      nonce: base64Encode(nonce),
      mac: base64Encode(box.mac.bytes),
      notes: notes.trim(),
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    await db.upsertSavedLogin(record);
    return record;
  }

  Future<String> decryptPassword(SavedLoginRecord record) async {
    final masterKey = await _getOrCreateMasterKey();
    final box = SecretBox(
      base64Decode(record.encryptedPassword),
      nonce: base64Decode(record.nonce),
      mac: Mac(base64Decode(record.mac)),
    );
    final clear = await _aes.decrypt(box, secretKey: masterKey);
    return utf8.decode(clear);
  }

  Future<List<DecryptedLogin>> exportDecryptedLogins(MarvDatabase db) async {
    final records = await db.getSavedLogins();
    final result = <DecryptedLogin>[];
    for (final rec in records) {
      try {
        final pw = await decryptPassword(rec);
        result.add(
          DecryptedLogin(
            originUrl: rec.originUrl,
            domain: rec.domain,
            title: rec.title,
            username: rec.username,
            password: pw,
            notes: rec.notes,
          ),
        );
      } catch (_) {}
    }
    return result;
  }

  Future<int> importDecryptedLogins(
    MarvDatabase db,
    List<DecryptedLogin> logins,
  ) async {
    var count = 0;
    for (final login in logins) {
      if (login.originUrl.trim().isEmpty && login.domain.trim().isEmpty) {
        continue;
      }
      if (login.username.trim().isEmpty && login.password.isEmpty) {
        continue;
      }
      await saveLogin(
        db,
        originUrl: login.originUrl.isNotEmpty
            ? login.originUrl
            : 'https://${login.domain}',
        title: login.title,
        username: login.username,
        password: login.password,
        notes: login.notes,
      );
      count++;
    }
    return count;
  }
}
