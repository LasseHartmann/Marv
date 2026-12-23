import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:uuid/uuid.dart';

import '../database/marv_database.dart';
import '../models/browser_models.dart';
import '../security/password_vault.dart';
import '../utils/url_utils.dart';

class ExternalImportSummary {
  const ExternalImportSummary({
    this.detectedFormat = 'Unknown',
    this.bookmarksCount = 0,
    this.foldersCount = 0,
    this.readingListCount = 0,
    this.historyCount = 0,
    this.loginsCount = 0,
  });

  final String detectedFormat;
  final int bookmarksCount;
  final int foldersCount;
  final int readingListCount;
  final int historyCount;
  final int loginsCount;

  int get totalCount =>
      bookmarksCount + foldersCount + readingListCount + historyCount + loginsCount;

  bool get isEmpty => totalCount == 0;

  String describe() {
    final parts = <String>[];
    if (bookmarksCount > 0) parts.add('$bookmarksCount bookmarks');
    if (foldersCount > 0) parts.add('$foldersCount folders');
    if (readingListCount > 0) parts.add('$readingListCount reading list');
    if (historyCount > 0) parts.add('$historyCount history');
    if (loginsCount > 0) parts.add('$loginsCount saved logins');
    if (parts.isEmpty) return 'No importable items found';
    return 'Imported ${parts.join(', ')} ($detectedFormat)';
  }

  ExternalImportSummary merge(ExternalImportSummary other, {String? format}) {
    return ExternalImportSummary(
      detectedFormat: format ?? detectedFormat,
      bookmarksCount: bookmarksCount + other.bookmarksCount,
      foldersCount: foldersCount + other.foldersCount,
      readingListCount: readingListCount + other.readingListCount,
      historyCount: historyCount + other.historyCount,
      loginsCount: loginsCount + other.loginsCount,
    );
  }
}

/// Universal importer for account & browsing exports from Chrome, Safari
/// (including macOS/iOS Safari `.zip` export bundles), Firefox, Edge, Brave,
/// Arc, Dia, Opera, Vivaldi, Bitwarden, and 1Password.
class BrowserDataImporter {
  static const _uuid = Uuid();

