import 'package:flutter_test/flutter_test.dart';
import 'package:marv/engine/tab_pool_manager.dart';

void main() {
  group('TabPoolManager', () {
    test('keeps stable mountedTabIds order while tracking LRU eviction separately', () {
      final pool = TabPoolManager(maxHotTabs: 3);
      pool.setPinnedTabs(['t3']);

      expect(pool.touch('t1'), isEmpty);
      expect(pool.touch('t2'), isEmpty);
      expect(pool.touch('t3'), isEmpty);

      final t1Token = pool.keepAliveFor('t1');
      final t2Token = pool.keepAliveFor('t2');
      expect(t1Token, isNotNull);
      expect(t2Token, isNotNull);

      // Promote t1 so t2 becomes LRU, WITHOUT reordering mountedTabIds!
      expect(pool.touch('t1'), isEmpty);
      expect(pool.mountedTabIds, ['t1', 't2', 't3']);
      expect(pool.hotTabIds, ['t2', 't3', 't1']);
      expect(identical(pool.keepAliveFor('t1'), t1Token), isTrue);

      // Adding t4 should evict t2 (not active-pane t3, not MRU t1) and return its keepAlive
      final evicted = pool.touch('t4');
      expect(evicted.map((e) => e.tabId).toList(), ['t2']);
      expect(identical(evicted.first.keepAlive, t2Token), isTrue);
      expect(pool.keepAliveFor('t2'), isNull);
      expect(pool.mountedTabIds, ['t1', 't3', 't4']);
      expect(pool.hotTabIds, ['t3', 't1', 't4']);
    });

    test('never evicts pinned Split View panes', () {
      final pool = TabPoolManager(maxHotTabs: 2);
      pool.setPinnedTabs(['left', 'right']);
      pool.touch('left');
      pool.touch('right');

      // Touching third tab leaves active panes intact
      final evicted = pool.touch('extra');
      expect(evicted, isEmpty);
      expect(pool.isHot('left'), isTrue);
      expect(pool.isHot('right'), isTrue);
    });

    test('evicts normal unpinned tabs before user-pinned tabs', () {
      final pool = TabPoolManager(maxHotTabs: 3);
      pool.setUserPinnedTabs(['pinned1']);

      pool.touch('pinned1'); // oldest, but user-pinned
      pool.touch('normal1'); // second oldest, unpinned
      pool.touch('normal2'); // newest

      final evicted = pool.touch('normal3');
      expect(evicted.map((e) => e.tabId).toList(), ['normal1']);
      expect(pool.isHot('pinned1'), isTrue);
      expect(pool.mountedTabIds, ['pinned1', 'normal2', 'normal3']);
    });

    test('trimTo sheds oldest background tabs under memory pressure without touching active panes', () {
      final pool = TabPoolManager(maxHotTabs: 8);
      for (var i = 1; i <= 6; i++) {
        pool.touch('t$i');
      }
      pool.setPinnedTabs(['t6']);

      final trimmed = pool.trimTo(3);
      expect(trimmed.map((e) => e.tabId).toList(), ['t1', 't2', 't3']);
      expect(trimmed.every((e) => e.keepAlive != null), isTrue);
      expect(pool.mountedTabIds, ['t4', 't5', 't6']);
      expect(pool.isHot('t6'), isTrue);
    });

    test('remove returns keepAlive token and clears slot cleanly', () {
      final pool = TabPoolManager(maxHotTabs: 4);
      pool.touch('a');
      final token = pool.keepAliveFor('a');

      final removed = pool.remove('a');
      expect(removed?.tabId, 'a');
      expect(identical(removed?.keepAlive, token), isTrue);
      expect(pool.isHot('a'), isFalse);
      expect(pool.mountedTabIds, isEmpty);
    });
  });
}
