import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../ai/ui/agent_live_overlay.dart';
import '../../ai/ui/ai_assistant_panel.dart';
import '../../app/theme/marv_theme.dart';
import '../../core/database/marv_database.dart';
import '../../core/models/browser_models.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import '../omnibar/omnibar_overlay.dart';
import '../page_tools/find_in_page_bar.dart';
import 'widgets/browser_viewport_area.dart';
import 'widgets/favicon_badge.dart';

/// Dia-inspired iPad & Tablet Shell (>= 768dp):
/// - Top Dia-style tab strip with fluid page-color active-tab tinting
/// - Unified Command / Address Bar
/// - Collapsible Left Sidebar (`⌘\`) with Spaces, Favorites & Library links
/// - In-App Split View (`⌘⇧S`) running two live tabs side-by-side
/// - Reserved right-hand AI panel slot for Phase 2
/// - Full iPad hardware keyboard shortcuts
class TabletShell extends ConsumerStatefulWidget {
  const TabletShell({
    super.key,
    required this.onOpenTabSwitcher,
    required this.onOpenSiteInfo,
    required this.onOpenBookmarks,
    required this.onOpenReadingList,
    required this.onOpenHistory,
    required this.onOpenDownloads,
    required this.onOpenSettings,
    required this.onCreateSpace,
    required this.onOpenAiSettings,
  });

  final VoidCallback onOpenTabSwitcher;
  final VoidCallback onOpenSiteInfo;
  final VoidCallback onOpenBookmarks;
  final VoidCallback onOpenReadingList;
  final VoidCallback onOpenHistory;
  final VoidCallback onOpenDownloads;
  final VoidCallback onOpenSettings;
  final VoidCallback onCreateSpace;
  final VoidCallback onOpenAiSettings;

  @override
  ConsumerState<TabletShell> createState() => _TabletShellState();
}

class _TabletShellState extends ConsumerState<TabletShell> {
  final TextEditingController _urlCtrl = TextEditingController();
  final FocusNode _urlFocus = FocusNode();
  String _lastSyncedUrl = '';
  double _chromeDragDy = 0;

