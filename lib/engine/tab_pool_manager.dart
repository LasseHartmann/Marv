import 'dart:collection';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Represents a tab removed or evicted from the hot WebView pool along with
/// its native [InAppWebViewKeepAlive] token so the caller can dispose native
/// Chromium / WKWebView resources cleanly without leaking RAM.
class EvictedPoolTab {
  const EvictedPoolTab({
    required this.tabId,
    required this.keepAlive,
  });

  final String tabId;
  final InAppWebViewKeepAlive? keepAlive;
}

/// Stable-order LRU Hot WebView Pool backed by native [InAppWebViewKeepAlive]
/// tokens (default: 8 live web tabs on phones, 12 on iPads/tablets).
///
/// Key invariants:
/// 1. [mountedTabIds] keeps **stable insertion order** so Flutter's `Stack`
///    never reorders native PlatformView children when switching tabs.
/// 2. [_lruOrder] tracks recency internally so LRU eviction still hibernates
///    the least-recently-used tab beyond [maxHotTabs].
/// 3. Active visible panes ([_activePaneIds]) are never evicted; user-pinned
///    tabs ([_userPinnedIds]) are evicted only after all unpinned candidates.
/// 4. Every hot tab owns exactly one [InAppWebViewKeepAlive] token until it is
///    explicitly evicted, closed, or trimmed under OS memory pressure.
class TabPoolManager {
  TabPoolManager({this.maxHotTabs = 8});

  int maxHotTabs;

  /// Ordered from oldest (least-recently-used) to newest (most-recently-used).
  final LinkedHashSet<String> _lruOrder = LinkedHashSet<String>();

  /// Stable insertion order for Flutter's Stack children (never reorders on switch).
  final List<String> _mountOrder = <String>[];

  /// Currently visible pane IDs (active tab + Split View secondary): never evicted.
  final Set<String> _activePaneIds = <String>{};

  /// User-pinned tab IDs: evicted only after all unpinned tabs.
  final Set<String> _userPinnedIds = <String>{};

  /// Native KeepAlive token owned by each hot tab.
  final Map<String, InAppWebViewKeepAlive> _keepAlives =
      <String, InAppWebViewKeepAlive>{};

  /// Stable mount order for UI Stack rendering (never shifts on tab switch).
  List<String> get mountedTabIds => List.unmodifiable(_mountOrder);

  /// Recency order (oldest -> newest), useful for diagnostics and tests.
  List<String> get hotTabIds => List.unmodifiable(_lruOrder);

  bool isHot(String tabId) => _lruOrder.contains(tabId);
  int get hotCount => _lruOrder.length;

  InAppWebViewKeepAlive? keepAliveFor(String tabId) => _keepAlives[tabId];

  void updateCapacity(int capacity) {
    maxHotTabs = capacity < 2 ? 2 : capacity;
  }

  /// Marks currently visible panes that must never be evicted (active tab,
  /// Split View secondary pane).
  void setPinnedTabs(Iterable<String> tabIds) {
    _activePaneIds
      ..clear()
      ..addAll(tabIds);
  }

  /// Marks user-pinned tabs so they survive LRU eviction ahead of normal tabs.
  void setUserPinnedTabs(Iterable<String> tabIds) {
    _userPinnedIds
      ..clear()
      ..addAll(tabIds);
  }

  /// Activates a non-blank web [tabId] in the hot pool, allocating a native
  /// [InAppWebViewKeepAlive] if it is newly mounted, and returns any evicted
  /// tabs that should be snapshotted and disposed.
  List<EvictedPoolTab> touch(String tabId) {
    final alreadyHot = _lruOrder.remove(tabId);
    _lruOrder.add(tabId);
    if (!alreadyHot) {
      _mountOrder.add(tabId);
      _keepAlives.putIfAbsent(tabId, InAppWebViewKeepAlive.new);
    }
    return _evictTo(maxHotTabs, protectedId: tabId);
  }

  /// Removes a closed or reset-to-blank tab from the pool, returning its
  /// keepAlive token for native disposal if it was hot.
  EvictedPoolTab? remove(String tabId) {
    final removedLru = _lruOrder.remove(tabId);
    _mountOrder.remove(tabId);
    _activePaneIds.remove(tabId);
    _userPinnedIds.remove(tabId);
    final token = _keepAlives.remove(tabId);
    if (!removedLru && token == null) return null;
    return EvictedPoolTab(tabId: tabId, keepAlive: token);
  }

  /// Removes all tabs in [tabIds] (e.g. closing Private Space or deleting a group).
  List<EvictedPoolTab> removeAll(Iterable<String> tabIds) {
    final evicted = <EvictedPoolTab>[];
    for (final id in tabIds) {
      final entry = remove(id);
      if (entry != null) evicted.add(entry);
    }
    return evicted;
  }

  /// Trims the hot pool down to at most [targetCount] live tabs under OS
  /// memory pressure, never evicting active visible panes.
  List<EvictedPoolTab> trimTo(int targetCount) {
    final safeTarget = targetCount < 1 ? 1 : targetCount;
    return _evictTo(safeTarget);
  }

  List<EvictedPoolTab> _evictTo(int limit, {String? protectedId}) {
    final evicted = <EvictedPoolTab>[];
    if (_lruOrder.length <= limit) return evicted;

    // Tier 1: Evict oldest non-active, non-user-pinned tabs first.
    final normalCandidates = _lruOrder
        .where((id) =>
            id != protectedId &&
            !_activePaneIds.contains(id) &&
            !_userPinnedIds.contains(id))
        .toList();
    for (final id in normalCandidates) {
      if (_lruOrder.length <= limit) break;
      evicted.add(_evictSingle(id));
    }

    // Tier 2: If still over limit, evict oldest user-pinned (non-active) tabs.
    if (_lruOrder.length > limit) {
      final pinnedCandidates = _lruOrder
          .where((id) =>
              id != protectedId &&
              !_activePaneIds.contains(id) &&
              _userPinnedIds.contains(id))
          .toList();
      for (final id in pinnedCandidates) {
        if (_lruOrder.length <= limit) break;
        evicted.add(_evictSingle(id));
      }
    }
    return evicted;
  }

  EvictedPoolTab _evictSingle(String id) {
    _lruOrder.remove(id);
    _mountOrder.remove(id);
    final token = _keepAlives.remove(id);
    return EvictedPoolTab(tabId: id, keepAlive: token);
  }
}
