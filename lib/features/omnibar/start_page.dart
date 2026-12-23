import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/models/browser_models.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import '../shell/widgets/favicon_badge.dart';
import 'omnibar_parser.dart';

/// Intent-first Dia/Arc Start Page canvas:
/// Opens directly to a calm, focused command/search bar with live autocomplete,
/// pinned Favorites, quick library pills, and a clean slot for future AI mode.
class StartPage extends ConsumerStatefulWidget {
  const StartPage({
    super.key,
    required this.tabId,
    required this.onOpenBookmarks,
    required this.onOpenReadingList,
    required this.onOpenHistory,
    required this.onOpenDownloads,
    this.autoFocus = false,
  });

  final String tabId;
  final VoidCallback onOpenBookmarks;
  final VoidCallback onOpenReadingList;
  final VoidCallback onOpenHistory;
  final VoidCallback onOpenDownloads;
  final bool autoFocus;

  @override
  ConsumerState<StartPage> createState() => _StartPageState();
}

class _StartPageState extends ConsumerState<StartPage> {
  final TextEditingController _inputCtrl = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  Timer? _debounce;
  List<OmnibarSuggestion> _suggestions = const [];
  bool _askAiMode = false;

  @override
  void initState() {
    super.initState();
    if (widget.autoFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _inputCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      setState(() => _suggestions = const []);
      return;
    }

    _computeLocalSuggestions(trimmed);
    _debounce = Timer(const Duration(milliseconds: 140), () {
      _fetchMergedSuggestions(trimmed);
    });
  }

  Future<void> _computeLocalSuggestions(String query) async {
    final state = ref.read(browserControllerProvider);
    final lower = query.toLowerCase();
    final list = <OmnibarSuggestion>[];

    // 1. Matching Search Bangs if user starts typing !
    if (lower.startsWith('!')) {
      final token = lower.substring(1).split(' ').first;
      for (final eng in state.searchEngines) {
        if (eng.bang.toLowerCase().startsWith(token)) {
          list.add(
            OmnibarSuggestion(
              kind: SuggestionKind.bang,
              title: '!${eng.bang}  ${eng.name}',
              subtitle: 'Search with ${eng.name}',
              target: '!${eng.bang} ',
              bangPrefix: '!${eng.bang}',
            ),
          );
        }
      }
    }

    // 2. Open tabs match ("Switch to tab")
    for (final tab in state.activeSpaceTabs) {
      if (tab.isBlank || tab.id == widget.tabId) continue;
      if (tab.title.toLowerCase().contains(lower) ||
          tab.url.toLowerCase().contains(lower)) {
        list.add(
          OmnibarSuggestion(
            kind: SuggestionKind.openTab,
            title: tab.title,
            subtitle: 'Switch to tab · ${UrlUtils.displayDomain(tab.url)}',
            target: tab.url,
            tabId: tab.id,
            faviconUrl: tab.faviconUrl,
          ),
        );
        if (list.length >= 3) break;
      }
    }

    // 3. Bookmarks & Favorites
    for (final b in state.bookmarks) {
      if (b.isFolder) continue;
      if (b.title.toLowerCase().contains(lower) ||
          b.url.toLowerCase().contains(lower)) {
        list.add(
          OmnibarSuggestion(
            kind: SuggestionKind.bookmark,
            title: b.title,
            subtitle: UrlUtils.displayDomain(b.url),
            target: b.url,
            faviconUrl: b.faviconUrl,
          ),
        );
        if (list.length >= 6) break;
      }
    }

    if (mounted) {
      setState(() => _suggestions = list);
    }
  }

  Future<void> _fetchMergedSuggestions(String query) async {
    final state = ref.read(browserControllerProvider);
    final ctrl = ref.read(browserControllerProvider.notifier);
    final suggestSvc = ref.read(liveSuggestionServiceProvider);

    final historyMatches = await ctrl.searchHistory(query);
    final webMatches = state.appSettings.liveSuggestionsEnabled &&
            !state.isPrivateSpaceActive
        ? await suggestSvc.fetchWebSuggestions(
            query: query,
            engine: state.defaultSearchEngine,
          )
        : const <String>[];

    if (!mounted || _inputCtrl.text.trim() != query) return;

    final merged = List<OmnibarSuggestion>.from(_suggestions);
    final seenTargets = merged.map((e) => e.target.toLowerCase()).toSet();

    for (final h in historyMatches.take(4)) {
      if (seenTargets.add(h.url.toLowerCase())) {
        merged.add(
          OmnibarSuggestion(
            kind: SuggestionKind.history,
            title: h.title,
            subtitle: UrlUtils.displayDomain(h.url),
            target: h.url,
            faviconUrl: h.faviconUrl,
          ),
        );
      }
    }

    for (final w in webMatches) {
      if (seenTargets.add(w.toLowerCase())) {
        merged.add(
          OmnibarSuggestion(
            kind: SuggestionKind.webSearch,
            title: w,
            subtitle: 'Search ${state.defaultSearchEngine.name}',
            target: w,
          ),
        );
      }
    }

    if (mounted) {
      setState(() => _suggestions = merged.take(9).toList());
    }
  }