  @override
  void initState() {
    super.initState();
    _urlFocus.addListener(() {
      if (_urlFocus.hasFocus && _urlCtrl.text.isNotEmpty) {
        _urlCtrl.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _urlCtrl.text.length,
        );
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _urlFocus.dispose();
    super.dispose();
  }

  void _syncAddressBar(BrowserTab? focusedTab) {
    if (_urlFocus.hasFocus) return;
    final nextText = (focusedTab == null || focusedTab.isBlank)
        ? ''
        : focusedTab.url;
    if (nextText != _lastSyncedUrl) {
      _lastSyncedUrl = nextText;
      _urlCtrl.text = nextText;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(browserControllerProvider);
    final ctrl = ref.read(browserControllerProvider.notifier);
    final ai = ref.watch(aiControllerProvider);
    final aiCtrl = ref.read(aiControllerProvider.notifier);
    final aiAvailable = ai.isAvailableForSpace(
      isPrivateSpace: state.isPrivateSpaceActive,
    );
    final downloads = ref.watch(downloadControllerProvider);
    final palette = context.marv;

    final focusedTab = state.focusedTab;
    _syncAddressBar(focusedTab);

    final pageColor = UrlUtils.parseHexColor(focusedTab?.themeColorHex);
    final spaceAccent = state.isPrivateSpaceActive
        ? palette.privateAccent
        : state.activeSpace.accentColor;
    final frameBg = palette.tintedFrame(
      pageColor,
      fallbackAccent: state.isPrivateSpaceActive ? palette.privateAccent : null,
      strength: 0.14,
    );
    final activeTabBg = palette.tintedChrome(
      pageColor,
      fallbackAccent: spaceAccent,
      strength: 0.20,
    );
    final hasActiveDownloads =
        downloads.any((d) => d.status == DownloadStatus.downloading);
    final hasWebPage = focusedTab != null && !focusedTab.isBlank;
    final chromeMinimized = state.tabletChromeMinimized &&
        hasWebPage &&
        !_urlFocus.hasFocus &&
        !state.omnibarOpen;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyE, meta: true): () {
          if (aiAvailable) aiCtrl.togglePanel();
        },
        const SingleActivator(LogicalKeyboardKey.keyE, control: true): () {
          if (aiAvailable) aiCtrl.togglePanel();
        },
        const SingleActivator(LogicalKeyboardKey.keyL, meta: true): () =>
            _urlFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.keyL, control: true): () =>
            _urlFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.keyT, meta: true): () =>
            ctrl.setOmnibarOpen(true, forNewTab: true),
        const SingleActivator(LogicalKeyboardKey.keyT, control: true): () =>
            ctrl.setOmnibarOpen(true, forNewTab: true),
        const SingleActivator(LogicalKeyboardKey.keyW, meta: true): () {
          final id = state.focusedTab?.id;
          if (id != null) ctrl.closeTab(id);
        },
        const SingleActivator(LogicalKeyboardKey.keyW, control: true): () {
          final id = state.focusedTab?.id;
          if (id != null) ctrl.closeTab(id);
        },
        const SingleActivator(LogicalKeyboardKey.keyT,
            meta: true, shift: true): ctrl.reopenLastClosedTab,
        const SingleActivator(LogicalKeyboardKey.keyT,
            control: true, shift: true): ctrl.reopenLastClosedTab,
        const SingleActivator(LogicalKeyboardKey.keyR, meta: true):
            ctrl.reloadOrStop,
        const SingleActivator(LogicalKeyboardKey.keyR, control: true):
            ctrl.reloadOrStop,
        const SingleActivator(LogicalKeyboardKey.bracketLeft, meta: true):
            ctrl.goBack,
        const SingleActivator(LogicalKeyboardKey.bracketRight, meta: true):
            ctrl.goForward,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
            ctrl.openFindInPage,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            ctrl.openFindInPage,
        const SingleActivator(LogicalKeyboardKey.backslash, meta: true):
            ctrl.toggleSidebar,
        const SingleActivator(LogicalKeyboardKey.backslash, control: true):
            ctrl.toggleSidebar,
        const SingleActivator(LogicalKeyboardKey.keyS,
            meta: true, shift: true): () => ctrl.toggleSplitView(),
        const SingleActivator(LogicalKeyboardKey.keyS,
            control: true, shift: true): () => ctrl.toggleSplitView(),
        const SingleActivator(LogicalKeyboardKey.keyP,
            meta: true, shift: true): () =>
            ctrl.switchSpace(MarvDatabase.privateSpaceId),
        const SingleActivator(LogicalKeyboardKey.equal, meta: true): () {
          final z = state.focusedTab?.zoomScale ?? 1.0;
          ctrl.setPageZoom(z + 0.1);
        },
        const SingleActivator(LogicalKeyboardKey.minus, meta: true): () {
          final z = state.focusedTab?.zoomScale ?? 1.0;
          ctrl.setPageZoom(z - 0.1);
        },
        const SingleActivator(LogicalKeyboardKey.digit0, meta: true): () =>
            ctrl.setPageZoom(1.0),
        for (var i = 1; i <= 9; i++)
          SingleActivator(
            LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i - 1),
            meta: true,
          ): () => ctrl.selectTabByIndex(i - 1),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: palette.canvas,
          body: Column(
            children: [
              // Safari-style Minimizable Top Chrome Frame (scroll OR vertical drag)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: (_) => _chromeDragDy = 0,
                onVerticalDragUpdate: (d) => _chromeDragDy += d.delta.dy,
                onVerticalDragEnd: (details) {
                  final v = details.primaryVelocity ?? 0;
                  if (!chromeMinimized &&
                      hasWebPage &&
                      (_chromeDragDy < -18 || v < -220)) {
                    HapticFeedback.selectionClick();
                    ctrl.setTabletChromeMinimized(true);
                  } else if (chromeMinimized &&
                      (_chromeDragDy > 14 || v > 180)) {
                    HapticFeedback.selectionClick();
                    ctrl.setTabletChromeMinimized(false);
                  }
                  _chromeDragDy = 0;
                },
                onVerticalDragCancel: () => _chromeDragDy = 0,
                child: AnimatedContainer(
                  duration: MarvMotion.tintTransition,
                  curve: MarvMotion.calmCurve,
                  color: frameBg,
                  padding: EdgeInsets.only(
                    top: MediaQuery.paddingOf(context).top +
                        (chromeMinimized ? 2 : 6),
                    left: 10,
                    right: 10,
                    bottom: chromeMinimized ? 4 : 6,
                  ),
                  child: AnimatedCrossFade(
                    duration: MarvMotion.chromeCollapse,
                    sizeCurve: MarvMotion.calmCurve,
                    firstCurve: Curves.easeOut,
                    secondCurve: Curves.easeOut,
                    crossFadeState: chromeMinimized
                        ? CrossFadeState.showSecond
                        : CrossFadeState.showFirst,
                    secondChild: InkWell(
                      key: const ValueKey('tablet_minimized_url_strip'),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        ctrl.setTabletChromeMinimized(false);
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        height: 26,
                        width: double.infinity,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (hasWebPage) ...[
                              Icon(
                                focusedTab.isSecure
                                    ? Icons.verified_user_outlined
                                    : Icons.warning_amber_rounded,
                                size: 13,
                                color: focusedTab.isSecure
                                    ? palette.shieldGreen
                                    : palette.dangerRed,
                              ),
                              const SizedBox(width: 6),
                            ],
                            Flexible(
                              child: Text(
                                hasWebPage
                                    ? UrlUtils.displayDomain(focusedTab.url)
                                    : state.activeSpace.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: palette.inkSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: palette.inkMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                    firstChild: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                    // Row 1: Dia Top Tab Strip
                    SizedBox(
                      height: 36,
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: 'Toggle Sidebar (⌘\\)',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              state.sidebarOpen
                                  ? Icons.view_sidebar_rounded
                                  : Icons.view_sidebar_outlined,
                              size: 19,
                              color: palette.inkSecondary,
                            ),
                            onPressed: ctrl.toggleSidebar,
                          ),
                          // Active Space Chip
                          InkWell(
                            onTap: widget.onOpenTabSwitcher,
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: spaceAccent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    spaceIconData(state.activeSpace.iconName),
                                    size: 14,
                                    color: spaceAccent,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    state.activeSpace.name,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: spaceAccent,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),

                          // Scrollable Dia Tab Capsules
                          Expanded(
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: state.activeSpaceTabs.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 6),
                              itemBuilder: (context, idx) {
                                final t = state.activeSpaceTabs[idx];
                                final isPrimary = t.id == state.activeTabId;
                                final isSecondary =
                                    state.isSplitViewActive &&
                                    t.id == state.splitSecondaryTabId;
                                final isSelected = isPrimary || isSecondary;

                                return _DiaTabCapsule(
                                  tab: t,
                                  isSelected: isSelected,
                                  isSecondary: isSecondary,
                                  selectedColor: activeTabBg,
                                  accent: spaceAccent,
                                  onTap: () => ctrl.selectTab(t.id),
                                  onLongPress: () =>
                                      ctrl.toggleSplitView(secondaryTabId: t.id),
                                  onClose: () => ctrl.closeTab(t.id),
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'New Tab (⌘T)',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.add_rounded,
                              size: 20,
                              color: palette.inkSecondary,
                            ),
                            onPressed: () =>
                                ctrl.setOmnibarOpen(true, forNewTab: true),
                          ),
                          IconButton(
                            tooltip: 'Split View (⌘⇧S)',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.vertical_split_rounded,
                              size: 19,
                              color: state.isSplitViewActive
                                  ? spaceAccent
                                  : palette.inkSecondary,
                            ),
                            onPressed: () => ctrl.toggleSplitView(),
                          ),
                          IconButton(
                            tooltip: 'Tab Overview',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.grid_view_rounded,
                              size: 18,
                              color: palette.inkSecondary,
                            ),
                            onPressed: widget.onOpenTabSwitcher,
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 6),

                    // Row 2: Unified Command / Address Bar
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Back (⌘[)',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.arrow_back_rounded,
                            size: 19,
                            color: (focusedTab?.canGoBack ?? false)
                                ? palette.inkPrimary
                                : palette.inkMuted.withValues(alpha: 0.4),
                          ),
                          onPressed: (focusedTab?.canGoBack ?? false)
                              ? ctrl.goBack
                              : null,
                        ),
                        IconButton(
                          tooltip: 'Forward (⌘])',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.arrow_forward_rounded,
                            size: 19,
                            color: (focusedTab?.canGoForward ?? false)
                                ? palette.inkPrimary
                                : palette.inkMuted.withValues(alpha: 0.4),
                          ),
                          onPressed: (focusedTab?.canGoForward ?? false)
                              ? ctrl.goForward
                              : null,
                        ),
                        IconButton(
                          tooltip: (focusedTab?.isLoading ?? false)
                              ? 'Stop'
                              : 'Reload (⌘R)',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            (focusedTab?.isLoading ?? false)
                                ? Icons.close_rounded
                                : Icons.refresh_rounded,
                            size: 19,
                            color: palette.inkSecondary,
                          ),
                          onPressed: ctrl.reloadOrStop,
                        ),
                        const SizedBox(width: 6),

                        // Unified Omnibar Pill
                        Expanded(
                          child: Container(
                            height: 38,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: palette.surfaceElevated
                                  .withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: _urlFocus.hasFocus
                                    ? spaceAccent.withValues(alpha: 0.7)
                                    : palette.hairline,
                              ),
                            ),
                            child: Row(
                              children: [
                                if (focusedTab != null && !focusedTab.isBlank) ...[
                                  InkWell(
                                    onTap: widget.onOpenSiteInfo,
                                    borderRadius: BorderRadius.circular(8),
                                    child: Padding(
                                      padding: const EdgeInsets.all(4),
                                      child: Icon(
                                        focusedTab.isSecure
                                            ? Icons.verified_user_outlined
                                            : Icons.warning_amber_rounded,
                                        size: 16,
                                        color: focusedTab.isSecure
                                            ? palette.shieldGreen
                                            : palette.dangerRed,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Expanded(
                                  child: TextField(
                                    controller: _urlCtrl,
                                    focusNode: _urlFocus,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: palette.inkPrimary,
                                    ),
                                    decoration: InputDecoration(
                                      hintText:
                                          'Search ${state.defaultSearchEngine.name}, enter URL, or use !bangs (⌘L)',
                                      hintStyle: TextStyle(
                                        fontSize: 13.5,
                                        color: palette.inkMuted,
                                      ),
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      filled: false,
                                      isDense: true,
                                      contentPadding: EdgeInsets.zero,
                                    ),
                                    onSubmitted: (val) {
                                      _urlFocus.unfocus();
                                      ctrl.navigateInput(val);
                                    },
                                  ),
                                ),
                                if (focusedTab != null &&
                                    !focusedTab.isBlank &&
                                    focusedTab.blockedCount > 0)
                                  Container(
                                    margin: const EdgeInsets.only(right: 6),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: palette.shieldGreen
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '${focusedTab.blockedCount}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: palette.shieldGreen,
                                      ),
                                    ),
                                  ),
                                if (focusedTab != null && !focusedTab.isBlank)
                                  InkWell(
                                    onTap: () =>
                                        ctrl.toggleBookmarkForFocusedTab(),
                                    borderRadius: BorderRadius.circular(8),
                                    child: Padding(
                                      padding: const EdgeInsets.all(4),
                                      child: Icon(
                                        ctrl.isBookmarked(focusedTab.url)
                                            ? Icons.star_rounded
                                            : Icons.star_outline_rounded,
                                        size: 17,
                                        color: ctrl.isBookmarked(focusedTab.url)
                                            ? spaceAccent
                                            : palette.inkMuted,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),

                        IconButton(
                          tooltip: 'Reading List',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.chrome_reader_mode_outlined,
                            size: 19,
                            color: palette.inkSecondary,
                          ),
                          onPressed: widget.onOpenReadingList,
                        ),
                        IconButton(
                          tooltip: 'Downloads',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            hasActiveDownloads
                                ? Icons.downloading_rounded
                                : Icons.download_outlined,
                            size: 19,
                            color: hasActiveDownloads
                                ? spaceAccent
                                : palette.inkSecondary,
                          ),
                          onPressed: widget.onOpenDownloads,
                        ),
                        if (focusedTab != null && !focusedTab.isBlank)
                          IconButton(
                            tooltip: 'Share',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.ios_share_rounded,
                              size: 18,
                              color: palette.inkSecondary,
                            ),
                            onPressed: () {
                              final uri = Uri.tryParse(focusedTab.url);
                              if (uri != null) {
                                SharePlus.instance.share(ShareParams(uri: uri));
                              }
                            },
                          ),
                        if (aiAvailable)
                          IconButton(
                            tooltip: 'Marvin (⌘E)',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.auto_awesome_rounded,
                              size: 19,
                              color: ai.panelOpen
                                  ? spaceAccent
                                  : palette.inkSecondary,
                            ),
                            onPressed: aiCtrl.togglePanel,
                          ),
                        IconButton(
                          tooltip: 'Settings',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.tune_rounded,
                            size: 19,
                            color: palette.inkSecondary,
                          ),
                          onPressed: widget.onOpenSettings,
                        ),
                      ],
                    ),
                      ],
                    ),
                  ),
                ),
              ),

              Divider(height: 1, color: palette.hairline),

              // 3-Region Tablet Workspace: [Left Sidebar] | [Viewport / Split View] | [Reserved Phase 2 AI Panel]
              Expanded(
                child: Row(
                  children: [
                    // Collapsible Left Sidebar
                    AnimatedContainer(
                      duration: MarvMotion.panelSlide,
                      curve: MarvMotion.calmCurve,
                      width: state.sidebarOpen ? 256 : 0,
                      clipBehavior: Clip.hardEdge,
                      decoration: BoxDecoration(
                        color: palette.surface,
                        border: state.sidebarOpen
                            ? Border(right: BorderSide(color: palette.hairline))
                            : null,
                      ),
                      child: state.sidebarOpen
                          ? _TabletSidebar(
                              onOpenBookmarks: widget.onOpenBookmarks,
                              onOpenReadingList: widget.onOpenReadingList,
                              onOpenHistory: widget.onOpenHistory,
                              onOpenDownloads: widget.onOpenDownloads,
                              onOpenSettings: widget.onOpenSettings,
                              onCreateSpace: widget.onCreateSpace,
                            )
                          : const SizedBox.shrink(),
                    ),

                    // Primary Viewport + Split View + Find bar
                    Expanded(
                      child: Stack(
                        children: [
                          BrowserViewportArea(
                            allowSplitView: true,
                            onOpenBookmarks: widget.onOpenBookmarks,
                            onOpenReadingList: widget.onOpenReadingList,
                            onOpenHistory: widget.onOpenHistory,
                            onOpenDownloads: widget.onOpenDownloads,
                          ),
                          if (aiAvailable) const AgentLiveOverlay(),
                          if (aiAvailable &&
                              state.activeSelectionText.isNotEmpty)
                            Positioned(
                              right: 16,
                              bottom: 16,
                              child: FilledButton.icon(
                                onPressed: () => aiCtrl.sendPrompt(
                                  prompt:
                                      'Explain or summarize this highlighted selection.',
                                  selectionExcerpt: state.activeSelectionText,
                                ),
                                icon: const Icon(
                                  Icons.auto_awesome_rounded,
                                  size: 16,
                                ),
                                label: const Text('Ask Marvin'),
                              ),
                            ),
                          if (state.findInPageOpen)
                            const Positioned(
                              top: 12,
                              right: 16,
                              width: 340,
                              child: FindInPageBar(),
                            ),
                          if (state.omnibarOpen)
                            OmnibarOverlay(
                              tab: state.omnibarForNewTab ? null : focusedTab,
                              forNewTab:
                                  state.omnibarForNewTab || focusedTab == null,
                              onClose: () => ctrl.setOmnibarOpen(false),
                            ),
                        ],
                      ),
                    ),

                    // Dia-style Right-Hand AI Side Panel (active once BYOK key is configured)
                    AnimatedContainer(
                      duration: MarvMotion.panelSlide,
                      curve: MarvMotion.calmCurve,
                      width: aiAvailable && ai.panelOpen ? 380 : 0,
                      clipBehavior: Clip.hardEdge,
                      decoration: const BoxDecoration(),
                      child: aiAvailable && ai.panelOpen
                          ? AiAssistantPanel(
                              onOpenAiSettings: widget.onOpenAiSettings,
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DiaTabCapsule extends StatelessWidget {
  const _DiaTabCapsule({
    required this.tab,
    required this.isSelected,
    required this.isSecondary,
    required this.selectedColor,
    required this.accent,
    required this.onTap,
    required this.onLongPress,
    required this.onClose,
  });

  final BrowserTab tab;
  final bool isSelected;
  final bool isSecondary;
  final Color selectedColor;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return Material(
      color: isSelected
          ? selectedColor
          : palette.surface.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(11),
        child: AnimatedContainer(
          duration: MarvMotion.tintTransition,
          width: isSelected ? 190 : 156,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: isSelected
                  ? accent.withValues(alpha: isSecondary ? 0.55 : 0.35)
                  : palette.hairline.withValues(alpha: 0.65),
              width: isSelected ? 1.0 : 0.7,
            ),
          ),
          child: Row(
            children: [
              if (tab.isLoading)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: accent,
                  ),
                )
              else
                FaviconBadge(
                  url: tab.url,
                  faviconUrl: tab.faviconUrl,
                  size: 16,
                  borderRadius: 4,
                ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  tab.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                    color: isSelected ? palette.inkPrimary : palette.inkSecondary,
                  ),
                ),
              ),
              if (isSecondary)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(
                    Icons.vertical_split_rounded,
                    size: 13,
                    color: accent,
                  ),
                ),
              InkWell(
                onTap: onClose,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: palette.inkMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabletSidebar extends ConsumerWidget {
  const _TabletSidebar({
    required this.onOpenBookmarks,
    required this.onOpenReadingList,
    required this.onOpenHistory,
    required this.onOpenDownloads,
    required this.onOpenSettings,
    required this.onCreateSpace,
  });

  final VoidCallback onOpenBookmarks;
  final VoidCallback onOpenReadingList;
  final VoidCallback onOpenHistory;
  final VoidCallback onOpenDownloads;
  final VoidCallback onOpenSettings;
  final VoidCallback onCreateSpace;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(browserControllerProvider);
    final ctrl = ref.read(browserControllerProvider.notifier);
    final palette = context.marv;
    final favorites = state.favoritesForSpace(state.activeSpaceId);

    return Material(
      type: MaterialType.transparency,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 20),
        children: [
        Row(
          children: [
            Text(
              'TAB GROUPS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: palette.inkMuted,
              ),
            ),
            const Spacer(),
            InkWell(
              onTap: onCreateSpace,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(Icons.add_rounded, size: 17, color: palette.inkMuted),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        for (final group in state.tabGroups)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              selected: group.id == state.activeSpaceId,
              selectedTileColor: group.accentColor.withValues(alpha: 0.14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
              leading: Icon(
                spaceIconData(group.iconName),
                size: 18,
                color: group.accentColor,
              ),
              title: Text(
                group.name,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: group.id == state.activeSpaceId
                      ? FontWeight.w600
                      : FontWeight.w400,
                  color: palette.inkPrimary,
                ),
              ),
              onTap: () => ctrl.switchSpace(group.id),
            ),
          ),

        const SizedBox(height: 16),
        Text(
          'PINNED FAVORITES',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
            color: palette.inkMuted,
          ),
        ),
        const SizedBox(height: 6),
        if (favorites.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            child: Text(
              'Pin sites from Site Info',
              style: TextStyle(fontSize: 12.5, color: palette.inkMuted),
            ),
          )
        else
          for (final fav in favorites)
            ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              leading: FaviconBadge(
                url: fav.url,
                faviconUrl: fav.faviconUrl,
                size: 18,
              ),
              title: Text(
                fav.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: palette.inkPrimary),
              ),
              onTap: () {
                final tabId = state.focusedTab?.id;
                if (tabId != null) {
                  ctrl.loadUrlInTab(tabId, fav.url);
                }
              },
            ),

        const SizedBox(height: 16),
        Divider(color: palette.hairline),
        const SizedBox(height: 6),
        _SidebarItem(
          icon: Icons.bookmark_outline_rounded,
          label: 'Bookmarks',
          onTap: onOpenBookmarks,
        ),
        _SidebarItem(
          icon: Icons.chrome_reader_mode_outlined,
          label: 'Reading List',
          onTap: onOpenReadingList,
        ),
        _SidebarItem(
          icon: Icons.history_rounded,
          label: 'History',
          onTap: onOpenHistory,
        ),
        _SidebarItem(
          icon: Icons.download_outlined,
          label: 'Downloads',
          onTap: onOpenDownloads,
        ),
        _SidebarItem(
          icon: Icons.tune_rounded,
          label: 'Settings & Backup',
          onTap: onOpenSettings,
        ),
      ],
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      leading: Icon(icon, size: 18, color: palette.inkSecondary),
      title: Text(
        label,
        style: TextStyle(fontSize: 13.5, color: palette.inkPrimary),
      ),
      onTap: onTap,
    );
  }
}
