import 'package:flutter_test/flutter_test.dart';
import 'package:marv/engine/tab_pool_manager.dart';

void main() {
  group('TabPoolManager', () {
    test('evicts least-recently-used unpinned tab beyond capacity', () {
      final pool = TabPoolManager(maxHotTabs: 3);
      pool.setPinnedTabs(['t3']);

      expect(pool.touch('t1'), isEmpty);
      expect(pool.touch('t2'), isEmpty);
      expect(pool.touch('t3'), isEmpty);

      // Promote t1 so t2 becomes LRU
      expect(pool.touch('t1'), isEmpty);

      // Adding t4 should evict t2 (not pinned t3, not MRU t1)
      final evicted = pool.touch('t4');
      expect(evicted, ['t2']);
      expect(pool.hotTabIds, ['t3', 't1', 't4']);
    });

    test('never evicts pinned Split View panes', () {
      final pool = TabPoolManager(maxHotTabs: 2);
      pool.setPinnedTabs(['left', 'right']);
      pool.touch('left');
      pool.touch('right');

      // Touching third tab leaves pinned tabs intact
      final evicted = pool.touch('extra');
      expect(evicted, isEmpty);
      expect(pool.isHot('left'), isTrue);
      expect(pool.isHot('right'), isTrue);
    });
  });
}
