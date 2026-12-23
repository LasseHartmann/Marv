import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/ui/agent_live_overlay.dart';
import '../../ai/ui/ai_assistant_panel.dart';
import '../../app/theme/marv_theme.dart';
import '../../core/models/browser_models.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import '../omnibar/omnibar_overlay.dart';
import '../page_tools/find_in_page_bar.dart';
import 'widgets/browser_viewport_area.dart';

/// Dia-inspired Phone Shell (< 768dp):
/// - Zero-overlap docked bottom pill tray on web pages so fixed bottom bars and
///   non-scrollable web apps are never blocked
/// - Adaptive page-matched tray color sampled from the website's bottom edge
/// - Collapses into a slim ~28dp domain strip on scroll down OR manual swipe-down
///   on the pill (works on non-scrollable apps too!)
/// - Swipe left/right on pill switches tabs; swipe up opens Tab Grid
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
    required this.onOpenAiSettings,
  });

  final VoidCallback onOpenTabSwitcher;
  final VoidCallback onOpenSiteInfo;
  final VoidCallback onOpenQuickMenu;
  final VoidCallback onOpenBookmarks;
  final VoidCallback onOpenReadingList;
  final VoidCallback onOpenHistory;
  final VoidCallback onOpenDownloads;
  final VoidCallback onOpenAiSettings;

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
    final ai = ref.watch(aiControllerProvider);
    final aiCtrl = ref.read(aiControllerProvider.notifier);
    final aiAvailable = ai.isAvailableForSpace(
      isPrivateSpace: state.isPrivateSpaceActive,
    );
    final palette = context.marv;
    final activeTab = state.activeTab;
    final isWebPage = activeTab != null && !activeTab.isBlank;

    final pageColor = UrlUtils.parseHexColor(activeTab?.themeColorHex);
    final sampledBottomColor =
        UrlUtils.parseHexColor(activeTab?.bottomColorHex) ?? pageColor;
    final spaceAccent = state.isPrivateSpaceActive
        ? palette.privateAccent
        : state.activeSpace.accentColor;

    final topWash = palette.tintedFrame(
      pageColor,
      fallbackAccent: state.isPrivateSpaceActive ? palette.privateAccent : null,
      strength: 0.14,
    );

    // Adaptive page-matched bottom tray (Safari/Dia style): blends seamlessly
    // into light or dark web pages while keeping Private Space gently accented.
    final Color bottomTrayBg;
    if (state.isPrivateSpaceActive) {
      bottomTrayBg = palette.tintedFrame(
        sampledBottomColor,
        fallbackAccent: palette.privateAccent,
        strength: 0.22,
      );
    } else if (sampledBottomColor != null) {
      bottomTrayBg = sampledBottomColor;
    } else {
      bottomTrayBg = palette.canvas;
    }

    final trayIsLight = bottomTrayBg.computeLuminance() > 0.45;
    final trayInk =
        trayIsLight ? const Color(0xFF171614) : const Color(0xFFF3F2EE);
    final trayMutedInk =
        trayIsLight ? const Color(0xFF5A564F) : const Color(0xFFA2A6B3);
    final trayHairline = trayIsLight
        ? const Color(0x18000000)
        : const Color(0x22FFFFFF);

    // Floating pill sits inside the adaptive tray with crisp elevated contrast
    final Color pillBg;
    if (isWebPage) {
      pillBg = trayIsLight
          ? Color.lerp(Colors.white, bottomTrayBg, 0.10)!
          : Color.lerp(const Color(0xFF22252C), bottomTrayBg, 0.22)!;
    } else {
      pillBg = palette.tintedChrome(
        pageColor,
        fallbackAccent: state.isPrivateSpaceActive ? palette.privateAccent : null,
        strength: 0.18,
      );
    }

    final collapsed = state.bottomPillCollapsed && isWebPage;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final showWebTray = isWebPage &&
        !state.omnibarOpen &&
        !state.findInPageOpen &&
        !(aiAvailable && ai.panelOpen) &&
        keyboardInset < 60;
    final showStartPagePill = !isWebPage &&
        !state.omnibarOpen &&
        !state.findInPageOpen &&
        !(aiAvailable && ai.panelOpen) &&
        keyboardInset < 60;

    return Scaffold(
      backgroundColor: palette.canvas,
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          Column(
            children: [
              // Dynamic page-tinted top safe area (seamless on blank Start Page)
              if (isWebPage)
                AnimatedContainer(
                  duration: MarvMotion.tintTransition,
                  curve: MarvMotion.calmCurve,
                  height: MediaQuery.paddingOf(context).top,
                  color: topWash,
                ),

              // WebView Viewport — NEVER overlapped by the docked bottom tray!
              Expanded(
                child: Stack(
                  children: [
                    BrowserViewportArea(
                      allowSplitView: false,
                      onOpenBookmarks: widget.onOpenBookmarks,
                      onOpenReadingList: widget.onOpenReadingList,
                      onOpenHistory: widget.onOpenHistory,
                      onOpenDownloads: widget.onOpenDownloads,
                    ),
                    if (aiAvailable) const AgentLiveOverlay(),
                  ],
                ),
              ),

              // When typing inside a webpage input, resize cleanly above soft keyboard
              if (isWebPage &&
                  keyboardInset >= 60 &&
                  !state.omnibarOpen &&
                  !state.findInPageOpen &&
                  !(aiAvailable && ai.panelOpen))
                SizedBox(height: keyboardInset),

              // Docked Adaptive Bottom Pill Tray (zero overlap with bottom site buttons!)
              if (showWebTray)
                _buildPillGestureWrapper(
                  ctrl: ctrl,
                  collapsed: collapsed,
                  translateChild: false,
                  child: AnimatedContainer(
                    duration: MarvMotion.chromeCollapse,
                    curve: MarvMotion.calmCurve,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: bottomTrayBg,
                      border: Border(
                        top: BorderSide(color: trayHairline, width: 0.6),
                      ),
                    ),
                    padding: EdgeInsets.fromLTRB(
                      12,
                      collapsed ? 4 : 7,
                      12,
                      bottomSafe + (collapsed ? 4 : 8),
                    ),
                    child: Transform.translate(
                      offset: Offset(_pillDragDx * 0.25, 0),
                      child: _FloatingBottomPill(
                        tab: activeTab,
                        collapsed: collapsed,
                        pillColor: pillBg,
                        inkPrimary: isWebPage ? trayInk : palette.inkPrimary,
                        inkSecondary:
                            isWebPage ? trayMutedInk : palette.inkSecondary,
                        hairline: isWebPage ? trayHairline : palette.hairline,
                        accent: spaceAccent,
                        tabCount: state.activeSpaceTabs.length,
                        isPrivate: state.isPrivateSpaceActive,
                        showAiButton: aiAvailable,
                        isDockedTray: true,
                        onTapAi: aiCtrl.openPanel,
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
            ],
          ),

          // Left screen-edge interactive Back gesture
          if (isWebPage && activeTab.canGoBack)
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
          if (isWebPage && activeTab.canGoForward)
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
              bottom: keyboardInset + 14,
              child: const FindInPageBar(),
            ),

          // Inline "Ask Marv" chip when text is highlighted on a page
          if (aiAvailable &&
              !ai.panelOpen &&
              !state.omnibarOpen &&
              state.activeSelectionText.isNotEmpty)
            Positioned(
              left: 16,
              right: 16,
              bottom: bottomSafe + (collapsed ? 48 : 84),
              child: Center(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  onPressed: () {
                    aiCtrl.sendPrompt(
                      prompt: 'Explain or summarize this highlighted selection.',
                      selectionExcerpt: state.activeSelectionText,
                    );
                  },
                  icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                  label: const Text('Ask Marv about selection'),
                ),
              ),
            ),

          // Floating Pill on Blank Start Page (flows seamlessly over Space backdrop)
          if (showStartPagePill)
            Positioned(
              left: 14,
              right: 14,
              bottom: bottomSafe + 10,
              child: _buildPillGestureWrapper(
                ctrl: ctrl,
                collapsed: false,
                allowSwipeDownCollapse: false,
                child: _FloatingBottomPill(
                  tab: activeTab,
                  collapsed: false,
                  pillColor: pillBg,
                  inkPrimary: palette.inkPrimary,
                  inkSecondary: palette.inkSecondary,
                  hairline: palette.hairline,
                  accent: spaceAccent,
                  tabCount: state.activeSpaceTabs.length,
                  isPrivate: state.isPrivateSpaceActive,
                  showAiButton: aiAvailable,
                  isDockedTray: false,
                  onTapAi: aiCtrl.openPanel,
                  onExpand: () => ctrl.setBottomPillCollapsed(false),
                  onTapAddress: () => ctrl.setOmnibarOpen(true),
                  onTapShield: widget.onOpenSiteInfo,
                  onTapReload: ctrl.reloadOrStop,
                  onTapTabs: widget.onOpenTabSwitcher,
                  onTapMenu: widget.onOpenQuickMenu,
                ),
              ),
            ),

          // Full Omnibar Edit Overlay
          if (state.omnibarOpen && activeTab != null)
            OmnibarOverlay(
              tab: activeTab,
              onClose: () => ctrl.setOmnibarOpen(false),
            ),

          // 3-Detent Draggable Phone AI Sheet (allows watching the live page above!)
          if (aiAvailable && ai.panelOpen)
            Positioned.fill(
              child: DraggableScrollableSheet(
                initialChildSize: ai.isStreaming ? 0.38 : 0.62,
                minChildSize: 0.28,
                maxChildSize: 0.93,
                snap: true,
                snapSizes: const [0.36, 0.62, 0.93],
                builder: (context, sheetScrollController) => AiAssistantPanel(
                  isPhoneSheet: true,
                  scrollController: sheetScrollController,
                  onOpenAiSettings: widget.onOpenAiSettings,
                  dragHandle: Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(top: 10, bottom: 2),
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
      ),
    );
  }

  Widget _buildPillGestureWrapper({
    required dynamic ctrl,
    required bool collapsed,
    required Widget child,
    bool allowSwipeDownCollapse = true,
    bool translateChild = true,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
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
      onHorizontalDragCancel: () => setState(() => _pillDragDx = 0),
      onVerticalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (collapsed && v < -140) {
          HapticFeedback.selectionClick();
          ctrl.setBottomPillCollapsed(false);
        } else if (!collapsed && v < -240) {
          HapticFeedback.lightImpact();
          widget.onOpenTabSwitcher();
        } else if (!collapsed && allowSwipeDownCollapse && v > 200) {
          HapticFeedback.selectionClick();
          ctrl.setBottomPillCollapsed(true);
        }
      },
      child: translateChild
          ? Transform.translate(
              offset: Offset(_pillDragDx * 0.25, 0),
              child: child,
            )
          : child,
    );
  }
}

