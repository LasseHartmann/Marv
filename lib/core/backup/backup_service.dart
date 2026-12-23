import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import '../database/marv_database.dart';
import '../models/browser_models.dart';

class BackupImportSummary {
  const BackupImportSummary({
    required this.spacesCount,
    required this.bookmarksCount,
    required this.readingListCount,
    required this.searchEnginesCount,
    required this.siteSettingsCount,
    required this.historyCount,
  });

  final int spacesCount;
  final int bookmarksCount;
  final int readingListCount;
  final int searchEnginesCount;
  final int siteSettingsCount;
  final int historyCount;
}

/// Versioned JSON backup (`marv_backup_v1`) with optional PBKDF2 + AES-256-GCM
/// passphrase encryption for moving Marv data across Android, iPhone, and iPad.
class BackupService {
  static const int currentFormatVersion = 1;
  static const String encryptedEnvelopeType = 'marv_encrypted_backup_v1';

  Future<String> exportJson(
    MarvDatabase db, {
    bool includeHistory = false,
    String? passphrase,
  }) async {
    final spaces = (await db.getSpaces()).where((s) => !s.isPrivate).toList();
    final bookmarks = await db.getBookmarks();
    final readingList = await db.getReadingList();
    final searchEngines = await db.getSearchEngines();
    final siteSettings = await db.getAllSiteSettings();
    final history = includeHistory ? await db.getHistory(limit: 5000) : null;

    final payload = <String, dynamic>{
      'format': 'marv_backup_v1',
      'version': currentFormatVersion,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'spaces': spaces.map((e) => e.toMap()).toList(),
      'bookmarks': bookmarks.map((e) => e.toMap()).toList(),
      'reading_list': readingList.map((e) => e.toMap()).toList(),
      'search_engines': searchEngines.map((e) => e.toMap()).toList(),
      'site_settings': siteSettings.map((e) => e.toMap()).toList(),
      if (history != null) 'history': history.map((e) => e.toMap()).toList(),
    };

    final plainJson = const JsonEncoder.withIndent('  ').convert(payload);
    if (passphrase == null || passphrase.isEmpty) {
      return plainJson;
    }

    return _encryptEnvelope(plainJson, passphrase);
  }

  bool isEncryptedPayload(String rawContent) {
    try {
      final decoded = jsonDecode(rawContent);
      return decoded is Map && decoded['type'] == encryptedEnvelopeType;
    } catch (_) {
      return false;
    }
  }

  Future<BackupImportSummary> importJson(
    MarvDatabase db,
    String rawContent, {
    bool merge = true,
    String? passphrase,
  }) async {
    String jsonText = rawContent;
    if (isEncryptedPayload(rawContent)) {
      if (passphrase == null || passphrase.isEmpty) {
        throw const FormatException('Passphrase required to decrypt backup.');
      }
      jsonText = await _decryptEnvelope(rawContent, passphrase);
    }

    final decoded = jsonDecode(jsonText);
    if (decoded is! Map<String, dynamic> ||
        decoded['format'] != 'marv_backup_v1') {
      throw const FormatException('Unrecognized Marv backup format.');
    }

    List<T> parseList<T>(
      String key,
      T Function(Map<String, Object?>) fromMap,
    ) {
      final list = decoded[key];
      if (list is! List) return const [];
      return list
          .whereType<Map>()
          .map((e) => fromMap(Map<String, Object?>.from(e)))
          .toList();
    }

    final spaces = parseList('spaces', BrowserSpace.fromMap);
    final bookmarks = parseList('bookmarks', BookmarkItem.fromMap);
    final readingList = parseList('reading_list', ReadingListItem.fromMap);
    final searchEngines =
        parseList('search_engines', SearchEngineConfig.fromMap);
    final siteSettings = parseList('site_settings', SiteSettings.fromMap);
    final hasHistory = decoded.containsKey('history');
    final history =
        hasHistory ? parseList('history', HistoryEntry.fromMap) : null;

    await db.replaceAllFromBackup(
      spaces: spaces,
      bookmarks: bookmarks,
      readingList: readingList,
      searchEngines: searchEngines,
      siteSettings: siteSettings,
      history: history,
      merge: merge,
    );

    return BackupImportSummary(
      spacesCount: spaces.length,
      bookmarksCount: bookmarks.length,
      readingListCount: readingList.length,
      searchEnginesCount: searchEngines.length,
      siteSettingsCount: siteSettings.length,
      historyCount: history?.length ?? 0,
    );
  }

  Future<String> _encryptEnvelope(String plaintext, String passphrase) async {
    final rng = Random.secure();
    final salt = List<int>.generate(16, (_) => rng.nextInt(256));
    final nonce = List<int>.generate(12, (_) => rng.nextInt(256));

    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 100000,
      bits: 256,
    );
    final secretKey = await pbkdf2.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );

    final aes = AesGcm.with256bits();
    final secretBox = await aes.encrypt(
      utf8.encode(plaintext),
      secretKey: secretKey,
      nonce: nonce,
    );

    return const JsonEncoder.withIndent('  ').convert({
      'type': encryptedEnvelopeType,
      'kdf': 'pbkdf2-hmac-sha256',
      'iterations': 100000,
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'mac': base64Encode(secretBox.mac.bytes),
      'ciphertext': base64Encode(secretBox.cipherText),
    });
  }

  Future<String> _decryptEnvelope(String envelopeRaw, String passphrase) async {
    final map = jsonDecode(envelopeRaw) as Map<String, dynamic>;
    final salt = base64Decode(map['salt'] as String);
    final nonce = base64Decode(map['nonce'] as String);
    final macBytes = base64Decode(map['mac'] as String);
    final cipherText = base64Decode(map['ciphertext'] as String);
    final iterations = map['iterations'] as int? ?? 100000;

    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    final secretKey = await pbkdf2.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );

    final aes = AesGcm.with256bits();
    final secretBox = SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes));
    try {
      final clear = await aes.decrypt(secretBox, secretKey: secretKey);
      return utf8.decode(clear);
    } catch (_) {
      throw const FormatException(
        'Decryption failed — check your passphrase and try again.',
      );
    }
  }
}
