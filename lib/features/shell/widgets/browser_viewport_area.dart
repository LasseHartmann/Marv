import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/marv_theme.dart';
import '../../../core/models/browser_models.dart';
import '../../../core/providers.dart';
import '../../../core/utils/url_utils.dart';
import '../../../engine/marv_webview_host.dart';
import '../../omnibar/start_page.dart';

/// Persistent Single-Stack WebView & In-App Split View container.
/// Keeping every hot WebView as a keyed direct child of the same Stack
/// ensures toggling Split View, dragging the split divider, or switching tabs
/// NEVER destroys or reloads a native platform WebView.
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
    final state = ref.watch(browserControllerProvider);
    final ctrl = ref.read(browserControllerProvider.notifier);
    final palette = context.marv;

    final primaryTab = state.activeTab;
    final secondaryTab = allowSplitView && state.isSplitViewActive
        ? state.splitSecondaryTab
        : null;
    final isSplit = secondaryTab != null && primaryTab != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        const dividerWidth = 10.0;
        final leftWidth =
            isSplit ? (totalWidth - dividerWidth) * state.splitRatio : totalWidth;
        final rightLeft = leftWidth + dividerWidth;
        final rightWidth = isSplit ? (totalWidth - rightLeft) : 0.0;

        // Gather all non-blank hot tabs to keep alive in the Stack
        final hotWebTabs = <BrowserTab>[];
        for (final id in state.hotTabIds) {
          final tab = state.tabById(id);
          if (tab != null && !tab.isBlank) {
            hotWebTabs.add(tab);
          }
        }
        // Ensure currently visible tabs are always included even on first frame
        if (primaryTab != null &&
            !primaryTab.isBlank &&
            !hotWebTabs.any((t) => t.id == primaryTab.id)) {
          hotWebTabs.add(primaryTab);
        }
        if (secondaryTab != null &&
            !secondaryTab.isBlank &&
            !hotWebTabs.any((t) => t.id == secondaryTab.id)) {
          hotWebTabs.add(secondaryTab);
        }

        return Stack(
          children: [
            // Base canvas
            Positioned.fill(child: ColoredBox(color: palette.canvas)),

            // Persistent keyed hot WebView layer
            for (final tab in hotWebTabs)
              _buildPositionedWebView(
                tab: tab,
                primaryId: primaryTab?.id,
                secondaryId: secondaryTab?.id,
                isSplit: isSplit,
                leftWidth: leftWidth,
                rightLeft: rightLeft,
                rightWidth: rightWidth,
                isSecondaryFocused: state.splitFocusedSecondary,
                accent: state.isPrivateSpaceActive
                    ? palette.privateAccent
                    : state.activeSpace.accentColor,
                onFocusPrimary: () => ctrl.setSplitFocus(secondary: false),
                onFocusSecondary: () => ctrl.setSplitFocus(secondary: true),
              ),

            // Blank StartPage overlay for primary pane when primary tab is blank
            if (primaryTab != null && primaryTab.isBlank)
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
                    key: ValueKey('start_${primaryTab.id}'),
                    tabId: primaryTab.id,
                    onOpenBookmarks: onOpenBookmarks,
                    onOpenReadingList: onOpenReadingList,
                    onOpenHistory: onOpenHistory,
                    onOpenDownloads: onOpenDownloads,
                  ),
                ),
              ),

            // Blank StartPage overlay for secondary pane in Split View
            if (isSplit && secondaryTab.isBlank)
              Positioned(
                left: rightLeft,
                top: 0,
                bottom: 0,
                width: rightWidth,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTapDown: (_) => ctrl.setSplitFocus(secondary: true),
                  child: StartPage(
                    key: ValueKey('start_${secondaryTab.id}'),
                    tabId: secondaryTab.id,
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
                child: _SplitPaneMiniBar(
                  tab: primaryTab,
                  isFocused: !state.splitFocusedSecondary,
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
                child: _SplitPaneMiniBar(
                  tab: secondaryTab,
                  isFocused: state.splitFocusedSecondary,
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
                      final next = state.splitRatio +
                          (details.delta.dx / totalWidth);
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

            // Subtle loading hairline bar across the top edge of active pane
            if (primaryTab != null &&
                primaryTab.isLoading &&
                !primaryTab.isBlank)
              Positioned(
                left: 0,
                top: 0,
                width: leftWidth,
                child: LinearProgressIndicator(
                  value: primaryTab.progress > 0.05 ? primaryTab.progress : null,
                  minHeight: 2.5,
                  backgroundColor: Colors.transparent,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    state.isPrivateSpaceActive
                        ? palette.privateAccent
                        : state.activeSpace.accentColor,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildPositionedWebView({
    required BrowserTab tab,
    required String? primaryId,
    required String? secondaryId,
    required bool isSplit,
    required double leftWidth,
    required double rightLeft,
    required double rightWidth,
    required bool isSecondaryFocused,
    required Color accent,
    required VoidCallback onFocusPrimary,
    required VoidCallback onFocusSecondary,
  }) {
    final isPrimary = tab.id == primaryId;
    final isSecondary = isSplit && tab.id == secondaryId;
    final isVisible = isPrimary || isSecondary;

    final left = isSecondary ? rightLeft : 0.0;
    final width = isSecondary ? rightWidth : leftWidth;

    return Positioned(
      key: ValueKey('wv_pos_${tab.id}'),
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
              key: ValueKey('wv_${tab.id}'),
              tab: tab,
            ),
          ),
        ),
      ),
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
                color: isFocused ? palette.accent : palette.inkMuted.withValues(alpha: 0.4),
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
