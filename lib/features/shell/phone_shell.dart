import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/models/browser_models.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import '../omnibar/omnibar_overlay.dart';
import '../page_tools/find_in_page_bar.dart';
import 'widgets/browser_viewport_area.dart';

/// Dia-inspired Phone Shell (< 768dp):
/// - Dynamic page-color top safe-area wash
/// - Floating frosted glass bottom pill bar that collapses into a slim
///   domain chip on scroll
/// - Horizontal swipe on pill switches adjacent tabs with haptics
/// - Vertical swipe up on pill opens the visual Tab Grid & Spaces switcher
/// - Interactive screen-edge back/forward gestures
class PhoneShell extends ConsumerStatefulWidget {
  const PhoneShell({
    super.key,
    required this.onOpenTabSwitcher,
    required this.onOpenSiteInfo,
    required this.onOpenQuickMenu,
    required this.onOpenBookmarks,
    required this.onOpenReadingList,
    required this.onOpenHistory,
    required this.onOpenDownloads,
  });

  final VoidCallback onOpenTabSwitcher;
  final VoidCallback onOpenSiteInfo;
  final VoidCallback onOpenQuickMenu;
  final VoidCallback onOpenBookmarks;
  final VoidCallback onOpenReadingList;
  final VoidCallback onOpenHistory;
  final VoidCallback onOpenDownloads;

  @override
  ConsumerState<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends ConsumerState<PhoneShell> {
  double _pillDragDx = 0;
  double _edgeSwipeDx = 0;
  bool _edgeFromLeft = true;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(browserControllerProvider);
    final ctrl = ref.read(browserControllerProvider.notifier);
    final palette = context.marv;
    final activeTab = state.activeTab;

    final pageColor = UrlUtils.parseHexColor(activeTab?.themeColorHex);
    final spaceAccent = state.isPrivateSpaceActive
        ? palette.privateAccent
        : state.activeSpace.accentColor;
    final topWash = palette.tintedFrame(
      pageColor,
      fallbackAccent: state.isPrivateSpaceActive ? palette.privateAccent : null,
      strength: 0.14,
    );
    final pillColor = palette.tintedChrome(
      pageColor,
      fallbackAccent: state.isPrivateSpaceActive ? palette.privateAccent : null,
      strength: 0.18,
    );
    final collapsed =
        state.bottomPillCollapsed && activeTab != null && !activeTab.isBlank;

    return Scaffold(
      backgroundColor: palette.canvas,
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          Column(
            children: [
              // Dynamic page-tinted top safe area (seamless on blank Start Page)
              if (activeTab != null && !activeTab.isBlank)
                AnimatedContainer(
                  duration: MarvMotion.tintTransition,
                  curve: MarvMotion.calmCurve,
                  height: MediaQuery.paddingOf(context).top,
                  color: topWash,
                ),
              Expanded(
                child: BrowserViewportArea(
                  allowSplitView: false,
                  onOpenBookmarks: widget.onOpenBookmarks,
                  onOpenReadingList: widget.onOpenReadingList,
                  onOpenHistory: widget.onOpenHistory,
                  onOpenDownloads: widget.onOpenDownloads,
                ),
              ),
            ],
          ),

          // Subtle bottom fade scrim so the floating pill stays crisp over any page
          if (!state.omnibarOpen && !state.findInPageOpen && activeTab != null && !activeTab.isBlank)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: MediaQuery.paddingOf(context).bottom + (collapsed ? 52 : 96),
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        palette.canvas.withValues(alpha: 0.0),
                        palette.canvas.withValues(alpha: collapsed ? 0.35 : 0.65),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // Left screen-edge interactive Back gesture
          if (activeTab != null && !activeTab.isBlank && activeTab.canGoBack)
            Positioned(
              left: 0,
              top: 100,
              bottom: 120,
              width: 22,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: (_) => setState(() {
                  _edgeFromLeft = true;
                  _edgeSwipeDx = 0;
                }),
                onHorizontalDragUpdate: (d) => setState(() {
                  _edgeSwipeDx = (_edgeSwipeDx + d.delta.dx).clamp(0, 90);
                }),
                onHorizontalDragEnd: (_) {
                  if (_edgeSwipeDx > 52) {
                    HapticFeedback.lightImpact();
                    ctrl.goBack();
                  }
                  setState(() => _edgeSwipeDx = 0);
                },
                onHorizontalDragCancel: () => setState(() => _edgeSwipeDx = 0),
              ),
            ),

          // Right screen-edge interactive Forward gesture
          if (activeTab != null && !activeTab.isBlank && activeTab.canGoForward)
            Positioned(
              right: 0,
              top: 100,
              bottom: 120,
              width: 22,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: (_) => setState(() {
                  _edgeFromLeft = false;
                  _edgeSwipeDx = 0;
                }),
                onHorizontalDragUpdate: (d) => setState(() {
                  _edgeSwipeDx = (_edgeSwipeDx - d.delta.dx).clamp(0, 90);
                }),
                onHorizontalDragEnd: (_) {
                  if (_edgeSwipeDx > 52) {
                    HapticFeedback.lightImpact();
                    ctrl.goForward();
                  }
                  setState(() => _edgeSwipeDx = 0);
                },
                onHorizontalDragCancel: () => setState(() => _edgeSwipeDx = 0),
              ),
            ),

