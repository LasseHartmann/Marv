import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Cross-platform Ad & Tracker Blocker:
/// - Fast O(depth) domain-suffix matcher for Android `shouldInterceptRequest`
///   with exact blocked-request counting and instant per-site allowlisting.
/// - Native `ContentBlocker` (WKContentRuleList) rule generator for iOS/iPadOS.
class AdblockEngine {
  AdblockEngine();

  final Set<String> _blockedDomains = <String>{};
  List<Map<String, dynamic>> _rawIosRules = const [];
  String? _cachedAndroidKey;
  List<ContentBlocker> _cachedAndroidBlockers = const [];
  bool _loaded = false;

  static const String cosmeticHideCss = '''
ins.adsbygoogle,
[id^="google_ads_iframe"],
[id^="div-gpt-ad"],
.taboola-widget,
.OUTBRAIN,
[data-ad-slot],
.ad-banner,
.sponsored-ad {
  display: none !important;
}
''';

  bool get isLoaded => _loaded;
  int get domainCount => _blockedDomains.length;

  /// Loads filter rules from bundled assets (idempotent).
  Future<void> loadAssets() async {
    if (_loaded) return;
    try {
      final domainsRaw =
          await rootBundle.loadString('assets/filters/blocklist_domains.txt');
      loadDomainsFromString(domainsRaw);
    } catch (_) {}

    try {
      final iosRaw =
          await rootBundle.loadString('assets/filters/ios_content_rules.json');
      final decoded = jsonDecode(iosRaw);
      if (decoded is List) {
        _rawIosRules = decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    _loaded = true;
  }

  /// Directly loads domain list from text (used by assets and unit tests).
  void loadDomainsFromString(String raw) {
    _blockedDomains.clear();
    _cachedAndroidKey = null;
    _cachedAndroidBlockers = const [];
    for (final line in raw.split('\n')) {
      final trimmed = line.trim().toLowerCase();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      _blockedDomains.add(trimmed);
    }
    _loaded = true;
  }

  /// Returns true if [requestUrl] should be blocked when loaded from [pageHost].
  /// Never blocks first-party main-site domain itself.
  bool shouldBlockRequest({
    required String requestUrl,
    required String pageHost,
    required bool shieldEnabledForSite,
  }) {
    if (!shieldEnabledForSite || _blockedDomains.isEmpty) return false;
    final uri = Uri.tryParse(requestUrl);
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    if (host.isEmpty) return false;

    final normalizedPage = pageHost.toLowerCase();
    if (normalizedPage.isNotEmpty &&
        (host == normalizedPage || host.endsWith('.$normalizedPage'))) {
      return false;
    }

    return _matchesDomain(host);
  }

  bool _matchesDomain(String host) {
    if (_blockedDomains.contains(host)) return true;
    var idx = host.indexOf('.');
    while (idx != -1) {
      final parent = host.substring(idx + 1);
      if (_blockedDomains.contains(parent)) return true;
      idx = host.indexOf('.', idx + 1);
    }
    return false;
  }

  /// Builds native iOS WKContentRuleList blockers respecting [allowedDomains].
  List<ContentBlocker> buildIosContentBlockers({
    required bool globalEnabled,
    Set<String> allowedDomains = const {},
  }) {
    if (!globalEnabled || _rawIosRules.isEmpty) return const [];
    final unlessDomains = allowedDomains
        .where((d) => d.trim().isNotEmpty)
        .map((d) => '*${d.toLowerCase()}')
        .toList();

    final blockers = <ContentBlocker>[];
    for (final rule in _rawIosRules) {
      final trigger = Map<String, dynamic>.from(
        (rule['trigger'] as Map?) ?? const {},
      );
      final action = Map<String, dynamic>.from(
        (rule['action'] as Map?) ?? const {},
      );
      if (unlessDomains.isNotEmpty) {
        trigger['unless-domain'] = unlessDomains;
      }
      try {
        blockers.add(
          ContentBlocker.fromMap({
            'trigger': trigger,
            'action': action,
          }),
        );
      } catch (_) {}
    }
    return blockers;
  }

  /// Builds compact native Android [ContentBlocker] rules executed inside
  /// Chromium's Java IO thread (zero Dart UI-thread round-trips!).
  /// Chunks domains into small compiled regex patterns (~45 domains/rule) and
  /// omits `loadType`/`ifTopUrl` when [allowedDomains] is empty so Android
  /// never stalls on a main-thread `CountDownLatch`.
  List<ContentBlocker> buildAndroidContentBlockers({
    required bool globalEnabled,
    Set<String> allowedDomains = const {},
  }) {
    if (!globalEnabled || _blockedDomains.isEmpty) return const [];

    final sortedAllowed = allowedDomains
        .map((d) => d.trim().toLowerCase())
        .where((d) => d.isNotEmpty)
        .toList()
      ..sort();
    final cacheKey = '${_blockedDomains.length}|${sortedAllowed.join(",")}';
    if (_cachedAndroidKey == cacheKey) {
      return _cachedAndroidBlockers;
    }

    final unlessTopUrls = <String>[
      for (final d in sortedAllowed) ...[
        'https://$d',
        'http://$d',
        'https://www.$d',
        'http://www.$d',
      ],
    ];

    final domains = _blockedDomains.toList()..sort();
    const chunkSize = 45;
    final blockers = <ContentBlocker>[];

    for (var i = 0; i < domains.length; i += chunkSize) {
      final slice = domains.sublist(
        i,
        (i + chunkSize > domains.length) ? domains.length : i + chunkSize,
      );
      final escaped = slice.map(RegExp.escape).join('|');
      final pattern = '^https?://([^/]*\\.)?($escaped)(?:[:/?#].*)?\$';
      blockers.add(
        ContentBlocker(
          trigger: ContentBlockerTrigger(
            urlFilter: pattern,
            urlFilterIsCaseSensitive: false,
            unlessTopUrl: unlessTopUrls,
          ),
          action: ContentBlockerAction(type: ContentBlockerActionType.BLOCK),
        ),
      );
    }

    _cachedAndroidKey = cacheKey;
    _cachedAndroidBlockers = blockers;
    return blockers;
  }

  String buildCosmeticHideScript() {
    final escaped = jsonEncode(cosmeticHideCss);
    return '''
(() => {
  if (document.getElementById('__marv_cosmetic')) return;
  const style = document.createElement('style');
  style.id = '__marv_cosmetic';
  style.textContent = $escaped;
  (document.head || document.documentElement).appendChild(style);
})();
''';
  }
}
