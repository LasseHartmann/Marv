import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../../core/models/browser_models.dart';
import '../../core/utils/url_utils.dart';
import '../adblock/adblock_engine.dart';
import '../omnibar/omnibar_parser.dart';

enum WearBlockKind {
  heading1,
  heading2,
  heading3,
  paragraph,
  bullet,
  quote,
  code,
  image,
  searchResult,
  searchForm,
}

class WearLinkItem {
  const WearLinkItem({
    required this.label,
    required this.url,
  });

  final String label;
  final String url;

  Map<String, dynamic> toJson() => {'label': label, 'url': url};

  factory WearLinkItem.fromJson(Map<String, dynamic> m) => WearLinkItem(
        label: m['label'] as String? ?? '',
        url: m['url'] as String? ?? '',
      );
}

class WearPageBlock {
  const WearPageBlock({
    required this.kind,
    this.text = '',
    this.subtitle = '',
    this.url,
    this.imageUrl,
    this.formParam,
    this.links = const [],
  });

  final WearBlockKind kind;
  final String text;
  final String subtitle;
  final String? url;
  final String? imageUrl;
  final String? formParam;
  final List<WearLinkItem> links;

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'text': text,
        'subtitle': subtitle,
        if (url != null) 'url': url,
        if (imageUrl != null) 'imageUrl': imageUrl,
        if (formParam != null) 'formParam': formParam,
        if (links.isNotEmpty) 'links': links.map((l) => l.toJson()).toList(),
      };

  factory WearPageBlock.fromJson(Map<String, dynamic> m) => WearPageBlock(
        kind: WearBlockKind.values.firstWhere(
          (k) => k.name == (m['kind'] as String? ?? 'paragraph'),
          orElse: () => WearBlockKind.paragraph,
        ),
        text: m['text'] as String? ?? '',
        subtitle: m['subtitle'] as String? ?? '',
        url: m['url'] as String?,
        imageUrl: m['imageUrl'] as String?,
        formParam: m['formParam'] as String?,
        links: ((m['links'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => WearLinkItem.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class WearDocument {
  const WearDocument({
    required this.url,
    required this.title,
    required this.domain,
    this.themeColorHex,
    this.faviconUrl,
    this.blocks = const [],
    this.links = const [],
    this.plainText = '',
    this.isSearchResults = false,
    this.errorMessage,
    required this.fetchedAt,
  });

  final String url;
  final String title;
  final String domain;
  final String? themeColorHex;
  final String? faviconUrl;
  final List<WearPageBlock> blocks;
  final List<WearLinkItem> links;
  final String plainText;
  final bool isSearchResults;
  final String? errorMessage;
  final int fetchedAt;

  bool get hasError => errorMessage != null && errorMessage!.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'url': url,
        'title': title,
        'domain': domain,
        if (themeColorHex != null) 'themeColorHex': themeColorHex,
        if (faviconUrl != null) 'faviconUrl': faviconUrl,
        'blocks': blocks.map((b) => b.toJson()).toList(),
        'links': links.map((l) => l.toJson()).toList(),
        'plainText': plainText,
        'isSearchResults': isSearchResults,
        'fetchedAt': fetchedAt,
      };

  factory WearDocument.fromJson(Map<String, dynamic> m) => WearDocument(
        url: m['url'] as String? ?? '',
        title: m['title'] as String? ?? '',
        domain: m['domain'] as String? ?? '',
        themeColorHex: m['themeColorHex'] as String?,
        faviconUrl: m['faviconUrl'] as String?,
        blocks: ((m['blocks'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => WearPageBlock.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        links: ((m['links'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => WearLinkItem.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        plainText: m['plainText'] as String? ?? '',
        isSearchResults: m['isSearchResults'] == true,
        fetchedAt: m['fetchedAt'] as int? ?? 0,
      );
}

/// Zero-WebView Native Wrist Web Engine for Wear OS 7.1 (Pixel Watch 5).
/// Fetches web pages directly via [Dio], blocks trackers via [AdblockEngine]
/// prior to download, and parses HTML into OLED-native circular reader blocks,
/// structured search result cards, interactive site search forms, and clean
/// links/outline indices.
class WearWebEngine {
  WearWebEngine({
    required this._adblock,
    Dio? dio,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 15),
                followRedirects: true,
                maxRedirects: 6,
                responseType: ResponseType.plain,
                headers: const {
                  'User-Agent':
                      'Mozilla/5.0 (Linux; Android 17; Pixel Watch 5) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/136.0.0.0 Mobile Safari/537.36',
                  'Accept':
                      'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
                  'Accept-Language': 'en-US,en;q=0.9',
                },
              ),
            );

  final AdblockEngine _adblock;
  final Dio _dio;

  /// Resolves user voice/text input (URL, !bang, or search query) and loads
  /// a [WearDocument].
  Future<WearDocument> navigateInput({
    required String rawInput,
    required List<SearchEngineConfig> engines,
    bool shieldEnabled = true,
  }) async {
    final parsed = OmnibarParser.parse(rawInput: rawInput, engines: engines);
    if (parsed.kind == OmnibarIntentKind.search) {
      return searchWeb(
        query: rawInput.trim(),
        shieldEnabled: shieldEnabled,
      );
    }
    return fetchPage(parsed.targetUrl, shieldEnabled: shieldEnabled);
  }

  /// Wrist-optimized web search: uses DuckDuckGo's lightweight no-JS HTML
  /// endpoint to return clean, clickable Watch Search Result Cards without
  /// triggering JS-only bot walls, falling back to Wikipedia OpenSearch if
  /// unreachable.
  Future<WearDocument> searchWeb({
    required String query,
    bool shieldEnabled = true,
  }) async {
    final trimmed = query.trim();
    final encoded = Uri.encodeQueryComponent(trimmed);
    final ddgUrl = 'https://html.duckduckgo.com/html/?q=$encoded';

    try {
      final resp = await _dio.get<String>(ddgUrl);
      final body = resp.data ?? '';
      if (resp.statusCode == 200 && body.isNotEmpty) {
        final doc = parseDuckDuckGoSearchHtml(query: trimmed, html: body);
        if (doc.blocks.any((b) => b.kind == WearBlockKind.searchResult)) {
          return doc;
        }
      }
    } catch (_) {}

    // Reliable fallback: Wikipedia REST/OpenSearch when DDG is unavailable
    try {
      final wikiUrl =
          'https://en.wikipedia.org/w/api.php?action=opensearch&search=$encoded&limit=8&namespace=0&format=json';
      final resp = await _dio.get<String>(wikiUrl);
      final raw = resp.data ?? '';
      final decoded = jsonDecode(raw);
      if (decoded is List && decoded.length >= 4) {
        final titles = (decoded[1] as List).map((e) => e.toString()).toList();
        final descs = (decoded[2] as List).map((e) => e.toString()).toList();
        final urls = (decoded[3] as List).map((e) => e.toString()).toList();
        final blocks = <WearPageBlock>[];
        final links = <WearLinkItem>[];
        final plain = StringBuffer('Search results for "$trimmed":\n');
        for (var i = 0; i < titles.length && i < urls.length; i++) {
          final u = urls[i];
          final t = titles[i];
          final d = i < descs.length ? descs[i] : '';
          blocks.add(
            WearPageBlock(
              kind: WearBlockKind.searchResult,
              text: t,
              subtitle: d.isNotEmpty ? d : UrlUtils.displayDomain(u),
              url: u,
            ),
          );
          links.add(WearLinkItem(label: t, url: u));
          plain.writeln('- $t ($u): $d');
        }
        if (blocks.isNotEmpty) {
          return WearDocument(
            url: ddgUrl,
            title: trimmed,
            domain: 'Search',
            blocks: blocks,
            links: links,
            plainText: plain.toString(),
            isSearchResults: true,
            fetchedAt: DateTime.now().millisecondsSinceEpoch,
          );
        }
      }
    } catch (_) {}

    return WearDocument(
      url: ddgUrl,
      title: trimmed,
      domain: 'Search',
      errorMessage: 'No results found. Check your watch Wi-Fi or Bluetooth connection.',
      isSearchResults: true,
      fetchedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Fetches any URL and parses it into an OLED-friendly [WearDocument].
  Future<WearDocument> fetchPage(
    String rawUrl, {
    bool shieldEnabled = true,
  }) async {
    final normalized = UrlUtils.normalizeUrl(rawUrl);
    final domain = UrlUtils.displayDomain(normalized);

    if (shieldEnabled &&
        _adblock.shouldBlockRequest(
          requestUrl: normalized,
          pageHost: '',
          shieldEnabledForSite: true,
        )) {
      return WearDocument(
        url: normalized,
        title: 'Blocked by Marv Shield',
        domain: domain,
        errorMessage: 'Blocked tracker or ad host ($domain).',
        fetchedAt: DateTime.now().millisecondsSinceEpoch,
      );
    }

    try {
      final resp = await _dio.get<String>(
        normalized,
        options: Options(
          validateStatus: (code) => code != null && code < 500,
        ),
      );
      final finalUrl = resp.realUri.toString().isNotEmpty
          ? resp.realUri.toString()
          : normalized;
      final contentType =
          (resp.headers.value(HttpHeaders.contentTypeHeader) ?? '')
              .toLowerCase();
      final body = resp.data ?? '';

      if (resp.statusCode != null && resp.statusCode! >= 400) {
        return WearDocument(
          url: finalUrl,
          title: 'HTTP ${resp.statusCode}',
          domain: UrlUtils.displayDomain(finalUrl),
          errorMessage:
              'Site returned status ${resp.statusCode}. Try "Open on Phone".',
          fetchedAt: DateTime.now().millisecondsSinceEpoch,
        );
      }

      if (contentType.contains('application/json') ||
          contentType.contains('text/plain')) {
        final preview = body.length > 8000 ? '${body.substring(0, 8000)}…' : body;
        return WearDocument(
          url: finalUrl,
          title: UrlUtils.displayDomain(finalUrl),
          domain: UrlUtils.displayDomain(finalUrl),
          blocks: [
            WearPageBlock(kind: WearBlockKind.code, text: preview),
          ],
          plainText: preview,
          fetchedAt: DateTime.now().millisecondsSinceEpoch,
        );
      }

      // Auto-detect DuckDuckGo HTML search page
      if (finalUrl.contains('duckduckgo.com/html')) {
        final q = Uri.tryParse(finalUrl)?.queryParameters['q'] ?? 'Search';
        return parseDuckDuckGoSearchHtml(query: q, html: body);
      }

      return parseHtml(url: finalUrl, html: body);
    } on DioException catch (e) {
      return WearDocument(
        url: normalized,
        title: domain,
        domain: domain,
        errorMessage: e.type == DioExceptionType.connectionTimeout ||
                e.type == DioExceptionType.receiveTimeout
            ? 'Connection timed out on watch.'
            : 'Could not reach $domain.',
        fetchedAt: DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {
      return WearDocument(
        url: normalized,
        title: domain,
        domain: domain,
        errorMessage: 'Unable to read $domain on watch. Try "Open on Phone".',
        fetchedAt: DateTime.now().millisecondsSinceEpoch,
      );
    }
  }

  /// Parses DuckDuckGo HTML results into crisp watch-native search cards.
  WearDocument parseDuckDuckGoSearchHtml({
    required String query,
    required String html,
  }) {
    final doc = html_parser.parse(html);
    final blocks = <WearPageBlock>[];
    final links = <WearLinkItem>[];
    final plain = StringBuffer('Search results for "$query":\n');
    final seenUrls = <String>{};

    final resultNodes = doc.querySelectorAll('.result, .results_links');
    for (final node in resultNodes) {
      if (node.classes.contains('result--ad')) continue;
      final anchor = node.querySelector('a.result__a') ?? node.querySelector('a');
      if (anchor == null) continue;
      final title = _cleanText(anchor.text);
      final rawHref = anchor.attributes['href'] ?? '';
      final targetUrl = _unwrapDuckDuckGoUrl(rawHref);
      if (title.isEmpty || targetUrl == null || !seenUrls.add(targetUrl)) {
        continue;
      }

      final snippetNode = node.querySelector('.result__snippet');
      final snippet = snippetNode != null ? _cleanText(snippetNode.text) : '';
      final domain = UrlUtils.displayDomain(targetUrl);

      blocks.add(
        WearPageBlock(
          kind: WearBlockKind.searchResult,
          text: title,
          subtitle: snippet.isNotEmpty ? snippet : domain,
          url: targetUrl,
        ),
      );
      links.add(WearLinkItem(label: title, url: targetUrl));
      plain.writeln('- $title ($domain): $snippet');
      if (blocks.length >= 14) break;
    }

    return WearDocument(
      url: 'https://html.duckduckgo.com/html/?q=${Uri.encodeQueryComponent(query)}',
      title: query,
      domain: 'Search',
      blocks: blocks,
      links: links,
      plainText: plain.toString().trim(),
      isSearchResults: true,
      fetchedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Pure Dart HTML → [WearDocument] reader parser (zero WebView, strips
  /// scripts, ads, cookie banners, and extracts clean text, links, images,
  /// tables, and search forms).
  WearDocument parseHtml({
    required String url,
    required String html,
  }) {
    final baseUri = Uri.tryParse(url);
    final domain = UrlUtils.displayDomain(url);
    final document = html_parser.parse(html);

    final title = _cleanText(
      document.querySelector('meta[property="og:title"]')?.attributes['content'] ??
          document.querySelector('title')?.text ??
          domain,
    );
    final themeHex = document
        .querySelector('meta[name="theme-color"]')
        ?.attributes['content']
        ?.trim();
    final rawFav = document
            .querySelector('link[rel="apple-touch-icon"]')
            ?.attributes['href'] ??
        document.querySelector('link[rel~="icon"]')?.attributes['href'];
    final faviconUrl = _resolveUrl(baseUri, rawFav) ??
        UrlUtils.fallbackFaviconUrl(url);

    // Extract clean page links BEFORE stripping nav so Links Drawer stays useful
    final allLinks = <WearLinkItem>[];
    final seenLinks = <String>{};
    for (final a in document.querySelectorAll('a[href]')) {
      final resolved = _resolveUrl(baseUri, a.attributes['href']);
      if (resolved == null) continue;
      final label = _cleanText(a.text);
      if (label.length < 2 || label.length > 110) continue;
      if (seenLinks.add(resolved)) {
        allLinks.add(WearLinkItem(label: label, url: resolved));
        if (allLinks.length >= 60) break;
      }
    }

    // Detect primary site search form (e.g. Wikipedia, HN, MDN, docs)
    WearPageBlock? siteSearchForm;
    for (final form in document.querySelectorAll('form')) {
      final method = (form.attributes['method'] ?? 'get').toLowerCase();
      if (method != 'get') continue;
      final input = form.querySelector(
        'input[type="search"], input[name="q"], input[name="search"], input[name="query"]',
      );
      if (input == null) continue;
      final param = input.attributes['name']?.trim() ?? '';
      if (param.isEmpty) continue;
      final action = _resolveUrl(baseUri, form.attributes['action'] ?? url) ?? url;
      final placeholder =
          input.attributes['placeholder']?.trim() ?? 'Search $domain';
      siteSearchForm = WearPageBlock(
        kind: WearBlockKind.searchForm,
        text: placeholder.isNotEmpty ? placeholder : 'Search $domain',
        url: action,
        formParam: param,
      );
      break;
    }

    // Strip noisy non-reading elements & cookie banners (CSS3-safe selectors +
    // case-insensitive id/class check for package:html compatibility)
    for (final noisy in document.querySelectorAll(
      'script, style, noscript, svg, iframe, template, dialog, footer, aside, '
      '[aria-hidden="true"], [role="banner"], [role="dialog"], .adsbygoogle',
    )) {
      noisy.remove();
    }
    for (final el in document.querySelectorAll('[id], [class]').toList()) {
      final id = el.id.toLowerCase();
      final cls = el.className.toLowerCase();
      if (id.contains('cookie') ||
          cls.contains('cookie') ||
          cls.contains('consent') ||
          cls.contains('ad-banner')) {
        el.remove();
      }
    }

    // Pick best main reading container
    final candidates = [
      document.querySelector('article'),
      document.querySelector('main'),
      document.querySelector('[role="main"]'),
      document.querySelector('#content'),
      document.querySelector('#mw-content-text'),
      document.body,
    ];
    dom.Element? root = document.body;
    for (final c in candidates) {
      if (c != null && _cleanText(c.text).length >= 160) {
        root = c;
        break;
      }
    }

    // Remove header/nav inside body if we fell back to document.body
    if (root == document.body && root != null) {
      for (final nav in root.querySelectorAll('nav, header')) {
        if (_cleanText(nav.text).length < 400) {
          nav.remove();
        }
      }
    }

    final blocks = <WearPageBlock>[];
    if (siteSearchForm != null) {
      blocks.add(siteSearchForm);
    }

    final plainBuf = StringBuffer();
    if (title.isNotEmpty) {
      plainBuf.writeln(title);
    }

    if (root != null) {
      _walkElement(
        root,
        baseUri: baseUri,
        blocks: blocks,
        plainBuf: plainBuf,
        seenText: <String>{},
      );
    }

    // If a JS-heavy SPA rendered almost no static text, surface meta description
    // and top links cleanly so the watch still gives useful info + Open on Phone!
    if (blocks.where((b) => b.kind != WearBlockKind.searchForm).isEmpty) {
      final metaDesc = _cleanText(
        document
                .querySelector('meta[name="description"]')
                ?.attributes['content'] ??
            document
                .querySelector('meta[property="og:description"]')
                ?.attributes['content'] ??
            '',
      );
      if (metaDesc.isNotEmpty) {
        blocks.add(WearPageBlock(kind: WearBlockKind.paragraph, text: metaDesc));
        plainBuf.writeln(metaDesc);
      }
      if (allLinks.isNotEmpty) {
        blocks.add(
          const WearPageBlock(
            kind: WearBlockKind.heading3,
            text: 'Page Links',
          ),
        );
        for (final l in allLinks.take(12)) {
          blocks.add(
            WearPageBlock(
              kind: WearBlockKind.searchResult,
              text: l.label,
              subtitle: UrlUtils.displayDomain(l.url),
              url: l.url,
            ),
          );
        }
      }
    }

    final plain = plainBuf.toString().trim();
    return WearDocument(
      url: url,
      title: title.isEmpty ? domain : title,
      domain: domain,
      themeColorHex:
          (themeHex != null && themeHex.startsWith('#')) ? themeHex : null,
      faviconUrl: faviconUrl,
      blocks: blocks.take(120).toList(),
      links: allLinks,
      plainText: plain.length > 14000 ? plain.substring(0, 14000) : plain,
      isSearchResults: false,
      fetchedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  void _walkElement(
    dom.Element el, {
    required Uri? baseUri,
    required List<WearPageBlock> blocks,
    required StringBuffer plainBuf,
    required Set<String> seenText,
  }) {
    if (blocks.length >= 120) return;

    for (final child in el.children) {
      if (blocks.length >= 120) return;
      final tag = child.localName?.toLowerCase() ?? '';

      if (tag == 'h1' || tag == 'h2' || tag == 'h3' || tag == 'h4') {
        final t = _cleanText(child.text);
        if (t.length >= 2 && seenText.add('h:$t')) {
          final kind = switch (tag) {
            'h1' => WearBlockKind.heading1,
            'h2' => WearBlockKind.heading2,
            _ => WearBlockKind.heading3,
          };
          blocks.add(WearPageBlock(kind: kind, text: t));
          plainBuf.writeln('\n$t');
        }
        continue;
      }

      if (tag == 'p') {
        final t = _cleanText(child.text);
        if (t.length >= 4 && seenText.add('p:$t')) {
          final inlineLinks = _extractInlineLinks(child, baseUri);
          blocks.add(
            WearPageBlock(
              kind: WearBlockKind.paragraph,
              text: t,
              links: inlineLinks,
            ),
          );
          plainBuf.writeln(t);
        }
        continue;
      }

      if (tag == 'blockquote') {
        final t = _cleanText(child.text);
        if (t.length >= 4 && seenText.add('q:$t')) {
          blocks.add(WearPageBlock(kind: WearBlockKind.quote, text: t));
          plainBuf.writeln('> $t');
        }
        continue;
      }

      if (tag == 'pre') {
        final t = child.text.trim();
        if (t.isNotEmpty) {
          final clipped = t.length > 900 ? '${t.substring(0, 900)}…' : t;
          blocks.add(WearPageBlock(kind: WearBlockKind.code, text: clipped));
          plainBuf.writeln(clipped);
        }
        continue;
      }

      if (tag == 'li') {
        final t = _cleanText(child.text);
        if (t.length >= 3 && seenText.add('li:$t')) {
          final inlineLinks = _extractInlineLinks(child, baseUri);
          blocks.add(
            WearPageBlock(
              kind: WearBlockKind.bullet,
              text: t,
              links: inlineLinks,
            ),
          );
          plainBuf.writeln('- $t');
        }
        continue;
      }

      if (tag == 'img') {
        final src = _resolveUrl(
          baseUri,
          child.attributes['src'] ?? child.attributes['data-src'],
        );
        if (src != null && !src.startsWith('data:') && !src.endsWith('.svg')) {
          final w = int.tryParse(child.attributes['width'] ?? '');
          final h = int.tryParse(child.attributes['height'] ?? '');
          if ((w == null || w >= 60) && (h == null || h >= 60)) {
            final alt = _cleanText(child.attributes['alt'] ?? '');
            blocks.add(
              WearPageBlock(
                kind: WearBlockKind.image,
                text: alt,
                imageUrl: src,
              ),
            );
          }
        }
        continue;
      }

      if (tag == 'table') {
        for (final row in child.querySelectorAll('tr').take(12)) {
          final cells = row
              .querySelectorAll('th, td')
              .map((c) => _cleanText(c.text))
              .where((s) => s.isNotEmpty)
              .toList();
          if (cells.length >= 2) {
            final line = cells.join(' · ');
            if (seenText.add('tr:$line')) {
              blocks.add(WearPageBlock(kind: WearBlockKind.bullet, text: line));
              plainBuf.writeln('- $line');
            }
          }
        }
        continue;
      }

      // Recurse into layout containers (div, section, ul, ol, figure, etc.)
      if (child.children.isNotEmpty) {
        _walkElement(
          child,
          baseUri: baseUri,
          blocks: blocks,
          plainBuf: plainBuf,
          seenText: seenText,
        );
      } else if (tag == 'div' || tag == 'span') {
        final t = _cleanText(child.text);
        if (t.length >= 28 && seenText.add('d:$t')) {
          blocks.add(WearPageBlock(kind: WearBlockKind.paragraph, text: t));
          plainBuf.writeln(t);
        }
      }
    }
  }

  List<WearLinkItem> _extractInlineLinks(dom.Element el, Uri? baseUri) {
    final res = <WearLinkItem>[];
    final seen = <String>{};
    for (final a in el.querySelectorAll('a[href]')) {
      final resolved = _resolveUrl(baseUri, a.attributes['href']);
      if (resolved == null) continue;
      final label = _cleanText(a.text);
      if (label.length < 2 || label.length > 60) continue;
      if (seen.add(resolved)) {
        res.add(WearLinkItem(label: label, url: resolved));
        if (res.length >= 4) break;
      }
    }
    return res;
  }

  String? _resolveUrl(Uri? baseUri, String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('#') ||
        trimmed.startsWith('javascript:') ||
        trimmed.startsWith('mailto:') ||
        trimmed.startsWith('tel:')) {
      return null;
    }
    try {
      final resolved =
          baseUri != null ? baseUri.resolve(trimmed) : Uri.tryParse(trimmed);
      if (resolved == null) return null;
      if (resolved.scheme != 'http' && resolved.scheme != 'https') return null;
      return resolved.toString();
    } catch (_) {
      return null;
    }
  }

  String? _unwrapDuckDuckGoUrl(String rawHref) {
    final trimmed = rawHref.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.contains('uddg=')) {
      final uri = Uri.tryParse(
        trimmed.startsWith('//') ? 'https:$trimmed' : trimmed,
      );
      final target = uri?.queryParameters['uddg'];
      if (target != null &&
          (target.startsWith('http://') || target.startsWith('https://'))) {
        return target;
      }
    }
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('//')) {
      return 'https:$trimmed';
    }
    return null;
  }

  String _cleanText(String raw) =>
      raw.replaceAll(RegExp(r'\s+'), ' ').trim();
}
