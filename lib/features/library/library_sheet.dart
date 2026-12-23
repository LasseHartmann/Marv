import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/models/browser_models.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import '../../core/widgets/marv_sheet_drag_header.dart';
import '../../core/widgets/marv_toast.dart';
import '../shell/widgets/favicon_badge.dart';

/// Unified Library Sheet: Bookmarks (with folders & Favorites),
/// Reading List (Unread/All), and History (grouped by day + time-range clear).
class LibrarySheet extends ConsumerStatefulWidget {
  const LibrarySheet({
    super.key,
    this.initialTabIndex = 0,
  });

  final int initialTabIndex;

  @override
  ConsumerState<LibrarySheet> createState() => _LibrarySheetState();
}

class _LibrarySheetState extends ConsumerState<LibrarySheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final DraggableScrollableController _sheetCtrl =
      DraggableScrollableController();

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _sheetCtrl.dispose();
    super.dispose();
  }

  void _openUrl(String url) {
    final state = ref.read(browserControllerProvider);
    final ctrl = ref.read(browserControllerProvider.notifier);
    final tabId = state.focusedTab?.id;
    if (tabId != null) {
      ctrl.loadUrlInTab(tabId, url);
    } else {
      ctrl.openNewTab(url: url);
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;

    return DraggableScrollableSheet(
      controller: _sheetCtrl,
      initialChildSize: 0.82,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      snap: true,
      snapSizes: const [0.55, 0.82, 0.95],
      expand: false,
      builder: (context, scrollController) {
        return Material(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              MarvSheetDragHandle(
                controller: _sheetCtrl,
                minSize: 0.45,
                maxSize: 0.95,
                snapSizes: const [0.55, 0.82, 0.95],
                onDismiss: () => Navigator.pop(context),
                child: TabBar(
                  controller: _tabCtrl,
                  labelColor: palette.inkPrimary,
                  unselectedLabelColor: palette.inkMuted,
                  indicatorColor: palette.accent,
                  dividerColor: palette.hairline,
                  tabs: const [
                    Tab(text: 'Bookmarks'),
                    Tab(text: 'Reading List'),
                    Tab(text: 'History'),
                  ],
                ),
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabCtrl,
                  children: [
                    _BookmarksTab(onOpenUrl: _openUrl),
                    _ReadingListTab(onOpenUrl: _openUrl),
                    _HistoryTab(onOpenUrl: _openUrl),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BookmarksTab extends ConsumerStatefulWidget {
  const _BookmarksTab({required this.onOpenUrl});
  final ValueChanged<String> onOpenUrl;

  @override
  ConsumerState<_BookmarksTab> createState() => _BookmarksTabState();
}

class _BookmarksTabState extends ConsumerState<_BookmarksTab> {
  String _search = '';
  String? _currentFolderId;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(browserControllerProvider);
    final ctrl = ref.read(browserControllerProvider.notifier);
    final palette = context.marv;

    final filtered = state.bookmarks.where((b) {
      if (_search.isNotEmpty) {
        final q = _search.toLowerCase();
        return b.title.toLowerCase().contains(q) ||
            b.url.toLowerCase().contains(q);
      }
      return b.parentFolderId == _currentFolderId;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              if (_currentFolderId != null)
                IconButton(
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: () => setState(() => _currentFolderId = null),
                ),
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search bookmarks…',
                    prefixIcon: Icon(Icons.search_rounded, size: 19),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _search = v.trim()),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'New Folder',
                icon: const Icon(Icons.create_new_folder_outlined),
                onPressed: () => _showNewFolderDialog(context, ctrl),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Text(
                    'No bookmarks here yet.',
                    style: TextStyle(color: palette.inkMuted),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  itemCount: filtered.length,
                  itemBuilder: (context, idx) {
                    final item = filtered[idx];
                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: item.isFolder
                          ? Icon(
                              Icons.folder_outlined,
                              color: palette.accent,
                            )
                          : FaviconBadge(
                              url: item.url,
                              faviconUrl: item.faviconUrl,
                              size: 22,
                            ),
                      title: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: item.isFolder
                          ? const Text('Folder')
                          : Text(
                              UrlUtils.displayDomain(item.url),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!item.isFolder)
                            IconButton(
                              tooltip: item.isFavorite
                                  ? 'Unpin favorite'
                                  : 'Pin as Favorite',
                              icon: Icon(
                                item.isFavorite
                                    ? Icons.push_pin_rounded
                                    : Icons.push_pin_outlined,
                                size: 18,
                                color: item.isFavorite
                                    ? palette.accent
                                    : palette.inkMuted,
                              ),
                              onPressed: () => ctrl.saveBookmark(
                                item.copyWith(isFavorite: !item.isFavorite),
                              ),
                            ),
                          IconButton(
                            tooltip: 'Delete',
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: palette.inkMuted,
                            ),
                            onPressed: () => ctrl.deleteBookmark(item.id),
                          ),
                        ],
                      ),
                      onTap: () {
                        if (item.isFolder) {
                          setState(() => _currentFolderId = item.id);
                        } else {
                          widget.onOpenUrl(item.url);
                        }
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _showNewFolderDialog(
    BuildContext context,
    dynamic ctrl,
  ) async {
    final textCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Bookmark Folder'),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Folder name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (textCtrl.text.trim().isNotEmpty) {
                ctrl.addBookmarkFolder(textCtrl.text.trim());
              }
              Navigator.pop(ctx);
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }
}

class _ReadingListTab extends ConsumerStatefulWidget {
  const _ReadingListTab({required this.onOpenUrl});
  final ValueChanged<String> onOpenUrl;

  @override
  ConsumerState<_ReadingListTab> createState() => _ReadingListTabState();
}

class _ReadingListTabState extends ConsumerState<_ReadingListTab> {
  bool _unreadOnly = true;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(browserControllerProvider);
    final ctrl = ref.read(browserControllerProvider.notifier);
    final palette = context.marv;

    final items = _unreadOnly
        ? state.readingList.where((i) => !i.isRead).toList()
        : state.readingList;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Unread')),
                  ButtonSegment(value: false, label: Text('All')),
                ],
                selected: {_unreadOnly},
                onSelectionChanged: (s) =>
                    setState(() => _unreadOnly = s.first),
              ),
              const Spacer(),
              if (state.focusedTab != null && !state.focusedTab!.isBlank)
                TextButton.icon(
                  onPressed: () async {
                    await ctrl.saveFocusedTabToReadingList();
                    if (context.mounted) {
                      MarvToast.show(
                        context,
                        'Saved current page',
                        icon: Icons.bookmark_added_rounded,
                      );
                    }
                  },
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('Save Current'),
                ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Text(
                    _unreadOnly
                        ? 'All caught up!'
                        : 'Save articles from Site Info to read later.',
                    style: TextStyle(color: palette.inkMuted),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: items.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: palette.hairline),
                  itemBuilder: (context, idx) {
                    final item = items[idx];
                    return ListTile(
                      leading: FaviconBadge(
                        url: item.url,
                        faviconUrl: item.faviconUrl,
                        size: 24,
                      ),
                      title: Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w500,
                          decoration: item.isRead
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            UrlUtils.displayDomain(item.url),
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.inkMuted,
                            ),
                          ),
                          if (item.excerpt.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                item.excerpt,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: palette.inkSecondary,
                                ),
                              ),
                            ),
                        ],
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: item.isRead
                                ? 'Mark unread'
                                : 'Mark as read',
                            icon: Icon(
                              item.isRead
                                  ? Icons.check_circle_rounded
                                  : Icons.check_circle_outline_rounded,
                              size: 20,
                              color: item.isRead
                                  ? palette.shieldGreen
                                  : palette.inkMuted,
                            ),
                            onPressed: () => ctrl.toggleReadingListRead(item),
                          ),
                          IconButton(
                            tooltip: 'Remove',
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 19,
                              color: palette.inkMuted,
                            ),
                            onPressed: () =>
                                ctrl.deleteReadingListItem(item.id),
                          ),
                        ],
                      ),
                      onTap: () {
                        if (!item.isRead) ctrl.toggleReadingListRead(item);
                        widget.onOpenUrl(item.url);
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _HistoryTab extends ConsumerStatefulWidget {
  const _HistoryTab({required this.onOpenUrl});
  final ValueChanged<String> onOpenUrl;

  @override
  ConsumerState<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends ConsumerState<_HistoryTab> {
  String _query = '';
  List<HistoryEntry> _entries = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final results =
        await ref.read(browserControllerProvider.notifier).searchHistory(_query);
    if (mounted) {
      setState(() {
        _entries = results;
        _loading = false;
      });
    }
  }

  String _dayHeader(int millis) {
    final dt = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(target).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return DateFormat('EEE, MMM d').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final ctrl = ref.read(browserControllerProvider.notifier);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search history…',
                    prefixIcon: Icon(Icons.search_rounded, size: 19),
                    isDense: true,
                  ),
                  onChanged: (v) {
                    _query = v.trim();
                    _load();
                  },
                ),
              ),
              const SizedBox(width: 8),
              PopupMenuButton<String>(
                tooltip: 'Clear history',
                icon: Icon(Icons.delete_sweep_outlined, color: palette.dangerRed),
                onSelected: (choice) async {
                  final duration = switch (choice) {
                    'hour' => const Duration(hours: 1),
                    'day' => const Duration(hours: 24),
                    _ => null,
                  };
                  await ctrl.clearHistory(within: duration);
                  await _load();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'hour', child: Text('Clear last hour')),
                  PopupMenuItem(value: 'day', child: Text('Clear last 24 hours')),
                  PopupMenuItem(value: 'all', child: Text('Clear all history')),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _entries.isEmpty
                  ? Center(
                      child: Text(
                        'No browsing history.',
                        style: TextStyle(color: palette.inkMuted),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      itemCount: _entries.length,
                      itemBuilder: (context, idx) {
                        final entry = _entries[idx];
                        final header = _dayHeader(entry.lastVisitedAt);
                        final showHeader = idx == 0 ||
                            _dayHeader(_entries[idx - 1].lastVisitedAt) !=
                                header;
                        final time = DateFormat('HH:mm').format(
                          DateTime.fromMillisecondsSinceEpoch(
                            entry.lastVisitedAt,
                          ),
                        );
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (showHeader)
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 12, 12, 4),
                                child: Text(
                                  header,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: palette.inkMuted,
                                  ),
                                ),
                              ),
                            ListTile(
                              dense: true,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              leading: FaviconBadge(
                                url: entry.url,
                                faviconUrl: entry.faviconUrl,
                                size: 20,
                              ),
                              title: Text(
                                entry.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                '${UrlUtils.displayDomain(entry.url)} · $time',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.inkMuted,
                                ),
                              ),
                              trailing: IconButton(
                                icon: Icon(
                                  Icons.close_rounded,
                                  size: 16,
                                  color: palette.inkMuted,
                                ),
                                onPressed: () async {
                                  await ctrl.deleteHistoryEntry(entry.id);
                                  await _load();
                                },
                              ),
                              onTap: () => widget.onOpenUrl(entry.url),
                            ),
                          ],
                        );
                      },
                    ),
        ),
      ],
    );
  }
}
