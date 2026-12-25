import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/marv_database.dart';
import '../../core/models/browser_models.dart';
import '../../core/utils/url_utils.dart';
import 'wear_web_engine.dart';

class WearTab {
  const WearTab({
    required this.id,
    required this.url,
    required this.title,
    this.historyStack = const [],
    this.historyIndex = -1,
    this.document,
    this.isLoading = false,
    this.scrollOffset = 0,
  });

  final String id;
  final String url;
  final String title;
  final List<String> historyStack;
  final int historyIndex;
  final WearDocument? document;
  final bool isLoading;
  final double scrollOffset;

  bool get canGoBack => historyIndex > 0;
  bool get canGoForward =>
      historyIndex >= 0 && historyIndex < historyStack.length - 1;

  WearTab copyWith({
    String? url,
    String? title,
    List<String>? historyStack,
    int? historyIndex,
    WearDocument? document,
    bool clearDocument = false,
    bool? isLoading,
    double? scrollOffset,
  }) {
    return WearTab(
      id: id,
      url: url ?? this.url,
      title: title ?? this.title,
      historyStack: historyStack ?? this.historyStack,
      historyIndex: historyIndex ?? this.historyIndex,
      document: clearDocument ? null : (document ?? this.document),
      isLoading: isLoading ?? this.isLoading,
      scrollOffset: scrollOffset ?? this.scrollOffset,
    );
  }
}

class WearBrowserState {
  const WearBrowserState({
    this.isInitialized = false,
    this.tabs = const [],
    this.activeTabId,
    this.textScale = 1.0,
    this.shieldEnabled = true,
    this.bookmarks = const [],
    this.readingList = const [],
    this.searchEngines = const [],
    this.offlineCachedUrls = const {},
  });

  final bool isInitialized;
  final List<WearTab> tabs;
  final String? activeTabId;
  final double textScale;
  final bool shieldEnabled;
  final List<BookmarkItem> bookmarks;
  final List<ReadingListItem> readingList;
  final List<SearchEngineConfig> searchEngines;
  final Set<String> offlineCachedUrls;

  WearTab? get activeTab {
    if (activeTabId == null) return null;
    for (final t in tabs) {
      if (t.id == activeTabId) return t;
    }
    return null;
  }

  bool get isActiveBookmarked {
    final tab = activeTab;
    if (tab == null || tab.url.isEmpty) return false;
    return bookmarks.any((b) => !b.isFolder && b.url == tab.url);
  }

  bool get isActiveInReadingList {
    final tab = activeTab;
    if (tab == null || tab.url.isEmpty) return false;
    return readingList.any((r) => r.url == tab.url);
  }

  WearBrowserState copyWith({
    bool? isInitialized,
    List<WearTab>? tabs,
    String? activeTabId,
    bool clearActiveTab = false,
    double? textScale,
    bool? shieldEnabled,
    List<BookmarkItem>? bookmarks,
    List<ReadingListItem>? readingList,
    List<SearchEngineConfig>? searchEngines,
    Set<String>? offlineCachedUrls,
  }) {
    return WearBrowserState(
      isInitialized: isInitialized ?? this.isInitialized,
      tabs: tabs ?? this.tabs,
      activeTabId: clearActiveTab ? null : (activeTabId ?? this.activeTabId),
      textScale: textScale ?? this.textScale,
      shieldEnabled: shieldEnabled ?? this.shieldEnabled,
      bookmarks: bookmarks ?? this.bookmarks,
      readingList: readingList ?? this.readingList,
      searchEngines: searchEngines ?? this.searchEngines,
      offlineCachedUrls: offlineCachedUrls ?? this.offlineCachedUrls,
    );
  }
}

/// Lightweight smartwatch state controller for Marv Wear OS:
/// - Manages up to 8 memory-safe structured reader tabs
/// - Keeps instant Back history cache in RAM
/// - Persists bookmarks, reading list, history, and offline Watch Reader files
class WearBrowserController extends StateNotifier<WearBrowserState> {
  WearBrowserController({
    required this._db,
    required this._engine,
    this._offlineCacheDirOverride,
  }) : super(const WearBrowserState());

  static const int maxOpenTabs = 8;
  static const String _prefTextScale = 'wear_text_scale';
  static const _uuid = Uuid();

  final MarvDatabase _db;
  final WearWebEngine _engine;
  final Directory? _offlineCacheDirOverride;

  /// In-memory URL -> parsed [WearDocument] cache for instant back/switch.
  final Map<String, WearDocument> _docCache = {};
  Directory? _offlineDir;

