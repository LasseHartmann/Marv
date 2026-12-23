import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../ai/context/tab_content_cache.dart';
import '../../core/database/marv_database.dart';
import '../../core/models/browser_models.dart';
import '../../core/security/os_bridge.dart';
import '../../core/utils/url_utils.dart';
import '../../engine/marv_page_session.dart';
import '../../engine/tab_pool_manager.dart';
import '../adblock/adblock_engine.dart';
import '../omnibar/omnibar_parser.dart';

class BrowserState {
  const BrowserState({
    this.isInitialized = false,
    this.spaces = const [],
    this.activeSpaceId = MarvDatabase.personalSpaceId,
    this.tabs = const [],
    this.activeTabId,
    this.splitSecondaryTabId,
    this.splitFocusedSecondary = false,
    this.splitRatio = 0.5,
    this.sidebarOpen = false,
    this.aiPanelOpen = false,
    this.hotTabIds = const [],
    this.bookmarks = const [],
    this.readingList = const [],
    this.searchEngines = const [],
    this.siteSettings = const {},
    this.appSettings = const AppSettings(),
    this.privateSpaceLocked = false,
    this.privacyCurtainActive = false,
    this.findInPageOpen = false,
    this.findQuery = '',
    this.findActiveMatch = 0,
    this.findTotalMatches = 0,
    this.omnibarOpen = false,
    this.omnibarForNewTab = false,
    this.tabOverviewOpen = false,
    this.bottomPillCollapsed = false,
    this.tabletChromeMinimized = false,
    this.recentlyClosedTabs = const [],
    this.activeSelectionText = '',
  });

  final bool isInitialized;
  final List<BrowserSpace> spaces;
  final String activeSpaceId;
  final List<BrowserTab> tabs;
  final String? activeTabId;
  final String? splitSecondaryTabId;
  final bool splitFocusedSecondary;
  final double splitRatio;
  final bool sidebarOpen;
  final bool aiPanelOpen; // Reserved Phase 2 iPad right-hand AI panel slot
  final List<String> hotTabIds;
  final List<BookmarkItem> bookmarks;
  final List<ReadingListItem> readingList;
  final List<SearchEngineConfig> searchEngines;
  final Map<String, SiteSettings> siteSettings;
  final AppSettings appSettings;
  final bool privateSpaceLocked;
  final bool privacyCurtainActive;
  final bool findInPageOpen;
  final String findQuery;
  final int findActiveMatch;
  final int findTotalMatches;
  final bool omnibarOpen;
  final bool omnibarForNewTab;
  final bool tabOverviewOpen;
  final bool bottomPillCollapsed;
  final bool tabletChromeMinimized;
  final List<BrowserTab> recentlyClosedTabs;
  final String activeSelectionText;

  /// Non-private user Tab Groups displayed in the Tab Overview (starting with "Main").
  List<BrowserSpace> get tabGroups =>
      spaces.where((s) => !s.isPrivate).toList();

  BrowserSpace get activeSpace => spaces.firstWhere(
        (s) => s.id == activeSpaceId,
        orElse: () => spaces.isNotEmpty
            ? spaces.first
            : BrowserSpace(
                id: MarvDatabase.mainGroupId,
                name: 'Main',
                iconName: 'compass',
                accentColorValue: 0xFF3E63DD,
                sortOrder: 0,
                createdAt: 0,
                updatedAt: 0,
              ),
      );

  bool get isPrivateSpaceActive => activeSpace.isPrivate;

  List<BrowserTab> get activeSpaceTabs => tabs
      .where((t) => t.spaceId == activeSpaceId && !t.isArchived)
      .toList();

  /// Open tabs visible for the current device form factor.
  /// On Tablet/iPad (or in Private mode), tabs are scoped to `activeSpaceId`.
  /// On Phone (Android & iPhone), Tab Groups are disabled so all non-private
  /// open tabs are shown in one unified deck.
  List<BrowserTab> openTabs({required bool useTabGroups}) {
    if (useTabGroups || isPrivateSpaceActive) {
      return activeSpaceTabs;
    }
    return tabs.where((t) => !t.isPrivate && !t.isArchived).toList();
  }

  List<BrowserTab> get archivedTabs =>
      tabs.where((t) => t.isArchived && !t.isPrivate).toList();

  BrowserTab? get activeTab => tabById(activeTabId);
  BrowserTab? get splitSecondaryTab => tabById(splitSecondaryTabId);

  /// The tab currently targeted by omnibar, find-in-page, and keyboard shortcuts.
  BrowserTab? get focusedTab =>
      (splitSecondaryTabId != null && splitFocusedSecondary)
          ? splitSecondaryTab ?? activeTab
          : activeTab;

  bool get isSplitViewActive =>
      splitSecondaryTabId != null &&
      splitSecondaryTab != null &&
      splitSecondaryTabId != activeTabId;

  BrowserTab? tabById(String? id) {
    if (id == null) return null;
    for (final t in tabs) {
      if (t.id == id) return t;
    }
    return null;
  }

  List<BookmarkItem> favoritesForSpace(String spaceId) => bookmarks
      .where((b) =>
          b.isFavorite &&
          !b.isFolder &&
          (b.spaceId == null || b.spaceId == spaceId))
      .toList();

  SearchEngineConfig get defaultSearchEngine => searchEngines.firstWhere(
        (e) => e.isDefault,
        orElse: () => searchEngines.isNotEmpty
            ? searchEngines.first
            : SearchEngineConfig(
                id: 'se-google',
                name: 'Google',
                bang: 'g',
                queryTemplate: 'https://www.google.com/search?q={query}',
                suggestTemplate:
                    'https://suggestqueries.google.com/complete/search?client=firefox&q={query}',
                isDefault: true,
                isBuiltIn: true,
                updatedAt: 0,
              ),
      );

  bool isShieldEnabledForHost(String host) {
    if (!appSettings.adblockGlobalEnabled) return false;
    if (host.isEmpty) return true;
    return siteSettings[host.toLowerCase()]?.adblockEnabled ?? true;
  }

  double zoomForHost(String host) {
    if (host.isEmpty) return 1.0;
    return siteSettings[host.toLowerCase()]?.zoomScale ?? 1.0;
  }

  Set<String> get allowedAdblockDomains => siteSettings.values
      .where((s) => !s.adblockEnabled)
      .map((s) => s.domain)
      .toSet();

