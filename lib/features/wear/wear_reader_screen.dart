import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ai/ui/marv_prism_icon.dart';
import '../../app/theme/marv_theme.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import '../../core/widgets/marv_toast.dart';
import 'wear_browser_controller.dart';
import 'wear_web_engine.dart';
import 'widgets/wear_curved_chrome.dart';

/// Full-circle 120 FPS crown-scrollable OLED Reader & Search Results screen.
/// - Zero WebView crashes on Wear OS 7.1
/// - Single tap toggles translucent Quick Action Overlay (auto-hides on scroll)
/// - Inline tappable links, on-page search `<form>`, tap-to-zoom images,
///   Links Drawer, 1-tap Marvin Brief, and 1-tap "Open on Phone" handoff
class WearReaderScreen extends ConsumerStatefulWidget {
  const WearReaderScreen({
    super.key,
    required this.onBackToHome,
    required this.onOpenMarvinForPage,
    required this.onOpenTabs,
    this.rotaryActive = true,
  });

  final VoidCallback onBackToHome;
  final VoidCallback onOpenMarvinForPage;
  final VoidCallback onOpenTabs;
  final bool rotaryActive;

  @override
  ConsumerState<WearReaderScreen> createState() => _WearReaderScreenState();
}

class _WearReaderScreenState extends ConsumerState<WearReaderScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  bool _actionsOpen = false;
  bool _linksDrawerOpen = false;
  String? _zoomImageUrl;
  String? _lastTabKey;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScrollChanged);
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScrollChanged);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScrollChanged() {
    if (_actionsOpen) {
      setState(() => _actionsOpen = false);
    }
    if (_scrollCtrl.hasClients) {
      ref
          .read(wearBrowserControllerProvider.notifier)
          .updateActiveScrollOffset(_scrollCtrl.offset);
    }
  }

  Future<void> _handleBack() async {
    if (_zoomImageUrl != null) {
      setState(() => _zoomImageUrl = null);
      return;
    }
    if (_linksDrawerOpen) {
      setState(() => _linksDrawerOpen = false);
      return;
    }
    if (_actionsOpen) {
      setState(() => _actionsOpen = false);
      return;
    }
    final wentBack =
        await ref.read(wearBrowserControllerProvider.notifier).goBack();
    if (!wentBack && mounted) {
      widget.onBackToHome();
    }
  }

  Future<void> _openOnPhone(String url) async {
    HapticFeedback.mediumImpact();
    setState(() => _actionsOpen = false);
    final ok = await ref.read(wearBridgeProvider).openOnPhone(url);
    if (!mounted) return;
    MarvToast.show(
      context,
      ok ? 'Opened on phone' : 'Phone unreachable',
      icon: ok ? Icons.smartphone_rounded : Icons.phonelink_off_rounded,
    );
  }

  Future<void> _saveForOffline() async {
    HapticFeedback.lightImpact();
    await ref
        .read(wearBrowserControllerProvider.notifier)
        .saveActiveToReadingList();
    if (!mounted) return;
    setState(() => _actionsOpen = false);
    MarvToast.show(
      context,
      'Saved offline to Reading List',
      icon: Icons.download_done_rounded,
    );
  }

  Future<void> _toggleBookmark() async {
    HapticFeedback.lightImpact();
    final added = await ref
        .read(wearBrowserControllerProvider.notifier)
        .toggleBookmarkActive();
    if (!mounted) return;
    MarvToast.show(
      context,
      added ? 'Bookmarked' : 'Removed bookmark',
      icon: added ? Icons.bookmark_added_rounded : Icons.bookmark_remove_rounded,
    );
  }

  Future<void> _handleSiteSearch(WearPageBlock formBlock) async {
    final action = formBlock.url;
    final param = formBlock.formParam;
    if (action == null || param == null) return;

    final bridge = ref.read(wearBridgeProvider);
    final spoken = await bridge.startVoiceInput(prompt: formBlock.text);
    if (!mounted) return;
    final query = (spoken != null && spoken.isNotEmpty)
        ? spoken
        : await showWearTextInputDialog(
            context,
            title: formBlock.text,
            hint: 'Type query…',
          );
    if (!mounted || query == null || query.isEmpty) return;

    await ref.read(wearBrowserControllerProvider.notifier).submitSiteSearch(
          actionUrl: action,
          param: param,
          query: query,
        );
  }

  void _syncScrollForTab(WearTab? tab) {
    final key = tab == null ? null : '${tab.id}::${tab.url}';
    if (key != _lastTabKey) {
      _lastTabKey = key;
      final desired = tab?.scrollOffset ?? 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollCtrl.hasClients) return;
        final clamped = desired.clamp(0.0, _scrollCtrl.position.maxScrollExtent);
        _scrollCtrl.jumpTo(clamped);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final wearState = ref.watch(wearBrowserControllerProvider);
    final tab = wearState.activeTab;
    _syncScrollForTab(tab);

    final palette = context.marv;
    final hInset = WearLayout.horizontalInset(context);
    final doc = tab?.document;
    final scale = wearState.textScale;

    if (tab == null) {
      return Center(
        child: TextButton(
          onPressed: widget.onBackToHome,
          child: const Text('Back to Home'),
        ),
      );
    }

    return WearSwipeBackWrapper(
      onBack: _handleBack,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Main 120 FPS crown-scrollable reader surface
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () {
              if (!_linksDrawerOpen && _zoomImageUrl == null) {
                HapticFeedback.selectionClick();
                setState(() => _actionsOpen = !_actionsOpen);
              }
            },
            child: WearRotaryScrollable(
              controller: _scrollCtrl,
              active: widget.rotaryActive &&
                  !_actionsOpen &&
                  !_linksDrawerOpen &&
                  _zoomImageUrl == null,
              onScrollStart: () {
                if (_actionsOpen) setState(() => _actionsOpen = false);
              },
              child: _buildReaderBody(
                context: context,
                tab: tab,
                doc: doc,
                scale: scale,
                hInset: hInset,
              ),
            ),
          ),

          // Top domain / loading indicator arc
          WearTopClockHeader(
            subtitle: doc?.domain ?? UrlUtils.displayDomain(tab.url),
            showProgress: tab.isLoading,
          ),

          // Translucent Quick Action Overlay (toggled on single tap)
          if (_actionsOpen)
            _QuickActionOverlay(
              tab: tab,
              isBookmarked: wearState.isActiveBookmarked,
              textScale: scale,
              onDismiss: () => setState(() => _actionsOpen = false),
              onBack: () {
                setState(() => _actionsOpen = false);
                _handleBack();
              },
              onReload: () {
                setState(() => _actionsOpen = false);
                ref
                    .read(wearBrowserControllerProvider.notifier)
                    .reloadActiveTab();
              },
              onMarvin: () {
                setState(() => _actionsOpen = false);
                widget.onOpenMarvinForPage();
              },
              onLinks: () {
                setState(() {
                  _actionsOpen = false;
                  _linksDrawerOpen = true;
                });
              },
              onSaveOffline: _saveForOffline,
              onToggleBookmark: _toggleBookmark,
              onOpenOnPhone: () => _openOnPhone(tab.url),
              onOpenTabs: () {
                setState(() => _actionsOpen = false);
                widget.onOpenTabs();
              },
              onScaleDelta: (delta) {
                ref
                    .read(wearBrowserControllerProvider.notifier)
                    .setTextScale(scale + delta);
              },
            ),

          // Crown-scrollable Links Drawer
          if (_linksDrawerOpen && doc != null)
            _WearLinksDrawer(
              links: doc.links,
              rotaryActive: widget.rotaryActive,
              onClose: () => setState(() => _linksDrawerOpen = false),
              onSelectUrl: (url) {
                setState(() => _linksDrawerOpen = false);
                ref
                    .read(wearBrowserControllerProvider.notifier)
                    .openUrl(url, newTab: false);
              },
            ),

          // Full-circle image preview modal
          if (_zoomImageUrl != null)
            GestureDetector(
              onTap: () => setState(() => _zoomImageUrl = null),
              child: Container(
                color: Colors.black,
                child: InteractiveViewer(
                  minScale: 0.9,
                  maxScale: 4.0,
                  child: Center(
                    child: Image.network(
                      _zoomImageUrl!,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.broken_image_outlined,
                        color: palette.inkMuted,
                        size: 36,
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

  Widget _buildReaderBody({
    required BuildContext context,
    required WearTab tab,
    required WearDocument? doc,
    required double scale,
    required double hInset,
  }) {
    final palette = context.marv;

    if (tab.isLoading && doc == null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: hInset + 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2.6,
                  color: palette.accent,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                tab.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: palette.inkSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (doc == null || doc.hasError) {
      return ListView(
        controller: _scrollCtrl,
        padding: EdgeInsets.fromLTRB(
          hInset,
          WearLayout.topScrollPadding(context) + 8,
          hInset,
          WearLayout.bottomScrollPadding(context),
        ),
        children: [
          Icon(
            Icons.wifi_tethering_error_rounded,
            size: 30,
            color: palette.dangerRed,
          ),
          const SizedBox(height: 8),
          Text(
            doc?.title ?? tab.title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: palette.inkPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            doc?.errorMessage ?? 'Could not load page on watch.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: palette.inkSecondary,
            ),
          ),
          const SizedBox(height: 14),
          WearMenuPill(
            icon: Icons.smartphone_rounded,
            title: 'Open on Phone',
            onTap: () => _openOnPhone(tab.url),
          ),
          const SizedBox(height: 8),
          WearMenuPill(
            icon: Icons.refresh_rounded,
            title: 'Retry',
            onTap: () => ref
                .read(wearBrowserControllerProvider.notifier)
                .reloadActiveTab(),
          ),
        ],
      );
    }

    return ListView.builder(
      controller: _scrollCtrl,
      padding: EdgeInsets.fromLTRB(
        hInset,
        WearLayout.topScrollPadding(context),
        hInset,
        WearLayout.bottomScrollPadding(context) + 12,
      ),
      itemCount: doc.blocks.length + 2,
      itemBuilder: (context, idx) {
        if (idx == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  doc.title,
                  style: TextStyle(
                    fontSize: 15.5 * scale,
                    fontWeight: FontWeight.w700,
                    height: 1.24,
                    color: palette.inkPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  doc.isSearchResults
                      ? '${doc.blocks.length} results · Tap for menu'
                      : '${doc.domain} · Tap for menu',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: palette.inkMuted,
                  ),
                ),
              ],
            ),
          );
        }

        if (idx == doc.blocks.length + 1) {
          // Footer action pills right at end of article
          return Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Column(
              children: [
                WearMenuPill(
                  icon: Icons.smartphone_rounded,
                  title: 'Open on Phone',
                  subtitle: doc.domain,
                  onTap: () => _openOnPhone(doc.url),
                ),
                const SizedBox(height: 7),
                if (doc.links.isNotEmpty)
                  WearMenuPill(
                    icon: Icons.link_rounded,
                    title: 'All Links (${doc.links.length})',
                    onTap: () => setState(() => _linksDrawerOpen = true),
                  ),
              ],
            ),
          );
        }

        final block = doc.blocks[idx - 1];
        return _buildBlock(context, block, scale);
      },
    );
  }

  Widget _buildBlock(
    BuildContext context,
    WearPageBlock block,
    double scale,
  ) {
    final palette = context.marv;
    final ctrl = ref.read(wearBrowserControllerProvider.notifier);

    switch (block.kind) {
      case WearBlockKind.searchForm:
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: WearMenuPill(
            icon: Icons.search_rounded,
            title: block.text,
            subtitle: 'Tap to search this site',
            onTap: () => _handleSiteSearch(block),
          ),
        );

      case WearBlockKind.searchResult:
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: palette.surfaceElevated,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: palette.hairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: block.url == null
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      ctrl.openUrl(block.url!, newTab: false);
                    },
              child: Padding(
                padding: const EdgeInsets.all(11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      block.text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13 * scale,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                        color: palette.accent,
                      ),
                    ),
                    if (block.subtitle.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        block.subtitle,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5 * scale,
                          height: 1.32,
                          color: palette.inkSecondary,
                        ),
                      ),
                    ],
                    if (block.url != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        UrlUtils.displayDomain(block.url!),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: palette.inkMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );

      case WearBlockKind.heading1:
        return Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 6),
          child: Text(
            block.text,
            style: TextStyle(
              fontSize: 15 * scale,
              fontWeight: FontWeight.w700,
              height: 1.25,
              color: palette.inkPrimary,
            ),
          ),
        );

      case WearBlockKind.heading2:
        return Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 5),
          child: Text(
            block.text,
            style: TextStyle(
              fontSize: 13.8 * scale,
              fontWeight: FontWeight.w700,
              height: 1.26,
              color: palette.inkPrimary,
            ),
          ),
        );

      case WearBlockKind.heading3:
        return Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: Text(
            block.text,
            style: TextStyle(
              fontSize: 12.6 * scale,
              fontWeight: FontWeight.w600,
              color: palette.accent,
            ),
          ),
        );

      case WearBlockKind.paragraph:
        return Padding(
          padding: const EdgeInsets.only(bottom: 9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                block.text,
                style: TextStyle(
                  fontSize: 12.8 * scale,
                  height: 1.42,
                  color: palette.inkPrimary.withValues(alpha: 0.94),
                ),
              ),
              if (block.links.isNotEmpty) ...[
                const SizedBox(height: 5),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    for (final link in block.links)
                      _InlineLinkChip(
                        label: link.label,
                        onTap: () => ctrl.openUrl(link.url, newTab: false),
                      ),
                  ],
                ),
              ],
            ],
          ),
        );

      case WearBlockKind.bullet:
        return Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 7),
                child: Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: palette.accent,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      block.text,
                      style: TextStyle(
                        fontSize: 12.4 * scale,
                        height: 1.38,
                        color: palette.inkPrimary.withValues(alpha: 0.92),
                      ),
                    ),
                    if (block.links.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          for (final link in block.links)
                            _InlineLinkChip(
                              label: link.label,
                              onTap: () => ctrl.openUrl(link.url, newTab: false),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );

      case WearBlockKind.quote:
        return Container(
          margin: const EdgeInsets.only(bottom: 9),
          padding: const EdgeInsets.only(left: 10, top: 4, bottom: 4),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: palette.accent, width: 2.5),
            ),
          ),
          child: Text(
            block.text,
            style: TextStyle(
              fontSize: 12.2 * scale,
              fontStyle: FontStyle.italic,
              height: 1.38,
              color: palette.inkSecondary,
            ),
          ),
        );

      case WearBlockKind.code:
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 9),
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: palette.hairline),
          ),
          child: Text(
            block.text,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 10.8 * scale,
              height: 1.35,
              color: palette.inkSecondary,
            ),
          ),
        );

      case WearBlockKind.image:
        if (block.imageUrl == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: GestureDetector(
            onTap: () => setState(() => _zoomImageUrl = block.imageUrl),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Container(
                color: palette.surface,
                constraints: const BoxConstraints(maxHeight: 112),
                width: double.infinity,
                child: Image.network(
                  block.imageUrl!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        );
    }
  }
}

