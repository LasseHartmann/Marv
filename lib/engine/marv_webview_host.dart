import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers.dart';
import '../core/utils/url_utils.dart';
import 'marv_page_session.dart';

/// Mounts a single live native WebView (Android Chromium WebView / iOS WKWebView)
/// backed by [InAppWebViewKeepAlive] and wired to Marv's PageSession,
/// MarvPageBridge, AdblockEngine, Pull-to-Refresh, Downloads, Find-in-Page,
/// External App Link Handoff, One-Shot Hibernation Scroll Restore, and
/// Renderer Crash Recovery.
class MarvWebViewHost extends ConsumerStatefulWidget {
  const MarvWebViewHost({
    super.key,
    required this.tabId,
    this.keepAlive,
  });

  final String tabId;
  final InAppWebViewKeepAlive? keepAlive;

  @override
  ConsumerState<MarvWebViewHost> createState() => _MarvWebViewHostState();
}

class _MarvWebViewHostState extends ConsumerState<MarvWebViewHost> {
  late final FindInteractionController _findController;
  PullToRefreshController? _pullToRefresh;
  MarvPageSession? _activeSession;

  late final String _initialUrl;
  late final bool _isPrivate;
  late final bool _initialDesktopMode;
  late final int _savedScrollX;
  late final int _savedScrollY;

  bool _wakingFromHibernation = false;
  bool _pendingScrollRestore = false;
  bool _showWakeSnapshot = false;
  bool _wakeSnapshotMounted = false;
  String? _wakeSnapshotPath;

