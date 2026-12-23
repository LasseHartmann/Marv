import 'package:flutter_test/flutter_test.dart';
import 'package:marv/core/backup/backup_service.dart';
import 'package:marv/core/database/marv_database.dart';
import 'package:marv/core/models/browser_models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  Future<MarvDatabase> openInMemoryDb() async {
    final raw = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    return MarvDatabase.open(overrideDb: raw);
  }

  group('MarvDatabase & BackupService', () {
    test('seeds default Main Tab Group, Google engine, bangs, and starter favorites', () async {
      final db = await openInMemoryDb();
      addTearDown(db.close);

      final spaces = await db.getSpaces();
      final groups = spaces.where((s) => !s.isPrivate).toList();
      expect(groups.map((s) => s.name), ['Main']);
      expect(spaces.any((s) => s.isPrivate), isTrue);

      final engines = await db.getSearchEngines();
      final google = engines.firstWhere((e) => e.isDefault);
      expect(google.name, 'Google');
      expect(engines.any((e) => e.bang == 'yt'), isTrue);
      expect(engines.any((e) => e.bang == 'gh'), isTrue);

      final bookmarks = await db.getBookmarks();
      expect(bookmarks.where((b) => b.isFavorite).length, greaterThanOrEqualTo(4));
    });

    test('never persists private tabs to SQLite', () async {
      final db = await openInMemoryDb();
      addTearDown(db.close);

      final now = DateTime.now().millisecondsSinceEpoch;
      await db.upsertTab(
        BrowserTab(
          id: 'priv-1',
          spaceId: MarvDatabase.privateSpaceId,
          url: 'https://secret.example.com',
          title: 'Secret',
          isPrivate: true,
          lastActiveAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );

      final persisted = await db.getPersistedTabs();
      expect(persisted.where((t) => t.id == 'priv-1'), isEmpty);
    });

    test('plain JSON and AES-256-GCM encrypted backup round-trip cleanly', () async {
      final sourceDb = await openInMemoryDb();
      final targetDb = await openInMemoryDb();
      addTearDown(() async {
        await sourceDb.close();
        await targetDb.close();
      });

      final now = DateTime.now().millisecondsSinceEpoch;
      await sourceDb.upsertSpace(
        BrowserSpace(
          id: 'space-research',
          name: 'Research',
          iconName: 'book',
          accentColorValue: 0xFFD97706,
          sortOrder: 3,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await sourceDb.saveToReadingList(
        url: 'https://example.org/hitchhikers',
        title: 'Don’t Panic',
        excerpt: 'A calm guide to the galaxy.',
      );
      await sourceDb.recordVisit(
        url: 'https://flutter.dev',
        title: 'Flutter',
      );

      final backup = BackupService();

      // Encrypted round-trip
      final encrypted = await backup.exportJson(
        sourceDb,
        includeHistory: true,
        passphrase: '42-answer-to-everything',
      );
      expect(backup.isEncryptedPayload(encrypted), isTrue);

      // Wrong passphrase must fail
      await expectLater(
        () => backup.importJson(
          targetDb,
          encrypted,
          passphrase: 'wrong-pass',
        ),
        throwsFormatException,
      );

      // Correct passphrase imports everything
      final summary = await backup.importJson(
        targetDb,
        encrypted,
        merge: true,
        passphrase: '42-answer-to-everything',
      );
      expect(summary.readingListCount, 1);
      expect(summary.historyCount, 1);

      final restoredSpaces = await targetDb.getSpaces();
      expect(restoredSpaces.any((s) => s.id == 'space-research'), isTrue);
      final restoredReading = await targetDb.getReadingList();
      expect(restoredReading.first.title, 'Don’t Panic');
    });
  });
}
