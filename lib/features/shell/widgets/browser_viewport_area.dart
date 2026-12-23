import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/marv_theme.dart';
import '../../../core/models/browser_models.dart';
import '../../../core/providers.dart';
import '../../../core/utils/url_utils.dart';
import '../../../engine/marv_webview_host.dart';
import '../../omnibar/start_page.dart';

/// Persistent Single-Stack WebView & In-App Split View container.
///
/// Key guarantees for zero-reload tab switching:
/// 1. Hot WebViews are mounted in `TabPoolManager`'s **stable insertion order**
///    (`state.hotTabIds`) so switching tabs NEVER reorders PlatformView children.
/// 2. Every hot WebView receives its tab's native [InAppWebViewKeepAlive] token
///    so even layout/shell transitions reattach the exact native Chromium/WebKit
///    instance without calling `loadUrl`.
/// 3. Watches narrow layout/slot selectors only — scroll ticks, progress bar
///    updates, and omnibar typing never rebuild mounted WebViews.
class BrowserViewportArea extends ConsumerWidget {
  const BrowserViewportArea({
    super.key,
    required this.allowSplitView,
    required this.onOpenBookmarks,
    required this.onOpenReadingList,
    required this.onOpenHistory,
    required this.onOpenDownloads,
  });

  final bool allowSplitView;
  final VoidCallback onOpenBookmarks;
  final VoidCallback onOpenReadingList;
  final VoidCallback onOpenHistory;
  final VoidCallback onOpenDownloads;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.marv;
    final ctrl = ref.read(browserControllerProvider.notifier);

    final activeTabId = ref.watch(
      browserControllerProvider.select((s) => s.activeTabId),
    );
    final activeIsBlank = ref.watch(
      browserControllerProvider.select((s) => s.activeTab?.isBlank ?? true),
    );
    final splitSecondaryTabId = allowSplitView
        ? ref.watch(
            browserControllerProvider.select(
              (s) => s.isSplitViewActive ? s.splitSecondaryTabId : null,
            ),
          )
        : null;
    final secondaryIsBlank = allowSplitView && splitSecondaryTabId != null
        ? ref.watch(
            browserControllerProvider.select(
              (s) => s.splitSecondaryTab?.isBlank ?? true,
            ),
          )
        : true;
    final splitRatio = allowSplitView
        ? ref.watch(browserControllerProvider.select((s) => s.splitRatio))
        : 0.5;
    final splitFocusedSecondary = allowSplitView
        ? ref.watch(
            browserControllerProvider.select((s) => s.splitFocusedSecondary),
          )
        : false;
    final hotTabIds = ref.watch(
      browserControllerProvider.select((s) => s.hotTabIds),
    );
    final isSplit = splitSecondaryTabId != null && activeTabId != null;

