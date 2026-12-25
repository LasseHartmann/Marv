import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:marv/ai/models/ai_models.dart';
import 'package:marv/ai/storage/ai_key_vault.dart';
import 'package:marv/core/backup/browser_data_importer.dart';
import 'package:marv/core/database/marv_database.dart';
import 'package:marv/core/models/browser_models.dart';
import 'package:marv/core/security/password_vault.dart';
import 'package:marv/core/transfer/wifi_transfer_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  Future<MarvDatabase> openMemDb() async {
    final raw = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    return MarvDatabase.open(overrideDb: raw);
  }

  group('BrowserDataImporter & PasswordVault', () {
    test('imports Netscape HTML bookmarks with folders and Safari Reading List', () async {
      final db = await openMemDb();
      final vault = PasswordVault(inMemoryForTest: {});
      final importer = BrowserDataImporter();
      addTearDown(db.close);

      const html = '''
<!DOCTYPE NETSCAPE-Bookmark-file-1>
<DL><p>
  <DT><H3>Bookmarks Bar</H3>
  <DL><p>
    <DT><A HREF="https://flutter.dev" ADD_DATE="1700000000">Flutter &amp; Dart</A>
    <DT><H3>Research</H3>
    <DL><p>
      <DT><A HREF="https://arxiv.org">arXiv Papers</A>
    </DL><p>
  </DL><p>
  <DT><H3>com.apple.ReadingList</H3>
  <DL><p>
    <DT><A HREF="https://paulgraham.com/read.html">How to Read</A>
  </DL><p>
</DL><p>
''';

      final summary = await importer.importText(
        db: db,
        passwordVault: vault,
        fileName: 'Safari Bookmarks.html',
        content: html,
      );

      expect(summary.bookmarksCount, 2);
      expect(summary.foldersCount, 1);
      expect(summary.readingListCount, 1);

      final bookmarks = await db.getBookmarks();
      expect(bookmarks.any((b) => b.title == 'Flutter & Dart'), isTrue);
      final folder = bookmarks.firstWhere((b) => b.isFolder && b.title == 'Research');
      final child = bookmarks.firstWhere((b) => b.url == 'https://arxiv.org');
      expect(child.parentFolderId, folder.id);

      final reading = await db.getReadingList();
      expect(reading.any((r) => r.url == 'https://paulgraham.com/read.html'), isTrue);
    });

    test('imports Chrome Bookmarks JSON and Chrome Takeout History JSON', () async {
      final db = await openMemDb();
      final vault = PasswordVault(inMemoryForTest: {});
      final importer = BrowserDataImporter();
      addTearDown(db.close);

      final chromeBookmarks = jsonEncode({
        'roots': {
          'bookmark_bar': {
            'type': 'folder',
            'name': 'Bookmarks bar',
            'children': [
              {'type': 'url', 'name': 'Dart', 'url': 'https://dart.dev'},
              {'type': 'url', 'name': 'GitHub (dedup)', 'url': 'https://github.com'},
              {
                'type': 'folder',
                'name': 'AI Tools',
                'children': [
                  {'type': 'url', 'name': 'DeepMind', 'url': 'https://deepmind.google'},
                ],
              },
            ],
          },
        },
      });

      final bmRes = await importer.importText(
        db: db,
        passwordVault: vault,
        fileName: 'Bookmarks.json',
        content: chromeBookmarks,
      );
      expect(bmRes.bookmarksCount, 2);
      expect(bmRes.foldersCount, 1);

      final chromeHistory = jsonEncode({
        'Browser History': [
          {
            'title': 'Wikipedia',
            'url': 'https://en.wikipedia.org/wiki/Browser',
            'time_usec': 1766500000000000,
          },
        ],
      });
      final histRes = await importer.importText(
        db: db,
        passwordVault: vault,
        fileName: 'BrowserHistory.json',
        content: chromeHistory,
      );
      expect(histRes.historyCount, 1);
      final history = await db.getHistory();
      expect(history.any((h) => h.url.contains('wikipedia.org')), isTrue);
    });

    test('imports browser passwords CSV with AES-256-GCM encryption and Safari ZIP bundle', () async {
      final db = await openMemDb();
      final vault = PasswordVault(inMemoryForTest: {});
      final importer = BrowserDataImporter();
      addTearDown(db.close);

      const csv = '''
name,url,username,password,note
"Example, Inc.",https://example.com/login,alice@example.com,"s3cr3t""pass",Personal account
GitHub,https://github.com,lasse,gh-pw-12345,
''';

      final archive = Archive()
        ..addFile(ArchiveFile.bytes('Passwords.csv', utf8.encode(csv)))
        ..addFile(
          ArchiveFile.bytes(
            'Bookmarks.html',
            utf8.encode('<DL><DT><A HREF="https://lobste.rs">Lobsters</A></DL>'),
          ),
        );
      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));

      final summary = await importer.importFileBytes(
        db: db,
        passwordVault: vault,
        fileName: 'Safari Export.zip',
        bytes: zipBytes,
      );

      expect(summary.loginsCount, 2);
      expect(summary.bookmarksCount, 1);

      final logins = await db.getSavedLogins();
      expect(logins.length, 2);
      final example = logins.firstWhere((l) => l.domain == 'example.com');
      expect(example.title, 'Example, Inc.');
      expect(example.encryptedPassword, isNot(contains('s3cr3t')));
      expect(await vault.decryptPassword(example), 's3cr3t"pass');
    });
  });

  group('QR API Key Sharing & Encrypted Local Wi-Fi Transfer', () {
    test('round-trips offline Marvin API key QR payload cleanly', () async {
      final receiverDb = await openMemDb();
      final receiverKeyVault = AiKeyVault(inMemoryForTest: {});
      final transfer = WifiTransferService();
      addTearDown(receiverDb.close);

      final qr = transfer.encodeApiKeyQr(
        entries: const [
          QrSharedApiKeyEntry(
            providerId: 'provider-gemini',
            name: 'Google Gemini',
            type: AiProviderType.gemini,
            baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
            chatModel: 'gemini-helium',
            visionModel: 'gemini-4-hydrogen',
            apiKey: 'AIzaSyTestQrSharedKey12345',
          ),
        ],
        activeProviderId: 'provider-gemini',
      );

      expect(qr.startsWith('marv-key://v1?d='), isTrue);
      final decoded = transfer.decodeApiKeyQr(qr);
      expect(decoded, isNotNull);
      expect(decoded!.entries.length, 1);
      expect(decoded.entries.first.apiKey, 'AIzaSyTestQrSharedKey12345');

      final imported = await transfer.importApiKeyPayload(
        db: receiverDb,
        keyVault: receiverKeyVault,
        payload: decoded,
      );
      expect(imported, 1);
      expect(
        await receiverKeyVault.readKey('provider-gemini'),
        'AIzaSyTestQrSharedKey12345',
      );
    });

    test('transfers all Marv data end-to-end over encrypted local HTTP paired via QR', () async {
      final senderDb = await openMemDb();
      final senderKeyVault = AiKeyVault(inMemoryForTest: {});
      final senderPwVault = PasswordVault(inMemoryForTest: {});

      final receiverDb = await openMemDb();
      final receiverKeyVault = AiKeyVault(inMemoryForTest: {});
      final receiverPwVault = PasswordVault(inMemoryForTest: {});

      final transfer = WifiTransferService();
      addTearDown(() async {
        await senderDb.close();
        await receiverDb.close();
      });

      // Seed sender with API key, password, bookmark, and open tab
      await senderKeyVault.writeKey('provider-gemini', 'AIzaSyWifiSyncKey999');
      await senderPwVault.saveLogin(
        senderDb,
        originUrl: 'https://portal.example.org/signin',
        title: 'School Portal',
        username: 'student@example.org',
        password: 'ultra-secret-password',
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      await senderDb.upsertBookmark(
        BookmarkItem(
          id: 'bm-sync-1',
          spaceId: MarvDatabase.mainGroupId,
          title: 'Marv Repo',
          url: 'https://github.com/LasseHartmann/Marv',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await senderDb.upsertTab(
        BrowserTab(
          id: 'tab-sync-1',
          spaceId: MarvDatabase.mainGroupId,
          url: 'https://example.org/article',
          title: 'Synced Article',
          lastActiveAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );

      final bundle = await transfer.buildBundle(
        db: senderDb,
        keyVault: senderKeyVault,
        passwordVault: senderPwVault,
        selection: const TransferSelection(),
      );

      final session = await transfer.startSenderSession(
        bundle: bundle,
        overrideIps: const ['127.0.0.1'],
      );
      addTearDown(session.close);

      // Wrong token must be rejected with 403
      final badResp = await Dio(
        BaseOptions(validateStatus: (_) => true),
      ).get<String>(
        'http://127.0.0.1:${session.port}/transfer',
        queryParameters: {'t': 'wrong-token'},
      );
      expect(badResp.statusCode, 403);

      // Receiver scans QR pairing URI, downloads & decrypts over LAN
      final received =
          await transfer.fetchAndDecryptFromPairingUri(session.pairingUri);
      expect(received.bundle.aiApiKeys['provider-gemini'], 'AIzaSyWifiSyncKey999');
      expect(received.bundle.logins.length, 1);
      expect(received.bundle.bookmarks.any((b) => b.id == 'bm-sync-1'), isTrue);
      expect(received.bundle.tabs.any((t) => t.id == 'tab-sync-1'), isTrue);

      final completionFuture = session.statusStream
          .firstWhere((s) => s == WifiSenderStatus.completed);

      await transfer.applyReceivedTransfer(
        db: receiverDb,
        keyVault: receiverKeyVault,
        passwordVault: receiverPwVault,
        transfer: received,
      );

      await completionFuture.timeout(const Duration(seconds: 3));
      expect(session.status, WifiSenderStatus.completed);

      // Verify receiver vaults & DB
      expect(
        await receiverKeyVault.readKey('provider-gemini'),
        'AIzaSyWifiSyncKey999',
      );
      final recLogins = await receiverDb.getSavedLogins();
      expect(recLogins.length, 1);
      expect(
        await receiverPwVault.decryptPassword(recLogins.first),
        'ultra-secret-password',
      );
      final recTabs = await receiverDb.getPersistedTabs();
      expect(recTabs.any((t) => t.id == 'tab-sync-1'), isTrue);
    });

    test('reverse-QR Phone-to-Watch Wi-Fi sync transfers AI keys, Marvin Mode, bookmarks & reading list', () async {
      final phoneDb = await openMemDb();
      final phoneKeyVault = AiKeyVault(inMemoryForTest: {});
      final phonePwVault = PasswordVault(inMemoryForTest: {});

      final watchDb = await openMemDb();
      final watchKeyVault = AiKeyVault(inMemoryForTest: {});
      final watchPwVault = PasswordVault(inMemoryForTest: {});

      final transfer = WifiTransferService();
      addTearDown(() async {
        await phoneDb.close();
        await watchDb.close();
      });

      // Seed Phone Marv with Gemini key, Marvin Mode enabled, bookmark & reading list item
      await phoneKeyVault.writeKey('provider-gemini', 'AIzaSyWatchSyncedKey777');
      final phoneAiSettings = await phoneDb.getAiSettings();
      await phoneDb.saveAiSettings(phoneAiSettings.copyWith(marvinMode: true));
      final now = DateTime.now().millisecondsSinceEpoch;
      await phoneDb.upsertBookmark(
        BookmarkItem(
          id: 'bm-watch-1',
          spaceId: MarvDatabase.mainGroupId,
          title: 'Wear OS Docs',
          url: 'https://developer.android.com/wear',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await phoneDb.saveToReadingList(
        url: 'https://example.org/watch-read',
        title: 'Offline Watch Article',
        excerpt: 'Great read on Pixel Watch 5',
      );

      // Watch starts reverse-QR receiver server
      final watchSession = await transfer.startWatchReceiveSession(
        db: watchDb,
        keyVault: watchKeyVault,
        passwordVault: watchPwVault,
        overrideIps: const ['127.0.0.1'],
      );
      addTearDown(watchSession.close);
      expect(watchSession.pairingUri.startsWith('marv-watch-recv://v1?'), isTrue);

      // Wrong token must be rejected with 403
      final badResp = await Dio(
        BaseOptions(validateStatus: (_) => true),
      ).post<String>(
        'http://127.0.0.1:${watchSession.port}/push',
        queryParameters: {'t': 'wrong-token'},
        data: [1, 2, 3],
      );
      expect(badResp.statusCode, 403);

      // Phone scans Watch QR & pushes watch-scoped bundle
      final bundle = await transfer.buildBundle(
        db: phoneDb,
        keyVault: phoneKeyVault,
        passwordVault: phonePwVault,
        selection: const TransferSelection(
          includeTabGroupsAndTabs: false,
          includeBookmarksAndReadingList: true,
          includeHistory: false,
          includeSearchAndSettings: true,
          includeAiKeysAndSkills: true,
          includePasswords: false,
        ),
      );

      final doneFuture = watchSession.statusStream
          .firstWhere((s) => s == WifiWatchReceiverStatus.completed);

      final summary = await transfer.pushBundleToWatchUri(
        rawWatchUri: watchSession.pairingUri,
        bundle: bundle,
      );
      expect(summary, isNotEmpty);

      await doneFuture.timeout(const Duration(seconds: 3));
      expect(watchSession.status, WifiWatchReceiverStatus.completed);

      // Verify Watch received API key, Marvin Mode, bookmark & reading list
      expect(
        await watchKeyVault.readKey('provider-gemini'),
        'AIzaSyWatchSyncedKey777',
      );
      final watchAiSettings = await watchDb.getAiSettings();
      expect(watchAiSettings.marvinMode, isTrue);
      final watchBookmarks = await watchDb.getBookmarks();
      expect(watchBookmarks.any((b) => b.id == 'bm-watch-1'), isTrue);
      final watchReading = await watchDb.getReadingList();
      expect(
        watchReading.any((r) => r.url == 'https://example.org/watch-read'),
        isTrue,
      );
    });
  });
}