  BrowserState copyWith({
    bool? isInitialized,
    List<BrowserSpace>? spaces,
    String? activeSpaceId,
    List<BrowserTab>? tabs,
    String? activeTabId,
    bool clearActiveTab = false,
    String? splitSecondaryTabId,
    bool clearSplitSecondary = false,
    bool? splitFocusedSecondary,
    double? splitRatio,
    bool? sidebarOpen,
    bool? aiPanelOpen,
    List<String>? hotTabIds,
    List<BookmarkItem>? bookmarks,
    List<ReadingListItem>? readingList,
    List<SearchEngineConfig>? searchEngines,
    Map<String, SiteSettings>? siteSettings,
    AppSettings? appSettings,
    bool? privateSpaceLocked,
    bool? privacyCurtainActive,
    bool? findInPageOpen,
    String? findQuery,
    int? findActiveMatch,
    int? findTotalMatches,
    bool? omnibarOpen,
    bool? omnibarForNewTab,
    bool? tabOverviewOpen,
    bool? bottomPillCollapsed,
    bool? tabletChromeMinimized,
    List<BrowserTab>? recentlyClosedTabs,
    String? activeSelectionText,
  }) {
    return BrowserState(
      isInitialized: isInitialized ?? this.isInitialized,
      spaces: spaces ?? this.spaces,
      activeSpaceId: activeSpaceId ?? this.activeSpaceId,
      tabs: tabs ?? this.tabs,
      activeTabId: clearActiveTab ? null : (activeTabId ?? this.activeTabId),
      splitSecondaryTabId: clearSplitSecondary
          ? null
          : (splitSecondaryTabId ?? this.splitSecondaryTabId),
      splitFocusedSecondary:
          splitFocusedSecondary ?? this.splitFocusedSecondary,
      splitRatio: splitRatio ?? this.splitRatio,
      sidebarOpen: sidebarOpen ?? this.sidebarOpen,
      aiPanelOpen: aiPanelOpen ?? this.aiPanelOpen,
      hotTabIds: hotTabIds ?? this.hotTabIds,
      bookmarks: bookmarks ?? this.bookmarks,
      readingList: readingList ?? this.readingList,
      searchEngines: searchEngines ?? this.searchEngines,
      siteSettings: siteSettings ?? this.siteSettings,
      appSettings: appSettings ?? this.appSettings,
      privateSpaceLocked: privateSpaceLocked ?? this.privateSpaceLocked,
      privacyCurtainActive: privacyCurtainActive ?? this.privacyCurtainActive,
      findInPageOpen: findInPageOpen ?? this.findInPageOpen,
      findQuery: findQuery ?? this.findQuery,
      findActiveMatch: findActiveMatch ?? this.findActiveMatch,
      findTotalMatches: findTotalMatches ?? this.findTotalMatches,
      omnibarOpen: omnibarOpen ?? this.omnibarOpen,
      omnibarForNewTab: omnibarForNewTab ?? this.omnibarForNewTab,
      tabOverviewOpen: tabOverviewOpen ?? this.tabOverviewOpen,
      bottomPillCollapsed: bottomPillCollapsed ?? this.bottomPillCollapsed,
      tabletChromeMinimized:
          tabletChromeMinimized ?? this.tabletChromeMinimized,
      recentlyClosedTabs: recentlyClosedTabs ?? this.recentlyClosedTabs,
      activeSelectionText: activeSelectionText ?? this.activeSelectionText,
    );
  }
}

class BrowserController extends StateNotifier<BrowserState> {
  BrowserController({
    required this._db,
    required this._adblock,
    required this._osBridge,
    this._tabCache,
  }) : super(const BrowserState());

  final MarvDatabase _db;
  final AdblockEngine _adblock;
  final OsBridge _osBridge;
  final TabContentCache? _tabCache;
  final TabPoolManager _pool = TabPoolManager(maxHotTabs: 8);

  /// Active live page sessions — doubles as the Phase 2 TabContextRegistry!
  final Map<String, MarvPageSession> _sessions = {};

  /// Non-blank tabs that were restored from disk on cold launch or previously
  /// evicted/crashed, so their next mount restores scroll position once and
  /// displays their cached snapshot thumbnail until painted.
  final Set<String> _hibernatedTabIds = <String>{};

  /// In-memory cache of snapshot file paths known to exist on disk so widget
  /// builds NEVER call synchronous `File.existsSync()` on the UI thread!
  final Set<String> _verifiedSnapshotPaths = <String>{};

  /// Per-tab thumbnail capture cooldown & idle timers so we never stall GPU
  /// with repeated screenshots.
  final Map<String, int> _lastThumbCaptureMs = <String, int>{};
  final Map<String, Timer> _idleThumbTimers = <String, Timer>{};

  /// Live scroll offsets kept out of Riverpod state (zero UI rebuilds on scroll).
  final Map<String, int> _liveScrollY = <String, int>{};

  /// Serialized background SQLite write chain so optimistic UI updates stay
  /// instant (0ms) while disk writes remain strictly ordered.
  Future<void> _dbWriteChain = Future<void>.value();

  StreamSubscription<String>? _incomingUrlSub;
  static const _uuid = Uuid();

  BrowserState get currentState => state;

  /// Non-blocking check used by Window Deck cards instead of `File.existsSync()`.
  bool hasVerifiedSnapshot(String? path) =>
      path != null && path.isNotEmpty && _verifiedSnapshotPaths.contains(path);

  Future<void> _enqueueDbWrite(Future<void> Function() op) {
    final next = _dbWriteChain.then((_) async {
      try {
        await op();
      } catch (_) {}
    });
    _dbWriteChain = next;
    return next;
  }

  MarvPageSession? sessionFor(String? tabId) =>
      tabId == null ? null : _sessions[tabId];

  MarvPageSession? get focusedSession => sessionFor(state.focusedTab?.id);

  /// Stable native KeepAlive token for a hot web tab.
  InAppWebViewKeepAlive? keepAliveFor(String tabId) => _pool.keepAliveFor(tabId);

  /// Returns whether [tabId] is waking from hibernation (cold start or LRU
  /// eviction) so the WebView host can show its cached snapshot and perform
  /// a one-shot scroll restore.
  bool isWakingFromHibernation(String tabId) =>
      _hibernatedTabIds.contains(tabId);

  void markHibernationWakeComplete(String tabId) {
    _hibernatedTabIds.remove(tabId);
  }

  /// Phase 2 seam: exposes all currently live sessions for multi-tab AI context.
  Map<String, MarvPageSession> get liveSessions => Map.unmodifiable(_sessions);

  Future<void> initialize() async {
    final spaces = await _db.getSpaces();
    final persistedTabs = await _db.getPersistedTabs(includeArchived: true);
    final bookmarks = await _db.getBookmarks();
    final readingList = await _db.getReadingList();
    final searchEngines = await _db.getSearchEngines();
    final siteList = await _db.getAllSiteSettings();
    final appSettings = await _db.getAppSettings();

    final siteMap = {for (final s in siteList) s.domain.toLowerCase(): s};
    final initialSpaceId = spaces.isNotEmpty
        ? spaces.first.id
        : MarvDatabase.personalSpaceId;

    var tabs = List<BrowserTab>.from(persistedTabs);

    // Run optional auto-archive sweep for untouched non-pinned tabs
    tabs = await _applyAutoArchive(tabs, spaces, appSettings);

    // Purge any legacy blank "New Tab" stubs from earlier versions so empty
    // groups cleanly display the zero-tabs screen.
    final blankIds = tabs.where((t) => t.isBlank).map((t) => t.id).toList();
    if (blankIds.isNotEmpty) {
      for (final id in blankIds) {
        await _db.deleteTab(id);
      }
      tabs = tabs.where((t) => !t.isBlank).toList();
    }

    // Pick most-recently-active open tab in the initial group, or allow 0 open tabs.
    final activeSpaceOpen = tabs
        .where((t) => t.spaceId == initialSpaceId && !t.isArchived)
        .toList();
    String? activeTabId;
    if (activeSpaceOpen.isNotEmpty) {
      activeSpaceOpen.sort((a, b) => b.lastActiveAt.compareTo(a.lastActiveAt));
      activeTabId = activeSpaceOpen.first.id;
    }

    // All persisted non-blank tabs start hibernated on cold app launch so
    // waking any of them restores saved scroll position once & shows snapshot.
    _hibernatedTabIds
      ..clear()
      ..addAll(tabs.where((t) => !t.isBlank).map((t) => t.id));

    // Pre-verify existing snapshot files asynchronously off the UI paint path
    _verifiedSnapshotPaths.clear();
    for (final t in tabs) {
      final snap = t.snapshotPath;
      if (snap != null && snap.isNotEmpty) {
        if (await File(snap).exists()) {
          _verifiedSnapshotPaths.add(snap);
        }
      }
    }

    _syncPoolPins(activeTabId, null, tabsOverride: tabs);
    if (activeTabId != null) {
      final activeModel = tabs.firstWhere((t) => t.id == activeTabId);
      if (!activeModel.isBlank) {
        _pool.touch(activeTabId);
      }
    }

    state = state.copyWith(
      isInitialized: true,
      spaces: spaces,
      activeSpaceId: initialSpaceId,
      tabs: tabs,
      activeTabId: activeTabId,
      clearActiveTab: activeTabId == null,
      hotTabIds: _pool.mountedTabIds,
      bookmarks: bookmarks,
      readingList: readingList,
      searchEngines: searchEngines,
      siteSettings: siteMap,
      appSettings: appSettings,
    );

    // Handle Android Default Browser / marv:// incoming URLs
    final initialUrl = await _osBridge.consumeInitialUrl();
    if (initialUrl != null) {
      await handleIncomingExternalUrl(initialUrl);
    }
    _incomingUrlSub?.cancel();
    _incomingUrlSub = _osBridge.incomingUrls.listen(handleIncomingExternalUrl);
  }

