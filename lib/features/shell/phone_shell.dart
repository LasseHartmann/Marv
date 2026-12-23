import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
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
import '../tabs/window_deck_overview.dart';
import 'widgets/browser_viewport_area.dart';
import 'widgets/favicon_badge.dart';

/// Dia-inspired Phone Shell (< 768dp):
/// - Zero-overlap docked bottom pill tray on web pages tinted to the page's bottom color
/// - Pull-only collapse/expand (never moves on page scroll)
/// - Interactive 1:1 pull-up morph from the EXPANDED bottom pill into the
///   Arc-style horizontal overlapping Window Deck (disabled on collapsed strip!)
/// - Swipe left/right on pill/strip switches tabs while preserving tucked state
class PhoneShell extends ConsumerStatefulWidget {
  const PhoneShell({
    super.key,
    required this.onOpenSiteInfo,
    required this.onOpenQuickMenu,
    required this.onOpenBookmarks,
    required this.onOpenReadingList,
    required this.onOpenHistory,
    required this.onOpenDownloads,
    required this.onOpenAiSettings,
  });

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

class _PhoneShellState extends ConsumerState<PhoneShell>
    with SingleTickerProviderStateMixin {
  double _pillDragDx = 0;
  double _pillDownDy = 0;
  double _edgeSwipeDx = 0;
  bool _edgeFromLeft = true;
  bool _draggingOverview = false;

  late final AnimationController _overviewCtrl;
  final DraggableScrollableController _marvinSheetCtrl =
      DraggableScrollableController();

  @override
  void initState() {
    super.initState();
    _overviewCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: 0.0,
    );
  }

  @override
  void dispose() {
    _overviewCtrl.dispose();
    _marvinSheetCtrl.dispose();
    super.dispose();
  }

