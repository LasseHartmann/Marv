import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/database/marv_database.dart';
import '../../core/models/browser_models.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import '../shell/widgets/favicon_badge.dart';

/// Visual Tab Grid + Themed Spaces Switcher + Archived Tabs view.
class TabSwitcherSheet extends ConsumerStatefulWidget {
  const TabSwitcherSheet({
    super.key,
    required this.isTablet,
  });

  final bool isTablet;

  @override
  ConsumerState<TabSwitcherSheet> createState() => _TabSwitcherSheetState();
}

class _TabSwitcherSheetState extends ConsumerState<TabSwitcherSheet> {
  bool _showingArchived = false;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(browserControllerProvider);
    final ctrl = ref.read(browserControllerProvider.notifier);
    final palette = context.marv;
    final activeSpace = state.activeSpace;
    final accent = activeSpace.isPrivate
        ? palette.privateAccent
        : activeSpace.accentColor;

    final tabs = _showingArchived
        ? state.archivedTabs
        : state.activeSpaceTabs;
    final crossAxisCount = widget.isTablet ? 4 : 2;

    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        child: Column(
          children: [
            // Spaces horizontal carousel + Add Space
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 40,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: state.spaces.length + 1,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, idx) {
                          if (idx == state.spaces.length) {
                            return ActionChip(
                              avatar: Icon(
                                Icons.add_rounded,
                                size: 17,
                                color: palette.inkSecondary,
                              ),
                              label: const Text('New Space'),
                              backgroundColor: palette.surface,
                              side: BorderSide(color: palette.hairline),
                              onPressed: () => showSpaceEditorDialog(context, ref),
                            );
                          }
                          final space = state.spaces[idx];
                          final selected =
                              !_showingArchived && space.id == state.activeSpaceId;
                          final sAccent = space.isPrivate
                              ? palette.privateAccent
                              : space.accentColor;
                          return GestureDetector(
                            onLongPress: !space.isPrivate &&
                                    space.id != MarvDatabase.personalSpaceId
                                ? () => showSpaceEditorDialog(
                                      context,
                                      ref,
                                      editing: space,
                                    )
                                : null,
                            child: ChoiceChip(
                              selected: selected,
                              showCheckmark: false,
                              avatar: Icon(
                                spaceIconData(space.iconName),
                                size: 16,
                                color: selected ? Colors.white : sAccent,
                              ),
                              label: Text(
                                space.name,
                                style: TextStyle(
                                  color: selected
                                      ? Colors.white
                                      : palette.inkPrimary,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                ),
                              ),
                              selectedColor: sAccent,
                              backgroundColor: palette.surfaceElevated,
                              side: BorderSide(
                                color: selected ? sAccent : palette.hairline,
                              ),
                              onSelected: (_) {
                                setState(() => _showingArchived = false);
                                ctrl.switchSpace(space.id);
                              },
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Subheader: tab count, Archived toggle, or Clear Private
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
              child: Row(
                children: [
                  Text(
                    _showingArchived
                        ? 'Archived (${state.archivedTabs.length})'
                        : '${activeSpace.name} · ${tabs.length} ${tabs.length == 1 ? 'tab' : 'tabs'}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: palette.inkMuted,
                    ),
                  ),
                  const Spacer(),
                  if (state.archivedTabs.isNotEmpty)
                    TextButton.icon(
                      onPressed: () =>
                          setState(() => _showingArchived = !_showingArchived),
                      icon: Icon(
                        _showingArchived
                            ? Icons.layers_outlined
                            : Icons.archive_outlined,
                        size: 16,
                      ),
                      label: Text(
                        _showingArchived
                            ? 'Open Tabs'
                            : 'Archive (${state.archivedTabs.length})',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  if (_showingArchived && state.archivedTabs.isNotEmpty)
                    TextButton(
                      onPressed: ctrl.clearArchivedTabs,
                      child: Text(
                        'Clear',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.dangerRed,
                        ),
                      ),
                    ),
                  if (!_showingArchived && activeSpace.isPrivate)
                    TextButton.icon(
                      onPressed: () async {
                        await ctrl.closeAllPrivateTabs();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Cleared all Private tabs & cookies'),
                            ),
                          );
                        }
                      },
                      icon: Icon(
                        Icons.delete_sweep_outlined,
                        size: 16,
                        color: palette.dangerRed,
                      ),
                      label: Text(
                        'Erase Private',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.dangerRed,
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // Visual Tab Grid
            Expanded(
              child: tabs.isEmpty
                  ? Center(
                      child: Text(
                        _showingArchived
                            ? 'No archived tabs.'
                            : 'No open tabs in this Space.',
                        style: TextStyle(color: palette.inkMuted),
                      ),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: widget.isTablet ? 0.92 : 0.78,
                      ),
                      itemCount: tabs.length,
                      itemBuilder: (context, index) {
                        final tab = tabs[index];
                        final isActive = tab.id == state.activeTabId ||
                            (state.isSplitViewActive &&
                                tab.id == state.splitSecondaryTabId);

                        return Dismissible(
                          key: ValueKey('grid_${tab.id}'),
                          direction: DismissDirection.horizontal,
                          onDismissed: (_) => _closeWithUndo(context, tab),
                          child: _TabPreviewCard(
                            tab: tab,
                            isActive: isActive,
                            accent: accent,
                            isTablet: widget.isTablet,
                            onTap: () {
                              ctrl.selectTab(tab.id);
                              Navigator.pop(context);
                            },
                            onClose: () => _closeWithUndo(context, tab),
                            onPin: () => ctrl.togglePinTab(tab.id),
                            onOpenInSplit: widget.isTablet
                                ? () {
                                    ctrl.toggleSplitView(secondaryTabId: tab.id);
                                    Navigator.pop(context);
                                  }
                                : null,
                          ),
                        );
                      },
                    ),
            ),

            // Bottom floating action bar
            Container(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
              decoration: BoxDecoration(
                color: palette.surface,
                border: Border(top: BorderSide(color: palette.hairline)),
              ),
              child: Row(
                children: [
                  if (state.recentlyClosedTabs.isNotEmpty)
                    TextButton.icon(
                      onPressed: () async {
                        await ctrl.reopenLastClosedTab();
                        if (context.mounted) Navigator.pop(context);
                      },
                      icon: const Icon(Icons.undo_rounded, size: 17),
                      label: const Text('Reopen'),
                    )
                  else
                    const SizedBox(width: 68),
                  const Spacer(),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 11,
                      ),
                    ),
                    onPressed: () async {
                      HapticFeedback.lightImpact();
                      await ctrl.openNewTab();
                      if (context.mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: const Text('New Tab'),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      'Done',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _closeWithUndo(BuildContext context, BrowserTab tab) async {
    final ctrl = ref.read(browserControllerProvider.notifier);
    HapticFeedback.selectionClick();
    await ctrl.closeTab(tab.id);
    if (!tab.isPrivate && !tab.isBlank && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Closed "${tab.title}"'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: ctrl.reopenLastClosedTab,
            ),
          ),
        );
    }
  }
}

class _TabPreviewCard extends StatelessWidget {
  const _TabPreviewCard({
    required this.tab,
    required this.isActive,
    required this.accent,
    required this.isTablet,
    required this.onTap,
    required this.onClose,
    required this.onPin,
    this.onOpenInSplit,
  });

  final BrowserTab tab;
  final bool isActive;
  final Color accent;
  final bool isTablet;
  final VoidCallback onTap;
  final VoidCallback onClose;
  final VoidCallback onPin;
  final VoidCallback? onOpenInSplit;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final pageTint = UrlUtils.parseHexColor(tab.themeColorHex);
    final hasThumb =
        tab.snapshotPath != null && File(tab.snapshotPath!).existsSync();

    return Material(
      color: palette.surfaceElevated,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isActive ? accent : palette.hairline,
              width: isActive ? 2.0 : 0.9,
            ),
          ),
          child: Column(
            children: [
              // Card header
              Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                color: palette.tintedFrame(pageTint, strength: 0.14),
                child: Row(
                  children: [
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
                          fontWeight: FontWeight.w600,
                          color: palette.inkPrimary,
                        ),
                      ),
                    ),
                    if (tab.isPinned)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Icon(
                          Icons.push_pin_rounded,
                          size: 13,
                          color: accent,
                        ),
                      ),
                    InkWell(
                      onTap: onClose,
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: palette.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Snapshot Preview or Clean Placeholder
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (hasThumb && !tab.isPrivate)
                      Image.file(
                        File(tab.snapshotPath!),
                        fit: BoxFit.cover,
                        alignment: Alignment.topCenter,
                        errorBuilder: (_, _, _) => _placeholder(palette),
                      )
                    else
                      _placeholder(palette),

                    // Subtle bottom-right quick actions (Pin / Split)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (onOpenInSplit != null)
                            _CardMiniAction(
                              icon: Icons.vertical_split_rounded,
                              tooltip: 'Open in Split View',
                              onTap: onOpenInSplit!,
                            ),
                          const SizedBox(width: 4),
                          _CardMiniAction(
                            icon: tab.isPinned
                                ? Icons.push_pin_rounded
                                : Icons.push_pin_outlined,
                            tooltip: tab.isPinned ? 'Unpin' : 'Pin tab',
                            onTap: onPin,
                          ),
                        ],
                      ),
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

  Widget _placeholder(MarvPalette palette) {
    return Container(
      color: palette.canvas,
      padding: const EdgeInsets.all(14),
      alignment: Alignment.center,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FaviconBadge(
            url: tab.url,
            faviconUrl: tab.faviconUrl,
            size: 32,
            borderRadius: 9,
          ),
          const SizedBox(height: 8),
          Text(
            tab.isBlank ? 'Start Page' : UrlUtils.displayDomain(tab.url),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: palette.inkMuted),
          ),
        ],
      ),
    );
  }
}