  Future<List<BrowserTab>> _applyAutoArchive(
    List<BrowserTab> tabs,
    List<BrowserSpace> spaces,
    AppSettings settings,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final spaceHours = {
      for (final s in spaces)
        s.id: s.autoArchiveHours > 0
            ? s.autoArchiveHours
            : settings.defaultAutoArchiveHours,
    };
    final result = <BrowserTab>[];
    for (final tab in tabs) {
      final hours = spaceHours[tab.spaceId] ?? 0;
      if (hours > 0 &&
          !tab.isPinned &&
          !tab.isArchived &&
          !tab.isBlank &&
          !tab.isPrivate) {
        final ageMs = now - tab.lastActiveAt;
        if (ageMs > hours * 3600 * 1000) {
          final archived = tab.copyWith(isArchived: true, updatedAt: now);
          await _db.upsertTab(archived);
          result.add(archived);
          continue;
        }
      }
      result.add(tab);
    }
    return result;
  }

  void updatePoolCapacityForScreen(double width) {
    final desired = width >= 768 ? 12 : 8;
    if (_pool.maxHotTabs != desired) {
      _pool.updateCapacity(desired);
    }
  }

  void registerSession(String tabId, MarvPageSession session) {
    _sessions[tabId] = session;
  }

  void unregisterSession(String tabId, {MarvPageSession? expected}) {
    if (expected == null || identical(_sessions[tabId], expected)) {
      _sessions.remove(tabId);
    }
  }

  /// Triggered by [WidgetsBindingObserver.didHaveMemoryPressure] when Android
  /// or iOS signals low RAM. Sheds oldest background hot WebViews safely while
  /// keeping active visible pane(s) + 2 recent tabs intact.
  Future<void> onMemoryPressure() async {
    final activeCount = state.isSplitViewActive ? 2 : 1;
    final targetKeep = activeCount + 2;
    _syncPoolPins(state.activeTabId, state.splitSecondaryTabId);
    final evicted = _pool.trimTo(targetKeep);
    if (evicted.isEmpty) return;
    await _handleEvictions(evicted);
    state = state.copyWith(hotTabIds: _pool.mountedTabIds);
  }

  /// Recovers gracefully if Android (`onRenderProcessGone`) or iOS
  /// (`onWebContentProcessDidTerminate`) kills a WebView renderer process.
  Future<void> onWebViewRendererTerminated(String tabId) async {
    final tab = state.tabById(tabId);
    if (tab == null || tab.isBlank) return;

    final removed = _pool.remove(tabId);
    _sessions.remove(tabId);
    _hibernatedTabIds.add(tabId);
    await _disposeKeepAlive(removed?.keepAlive);

    final isVisible =
        tabId == state.activeTabId || tabId == state.splitSecondaryTabId;
    if (isVisible) {
      // Immediately allocate a fresh KeepAlive and remount the active tab cleanly.
      _syncPoolPins(state.activeTabId, state.splitSecondaryTabId);
      final evicted = _pool.touch(tabId);
      await _handleEvictions(evicted);
    }
    state = state.copyWith(hotTabIds: _pool.mountedTabIds);
  }

  // ---- Incoming OS Links ----

  Future<void> handleIncomingExternalUrl(String rawUrl) async {
    String target = rawUrl;
    if (rawUrl.startsWith('marv://open?url=')) {
      target = Uri.decodeComponent(rawUrl.substring('marv://open?url='.length));
    } else if (rawUrl.startsWith('marv://')) {
      return;
    }
    await openNewTab(url: target, switchToTab: true);
  }

  // ---- App Lifecycle & Private Space Security ----

  Future<void> onAppLifecycleChanged(AppLifecycleState lifecycle) async {
    if (lifecycle == AppLifecycleState.inactive ||
        lifecycle == AppLifecycleState.paused) {
      if (state.isPrivateSpaceActive) {
        state = state.copyWith(
          privacyCurtainActive: true,
          privateSpaceLocked: state.appSettings.privateBiometricLock
              ? true
              : state.privateSpaceLocked,
        );
      }
      // Capture scroll offset + thumbnail for active tab on backgrounding
      await _captureScrollOffsetForTab(state.activeTabId);
      await _captureThumbnailForTab(state.activeTabId);
    } else if (lifecycle == AppLifecycleState.resumed) {
      state = state.copyWith(privacyCurtainActive: false);
    }
  }

  Future<bool> unlockPrivateSpace() async {
    final ok = await _osBridge.authenticatePrivateSpace();
    if (ok) {
      state = state.copyWith(privateSpaceLocked: false);
    }
    return ok;
  }

  // ---- Spaces ----

  Future<void> switchSpace(String spaceId) async {
    if (spaceId == state.activeSpaceId) return;
    final targetSpace = state.spaces.firstWhere(
      (s) => s.id == spaceId,
      orElse: () => state.activeSpace,
    );

    final prevActiveId = state.activeTabId;
    final tabs = List<BrowserTab>.from(state.tabs);
    final spaceTabs =
        tabs.where((t) => t.spaceId == spaceId && !t.isArchived).toList();
    String? nextTabId;
    if (spaceTabs.isNotEmpty) {
      spaceTabs.sort((a, b) => b.lastActiveAt.compareTo(a.lastActiveAt));
      nextTabId = spaceTabs.first.id;
    }

    _syncPoolPins(nextTabId, null, tabsOverride: tabs);
    List<EvictedPoolTab> evicted = const [];
    if (nextTabId != null) {
      final nextTab = tabs.firstWhere((t) => t.id == nextTabId);
      if (!nextTab.isBlank) {
        evicted = _pool.touch(nextTabId);
      }
    }

    final shouldLock =
        targetSpace.isPrivate && state.appSettings.privateBiometricLock;

    // Optimistic 0ms UI update first!
    state = state.copyWith(
      activeSpaceId: spaceId,
      tabs: tabs,
      activeTabId: nextTabId,
      clearActiveTab: nextTabId == null,
      clearSplitSecondary: true,
      splitFocusedSecondary: false,
      hotTabIds: _pool.mountedTabIds,
      privateSpaceLocked: shouldLock,
      findInPageOpen: false,
      bottomPillCollapsed: false,
      tabletChromeMinimized: false,
    );

    unawaited(_osBridge.setSecureFlag(targetSpace.isPrivate));
    if (prevActiveId != null) {
      unawaited(_captureScrollOffsetForTab(prevActiveId));
      unawaited(_captureThumbnailForTab(prevActiveId));
    }
    if (evicted.isNotEmpty) {
      unawaited(_handleEvictions(evicted));
    }
  }

