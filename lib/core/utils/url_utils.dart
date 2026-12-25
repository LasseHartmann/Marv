import 'package:material_ui/material_ui.dart';

class UrlUtils {
  static const Set<String> _externalSchemes = {
    'tel',
    'mailto',
    'sms',
    'geo',
    'intent',
    'market',
    'itms-apps',
    'facetime',
    'whatsapp',
    'tg',
    'spotify',
    'discord',
  };

  static bool isExternalScheme(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return false;
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'http' ||
        scheme == 'https' ||
        scheme == 'about' ||
        scheme == 'data' ||
        scheme == 'blob' ||
        scheme == 'javascript' ||
        scheme == 'marv') {
      return false;
    }
    return _externalSchemes.contains(scheme) || scheme.isNotEmpty;
  }

  static String displayDomain(String url) {
    if (url.trim().isEmpty || url == 'about:blank' || url == 'marv://newtab') {
      return 'Search or enter URL';
    }
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return url;
    var host = uri.host.toLowerCase();
    if (host.startsWith('www.')) host = host.substring(4);
    if (host.startsWith('m.')) host = host.substring(2);
    return host;
  }

  static String extractHost(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return '';
    return uri.host.toLowerCase();
  }

  static bool isSecureUrl(String url) {
    if (url.isEmpty || url == 'marv://newtab' || url == 'about:blank') {
      return true;
    }
    return url.toLowerCase().startsWith('https://');
  }

  static Color? parseHexColor(String? hex) {
    if (hex == null || hex.isEmpty) return null;
    final cleaned = hex.replaceAll('#', '').trim();
    if (cleaned.length == 6) {
      final value = int.tryParse('FF$cleaned', radix: 16);
      if (value != null) return Color(value);
    } else if (cleaned.length == 8) {
      final value = int.tryParse(cleaned, radix: 16);
      if (value != null) return Color(value);
    }
    return null;
  }

  static String formatBytes(int bytes) {
    if (bytes < 0) return 'Unknown size';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  static String fallbackFaviconUrl(String url) {
    final host = extractHost(url);
    if (host.isEmpty) return '';
    return 'https://www.google.com/s2/favicons?sz=64&domain=$host';
  }

  static String sanitizeFileName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'download';
    return trimmed.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  }

  static String normalizeUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return trimmed;
    if (trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('about:') ||
        trimmed.startsWith('marv://')) {
      return trimmed;
    }
    if (trimmed.startsWith('//')) {
      return 'https:$trimmed';
    }
    return 'https://$trimmed';
  }
}