  Future<void> _openOverviewAnimated() async {
    final ctrl = ref.read(browserControllerProvider.notifier);
    ctrl.captureActiveTabSnapshot();
    ctrl.setTabOverviewOpen(true);
    HapticFeedback.lightImpact();
    await _overviewCtrl.animateTo(
      1.0,
      duration: const Duration(milliseconds: 270),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _closeOverviewAnimated() async {
    ref.read(browserControllerProvider.notifier).setTabOverviewOpen(false);
    await _overviewCtrl.animateTo(
      0.0,
      duration: const Duration(milliseconds: 230),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Sync programmatic Back-button close of tab overview
    ref.listen<bool>(
      browserControllerProvider.select((s) => s.tabOverviewOpen),
      (prev, next) {
        if (prev == true && next == false && _overviewCtrl.value > 0) {
          _overviewCtrl.animateTo(
            0.0,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
          );
        }
      },
    );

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
    final trayHairline =
        trayIsLight ? const Color(0x18000000) : const Color(0x22FFFFFF);

    final Color pillBg;
    if (isWebPage) {
      pillBg = trayIsLight
          ? Color.lerp(Colors.white, bottomTrayBg, 0.10)!
          : Color.lerp(const Color(0xFF22252C), bottomTrayBg, 0.22)!;
    } else {
      pillBg = palette.tintedChrome(
        pageColor,
        fallbackAccent:
            state.isPrivateSpaceActive ? palette.privateAccent : null,
        strength: 0.18,
      );
    }

    final collapsed = state.bottomPillCollapsed && isWebPage;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final overlaysClosed = !state.omnibarOpen &&
        !state.findInPageOpen &&
        !(aiAvailable && ai.panelOpen);

    // Core live browsing surface (isolated from viewInsets for 120fps Gboard!)
    // Structural invariant: index 0 is ALWAYS the top-wash spacer (0px on blank
    // Start Pages) and index 1 is ALWAYS the keyed BrowserViewportArea so
    // switching to/from a blank tab never shifts indices or unmounts WebViews.
    final liveBrowserSurface = Column(
      children: [
        AnimatedContainer(
          key: const ValueKey('phone_top_wash'),
          duration: MarvMotion.tintTransition,
          curve: MarvMotion.calmCurve,
          height: isWebPage ? MediaQuery.paddingOf(context).top : 0,
          color: topWash,
        ),
        Expanded(
          key: const ValueKey('phone_viewport_expanded'),
          child: Stack(
            children: [
              BrowserViewportArea(
                key: const ValueKey('phone_browser_viewport'),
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
        if (isWebPage && overlaysClosed)
          Builder(
            builder: (context) {
              final kbInset = MediaQuery.viewInsetsOf(context).bottom;
              if (kbInset >= 60) {
                return SizedBox(height: kbInset);
              }
              return _buildPillGestureWrapper(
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
                      inkPrimary: trayInk,
                      inkSecondary: trayMutedInk,
                      hairline: trayHairline,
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
                      onTapNewTab: () =>
                          ctrl.setOmnibarOpen(true, forNewTab: true),
                      onTapTabs: _openOverviewAnimated,
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );

    return Scaffold(
      backgroundColor: palette.canvas,
      resizeToAvoidBottomInset: false,
      body: AnimatedBuilder(
        animation: _overviewCtrl,
        child: liveBrowserSurface,
        builder: (context, liveChild) {
          final t = _overviewCtrl.value;
          final inMorph = t > 0.001 && t < 0.995;
          final fullyOpen = t >= 0.995;
          final screenSize = MediaQuery.sizeOf(context);
          final cardSize = WindowDeckOverview.computeCardSize(
            screenSize,
            isTablet: false,
          );
          final targetScale = math.min(
            cardSize.width / math.max(1.0, screenSize.width),
            cardSize.height / math.max(1.0, screenSize.height),
          );
          final currentScale = 1.0 - (1.0 - targetScale) * t;
          final currentRadius = 28.0 * t;

          return Stack(
            children: [
              // 1. Arc Window Deck behind the morphing live page while pulling up.
              // Always occupies Stack index 0 so `live_browser_surface_slot`
              // stays permanently at index 1 and never shifts or unmounts.
              Positioned.fill(
                key: const ValueKey('overview_morph_backdrop'),
                child: inMorph
                    ? IgnorePointer(
                        child: WindowDeckOverview(
                          isTablet: false,
                          morphProgress: t,
                          hideCenterCard: true,
                          onSelectTab: (_) async {},
                          onDismiss: () {},
                          onCreateNewTab: () async {},
                          onOpenQuickMenu: widget.onOpenQuickMenu,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),

              // 2. Live Browser Surface — morphs 1:1 into the center window slot!
              // Structural invariant: keep Offstage -> IgnorePointer ->
              // Transform.scale -> DecoratedBox -> ClipRRect -> liveChild
              // permanently in the tree at Stack index 1 so opening/closing
              // the Window Deck NEVER reparents or reloads any WebView.
              Positioned.fill(
                key: const ValueKey('live_browser_surface_slot'),
                child: Offstage(
                  offstage: fullyOpen,
                  child: IgnorePointer(
                    ignoring: t > 0.02,
                    child: Transform.scale(
                      scale: t > 0.001 ? currentScale : 1.0,
                      alignment: Alignment.center,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                            t > 0.001 ? currentRadius : 0.0,
                          ),
                          boxShadow: t > 0.001
                              ? [
                                  BoxShadow(
                                    color: Colors.black
                                        .withValues(alpha: 0.28 * t),
                                    blurRadius: 28 * t,
                                    offset: Offset(0, 12 * t),
                                  ),
                                ]
                              : null,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            t > 0.001 ? currentRadius : 0.0,
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: liveChild,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // 3. Fully interactive Arc Window Deck once open (`t == 1.0`)
              if (fullyOpen)
                Positioned.fill(
                  key: const ValueKey('overview_interactive_deck'),
                  child: WindowDeckOverview(
                    isTablet: false,
                    morphProgress: 1.0,
                    hideCenterCard: false,
                    onSelectTab: (tabId) async {
                      await ctrl.selectTab(tabId);
                      await _closeOverviewAnimated();
                    },
                    onDismiss: _closeOverviewAnimated,
                    onCreateNewTab: () async {
                      await _closeOverviewAnimated();
                      ctrl.setOmnibarOpen(true, forNewTab: true);
                    },
                    onOpenQuickMenu: widget.onOpenQuickMenu,
                  ),
                ),

              // 4. Screen-edge interactive Back/Forward gestures (only while browsing)
              if (t == 0 && isWebPage && activeTab.canGoBack)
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
                    onHorizontalDragCancel: () =>
                        setState(() => _edgeSwipeDx = 0),
                  ),
                ),

              if (t == 0 && isWebPage && activeTab.canGoForward)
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
                    onHorizontalDragCancel: () =>
                        setState(() => _edgeSwipeDx = 0),
                  ),
                ),

              if (t == 0 && _edgeSwipeDx > 8)
                Positioned(
                  left: _edgeFromLeft ? 12 + (_edgeSwipeDx * 0.25) : null,
                  right: !_edgeFromLeft ? 12 + (_edgeSwipeDx * 0.25) : null,
                  top: screenSize.height * 0.45,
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
                        color:
                            _edgeSwipeDx > 52 ? Colors.white : palette.inkPrimary,
                      ),
                    ),
                  ),
                ),

              // 5. Find in Page floating bar
              if (t == 0 && state.findInPageOpen)
                Builder(
                  builder: (context) {
                    final kbInset = MediaQuery.viewInsetsOf(context).bottom;
                    return Positioned(
                      left: 14,
                      right: 14,
                      bottom: kbInset + 14,
                      child: const FindInPageBar(),
                    );
                  },
                ),

              // 6. Inline "Ask Marvin" chip on text selection
              if (t == 0 &&
                  aiAvailable &&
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
                          prompt:
                              'Explain or summarize this highlighted selection.',
                          selectionExcerpt: state.activeSelectionText,
                        );
                      },
                      icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                      label: const Text('Ask Marvin about selection'),
                    ),
                  ),
                ),

              // 7. Minimal 3-Button Zero-Tabs Dock (ONLY Group Switch, + New Tab, and ••• Menu — NO search bar!)
              if (!isWebPage && overlaysClosed && t < 0.995)
                Builder(
                  builder: (context) {
                    if (MediaQuery.viewInsetsOf(context).bottom >= 60) {
                      return const SizedBox.shrink();
                    }
                    final groups = state.tabGroups;
                    return Positioned(
                      left: 24,
                      right: 24,
                      bottom: bottomSafe + 16,
                      child: Opacity(
                        opacity: (1.0 - t * 2.0).clamp(0.0, 1.0),
                        child: _buildPillGestureWrapper(
                          ctrl: ctrl,
                          collapsed: false,
                          allowSwipeDownCollapse: false,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              // Single-button Tab Group switcher
                              SizedBox(
                                width: 52,
                                height: 52,
                                child: Material(
                                  color: palette.surfaceElevated,
                                  shape: CircleBorder(
                                    side: BorderSide(
                                      color: spaceAccent.withValues(alpha: 0.45),
                                      width: 1.4,
                                    ),
                                  ),
                                  elevation: 3,
                                  shadowColor: Colors.black.withValues(
                                    alpha: palette.isDark ? 0.38 : 0.10,
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    key: const ValueKey(
                                        'empty_group_switch_btn'),
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      if (state.isPrivateSpaceActive &&
                                          groups.isNotEmpty) {
                                        ctrl.switchSpace(groups.first.id);
                                      } else if (groups.length > 1) {
                                        final curIdx = groups.indexWhere(
                                          (g) => g.id == state.activeSpaceId,
                                        );
                                        final nextIdx =
                                            (curIdx + 1) % groups.length;
                                        ctrl.switchSpace(groups[nextIdx].id);
                                      } else {
                                        showTabGroupEditorDialog(context, ref);
                                      }
                                    },
                                    onLongPress: () => showTabGroupEditorDialog(
                                      context,
                                      ref,
                                      editing: state.isPrivateSpaceActive
                                          ? null
                                          : state.activeSpace,
                                    ),
                                    child: Tooltip(
                                      message:
                                          'Switch Group (${state.activeSpace.name})',
                                      child: Icon(
                                        spaceIconData(
                                            state.activeSpace.iconName),
                                        size: 21,
                                        color: spaceAccent,
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                              // Center: + New Tab button (pops up bottom search bar)
                              SizedBox(
                                width: 60,
                                height: 60,
                                child: Material(
                                  color: spaceAccent,
                                  shape: const CircleBorder(),
                                  elevation: 6,
                                  shadowColor:
                                      spaceAccent.withValues(alpha: 0.45),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    key: const ValueKey('empty_new_tab_btn'),
                                    onTap: () {
                                      HapticFeedback.lightImpact();
                                      ctrl.setOmnibarOpen(
                                        true,
                                        forNewTab: true,
                                      );
                                    },
                                    child: const Tooltip(
                                      message: 'New Tab',
                                      child: Icon(
                                        Icons.add_rounded,
                                        size: 28,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                              // Right: ••• Quick Menu (Settings, Library, Private Mode)
                              SizedBox(
                                width: 52,
                                height: 52,
                                child: Material(
                                  color: palette.surfaceElevated,
                                  shape: CircleBorder(
                                    side: BorderSide(
                                      color: palette.hairline,
                                      width: 1.2,
                                    ),
                                  ),
                                  elevation: 3,
                                  shadowColor: Colors.black.withValues(
                                    alpha: palette.isDark ? 0.38 : 0.10,
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    key: const ValueKey('empty_more_menu_btn'),
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      widget.onOpenQuickMenu();
                                    },
                                    child: Tooltip(
                                      message: 'Menu & Settings',
                                      child: Icon(
                                        Icons.more_horiz_rounded,
                                        size: 23,
                                        color: palette.inkPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),

              // 8. Bottom Popup Omnibar Overlay (for editing URL or creating a New Tab)
              if (state.omnibarOpen)
                OmnibarOverlay(
                  tab: state.omnibarForNewTab ? null : activeTab,
                  forNewTab: state.omnibarForNewTab || activeTab == null,
                  onClose: () => ctrl.setOmnibarOpen(false),
                ),

              // 9. 3-Detent Draggable Marvin Phone Sheet
              if (t == 0 && aiAvailable && ai.panelOpen)
                Positioned.fill(
                  child: DraggableScrollableSheet(
                    controller: _marvinSheetCtrl,
                    initialChildSize: ai.isStreaming ? 0.36 : 0.62,
                    minChildSize: 0.24,
                    maxChildSize: 0.94,
                    snap: true,
                    snapSizes: const [0.34, 0.62, 0.94],
                    builder: (context, sheetScrollController) =>
                        AiAssistantPanel(
                      isPhoneSheet: true,
                      scrollController: sheetScrollController,
                      sheetController: _marvinSheetCtrl,
                      onOpenAiSettings: widget.onOpenAiSettings,
                    ),
                  ),
                ),
            ],
          );
        },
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
      onVerticalDragStart: (_) {
        _pillDownDy = 0;
        _draggingOverview = false;
        if (!collapsed) {
          _overviewCtrl.stop();
          ctrl.captureActiveTabSnapshot();
        }
      },
      onVerticalDragUpdate: (d) {
        if (collapsed) {
          // Collapsed strip NEVER pulls into Tab Overview — only expands on release!
          return;
        }
        final screenH = MediaQuery.sizeOf(context).height;
        if (_draggingOverview || d.delta.dy < -1.5) {
          _draggingOverview = true;
          final next =
              (_overviewCtrl.value - (d.delta.dy / (screenH * 0.42)))
                  .clamp(0.0, 1.0);
          _overviewCtrl.value = next;
        } else if (allowSwipeDownCollapse) {
          _pillDownDy += d.delta.dy;
        }
      },
      onVerticalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (collapsed) {
          if (v < -120) {
            HapticFeedback.selectionClick();
            ctrl.setBottomPillCollapsed(false);
          }
          return;
        }

        if (_draggingOverview) {
          _draggingOverview = false;
          if (_overviewCtrl.value > 0.20 || v < -320) {
            HapticFeedback.lightImpact();
            ctrl.setTabOverviewOpen(true);
            _overviewCtrl.animateTo(
              1.0,
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
            );
          } else {
            ctrl.setTabOverviewOpen(false);
            _overviewCtrl.animateTo(
              0.0,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
            );
          }
          return;
        }

        if (allowSwipeDownCollapse && (_pillDownDy > 22 || v > 180)) {
          HapticFeedback.selectionClick();
          ctrl.setBottomPillCollapsed(true);
        }
        _pillDownDy = 0;
      },
      onVerticalDragCancel: () {
        if (_draggingOverview) {
          _draggingOverview = false;
          _overviewCtrl.animateTo(
            0.0,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
          );
        }
        _pillDownDy = 0;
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
    required this.onTapNewTab,
    required this.onTapTabs,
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
  final VoidCallback onTapNewTab;
  final VoidCallback onTapTabs;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final domain = tab == null || tab!.isBlank
        ? 'Search or enter URL'
        : UrlUtils.displayDomain(tab!.url);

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

    return AnimatedContainer(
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
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: Row(
        children: [
          if (tab != null && !tab!.isBlank)
            IconButton(
              tooltip: 'Site info & Shield',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                tab!.isSecure
                    ? Icons.verified_user_outlined
                    : Icons.warning_amber_rounded,
                size: 19,
                color: tab!.isSecure ? palette.shieldGreen : palette.dangerRed,
              ),
              onPressed: onTapShield,
            )
          else
            const SizedBox(width: 10),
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
          if (showAiButton && onTapAi != null)
            IconButton(
              tooltip: 'Marvin',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.auto_awesome_rounded,
                size: 19,
                color: accent,
              ),
              onPressed: onTapAi,
            ),
          IconButton(
            key: const ValueKey('bottom_new_tab_btn'),
            tooltip: 'New Tab',
            visualDensity: VisualDensity.compact,
            icon: Icon(
              Icons.add_rounded,
              size: 22,
              color: inkPrimary,
            ),
            onPressed: () {
              HapticFeedback.lightImpact();
              onTapNewTab();
            },
          ),
          GestureDetector(
            key: const ValueKey('tab_counter_pill'),
            onTap: onTapTabs,
            child: Container(
              width: 28,
              height: 28,
              margin: const EdgeInsets.only(left: 2, right: 6),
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
        ],
      ),
    );
  }
}
