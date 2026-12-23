import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/models/browser_models.dart';

enum OmnibarIntentKind { url, bangSearch, search, aiPromptReserved }

class ParsedOmnibarIntent {
  const ParsedOmnibarIntent({
    required this.kind,
    required this.targetUrl,
    required this.rawInput,
    this.matchedEngine,
    this.query,
  });

  final OmnibarIntentKind kind;
  final String targetUrl;
  final String rawInput;
  final SearchEngineConfig? matchedEngine;
  final String? query;
}

/// Pure, deterministic omnibar parser supporting:
/// 1. Search Bangs (`!yt flutter`, `flutter !w`)
/// 2. Direct URLs, localhost, IPv4, schemes (`https://`, `http://`, `about:`)
/// 3. Default search engine fallback (Google)
/// 4. Reserved AI intent seam for Phase 2
class OmnibarParser {
  static final RegExp _schemeRegex =
      RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://');
  static final RegExp _ipv4Regex =
      RegExp(r'^(\d{1,3}\.){3}\d{1,3}(:\d+)?(/.*)?$');
  static final RegExp _localhostRegex =
      RegExp(r'^localhost(:\d+)?(/.*)?$', caseSensitive: false);
  static final RegExp _domainRegex = RegExp(
    r'^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+(:\d+)?(/.*)?$',
  );

  static ParsedOmnibarIntent parse({
    required String rawInput,
    required List<SearchEngineConfig> engines,
  }) {
    final trimmed = rawInput.trim();
    final defaultEngine = engines.firstWhere(
      (e) => e.isDefault,
      orElse: () => engines.isNotEmpty
          ? engines.first
          : SearchEngineConfig(
              id: 'se-google',
              name: 'Google',
              bang: 'g',
              queryTemplate: 'https://www.google.com/search?q={query}',
              isDefault: true,
              updatedAt: 0,
            ),
    );

    if (trimmed.isEmpty) {
      return ParsedOmnibarIntent(
        kind: OmnibarIntentKind.url,
        targetUrl: 'marv://newtab',
        rawInput: rawInput,
      );
    }

    // 1. Check leading or trailing Search Bang (!yt query OR query !yt)
    final bangResult = _tryParseBang(trimmed, engines);
    if (bangResult != null) return bangResult;

    // 2. Direct schemes (https://, http://, about:, marv://)
    if (trimmed.startsWith('about:') ||
        trimmed.startsWith('marv://') ||
        _schemeRegex.hasMatch(trimmed)) {
      return ParsedOmnibarIntent(
        kind: OmnibarIntentKind.url,
        targetUrl: trimmed,
        rawInput: rawInput,
      );
    }

    // 3. Domain / localhost / IPv4 without spaces
    if (!trimmed.contains(' ')) {
      if (_localhostRegex.hasMatch(trimmed) || _ipv4Regex.hasMatch(trimmed)) {
        return ParsedOmnibarIntent(
          kind: OmnibarIntentKind.url,
          targetUrl: 'http://$trimmed',
          rawInput: rawInput,
        );
      }
      if (_domainRegex.hasMatch(trimmed) && _hasPlausibleTld(trimmed)) {
        return ParsedOmnibarIntent(
          kind: OmnibarIntentKind.url,
          targetUrl: 'https://$trimmed',
          rawInput: rawInput,
        );
      }
    }

    // 4. Default search fallback (Google)
    return ParsedOmnibarIntent(
      kind: OmnibarIntentKind.search,
      targetUrl: defaultEngine.buildSearchUrl(trimmed),
      rawInput: rawInput,
      matchedEngine: defaultEngine,
      query: trimmed,
    );
  }

  static ParsedOmnibarIntent? _tryParseBang(
    String input,
    List<SearchEngineConfig> engines,
  ) {
    final parts = input.split(RegExp(r'\s+'));
    if (parts.isEmpty) return null;

    String? bangToken;
    String query = '';

    if (parts.first.startsWith('!') && parts.first.length > 1) {
      bangToken = parts.first.substring(1).toLowerCase();
      query = parts.skip(1).join(' ').trim();
    } else if (parts.length > 1 &&
        parts.last.startsWith('!') &&
        parts.last.length > 1) {
      bangToken = parts.last.substring(1).toLowerCase();
      query = parts.take(parts.length - 1).join(' ').trim();
    }

    if (bangToken == null) return null;

    for (final engine in engines) {
      if (engine.bang.toLowerCase() == bangToken) {
        final url = query.isEmpty
            ? Uri.tryParse(engine.queryTemplate)?.origin ??
                engine.buildSearchUrl('')
            : engine.buildSearchUrl(query);
        return ParsedOmnibarIntent(
          kind: OmnibarIntentKind.bangSearch,
          targetUrl: url,
          rawInput: input,
          matchedEngine: engine,
          query: query,
        );
      }
    }
    return null;
  }

  static bool _hasPlausibleTld(String candidate) {
    final hostPart = candidate.split('/').first.split(':').first;
    final dot = hostPart.lastIndexOf('.');
    if (dot == -1 || dot >= hostPart.length - 1) return false;
    final tld = hostPart.substring(dot + 1);
    return tld.length >= 2 && RegExp(r'^[a-zA-Z]{2,24}$').hasMatch(tld);
  }
}

enum SuggestionKind { openTab, bookmark, history, bang, webSearch }

class OmnibarSuggestion {
  const OmnibarSuggestion({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.target,
    this.tabId,
    this.faviconUrl,
    this.bangPrefix,
  });

  final SuggestionKind kind;
  final String title;
  final String subtitle;
  final String target;
  final String? tabId;
  final String? faviconUrl;
  final String? bangPrefix;
}

class LiveSuggestionService {
  LiveSuggestionService({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 3),
                receiveTimeout: const Duration(seconds: 3),
              ),
            );

  final Dio _dio;

  Future<List<String>> fetchWebSuggestions({
    required String query,
    required SearchEngineConfig engine,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty || trimmed.startsWith('!')) return const [];
    final template = engine.suggestTemplate ??
        'https://suggestqueries.google.com/complete/search?client=firefox&q={query}';
    final url = template.replaceAll('{query}', Uri.encodeQueryComponent(trimmed));

    try {
      final response = await _dio.get<dynamic>(
        url,
        options: Options(responseType: ResponseType.plain),
      );
      final raw = response.data;
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List && decoded.length >= 2 && decoded[1] is List) {
          return (decoded[1] as List)
              .map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .take(6)
              .toList();
        }
      }
    } catch (_) {
      // Offline or blocked — degrade gracefully to local suggestions
    }
    return const [];
  }
}