  /// Imports raw file [bytes] (auto-detecting `.zip`, `.html`, `.json`, `.csv`).
  Future<ExternalImportSummary> importFileBytes({
    required MarvDatabase db,
    required PasswordVault passwordVault,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final lowerName = fileName.toLowerCase();

    // 1. Safari / Multi-file ZIP archive bundle
    if (lowerName.endsWith('.zip') ||
        (bytes.length >= 4 &&
            bytes[0] == 0x50 &&
            bytes[1] == 0x4B &&
            bytes[2] == 0x03 &&
            bytes[3] == 0x04)) {
      return _importZipBundle(
        db: db,
        passwordVault: passwordVault,
        bytes: bytes,
      );
    }

    final text = utf8.decode(bytes, allowMalformed: true);
    return importText(
      db: db,
      passwordVault: passwordVault,
      fileName: fileName,
      content: text,
    );
  }

  Future<ExternalImportSummary> _importZipBundle({
    required MarvDatabase db,
    required PasswordVault passwordVault,
    required Uint8List bytes,
  }) async {
    final archive = ZipDecoder().decodeBytes(bytes);
    var total = const ExternalImportSummary(detectedFormat: 'Browser Export ZIP');
    for (final file in archive) {
      if (!file.isFile) continue;
      final name = file.name;
      if (name.startsWith('__MACOSX/') || name.split('/').last.startsWith('.')) {
        continue;
      }
      final lower = name.toLowerCase();
      if (!lower.endsWith('.html') &&
          !lower.endsWith('.htm') &&
          !lower.endsWith('.json') &&
          !lower.endsWith('.csv')) {
        continue;
      }
      final rawBytes = file.content;
      final text = utf8.decode(rawBytes, allowMalformed: true);
      try {
        final partial = await importText(
          db: db,
          passwordVault: passwordVault,
          fileName: name,
          content: text,
        );
        total = total.merge(partial, format: 'Browser Export ZIP');
      } catch (_) {}
    }
    return total;
  }

  Future<ExternalImportSummary> importText({
    required MarvDatabase db,
    required PasswordVault passwordVault,
    required String fileName,
    required String content,
  }) async {
    final cleaned = _stripBom(content).trim();
    if (cleaned.isEmpty) {
      throw const FormatException('The selected file is empty.');
    }

    final lowerName = fileName.toLowerCase();

    // 1. Netscape Bookmark HTML (Chrome, Safari, Firefox, Edge, Brave, Arc, Dia)
    if (lowerName.endsWith('.html') ||
        lowerName.endsWith('.htm') ||
        cleaned.toUpperCase().contains('NETSCAPE-BOOKMARK-FILE') ||
        cleaned.toLowerCase().contains('<dl>') ||
        RegExp(r'<a\s+[^>]*href=', caseSensitive: false).hasMatch(cleaned)) {
      return _importNetscapeHtml(db, cleaned);
    }

    // 2. JSON formats (Chrome Bookmarks, Firefox Bookmarks, Chrome Takeout History, Safari History)
    if (lowerName.endsWith('.json') ||
        cleaned.startsWith('{') ||
        cleaned.startsWith('[')) {
      final decoded = jsonDecode(cleaned);
      return _importJsonData(db, decoded);
    }

    // 3. CSV formats (Passwords from Chrome/Safari/Firefox/Edge/Brave/Bitwarden/1Password, or History/Bookmarks CSV)
    if (lowerName.endsWith('.csv') || cleaned.contains(',')) {
      return _importCsvData(
        db: db,
        passwordVault: passwordVault,
        content: cleaned,
      );
    }

    throw const FormatException(
      'Unsupported browser export file. Supported: HTML bookmarks, Chrome/Firefox/Safari JSON, Password/History CSV, and Safari ZIP bundles.',
    );
  }

  // ---- 1. Netscape Bookmark HTML ----

  Future<ExternalImportSummary> _importNetscapeHtml(
    MarvDatabase db,
    String html,
  ) async {
    final existingBookmarks = await db.getBookmarks();
    final existingUrls = {
      for (final b in existingBookmarks)
        if (!b.isFolder) b.url.trim(),
    };
    final existingFolders = <String, String>{
      for (final b in existingBookmarks)
        if (b.isFolder) '${b.parentFolderId ?? ''}::${b.title.toLowerCase()}': b.id,
    };

    final newBookmarks = <BookmarkItem>[];
    final newReadingList = <ReadingListItem>[];
    final seenReadingUrls = <String>{};

    final tokenRegex = RegExp(
      r'<\s*(/?)\s*(dl|h3|a)\b([^>]*)>(?:([^<]*)</\s*(h3|a)\s*>)?',
      caseSensitive: false,
      dotAll: true,
    );

    final folderStack = <({String? id, bool isReadingList})>[];
    ({String? id, bool isReadingList})? pendingFolder;

    var foldersAdded = 0;
    var bookmarksAdded = 0;
    var sortCounter = existingBookmarks.length;
    final now = DateTime.now().millisecondsSinceEpoch;

    const ignoredRootNames = {
      'bookmarks',
      'bookmarks bar',
      'bookmarks toolbar',
      'bookmarks menu',
      'favorites',
      'favorites bar',
      'other bookmarks',
      'mobile bookmarks',
    };

    for (final match in tokenRegex.allMatches(html)) {
      final isClosing = match.group(1) == '/';
      final tag = (match.group(2) ?? '').toLowerCase();
      final attrs = match.group(3) ?? '';
      final innerText = _decodeHtmlEntities((match.group(4) ?? '').trim());

      if (tag == 'dl') {
        if (isClosing) {
          if (folderStack.isNotEmpty) folderStack.removeLast();
        } else {
          if (pendingFolder != null) {
            folderStack.add(pendingFolder);
            pendingFolder = null;
          } else {
            folderStack.add((id: null, isReadingList: false));
          }
        }
        continue;
      }

      if (isClosing) continue;

      if (tag == 'h3') {
        final name = innerText.isEmpty ? 'Imported Folder' : innerText;
        final lower = name.toLowerCase();
        final isReading = lower == 'com.apple.readinglist' ||
            lower == 'reading list' ||
            lower == 'leseliste';
        if (isReading) {
          pendingFolder = (id: null, isReadingList: true);
          continue;
        }
        if (ignoredRootNames.contains(lower)) {
          pendingFolder = (id: null, isReadingList: false);
          continue;
        }
        final parentId = folderStack.isNotEmpty ? folderStack.last.id : null;
        final key = '${parentId ?? ''}::$lower';
        final existingId = existingFolders[key];
        if (existingId != null) {
          pendingFolder = (id: existingId, isReadingList: false);
        } else {
          final folderId = _uuid.v4();
          existingFolders[key] = folderId;
          newBookmarks.add(
            BookmarkItem(
              id: folderId,
              spaceId: MarvDatabase.mainGroupId,
              parentFolderId: parentId,
              title: name,
              isFolder: true,
              sortOrder: sortCounter++,
              createdAt: now,
              updatedAt: now,
            ),
          );
          foldersAdded++;
          pendingFolder = (id: folderId, isReadingList: false);
        }
        continue;
      }

      if (tag == 'a') {
        final href = _extractAttr(attrs, 'href');
        if (href == null || !_isHttpUrl(href)) continue;
        final title = innerText.isNotEmpty
            ? innerText
            : UrlUtils.displayDomain(href);
        final iconUri = _extractAttr(attrs, 'icon_uri');
        final addDateSec = int.tryParse(_extractAttr(attrs, 'add_date') ?? '');
        final ts = addDateSec != null && addDateSec > 0 ? addDateSec * 1000 : now;

        final inReadingList =
            folderStack.any((frame) => frame.isReadingList);
        if (inReadingList) {
          if (seenReadingUrls.add(href)) {
            newReadingList.add(
              ReadingListItem(
                id: _uuid.v4(),
                url: href,
                title: title,
                faviconUrl: iconUri ?? UrlUtils.fallbackFaviconUrl(href),
                savedAt: ts,
                updatedAt: now,
              ),
            );
          }
          continue;
        }

        if (!existingUrls.add(href)) continue;
        final parentId = folderStack.isNotEmpty ? folderStack.last.id : null;
        newBookmarks.add(
          BookmarkItem(
            id: _uuid.v4(),
            spaceId: MarvDatabase.mainGroupId,
            parentFolderId: parentId,
            title: title,
            url: href,
            faviconUrl: iconUri ?? UrlUtils.fallbackFaviconUrl(href),
            sortOrder: sortCounter++,
            createdAt: ts,
            updatedAt: now,
          ),
        );
        bookmarksAdded++;
      }
    }

    await db.upsertBookmarksBatch(newBookmarks);
    await db.upsertReadingListBatch(newReadingList);

    return ExternalImportSummary(
      detectedFormat: 'Netscape Bookmarks HTML',
      bookmarksCount: bookmarksAdded,
      foldersCount: foldersAdded,
      readingListCount: newReadingList.length,
    );
  }

  // ---- 2. JSON Formats (Chrome/Firefox Bookmarks & Chrome/Safari History) ----

  Future<ExternalImportSummary> _importJsonData(
    MarvDatabase db,
    dynamic decoded,
  ) async {
    // A. Chromium Bookmarks JSON (`roots.bookmark_bar` / `roots.other` / `roots.synced`)
    if (decoded is Map && decoded['roots'] is Map) {
      return _importChromiumBookmarksJson(
        db,
        Map<String, dynamic>.from(decoded['roots'] as Map),
      );
    }

    // B. Firefox Bookmarks Backup JSON (`typeCode` / `text/x-moz-place-container`)
    if (decoded is Map &&
        decoded['children'] is List &&
        (decoded['type']?.toString().contains('moz-place') == true ||
            decoded.containsKey('guid'))) {
      return _importFirefoxBookmarksJson(
        db,
        Map<String, dynamic>.from(decoded),
      );
    }

    // C. Chrome Takeout History JSON (`{"Browser History": [...]}`)
    if (decoded is Map && decoded['Browser History'] is List) {
      return _importHistoryJsonList(
        db,
        decoded['Browser History'] as List,
        formatLabel: 'Chrome History JSON',
      );
    }

    // D. Safari Export History JSON (`{"history": [...]}`)
    if (decoded is Map && decoded['history'] is List) {
      return _importHistoryJsonList(
        db,
        decoded['history'] as List,
        formatLabel: 'Safari History JSON',
      );
    }

    // E. Generic JSON array of history or bookmark objects
    if (decoded is List) {
      return _importHistoryJsonList(
        db,
        decoded,
        formatLabel: 'Browser JSON Export',
      );
    }

    throw const FormatException(
      'Unrecognized JSON export structure. Expected Chrome/Firefox bookmarks or Chrome/Safari history JSON.',
    );
  }

  Future<ExternalImportSummary> _importChromiumBookmarksJson(
    MarvDatabase db,
    Map<String, dynamic> roots,
  ) async {
    final existing = await db.getBookmarks();
    final existingUrls = {for (final b in existing) if (!b.isFolder) b.url};
    final toInsert = <BookmarkItem>[];
    var foldersAdded = 0;
    var bookmarksAdded = 0;
    var sort = existing.length;
    final now = DateTime.now().millisecondsSinceEpoch;

    void walk(Map<String, dynamic> node, String? parentId, {bool isRoot = false}) {
      final type = (node['type'] as String? ?? '').toLowerCase();
      final name = (node['name'] as String? ?? '').trim();
      final url = (node['url'] as String? ?? '').trim();

      if (type == 'url' && _isHttpUrl(url)) {
        if (existingUrls.add(url)) {
          toInsert.add(
            BookmarkItem(
              id: _uuid.v4(),
              spaceId: MarvDatabase.mainGroupId,
              parentFolderId: parentId,
              title: name.isNotEmpty ? name : UrlUtils.displayDomain(url),
              url: url,
              faviconUrl: UrlUtils.fallbackFaviconUrl(url),
              sortOrder: sort++,
              createdAt: now,
              updatedAt: now,
            ),
          );
          bookmarksAdded++;
        }
        return;
      }

      String? nextParent = parentId;
      if (!isRoot && type == 'folder' && name.isNotEmpty) {
        final folderId = _uuid.v4();
        toInsert.add(
          BookmarkItem(
            id: folderId,
            spaceId: MarvDatabase.mainGroupId,
            parentFolderId: parentId,
            title: name,
            isFolder: true,
            sortOrder: sort++,
            createdAt: now,
            updatedAt: now,
          ),
        );
        foldersAdded++;
        nextParent = folderId;
      }

      final children = node['children'];
      if (children is List) {
        for (final child in children) {
          if (child is Map) {
            walk(Map<String, dynamic>.from(child), nextParent);
          }
        }
      }
    }

    for (final entry in roots.values) {
      if (entry is Map) {
        walk(Map<String, dynamic>.from(entry), null, isRoot: true);
      }
    }

    await db.upsertBookmarksBatch(toInsert);
    return ExternalImportSummary(
      detectedFormat: 'Chromium Bookmarks JSON',
      bookmarksCount: bookmarksAdded,
      foldersCount: foldersAdded,
    );
  }

  Future<ExternalImportSummary> _importFirefoxBookmarksJson(
    MarvDatabase db,
    Map<String, dynamic> root,
  ) async {
    final existing = await db.getBookmarks();
    final existingUrls = {for (final b in existing) if (!b.isFolder) b.url};
    final toInsert = <BookmarkItem>[];
    var foldersAdded = 0;
    var bookmarksAdded = 0;
    var sort = existing.length;
    final now = DateTime.now().millisecondsSinceEpoch;

    const skipGuids = {
      'root________',
      'menu________',
      'toolbar_____',
      'unfiled_____',
      'mobile______',
    };

    void walk(Map<String, dynamic> node, String? parentId) {
      final uri = (node['uri'] as String? ?? '').trim();
      final title = (node['title'] as String? ?? '').trim();
      final guid = (node['guid'] as String? ?? '').trim();

      if (uri.isNotEmpty && _isHttpUrl(uri)) {
        if (existingUrls.add(uri)) {
          toInsert.add(
            BookmarkItem(
              id: _uuid.v4(),
              spaceId: MarvDatabase.mainGroupId,
              parentFolderId: parentId,
              title: title.isNotEmpty ? title : UrlUtils.displayDomain(uri),
              url: uri,
              faviconUrl: UrlUtils.fallbackFaviconUrl(uri),
              sortOrder: sort++,
              createdAt: now,
              updatedAt: now,
            ),
          );
          bookmarksAdded++;
        }
        return;
      }

      String? nextParent = parentId;
      if (title.isNotEmpty && !skipGuids.contains(guid)) {
        final folderId = _uuid.v4();
        toInsert.add(
          BookmarkItem(
            id: folderId,
            spaceId: MarvDatabase.mainGroupId,
            parentFolderId: parentId,
            title: title,
            isFolder: true,
            sortOrder: sort++,
            createdAt: now,
            updatedAt: now,
          ),
        );
        foldersAdded++;
        nextParent = folderId;
      }

      final children = node['children'];
      if (children is List) {
        for (final child in children) {
          if (child is Map) {
            walk(Map<String, dynamic>.from(child), nextParent);
          }
        }
      }
    }

    walk(root, null);
    await db.upsertBookmarksBatch(toInsert);
    return ExternalImportSummary(
      detectedFormat: 'Firefox Bookmarks JSON',
      bookmarksCount: bookmarksAdded,
      foldersCount: foldersAdded,
    );
  }

  Future<ExternalImportSummary> _importHistoryJsonList(
    MarvDatabase db,
    List<dynamic> list, {
    required String formatLabel,
  }) async {
    final dedup = <String, HistoryEntry>{};
    final now = DateTime.now().millisecondsSinceEpoch;

    for (final raw in list) {
      if (raw is! Map) continue;
      final url = (raw['url'] ?? raw['uri'] ?? '').toString().trim();
      if (!_isHttpUrl(url)) continue;

      final titleRaw = (raw['title'] ?? raw['name'] ?? '').toString().trim();
      final title =
          titleRaw.isNotEmpty ? titleRaw : UrlUtils.displayDomain(url);
      final visitCount = (raw['visit_count'] as num?)?.toInt() ?? 1;

      var ts = now;
      if (raw['time_usec'] is num) {
        final usec = (raw['time_usec'] as num).toInt();
        // Safari uses Apple epoch microseconds or Unix microseconds; normalize > year 2000 Unix ms
        ts = usec > 100000000000000 ? (usec ~/ 1000) : usec;
      } else if (raw['last_visited_at'] is num) {
        ts = (raw['last_visited_at'] as num).toInt();
      } else if (raw['visit_time'] is num) {
        final v = (raw['visit_time'] as num).toInt();
        ts = v > 100000000000000 ? (v ~/ 1000) : (v < 10000000000 ? v * 1000 : v);
      }

      final prev = dedup[url];
      if (prev == null || ts > prev.lastVisitedAt) {
        dedup[url] = HistoryEntry(
          id: _uuid.v4(),
          url: url,
          title: title,
          faviconUrl: UrlUtils.fallbackFaviconUrl(url),
          visitCount: (prev?.visitCount ?? 0) + visitCount,
          lastVisitedAt: ts,
        );
      }
    }

    final entries = dedup.values.take(10000).toList();
    await db.upsertHistoryBatch(entries);
    return ExternalImportSummary(
      detectedFormat: formatLabel,
      historyCount: entries.length,
    );
  }

  // ---- 3. CSV Formats (Passwords from Chrome/Safari/Firefox/Edge/Bitwarden/1Password OR History CSV) ----

  Future<ExternalImportSummary> _importCsvData({
    required MarvDatabase db,
    required PasswordVault passwordVault,
    required String content,
  }) async {
    final rows = parseCsv(content);
    if (rows.length < 2) {
      throw const FormatException('CSV file has no data rows.');
    }

    final headers = rows.first.map((h) => h.trim().toLowerCase()).toList();
    int colIndex(List<String> candidates) {
      for (final c in candidates) {
        final idx = headers.indexOf(c);
        if (idx != -1) return idx;
      }
      return -1;
    }

    final pwIdx = colIndex(['password', 'login_password', 'pass']);
    final urlIdx = colIndex([
      'url',
      'origin_url',
      'website',
      'login_uri',
      'uri',
      'link',
      'hostname',
    ]);
    final userIdx = colIndex([
      'username',
      'login_username',
      'user',
      'email',
      'login',
      'account',
    ]);
    final titleIdx = colIndex(['name', 'title', 'site', 'service']);
    final notesIdx = colIndex(['note', 'notes', 'comment', 'extra']);

    // Password CSV detected!
    if (pwIdx != -1 && (urlIdx != -1 || titleIdx != -1)) {
      final logins = <DecryptedLogin>[];
      for (var i = 1; i < rows.length; i++) {
        final row = rows[i];
        String cell(int idx) =>
            (idx >= 0 && idx < row.length) ? row[idx].trim() : '';

        final rawUrl = cell(urlIdx);
        final title = cell(titleIdx);
        final username = cell(userIdx);
        final password = cell(pwIdx);
        final notes = cell(notesIdx);

        if (rawUrl.isEmpty && title.isEmpty) continue;
        if (username.isEmpty && password.isEmpty) continue;

        final normalizedUrl = rawUrl.isNotEmpty
            ? (rawUrl.contains('://') ? rawUrl : 'https://$rawUrl')
            : '';
        final domain = UrlUtils.extractHost(normalizedUrl).isNotEmpty
            ? UrlUtils.extractHost(normalizedUrl)
            : title.toLowerCase();

        logins.add(
          DecryptedLogin(
            originUrl: normalizedUrl,
            domain: domain,
            title: title.isNotEmpty
                ? title
                : UrlUtils.displayDomain(normalizedUrl),
            username: username,
            password: password,
            notes: notes,
          ),
        );
      }

      final importedCount =
          await passwordVault.importDecryptedLogins(db, logins);
      return ExternalImportSummary(
        detectedFormat: 'Browser Passwords CSV',
        loginsCount: importedCount,
      );
    }

    // History / Bookmarks CSV fallback
    if (urlIdx != -1) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final entries = <HistoryEntry>[];
      final seen = <String>{};
      for (var i = 1; i < rows.length; i++) {
        final row = rows[i];
        final url = urlIdx < row.length ? row[urlIdx].trim() : '';
        if (!_isHttpUrl(url) || !seen.add(url)) continue;
        final title = (titleIdx >= 0 && titleIdx < row.length)
            ? row[titleIdx].trim()
            : '';
        entries.add(
          HistoryEntry(
            id: _uuid.v4(),
            url: url,
            title: title.isNotEmpty ? title : UrlUtils.displayDomain(url),
            faviconUrl: UrlUtils.fallbackFaviconUrl(url),
            lastVisitedAt: now,
          ),
        );
      }
      await db.upsertHistoryBatch(entries);
      return ExternalImportSummary(
        detectedFormat: 'Browser History CSV',
        historyCount: entries.length,
      );
    }

    throw const FormatException(
      'Could not find recognized URL or password columns in this CSV file.',
    );
  }