class _CardMiniAction extends StatelessWidget {
  const _CardMiniAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: palette.surfaceElevated.withValues(alpha: 0.88),
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, size: 14, color: palette.inkSecondary),
          ),
        ),
      ),
    );
  }
}

/// Dialog to create or edit a themed Space.
Future<void> showSpaceEditorDialog(
  BuildContext context,
  WidgetRef ref, {
  BrowserSpace? editing,
}) async {
  final nameCtrl = TextEditingController(text: editing?.name ?? '');
  var selectedIcon = editing?.iconName ?? 'sparkles';
  var selectedColor = editing?.accentColorValue ?? kSpaceColorOptions.first;
  var autoArchiveHours = editing?.autoArchiveHours ?? 0;

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setState) {
          final palette = ctx.marv;
          return AlertDialog(
            title: Text(editing == null ? 'New Space' : 'Edit Space'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Space name',
                      hintText: 'e.g. Research, Side Project…',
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
                      DropdownMenuItem(value: 24, child: Text('After 24 hours')),
                      DropdownMenuItem(value: 168, child: Text('After 7 days')),
                    ],
                    onChanged: (v) =>
                        setState(() => autoArchiveHours = v ?? 0),
                  ),
                ],
              ),
            ),
            actions: [
              if (editing != null)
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
                      name: nameCtrl.text,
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
