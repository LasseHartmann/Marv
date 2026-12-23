/// Fast, dependency-free HTML-to-readable-text extractor used for quick-reading
/// hibernated tabs without waking extra native WebViews.
class HtmlTextExtractor {
  static final RegExp _titleRe =
      RegExp(r'<title[^>]*>([\s\S]*?)</title>', caseSensitive: false);
  static final RegExp _stripBlocksRe = RegExp(
    r'<(script|style|noscript|svg|nav|footer|template)[^>]*>[\s\S]*?</\1>',
    caseSensitive: false,
  );
  static final RegExp _commentRe = RegExp(r'<!--[\s\S]*?-->');
  static final RegExp _blockBreakRe = RegExp(
    r'</?(p|div|br|li|h[1-6]|tr|section|article|blockquote)[^>]*>',
    caseSensitive: false,
  );
  static final RegExp _tagRe = RegExp(r'<[^>]+>');

  static ({String title, String text}) extract(
    String html, {
    int maxChars = 6000,
  }) {
    final titleMatch = _titleRe.firstMatch(html);
    final title = titleMatch != null
        ? _decodeEntities(titleMatch.group(1) ?? '').trim()
        : '';

    var cleaned = html
        .replaceAll(_commentRe, ' ')
        .replaceAll(_stripBlocksRe, ' ')
        .replaceAll(_blockBreakRe, '\n')
        .replaceAll(_tagRe, ' ');

    cleaned = _decodeEntities(cleaned)
        .replaceAll(RegExp(r'[ \t\r]+'), ' ')
        .replaceAll(RegExp(r'\n[ \t]+'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();

    if (cleaned.length > maxChars) {
      cleaned = '${cleaned.substring(0, maxChars)}…';
    }
    return (title: title, text: cleaned);
  }

  static String _decodeEntities(String input) {
    return input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&mdash;', '—')
        .replaceAll('&ndash;', '–')
        .replaceAll('&hellip;', '…')
        .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
          final code = int.tryParse(m.group(1) ?? '');
          return code != null ? String.fromCharCode(code) : '';
        });
  }
}
