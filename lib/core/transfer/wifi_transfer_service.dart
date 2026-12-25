import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';

import '../../ai/models/ai_models.dart';
import '../../ai/storage/ai_key_vault.dart';
import '../database/marv_database.dart';
import '../models/browser_models.dart';
import '../security/password_vault.dart';

// ---------------------------------------------------------------------------
// 1. Direct Offline Marvin API Key QR Codec (`marv-key://v1?d=...`)
// ---------------------------------------------------------------------------

class QrSharedApiKeyEntry {
  const QrSharedApiKeyEntry({
    required this.providerId,
    required this.name,
    required this.type,
    required this.baseUrl,
    required this.chatModel,
    required this.visionModel,
    required this.apiKey,
  });

  final String providerId;
  final String name;
  final AiProviderType type;
  final String baseUrl;
  final String chatModel;
  final String visionModel;
  final String apiKey;

  Map<String, dynamic> toCompactJson() => {
        'id': providerId,
        'n': name,
        'k': type.name,
        'u': baseUrl,
        'cm': chatModel,
        'vm': visionModel,
        'ak': apiKey,
      };

  factory QrSharedApiKeyEntry.fromCompactJson(Map<String, dynamic> m) =>
      QrSharedApiKeyEntry(
        providerId: m['id'] as String? ?? 'provider-gemini',
        name: m['n'] as String? ?? 'AI Provider',
        type: AiProviderType.values.firstWhere(
          (e) => e.name == (m['k'] as String? ?? 'gemini'),
          orElse: () => AiProviderType.gemini,
        ),
        baseUrl: m['u'] as String? ?? '',
        chatModel: m['cm'] as String? ?? '',
        visionModel: m['vm'] as String? ?? '',
        apiKey: m['ak'] as String? ?? '',
      );
}

class QrKeySharePayload {
  const QrKeySharePayload({
    required this.entries,
    required this.activeProviderId,
  });

  final List<QrSharedApiKeyEntry> entries;
  final String activeProviderId;
}

// ---------------------------------------------------------------------------
// 2. QR-Paired Encrypted Local Wi-Fi Transfer (`marv-sync://v1?...`)
// ---------------------------------------------------------------------------

class TransferSelection {
  const TransferSelection({
    this.includeTabGroupsAndTabs = true,
    this.includeBookmarksAndReadingList = true,
    this.includeHistory = true,
    this.includeSearchAndSettings = true,
    this.includeAiKeysAndSkills = true,
    this.includePasswords = true,
  });

  final bool includeTabGroupsAndTabs;
  final bool includeBookmarksAndReadingList;
  final bool includeHistory;
  final bool includeSearchAndSettings;
  final bool includeAiKeysAndSkills;
  final bool includePasswords;

  bool get hasAnySelected =>
      includeTabGroupsAndTabs ||
      includeBookmarksAndReadingList ||
      includeHistory ||
      includeSearchAndSettings ||
      includeAiKeysAndSkills ||
      includePasswords;

  TransferSelection copyWith({
    bool? includeTabGroupsAndTabs,
    bool? includeBookmarksAndReadingList,
    bool? includeHistory,
    bool? includeSearchAndSettings,
    bool? includeAiKeysAndSkills,
    bool? includePasswords,
  }) {
    return TransferSelection(
      includeTabGroupsAndTabs:
          includeTabGroupsAndTabs ?? this.includeTabGroupsAndTabs,
      includeBookmarksAndReadingList:
          includeBookmarksAndReadingList ?? this.includeBookmarksAndReadingList,
      includeHistory: includeHistory ?? this.includeHistory,
      includeSearchAndSettings:
          includeSearchAndSettings ?? this.includeSearchAndSettings,
      includeAiKeysAndSkills:
          includeAiKeysAndSkills ?? this.includeAiKeysAndSkills,
      includePasswords: includePasswords ?? this.includePasswords,
    );
  }
}

class MarvTransferBundle {
  const MarvTransferBundle({
    this.spaces = const [],
    this.tabs = const [],
    this.bookmarks = const [],
    this.readingList = const [],
    this.history = const [],
    this.searchEngines = const [],
    this.siteSettings = const [],
    this.aiProviders = const [],
    this.aiApiKeys = const {},
    this.aiSettings,
    this.aiSkills = const [],
    this.aiMemories = const [],
    this.logins = const [],
  });

  final List<BrowserSpace> spaces;
  final List<BrowserTab> tabs;
  final List<BookmarkItem> bookmarks;
  final List<ReadingListItem> readingList;
  final List<HistoryEntry> history;
  final List<SearchEngineConfig> searchEngines;
  final List<SiteSettings> siteSettings;
  final List<AiProviderConfig> aiProviders;
  final Map<String, String> aiApiKeys;
  final AiSettings? aiSettings;
  final List<AiSkill> aiSkills;
  final List<AiMemoryNote> aiMemories;
  final List<DecryptedLogin> logins;