          // Interactive edge-swipe directional bubble
          if (_edgeSwipeDx > 8)
            Positioned(
              left: _edgeFromLeft ? 12 + (_edgeSwipeDx * 0.25) : null,
              right: !_edgeFromLeft ? 12 + (_edgeSwipeDx * 0.25) : null,
              top: MediaQuery.sizeOf(context).height * 0.45,
              child: Opacity(
                opacity: (_edgeSwipeDx / 52).clamp(0.2, 1.0),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: _edgeSwipeDx > 52
                        ? spaceAccent
                        : palette.surfaceElevated.withValues(alpha: 0.92),
                    shape: BoxShape.circle,
                    border: Border.all(color: palette.hairline),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                  child: Icon(
                    _edgeFromLeft
                        ? Icons.arrow_back_rounded
                        : Icons.arrow_forward_rounded,
                    size: 20,
                    color: _edgeSwipeDx > 52 ? Colors.white : palette.inkPrimary,
                  ),
                ),
              ),
            ),

          // Find in Page floating bar
          if (state.findInPageOpen)
            Positioned(
              left: 14,
              right: 14,
              bottom: MediaQuery.viewInsetsOf(context).bottom + 14,
              child: const FindInPageBar(),
            ),

          // Floating Dia Bottom Pill Bar
          if (!state.omnibarOpen && !state.findInPageOpen)
            Positioned(
              left: 14,
              right: 14,
              bottom: MediaQuery.paddingOf(context).bottom + 10,
              child: Center(
                child: GestureDetector(
                  onHorizontalDragUpdate: (d) {
                    setState(() {
                      _pillDragDx = (_pillDragDx + d.delta.dx).clamp(-56, 56);
                    });
                  },
                  onHorizontalDragEnd: (details) {
                    final v = details.primaryVelocity ?? 0;
                    if (_pillDragDx < -28 || v < -320) {
                      HapticFeedback.selectionClick();
                      ctrl.switchAdjacentTab(1);
                    } else if (_pillDragDx > 28 || v > 320) {
                      HapticFeedback.selectionClick();
                      ctrl.switchAdjacentTab(-1);
                    }
                    setState(() => _pillDragDx = 0);
                  },
                  onHorizontalDragCancel: () =>
                      setState(() => _pillDragDx = 0),
                  onVerticalDragEnd: (details) {
                    if ((details.primaryVelocity ?? 0) < -260) {
                      HapticFeedback.lightImpact();
                      widget.onOpenTabSwitcher();
                    }
                  },
                  child: Transform.translate(
                    offset: Offset(_pillDragDx * 0.25, 0),
                    child: _FloatingBottomPill(
                      tab: activeTab,
                      collapsed: collapsed,
                      pillColor: pillColor,
                      accent: spaceAccent,
                      tabCount: state.activeSpaceTabs.length,
                      isPrivate: state.isPrivateSpaceActive,
                      onExpand: () => ctrl.setBottomPillCollapsed(false),
                      onTapAddress: () => ctrl.setOmnibarOpen(true),
                      onTapShield: widget.onOpenSiteInfo,
                      onTapReload: ctrl.reloadOrStop,
                      onTapTabs: widget.onOpenTabSwitcher,
                      onTapMenu: widget.onOpenQuickMenu,
                    ),
                  ),
                ),
              ),
            ),

          // Full Omnibar Edit Overlay
          if (state.omnibarOpen && activeTab != null)
            OmnibarOverlay(
              tab: activeTab,
              onClose: () => ctrl.setOmnibarOpen(false),
            ),
        ],
      ),
    );
  }
}

