import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../models/browser_models.dart';

class MarvDatabase {
  MarvDatabase._(this._db);

  final Database _db;
  static const _uuid = Uuid();
  static const int _schemaVersion = 1;

  static const String personalSpaceId = 'space-personal';
  static const String workSpaceId = 'space-work';
  static const String privateSpaceId = 'space-private';

  static Future<MarvDatabase> open({Database? overrideDb}) async {
    if (overrideDb != null) {
      await _createSchema(overrideDb);
      await _seedDefaultsIfEmpty(overrideDb);
      return MarvDatabase._(overrideDb);
    }

    final dir = await getApplicationDocumentsDirectory();
    final dbPath = p.join(dir.path, 'marv_browser.db');
    final db = await openDatabase(
      dbPath,
      version: _schemaVersion,
      onCreate: (db, version) async {
        await _createSchema(db);
        await _seedDefaultsIfEmpty(db);
      },
      onOpen: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        await _seedDefaultsIfEmpty(db);
      },
    );
    return MarvDatabase._(db);
  }

  Future<void> close() => _db.close();

  static Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS spaces (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        icon_name TEXT NOT NULL,
        accent_color INTEGER NOT NULL,
        sort_order INTEGER NOT NULL,
        is_private INTEGER NOT NULL DEFAULT 0,
        auto_archive_hours INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS tabs (
        id TEXT PRIMARY KEY,
        space_id TEXT NOT NULL,
        url TEXT NOT NULL,
        title TEXT NOT NULL,
        favicon_url TEXT,
        theme_color_hex TEXT,
        snapshot_path TEXT,
        scroll_x INTEGER NOT NULL DEFAULT 0,
        scroll_y INTEGER NOT NULL DEFAULT 0,
        is_pinned INTEGER NOT NULL DEFAULT 0,
        is_archived INTEGER NOT NULL DEFAULT 0,
        is_desktop_mode INTEGER NOT NULL DEFAULT 0,
        last_active_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_tabs_space ON tabs(space_id, is_archived)');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS bookmarks (
        id TEXT PRIMARY KEY,
        space_id TEXT,
        parent_folder_id TEXT,
        title TEXT NOT NULL,
        url TEXT NOT NULL,
        is_folder INTEGER NOT NULL DEFAULT 0,
        is_favorite INTEGER NOT NULL DEFAULT 0,
        favicon_url TEXT,
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS reading_list (
        id TEXT PRIMARY KEY,
        url TEXT NOT NULL UNIQUE,
        title TEXT NOT NULL,
        excerpt TEXT NOT NULL DEFAULT '',
        favicon_url TEXT,
        is_read INTEGER NOT NULL DEFAULT 0,
        saved_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS history (
        id TEXT PRIMARY KEY,
        url TEXT NOT NULL UNIQUE,
        title TEXT NOT NULL,
        favicon_url TEXT,
        visit_count INTEGER NOT NULL DEFAULT 1,
        last_visited_at INTEGER NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_history_visited ON history(last_visited_at DESC)');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS site_settings (
        domain TEXT PRIMARY KEY,
        adblock_enabled INTEGER NOT NULL DEFAULT 1,
        zoom_scale REAL NOT NULL DEFAULT 1.0,
        desktop_mode_default INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS search_engines (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        bang TEXT NOT NULL UNIQUE,
        query_template TEXT NOT NULL,
        suggest_template TEXT,
        is_default INTEGER NOT NULL DEFAULT 0,
        is_built_in INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS downloads (
        id TEXT PRIMARY KEY,
        url TEXT NOT NULL,
        file_name TEXT NOT NULL,
        file_path TEXT NOT NULL,
        mime_type TEXT NOT NULL,
        total_bytes INTEGER NOT NULL DEFAULT -1,
        received_bytes INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL,
        error_message TEXT,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_prefs (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _seedDefaultsIfEmpty(Database db) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final existingSpaces = Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM spaces'),
    );
    if ((existingSpaces ?? 0) == 0) {
      final batch = db.batch();
      batch.insert('spaces', BrowserSpace(
        id: personalSpaceId,
        name: 'Personal',
        iconName: 'compass',
        accentColorValue: 0xFF3E63DD,
        sortOrder: 0,
        createdAt: now,
        updatedAt: now,
      ).toMap());
      batch.insert('spaces', BrowserSpace(
        id: workSpaceId,
        name: 'Work',
        iconName: 'briefcase',
        accentColorValue: 0xFF0E8A78,
        sortOrder: 1,
        createdAt: now,
        updatedAt: now,
      ).toMap());
      batch.insert('spaces', BrowserSpace(
        id: privateSpaceId,
        name: 'Private',
        iconName: 'shield',
        accentColorValue: 0xFF7C66DC,
        sortOrder: 999,
        isPrivate: true,
        createdAt: now,
        updatedAt: now,
      ).toMap());

      // Helpful initial Pinned Favorites for Personal Space
      final starterFavs = [
        ('Wikipedia', 'https://en.wikipedia.org'),
        ('GitHub', 'https://github.com'),
        ('Hacker News', 'https://news.ycombinator.com'),
        ('MDN Docs', 'https://developer.mozilla.org'),
      ];
      for (var i = 0; i < starterFavs.length; i++) {
        batch.insert('bookmarks', BookmarkItem(
          id: 'fav-starter-$i',
          spaceId: personalSpaceId,
          title: starterFavs[i].$1,
          url: starterFavs[i].$2,
          isFavorite: true,
          sortOrder: i,
          createdAt: now,
          updatedAt: now,
        ).toMap());
      }
      await batch.commit(noResult: true);
    }

    final existingEngines = Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM search_engines'),
    );
    if ((existingEngines ?? 0) == 0) {
      final engines = [
        SearchEngineConfig(
          id: 'se-google',
          name: 'Google',
          bang: 'g',
          queryTemplate: 'https://www.google.com/search?q={query}',
          suggestTemplate:
              'https://suggestqueries.google.com/complete/search?client=firefox&q={query}',
          isDefault: true,
          isBuiltIn: true,
          updatedAt: now,
        ),
        SearchEngineConfig(
          id: 'se-ddg',
          name: 'DuckDuckGo',
          bang: 'ddg',
          queryTemplate: 'https://duckduckgo.com/?q={query}',
          suggestTemplate: 'https://duckduckgo.com/ac/?q={query}&type=list',
          isBuiltIn: true,
          updatedAt: now,
        ),
        SearchEngineConfig(
          id: 'se-youtube',
          name: 'YouTube',
          bang: 'yt',
          queryTemplate: 'https://www.youtube.com/results?search_query={query}',
          isBuiltIn: true,
          updatedAt: now,
        ),
        SearchEngineConfig(
          id: 'se-wikipedia',
          name: 'Wikipedia',
          bang: 'w',
          queryTemplate: 'https://en.wikipedia.org/w/index.php?search={query}',
          isBuiltIn: true,
          updatedAt: now,
        ),
        SearchEngineConfig(
          id: 'se-reddit',
          name: 'Reddit',
          bang: 'r',
          queryTemplate: 'https://www.reddit.com/search/?q={query}',
          isBuiltIn: true,
          updatedAt: now,
        ),
        SearchEngineConfig(
          id: 'se-github',
          name: 'GitHub',
          bang: 'gh',
          queryTemplate: 'https://github.com/search?q={query}',
          isBuiltIn: true,
          updatedAt: now,
        ),
        SearchEngineConfig(
          id: 'se-maps',
          name: 'Google Maps',
          bang: 'maps',
          queryTemplate: 'https://www.google.com/maps/search/{query}',
          isBuiltIn: true,
          updatedAt: now,
        ),
        SearchEngineConfig(
          id: 'se-mdn',
          name: 'MDN Web Docs',
          bang: 'mdn',
          queryTemplate: 'https://developer.mozilla.org/en-US/search?q={query}',
          isBuiltIn: true,
          updatedAt: now,
        ),
        SearchEngineConfig(
          id: 'se-kagi',
          name: 'Kagi',
          bang: 'k',
          queryTemplate: 'https://kagi.com/search?q={query}',
          isBuiltIn: true,
          updatedAt: now,
        ),
      ];
      final batch = db.batch();
      for (final e in engines) {
        batch.insert('search_engines', e.toMap());
      }
      await batch.commit(noResult: true);
    }
  }

  // ---- Spaces ----

  Future<List<BrowserSpace>> getSpaces() async {
    final rows = await _db.query(
      'spaces',
      where: 'deleted_at IS NULL',
      orderBy: 'is_private ASC, sort_order ASC, created_at ASC',
    );
    return rows.map(BrowserSpace.fromMap).toList();
  }

  Future<void> upsertSpace(BrowserSpace space) async {
    await _db.insert(
      'spaces',
      space.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteSpace(String spaceId) async {
    if (spaceId == personalSpaceId || spaceId == privateSpaceId) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.update(
      'spaces',
      {'deleted_at': now, 'updated_at': now},
      where: 'id = ?',
      whereArgs: [spaceId],
    );
    await _db.delete('tabs', where: 'space_id = ?', whereArgs: [spaceId]);
  }

  // ---- Tabs (non-private only) ----

  Future<List<BrowserTab>> getPersistedTabs({bool includeArchived = true}) async {
    final rows = await _db.query(
      'tabs',
      where: includeArchived ? null : 'is_archived = 0',
      orderBy: 'is_pinned DESC, created_at ASC',
    );
    return rows.map(BrowserTab.fromDbMap).toList();
  }

  Future<void> upsertTab(BrowserTab tab) async {
    if (tab.isPrivate) return;
    await _db.insert(
      'tabs',
      tab.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteTab(String tabId) async {
    await _db.delete('tabs', where: 'id = ?', whereArgs: [tabId]);
  }

  Future<void> clearArchivedTabs() async {
    await _db.delete('tabs', where: 'is_archived = 1');
  }

  // ---- Bookmarks & Favorites ----

  Future<List<BookmarkItem>> getBookmarks() async {
    final rows = await _db.query(
      'bookmarks',
      where: 'deleted_at IS NULL',
      orderBy: 'is_folder DESC, sort_order ASC, created_at ASC',
    );
    return rows.map(BookmarkItem.fromMap).toList();
  }

  Future<void> upsertBookmark(BookmarkItem item) async {
    await _db.insert(
      'bookmarks',
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteBookmark(String id) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.update(
      'bookmarks',
      {'deleted_at': now, 'updated_at': now},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ---- Reading List ----

  Future<List<ReadingListItem>> getReadingList() async {
    final rows = await _db.query(
      'reading_list',
      where: 'deleted_at IS NULL',
      orderBy: 'is_read ASC, saved_at DESC',
    );
    return rows.map(ReadingListItem.fromMap).toList();
  }

  Future<ReadingListItem> saveToReadingList({
    required String url,
    required String title,
    String excerpt = '',
    String? faviconUrl,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = await _db.query(
      'reading_list',
      where: 'url = ?',
      whereArgs: [url],
      limit: 1,
    );
    final id = existing.isNotEmpty ? existing.first['id'] as String : _uuid.v4();
    final item = ReadingListItem(
      id: id,
      url: url,
      title: title.isEmpty ? url : title,
      excerpt: excerpt,
      faviconUrl: faviconUrl,
      isRead: false,
      savedAt: now,
      updatedAt: now,
    );
    await _db.insert(
      'reading_list',
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return item;
  }

  Future<void> setReadingListRead(String id, bool isRead) async {
    await _db.update(
      'reading_list',
      {
        'is_read': isRead ? 1 : 0,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteReadingListItem(String id) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.update(
      'reading_list',
      {'deleted_at': now, 'updated_at': now},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ---- History ----

  Future<void> recordVisit({
    required String url,
    required String title,
    String? faviconUrl,
  }) async {
    if (url.isEmpty || url.startsWith('about:') || url.startsWith('marv:')) {
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = await _db.query(
      'history',
      where: 'url = ?',
      whereArgs: [url],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      final count = (existing.first['visit_count'] as int? ?? 1) + 1;
      await _db.update(
        'history',
        {
          'title': title.isNotEmpty ? title : existing.first['title'],
          'favicon_url': faviconUrl ?? existing.first['favicon_url'],
          'visit_count': count,
          'last_visited_at': now,
        },
        where: 'url = ?',
        whereArgs: [url],
      );
    } else {
      await _db.insert('history', {
        'id': _uuid.v4(),
        'url': url,
        'title': title.isNotEmpty ? title : url,
        'favicon_url': faviconUrl,
        'visit_count': 1,
        'last_visited_at': now,
      });
    }
  }

  Future<List<HistoryEntry>> getHistory({String query = '', int limit = 200}) async {
    final trimmed = query.trim();
    final rows = trimmed.isEmpty
        ? await _db.query(
            'history',
            orderBy: 'last_visited_at DESC',
            limit: limit,
          )
        : await _db.query(
            'history',
            where: 'title LIKE ? OR url LIKE ?',
            whereArgs: ['%$trimmed%', '%$trimmed%'],
            orderBy: 'visit_count DESC, last_visited_at DESC',
            limit: limit,
          );
    return rows.map(HistoryEntry.fromMap).toList();
  }

  Future<void> deleteHistoryEntry(String id) async {
    await _db.delete('history', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> clearHistorySince(int? sinceMillis) async {
    if (sinceMillis == null) {
      await _db.delete('history');
    } else {
      await _db.delete(
        'history',
        where: 'last_visited_at >= ?',
        whereArgs: [sinceMillis],
      );
    }
  }

  // ---- Site Settings ----

  Future<List<SiteSettings>> getAllSiteSettings() async {
    final rows = await _db.query('site_settings');
    return rows.map(SiteSettings.fromMap).toList();
  }

  Future<SiteSettings?> getSiteSettings(String domain) async {
    final rows = await _db.query(
      'site_settings',
      where: 'domain = ?',
      whereArgs: [domain.toLowerCase()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return SiteSettings.fromMap(rows.first);
  }

  Future<void> upsertSiteSettings(SiteSettings settings) async {
    await _db.insert(
      'site_settings',
      settings.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ---- Search Engines ----

  Future<List<SearchEngineConfig>> getSearchEngines() async {
    final rows = await _db.query(
      'search_engines',
      orderBy: 'is_default DESC, is_built_in DESC, name ASC',
    );
    return rows.map(SearchEngineConfig.fromMap).toList();
  }

  Future<void> upsertSearchEngine(SearchEngineConfig engine) async {
    await _db.insert(
      'search_engines',
      engine.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> setDefaultSearchEngine(String engineId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction((txn) async {
      await txn.update('search_engines', {'is_default': 0});
      await txn.update(
        'search_engines',
        {'is_default': 1, 'updated_at': now},
        where: 'id = ?',
        whereArgs: [engineId],
      );
    });
  }

  Future<void> deleteSearchEngine(String engineId) async {
    await _db.delete(
      'search_engines',
      where: 'id = ? AND is_built_in = 0',
      whereArgs: [engineId],
    );
  }

  // ---- Downloads ----

  Future<List<DownloadItem>> getDownloads() async {
    final rows = await _db.query('downloads', orderBy: 'created_at DESC');
    return rows.map(DownloadItem.fromMap).toList();
  }

  Future<void> upsertDownload(DownloadItem item) async {
    await _db.insert(
      'downloads',
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteDownload(String id) async {
    await _db.delete('downloads', where: 'id = ?', whereArgs: [id]);
  }

  // ---- App Prefs ----

  Future<AppSettings> getAppSettings() async {
    final rows = await _db.query('app_prefs');
    final map = {for (final r in rows) r['key'] as String: r['value'] as String};
    final themeStr = map['theme_mode'] ?? 'system';
    final themeMode = ThemeMode.values.firstWhere(
      (e) => e.name == themeStr,
      orElse: () => ThemeMode.system,
    );
    return AppSettings(
      themeMode: themeMode,
      privateBiometricLock: map['private_biometric_lock'] == 'true',
      adblockGlobalEnabled: (map['adblock_global_enabled'] ?? 'true') == 'true',
      defaultAutoArchiveHours:
          int.tryParse(map['default_auto_archive_hours'] ?? '0') ?? 0,
      liveSuggestionsEnabled:
          (map['live_suggestions_enabled'] ?? 'true') == 'true',
    );
  }

  Future<void> saveAppSettings(AppSettings settings) async {
    final entries = <String, String>{
      'theme_mode': settings.themeMode.name,
      'private_biometric_lock': settings.privateBiometricLock.toString(),
      'adblock_global_enabled': settings.adblockGlobalEnabled.toString(),
      'default_auto_archive_hours': settings.defaultAutoArchiveHours.toString(),
      'live_suggestions_enabled': settings.liveSuggestionsEnabled.toString(),
    };
    final batch = _db.batch();
    entries.forEach((k, v) {
      batch.insert(
        'app_prefs',
        {'key': k, 'value': v},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    await batch.commit(noResult: true);
  }

  // ---- Backup Helpers ----

  Future<void> replaceAllFromBackup({
    required List<BrowserSpace> spaces,
    required List<BookmarkItem> bookmarks,
    required List<ReadingListItem> readingList,
    required List<SearchEngineConfig> searchEngines,
    required List<SiteSettings> siteSettings,
    required List<HistoryEntry>? history,
    required bool merge,
  }) async {
    await _db.transaction((txn) async {
      if (!merge) {
        await txn.delete('spaces', where: 'is_private = 0');
        await txn.delete('bookmarks');
        await txn.delete('reading_list');
        await txn.delete('search_engines', where: 'is_built_in = 0');
        await txn.delete('site_settings');
        if (history != null) {
          await txn.delete('history');
        }
      }

      for (final s in spaces.where((e) => !e.isPrivate)) {
        await txn.insert('spaces', s.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final b in bookmarks) {
        await txn.insert('bookmarks', b.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final r in readingList) {
        await txn.insert('reading_list', r.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final e in searchEngines) {
        await txn.insert('search_engines', e.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final ss in siteSettings) {
        await txn.insert('site_settings', ss.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      if (history != null) {
        for (final h in history) {
          await txn.insert('history', h.toMap(),
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
    });
  }
}