  @override
  void initState() {
    super.initState();
    final ctrl = ref.read(browserControllerProvider.notifier);
    final tab = ref.read(browserControllerProvider).tabById(widget.tabId);

    _initialUrl = tab?.url ?? '';
    _isPrivate = tab?.isPrivate ?? false;
    _initialDesktopMode = tab?.isDesktopMode ?? false;
    _savedScrollX = tab?.scrollX ?? 0;
    _savedScrollY = tab?.scrollY ?? 0;
    _wakeSnapshotPath = tab?.snapshotPath;

    _wakingFromHibernation = ctrl.isWakingFromHibernation(widget.tabId);
    _pendingScrollRestore =
        _wakingFromHibernation && (_savedScrollY > 0 || _savedScrollX > 0);
    _showWakeSnapshot = _wakingFromHibernation &&
        !_isPrivate &&
        _wakeSnapshotPath != null &&
        _wakeSnapshotPath!.isNotEmpty &&
        File(_wakeSnapshotPath!).existsSync();
    _wakeSnapshotMounted = _showWakeSnapshot;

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
              .sessionFor(widget.tabId)
              ?.reload();
        },
      );
    }
  }

  void _clearWakeSnapshot() {
    if (_showWakeSnapshot && mounted) {
      setState(() => _showWakeSnapshot = false);
    }
  }

  @override
  void dispose() {
    ref
        .read(browserControllerProvider.notifier)
        .unregisterSession(widget.tabId, expected: _activeSession);
    _activeSession = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final adblock = ref.watch(adblockEngineProvider);
    final bridgeScript = ref.watch(bridgeScriptProvider);
    final adblockGlobalEnabled = ref.watch(
      browserControllerProvider.select((s) => s.appSettings.adblockGlobalEnabled),
    );
    final allowedDomains = Platform.isIOS
        ? ref.watch(
            browserControllerProvider.select((s) => s.allowedAdblockDomains),
          )
        : const <String>{};
    final controller = ref.read(browserControllerProvider.notifier);

    final iosBlockers = Platform.isIOS
        ? adblock.buildIosContentBlockers(
            globalEnabled: adblockGlobalEnabled,
            allowedDomains: allowedDomains,
          )
        : const <ContentBlocker>[];

    final userScripts = UnmodifiableListView<UserScript>([
      UserScript(
        source: bridgeScript,
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
        forMainFrameOnly: true,
      ),
      if (Platform.isAndroid && adblockGlobalEnabled)
        UserScript(
          source: adblock.buildCosmeticHideScript(),
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
          forMainFrameOnly: false,
        ),
    ]);

    final ua = _initialDesktopMode
        ? (Platform.isIOS
            ? MarvPageSession.desktopUserAgentIos
            : MarvPageSession.desktopUserAgentAndroid)
        : '';

    final webView = InAppWebView(
      keepAlive: widget.keepAlive,
      initialUrlRequest: URLRequest(url: WebUri(_initialUrl)),
      initialUserScripts: userScripts,
      findInteractionController: _findController,
      pullToRefreshController: _pullToRefresh,
      initialSettings: InAppWebViewSettings(
        incognito: _isPrivate,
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
        cacheEnabled: !_isPrivate,
        clearCache: _isPrivate,
        userAgent: ua,
        preferredContentMode: _initialDesktopMode
            ? UserPreferredContentMode.DESKTOP
            : UserPreferredContentMode.RECOMMENDED,
        contentBlockers: iosBlockers,
      ),
      onWebViewCreated: (webController) {
        final session = MarvPageSession(
          tabId: widget.tabId,
          webViewController: webController,
          findController: _findController,
        );
        _activeSession = session;
        controller.registerSession(widget.tabId, session);

        webController.addJavaScriptHandler(
          handlerName: 'marvBridge',
          callback: (args) {
            if (args.isNotEmpty && args.first is Map) {
              final msg = args.first as Map;
              final type = msg['type'] as String? ?? '';
              final payload = (msg['payload'] as Map?) ?? const {};
              controller.onBridgeMessage(widget.tabId, type, payload);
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
              final currentState = ref.read(browserControllerProvider);
              final currentTab = currentState.tabById(widget.tabId);
              final pageHost = UrlUtils.extractHost(currentTab?.url ?? '');
              final shieldOn = currentState.isShieldEnabledForHost(pageHost);
              if (adblock.shouldBlockRequest(
                requestUrl: reqUrl,
                pageHost: pageHost,
                shieldEnabledForSite: shieldOn,
              )) {
                controller.incrementBlockedRequest(widget.tabId);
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
          controller.onWebViewNavigationStart(widget.tabId, urlStr);
        }
      },
      onPageCommitVisible: (webController, url) {
        _clearWakeSnapshot();
      },
      onProgressChanged: (webController, progress) {
        if (progress >= 40) {
          _clearWakeSnapshot();
        }
        if (progress == 100) {
          _pullToRefresh?.endRefreshing();
        }
        controller.onWebViewProgress(widget.tabId, progress);
      },
      onLoadStop: (webController, url) async {
        _pullToRefresh?.endRefreshing();
        _clearWakeSnapshot();

        final currentTab =
            ref.read(browserControllerProvider).tabById(widget.tabId);
        final urlStr = url?.toString() ?? currentTab?.url ?? _initialUrl;
        final title = await webController.getTitle();
        final canBack = await webController.canGoBack();
        final canForward = await webController.canGoForward();
        await controller.onWebViewLoadStop(
          tabId: widget.tabId,
          url: urlStr,
          title: title,
          canGoBack: canBack,
          canGoForward: canForward,
        );

        // One-shot scroll restoration ONLY when waking a genuinely hibernated tab.
        if (_pendingScrollRestore) {
          _pendingScrollRestore = false;
          _wakingFromHibernation = false;
          controller.markHibernationWakeComplete(widget.tabId);
          if (_savedScrollY > 0 || _savedScrollX > 0) {
            await webController.scrollTo(
              x: _savedScrollX,
              y: _savedScrollY,
              animated: false,
            );
          }
        } else if (_wakingFromHibernation) {
          _wakingFromHibernation = false;
          controller.markHibernationWakeComplete(widget.tabId);
        }
      },
      onTitleChanged: (webController, title) {
        if (title != null) {
          controller.onWebViewTitleChanged(widget.tabId, title);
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
              isPrivate: _isPrivate,
            );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Downloading ${item.fileName}')),
          );
        }
      },
      onReceivedError: (webController, request, error) {
        _pullToRefresh?.endRefreshing();
        _clearWakeSnapshot();
      },
      onRenderProcessGone: (webController, detail) {
        controller.onWebViewRendererTerminated(widget.tabId);
      },
      onWebContentProcessDidTerminate: (webController) {
        controller.onWebViewRendererTerminated(widget.tabId);
      },
    );

    if (_wakeSnapshotPath == null) {
      return webView;
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        webView,
        if (_wakeSnapshotMounted)
          IgnorePointer(
            child: AnimatedOpacity(
              opacity: _showWakeSnapshot ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              onEnd: () {
                if (!_showWakeSnapshot && mounted) {
                  setState(() => _wakeSnapshotMounted = false);
                }
              },
              child: Image.file(
                File(_wakeSnapshotPath!),
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
      ],
    );
  }
}
