import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:marv/core/database/marv_database.dart';
import 'package:marv/features/adblock/adblock_engine.dart';
import 'package:marv/features/wear/wear_browser_controller.dart';
import 'package:marv/features/wear/wear_web_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  group('WearWebEngine', () {
    late WearWebEngine engine;

    setUp(() {
      final adblock = AdblockEngine()
        ..loadDomainsFromString('doubleclick.net\nads.tracker.example');
      engine = WearWebEngine(adblock: adblock);
    });

    test('parses article HTML into clean OLED reader blocks, links, forms & images', () {
      const html = '''
        <html>
          <head>
            <title>Pixel Watch Guide</title>
            <meta name="theme-color" content="#3E63DD" />
          </head>
          <body>
            <div class="cookie-banner">Accept all cookies!</div>
            <form method="get" action="/search">
              <input type="search" name="q" placeholder="Search docs" />
            </form>
            <article>
              <h1>Wear OS 7.1 Overview</h1>
              <p>Read articles comfortably on <a href="/watch">Pixel Watch 5</a> with the rotary crown.</p>
              <h2>Highlights</h2>
              <ul>
                <li>120 FPS rotary scrolling</li>
                <li>Pure OLED black canvas</li>
              </ul>
              <img src="/images/watch.jpg" width="300" height="300" alt="Watch photo" />
              <img src="/pixel.gif" width="1" height="1" />
              <table>
                <tr><th>Model</th><th>Resolution</th></tr>
                <tr><td>45mm</td><td>456x456</td></tr>
              </table>
            </article>
            <script>console.log("bad");</script>
          </body>
        </html>
      ''';

      final doc = engine.parseHtml(
        url: 'https://docs.example.com/wear/guide',
        html: html,
      );

      expect(doc.title, 'Pixel Watch Guide');
      expect(doc.domain, 'docs.example.com');
      expect(doc.themeColorHex, '#3E63DD');
      expect(doc.plainText, isNot(contains('Accept all cookies')));
      expect(doc.plainText, isNot(contains('console.log')));

      expect(
        doc.blocks.any((b) =>
            b.kind == WearBlockKind.searchForm &&
            b.formParam == 'q' &&
            b.url == 'https://docs.example.com/search'),
        isTrue,
      );
      expect(
        doc.blocks.any((b) =>
            b.kind == WearBlockKind.heading1 &&
            b.text == 'Wear OS 7.1 Overview'),
        isTrue,
      );
      final para = doc.blocks
          .firstWhere((b) => b.kind == WearBlockKind.paragraph);
      expect(para.links.single.url, 'https://docs.example.com/watch');
      expect(para.links.single.label, 'Pixel Watch 5');

      // Tracking 1x1 pixel filtered out; real image resolved cleanly
      final imgs =
          doc.blocks.where((b) => b.kind == WearBlockKind.image).toList();
      expect(imgs, hasLength(1));
      expect(imgs.single.imageUrl, 'https://docs.example.com/images/watch.jpg');

      // Table row reformatted into bullet
      expect(
        doc.blocks.any(
          (b) => b.kind == WearBlockKind.bullet && b.text == '45mm · 456x456',
        ),
        isTrue,
      );
    });

    test('parses DuckDuckGo HTML into clickable watch search result cards', () {
      const ddgHtml = '''
        <html><body>
          <div class="result result--ad">
            <a class="result__a" href="https://ad.example">Sponsored Ad</a>
          </div>
          <div class="result">
            <a class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fen.wikipedia.org%2Fwiki%2FHitchhiker">Hitchhiker's Guide</a>
            <a class="result__snippet">Don't Panic — classic sci-fi comedy by Douglas Adams.</a>
          </div>
        </body></html>
      ''';

      final doc = engine.parseDuckDuckGoSearchHtml(
        query: 'hitchhiker',
        html: ddgHtml,
      );
      expect(doc.isSearchResults, isTrue);
      expect(doc.blocks, hasLength(1));
      expect(doc.blocks.first.kind, WearBlockKind.searchResult);
      expect(doc.blocks.first.text, "Hitchhiker's Guide");
      expect(
        doc.blocks.first.url,
        'https://en.wikipedia.org/wiki/Hitchhiker',
      );
      expect(doc.blocks.first.subtitle, contains("Don't Panic"));
    });

    test('blocks tracker hosts via AdblockEngine before fetching', () async {
      final doc = await engine.fetchPage(
        'https://ads.tracker.example/beacon',
        shieldEnabled: true,
      );
      expect(doc.hasError, isTrue);
      expect(doc.title, 'Blocked by Marv Shield');
    });
  });

  group('WearBrowserController', () {
    test('manages watch tabs, instant back history, bookmarks & offline reading list cache', () async {
      final rawDb = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      final db = await MarvDatabase.open(overrideDb: rawDb);
      final tempDir = await Directory.systemTemp.createTemp('marv_wear_test_');
      final adblock = AdblockEngine();
      final engine = WearWebEngine(adblock: adblock);
      final ctrl = WearBrowserController(
        db: db,
        engine: engine,
        offlineCacheDirOverride: tempDir,
      );
      addTearDown(() async {
        await db.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      await ctrl.initialize();
      expect(ctrl.state.isInitialized, isTrue);

      final doc1 = engine.parseHtml(
        url: 'https://example.org/page-1',
        html: '<html><head><title>Page One</title></head><body><p>First article body.</p></body></html>',
      );
      final doc2 = engine.parseHtml(
        url: 'https://example.org/page-2',
        html: '<html><head><title>Page Two</title></head><body><p>Second article body.</p></body></html>',
      );

      await ctrl.openUrl(doc1.url, newTab: true, preloadedDoc: doc1);
      await ctrl.openUrl(doc2.url, newTab: false, preloadedDoc: doc2);

      expect(ctrl.state.tabs, hasLength(1));
      expect(ctrl.state.activeTab!.title, 'Page Two');
      expect(ctrl.state.activeTab!.canGoBack, isTrue);

      // Save Page Two to offline Reading List + Bookmark
      await ctrl.saveActiveToReadingList();
      expect(ctrl.state.isActiveInReadingList, isTrue);
      expect(ctrl.state.offlineCachedUrls, contains(doc2.url));

      final addedBm = await ctrl.toggleBookmarkActive();
      expect(addedBm, isTrue);
      expect(ctrl.state.isActiveBookmarked, isTrue);

      // Instant in-memory Back
      final wentBack = await ctrl.goBack();
      expect(wentBack, isTrue);
      expect(ctrl.state.activeTab!.url, doc1.url);
      expect(ctrl.state.activeTab!.title, 'Page One');
      expect(await ctrl.goBack(), isFalse);

      // Text scale persists to SQLite
      await ctrl.setTextScale(1.25);
      expect(ctrl.state.textScale, closeTo(1.25, 0.001));

      // Reopen Reading List item directly from offline JSON cache
      final savedItem = ctrl.state.readingList.firstWhere((r) => r.url == doc2.url);
      await ctrl.openReadingListItem(savedItem);
      expect(ctrl.state.tabs, hasLength(2));
      expect(ctrl.state.activeTab!.document?.plainText, contains('Second article body'));

      // Closing tabs cleans up activeTabId when empty
      final ids = ctrl.state.tabs.map((t) => t.id).toList();
      for (final id in ids) {
        ctrl.closeTab(id);
      }
      expect(ctrl.state.tabs, isEmpty);
      expect(ctrl.state.activeTabId, isNull);
    });
  });
}