  List<String> summaryLines() {
    final lines = <String>[];
    if (spaces.isNotEmpty || tabs.isNotEmpty) {
      lines.add('${spaces.length} Tab Groups & ${tabs.length} Open Tabs');
    }
    if (bookmarks.isNotEmpty) {
      lines.add('${bookmarks.length} Bookmarks & Folders');
    }
    if (readingList.isNotEmpty) {
      lines.add('${readingList.length} Reading List items');
    }
    if (history.isNotEmpty) {
      lines.add('${history.length} History entries');
    }
    if (searchEngines.isNotEmpty || siteSettings.isNotEmpty) {
      lines.add(
        '${searchEngines.length} Search Engines & ${siteSettings.length} Site Settings',
      );
    }
    if (aiApiKeys.isNotEmpty || aiSkills.isNotEmpty || aiMemories.isNotEmpty) {
      lines.add(
        'Marvin AI (${aiApiKeys.length} API keys, ${aiSkills.length} skills, ${aiMemories.length} memory notes)',
      );
    }
    if (logins.isNotEmpty) {
      lines.add('${logins.length} Saved Passwords (re-encrypted locally)');
    }
    return lines;
  }
}

class WifiPairingInfo {
  const WifiPairingInfo({
    required this.candidateIps,
    required this.port,
    required this.token,
    required this.keyBytes,
  });

  final List<String> candidateIps;
  final int port;
  final String token;
  final Uint8List keyBytes;
}

enum WifiSenderStatus { waiting, transferring, completed, expired, closed }

enum WifiWatchReceiverStatus { waiting, receiving, completed, expired, closed }

class WifiWatchReceiveSession {
  WifiWatchReceiveSession._({
    required this._server,
    required this.pairingUri,
    required this.candidateIps,
    required this.port,
  });

  final HttpServer _server;
  final String pairingUri;
  final List<String> candidateIps;
  final int port;

  final StreamController<WifiWatchReceiverStatus> _statusCtrl =
      StreamController<WifiWatchReceiverStatus>.broadcast();
  WifiWatchReceiverStatus _status = WifiWatchReceiverStatus.waiting;
  List<String> _summaryLines = const [];
  Timer? _expiryTimer;
  bool _closed = false;

  WifiWatchReceiverStatus get status => _status;
  List<String> get summaryLines => _summaryLines;
  Stream<WifiWatchReceiverStatus> get statusStream => _statusCtrl.stream;

  void _setStatus(WifiWatchReceiverStatus next) {
    if (_closed &&
        next != WifiWatchReceiverStatus.closed &&
        next != WifiWatchReceiverStatus.completed) {
      return;
    }
    _status = next;
    if (!_statusCtrl.isClosed) {
      _statusCtrl.add(next);
    }
  }

  Future<void> close({
    WifiWatchReceiverStatus finalStatus = WifiWatchReceiverStatus.closed,
    List<String>? summaryLines,
  }) async {
    if (_closed) return;
    _closed = true;
    if (summaryLines != null) _summaryLines = summaryLines;
    _expiryTimer?.cancel();
    _setStatus(finalStatus);
    try {
      await _server.close(force: true);
    } catch (_) {}
    await _statusCtrl.close();
  }
}

class WifiTransferSenderSession {
  WifiTransferSenderSession._({
    required this._server,
    required this.pairingUri,
    required this.candidateIps,
    required this.port,
    required this.summaryLines,
    required this.payloadBytes,
  });

  final HttpServer _server;
  final String pairingUri;
  final List<String> candidateIps;
  final int port;
  final List<String> summaryLines;
  final int payloadBytes;

  final StreamController<WifiSenderStatus> _statusCtrl =
      StreamController<WifiSenderStatus>.broadcast();
  WifiSenderStatus _status = WifiSenderStatus.waiting;
  Timer? _expiryTimer;
  bool _closed = false;

  WifiSenderStatus get status => _status;
  Stream<WifiSenderStatus> get statusStream => _statusCtrl.stream;

  void _setStatus(WifiSenderStatus next) {
    if (_closed && next != WifiSenderStatus.closed && next != WifiSenderStatus.completed) {
      return;
    }
    _status = next;
    if (!_statusCtrl.isClosed) {
      _statusCtrl.add(next);
    }
  }

  Future<void> close({WifiSenderStatus finalStatus = WifiSenderStatus.closed}) async {
    if (_closed) return;
    _closed = true;
    _expiryTimer?.cancel();
    _setStatus(finalStatus);
    try {
      await _server.close(force: true);
    } catch (_) {}
    await _statusCtrl.close();
  }
}

