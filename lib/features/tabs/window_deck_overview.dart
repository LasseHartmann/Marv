import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/database/marv_database.dart';
import '../../core/models/browser_models.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import '../shell/widgets/favicon_badge.dart';
import 'browser_controller.dart';

/// Arc Mobile-inspired Horizontal Overlapping Window Deck:
/// - Top: editable Tab Groups strip starting with "Main" + "+" (Private mode excluded)
/// - Center: overlapping horizontal stack of tall rounded "windows" with true
///   center-on-top z-order, depth scaling, gentle fan angle, zero × buttons,
///   and swipe-UP-to-close with Undo toast
/// - Bottom: single centered "+ New Tab" pill button
class WindowDeckOverview extends ConsumerStatefulWidget {
  const WindowDeckOverview({
    super.key,
    required this.isTablet,
    required this.onSelectTab,
    required this.onDismiss,
    required this.onCreateNewTab,
    this.onOpenQuickMenu,
    this.morphProgress = 1.0,
    this.hideCenterCard = false,
  });

  final bool isTablet;
  final Future<void> Function(String tabId) onSelectTab;
  final VoidCallback onDismiss;
  final Future<void> Function() onCreateNewTab;
  final VoidCallback? onOpenQuickMenu;

  /// `0.0` = hidden / live page, `1.0` = fully open overview.
  /// Drives smooth side-card fan-in and chrome fade during interactive pull-up!
  final double morphProgress;

  /// While scrubbing `0 < morphProgress < 1`, PhoneShell shrinks the live
  /// WebView directly into the center window slot, so the deck hides only the
  /// active center placeholder card until morph completes (`1.0`).
  final bool hideCenterCard;

  /// Shared card geometry helper so PhoneShell's live-WebView morph lands
  /// pixel-for-pixel inside the active center window slot.
  static Size computeCardSize(Size viewport, {required bool isTablet}) {
    final w = isTablet
        ? math.min(viewport.width * 0.42, 420.0)
        : math.min(viewport.width * 0.74, 316.0);
    final h = isTablet
        ? math.min(viewport.height * 0.56, 480.0)
        : math.min(viewport.height * 0.58, 520.0);
    return Size(w, h);
  }

  @override
  ConsumerState<WindowDeckOverview> createState() => _WindowDeckOverviewState();
}

