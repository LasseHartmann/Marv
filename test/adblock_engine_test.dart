import 'package:flutter_test/flutter_test.dart';
import 'package:marv/features/adblock/adblock_engine.dart';

void main() {
  group('AdblockEngine', () {
    late AdblockEngine engine;

    setUp(() {
      engine = AdblockEngine();
      engine.loadDomainsFromString('''
# comment
doubleclick.net
google-analytics.com
taboola.com
''');
    });

    test('blocks exact and subdomain tracker requests on third-party sites', () {
      expect(
        engine.shouldBlockRequest(
          requestUrl: 'https://ad.doubleclick.net/pixel.js',
          pageHost: 'news.example.com',
          shieldEnabledForSite: true,
        ),
        isTrue,
      );
      expect(
        engine.shouldBlockRequest(
          requestUrl: 'https://www.google-analytics.com/g/collect',
          pageHost: 'news.example.com',
          shieldEnabledForSite: true,
        ),
        isTrue,
      );
    });

    test('allows normal content and respects per-site Shield disable', () {
      expect(
        engine.shouldBlockRequest(
          requestUrl: 'https://cdn.example.com/app.js',
          pageHost: 'news.example.com',
          shieldEnabledForSite: true,
        ),
        isFalse,
      );
      expect(
        engine.shouldBlockRequest(
          requestUrl: 'https://ad.doubleclick.net/pixel.js',
          pageHost: 'news.example.com',
          shieldEnabledForSite: false,
        ),
        isFalse,
      );
    });

    test('never blocks first-party site itself', () {
      expect(
        engine.shouldBlockRequest(
          requestUrl: 'https://cdn.taboola.com/main.js',
          pageHost: 'taboola.com',
          shieldEnabledForSite: true,
        ),
        isFalse,
      );
    });

    test('builds native Android ContentBlocker regex rules cleanly', () {
      final blockers = engine.buildAndroidContentBlockers(
        globalEnabled: true,
        allowedDomains: {'example.com'},
      );
      expect(blockers, hasLength(1));
      final pattern = RegExp(
        blockers.first.trigger.urlFilter,
        caseSensitive: false,
      );
      expect(pattern.hasMatch('https://ad.doubleclick.net/pixel.js'), isTrue);
      expect(pattern.hasMatch('http://taboola.com?x=1'), isTrue);
      expect(pattern.hasMatch('https://example.com/app.js'), isFalse);
      expect(
        blockers.first.trigger.unlessTopUrl,
        containsAll(['https://example.com', 'https://www.example.com']),
      );
      expect(
        engine.buildAndroidContentBlockers(globalEnabled: false),
        isEmpty,
      );
    });
  });
}
