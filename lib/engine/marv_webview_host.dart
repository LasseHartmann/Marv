import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models/browser_models.dart';
import '../core/providers.dart';
import '../core/utils/url_utils.dart';
import 'marv_page_session.dart';

/// Mounts a single live native WebView (Android Chromium WebView / iOS WKWebView)
/// wired to Marv's PageSession, MarvPageBridge, AdblockEngine, Pull-to-Refresh,
/// Downloads, Find-in-Page, and External App Link Handoff.
class MarvWebViewHost extends ConsumerStatefulWidget {
  const MarvWebViewHost({
    super.key,
    required this.tab,
  });

  final BrowserTab tab;

  @override
  ConsumerState<MarvWebViewHost> createState() => _MarvWebViewHostState();
}

class _MarvWebViewHostState extends ConsumerState<MarvWebViewHost> {
  late final FindInteractionController _findController;
  PullToRefreshController? _pullToRefresh;

  @override
  void initState() {
    super.initState();
    _findController = FindInteractionController(
      onFindResultReceived: (controller, activeOrdinal, total, isDone) {
        if (mounted) {
          ref
              .read(browserControllerProvider.notifier)
              .onFindResult(activeOrdinal, total);
        }
      },
    );

    if (Platform.isAndroid || Platform.isIOS) {
      _pullToRefresh = PullToRefreshController(
        settings: PullToRefreshSettings(color: const Color(0xFF3E63DD)),
        onRefresh: () async {
          await ref
              .read(browserControllerProvider.notifier)
              .sessionFor(widget.tab.id)
              ?.reload();
        },
      );
    }
  }

