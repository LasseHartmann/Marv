import 'dart:collection';

/// LRU Hot WebView Pool that caps simultaneously mounted native WebViews
/// (default: 5 on phones, 8 on iPads/tablets) to prevent mobile OOM crashes
/// while keeping recent and pinned tabs instant.
class TabPoolManager {
  TabPoolManager({this.maxHotTabs = 5});

  int maxHotTabs;

  /// Ordered from oldest (least-recently-used) to newest (most-recently-used).
  final LinkedHashSet<String> _hotOrder = LinkedHashSet<String>();
  final Set<String> _pinnedIds = <String>{};

  List<String> get hotTabIds => List.unmodifiable(_hotOrder);
  bool isHot(String tabId) => _hotOrder.contains(tabId);
  int get hotCount => _hotOrder.length;

  void updateCapacity(int capacity) {
    maxHotTabs = capacity < 2 ? 2 : capacity;
  }

  /// Marks tabs that must never be evicted (e.g. visible Split View panes,
  /// active tab, or tabs playing media).
  void setPinnedTabs(Iterable<String> tabIds) {
    _pinnedIds
      ..clear()
      ..addAll(tabIds);
  }

  /// Activates [tabId] in the hot pool and returns any evicted tab IDs that
  /// should hibernate (snapshot + dispose native WebView).
  List<String> touch(String tabId) {
    _hotOrder.remove(tabId);
    _hotOrder.add(tabId);
    return _evictOverflow(protectedId: tabId);
  }

  /// Removes a closed tab from the pool.
  void remove(String tabId) {
    _hotOrder.remove(tabId);
    _pinnedIds.remove(tabId);
  }

  /// Removes all tabs belonging to a given set (e.g. closing Private Space).
  void removeAll(Iterable<String> tabIds) {
    for (final id in tabIds) {
      _hotOrder.remove(id);
      _pinnedIds.remove(id);
    }
  }

  List<String> _evictOverflow({String? protectedId}) {
    final evicted = <String>[];
    if (_hotOrder.length <= maxHotTabs) return evicted;

    final candidates = _hotOrder
        .where((id) => id != protectedId && !_pinnedIds.contains(id))
        .toList();
    for (final id in candidates) {
      if (_hotOrder.length <= maxHotTabs) break;
      _hotOrder.remove(id);
      evicted.add(id);
    }
    return evicted;
  }
}
