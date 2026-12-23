import 'dart:convert';
import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'viewport_metrics.dart';

/// Unified controller contract for a live browser tab.
/// Both Phase 1 UI controls and Phase 2 AI Vision/Agent loops interact with
/// WebViews exclusively through [MarvPageSession].
class MarvPageSession {
  MarvPageSession({
    required this.tabId,
    required this.webViewController,
    required this.findController,
  });

  final String tabId;
  final InAppWebViewController webViewController;
  final FindInteractionController findController;

  static const String desktopUserAgentIos =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 14_7) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/18.0 Safari/605.1.15';

  static const String desktopUserAgentAndroid =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';

  Future<void> loadUrl(String url) async {
    final uri = WebUri(url);
    await webViewController.loadUrl(urlRequest: URLRequest(url: uri));
  }

  Future<void> goBack() async {
    if (await webViewController.canGoBack()) {
      await webViewController.goBack();
    }
  }

  Future<void> goForward() async {
    if (await webViewController.canGoForward()) {
      await webViewController.goForward();
    }
  }

  Future<void> reload() => webViewController.reload();

  Future<void> stopLoading() => webViewController.stopLoading();

  Future<void> setDesktopMode(bool enabled) async {
    final ua = enabled
        ? (Platform.isIOS ? desktopUserAgentIos : desktopUserAgentAndroid)
        : '';
    await webViewController.setSettings(
      settings: InAppWebViewSettings(
        userAgent: ua,
        preferredContentMode: enabled
            ? UserPreferredContentMode.DESKTOP
            : UserPreferredContentMode.RECOMMENDED,
      ),
    );
    await webViewController.reload();
  }

  Future<void> applyTextZoom(double scale) async {
    final clamped = scale.clamp(0.5, 2.0);
    final percent = (clamped * 100).round();
    if (Platform.isAndroid) {
      await webViewController.setSettings(
        settings: InAppWebViewSettings(textZoom: percent),
      );
    } else {
      await webViewController.evaluateJavascript(
        source:
            'document.documentElement.style.webkitTextSizeAdjust = "$percent%";',
      );
    }
  }

  Future<void> scrollTo(int x, int y) async {
    await webViewController.scrollTo(x: x, y: y, animated: false);
  }

  Future<({int x, int y})?> getScrollOffset() async {
    try {
      final x = await webViewController.getScrollX();
      final y = await webViewController.getScrollY();
      if (x != null && y != null) {
        return (x: x, y: y);
      }
    } catch (_) {}
    return null;
  }

  Future<void> findAll(String query) async {
    if (query.isEmpty) {
      await findController.clearMatches();
      return;
    }
    await findController.findAll(find: query);
  }

  Future<void> findNext({bool forward = true}) async {
    await findController.findNext(forward: forward);
  }

  Future<void> clearFind() => findController.clearMatches();

  /// Captures the visible viewport + CSS/DPR coordinate metrics.
  /// Used in Phase 1 for crisp Tab Grid thumbnails and in Phase 2 for AI Vision.
  Future<ViewportCapture?> captureViewport({int quality = 70}) async {
    try {
      final bytes = await webViewController.takeScreenshot(
        screenshotConfiguration: ScreenshotConfiguration(
          compressFormat: CompressFormat.JPEG,
          quality: quality,
        ),
      );
      if (bytes == null || bytes.isEmpty) return null;
      final metrics = await getViewportMetrics();
      final url = (await webViewController.getUrl())?.toString() ?? '';
      return ViewportCapture(
        bytes: bytes,
        url: url,
        capturedAt: DateTime.now(),
        metrics: metrics,
      );
    } catch (_) {
      return null;
    }
  }

  /// Saves a lightweight 360px-wide viewport thumbnail to local app cache
  /// directly (skips full-res decode, extra JS metric round-trips, and fsync).
  Future<String?> captureThumbnailToFile() async {
    try {
      final bytes = await webViewController.takeScreenshot(
        screenshotConfiguration: ScreenshotConfiguration(
          compressFormat: CompressFormat.JPEG,
          quality: 52,
          snapshotWidth: 360,
        ),
      );
      if (bytes == null || bytes.isEmpty) return null;
      final cacheDir = await getTemporaryDirectory();
      final thumbsDir = Directory(p.join(cacheDir.path, 'marv_thumbs'));
      if (!await thumbsDir.exists()) {
        await thumbsDir.create(recursive: true);
      }
      final file = File(p.join(thumbsDir.path, '$tabId.jpg'));
      await file.writeAsBytes(bytes, flush: false);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  Future<ViewportMetrics?> getViewportMetrics() async {
    try {
      final raw = await webViewController.evaluateJavascript(
        source: 'window.__marvBridge ? window.__marvBridge.getViewportMetrics() : null;',
      );
      if (raw is Map) return ViewportMetrics.fromJson(raw);
    } catch (_) {}
    return null;
  }

  /// Phase 1 (Reading List excerpt) & Phase 2 (AI Page Context) bridge call.
  Future<PageContextSnapshot?> getPageContext({int maxChars = 16000}) async {
    try {
      final raw = await webViewController.evaluateJavascript(
        source:
            'window.__marvBridge ? window.__marvBridge.getPageContext($maxChars) : null;',
      );
      if (raw is Map) return PageContextSnapshot.fromJson(raw);
    } catch (_) {}
    return null;
  }

  /// Phase 2 Vision / Set-of-Mark DOM Element Indexer seam.
  Future<List<InteractiveElementNode>> getInteractiveElements({
    int maxElements = 120,
  }) async {
    try {
      final raw = await webViewController.evaluateJavascript(
        source:
            'window.__marvBridge ? window.__marvBridge.getInteractiveElements($maxElements) : null;',
      );
      if (raw is Map && raw['elements'] is List) {
        return (raw['elements'] as List)
            .whereType<Map>()
            .map(InteractiveElementNode.fromJson)
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  /// Detects visible CAPTCHAs or password gates for safe human handoff.
  Future<PageGuardStatus> detectPageGuards() async {
    try {
      final raw = await webViewController.evaluateJavascript(
        source:
            'window.__marvBridge ? window.__marvBridge.detectPageGuards() : null;',
      );
      if (raw is Map) return PageGuardStatus.fromJson(raw);
    } catch (_) {}
    return const PageGuardStatus();
  }

  /// Waits briefly for SPA DOM/network updates to settle after an interaction.
  Future<void> waitForSettle({int timeoutMs = 1800}) async {
    final stopwatch = Stopwatch()..start();
    await Future<void>.delayed(const Duration(milliseconds: 350));
    while (stopwatch.elapsedMilliseconds < timeoutMs) {
      try {
        final ready = await webViewController.evaluateJavascript(
          source: 'document.readyState',
        );
        if (ready == 'complete' && stopwatch.elapsedMilliseconds >= 650) {
          break;
        }
      } catch (_) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  /// Phase 2 Human-like Page Controllability seam.
  Future<Map<String, dynamic>> performAction(PageAction action) async {
    try {
      final encoded = jsonEncode(action.toJson());
      final raw = await webViewController.evaluateJavascript(
        source:
            'window.__marvBridge ? window.__marvBridge.performAction($encoded) : {ok: false, error: "Bridge unavailable"};',
      );
      if (raw is Map) return Map<String, dynamic>.from(raw);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return {'ok': false, 'error': 'Unknown error'};
  }
}