  /// Strict RFC-4180 CSV parser supporting quoted commas, escaped quotes, and
  /// multi-line fields.
  static List<List<String>> parseCsv(String input) {
    final rows = <List<String>>[];
    var currentRow = <String>[];
    final field = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == ',') {
          currentRow.add(field.toString());
          field.clear();
        } else if (ch == '\r') {
          if (i + 1 < input.length && input[i + 1] == '\n') i++;
          currentRow.add(field.toString());
          field.clear();
          if (currentRow.any((c) => c.trim().isNotEmpty)) {
            rows.add(currentRow);
          }
          currentRow = <String>[];
        } else if (ch == '\n') {
          currentRow.add(field.toString());
          field.clear();
          if (currentRow.any((c) => c.trim().isNotEmpty)) {
            rows.add(currentRow);
          }
          currentRow = <String>[];
        } else {
          field.write(ch);
        }
      }
    }

    currentRow.add(field.toString());
    if (currentRow.any((c) => c.trim().isNotEmpty)) {
      rows.add(currentRow);
    }
    return rows;
  }

  static String _stripBom(String s) =>
      s.startsWith('\uFEFF') ? s.substring(1) : s;

  static bool _isHttpUrl(String url) {
    final lower = url.toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  static String? _extractAttr(String attrs, String name) {
    final re = RegExp(
      '$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\'|([^\\s>]+))',
      caseSensitive: false,
    );
    final m = re.firstMatch(attrs);
    if (m == null) return null;
    final val = m.group(1) ?? m.group(2) ?? m.group(3);
    return val == null ? null : _decodeHtmlEntities(val.trim());
  }

  static String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ');
  }
}