    // Read tab models once for membership check (keeps stable hotTabIds order).
    final snapshot = ref.read(browserControllerProvider);
    final mountedWebIds = <String>[];
    for (final id in hotTabIds) {
      final tab = snapshot.tabById(id);
      if (tab != null && !tab.isBlank) {
        mountedWebIds.add(id);
      }
    }
    if (activeTabId != null &&
        !activeIsBlank &&
        !mountedWebIds.contains(activeTabId)) {
      mountedWebIds.add(activeTabId);
    }
    if (splitSecondaryTabId != null &&
        !secondaryIsBlank &&
        !mountedWebIds.contains(splitSecondaryTabId)) {
      mountedWebIds.add(splitSecondaryTabId);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        const dividerWidth = 10.0;
        final leftWidth =
            isSplit ? (totalWidth - dividerWidth) * splitRatio : totalWidth;
        final rightLeft = leftWidth + dividerWidth;
        final rightWidth = isSplit ? (totalWidth - rightLeft) : 0.0;

        return Stack(
          children: [
            // Base canvas
            Positioned.fill(child: ColoredBox(color: palette.canvas)),

            // Persistent keyed hot WebView layer (stable mount order)
            for (final tabId in mountedWebIds)
              _buildPositionedWebView(
                tabId: tabId,
                keepAlive: ctrl.keepAliveFor(tabId),
                primaryId: activeTabId,
                secondaryId: splitSecondaryTabId,
                isSplit: isSplit,
                leftWidth: leftWidth,
                rightLeft: rightLeft,
                rightWidth: rightWidth,
                onFocusPrimary: () => ctrl.setSplitFocus(secondary: false),
                onFocusSecondary: () => ctrl.setSplitFocus(secondary: true),
              ),

            // Blank StartPage overlay for primary pane when primary tab is blank
            if (activeTabId != null && activeIsBlank)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: leftWidth,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTapDown: isSplit
                      ? (_) => ctrl.setSplitFocus(secondary: false)
                      : null,
                  child: StartPage(
                    key: ValueKey('start_$activeTabId'),
                    tabId: activeTabId,
                    onOpenBookmarks: onOpenBookmarks,
                    onOpenReadingList: onOpenReadingList,
                    onOpenHistory: onOpenHistory,
                    onOpenDownloads: onOpenDownloads,
                  ),
                ),
              ),

            // Blank StartPage overlay for secondary pane in Split View
            if (isSplit && secondaryIsBlank)
              Positioned(
                left: rightLeft,
                top: 0,
                bottom: 0,
                width: rightWidth,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTapDown: (_) => ctrl.setSplitFocus(secondary: true),
                  child: StartPage(
                    key: ValueKey('start_$splitSecondaryTabId'),
                    tabId: splitSecondaryTabId,
                    onOpenBookmarks: onOpenBookmarks,
                    onOpenReadingList: onOpenReadingList,
                    onOpenHistory: onOpenHistory,
                    onOpenDownloads: onOpenDownloads,
                  ),
                ),
              ),

            // Split View pane focus indicators & header micro-bars
            if (isSplit) ...[
              Positioned(
                left: 0,
                top: 0,
                width: leftWidth,
                child: _SplitPaneMiniBarHost(
                  tabId: activeTabId,
                  isFocused: !splitFocusedSecondary,
                  onFocus: () => ctrl.setSplitFocus(secondary: false),
                  onSwap: ctrl.swapSplitPanes,
                  onCloseSplit: () => ctrl.toggleSplitView(),
                  showControls: false,
                ),
              ),
              Positioned(
                left: rightLeft,
                top: 0,
                width: rightWidth,
                child: _SplitPaneMiniBarHost(
                  tabId: splitSecondaryTabId,
                  isFocused: splitFocusedSecondary,
                  onFocus: () => ctrl.setSplitFocus(secondary: true),
                  onSwap: ctrl.swapSplitPanes,
                  onCloseSplit: () => ctrl.toggleSplitView(),
                  showControls: true,
                ),
              ),

              // Draggable Split View Divider
              Positioned(
                left: leftWidth,
                top: 0,
                bottom: 0,
                width: dividerWidth,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeColumn,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onDoubleTap: () => ctrl.setSplitRatio(0.5),
                    onHorizontalDragUpdate: (details) {
                      final next = splitRatio + (details.delta.dx / totalWidth);
                      ctrl.setSplitRatio(next);
                    },
                    child: Container(
                      color: palette.canvas,
                      alignment: Alignment.center,
                      child: Container(
                        width: 4,
                        height: 44,
                        decoration: BoxDecoration(
                          color: palette.hairline,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],

            // Subtle loading hairline bar isolated in its own leaf Consumer so
            // progress ticks never rebuild the WebView Stack!
            Positioned(
              left: 0,
              top: 0,
              width: leftWidth,
              child: const _PrimaryLoadingHairline(),
            ),
          ],
        );
      },
    );
  }

  Widget _buildPositionedWebView({
    required String tabId,
    required InAppWebViewKeepAlive? keepAlive,
    required String? primaryId,
    required String? secondaryId,
    required bool isSplit,
    required double leftWidth,
    required double rightLeft,
    required double rightWidth,
    required VoidCallback onFocusPrimary,
    required VoidCallback onFocusSecondary,
  }) {
    final isPrimary = tabId == primaryId;
    final isSecondary = isSplit && tabId == secondaryId;
    final isVisible = isPrimary || isSecondary;

    final left = isSecondary ? rightLeft : 0.0;
    final width = isSecondary ? rightWidth : leftWidth;
    final hostIdentity = keepAlive == null ? 0 : identityHashCode(keepAlive);

    return Positioned(
      key: ValueKey('wv_pos_${tabId}_$hostIdentity'),
      left: left,
      top: isSplit && isVisible ? 28 : 0,
      bottom: 0,
      width: width > 0 ? width : 1,
      child: Offstage(
        offstage: !isVisible,
        child: TickerMode(
          enabled: isVisible,
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: isSplit
                ? (_) => isSecondary ? onFocusSecondary() : onFocusPrimary()
                : null,
            child: MarvWebViewHost(
              key: ValueKey('wv_${tabId}_$hostIdentity'),
              tabId: tabId,
              keepAlive: keepAlive,
            ),
          ),
        ),
      ),
    );
  }
}

