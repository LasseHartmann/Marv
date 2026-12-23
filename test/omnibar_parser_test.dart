import 'package:flutter_test/flutter_test.dart';
import 'package:marv/core/models/browser_models.dart';
import 'package:marv/features/omnibar/omnibar_parser.dart';

void main() {
  final engines = [
    const SearchEngineConfig(
      id: 'se-google',
      name: 'Google',
      bang: 'g',
      queryTemplate: 'https://www.google.com/search?q={query}',
      isDefault: true,
      isBuiltIn: true,
      updatedAt: 0,
    ),
    const SearchEngineConfig(
      id: 'se-yt',
      name: 'YouTube',
      bang: 'yt',
      queryTemplate: 'https://www.youtube.com/results?search_query={query}',
      isBuiltIn: true,
      updatedAt: 0,
    ),
    const SearchEngineConfig(
      id: 'se-wiki',
      name: 'Wikipedia',
      bang: 'w',
      queryTemplate: 'https://en.wikipedia.org/w/index.php?search={query}',
      isBuiltIn: true,
      updatedAt: 0,
    ),
  ];

  group('OmnibarParser', () {
    test('recognizes explicit URLs, bare domains, localhost, and IPv4', () {
      expect(
        OmnibarParser.parse(rawInput: 'https://github.com/LasseHartmann/Marv', engines: engines)
            .targetUrl,
        'https://github.com/LasseHartmann/Marv',
      );

      final bare = OmnibarParser.parse(rawInput: 'flutter.dev/docs', engines: engines);
      expect(bare.kind, OmnibarIntentKind.url);
      expect(bare.targetUrl, 'https://flutter.dev/docs');

      final local = OmnibarParser.parse(rawInput: 'localhost:3000/api', engines: engines);
      expect(local.kind, OmnibarIntentKind.url);
      expect(local.targetUrl, 'http://localhost:3000/api');

      final ip = OmnibarParser.parse(rawInput: '192.168.1.1', engines: engines);
      expect(ip.kind, OmnibarIntentKind.url);
      expect(ip.targetUrl, 'http://192.168.1.1');
    });

    test('resolves leading and trailing Search Bangs', () {
      final lead = OmnibarParser.parse(rawInput: '!yt hitchhikers guide', engines: engines);
      expect(lead.kind, OmnibarIntentKind.bangSearch);
      expect(lead.matchedEngine?.bang, 'yt');
      expect(lead.targetUrl, 'https://www.youtube.com/results?search_query=hitchhikers+guide');

      final trail = OmnibarParser.parse(rawInput: 'Marvin the Paranoid Android !w', engines: engines);
      expect(trail.kind, OmnibarIntentKind.bangSearch);
      expect(trail.matchedEngine?.bang, 'w');
      expect(
        trail.targetUrl,
        'https://en.wikipedia.org/w/index.php?search=Marvin+the+Paranoid+Android',
      );
    });

    test('routes plain queries to Google default search', () {
      final res = OmnibarParser.parse(rawInput: 'best calm mobile browser', engines: engines);
      expect(res.kind, OmnibarIntentKind.search);
      expect(res.matchedEngine?.name, 'Google');
      expect(res.targetUrl, 'https://www.google.com/search?q=best+calm+mobile+browser');
    });
  });
}