class ReceivedWifiTransfer {
  const ReceivedWifiTransfer({
    required this.bundle,
    required this.matchedIp,
    required this.pairing,
  });

  final MarvTransferBundle bundle;
  final String matchedIp;
  final WifiPairingInfo pairing;
}

/// Handles:
/// 1. Direct offline QR code sharing for Marvin API keys (`marv-key://v1`).
/// 2. QR-paired end-to-end encrypted (AES-256-GCM) local Wi-Fi transfer of ALL
///    Marv data (`marv-sync://v1`) with zero cloud servers.
class WifiTransferService {
  WifiTransferService({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 6),
                receiveTimeout: const Duration(seconds: 25),
              ),
            );

  final Dio _dio;
  final _aes = AesGcm.with256bits();

  static const String keySchemePrefix = 'marv-key://v1';
  static const String syncSchemePrefix = 'marv-sync://v1';
  static const String watchReceiveSchemePrefix = 'marv-watch-recv://v1';

  // ---- Direct Offline Marvin API Key QR ----

  String encodeApiKeyQr({
    required List<QrSharedApiKeyEntry> entries,
    required String activeProviderId,
  }) {
    final map = <String, dynamic>{
      'v': 1,
      'a': activeProviderId,
      'p': entries.map((e) => e.toCompactJson()).toList(),
    };
    final compressed = gzip.encode(utf8.encode(jsonEncode(map)));
    final encoded = base64UrlEncode(compressed).replaceAll('=', '');
    return '$keySchemePrefix?d=$encoded';
  }

  QrKeySharePayload? decodeApiKeyQr(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith(keySchemePrefix)) return null;
    final uri = Uri.tryParse(trimmed);
    final d = uri?.queryParameters['d'];
    if (d == null || d.isEmpty) return null;

    try {
      final padded = base64Url.normalize(d);
      final jsonText = utf8.decode(gzip.decode(base64Url.decode(padded)));
      final map = jsonDecode(jsonText);
      if (map is! Map<String, dynamic>) return null;
      final list = (map['p'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => QrSharedApiKeyEntry.fromCompactJson(
              Map<String, dynamic>.from(e)))
          .where((e) => e.apiKey.trim().isNotEmpty)
          .toList();
      if (list.isEmpty) return null;
      return QrKeySharePayload(
        entries: list,
        activeProviderId:
            (map['a'] as String?) ?? list.first.providerId,
      );
    } catch (_) {
      return null;
    }
  }

  Future<int> importApiKeyPayload({
    required MarvDatabase db,
    required AiKeyVault keyVault,
    required QrKeySharePayload payload,
  }) async {
    final existingConfigs = await db.getAiProviderConfigs();
    final byId = {for (final c in existingConfigs) c.id: c};
    var count = 0;

    final now = DateTime.now().millisecondsSinceEpoch;
    for (final entry in payload.entries) {
      await keyVault.writeKey(entry.providerId, entry.apiKey);
      final current = byId[entry.providerId];
      final updated = (current ??
              AiProviderConfig(
                id: entry.providerId,
                type: entry.type,
                name: entry.name,
                baseUrl: entry.baseUrl,
                chatModel: entry.chatModel,
                visionModel: entry.visionModel,
                enabled: true,
                updatedAt: now,
              ))
          .copyWith(
        baseUrl: entry.baseUrl.isNotEmpty ? entry.baseUrl : null,
        chatModel: entry.chatModel.isNotEmpty ? entry.chatModel : null,
        visionModel: entry.visionModel.isNotEmpty ? entry.visionModel : null,
        enabled: true,
        updatedAt: now,
      );
      await db.upsertAiProviderConfig(updated);
      count++;
    }

    if (count > 0) {
      final settings = await db.getAiSettings();
      await db.saveAiSettings(
        settings.copyWith(activeProviderId: payload.activeProviderId),
      );
    }
    return count;
  }

  // ---- QR-Paired Encrypted Local Wi-Fi Transfer ----

  Future<MarvTransferBundle> buildBundle({
    required MarvDatabase db,
    required AiKeyVault keyVault,
    required PasswordVault passwordVault,
    required TransferSelection selection,
  }) async {
    final spaces = selection.includeTabGroupsAndTabs
        ? (await db.getSpaces()).where((s) => !s.isPrivate).toList()
        : const <BrowserSpace>[];
    final tabs = selection.includeTabGroupsAndTabs
        ? (await db.getPersistedTabs(includeArchived: false))
            .where((t) => !t.isPrivate)
            .toList()
        : const <BrowserTab>[];
    final bookmarks = selection.includeBookmarksAndReadingList
        ? await db.getBookmarks()
        : const <BookmarkItem>[];
    final readingList = selection.includeBookmarksAndReadingList
        ? await db.getReadingList()
        : const <ReadingListItem>[];
    final history = selection.includeHistory
        ? await db.getHistory(limit: 5000)
        : const <HistoryEntry>[];
    final searchEngines = selection.includeSearchAndSettings
        ? await db.getSearchEngines()
        : const <SearchEngineConfig>[];
    final siteSettings = selection.includeSearchAndSettings
        ? await db.getAllSiteSettings()
        : const <SiteSettings>[];

    final aiProviders = selection.includeAiKeysAndSkills
        ? await db.getAiProviderConfigs()
        : const <AiProviderConfig>[];
    final aiApiKeys = selection.includeAiKeysAndSkills
        ? await keyVault.readAllKeys()
        : const <String, String>{};
    final aiSettings =
        selection.includeAiKeysAndSkills ? await db.getAiSettings() : null;
    final aiSkills = selection.includeAiKeysAndSkills
        ? (await db.getAiSkills()).where((s) => !s.isBuiltIn).toList()
        : const <AiSkill>[];
    final aiMemories = selection.includeAiKeysAndSkills
        ? await db.getAiMemoryNotes()
        : const <AiMemoryNote>[];

    final logins = selection.includePasswords
        ? await passwordVault.exportDecryptedLogins(db)
        : const <DecryptedLogin>[];

    return MarvTransferBundle(
      spaces: spaces,
      tabs: tabs,
      bookmarks: bookmarks,
      readingList: readingList,
      history: history,
      searchEngines: searchEngines,
      siteSettings: siteSettings,
      aiProviders: aiProviders,
      aiApiKeys: aiApiKeys,
      aiSettings: aiSettings,
      aiSkills: aiSkills,
      aiMemories: aiMemories,
      logins: logins,
    );
  }

  /// Encrypts [bundle] with a one-time ephemeral AES-256-GCM key, starts an
  /// ephemeral local HTTP server, and returns a live [WifiTransferSenderSession]
  /// containing the QR pairing URI (`marv-sync://v1?...`).
  Future<WifiTransferSenderSession> startSenderSession({
    required MarvTransferBundle bundle,
    List<String>? overrideIps,
    Duration ttl = const Duration(minutes: 5),
  }) async {
    final ips = overrideIps ?? await discoverLanIps();
    if (ips.isEmpty) {
      throw const SocketException(
        'No Wi-Fi / local network address found. Connect both devices to the same Wi-Fi network.',
      );
    }

    final rng = Random.secure();
    final keyBytes = Uint8List.fromList(
      List<int>.generate(32, (_) => rng.nextInt(256)),
    );
    final nonce = Uint8List.fromList(
      List<int>.generate(12, (_) => rng.nextInt(256)),
    );
    final tokenBytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final token = base64UrlEncode(tokenBytes).replaceAll('=', '');

    final plainJson = jsonEncode(_serializeBundle(bundle));
    final compressed = gzip.encode(utf8.encode(plainJson));
    final box = await _aes.encrypt(
      compressed,
      secretKey: SecretKey(keyBytes),
      nonce: nonce,
    );

    // Binary wire format: [12-byte nonce][16-byte MAC][ciphertext]
    final wireBytes = BytesBuilder(copy: false)
      ..add(nonce)
      ..add(box.mac.bytes)
      ..add(box.cipherText);
    final encryptedPayload = wireBytes.toBytes();

    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    final port = server.port;
    final keyB64 = base64UrlEncode(keyBytes).replaceAll('=', '');
    final primaryIp = ips.first;
    final altIps = ips.skip(1).take(2).join(',');
    final pairingUri = Uri(
      scheme: 'marv-sync',
      host: 'v1',
      queryParameters: {
        'ip': primaryIp,
        if (altIps.isNotEmpty) 'ips': altIps,
        'port': '$port',
        't': token,
        'k': keyB64,
      },
    ).toString();

    final session = WifiTransferSenderSession._(
      server: server,
      pairingUri: pairingUri,
      candidateIps: ips,
      port: port,
      summaryLines: bundle.summaryLines(),
      payloadBytes: encryptedPayload.length,
    );

    session._expiryTimer = Timer(ttl, () {
      session.close(finalStatus: WifiSenderStatus.expired);
    });

    server.listen((HttpRequest req) async {
      final providedToken = req.uri.queryParameters['t'] ?? '';
      if (!_constantTimeEquals(providedToken, token)) {
        req.response
          ..statusCode = HttpStatus.forbidden
          ..write('Invalid pairing token');
        await req.response.close();
        return;
      }

      if (req.method == 'GET' && req.uri.path == '/transfer') {
        session._setStatus(WifiSenderStatus.transferring);
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.binary
          ..headers.contentLength = encryptedPayload.length
          ..add(encryptedPayload);
        await req.response.close();
        return;
      }

      if (req.method == 'POST' && req.uri.path == '/ack') {
        req.response
          ..statusCode = HttpStatus.ok
          ..write('OK');
        await req.response.close();
        await session.close(finalStatus: WifiSenderStatus.completed);
        return;
      }

      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    });

    return session;
  }

  WifiPairingInfo? parsePairingUri(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith(syncSchemePrefix)) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;

    final primaryIp = uri.queryParameters['ip']?.trim() ?? '';
    final extraIps = (uri.queryParameters['ips'] ?? '')
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final port = int.tryParse(uri.queryParameters['port'] ?? '') ?? 0;
    final token = uri.queryParameters['t']?.trim() ?? '';
    final keyB64 = uri.queryParameters['k']?.trim() ?? '';

    if (primaryIp.isEmpty || port <= 0 || token.isEmpty || keyB64.isEmpty) {
      return null;
    }

    try {
      final keyBytes = base64Url.decode(base64Url.normalize(keyB64));
      if (keyBytes.length != 32) return null;
      return WifiPairingInfo(
        candidateIps: [primaryIp, ...extraIps],
        port: port,
        token: token,
        keyBytes: Uint8List.fromList(keyBytes),
      );
    } catch (_) {
      return null;
    }
  }

  /// Connects to the paired sender over local Wi-Fi, downloads the encrypted
  /// ciphertext, verifies its AES-256-GCM MAC tag, and decrypts the bundle.
  Future<ReceivedWifiTransfer> fetchAndDecryptFromPairingUri(String raw) async {
    final pairing = parsePairingUri(raw);
    if (pairing == null) {
      throw const FormatException('Invalid Marv Wi-Fi pairing QR code.');
    }

    Uint8List? wireBytes;
    String? matchedIp;
    Object? lastError;

    for (final ip in pairing.candidateIps) {
      try {
        final resp = await _dio.get<List<int>>(
          'http://$ip:${pairing.port}/transfer',
          queryParameters: {'t': pairing.token},
          options: Options(responseType: ResponseType.bytes),
        );
        if (resp.statusCode == 200 && resp.data != null) {
          wireBytes = Uint8List.fromList(resp.data!);
          matchedIp = ip;
          break;
        }
      } catch (e) {
        lastError = e;
      }
    }

    if (wireBytes == null || matchedIp == null) {
      throw SocketException(
        'Could not reach sender on Wi-Fi (${pairing.candidateIps.join(', ')}). '
        'Make sure both devices are on the same Wi-Fi network. ($lastError)',
      );
    }

    if (wireBytes.length < 29) {
      throw const FormatException('Corrupted encrypted transfer payload.');
    }

    final nonce = wireBytes.sublist(0, 12);
    final mac = Mac(wireBytes.sublist(12, 28));
    final cipherText = wireBytes.sublist(28);

    final clearCompressed = await _aes.decrypt(
      SecretBox(cipherText, nonce: nonce, mac: mac),
      secretKey: SecretKey(pairing.keyBytes),
    );
    final jsonText = utf8.decode(gzip.decode(clearCompressed));
    final decoded = jsonDecode(jsonText);
    if (decoded is! Map<String, dynamic> ||
        decoded['format'] != 'marv_wifi_transfer_v1') {
      throw const FormatException('Unrecognized Marv transfer format.');
    }

    return ReceivedWifiTransfer(
      bundle: _deserializeBundle(decoded),
      matchedIp: matchedIp,
      pairing: pairing,
    );
  }

  /// Parses a Phone-to-Watch reverse-QR pairing URI (`marv-watch-recv://v1`).
  WifiPairingInfo? parseWatchReceiveUri(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith(watchReceiveSchemePrefix)) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;

    final primaryIp = uri.queryParameters['ip']?.trim() ?? '';
    final extraIps = (uri.queryParameters['ips'] ?? '')
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final port = int.tryParse(uri.queryParameters['port'] ?? '') ?? 0;
    final token = uri.queryParameters['t']?.trim() ?? '';
    final keyB64 = uri.queryParameters['k']?.trim() ?? '';

    if (primaryIp.isEmpty || port <= 0 || token.isEmpty || keyB64.isEmpty) {
      return null;
    }

    try {
      final keyBytes = base64Url.decode(base64Url.normalize(keyB64));
      if (keyBytes.length != 32) return null;
      return WifiPairingInfo(
        candidateIps: [primaryIp, ...extraIps],
        port: port,
        token: token,
        keyBytes: Uint8List.fromList(keyBytes),
      );
    } catch (_) {
      return null;
    }
  }

  /// Starts a one-time encrypted HTTP receiver on Wear OS so Phone Marv can
  /// scan the Watch's QR code (`marv-watch-recv://v1`) and push AI keys,
  /// Marvin Mode, bookmarks, reading list, and search engines over local Wi-Fi.
  Future<WifiWatchReceiveSession> startWatchReceiveSession({
    required MarvDatabase db,
    required AiKeyVault keyVault,
    required PasswordVault passwordVault,
    List<String>? overrideIps,
    Duration ttl = const Duration(minutes: 5),
  }) async {
    final ips = overrideIps ?? await discoverLanIps();
    if (ips.isEmpty) {
      throw const SocketException(
        'Watch is not on Wi-Fi. Connect your Pixel Watch to the same Wi-Fi network as your phone.',
      );
    }

    final rng = Random.secure();
    final keyBytes = Uint8List.fromList(
      List<int>.generate(32, (_) => rng.nextInt(256)),
    );
    final tokenBytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final token = base64UrlEncode(tokenBytes).replaceAll('=', '');

    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    final port = server.port;
    final keyB64 = base64UrlEncode(keyBytes).replaceAll('=', '');
    final primaryIp = ips.first;
    final altIps = ips.skip(1).take(2).join(',');

    final pairingUri = Uri(
      scheme: 'marv-watch-recv',
      host: 'v1',
      queryParameters: {
        'ip': primaryIp,
        if (altIps.isNotEmpty) 'ips': altIps,
        'port': '$port',
        't': token,
        'k': keyB64,
      },
    ).toString();

    final session = WifiWatchReceiveSession._(
      server: server,
      pairingUri: pairingUri,
      candidateIps: ips,
      port: port,
    );

    session._expiryTimer = Timer(ttl, () {
      session.close(finalStatus: WifiWatchReceiverStatus.expired);
    });

    server.listen((HttpRequest req) async {
      final providedToken = req.uri.queryParameters['t'] ?? '';
      if (!_constantTimeEquals(providedToken, token)) {
        req.response
          ..statusCode = HttpStatus.forbidden
          ..write('Invalid pairing token');
        await req.response.close();
        return;
      }

      if (req.method == 'POST' && req.uri.path == '/push') {
        session._setStatus(WifiWatchReceiverStatus.receiving);
        try {
          final builder = BytesBuilder(copy: false);
          await for (final chunk in req) {
            builder.add(chunk);
            if (builder.length > 12 * 1024 * 1024) {
              throw const FormatException('Payload too large');
            }
          }
          final wireBytes = builder.toBytes();
          if (wireBytes.length < 29) {
            throw const FormatException('Corrupted encrypted payload');
          }

          final nonce = wireBytes.sublist(0, 12);
          final mac = Mac(wireBytes.sublist(12, 28));
          final cipherText = wireBytes.sublist(28);

          final clearCompressed = await _aes.decrypt(
            SecretBox(cipherText, nonce: nonce, mac: mac),
            secretKey: SecretKey(keyBytes),
          );
          final jsonText = utf8.decode(gzip.decode(clearCompressed));
          final decoded = jsonDecode(jsonText);
          if (decoded is! Map<String, dynamic> ||
              decoded['format'] != 'marv_wifi_transfer_v1') {
            throw const FormatException('Unrecognized Marv transfer format.');
          }

          final bundle = _deserializeBundle(decoded);
          await _applyBundleLocally(
            db: db,
            keyVault: keyVault,
            passwordVault: passwordVault,
            bundle: bundle,
          );

          final summary = bundle.summaryLines();
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'ok': true, 'summary': summary}));
          await req.response.close();
          await session.close(
            finalStatus: WifiWatchReceiverStatus.completed,
            summaryLines: summary,
          );
        } catch (e) {
          req.response
            ..statusCode = HttpStatus.badRequest
            ..write('Sync failed: $e');
          await req.response.close();
          session._setStatus(WifiWatchReceiverStatus.waiting);
        }
        return;
      }

      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    });

    return session;
  }

  /// Called by Phone Marv after scanning a Watch's `marv-watch-recv://v1` QR:
  /// encrypts [bundle] with the Watch's ephemeral AES-256-GCM key and pushes
  /// it directly over local Wi-Fi.
  Future<List<String>> pushBundleToWatchUri({
    required String rawWatchUri,
    required MarvTransferBundle bundle,
  }) async {
    final pairing = parseWatchReceiveUri(rawWatchUri);
    if (pairing == null) {
      throw const FormatException('Invalid Watch sync QR code.');
    }

    final rng = Random.secure();
    final nonce = Uint8List.fromList(
      List<int>.generate(12, (_) => rng.nextInt(256)),
    );
    final plainJson = jsonEncode(_serializeBundle(bundle));
    final compressed = gzip.encode(utf8.encode(plainJson));
    final box = await _aes.encrypt(
      compressed,
      secretKey: SecretKey(pairing.keyBytes),
      nonce: nonce,
    );

    final wireBytes = BytesBuilder(copy: false)
      ..add(nonce)
      ..add(box.mac.bytes)
      ..add(box.cipherText);
    final payload = wireBytes.toBytes();

    Object? lastError;
    for (final ip in pairing.candidateIps) {
      try {
        final resp = await _dio.post<dynamic>(
          'http://$ip:${pairing.port}/push',
          queryParameters: {'t': pairing.token},
          data: Stream.fromIterable([payload]),
          options: Options(
            headers: {
              HttpHeaders.contentTypeHeader: ContentType.binary.mimeType,
              HttpHeaders.contentLengthHeader: payload.length,
            },
          ),
        );
        if (resp.statusCode == 200) {
          return bundle.summaryLines();
        }
      } catch (e) {
        lastError = e;
      }
    }

    throw SocketException(
      'Could not reach Watch on Wi-Fi (${pairing.candidateIps.join(', ')}). '
      'Make sure your phone and Pixel Watch are on the same Wi-Fi network. ($lastError)',
    );
  }

  /// Merges the received [transfer] bundle into SQLite, OS Keystore/Keychain,
  /// and PasswordVault, then notifies the sender so it shuts down cleanly.
  Future<void> applyReceivedTransfer({
    required MarvDatabase db,
    required AiKeyVault keyVault,
    required PasswordVault passwordVault,
    required ReceivedWifiTransfer transfer,
  }) async {
    await _applyBundleLocally(
      db: db,
      keyVault: keyVault,
      passwordVault: passwordVault,
      bundle: transfer.bundle,
    );

    // Best-effort completion ack to sender so it shows "Transfer Complete"
    try {
      await _dio.post<void>(
        'http://${transfer.matchedIp}:${transfer.pairing.port}/ack',
        queryParameters: {'t': transfer.pairing.token},
      );
    } catch (_) {}
  }

  Future<void> _applyBundleLocally({
    required MarvDatabase db,
    required AiKeyVault keyVault,
    required PasswordVault passwordVault,
    required MarvTransferBundle bundle,
  }) async {
    final b = bundle;

    if (b.spaces.isNotEmpty ||
        b.bookmarks.isNotEmpty ||
        b.readingList.isNotEmpty ||
        b.searchEngines.isNotEmpty ||
        b.siteSettings.isNotEmpty ||
        b.history.isNotEmpty) {
      await db.replaceAllFromBackup(
        spaces: b.spaces,
        bookmarks: b.bookmarks,
        readingList: b.readingList,
        searchEngines: b.searchEngines,
        siteSettings: b.siteSettings,
        history: b.history.isNotEmpty ? b.history : null,
        merge: true,
      );
    }

    if (b.tabs.isNotEmpty) {
      await db.upsertTabsBatch(b.tabs);
    }

    for (final cfg in b.aiProviders) {
      await db.upsertAiProviderConfig(cfg);
    }
    for (final entry in b.aiApiKeys.entries) {
      await keyVault.writeKey(entry.key, entry.value);
    }
    if (b.aiSettings != null) {
      await db.saveAiSettings(b.aiSettings!);
    }
    for (final skill in b.aiSkills) {
      await db.upsertAiSkill(skill);
    }
    for (final mem in b.aiMemories) {
      await db.upsertAiMemoryNote(mem);
    }

    if (b.logins.isNotEmpty) {
      await passwordVault.importDecryptedLogins(db, b.logins);
    }
  }

  /// Discovers local LAN IPv4 addresses, prioritizing Wi-Fi interfaces and
  /// RFC-1918 private LAN subnets (`192.168.x.x`, `10.x.x.x`, `172.16-31.x.x`).
  Future<List<String>> discoverLanIps() async {
    final scored = <({String ip, int score})>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        var ifaceBonus = 0;
        if (name.startsWith('wlan') ||
            name == 'en0' ||
            name.contains('wi-fi') ||
            name.contains('wifi')) {
          ifaceBonus = 100;
        } else if (name.startsWith('eth') || name.startsWith('en')) {
          ifaceBonus = 50;
        } else if (name.contains('tun') ||
            name.contains('rmnet') ||
            name.contains('pdp_ip') ||
            name.contains('veth') ||
            name.contains('docker')) {
          ifaceBonus = -50;
        }

        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (addr.isLoopback || ip.startsWith('169.254.')) continue;
          var score = ifaceBonus;
          if (ip.startsWith('192.168.')) {
            score += 40;
          } else if (ip.startsWith('10.')) {
            score += 30;
          } else if (_isRfc1918_172(ip)) {
            score += 25;
          }
          scored.add((ip: ip, score: score));
        }
      }
    } catch (_) {}

    scored.sort((a, b) => b.score.compareTo(a.score));
    final unique = <String>[];
    for (final s in scored) {
      if (!unique.contains(s.ip)) unique.add(s.ip);
    }
    return unique;
  }

  static bool _isRfc1918_172(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4 || parts[0] != '172') return false;
    final second = int.tryParse(parts[1]) ?? -1;
    return second >= 16 && second <= 31;
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  static Map<String, dynamic> _serializeBundle(MarvTransferBundle b) => {
        'format': 'marv_wifi_transfer_v1',
        'version': 1,
        'exported_at': DateTime.now().toUtc().toIso8601String(),
        'spaces': b.spaces.map((e) => e.toMap()).toList(),
        'tabs': b.tabs.map((e) => e.toDbMap()).toList(),
        'bookmarks': b.bookmarks.map((e) => e.toMap()).toList(),
        'reading_list': b.readingList.map((e) => e.toMap()).toList(),
        'history': b.history.map((e) => e.toMap()).toList(),
        'search_engines': b.searchEngines.map((e) => e.toMap()).toList(),
        'site_settings': b.siteSettings.map((e) => e.toMap()).toList(),
        'ai_providers': b.aiProviders.map((e) => e.toMap()).toList(),
        'ai_api_keys': b.aiApiKeys,
        if (b.aiSettings != null)
          'ai_settings': {
            'active_provider_id': b.aiSettings!.activeProviderId,
            'split_models': b.aiSettings!.splitModelsEnabled,
            'allow_private': b.aiSettings!.allowInPrivateSpace,
            'max_agent_steps': b.aiSettings!.maxAgentSteps,
            'custom_instructions': b.aiSettings!.customInstructions,
            'marvin_mode': b.aiSettings!.marvinMode,
          },
        'ai_skills': b.aiSkills.map((e) => e.toMap()).toList(),
        'ai_memories': b.aiMemories.map((e) => e.toMap()).toList(),
        'logins': b.logins.map((e) => e.toJson()).toList(),
      };

  static MarvTransferBundle _deserializeBundle(Map<String, dynamic> m) {
    List<T> parseList<T>(String key, T Function(Map<String, Object?>) fromMap) {
      final raw = m[key];
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => fromMap(Map<String, Object?>.from(e)))
          .toList();
    }

    final aiKeysRaw = m['ai_api_keys'];
    final aiApiKeys = aiKeysRaw is Map
        ? {
            for (final e in aiKeysRaw.entries)
              if (e.value != null && e.value.toString().trim().isNotEmpty)
                e.key.toString(): e.value.toString(),
          }
        : const <String, String>{};

    AiSettings? aiSettings;
    if (m['ai_settings'] is Map) {
      final s = m['ai_settings'] as Map;
      aiSettings = AiSettings(
        activeProviderId:
            s['active_provider_id'] as String? ?? 'provider-gemini',
        splitModelsEnabled: s['split_models'] == true,
        allowInPrivateSpace: s['allow_private'] == true,
        maxAgentSteps: (s['max_agent_steps'] as num?)?.toInt() ?? 15,
        customInstructions: s['custom_instructions'] as String? ?? '',
        marvinMode: s['marvin_mode'] == true,
      );
    }

    final loginsRaw = m['logins'];
    final logins = loginsRaw is List
        ? loginsRaw
            .whereType<Map>()
            .map((e) => DecryptedLogin.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : const <DecryptedLogin>[];

    return MarvTransferBundle(
      spaces: parseList('spaces', BrowserSpace.fromMap),
      tabs: parseList('tabs', BrowserTab.fromDbMap),
      bookmarks: parseList('bookmarks', BookmarkItem.fromMap),
      readingList: parseList('reading_list', ReadingListItem.fromMap),
      history: parseList('history', HistoryEntry.fromMap),
      searchEngines: parseList('search_engines', SearchEngineConfig.fromMap),
      siteSettings: parseList('site_settings', SiteSettings.fromMap),
      aiProviders: parseList('ai_providers', AiProviderConfig.fromMap),
      aiApiKeys: aiApiKeys,
      aiSettings: aiSettings,
      aiSkills: parseList('ai_skills', AiSkill.fromMap),
      aiMemories: parseList('ai_memories', AiMemoryNote.fromMap),
      logins: logins,
    );
  }
}