  Future<BrowserSpace> createSpace({
    required String name,
    required String iconName,
    required int accentColorValue,
    int autoArchiveHours = 0,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final nonPrivateCount = state.spaces.where((s) => !s.isPrivate).length;
    final space = BrowserSpace(
      id: _uuid.v4(),
      name: name.trim().isEmpty ? 'Space' : name.trim(),
      iconName: iconName,
      accentColorValue: accentColorValue,
      sortOrder: nonPrivateCount,
      autoArchiveHours: autoArchiveHours,
      createdAt: now,
      updatedAt: now,
    );
    await _db.upsertSpace(space);
    final spaces = await _db.getSpaces();
    state = state.copyWith(spaces: spaces);
    await switchSpace(space.id);
    return space;
  }

  Future<void> updateSpace(BrowserSpace updated) async {
    final stamped = updated.copyWith(
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _db.upsertSpace(stamped);
    final spaces = await _db.getSpaces();
    state = state.copyWith(spaces: spaces);
  }

  Future<void> deleteSpace(String spaceId) async {
    if (spaceId == MarvDatabase.personalSpaceId ||
        spaceId == MarvDatabase.privateSpaceId) {
      return;
    }
    final toRemoveIds =
        state.tabs.where((t) => t.spaceId == spaceId).map((t) => t.id).toList();
    final removedEntries = _pool.removeAll(toRemoveIds);
    for (final id in toRemoveIds) {
      _sessions.remove(id);
      _hibernatedTabIds.remove(id);
      _tabCache?.remove(id);
    }
    for (final entry in removedEntries) {
      await _disposeKeepAlive(entry.keepAlive);
    }
    await _db.deleteSpace(spaceId);
    final spaces = await _db.getSpaces();
    final remainingTabs = state.tabs.where((t) => t.spaceId != spaceId).toList();
    state = state.copyWith(
      spaces: spaces,
      tabs: remainingTabs,
      hotTabIds: _pool.mountedTabIds,
    );
    if (state.activeSpaceId == spaceId) {
      await switchSpace(MarvDatabase.personalSpaceId);
    }
  }

  // ---- Tabs & Split View ----

  BrowserTab _createTabModel({
    required String spaceId,
    String url = '',
    String title = 'New Tab',
    bool isPrivate = false,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return BrowserTab(
      id: _uuid.v4(),
      spaceId: spaceId,
      url: url,
      title: title,
      isPrivate: isPrivate,
      isSecure: UrlUtils.isSecureUrl(url),
      lastActiveAt: now,
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<BrowserTab> openNewTab({
    String url = '',
    String? spaceId,
    bool switchToTab = true,
    bool inSplitSecondary = false,
  }) async {
    final targetSpaceId = spaceId ?? state.activeSpaceId;
    final targetSpace = state.spaces.firstWhere(
      (s) => s.id == targetSpaceId,
      orElse: () => state.activeSpace,
    );
    final tab = _createTabModel(
      spaceId: targetSpaceId,
      url: url,
      title: url.isEmpty ? 'New Tab' : UrlUtils.displayDomain(url),
      isPrivate: targetSpace.isPrivate,
    );

    final tabs = [...state.tabs, tab];
    List<EvictedPoolTab> evicted = const [];
    final prevActiveId = state.activeTabId;

    // Optimistic 0ms UI update BEFORE touching SQLite or WebView snapshots!
    if (inSplitSecondary) {
      _syncPoolPins(state.activeTabId, tab.id, tabsOverride: tabs);
      if (!tab.isBlank) {
        evicted = _pool.touch(tab.id);
      }
      state = state.copyWith(
        tabs: tabs,
        splitSecondaryTabId: tab.id,
        splitFocusedSecondary: true,
        hotTabIds: _pool.mountedTabIds,
      );
    } else if (switchToTab) {
      _syncPoolPins(tab.id, state.splitSecondaryTabId, tabsOverride: tabs);
      if (!tab.isBlank) {
        evicted = _pool.touch(tab.id);
      }
      state = state.copyWith(
        activeSpaceId: targetSpaceId,
        tabs: tabs,
        activeTabId: tab.id,
        splitFocusedSecondary: false,
        hotTabIds: _pool.mountedTabIds,
        bottomPillCollapsed: false,
        findInPageOpen: false,
      );
      if (prevActiveId != null && !state.tabOverviewOpen) {
        unawaited(_captureScrollOffsetForTab(prevActiveId));
        unawaited(_captureThumbnailForTab(prevActiveId));
      }
    } else {
      state = state.copyWith(tabs: tabs);
    }

    if (evicted.isNotEmpty) {
      unawaited(_handleEvictions(evicted));
    }
    if (!tab.isPrivate) {
      await _enqueueDbWrite(() => _db.upsertTab(tab));
    }
    return tab;
  }

  Future<void> selectTab(
    String tabId, {
    bool inSecondaryPane = false,
    bool preserveCollapsed = false,
  }) async {
    final tab = state.tabById(tabId);
    if (tab == null) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    final updatedTab = tab.copyWith(
      isArchived: false,
      lastActiveAt: now,
      updatedAt: now,
    );

    final updatedTabs = [
      for (final t in state.tabs)
        if (t.id == tabId) updatedTab else t,
    ];

    List<EvictedPoolTab> evicted = const [];

    if (inSecondaryPane) {
      if (tabId == state.activeTabId) return;
      _syncPoolPins(state.activeTabId, tabId, tabsOverride: updatedTabs);
      if (!updatedTab.isBlank) {
        evicted = _pool.touch(tabId);
      }
      state = state.copyWith(
        tabs: updatedTabs,
        splitSecondaryTabId: tabId,
        splitFocusedSecondary: true,
        hotTabIds: _pool.mountedTabIds,
      );
    } else {
      final prevActiveId = state.activeTabId;
      final clearSplit = state.splitSecondaryTabId == tabId;
      _syncPoolPins(
        tabId,
        clearSplit ? null : state.splitSecondaryTabId,
        tabsOverride: updatedTabs,
      );
      if (!updatedTab.isBlank) {
        evicted = _pool.touch(tabId);
      }

      final targetSpace = state.spaces.firstWhere(
        (s) => s.id == tab.spaceId,
        orElse: () => state.activeSpace,
      );

      // Optimistic 0ms tab switch first — never block UI on SQLite or platform calls!
      state = state.copyWith(
        activeSpaceId: tab.spaceId,
        tabs: updatedTabs,
        activeTabId: tabId,
        clearSplitSecondary: clearSplit,
        splitFocusedSecondary: false,
        hotTabIds: _pool.mountedTabIds,
        bottomPillCollapsed:
            preserveCollapsed ? state.bottomPillCollapsed : false,
        findInPageOpen: false,
      );

      unawaited(_osBridge.setSecureFlag(targetSpace.isPrivate));
      if (prevActiveId != null &&
          prevActiveId != tabId &&
          !state.tabOverviewOpen) {
        unawaited(_captureScrollOffsetForTab(prevActiveId));
        unawaited(_captureThumbnailForTab(prevActiveId));
      }
    }

    if (evicted.isNotEmpty) {
      unawaited(_handleEvictions(evicted));
    }
    if (!updatedTab.isPrivate) {
      await _enqueueDbWrite(() => _db.upsertTab(updatedTab));
    }
  }

  Future<void> switchAdjacentTab(
    int delta, {
    bool acrossAllNonPrivateGroups = false,
  }) async {
    final visibleTabs = state.openTabs(useTabGroups: !acrossAllNonPrivateGroups);
    if (visibleTabs.length <= 1 || state.activeTabId == null) return;
    final idx = visibleTabs.indexWhere((t) => t.id == state.activeTabId);
    if (idx == -1) return;
    final nextIdx = (idx + delta).clamp(0, visibleTabs.length - 1);
    if (nextIdx != idx) {
      await selectTab(visibleTabs[nextIdx].id, preserveCollapsed: true);
    }
  }

  Future<void> selectTabByIndex(int zeroBasedIndex) async {
    final spaceTabs = state.activeSpaceTabs;
    if (zeroBasedIndex < 0 || zeroBasedIndex >= spaceTabs.length) return;
    await selectTab(spaceTabs[zeroBasedIndex].id);
  }

  Future<BrowserTab?> closeTab(
    String tabId, {
    bool fallBackAcrossNonPrivateGroups = false,
  }) async {
    final tab = state.tabById(tabId);
    if (tab == null) return null;

    _idleThumbTimers.remove(tabId)?.cancel();
    _lastThumbCaptureMs.remove(tabId);
    _liveScrollY.remove(tabId);
    final removedPool = _pool.remove(tabId);
    _sessions.remove(tabId);
    _hibernatedTabIds.remove(tabId);
    _tabCache?.remove(tabId);

    final closedStack = tab.isPrivate || tab.isBlank
        ? state.recentlyClosedTabs
        : [tab, ...state.recentlyClosedTabs].take(15).toList();

    var remaining = state.tabs.where((t) => t.id != tabId).toList();
    String? nextActiveId = state.activeTabId;
    String? nextSplitId = state.splitSecondaryTabId;
    String nextSpaceId = state.activeSpaceId;
    List<EvictedPoolTab> evicted = const [];

    if (nextSplitId == tabId) {
      nextSplitId = null;
    }

    if (nextActiveId == tabId) {
      var candidates = remaining
          .where((t) => t.spaceId == tab.spaceId && !t.isArchived)
          .toList();
      if (candidates.isEmpty &&
          fallBackAcrossNonPrivateGroups &&
          !tab.isPrivate) {
        candidates = remaining
            .where((t) => !t.isPrivate && !t.isArchived)
            .toList();
      }
      if (candidates.isEmpty) {
        nextActiveId = null;
        _syncPoolPins(null, nextSplitId, tabsOverride: remaining);
      } else {
        candidates.sort((a, b) => b.lastActiveAt.compareTo(a.lastActiveAt));
        nextActiveId = candidates.first.id;
        final nextTabModel = remaining.firstWhere((t) => t.id == nextActiveId);
        nextSpaceId = nextTabModel.spaceId;
        _syncPoolPins(nextActiveId, nextSplitId, tabsOverride: remaining);
        if (!nextTabModel.isBlank) {
          evicted = _pool.touch(nextActiveId);
        }
      }
    } else {
      _syncPoolPins(nextActiveId, nextSplitId, tabsOverride: remaining);
    }

    // Optimistic 0ms UI update first — close is instantaneous!
    state = state.copyWith(
      activeSpaceId: nextSpaceId,
      tabs: remaining,
      activeTabId: nextActiveId,
      clearActiveTab: nextActiveId == null,
      splitSecondaryTabId: nextSplitId,
      clearSplitSecondary: nextSplitId == null,
      splitFocusedSecondary:
          nextSplitId != null && state.splitFocusedSecondary,
      hotTabIds: _pool.mountedTabIds,
      recentlyClosedTabs: closedStack,
      findInPageOpen: false,
    );

    unawaited(_disposeKeepAlive(removedPool?.keepAlive));
    if (evicted.isNotEmpty) {
      unawaited(_handleEvictions(evicted));
    }
    if (!tab.isPrivate) {
      await _enqueueDbWrite(() => _db.deleteTab(tabId));
    }
    return tab;
  }

  Future<void> reopenLastClosedTab() async {
    if (state.recentlyClosedTabs.isEmpty) return;
    final restored = state.recentlyClosedTabs.first;
    final rest = state.recentlyClosedTabs.skip(1).toList();
    state = state.copyWith(recentlyClosedTabs: rest);
    await openNewTab(
      url: restored.url,
      spaceId: restored.spaceId,
      switchToTab: true,
    );
  }

  Future<void> closeAllPrivateTabs() async {
    final privateIds =
        state.tabs.where((t) => t.isPrivate).map((t) => t.id).toList();
    final removedEntries = _pool.removeAll(privateIds);
    for (final id in privateIds) {
      _sessions.remove(id);
      _hibernatedTabIds.remove(id);
      _tabCache?.remove(id);
    }
    for (final entry in removedEntries) {
      await _disposeKeepAlive(entry.keepAlive);
    }
    // Clear ephemeral WebView cookies/cache where supported
    try {
      await CookieManager.instance().deleteAllCookies();
    } catch (_) {}

    final remaining = state.tabs.where((t) => !t.isPrivate).toList();
    if (state.isPrivateSpaceActive) {
      _syncPoolPins(null, null, tabsOverride: remaining);
      state = state.copyWith(
        tabs: remaining,
        clearActiveTab: true,
        clearSplitSecondary: true,
        hotTabIds: _pool.mountedTabIds,
      );
    } else {
      _syncPoolPins(
        state.activeTabId,
        state.splitSecondaryTabId,
        tabsOverride: remaining,
      );
      state = state.copyWith(
        tabs: remaining,
        hotTabIds: _pool.mountedTabIds,
      );
    }
  }

  Future<void> togglePinTab(String tabId) async {
    final tab = state.tabById(tabId);
    if (tab == null) return;
    final updated = tab.copyWith(
      isPinned: !tab.isPinned,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    final nextTabs = [
      for (final t in state.tabs)
        if (t.id == tabId) updated else t,
    ];
    _syncPoolPins(
      state.activeTabId,
      state.splitSecondaryTabId,
      tabsOverride: nextTabs,
    );
    state = state.copyWith(tabs: nextTabs);
    if (!updated.isPrivate) {
      await _enqueueDbWrite(() => _db.upsertTab(updated));
    }
  }

  Future<void> clearArchivedTabs() async {
    await _db.clearArchivedTabs();
    state = state.copyWith(
      tabs: state.tabs.where((t) => !t.isArchived).toList(),
    );
  }

  // ---- Split View (iPad / Tablet) ----

  Future<void> toggleSplitView({String? secondaryTabId}) async {
    if (state.isSplitViewActive && secondaryTabId == null) {
      _syncPoolPins(state.activeTabId, null);
      state = state.copyWith(
        clearSplitSecondary: true,
        splitFocusedSecondary: false,
      );
      return;
    }

    if (secondaryTabId != null && secondaryTabId != state.activeTabId) {
      await selectTab(secondaryTabId, inSecondaryPane: true);
      return;
    }

    // Pick another tab in the active Space or open a fresh blank split tab
    final other = state.activeSpaceTabs
        .where((t) => t.id != state.activeTabId)
        .toList();
    if (other.isNotEmpty) {
      await selectTab(other.first.id, inSecondaryPane: true);
    } else {
      await openNewTab(inSplitSecondary: true);
    }
  }

  void setSplitFocus({required bool secondary}) {
    if (state.splitFocusedSecondary == secondary) return;
    state = state.copyWith(splitFocusedSecondary: secondary);
  }

  void setSplitRatio(double ratio) {
    state = state.copyWith(splitRatio: ratio.clamp(0.28, 0.72));
  }

  void swapSplitPanes() {
    if (!state.isSplitViewActive) return;
    final left = state.activeTabId;
    final right = state.splitSecondaryTabId;
    state = state.copyWith(
      activeTabId: right,
      splitSecondaryTabId: left,
      splitFocusedSecondary: !state.splitFocusedSecondary,
    );
  }

  void toggleSidebar() {
    state = state.copyWith(sidebarOpen: !state.sidebarOpen);
  }

  void setOmnibarOpen(bool open, {bool forNewTab = false}) {
    state = state.copyWith(
      omnibarOpen: open,
      omnibarForNewTab: open ? forNewTab : false,
      bottomPillCollapsed: open ? false : state.bottomPillCollapsed,
      tabletChromeMinimized: open ? false : state.tabletChromeMinimized,
    );
  }

  void setTabOverviewOpen(bool open) {
    if (state.tabOverviewOpen == open) return;
    state = state.copyWith(tabOverviewOpen: open);
  }

  Future<void> captureActiveTabSnapshot() =>
      _captureThumbnailForTab(state.activeTabId);

  Future<void> moveTabToGroup(String tabId, String targetGroupId) async {
    final tab = state.tabById(tabId);
    if (tab == null || tab.isPrivate || tab.spaceId == targetGroupId) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final moved = tab.copyWith(spaceId: targetGroupId, updatedAt: now);
    await _db.upsertTab(moved);
    state = state.copyWith(
      tabs: [for (final t in state.tabs) if (t.id == tabId) moved else t],
    );
  }

  void setBottomPillCollapsed(bool collapsed) {
    if (state.bottomPillCollapsed == collapsed) return;
    state = state.copyWith(bottomPillCollapsed: collapsed);
  }

  void setTabletChromeMinimized(bool minimized) {
    if (state.tabletChromeMinimized == minimized) return;
    state = state.copyWith(tabletChromeMinimized: minimized);
  }

  // ---- Navigation & Omnibar ----

  Future<void> navigateInput(
    String rawInput, {
    String? targetTabId,
    bool openInNewTab = false,
  }) async {
    final parsed = OmnibarParser.parse(
      rawInput: rawInput,
      engines: state.searchEngines,
    );

    if (parsed.targetUrl == 'marv://newtab') {
      setOmnibarOpen(true, forNewTab: true);
      return;
    }

    final tabId = openInNewTab ? null : (targetTabId ?? state.focusedTab?.id);
    if (tabId == null) {
      state = state.copyWith(omnibarOpen: false, omnibarForNewTab: false);
      await openNewTab(url: parsed.targetUrl, switchToTab: true);
      return;
    }

    await loadUrlInTab(tabId, parsed.targetUrl);
  }

  Future<void> loadUrlInTab(String tabId, String url) async {
    final tab = state.tabById(tabId);
    if (tab == null) return;

    final host = UrlUtils.extractHost(url);
    final savedSettings = state.siteSettings[host];
    final wasBlank = tab.isBlank;
    final alreadyHot = _pool.isHot(tabId);

    // Explicit navigation always starts at the top and is not a hibernation wake.
    _hibernatedTabIds.remove(tabId);

    await _updateTab(
      tabId,
      (t) => t.copyWith(
        url: url,
        title: t.title == 'New Tab' ? UrlUtils.displayDomain(url) : t.title,
        isLoading: true,
        progress: 0.08,
        isSecure: UrlUtils.isSecureUrl(url),
        blockedCount: 0,
        scrollX: 0,
        scrollY: 0,
        zoomScale: savedSettings?.zoomScale ?? 1.0,
        isDesktopMode: savedSettings?.desktopModeDefault ?? t.isDesktopMode,
        lastActiveAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );

    // Ensure non-blank tab enters the hot pool & allocates its KeepAlive token.
    _syncPoolPins(state.activeTabId, state.splitSecondaryTabId);
    final evicted = _pool.touch(tabId);
    await _handleEvictions(evicted);

    state = state.copyWith(
      omnibarOpen: false,
      bottomPillCollapsed: false,
      hotTabIds: _pool.mountedTabIds,
    );

    // If WebView is already mounted, command it directly; if transitioning from
    // blank StartPage or a hibernated slot, the newly mounted MarvWebViewHost
    // loads initialUrlRequest automatically.
    if (!wasBlank && alreadyHot) {
      await _sessions[tabId]?.loadUrl(url);
    }
  }

  Future<void> goBack({String? tabId}) async {
    await sessionFor(tabId ?? state.focusedTab?.id)?.goBack();
  }

  Future<void> goForward({String? tabId}) async {
    await sessionFor(tabId ?? state.focusedTab?.id)?.goForward();
  }

  Future<void> reloadOrStop({String? tabId}) async {
    final tab = tabId != null ? state.tabById(tabId) : state.focusedTab;
    if (tab == null) return;
    final session = sessionFor(tab.id);
    if (tab.isLoading) {
      await session?.stopLoading();
    } else {
      await session?.reload();
    }
  }

  // ---- WebView Event Callbacks ----

  Future<void> onWebViewNavigationStart(String tabId, String url) async {
    final host = UrlUtils.extractHost(url);
    final site = state.siteSettings[host];
    final waking = _hibernatedTabIds.contains(tabId);
    await _updateTab(
      tabId,
      (t) => t.copyWith(
        url: url,
        isLoading: true,
        progress: 0.1,
        isSecure: UrlUtils.isSecureUrl(url),
        blockedCount: 0,
        scrollX: waking ? t.scrollX : 0,
        scrollY: waking ? t.scrollY : 0,
        zoomScale: site?.zoomScale ?? 1.0,
      ),
    );
  }

  Future<void> onWebViewProgress(String tabId, int progress) async {
    final tab = state.tabById(tabId);
    if (tab == null) return;
    final nextProgress = (progress / 100.0).clamp(0.0, 1.0);
    final nextLoading = progress < 100;
    // Quantize intermediate progress ticks to avoid redundant Riverpod rebuilds
    if (tab.isLoading == nextLoading &&
        nextProgress < 1.0 &&
        (nextProgress - tab.progress).abs() < 0.08) {
      return;
    }
    await _updateTab(
      tabId,
      (t) => t.copyWith(
        progress: nextProgress,
        isLoading: nextLoading,
      ),
      persist: false,
    );
  }

  Future<void> onWebViewLoadStop({
    required String tabId,
    required String url,
    required String? title,
    required bool canGoBack,
    required bool canGoForward,
  }) async {
    final tab = state.tabById(tabId);
    if (tab == null) return;

    final resolvedTitle = (title != null && title.trim().isNotEmpty)
        ? title.trim()
        : UrlUtils.displayDomain(url);

    await _updateTab(
      tabId,
      (t) => t.copyWith(
        url: url,
        title: resolvedTitle,
        isLoading: false,
        progress: 1.0,
        canGoBack: canGoBack,
        canGoForward: canGoForward,
        isSecure: UrlUtils.isSecureUrl(url),
        faviconUrl: t.faviconUrl ?? UrlUtils.fallbackFaviconUrl(url),
      ),
    );

    // Apply persisted per-domain zoom if customized
    final host = UrlUtils.extractHost(url);
    final zoom = state.zoomForHost(host);
    if ((zoom - 1.0).abs() > 0.01) {
      unawaited(_sessions[tabId]?.applyTextZoom(zoom));
    }

    // Record visit in History, warm Quick-Read cache, and schedule a lazy
    // background thumbnail capture so Window Deck cards are pre-rendered!
    if (!tab.isPrivate) {
      unawaited(
        _enqueueDbWrite(
          () => _db.recordVisit(
            url: url,
            title: resolvedTitle,
            faviconUrl: state.tabById(tabId)?.faviconUrl,
          ),
        ),
      );
      if (_tabCache != null) {
        unawaited(_warmTabContentCache(tabId, resolvedTitle, url));
      }
      _scheduleIdleThumbnail(tabId);
    }
  }

  void _scheduleIdleThumbnail(String tabId) {
    _idleThumbTimers.remove(tabId)?.cancel();
    _idleThumbTimers[tabId] = Timer(const Duration(milliseconds: 550), () {
      _idleThumbTimers.remove(tabId);
      if (!mounted || state.activeTabId != tabId || state.tabOverviewOpen) {
        return;
      }
      unawaited(_captureThumbnailForTab(tabId, force: true));
    });
  }

  Future<void> _warmTabContentCache(
    String tabId,
    String title,
    String url,
  ) async {
    try {
      final ctx = await _sessions[tabId]?.getPageContext(maxChars: 12000);
      if (ctx != null && ctx.textExcerpt.isNotEmpty) {
        _tabCache?.put(
          tabId: tabId,
          title: ctx.title.isNotEmpty ? ctx.title : title,
          url: ctx.url.isNotEmpty ? ctx.url : url,
          text: ctx.textExcerpt,
          isPrivate: false,
        );
      }
    } catch (_) {}
  }

  Future<void> onWebViewTitleChanged(String tabId, String title) async {
    if (title.trim().isEmpty) return;
    await _updateTab(tabId, (t) => t.copyWith(title: title.trim()));
  }

  Future<void> onBridgeMessage(
    String tabId,
    String type,
    Map<dynamic, dynamic> payload,
  ) async {
    switch (type) {
      case 'themeColor':
        final hex = payload['hex'] as String?;
        final bottomHex = payload['bottomHex'] as String?;
        await _updateTab(
          tabId,
          (t) => t.copyWith(
            themeColorHex: hex,
            clearThemeColor: hex == null,
            bottomColorHex: bottomHex,
            clearBottomColor: bottomHex == null,
          ),
          persist: false,
        );
      case 'metadata':
        final fav = payload['faviconUrl'] as String?;
        final title = payload['title'] as String?;
        await _updateTab(
          tabId,
          (t) => t.copyWith(
            faviconUrl: (fav != null && fav.isNotEmpty) ? fav : t.faviconUrl,
            title: (title != null && title.trim().isNotEmpty)
                ? title.trim()
                : t.title,
          ),
          persist: false,
        );
      case 'scroll':
        if (tabId != state.activeTabId) return;
        final y = (payload['y'] as num? ?? 0).round();
        // Keep live scrollY out of Riverpod state (zero UI rebuilds while scrolling!)
        _liveScrollY[tabId] = y;
        final minimize = payload['minimize'];
        if (minimize is bool) {
          setTabletChromeMinimized(minimize);
        } else {
          final delta = (payload['delta'] as num? ?? 0).toDouble();
          final atTop = payload['atTop'] == true || y <= 12;
          if (atTop || delta < -14) {
            setTabletChromeMinimized(false);
          } else if (y > 54 && delta > 12) {
            setTabletChromeMinimized(true);
          }
        }
      case 'selection':
        final text = payload['text'] as String? ?? '';
        if (text != state.activeSelectionText) {
          state = state.copyWith(activeSelectionText: text);
        }
    }
  }

  void incrementBlockedRequest(String tabId) {
    final tab = state.tabById(tabId);
    if (tab == null) return;
    state = state.copyWith(
      tabs: [
        for (final t in state.tabs)
          if (t.id == tabId) t.copyWith(blockedCount: t.blockedCount + 1) else t,
      ],
    );
  }

  // ---- Page Utilities: Find in Page, Desktop Mode, Zoom, Shield ----

  void openFindInPage() {
    state = state.copyWith(
      findInPageOpen: true,
      findQuery: '',
      findActiveMatch: 0,
      findTotalMatches: 0,
      bottomPillCollapsed: false,
    );
  }

  Future<void> closeFindInPage() async {
    await focusedSession?.clearFind();
    state = state.copyWith(
      findInPageOpen: false,
      findQuery: '',
      findActiveMatch: 0,
      findTotalMatches: 0,
    );
  }

  Future<void> updateFindQuery(String query) async {
    state = state.copyWith(findQuery: query);
    await focusedSession?.findAll(query);
  }

  Future<void> findNext({bool forward = true}) async {
    await focusedSession?.findNext(forward: forward);
  }

  void onFindResult(int activeOrdinal, int totalMatches) {
    state = state.copyWith(
      findActiveMatch: totalMatches > 0 ? activeOrdinal + 1 : 0,
      findTotalMatches: totalMatches,
    );
  }

  Future<void> toggleDesktopMode({String? tabId}) async {
    final tab = tabId != null ? state.tabById(tabId) : state.focusedTab;
    if (tab == null || tab.isBlank) return;
    final next = !tab.isDesktopMode;
    await _updateTab(tab.id, (t) => t.copyWith(isDesktopMode: next));
    await _sessions[tab.id]?.setDesktopMode(next);
  }

  Future<void> setPageZoom(double scale, {String? tabId}) async {
    final tab = tabId != null ? state.tabById(tabId) : state.focusedTab;
    if (tab == null || tab.isBlank) return;
    final clamped = (scale.clamp(0.5, 2.0) * 10).round() / 10.0;
    final host = UrlUtils.extractHost(tab.url);

    await _updateTab(tab.id, (t) => t.copyWith(zoomScale: clamped));
    await _sessions[tab.id]?.applyTextZoom(clamped);

    if (host.isNotEmpty) {
      final existing = state.siteSettings[host] ??
          SiteSettings(
            domain: host,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          );
      final updated = existing.copyWith(
        zoomScale: clamped,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      await _db.upsertSiteSettings(updated);
      state = state.copyWith(
        siteSettings: {...state.siteSettings, host: updated},
      );
    }
  }

  Future<void> toggleSiteShield(String host) async {
    if (host.isEmpty) return;
    final lower = host.toLowerCase();
    final existing = state.siteSettings[lower] ??
        SiteSettings(
          domain: lower,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        );
    final updated = existing.copyWith(
      adblockEnabled: !existing.adblockEnabled,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _db.upsertSiteSettings(updated);
    final nextMap = {...state.siteSettings, lower: updated};
    state = state.copyWith(siteSettings: nextMap);

    // Sync native content blockers dynamically on active session (iOS & Android) & reload
    if (Platform.isIOS || Platform.isAndroid) {
      final allowed = nextMap.values
          .where((s) => !s.adblockEnabled)
          .map((s) => s.domain)
          .toSet();
      final blockers = Platform.isIOS
          ? _adblock.buildIosContentBlockers(
              globalEnabled: state.appSettings.adblockGlobalEnabled,
              allowedDomains: allowed,
            )
          : _adblock.buildAndroidContentBlockers(
              globalEnabled: state.appSettings.adblockGlobalEnabled,
              allowedDomains: allowed,
            );
      await focusedSession?.webViewController.setSettings(
        settings: InAppWebViewSettings(contentBlockers: blockers),
      );
    }
    await focusedSession?.reload();
  }

  // ---- Bookmarks, Favorites, Reading List, History ----

  bool isBookmarked(String url) =>
      url.isNotEmpty && state.bookmarks.any((b) => !b.isFolder && b.url == url);

  Future<void> toggleBookmarkForFocusedTab({bool asFavorite = false}) async {
    final tab = state.focusedTab;
    if (tab == null || tab.isBlank) return;
    final existing = state.bookmarks
        .where((b) => !b.isFolder && b.url == tab.url)
        .toList();
    if (existing.isNotEmpty && !asFavorite) {
      await _db.deleteBookmark(existing.first.id);
    } else {
      final now = DateTime.now().millisecondsSinceEpoch;
      final item = BookmarkItem(
        id: existing.isNotEmpty ? existing.first.id : _uuid.v4(),
        spaceId: state.isPrivateSpaceActive
            ? MarvDatabase.personalSpaceId
            : state.activeSpaceId,
        title: tab.title,
        url: tab.url,
        isFavorite: asFavorite || (existing.firstOrNull?.isFavorite ?? false),
        faviconUrl: tab.faviconUrl,
        sortOrder: state.bookmarks.length,
        createdAt: existing.firstOrNull?.createdAt ?? now,
        updatedAt: now,
      );
      await _db.upsertBookmark(item);
    }
    state = state.copyWith(bookmarks: await _db.getBookmarks());
  }

  Future<void> addBookmarkFolder(String title) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final folder = BookmarkItem(
      id: _uuid.v4(),
      title: title.trim(),
      isFolder: true,
      sortOrder: 0,
      createdAt: now,
      updatedAt: now,
    );
    await _db.upsertBookmark(folder);
    state = state.copyWith(bookmarks: await _db.getBookmarks());
  }

  Future<void> saveBookmark(BookmarkItem item) async {
    await _db.upsertBookmark(item);
    state = state.copyWith(bookmarks: await _db.getBookmarks());
  }

  Future<void> deleteBookmark(String id) async {
    await _db.deleteBookmark(id);
    state = state.copyWith(bookmarks: await _db.getBookmarks());
  }

  Future<ReadingListItem?> saveFocusedTabToReadingList() async {
    final tab = state.focusedTab;
    if (tab == null || tab.isBlank) return null;
    final ctx = await focusedSession?.getPageContext(maxChars: 300);
    final excerpt = (ctx?.description.isNotEmpty == true)
        ? ctx!.description
        : (ctx?.textExcerpt ?? '');
    final saved = await _db.saveToReadingList(
      url: tab.url,
      title: tab.title,
      excerpt: excerpt.length > 220 ? '${excerpt.substring(0, 220)}…' : excerpt,
      faviconUrl: tab.faviconUrl,
    );
    state = state.copyWith(readingList: await _db.getReadingList());
    return saved;
  }

  Future<void> toggleReadingListRead(ReadingListItem item) async {
    await _db.setReadingListRead(item.id, !item.isRead);
    state = state.copyWith(readingList: await _db.getReadingList());
  }

  Future<void> deleteReadingListItem(String id) async {
    await _db.deleteReadingListItem(id);
    state = state.copyWith(readingList: await _db.getReadingList());
  }

  Future<List<HistoryEntry>> searchHistory(String query) =>
      _db.getHistory(query: query);

  Future<void> deleteHistoryEntry(String id) => _db.deleteHistoryEntry(id);

  Future<void> clearHistory({Duration? within}) async {
    final since = within == null
        ? null
        : DateTime.now().subtract(within).millisecondsSinceEpoch;
    await _db.clearHistorySince(since);
  }

  // ---- Search Engines & App Settings ----

  Future<void> setDefaultSearchEngine(String engineId) async {
    await _db.setDefaultSearchEngine(engineId);
    state = state.copyWith(searchEngines: await _db.getSearchEngines());
  }

  Future<void> upsertSearchEngine(SearchEngineConfig engine) async {
    await _db.upsertSearchEngine(engine);
    state = state.copyWith(searchEngines: await _db.getSearchEngines());
  }

  Future<void> deleteSearchEngine(String engineId) async {
    await _db.deleteSearchEngine(engineId);
    state = state.copyWith(searchEngines: await _db.getSearchEngines());
  }

  Future<void> updateAppSettings(AppSettings next) async {
    await _db.saveAppSettings(next);
    state = state.copyWith(appSettings: next);
  }

  /// Reloads all persistent collections after a JSON Backup, Browser Import, or Wi-Fi Transfer.
  Future<void> reloadAfterBackupImport() async {
    final spaces = await _db.getSpaces();
    final persistedTabs = await _db.getPersistedTabs(includeArchived: true);
    final bookmarks = await _db.getBookmarks();
    final readingList = await _db.getReadingList();
    final searchEngines = await _db.getSearchEngines();
    final siteList = await _db.getAllSiteSettings();

    // Preserve any active ephemeral private tabs alongside reloaded persisted tabs
    final privateTabs = state.tabs.where((t) => t.isPrivate).toList();
    final mergedTabs = [...persistedTabs, ...privateTabs];
    for (final t in persistedTabs) {
      if (!t.isBlank && !_pool.isHot(t.id)) {
        _hibernatedTabIds.add(t.id);
      }
    }

    state = state.copyWith(
      spaces: spaces,
      tabs: mergedTabs,
      bookmarks: bookmarks,
      readingList: readingList,
      searchEngines: searchEngines,
      siteSettings: {for (final s in siteList) s.domain.toLowerCase(): s},
    );
  }

  // ---- Internal Helpers ----

  void _syncPoolPins(
    String? primaryId,
    String? secondaryId, {
    List<BrowserTab>? tabsOverride,
  }) {
    final activePanes = <String>[
      ?primaryId,
      ?secondaryId,
    ];
    _pool.setPinnedTabs(activePanes);

    final sourceTabs = tabsOverride ?? state.tabs;
    _pool.setUserPinnedTabs(
      sourceTabs.where((t) => t.isPinned && !t.isBlank).map((t) => t.id),
    );
  }

  Future<void> _handleEvictions(List<EvictedPoolTab> evicted) async {
    for (final entry in evicted) {
      final id = entry.tabId;
      await _captureScrollOffsetForTab(id);
      await _captureThumbnailForTab(id);
      _sessions.remove(id);
      final tab = state.tabById(id);
      if (tab != null && !tab.isBlank) {
        _hibernatedTabIds.add(id);
      }
      await _disposeKeepAlive(entry.keepAlive);
    }
  }

  Future<void> _disposeKeepAlive(InAppWebViewKeepAlive? token) async {
    if (token == null) return;
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      await InAppWebViewController.disposeKeepAlive(token);
    } catch (_) {}
  }

  Future<void> _captureScrollOffsetForTab(String? tabId) async {
    if (!mounted || tabId == null) return;
    final tab = state.tabById(tabId);
    if (tab == null || tab.isBlank) return;
    final offset = await _sessions[tabId]?.getScrollOffset();
    if (!mounted) return;
    if (offset != null && (offset.x != tab.scrollX || offset.y != tab.scrollY)) {
      await _updateTab(
        tabId,
        (t) => t.copyWith(scrollX: offset.x, scrollY: offset.y),
      );
    }
  }

  Future<void> _captureThumbnailForTab(
    String? tabId, {
    bool force = false,
  }) async {
    if (!mounted || tabId == null) return;
    final tab = state.tabById(tabId);
    if (tab == null || tab.isBlank || tab.isPrivate) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = _lastThumbCaptureMs[tabId] ?? 0;
    if (!force &&
        hasVerifiedSnapshot(tab.snapshotPath) &&
        now - last < 8000) {
      return;
    }
    _lastThumbCaptureMs[tabId] = now;
    final path = await _sessions[tabId]?.captureThumbnailToFile();
    if (!mounted) return;
    if (path != null) {
      _verifiedSnapshotPaths.add(path);
      // Evict stale Flutter image cache entry for this tab's thumbnail file
      FileImage(File(path)).evict();
      await _updateTab(tabId, (t) => t.copyWith(snapshotPath: path));
    }
  }

  Future<void> _updateTab(
    String tabId,
    BrowserTab Function(BrowserTab) transform, {
    bool persist = true,
  }) async {
    if (!mounted) return;
    BrowserTab? updated;
    final nextTabs = [
      for (final t in state.tabs)
        if (t.id == tabId)
          (updated = transform(t).copyWith(
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ))
        else
          t,
    ];
    state = state.copyWith(tabs: nextTabs);
    if (persist && updated != null && !updated.isPrivate) {
      final toSave = updated;
      await _enqueueDbWrite(() => _db.upsertTab(toSave));
    }
  }

  @override
  void dispose() {
    _incomingUrlSub?.cancel();
    for (final t in _idleThumbTimers.values) {
      t.cancel();
    }
    _idleThumbTimers.clear();
    final remaining = _pool.removeAll(_pool.mountedTabIds.toList());
    for (final entry in remaining) {
      unawaited(_disposeKeepAlive(entry.keepAlive));
    }
    super.dispose();
  }
}