  void _submit(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;
    _focusNode.unfocus();
    final state = ref.read(browserControllerProvider);
    final aiAvailable = ref
        .read(aiControllerProvider)
        .isAvailableForSpace(isPrivateSpace: state.isPrivateSpaceActive);
    if (_askAiMode && aiAvailable) {
      _inputCtrl.clear();
      setState(() => _suggestions = const []);
      ref.read(aiControllerProvider.notifier).sendPrompt(prompt: trimmed);
      return;
    }
    ref
        .read(browserControllerProvider.notifier)
        .navigateInput(trimmed, targetTabId: widget.tabId);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(browserControllerProvider);
    final aiAvailable = ref.watch(
      aiControllerProvider.select(
        (a) => a.isAvailableForSpace(isPrivateSpace: state.isPrivateSpaceActive),
      ),
    );
    final palette = context.marv;
    final space = state.activeSpace;
    final accent = space.isPrivate ? palette.privateAccent : space.accentColor;
    final favorites = state.favoritesForSpace(space.id);
    final isWide = MediaQuery.sizeOf(context).width >= 768;

    return Container(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.55),
          radius: 1.15,
          colors: [
            accent.withValues(alpha: palette.isDark ? 0.16 : 0.10),
            palette.canvas,
          ],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: isWide ? 680 : 540),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                20,
                isWide ? 68 : 42,
                20,
                120 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              children: [
                // Calm Marv Header + Active Space pill
                Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.25),
                          width: 0.8,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            spaceIconData(space.iconName),
                            size: 14,
                            color: accent,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            space.name,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: accent,
                              letterSpacing: 0.1,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Marv',
                      style: TextStyle(
                        fontSize: isWide ? 38 : 32,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -1.1,
                        color: palette.inkPrimary,
                      ),
                    ),
                    if (space.isPrivate) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Private Space · History & cookies stay off disk',
                        style: TextStyle(
                          fontSize: 13,
                          color: palette.inkMuted,
                        ),
                      ),
                    ],
                  ],
                ),

                const SizedBox(height: 26),

                // Intent-First Command / Search Bar
                ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                    child: Container(
                      decoration: BoxDecoration(
                        color: palette.surfaceElevated.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: _focusNode.hasFocus
                              ? accent.withValues(alpha: 0.65)
                              : palette.hairline,
                          width: 1.0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: palette.isDark ? 0.28 : 0.06,
                            ),
                            blurRadius: 24,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 4,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _askAiMode && aiAvailable
                                      ? Icons.auto_awesome_rounded
                                      : Icons.search_rounded,
                                  size: 20,
                                  color: accent,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextField(
                                    controller: _inputCtrl,
                                    focusNode: _focusNode,
                                    textInputAction: TextInputAction.go,
                                    keyboardType: TextInputType.url,
                                    autocorrect: false,
                                    style: TextStyle(
                                      fontSize: 16,
                                      color: palette.inkPrimary,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: _askAiMode && aiAvailable
                                          ? 'Ask Marv anything or browse for me…'
                                          : 'Search ${state.defaultSearchEngine.name}, URL, or !bang…',
                                      hintStyle: TextStyle(
                                        color: palette.inkMuted,
                                        fontSize: 15.5,
                                      ),
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      filled: false,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                    ),
                                    onChanged: _onQueryChanged,
                                    onSubmitted: _submit,
                                  ),
                                ),
                                if (_inputCtrl.text.isNotEmpty)
                                  IconButton(
                                    icon: Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                      color: palette.inkMuted,
                                    ),
                                    onPressed: () {
                                      _inputCtrl.clear();
                                      setState(() => _suggestions = const []);
                                    },
                                  )
                                else if (aiAvailable)
                                  GestureDetector(
                                    onTap: () =>
                                        setState(() => _askAiMode = !_askAiMode),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _askAiMode
                                            ? accent.withValues(alpha: 0.18)
                                            : palette.canvas,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: _askAiMode
                                              ? accent
                                              : palette.hairline,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.auto_awesome_rounded,
                                            size: 13,
                                            color: _askAiMode
                                                ? accent
                                                : palette.inkMuted,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            _askAiMode ? 'Ask Marv' : 'AI',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: _askAiMode
                                                  ? accent
                                                  : palette.inkMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                else
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: palette.canvas,
                                      borderRadius: BorderRadius.circular(10),
                                      border:
                                          Border.all(color: palette.hairline),
                                    ),
                                    child: Text(
                                      '!bang',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w500,
                                        color: palette.inkMuted,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (_suggestions.isNotEmpty) ...[
                            Divider(height: 1, color: palette.hairline),
                            ..._suggestions.map(
                              (s) => _SuggestionTile(
                                suggestion: s,
                                accent: accent,
                                onTap: () {
                                  if (s.kind == SuggestionKind.bang) {
                                    _inputCtrl.text = s.target;
                                    _inputCtrl.selection =
                                        TextSelection.collapsed(
                                      offset: s.target.length,
                                    );
                                    _onQueryChanged(s.target);
                                  } else if (s.kind == SuggestionKind.openTab &&
                                      s.tabId != null) {
                                    ref
                                        .read(
                                            browserControllerProvider.notifier)
                                        .selectTab(s.tabId!);
                                  } else {
                                    _submit(s.target);
                                  }
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 28),

                // Pinned Favorites
                if (favorites.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 12),
                    child: Text(
                      'Pinned Favorites',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: palette.inkMuted,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final fav in favorites)
                        _FavoriteCard(
                          item: fav,
                          onTap: () => ref
                              .read(browserControllerProvider.notifier)
                              .loadUrlInTab(widget.tabId, fav.url),
                        ),
                    ],
                  ),
                  const SizedBox(height: 28),
                ],

                // Quick Library Pills
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _QuickPill(
                      icon: Icons.bookmark_outline_rounded,
                      label: 'Bookmarks',
                      onTap: widget.onOpenBookmarks,
                    ),
                    _QuickPill(
                      icon: Icons.chrome_reader_mode_outlined,
                      label: 'Reading List',
                      badgeCount: state.readingList
                          .where((r) => !r.isRead)
                          .length,
                      onTap: widget.onOpenReadingList,
                    ),
                    _QuickPill(
                      icon: Icons.history_rounded,
                      label: 'History',
                      onTap: widget.onOpenHistory,
                    ),
                    _QuickPill(
                      icon: Icons.download_outlined,
                      label: 'Downloads',
                      onTap: widget.onOpenDownloads,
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

class _FavoriteCard extends StatelessWidget {
  const _FavoriteCard({required this.item, required this.onTap});

  final BookmarkItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return Material(
      color: palette.surfaceElevated.withValues(alpha: 0.85),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.hairline, width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FaviconBadge(
                url: item.url,
                faviconUrl: item.faviconUrl,
                size: 20,
              ),
              const SizedBox(width: 9),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: palette.inkPrimary,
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

class _QuickPill extends StatelessWidget {
  const _QuickPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return Material(
      color: palette.surface.withValues(alpha: 0.85),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: palette.hairline, width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: palette.inkSecondary),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: palette.inkSecondary,
                ),
              ),
              if (badgeCount > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: palette.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$badgeCount',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: palette.accent,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SuggestionTile extends StatelessWidget {
  const _SuggestionTile({
    required this.suggestion,
    required this.accent,
    required this.onTap,
  });

  final OmnibarSuggestion suggestion;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final leading = switch (suggestion.kind) {
      SuggestionKind.openTab =>
        Icon(Icons.tab_rounded, size: 18, color: accent),
      SuggestionKind.bookmark =>
        Icon(Icons.star_rounded, size: 18, color: accent),
      SuggestionKind.history =>
        Icon(Icons.history_rounded, size: 18, color: palette.inkMuted),
      SuggestionKind.bang =>
        Icon(Icons.bolt_rounded, size: 18, color: accent),
      SuggestionKind.webSearch =>
        Icon(Icons.search_rounded, size: 18, color: palette.inkMuted),
    };

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    suggestion.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      color: palette.inkPrimary,
                    ),
                  ),
                  if (suggestion.subtitle.isNotEmpty)
                    Text(
                      suggestion.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.inkMuted,
                      ),
                    ),
                ],
              ),
            ),
            Icon(
              Icons.north_west_rounded,
              size: 16,
              color: palette.inkMuted.withValues(alpha: 0.7),
            ),
          ],
        ),
      ),
    );
  }
}
