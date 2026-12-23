import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/models/browser_models.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import 'omnibar_parser.dart';

/// Bottom-anchored interactive Omnibar overlay for creating new tabs, editing
/// URLs, invoking Search Bangs, and seeing live Google + local suggestions.
/// Pops smoothly up from the bottom whenever triggered.
class OmnibarOverlay extends ConsumerStatefulWidget {
  const OmnibarOverlay({
    super.key,
    this.tab,
    this.forNewTab = false,
    required this.onClose,
  });

  final BrowserTab? tab;
  final bool forNewTab;
  final VoidCallback onClose;

  @override
  ConsumerState<OmnibarOverlay> createState() => _OmnibarOverlayState();
}

class _OmnibarOverlayState extends ConsumerState<OmnibarOverlay>
    with SingleTickerProviderStateMixin {
  late final TextEditingController _ctrl;
  late final AnimationController _enterCtrl;
  late final Animation<Offset> _slideAnim;
  late final Animation<double> _fadeAnim;
  final FocusNode _focusNode = FocusNode();
  Timer? _debounce;
  List<OmnibarSuggestion> _suggestions = const [];

  bool get _isNewTabMode =>
      widget.forNewTab || widget.tab == null || widget.tab!.isBlank;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: _isNewTabMode ? '' : widget.tab!.url,
    );
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 190),
    );
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.14),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _enterCtrl, curve: Curves.easeOutCubic));
    _fadeAnim = CurvedAnimation(parent: _enterCtrl, curve: Curves.easeOut);
    _enterCtrl.forward();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusNode.requestFocus();
      if (_ctrl.text.isNotEmpty) {
        _ctrl.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _ctrl.text.length,
        );
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _enterCtrl.dispose();
    _ctrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      setState(() => _suggestions = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 120), () {
      _loadSuggestions(trimmed);
    });
  }

  Future<void> _loadSuggestions(String query) async {
    final state = ref.read(browserControllerProvider);
    final browserCtrl = ref.read(browserControllerProvider.notifier);
    final suggestSvc = ref.read(liveSuggestionServiceProvider);
    final lower = query.toLowerCase();
    final list = <OmnibarSuggestion>[];
    final seen = <String>{};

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

    for (final t in state.activeSpaceTabs) {
      if (t.isBlank || (!_isNewTabMode && t.id == widget.tab?.id)) continue;
      if (t.title.toLowerCase().contains(lower) ||
          t.url.toLowerCase().contains(lower)) {
        if (seen.add(t.url.toLowerCase())) {
          list.add(
            OmnibarSuggestion(
              kind: SuggestionKind.openTab,
              title: t.title,
              subtitle: 'Switch to tab · ${UrlUtils.displayDomain(t.url)}',
              target: t.url,
              tabId: t.id,
            ),
          );
        }
      }
    }

    for (final b in state.bookmarks) {
      if (b.isFolder) continue;
      if (b.title.toLowerCase().contains(lower) ||
          b.url.toLowerCase().contains(lower)) {
        if (seen.add(b.url.toLowerCase())) {
          list.add(
            OmnibarSuggestion(
              kind: SuggestionKind.bookmark,
              title: b.title,
              subtitle: UrlUtils.displayDomain(b.url),
              target: b.url,
            ),
          );
        }
      }
    }

    final hist = await browserCtrl.searchHistory(query);
    for (final h in hist.take(4)) {
      if (seen.add(h.url.toLowerCase())) {
        list.add(
          OmnibarSuggestion(
            kind: SuggestionKind.history,
            title: h.title,
            subtitle: UrlUtils.displayDomain(h.url),
            target: h.url,
          ),
        );
      }
    }

    if (state.appSettings.liveSuggestionsEnabled && !state.isPrivateSpaceActive) {
      final web = await suggestSvc.fetchWebSuggestions(
        query: query,
        engine: state.defaultSearchEngine,
      );
      for (final w in web) {
        if (seen.add(w.toLowerCase())) {
          list.add(
            OmnibarSuggestion(
              kind: SuggestionKind.webSearch,
              title: w,
              subtitle: 'Search ${state.defaultSearchEngine.name}',
              target: w,
            ),
          );
        }
      }
    }

    if (mounted && _ctrl.text.trim() == query) {
      setState(() => _suggestions = list.take(10).toList());
    }
  }

  void _submit(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;
    ref.read(browserControllerProvider.notifier).navigateInput(
          trimmed,
          targetTabId: _isNewTabMode ? null : widget.tab?.id,
          openInNewTab: _isNewTabMode,
        );
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final state = ref.watch(browserControllerProvider);
    final aiAvailable = ref.watch(
      aiControllerProvider.select(
        (a) => a.isAvailableForSpace(isPrivateSpace: state.isPrivateSpaceActive),
      ),
    );
    final accent = state.isPrivateSpaceActive
        ? palette.privateAccent
        : state.activeSpace.accentColor;

    final currentTab = widget.tab;

    return Positioned.fill(
      child: FadeTransition(
        opacity: _fadeAnim,
        child: Material(
          color: palette.canvas.withValues(alpha: 0.98),
          child: SlideTransition(
            position: _slideAnim,
            child: Builder(
              builder: (context) {
                final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
                return SafeArea(
                  bottom: keyboardInset == 0,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: keyboardInset),
                    child: Column(
                      children: [
                        // Current page quick actions (copy / share) — hidden when creating a new tab
                        if (!_isNewTabMode && currentTab != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: palette.surfaceElevated,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: palette.hairline),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          currentTab.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                            color: palette.inkPrimary,
                                          ),
                                        ),
                                        Text(
                                          currentTab.url,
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
                                  IconButton(
                                    tooltip: 'Copy URL',
                                    icon:
                                        const Icon(Icons.copy_rounded, size: 19),
                                    onPressed: () {
                                      Clipboard.setData(
                                        ClipboardData(text: currentTab.url),
                                      );
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text('URL copied'),
                                        ),
                                      );
                                      widget.onClose();
                                    },
                                  ),
                                  IconButton(
                                    tooltip: 'Share',
                                    icon: const Icon(Icons.ios_share_rounded,
                                        size: 19),
                                    onPressed: () {
                                      final uri = Uri.tryParse(currentTab.url);
                                      if (uri != null) {
                                        SharePlus.instance
                                            .share(ShareParams(uri: uri));
                                      }
                                      widget.onClose();
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),

                  // Unified "Ask Marvin" omnibar shortcut (only shown when AI key is configured)
                  if (aiAvailable && _ctrl.text.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                      child: Material(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            final q = _ctrl.text.trim();
                            widget.onClose();
                            ref
                                .read(aiControllerProvider.notifier)
                                .sendPrompt(prompt: q);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.auto_awesome_rounded,
                                  size: 18,
                                  color: accent,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Ask Marvin: "${_ctrl.text.trim()}"',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: palette.inkPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Suggestions list
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      itemCount: _suggestions.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: palette.hairline.withValues(alpha: 0.5)),
                      itemBuilder: (context, index) {
                        final s = _suggestions[index];
                        final icon = switch (s.kind) {
                          SuggestionKind.openTab => Icons.tab_rounded,
                          SuggestionKind.bookmark => Icons.star_rounded,
                          SuggestionKind.history => Icons.history_rounded,
                          SuggestionKind.bang => Icons.bolt_rounded,
                          SuggestionKind.webSearch => Icons.search_rounded,
                        };
                        return ListTile(
                          dense: true,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          leading: Icon(
                            icon,
                            size: 19,
                            color: s.kind == SuggestionKind.openTab ||
                                    s.kind == SuggestionKind.bang
                                ? accent
                                : palette.inkMuted,
                          ),
                          title: Text(
                            s.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              color: palette.inkPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          subtitle: Text(
                            s.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.inkMuted,
                            ),
                          ),
                          onTap: () {
                            if (s.kind == SuggestionKind.bang) {
                              _ctrl.text = s.target;
                              _ctrl.selection = TextSelection.collapsed(
                                offset: s.target.length,
                              );
                              _onChanged(s.target);
                            } else if (s.kind == SuggestionKind.openTab &&
                                s.tabId != null) {
                              ref
                                  .read(browserControllerProvider.notifier)
                                  .selectTab(s.tabId!);
                              widget.onClose();
                            } else {
                              _submit(s.target);
                            }
                          },
                        );
                      },
                    ),
                  ),

                  // Bottom-docked Omnibar Input Pill (clean, no magnifying glass or chip strip)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: palette.surfaceElevated,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.7),
                                width: 1.2,
                              ),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _ctrl,
                                    focusNode: _focusNode,
                                    textInputAction: TextInputAction.go,
                                    keyboardType: TextInputType.url,
                                    autocorrect: false,
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      color: palette.inkPrimary,
                                    ),
                                    decoration: InputDecoration(
                                      hintText:
                                          'Search ${state.defaultSearchEngine.name} or type URL…',
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      filled: false,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        vertical: 12,
                                      ),
                                    ),
                                    onChanged: _onChanged,
                                    onSubmitted: _submit,
                                  ),
                                ),
                                if (_ctrl.text.isNotEmpty)
                                  GestureDetector(
                                    onTap: () {
                                      _ctrl.clear();
                                      setState(() => _suggestions = const []);
                                    },
                                    child: Icon(
                                      Icons.cancel_rounded,
                                      size: 18,
                                      color: palette.inkMuted,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: widget.onClose,
                          child: Text(
                            'Cancel',
                            style: TextStyle(
                              color: palette.inkSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              ),
            );
          },
        ),
        ),
        ),
      ),
    );
  }
}