class _InlineLinkChip extends StatelessWidget {
  const _InlineLinkChip({
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return Material(
      color: palette.accent.withValues(alpha: 0.16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: palette.accent.withValues(alpha: 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.north_east_rounded, size: 11, color: palette.accent),
              const SizedBox(width: 3),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 116),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.8,
                    fontWeight: FontWeight.w600,
                    color: palette.accent,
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

class _QuickActionOverlay extends StatelessWidget {
  const _QuickActionOverlay({
    required this.tab,
    required this.isBookmarked,
    required this.textScale,
    required this.onDismiss,
    required this.onBack,
    required this.onReload,
    required this.onMarvin,
    required this.onLinks,
    required this.onSaveOffline,
    required this.onToggleBookmark,
    required this.onOpenOnPhone,
    required this.onOpenTabs,
    required this.onScaleDelta,
  });

  final WearTab tab;
  final bool isBookmarked;
  final double textScale;
  final VoidCallback onDismiss;
  final VoidCallback onBack;
  final VoidCallback onReload;
  final VoidCallback onMarvin;
  final VoidCallback onLinks;
  final VoidCallback onSaveOffline;
  final VoidCallback onToggleBookmark;
  final VoidCallback onOpenOnPhone;
  final VoidCallback onOpenTabs;
  final void Function(double delta) onScaleDelta;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return GestureDetector(
      onTap: onDismiss,
      child: Container(
        key: const ValueKey('wear_quick_action_overlay'),
        color: Colors.black.withValues(alpha: 0.88),
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: WearLayout.horizontalInset(context),
              vertical: 14,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tab.document?.domain ?? UrlUtils.displayDomain(tab.url),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: palette.inkSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 7,
                  runSpacing: 6,
                  children: [
                    _CircleAction(
                      icon: Icons.arrow_back_rounded,
                      label: 'Back',
                      onTap: onBack,
                    ),
                    _CircleAction(
                      customIcon: const MarvPrismIcon(size: 19),
                      label: 'Marvin',
                      highlight: true,
                      onTap: onMarvin,
                    ),
                    _CircleAction(
                      icon: Icons.smartphone_rounded,
                      label: 'Phone',
                      onTap: onOpenOnPhone,
                    ),
                    _CircleAction(
                      icon: Icons.link_rounded,
                      label: 'Links',
                      onTap: onLinks,
                    ),
                    _CircleAction(
                      icon: Icons.download_for_offline_outlined,
                      label: 'Save',
                      onTap: onSaveOffline,
                    ),
                    _CircleAction(
                      icon: isBookmarked
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_outline_rounded,
                      label: 'Star',
                      highlight: isBookmarked,
                      onTap: onToggleBookmark,
                    ),
                    _CircleAction(
                      icon: Icons.layers_rounded,
                      label: 'Tabs',
                      onTap: onOpenTabs,
                    ),
                    _CircleAction(
                      icon: Icons.refresh_rounded,
                      label: 'Reload',
                      onTap: onReload,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // Compact A- / A+ text zoom row
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _MiniTextButton(
                      label: 'A-',
                      onTap: () => onScaleDelta(-0.1),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        '${(textScale * 100).round()}%',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: palette.inkMuted,
                        ),
                      ),
                    ),
                    _MiniTextButton(
                      label: 'A+',
                      onTap: () => onScaleDelta(0.1),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CircleAction extends StatelessWidget {
  const _CircleAction({
    this.icon,
    this.customIcon,
    required this.label,
    required this.onTap,
    this.highlight = false,
  });

  final IconData? icon;
  final Widget? customIcon;
  final String label;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: highlight
                  ? palette.accent.withValues(alpha: 0.24)
                  : palette.surfaceElevated,
              shape: BoxShape.circle,
              border: Border.all(
                color: highlight ? palette.accent : palette.hairline,
              ),
            ),
            child: Center(
              child: customIcon ??
                  Icon(icon, size: 16, color: palette.inkPrimary),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(fontSize: 9.5, color: palette.inkSecondary),
          ),
        ],
      ),
    );
  }
}

class _MiniTextButton extends StatelessWidget {
  const _MiniTextButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return Material(
      color: palette.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: palette.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: palette.inkPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _WearLinksDrawer extends StatefulWidget {
  const _WearLinksDrawer({
    required this.links,
    required this.rotaryActive,
    required this.onClose,
    required this.onSelectUrl,
  });

  final List<WearLinkItem> links;
  final bool rotaryActive;
  final VoidCallback onClose;
  final void Function(String url) onSelectUrl;

  @override
  State<_WearLinksDrawer> createState() => _WearLinksDrawerState();
}

class _WearLinksDrawerState extends State<_WearLinksDrawer> {
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final hInset = WearLayout.horizontalInset(context);

    return Container(
      key: const ValueKey('wear_links_drawer'),
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.links.isEmpty)
            Center(
              child: Text(
                'No links on this page',
                style: TextStyle(fontSize: 12.5, color: palette.inkMuted),
              ),
            )
          else
            WearRotaryScrollable(
              controller: _scrollCtrl,
              active: widget.rotaryActive,
              child: ListView.separated(
                controller: _scrollCtrl,
                padding: EdgeInsets.fromLTRB(
                  hInset,
                  WearLayout.topScrollPadding(context),
                  hInset,
                  WearLayout.bottomScrollPadding(context) + 16,
                ),
                itemCount: widget.links.length,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (context, i) {
                  final link = widget.links[i];
                  return WearMenuPill(
                    icon: Icons.link_rounded,
                    title: link.label,
                    subtitle: UrlUtils.displayDomain(link.url),
                    onTap: () => widget.onSelectUrl(link.url),
                  );
                },
              ),
            ),
          WearTopClockHeader(subtitle: 'Links (${widget.links.length})'),
          WearEdgeButton(
            icon: Icons.close_rounded,
            label: 'Close',
            backgroundColor: palette.surfaceElevated,
            foregroundColor: palette.inkPrimary,
            onTap: widget.onClose,
          ),
        ],
      ),
    );
  }
}