class _FloatingBottomPill extends StatelessWidget {
  const _FloatingBottomPill({
    required this.tab,
    required this.collapsed,
    required this.pillColor,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.hairline,
    required this.accent,
    required this.tabCount,
    required this.isPrivate,
    required this.isDockedTray,
    this.showAiButton = false,
    this.onTapAi,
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
  final Color inkPrimary;
  final Color inkSecondary;
  final Color hairline;
  final Color accent;
  final int tabCount;
  final bool isPrivate;
  final bool isDockedTray;
  final bool showAiButton;
  final VoidCallback? onTapAi;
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

    // Slim docked domain strip (~26dp) when scrolled down or manually tucked
    if (collapsed) {
      return GestureDetector(
        key: const ValueKey('collapsed_domain_strip'),
        behavior: HitTestBehavior.opaque,
        onTap: onExpand,
        child: SizedBox(
          height: 26,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isPrivate) ...[
                  Icon(Icons.shield_outlined, size: 12, color: accent),
                  const SizedBox(width: 5),
                ] else if (tab != null && !tab!.isSecure) ...[
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 12,
                    color: palette.dangerRed,
                  ),
                  const SizedBox(width: 4),
                ],
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 230),
                  child: Text(
                    domain,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: inkSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final pillBody = AnimatedContainer(
      key: const ValueKey('expanded_bottom_pill'),
      duration: MarvMotion.tintTransition,
      curve: MarvMotion.calmCurve,
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: pillColor,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: isPrivate
              ? palette.privateAccent.withValues(alpha: 0.45)
              : hairline,
          width: 0.9,
        ),
        boxShadow: isDockedTray
            ? [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: pillColor.computeLuminance() > 0.45 ? 0.06 : 0.22,
                  ),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ]
            : [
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
                  ? (isPrivate ? Icons.shield_outlined : Icons.search_rounded)
                  : (tab!.isSecure
                      ? Icons.verified_user_outlined
                      : Icons.warning_amber_rounded),
              size: 19,
              color: tab == null || tab!.isBlank
                  ? accent
                  : (tab!.isSecure ? palette.shieldGreen : palette.dangerRed),
            ),
            onPressed: tab == null || tab!.isBlank ? onTapAddress : onTapShield,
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
                          ? inkSecondary
                          : inkPrimary,
                    ),
                  ),
                  if (tab != null && !tab!.isBlank && tab!.blockedCount > 0)
                    Text(
                      '${tab!.blockedCount} blocked',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: inkSecondary,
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
                tab!.isLoading ? Icons.close_rounded : Icons.refresh_rounded,
                size: 19,
                color: inkSecondary,
              ),
              onPressed: onTapReload,
            ),

          // Subtle Marv AI sparkle trigger (hidden until an API key is added)
          if (showAiButton && onTapAi != null)
            IconButton(
              tooltip: 'Marv AI',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.auto_awesome_rounded,
                size: 19,
                color: accent,
              ),
              onPressed: onTapAi,
            ),

          // Tab Counter Pill
          GestureDetector(
            onTap: onTapTabs,
            child: Container(
              width: 28,
              height: 28,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: isPrivate ? accent : inkSecondary,
                  width: 1.5,
                ),
              ),
              child: Text(
                tabCount > 99 ? '∞' : '$tabCount',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: isPrivate ? accent : inkPrimary,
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
              color: inkSecondary,
            ),
            onPressed: onTapMenu,
          ),
        ],
      ),
    );

    if (isDockedTray) return pillBody;

    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: pillBody,
      ),
    );
  }
}