  @override
  void dispose() {
    ref
        .read(browserControllerProvider.notifier)
        .unregisterSession(widget.tab.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final adblock = ref.watch(adblockEngineProvider);
    final bridgeScript = ref.watch(bridgeScriptProvider);
    final browserState = ref.watch(browserControllerProvider);
    final controller = ref.read(browserControllerProvider.notifier);

    final iosBlockers = Platform.isIOS
        ? adblock.buildIosContentBlockers(
            globalEnabled: browserState.appSettings.adblockGlobalEnabled,
            allowedDomains: browserState.allowedAdblockDomains,
          )
        : const <ContentBlocker>[];

    final userScripts = UnmodifiableListView<UserScript>([
      UserScript(
        source: bridgeScript,
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
        forMainFrameOnly: true,
      ),
      if (Platform.isAndroid && browserState.appSettings.adblockGlobalEnabled)
        UserScript(
          source: adblock.buildCosmeticHideScript(),
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
          forMainFrameOnly: false,
        ),
    ]);

    final ua = widget.tab.isDesktopMode
        ? (Platform.isIOS
            ? MarvPageSession.desktopUserAgentIos
            : MarvPageSession.desktopUserAgentAndroid)
        : '';

    return InAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(widget.tab.url)),
      initialUserScripts: userScripts,
      findInteractionController: _findController,
      pullToRefreshController: _pullToRefresh,
      initialSettings: InAppWebViewSettings(
        incognito: widget.tab.isPrivate,
        javaScriptEnabled: true,
        javaScriptCanOpenWindowsAutomatically: true,
        supportMultipleWindows: true,
        useShouldOverrideUrlLoading: true,
        useOnDownloadStart: true,
        useShouldInterceptRequest: Platform.isAndroid,
        mediaPlaybackRequiresUserGesture: false,
        allowsInlineMediaPlayback: true,
        allowsBackForwardNavigationGestures: true,
        allowsLinkPreview: true,
        transparentBackground: false,
        supportZoom: true,
        builtInZoomControls: true,
        displayZoomControls: false,
        safeBrowsingEnabled: true,
        cacheEnabled: !widget.tab.isPrivate,
        clearCache: widget.tab.isPrivate,
        userAgent: ua,
        preferredContentMode: widget.tab.isDesktopMode
            ? UserPreferredContentMode.DESKTOP
            : UserPreferredContentMode.RECOMMENDED,
        contentBlockers: iosBlockers,
      ),
      onWebViewCreated: (webController) {
        final session = MarvPageSession(
          tabId: widget.tab.id,
          webViewController: webController,
          findController: _findController,
        );
        controller.registerSession(widget.tab.id, session);

        webController.addJavaScriptHandler(
          handlerName: 'marvBridge',
          callback: (args) {
            if (args.isNotEmpty && args.first is Map) {
              final msg = args.first as Map;
              final type = msg['type'] as String? ?? '';
              final payload = (msg['payload'] as Map?) ?? const {};
              controller.onBridgeMessage(widget.tab.id, type, payload);
            }
            return null;
          },
        );
      },
      shouldOverrideUrlLoading: (webController, navigationAction) async {
        final url = navigationAction.request.url?.toString() ?? '';
        if (url.isEmpty) return NavigationActionPolicy.ALLOW;

        if (UrlUtils.isExternalScheme(url)) {
          final launched =
              await ref.read(osBridgeProvider).launchExternalUrl(url);
          if (!launched && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('No app available to open $url')),
            );
          }
          return NavigationActionPolicy.CANCEL;
        }
        return NavigationActionPolicy.ALLOW;
      },
      shouldInterceptRequest: Platform.isAndroid
          ? (webController, request) async {
              final reqUrl = request.url.toString();
              final currentTab =
                  ref.read(browserControllerProvider).tabById(widget.tab.id);
              final pageHost = UrlUtils.extractHost(currentTab?.url ?? '');
              final shieldOn = ref
                  .read(browserControllerProvider)
                  .isShieldEnabledForHost(pageHost);
              if (adblock.shouldBlockRequest(
                requestUrl: reqUrl,
                pageHost: pageHost,
                shieldEnabledForSite: shieldOn,
              )) {
                controller.incrementBlockedRequest(widget.tab.id);
                return WebResourceResponse(
                  contentType: 'text/plain',
                  statusCode: 204,
                  reasonPhrase: 'Blocked by Marv Shield',
                  data: null,
                );
              }
              return null;
            }
          : null,
      onCreateWindow: (webController, createWindowAction) async {
        final targetUrl = createWindowAction.request.url?.toString() ?? '';
        if (targetUrl.isNotEmpty) {
          await controller.openNewTab(url: targetUrl, switchToTab: true);
        }
        return false;
      },
      onLoadStart: (webController, url) {
        final urlStr = url?.toString() ?? '';
        if (urlStr.isNotEmpty) {
          controller.onWebViewNavigationStart(widget.tab.id, urlStr);
        }
      },
      onProgressChanged: (webController, progress) {
        if (progress == 100) {
          _pullToRefresh?.endRefreshing();
        }
        controller.onWebViewProgress(widget.tab.id, progress);
      },
      onLoadStop: (webController, url) async {
        _pullToRefresh?.endRefreshing();
        final urlStr = url?.toString() ?? widget.tab.url;
        final title = await webController.getTitle();
        final canBack = await webController.canGoBack();
        final canForward = await webController.canGoForward();
        await controller.onWebViewLoadStop(
          tabId: widget.tab.id,
          url: urlStr,
          title: title,
          canGoBack: canBack,
          canGoForward: canForward,
        );
        // Restore saved scroll offset after hibernation
        if (widget.tab.scrollY > 0) {
          await webController.scrollTo(
            x: widget.tab.scrollX,
            y: widget.tab.scrollY,
            animated: false,
          );
        }
      },
      onTitleChanged: (webController, title) {
        if (title != null) {
          controller.onWebViewTitleChanged(widget.tab.id, title);
        }
      },
      onDownloadStartRequest: (webController, downloadRequest) async {
        final dlUrl = downloadRequest.url.toString();
        final item = await ref
            .read(downloadControllerProvider.notifier)
            .startDownload(
              url: dlUrl,
              suggestedFileName: downloadRequest.suggestedFilename,
              mimeType: downloadRequest.mimeType,
              isPrivate: widget.tab.isPrivate,
            );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Downloading ${item.fileName}')),
          );
        }
      },
      onReceivedError: (webController, request, error) {
        _pullToRefresh?.endRefreshing();
      },
    );
  }
}