class _FloatingBottomPill extends StatelessWidget {
  const _FloatingBottomPill({
    required this.tab,
    required this.collapsed,
    required this.pillColor,
    required this.accent,
    required this.tabCount,
    required this.isPrivate,
    required this.onExpand,
    required this.onTapAddress,
    required this.onTapShield,
    required this.onTapReload,
    required this.onTapTabs,
    required this.onTapMenu,
  });

  final BrowserTab? tab;
  final bool collapsed;
  final Color pillColor;
  final Color accent;
  final int tabCount;
  final bool isPrivate;
  final VoidCallback onExpand;
  final VoidCallback onTapAddress;
  final VoidCallback onTapShield;
  final VoidCallback onTapReload;
  final VoidCallback onTapTabs;
  final VoidCallback onTapMenu;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final domain = tab == null || tab!.isBlank
        ? 'Search or enter URL'
        : UrlUtils.displayDomain(tab!.url);

    if (collapsed) {
      return GestureDetector(
        onTap: onExpand,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: AnimatedContainer(
              duration: MarvMotion.chromeCollapse,
              curve: MarvMotion.calmCurve,
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: pillColor.withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: palette.hairline.withValues(alpha: 0.85),
                  width: 0.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: palette.isDark ? 0.32 : 0.10),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isPrivate) ...[
                    Icon(Icons.shield_outlined, size: 12, color: accent),
                    const SizedBox(width: 5),
                  ],
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 190),
                    child: Text(
                      domain,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: palette.inkSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: AnimatedContainer(
          duration: MarvMotion.tintTransition,
          curve: MarvMotion.calmCurve,
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: pillColor,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: isPrivate
                  ? palette.privateAccent.withValues(alpha: 0.45)
                  : palette.hairline,
              width: 0.9,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: palette.isDark ? 0.36 : 0.10,
                ),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: [
              // Shield / SSL info trigger
              IconButton(
                tooltip: 'Site info & Shield',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  tab == null || tab!.isBlank
                      ? (isPrivate
                          ? Icons.shield_outlined
                          : Icons.search_rounded)
                      : (tab!.isSecure
                          ? Icons.verified_user_outlined
                          : Icons.warning_amber_rounded),
                  size: 19,
                  color: tab == null || tab!.isBlank
                      ? accent
                      : (tab!.isSecure
                          ? palette.shieldGreen
                          : palette.dangerRed),
                ),
                onPressed: tab == null || tab!.isBlank
                    ? onTapAddress
                    : onTapShield,
              ),

              // Address / Domain tap target
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTapAddress,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        domain,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w500,
                          color: tab == null || tab!.isBlank
                              ? palette.inkMuted
                              : palette.inkPrimary,
                        ),
                      ),
                      if (tab != null &&
                          !tab!.isBlank &&
                          tab!.blockedCount > 0)
                        Text(
                          '${tab!.blockedCount} blocked',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: palette.inkMuted,
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              // Reload / Stop button when viewing a web page
              if (tab != null && !tab!.isBlank)
                IconButton(
                  tooltip: tab!.isLoading ? 'Stop' : 'Reload',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    tab!.isLoading
                        ? Icons.close_rounded
                        : Icons.refresh_rounded,
                    size: 19,
                    color: palette.inkSecondary,
                  ),
                  onPressed: onTapReload,
                ),

              // Tab Counter Pill
              GestureDetector(
                onTap: onTapTabs,
                child: Container(
                  width: 30,
                  height: 30,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isPrivate ? accent : palette.inkSecondary,
                      width: 1.5,
                    ),
                  ),
                  child: Text(
                    tabCount > 99 ? '∞' : '$tabCount',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isPrivate ? accent : palette.inkPrimary,
                    ),
                  ),
                ),
              ),

              // Overflow quick menu
              IconButton(
                tooltip: 'More',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.more_horiz_rounded,
                  size: 21,
                  color: palette.inkSecondary,
                ),
                onPressed: onTapMenu,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