  Future<void> initialize() async {
    final bookmarks = await _db.getBookmarks();
    final readingList = await _db.getReadingList();
    final engines = await _db.getSearchEngines();
    final appSettings = await _db.getAppSettings();
    final scaleRaw = await _db.getPref(_prefTextScale);
    final textScale =
        (double.tryParse(scaleRaw ?? '') ?? 1.0).clamp(0.85, 1.45);

    final cachedUrls = await _scanOfflineCachedUrls();
    if (!mounted) return;
    state = state.copyWith(
      isInitialized: true,
      bookmarks: bookmarks,
      readingList: readingList,
      searchEngines: engines,
      shieldEnabled: appSettings.adblockGlobalEnabled,
      textScale: textScale,
      offlineCachedUrls: cachedUrls,
    );
  }

  /// Opens voice/typed input (URL, !bang, or search query) in the active tab or
  /// a newly created watch tab.
  Future<String> openInput(String rawInput, {bool newTab = false}) async {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return state.activeTabId ?? '';

    final tabId = _ensureTargetTab(
      title: trimmed,
      url: trimmed,
      newTab: newTab,
    );

    final doc = await _engine.navigateInput(
      rawInput: trimmed,
      engines: state.searchEngines,
      shieldEnabled: state.shieldEnabled,
    );
    await _finishLoad(tabId: tabId, doc: doc, pushHistory: true);
    return tabId;
  }

  /// Opens a direct URL (from links, search cards, bookmarks, or offline cache).
  Future<String> openUrl(
    String rawUrl, {
    bool newTab = false,
    WearDocument? preloadedDoc,
    bool bypassCache = false,
  }) async {
    final normalized = UrlUtils.normalizeUrl(rawUrl);
    final tabId = _ensureTargetTab(
      title: preloadedDoc?.title ?? UrlUtils.displayDomain(normalized),
      url: normalized,
      newTab: newTab,
    );

    if (preloadedDoc != null) {
      await _finishLoad(tabId: tabId, doc: preloadedDoc, pushHistory: true);
      return tabId;
    }

    if (!bypassCache && _docCache.containsKey(normalized)) {
      await _finishLoad(
        tabId: tabId,
        doc: _docCache[normalized]!,
        pushHistory: true,
      );
      return tabId;
    }

    final doc = await _engine.fetchPage(
      normalized,
      shieldEnabled: state.shieldEnabled,
    );
    await _finishLoad(tabId: tabId, doc: doc, pushHistory: true);
    return tabId;
  }

