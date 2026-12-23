import 'dart:collection';

import 'package:dio/dio.dart';

import '../../core/models/browser_models.dart';
import '../../engine/marv_page_session.dart';
import 'html_text_extractor.dart';

class TabQuickReadEntry {
  const TabQuickReadEntry({
    required this.tabId,
    required this.title,
    required this.url,
    required this.text,
    required this.source, // 'live' | 'cached' | 'fetched' | 'blank'
    required this.capturedAtMs,
  });

  final String tabId;
  final String title;
  final String url;
  final String text;
  final String source;
  final int capturedAtMs;
}

/// 3-tier Quick-Read cache that lets Marv read EVERY open tab in a Space
/// (both hot WebViews and hibernated tabs) in ~1-2 seconds without mounting
/// extra WebViews or blowing mobile RAM.
class TabContentCache {
  TabContentCache({Dio? dio, this.maxEntries = 40})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 6),
                receiveTimeout: const Duration(seconds: 8),
                followRedirects: true,
                headers: {
                  'User-Agent':
                      'Mozilla/5.0 (Linux; Android 15) AppleWebKit/537.36 Chrome/134.0.0.0 Mobile Safari/537.36',
                },
              ),
            );

  final Dio _dio;
  final int maxEntries;
  final LinkedHashMap<String, TabQuickReadEntry> _cache = LinkedHashMap();

  void put({
    required String tabId,
    required String title,
    required String url,
    required String text,
    required bool isPrivate,
  }) {
    // Never cache Private Space text across turns
    if (isPrivate || url.isEmpty || text.trim().isEmpty) return;
    _cache.remove(tabId);
    _cache[tabId] = TabQuickReadEntry(
      tabId: tabId,
      title: title,
      url: url,
      text: text,
      source: 'cached',
      capturedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    while (_cache.length > maxEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  void remove(String tabId) => _cache.remove(tabId);

  Future<TabQuickReadEntry> readTab({
    required BrowserTab tab,
    MarvPageSession? liveSession,
    int maxChars = 4500,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (tab.isBlank) {
      return TabQuickReadEntry(
        tabId: tab.id,
        title: tab.title,
        url: '',
        text: '(Blank Start Page)',
        source: 'blank',
        capturedAtMs: now,
      );
    }

    // Tier 1: Live hot WebView DOM
    if (liveSession != null) {
      final ctx = await liveSession.getPageContext(maxChars: maxChars);
      if (ctx != null && ctx.textExcerpt.trim().isNotEmpty) {
        put(
          tabId: tab.id,
          title: ctx.title.isNotEmpty ? ctx.title : tab.title,
          url: ctx.url.isNotEmpty ? ctx.url : tab.url,
          text: ctx.textExcerpt,
          isPrivate: tab.isPrivate,
        );
        return TabQuickReadEntry(
          tabId: tab.id,
          title: ctx.title.isNotEmpty ? ctx.title : tab.title,
          url: ctx.url.isNotEmpty ? ctx.url : tab.url,
          text: ctx.textExcerpt,
          source: 'live',
          capturedAtMs: now,
        );
      }
    }

    // Tier 2: Warm in-memory cache from previous load
    final cached = _cache[tab.id];
    if (cached != null && cached.url == tab.url && !tab.isPrivate) {
      final trimmed = cached.text.length > maxChars
          ? '${cached.text.substring(0, maxChars)}…'
          : cached.text;
      return TabQuickReadEntry(
        tabId: tab.id,
        title: cached.title,
        url: cached.url,
        text: trimmed,
        source: 'cached',
        capturedAtMs: cached.capturedAtMs,
      );
    }

    // Tier 3: Background lightweight HTTP fetch for hibernated non-private tabs
    if (!tab.isPrivate &&
        (tab.url.startsWith('http://') || tab.url.startsWith('https://'))) {
      try {
        final resp = await _dio.get<String>(
          tab.url,
          options: Options(responseType: ResponseType.plain),
        );
        final html = resp.data ?? '';
        if (html.isNotEmpty) {
          final parsed = HtmlTextExtractor.extract(html, maxChars: maxChars);
          final resolvedTitle =
              parsed.title.isNotEmpty ? parsed.title : tab.title;
          put(
            tabId: tab.id,
            title: resolvedTitle,
            url: tab.url,
            text: parsed.text,
            isPrivate: false,
          );
          return TabQuickReadEntry(
            tabId: tab.id,
            title: resolvedTitle,
            url: tab.url,
            text: parsed.text,
            source: 'fetched',
            capturedAtMs: now,
          );
        }
      } catch (_) {}
    }

    return TabQuickReadEntry(
      tabId: tab.id,
      title: tab.title,
      url: tab.url,
      text: '(Page content unavailable while tab is hibernated — switch to this tab to read it live.)',
      source: 'hibernated',
      capturedAtMs: now,
    );
  }

  /// Quick-reads all tabs in parallel with bounded text budget per tab.
  Future<List<TabQuickReadEntry>> quickReadAllTabs({
    required List<BrowserTab> tabs,
    required Map<String, MarvPageSession> liveSessions,
    int maxCharsPerTab = 3200,
  }) async {
    final targets = tabs.where((t) => !t.isBlank).toList();
    return Future.wait(
      targets.map(
        (t) => readTab(
          tab: t,
          liveSession: liveSessions[t.id],
          maxChars: maxCharsPerTab,
        ),
      ),
    );
  }
}