class _PrimaryLoadingHairline extends ConsumerWidget {
  const _PrimaryLoadingHairline();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(
      browserControllerProvider.select((s) {
        final tab = s.activeTab;
        return (
          show: tab != null && tab.isLoading && !tab.isBlank,
          progress: tab?.progress ?? 0.0,
          isPrivate: s.isPrivateSpaceActive,
          accentValue: s.activeSpace.accentColorValue,
        );
      }),
    );

    if (!info.show) return const SizedBox.shrink();
    final palette = context.marv;
    return IgnorePointer(
      child: LinearProgressIndicator(
        value: info.progress > 0.05 ? info.progress : null,
        minHeight: 2.5,
        backgroundColor: Colors.transparent,
        valueColor: AlwaysStoppedAnimation<Color>(
          info.isPrivate ? palette.privateAccent : Color(info.accentValue),
        ),
      ),
    );
  }
}

class _SplitPaneMiniBarHost extends ConsumerWidget {
  const _SplitPaneMiniBarHost({
    required this.tabId,
    required this.isFocused,
    required this.onFocus,
    required this.onSwap,
    required this.onCloseSplit,
    required this.showControls,
  });

  final String tabId;
  final bool isFocused;
  final VoidCallback onFocus;
  final VoidCallback onSwap;
  final VoidCallback onCloseSplit;
  final bool showControls;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(
      browserControllerProvider.select((s) => s.tabById(tabId)),
    );
    if (tab == null) return const SizedBox.shrink();
    return _SplitPaneMiniBar(
      tab: tab,
      isFocused: isFocused,
      onFocus: onFocus,
      onSwap: onSwap,
      onCloseSplit: onCloseSplit,
      showControls: showControls,
    );
  }
}

class _SplitPaneMiniBar extends StatelessWidget {
  const _SplitPaneMiniBar({
    required this.tab,
    required this.isFocused,
    required this.onFocus,
    required this.onSwap,
    required this.onCloseSplit,
    required this.showControls,
  });

  final BrowserTab tab;
  final bool isFocused;
  final VoidCallback onFocus;
  final VoidCallback onSwap;
  final VoidCallback onCloseSplit;
  final bool showControls;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return GestureDetector(
      onTap: onFocus,
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: palette.surface,
          border: Border(
            bottom: BorderSide(
              color: isFocused ? palette.accent : palette.hairline,
              width: isFocused ? 1.5 : 0.8,
            ),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isFocused
                    ? palette.accent
                    : palette.inkMuted.withValues(alpha: 0.4),
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                tab.isBlank ? 'New Tab' : UrlUtils.displayDomain(tab.url),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: isFocused ? FontWeight.w600 : FontWeight.w400,
                  color: isFocused ? palette.inkPrimary : palette.inkMuted,
                ),
              ),
            ),
            if (showControls) ...[
              InkWell(
                onTap: onSwap,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(
                    Icons.swap_horiz_rounded,
                    size: 15,
                    color: palette.inkSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              InkWell(
                onTap: onCloseSplit,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(
                    Icons.close_rounded,
                    size: 15,
                    color: palette.inkSecondary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