  /// Submits an on-page GET search form (e.g., Wikipedia or MDN site search).
  Future<String> submitSiteSearch({
    required String actionUrl,
    required String param,
    required String query,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return state.activeTabId ?? '';
    final uri = Uri.tryParse(actionUrl);
    if (uri == null) {
      return openInput(trimmed);
    }
    final nextParams = Map<String, String>.from(uri.queryParameters);
    nextParams[param] = trimmed;
    final target = uri.replace(queryParameters: nextParams).toString();
    return openUrl(target, newTab: false);
  }

  /// Pops one step inside the active tab's history stack.
  /// Returns `true` if the tab navigated back, or `false` if already at root.
  Future<bool> goBack() async {
    final tab = state.activeTab;
    if (tab == null || !tab.canGoBack) return false;

    final nextIndex = tab.historyIndex - 1;
    final prevUrl = tab.historyStack[nextIndex];
    _updateTab(
      tab.id,
      (t) => t.copyWith(
        url: prevUrl,
        historyIndex: nextIndex,
        isLoading: !_docCache.containsKey(prevUrl),
        scrollOffset: 0,
      ),
    );

    final cached = _docCache[prevUrl];
    if (cached != null) {
      _updateTab(
        tab.id,
        (t) => t.copyWith(
          url: cached.url,
          title: cached.title,
          document: cached,
          isLoading: false,
        ),
      );
      return true;
    }

    final doc = await _engine.fetchPage(
      prevUrl,
      shieldEnabled: state.shieldEnabled,
    );
    if (!mounted) return true;
    _cacheDoc(doc);
    _updateTab(
      tab.id,
      (t) => t.copyWith(
        url: doc.url,
        title: doc.title,
        document: doc,
        isLoading: false,
      ),
    );
    return true;
  }

  Future<void> reloadActiveTab() async {
    final tab = state.activeTab;
    if (tab == null || tab.url.isEmpty) return;
    _updateTab(tab.id, (t) => t.copyWith(isLoading: true));
    final doc = await _engine.fetchPage(
      tab.url,
      shieldEnabled: state.shieldEnabled,
    );
    await _finishLoad(tabId: tab.id, doc: doc, pushHistory: false);
  }

  void selectTab(String tabId) {
    if (!state.tabs.any((t) => t.id == tabId)) return;
    state = state.copyWith(activeTabId: tabId);
  }

  void closeTab(String tabId) {
    final idx = state.tabs.indexWhere((t) => t.id == tabId);
    if (idx == -1) return;
    final nextTabs = List<WearTab>.from(state.tabs)..removeAt(idx);
    String? nextActive = state.activeTabId;
    if (state.activeTabId == tabId) {
      if (nextTabs.isEmpty) {
        nextActive = null;
      } else {
        nextActive = nextTabs[(idx - 1).clamp(0, nextTabs.length - 1)].id;
      }
    }
    state = state.copyWith(
      tabs: nextTabs,
      activeTabId: nextActive,
      clearActiveTab: nextActive == null,
    );
  }

  void updateActiveScrollOffset(double offset) {
    final id = state.activeTabId;
    if (id == null) return;
    final idx = state.tabs.indexWhere((t) => t.id == id);
    if (idx == -1) return;
    final current = state.tabs[idx];
    if ((current.scrollOffset - offset).abs() < 4) return;
    final next = List<WearTab>.from(state.tabs);
    next[idx] = current.copyWith(scrollOffset: offset);
    state = state.copyWith(tabs: next);
  }

  Future<bool> toggleBookmarkActive() async {
    final tab = state.activeTab;
    if (tab == null || tab.url.isEmpty) return false;

    final existing = state.bookmarks
        .where((b) => !b.isFolder && b.url == tab.url)
        .toList();
    if (existing.isNotEmpty) {
      for (final b in existing) {
        await _db.deleteBookmark(b.id);
      }
      final updated = await _db.getBookmarks();
      if (mounted) state = state.copyWith(bookmarks: updated);
      return false;
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.upsertBookmark(
      BookmarkItem(
        id: _uuid.v4(),
        spaceId: MarvDatabase.mainGroupId,
        title: tab.title.isNotEmpty ? tab.title : UrlUtils.displayDomain(tab.url),
        url: tab.url,
        faviconUrl: tab.document?.faviconUrl,
        createdAt: now,
        updatedAt: now,
      ),
    );
    final updated = await _db.getBookmarks();
    if (mounted) state = state.copyWith(bookmarks: updated);
    return true;
  }

  Future<void> saveActiveToReadingList() async {
    final tab = state.activeTab;
    if (tab == null || tab.url.isEmpty) return;
    final doc = tab.document;
    final excerpt = doc != null && doc.plainText.isNotEmpty
        ? doc.plainText.replaceAll('\n', ' ').trim()
        : '';
    await _db.saveToReadingList(
      url: tab.url,
      title: tab.title.isNotEmpty ? tab.title : UrlUtils.displayDomain(tab.url),
      excerpt: excerpt.length > 160 ? '${excerpt.substring(0, 160)}…' : excerpt,
      faviconUrl: doc?.faviconUrl,
    );
    if (doc != null && !doc.hasError) {
      await _writeOfflineDoc(doc);
    }
    final list = await _db.getReadingList();
    final cached = await _scanOfflineCachedUrls();
    if (mounted) {
      state = state.copyWith(readingList: list, offlineCachedUrls: cached);
    }
  }

  Future<String> openReadingListItem(ReadingListItem item) async {
    final offline = await _readOfflineDoc(item.url);
    if (offline != null) {
      return openUrl(item.url, newTab: true, preloadedDoc: offline);
    }
    final tabId = await openUrl(item.url, newTab: true);
    final loaded = state.tabs
        .where((t) => t.id == tabId)
        .map((t) => t.document)
        .firstOrNull;
    if (loaded != null && !loaded.hasError) {
      await _writeOfflineDoc(loaded);
      final cached = await _scanOfflineCachedUrls();
      if (mounted) state = state.copyWith(offlineCachedUrls: cached);
    }
    return tabId;
  }

  Future<void> deleteReadingListItem(String id) async {
    await _db.deleteReadingListItem(id);
    final list = await _db.getReadingList();
    if (mounted) state = state.copyWith(readingList: list);
  }

  Future<void> setTextScale(double scale) async {
    final clamped = scale.clamp(0.85, 1.45);
    await _db.setPref(_prefTextScale, clamped.toStringAsFixed(2));
    if (mounted) state = state.copyWith(textScale: clamped);
  }

  Future<void> setShieldEnabled(bool enabled) async {
    final current = await _db.getAppSettings();
    await _db.saveAppSettings(current.copyWith(adblockGlobalEnabled: enabled));
    if (mounted) state = state.copyWith(shieldEnabled: enabled);
  }

  Future<void> clearHistory() async {
    await _db.clearHistorySince(null);
    _docCache.clear();
  }

  Future<void> reloadAfterSync() async {
    await initialize();
  }

  // ---- Internal helpers ----

  String _ensureTargetTab({
    required String title,
    required String url,
    required bool newTab,
  }) {
    if (!newTab && state.activeTab != null) {
      final active = state.activeTab!;
      _updateTab(
        active.id,
        (t) => t.copyWith(
          url: url,
          title: title,
          isLoading: true,
          scrollOffset: 0,
        ),
      );
      return active.id;
    }

    final id = _uuid.v4();
    final created = WearTab(
      id: id,
      url: url,
      title: title,
      isLoading: true,
    );
    final nextTabs = List<WearTab>.from(state.tabs)..add(created);
    if (nextTabs.length > maxOpenTabs) {
      nextTabs.removeAt(0);
    }
    state = state.copyWith(tabs: nextTabs, activeTabId: id);
    return id;
  }

  Future<void> _finishLoad({
    required String tabId,
    required WearDocument doc,
    required bool pushHistory,
  }) async {
    if (!mounted) return;
    if (!doc.hasError) {
      _cacheDoc(doc);
      if (!doc.isSearchResults) {
        await _db.recordVisit(
          url: doc.url,
          title: doc.title,
          faviconUrl: doc.faviconUrl,
        );
      }
    }
    if (!mounted) return;
    _updateTab(tabId, (t) {
      var stack = List<String>.from(t.historyStack);
      var idx = t.historyIndex;
      if (pushHistory) {
        if (idx >= 0 && idx < stack.length - 1) {
          stack = stack.sublist(0, idx + 1);
        }
        if (stack.isEmpty || stack.last != doc.url) {
          stack.add(doc.url);
          idx = stack.length - 1;
        }
      } else if (stack.isEmpty) {
        stack = [doc.url];
        idx = 0;
      }
      return t.copyWith(
        url: doc.url,
        title: doc.title,
        historyStack: stack,
        historyIndex: idx,
        document: doc,
        isLoading: false,
      );
    });
  }

  void _updateTab(String tabId, WearTab Function(WearTab) mapper) {
    final idx = state.tabs.indexWhere((t) => t.id == tabId);
    if (idx == -1) return;
    final next = List<WearTab>.from(state.tabs);
    next[idx] = mapper(next[idx]);
    state = state.copyWith(tabs: next);
  }

  void _cacheDoc(WearDocument doc) {
    _docCache[doc.url] = doc;
    if (_docCache.length > 24) {
      _docCache.remove(_docCache.keys.first);
    }
  }

  Future<Directory?> _resolveOfflineDir() async {
    if (_offlineDir != null) return _offlineDir;
    try {
      final base = _offlineCacheDirOverride ?? await getTemporaryDirectory();
      final dir = Directory(p.join(base.path, 'marv_wear_offline'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _offlineDir = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  String _offlineKeyForUrl(String url) {
    var hash = 0x811c9dc5;
    for (final b in utf8.encode(url)) {
      hash ^= b;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return 'doc_${hash.toRadixString(16).padLeft(8, '0')}.json';
  }

  Future<void> _writeOfflineDoc(WearDocument doc) async {
    final dir = await _resolveOfflineDir();
    if (dir == null) return;
    try {
      final file = File(p.join(dir.path, _offlineKeyForUrl(doc.url)));
      await file.writeAsString(jsonEncode(doc.toJson()), flush: true);
    } catch (_) {}
  }

  Future<WearDocument?> _readOfflineDoc(String url) async {
    final dir = await _resolveOfflineDir();
    if (dir == null) return null;
    try {
      final file = File(p.join(dir.path, _offlineKeyForUrl(url)));
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return null;
      return WearDocument.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  Future<Set<String>> _scanOfflineCachedUrls() async {
    final dir = await _resolveOfflineDir();
    if (dir == null) return const {};
    final urls = <String>{};
    try {
      await for (final entity in dir.list()) {
        if (entity is! File || !entity.path.endsWith('.json')) continue;
        try {
          final raw = await entity.readAsString();
          final map = jsonDecode(raw);
          if (map is Map && map['url'] is String) {
            urls.add(map['url'] as String);
          }
        } catch (_) {}
      }
    } catch (_) {}
    return urls;
  }
}