class _WindowDeckOverviewState extends ConsumerState<WindowDeckOverview>
    with TickerProviderStateMixin {
  late final AnimationController _snapCtrl;
  Animation<double>? _snapAnim;

  double _page = 0.0;
  String? _syncedGroupId;
  String? _syncedActiveTabId;

  // Vertical swipe-up-to-close state for the centered card
  double _dismissDy = 0.0;
  bool _isDismissing = false;

  @override
  void initState() {
    super.initState();
    _snapCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(() {
        if (_snapAnim != null && mounted) {
          setState(() => _page = _snapAnim!.value);
        }
      });
  }

  @override
  void dispose() {
    _snapCtrl.dispose();
    super.dispose();
  }

  void _syncInitialPage(BrowserState state, List<BrowserTab> tabs) {
    final groupId = widget.isTablet
        ? (state.isPrivateSpaceActive
            ? MarvDatabase.mainGroupId
            : state.activeSpaceId)
        : (state.isPrivateSpaceActive
            ? MarvDatabase.privateSpaceId
            : MarvDatabase.mainGroupId);
    if (_syncedGroupId != groupId ||
        (_syncedActiveTabId != state.activeTabId && !_snapCtrl.isAnimating)) {
      _syncedGroupId = groupId;
      _syncedActiveTabId = state.activeTabId;
      final idx = tabs.indexWhere((t) => t.id == state.activeTabId);
      _page = idx >= 0
          ? idx.toDouble()
          : (tabs.isEmpty ? 0.0 : (tabs.length - 1).toDouble());
    } else if (tabs.isNotEmpty && _page > tabs.length - 1) {
      _page = (tabs.length - 1).toDouble();
    }
  }

  void _animateToPage(double target, int tabCount) {
    if (tabCount <= 0) return;
    final clamped = target.clamp(0.0, (tabCount - 1).toDouble());
    _snapAnim = Tween<double>(begin: _page, end: clamped).animate(
      CurvedAnimation(parent: _snapCtrl, curve: Curves.easeOutCubic),
    );
    _snapCtrl.forward(from: 0);
  }

  Future<void> _closeTabWithUndo(BrowserTab tab, int tabCount) async {
    final ctrl = ref.read(browserControllerProvider.notifier);
    HapticFeedback.mediumImpact();
    final closedLastTab = tabCount <= 1;
    // Optimistic 0ms close — state updates synchronously before SQLite write!
    unawaited(
      ctrl.closeTab(
        tab.id,
        fallBackAcrossNonPrivateGroups: !widget.isTablet,
      ),
    );
    if (mounted) {
      setState(() {
        _dismissDy = 0;
        _isDismissing = false;
        if (_page >= tabCount - 1 && _page > 0) {
          _page = (_page - 1).clamp(0.0, double.infinity);
        }
      });
    }
    // On Phone (no Tab Groups), closing the last remaining tab pops straight
    // back into the interactive zero-tabs homescreen with zero bottom popup!
    if (!widget.isTablet && closedLastTab && mounted) {
      widget.onDismiss();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(browserControllerProvider);
    final ctrl = ref.read(browserControllerProvider.notifier);
    final palette = context.marv;

    // Tablet/iPad keeps Tab Groups; Phone (Android & iPhone) shows all open tabs
    // directly (Private tabs when in Private mode, all normal tabs otherwise).
    final groups = state.tabGroups;
    final activeGroup = state.isPrivateSpaceActive
        ? (groups.isNotEmpty ? groups.first : state.activeSpace)
        : state.activeSpace;
    final tabs = state.openTabs(useTabGroups: widget.isTablet);

    _syncInitialPage(state, tabs);

    final accent =
        state.isPrivateSpaceActive ? palette.privateAccent : activeGroup.accentColor;
    final t = widget.morphProgress.clamp(0.0, 1.0);
    final viewport = MediaQuery.sizeOf(context);
    final cardSize = WindowDeckOverview.computeCardSize(
      viewport,
      isTablet: widget.isTablet,
    );
    final centeredIndex =
        tabs.isEmpty ? 0 : _page.round().clamp(0, tabs.length - 1);

    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.5),
            radius: 1.25,
            colors: [
              Color.lerp(
                palette.canvas,
                accent,
                palette.isDark ? 0.16 : 0.10,
              )!
                  .withValues(alpha: t * 0.98),
              palette.canvas.withValues(alpha: t * 0.98),
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // Top Bar: Tab Groups strip (iPad / Tablet only — removed on Android & iPhone)
              if (widget.isTablet)
                Opacity(
                  opacity: ((t - 0.15) / 0.85).clamp(0.0, 1.0),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: SizedBox(
                      height: 40,
                      child: Row(
                        children: [
                          Expanded(
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: groups.length + 1,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (context, idx) {
                                if (idx == groups.length) {
                                  return _AddGroupButton(
                                    onTap: () =>
                                        showTabGroupEditorDialog(context, ref),
                                  );
                                }
                                final group = groups[idx];
                                final selected = group.id == activeGroup.id;
                                return _TabGroupPill(
                                  group: group,
                                  selected: selected,
                                  tabCount: state.tabs
                                      .where((tab) =>
                                          tab.spaceId == group.id &&
                                          !tab.isArchived)
                                      .length,
                                  onTap: () {
                                    if (selected) {
                                      // Tapping active group opens editor to rename/recolor!
                                      showTabGroupEditorDialog(
                                        context,
                                        ref,
                                        editing: group,
                                      );
                                    } else {
                                      HapticFeedback.selectionClick();
                                      ctrl.switchSpace(group.id);
                                    }
                                  },
                                  onLongPress: () => showTabGroupEditorDialog(
                                    context,
                                    ref,
                                    editing: group,
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Center: Horizontal Overlapping Window Deck
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    if (tabs.isEmpty) {
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.morphProgress >= 0.99
                            ? widget.onDismiss
                            : null,
                        child: widget.isTablet
                            ? Center(
                                child: Text(
                                  'No open tabs in ${activeGroup.name}',
                                  style: TextStyle(color: palette.inkMuted),
                                ),
                              )
                            : const SizedBox.expand(),
                      );
                    }

                    // Order cards furthest-from-center -> center-on-top!
                    final visibleIndices = <int>[];
                    for (var i = 0; i < tabs.length; i++) {
                      if ((i - _page).abs() <= 2.6) {
                        visibleIndices.add(i);
                      }
                    }
                    visibleIndices.sort(
                      (a, b) => (b - _page).abs().compareTo((a - _page).abs()),
                    );

                    final spacing = cardSize.width * 0.74;
                    final centerX = (constraints.maxWidth - cardSize.width) / 2;
                    final centerY =
                        (constraints.maxHeight - cardSize.height) / 2;

                    return GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: widget.morphProgress >= 0.99
                          ? widget.onDismiss
                          : null,
                      onHorizontalDragStart: (_) => _snapCtrl.stop(),
                      onHorizontalDragUpdate: (d) {
                        if (tabs.length <= 1) return;
                        setState(() {
                          _page = (_page - (d.delta.dx / spacing)).clamp(
                            -0.35,
                            (tabs.length - 1) + 0.35,
                          );
                        });
                      },
                      onHorizontalDragEnd: (details) {
                        final v = details.primaryVelocity ?? 0;
                        var target = _page.round().toDouble();
                        if (v < -340) {
                          target = _page.floor().toDouble() + 1;
                        } else if (v > 340) {
                          target = _page.ceil().toDouble() - 1;
                        }
                        if (target.round() != centeredIndex) {
                          HapticFeedback.selectionClick();
                        }
                        _animateToPage(target, tabs.length);
                      },
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          for (final idx in visibleIndices)
                            _buildDeckCard(
                              context: context,
                              tab: tabs[idx],
                              index: idx,
                              rel: idx - _page,
                              isCentered: idx == centeredIndex,
                              isLiveActiveTab: tabs[idx].id == state.activeTabId,
                              cardSize: cardSize,
                              centerX: centerX,
                              centerY: centerY,
                              spacing: spacing,
                              accent: accent,
                              t: t,
                              tabCount: tabs.length,
                              groups: groups,
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),

              // Bottom Bar: centered "+ New Tab" pill + thumb-reachable "•••" menu button
              Opacity(
                opacity: ((t - 0.15) / 0.85).clamp(0.0, 1.0),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: Row(
                    children: [
                      const SizedBox(width: 48),
                      Expanded(
                        child: Center(
                          child: FilledButton.icon(
                            key: const ValueKey('overview_new_tab_btn'),
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: Colors.white,
                              elevation: 4,
                              shadowColor: accent.withValues(alpha: 0.38),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 13,
                              ),
                            ),
                            onPressed: () async {
                              HapticFeedback.lightImpact();
                              await widget.onCreateNewTab();
                            },
                            icon: const Icon(Icons.add_rounded, size: 20),
                            label: const Text(
                              'New Tab',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (widget.onOpenQuickMenu != null)
                        SizedBox(
                          width: 48,
                          height: 48,
                          child: Material(
                            color: palette.surfaceElevated,
                            shape: CircleBorder(
                              side: BorderSide(
                                color: palette.hairline,
                                width: 1.2,
                              ),
                            ),
                            elevation: 2,
                            shadowColor: Colors.black.withValues(
                              alpha: palette.isDark ? 0.35 : 0.10,
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: const ValueKey('overview_more_menu_btn'),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                widget.onOpenQuickMenu!();
                              },
                              child: Icon(
                                Icons.more_horiz_rounded,
                                size: 22,
                                color: palette.inkPrimary,
                              ),
                            ),
                          ),
                        )
                      else
                        const SizedBox(width: 48),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDeckCard({
    required BuildContext context,
    required BrowserTab tab,
    required int index,
    required double rel,
    required bool isCentered,
    required bool isLiveActiveTab,
    required Size cardSize,
    required double centerX,
    required double centerY,
    required double spacing,
    required Color accent,
    required double t,
    required int tabCount,
    required List<BrowserSpace> groups,
  }) {
    // Hide the placeholder center card while the live WebView itself is morphing in
    if (widget.hideCenterCard && isLiveActiveTab) {
      return const SizedBox.shrink();
    }

    final absRel = rel.abs();
    final scale = (1.0 - absRel * 0.11).clamp(0.76, 1.0);
    // Neighbor cards smoothly fan in from outer edges during pull-up morph!
    final fanExtra = rel == 0 ? 0.0 : (rel.sign * (1.0 - t) * 140.0);
    final dx = rel * spacing + fanExtra;
    final dy = absRel * 14.0 + (isCentered ? _dismissDy : 0.0);
    final angle = rel.clamp(-1.4, 1.4) * 0.022;

    final dismissRatio =
        isCentered ? (-_dismissDy / 240.0).clamp(0.0, 1.0) : 0.0;
    final cardOpacity = (t *
            (1.0 - (absRel - 1.6).clamp(0.0, 1.0) * 0.65) *
            (1.0 - dismissRatio * 0.65))
        .clamp(0.0, 1.0);

    return Positioned(
      key: ValueKey('deck_window_${tab.id}'),
      left: centerX + dx,
      top: centerY + dy,
      width: cardSize.width,
      height: cardSize.height,
      child: Opacity(
        opacity: cardOpacity,
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..rotateZ(angle)
            ..scaleByDouble(scale, scale, 1.0, 1.0),
          child: GestureDetector(
            onTap: () {
              if (isCentered) {
                widget.onSelectTab(tab.id);
              } else {
                HapticFeedback.selectionClick();
                _animateToPage(index.toDouble(), tabCount);
              }
            },
            onLongPress: isCentered
                ? () => _showWindowActionsSheet(context, tab, groups)
                : null,
            // Swipe UP on the centered window to fling-close (Arc / iOS Recents style)
            onVerticalDragUpdate: isCentered && !_isDismissing
                ? (d) {
                    setState(() {
                      // Allow free upward lift, gentle resistance downward
                      final next = _dismissDy + d.delta.dy;
                      _dismissDy = next < 0 ? next : next * 0.22;
                    });
                  }
                : null,
            onVerticalDragEnd: isCentered && !_isDismissing
                ? (details) {
                    final v = details.primaryVelocity ?? 0;
                    if (_dismissDy < -105 || v < -520) {
                      setState(() {
                        _isDismissing = true;
                        _dismissDy = -cardSize.height;
                      });
                      _closeTabWithUndo(tab, tabCount);
                    } else if (_dismissDy > 55 || v > 550) {
                      // Pull down gently on active window to return to browsing
                      setState(() => _dismissDy = 0);
                      widget.onSelectTab(tab.id);
                    } else {
                      setState(() => _dismissDy = 0);
                    }
                  }
                : null,
            onVerticalDragCancel: isCentered
                ? () => setState(() => _dismissDy = 0)
                : null,
            child: _ArcWindowCard(
              tab: tab,
              hasThumb: !tab.isPrivate &&
                  ref
                      .read(browserControllerProvider.notifier)
                      .hasVerifiedSnapshot(tab.snapshotPath),
              isCentered: isCentered,
              accent: accent,
              dimAmount: (absRel * 0.14).clamp(0.0, 0.26),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showWindowActionsSheet(
    BuildContext context,
    BrowserTab tab,
    List<BrowserSpace> groups,
  ) async {
    final ctrl = ref.read(browserControllerProvider.notifier);
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                leading: Icon(
                  tab.isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                ),
                title: Text(tab.isPinned ? 'Unpin Tab' : 'Pin Tab'),
                onTap: () {
                  Navigator.pop(ctx);
                  ctrl.togglePinTab(tab.id);
                },
              ),
              if (widget.isTablet)
                ListTile(
                  leading: const Icon(Icons.vertical_split_rounded),
                  title: const Text('Open in Split View'),
                  onTap: () {
                    Navigator.pop(ctx);
                    ctrl.toggleSplitView(secondaryTabId: tab.id);
                    widget.onDismiss();
                  },
                ),
              if (widget.isTablet && groups.length > 1)
                for (final g in groups.where((g) => g.id != tab.spaceId))
                  ListTile(
                    leading: Icon(
                      spaceIconData(g.iconName),
                      color: g.accentColor,
                    ),
                    title: Text('Move to "${g.name}"'),
                    onTap: () {
                      Navigator.pop(ctx);
                      ctrl.moveTabToGroup(tab.id, g.id);
                    },
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ultra-minimal rounded window card (zero × buttons; swipe up to close).
class _ArcWindowCard extends StatelessWidget {
  const _ArcWindowCard({
    required this.tab,
    required this.hasThumb,
    required this.isCentered,
    required this.accent,
    required this.dimAmount,
  });

  final BrowserTab tab;
  final bool hasThumb;
  final bool isCentered;
  final Color accent;
  final double dimAmount;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final pageTint = UrlUtils.parseHexColor(tab.themeColorHex);

    const outerRadius = 28.0;
    final borderWidth = isCentered ? 3.2 : 2.4;
    final innerRadius = outerRadius - borderWidth;
    final borderColor = isCentered
        ? accent.withValues(alpha: 0.88)
        : (palette.isDark
            ? Colors.white.withValues(alpha: 0.20)
            : Colors.black.withValues(alpha: 0.16));

    // RepaintBoundary caches each card as a GPU texture while swiping horizontally,
    // and concentric DecoratedBox + inset ClipRRect keeps thick corners crisp.
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: borderColor,
          borderRadius: BorderRadius.circular(outerRadius),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: isCentered
                    ? (palette.isDark ? 0.48 : 0.18)
                    : (palette.isDark ? 0.28 : 0.09),
              ),
              blurRadius: isCentered ? 24 : 14,
              offset: Offset(0, isCentered ? 10 : 6),
            ),
          ],
        ),
        child: Padding(
          padding: EdgeInsets.all(borderWidth),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(innerRadius),
            clipBehavior: Clip.antiAlias,
            child: ColoredBox(
              color: palette.surfaceElevated,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Column(
                    children: [
                      // Ultra-minimal Window Header (no × button!)
                      Container(
                        padding: const EdgeInsets.fromLTRB(14, 11, 14, 10),
                        decoration: BoxDecoration(
                          color: palette.tintedFrame(pageTint, strength: 0.16),
                          border: Border(
                            bottom: BorderSide(
                              color: palette.hairline.withValues(alpha: 0.65),
                              width: 0.7,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            FaviconBadge(
                              url: tab.url,
                              faviconUrl: tab.faviconUrl,
                              size: 18,
                              borderRadius: 5,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tab.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: palette.inkPrimary,
                                    ),
                                  ),
                                  Text(
                                    tab.isBlank
                                        ? 'New Tab'
                                        : UrlUtils.displayDomain(tab.url),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: palette.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (tab.isPinned)
                              Icon(
                                Icons.push_pin_rounded,
                                size: 14,
                                color: accent,
                              ),
                          ],
                        ),
                      ),

                      // Window Preview Body (resized to 420px wide for fast GPU upload!)
                      Expanded(
                        child: hasThumb && tab.snapshotPath != null
                            ? Image.file(
                                File(tab.snapshotPath!),
                                fit: BoxFit.cover,
                                alignment: Alignment.topCenter,
                                width: double.infinity,
                                cacheWidth: 420,
                                filterQuality: FilterQuality.low,
                                errorBuilder: (_, _, _) =>
                                    _cleanPlaceholder(palette),
                              )
                            : _cleanPlaceholder(palette),
                      ),
                    ],
                  ),

                  // Subtle depth dim on side cards
                  if (dimAmount > 0.01)
                    IgnorePointer(
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: dimAmount),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cleanPlaceholder(MarvPalette palette) {
    return Container(
      width: double.infinity,
      color: palette.canvas,
      padding: const EdgeInsets.all(20),
      alignment: Alignment.center,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FaviconBadge(
            url: tab.url,
            faviconUrl: tab.faviconUrl,
            size: 42,
            borderRadius: 12,
          ),
          const SizedBox(height: 12),
          Text(
            tab.isBlank ? 'Marv' : UrlUtils.displayDomain(tab.url),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: palette.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _TabGroupPill extends StatelessWidget {
  const _TabGroupPill({
    required this.group,
    required this.selected,
    required this.tabCount,
    required this.onTap,
    required this.onLongPress,
  });

  final BrowserSpace group;
  final bool selected;
  final int tabCount;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final color = group.accentColor;

    return Material(
      color: selected ? color : palette.surfaceElevated,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? color : palette.hairline,
              width: 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                spaceIconData(group.iconName),
                size: 15,
                color: selected ? Colors.white : color,
              ),
              const SizedBox(width: 7),
              Text(
                group.name,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : palette.inkPrimary,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$tabCount',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: selected
                      ? Colors.white.withValues(alpha: 0.82)
                      : palette.inkMuted,
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 5),
                Icon(
                  Icons.edit_outlined,
                  size: 13,
                  color: Colors.white.withValues(alpha: 0.85),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AddGroupButton extends StatelessWidget {
  const _AddGroupButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return Material(
      color: palette.surfaceElevated,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: palette.hairline),
          ),
          child: Tooltip(
            message: 'New Tab Group',
            child: Icon(
              Icons.add_rounded,
              size: 20,
              color: palette.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Dialog to create or edit any Tab Group (including renaming & recoloring "Main").
Future<void> showTabGroupEditorDialog(
  BuildContext context,
  WidgetRef ref, {
  BrowserSpace? editing,
}) async {
  final nameCtrl = TextEditingController(text: editing?.name ?? '');
  var selectedIcon = editing?.iconName ?? 'sparkles';
  var selectedColor = editing?.accentColorValue ?? kSpaceColorOptions.first;
  var autoArchiveHours = editing?.autoArchiveHours ?? 0;
  final canDelete =
      editing != null && editing.id != MarvDatabase.mainGroupId;

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setState) {
          final palette = ctx.marv;
          return AlertDialog(
            title: Text(editing == null ? 'New Tab Group' : 'Edit Tab Group'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Group name',
                      hintText: 'e.g. Research, Shopping, Reading…',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Color',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: palette.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final c in kSpaceColorOptions)
                        GestureDetector(
                          onTap: () => setState(() => selectedColor = c),
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: Color(c),
                              shape: BoxShape.circle,
                              border: selectedColor == c
                                  ? Border.all(
                                      color: palette.inkPrimary,
                                      width: 2.5,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Icon',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: palette.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final ic in kSpaceIconOptions)
                        ChoiceChip(
                          selected: selectedIcon == ic,
                          showCheckmark: false,
                          label: Icon(spaceIconData(ic), size: 18),
                          onSelected: (_) => setState(() => selectedIcon = ic),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<int>(
                    initialValue: autoArchiveHours,
                    decoration: const InputDecoration(
                      labelText: 'Auto-archive inactive tabs',
                    ),
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('Off')),
                      DropdownMenuItem(
                        value: 24,
                        child: Text('After 24 hours'),
                      ),
                      DropdownMenuItem(value: 168, child: Text('After 7 days')),
                    ],
                    onChanged: (v) =>
                        setState(() => autoArchiveHours = v ?? 0),
                  ),
                ],
              ),
            ),
            actions: [
              if (canDelete)
                TextButton(
                  onPressed: () {
                    ref
                        .read(browserControllerProvider.notifier)
                        .deleteSpace(editing.id);
                    Navigator.pop(ctx);
                  },
                  child: Text(
                    'Delete',
                    style: TextStyle(color: palette.dangerRed),
                  ),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  final ctrl = ref.read(browserControllerProvider.notifier);
                  if (editing == null) {
                    await ctrl.createSpace(
                      name: nameCtrl.text.trim().isEmpty
                          ? 'Group'
                          : nameCtrl.text.trim(),
                      iconName: selectedIcon,
                      accentColorValue: selectedColor,
                      autoArchiveHours: autoArchiveHours,
                    );
                  } else {
                    await ctrl.updateSpace(
                      editing.copyWith(
                        name: nameCtrl.text.trim().isEmpty
                            ? editing.name
                            : nameCtrl.text.trim(),
                        iconName: selectedIcon,
                        accentColorValue: selectedColor,
                        autoArchiveHours: autoArchiveHours,
                      ),
                    );
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: Text(editing == null ? 'Create' : 'Save'),
              ),
            ],
          );
        },
      );
    },
  );
}
