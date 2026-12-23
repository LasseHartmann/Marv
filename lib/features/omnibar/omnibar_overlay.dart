import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/models/browser_models.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import 'omnibar_parser.dart';

/// Frosted interactive Omnibar overlay for editing URLs, invoking Search Bangs,
/// and seeing live Google + local autocomplete suggestions.
class OmnibarOverlay extends ConsumerStatefulWidget {
  const OmnibarOverlay({
    super.key,
    required this.tab,
    required this.onClose,
  });

  final BrowserTab tab;
  final VoidCallback onClose;

  @override
  ConsumerState<OmnibarOverlay> createState() => _OmnibarOverlayState();
}

class _OmnibarOverlayState extends ConsumerState<OmnibarOverlay> {
  late final TextEditingController _ctrl;
  final FocusNode _focusNode = FocusNode();
  Timer? _debounce;
  List<OmnibarSuggestion> _suggestions = const [];

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: widget.tab.isBlank ? '' : widget.tab.url,
    );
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
      if (t.isBlank || t.id == widget.tab.id) continue;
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
    ref
        .read(browserControllerProvider.notifier)
        .navigateInput(trimmed, targetTabId: widget.tab.id);
    widget.onClose();
  }

  void _insertToken(String token) {
    final text = _ctrl.text;
    final sel = _ctrl.selection;
    final start = sel.start >= 0 ? sel.start : text.length;
    final end = sel.end >= 0 ? sel.end : text.length;
    final next = text.replaceRange(start, end, token);
    _ctrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + token.length),
    );
    _onChanged(next);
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
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return Positioned.fill(
      child: Material(
        color: Colors.transparent,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            color: palette.canvas.withValues(alpha: 0.90),
            child: SafeArea(
              bottom: keyboardInset == 0,
              child: AnimatedPadding(
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOut,
                padding: EdgeInsets.only(bottom: keyboardInset),
                child: Column(
                  children: [
                  // Current page quick actions (copy / share)
                  if (!widget.tab.isBlank)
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
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.tab.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: palette.inkPrimary,
                                    ),
                                  ),
                                  Text(
                                    widget.tab.url,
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
                              icon: const Icon(Icons.copy_rounded, size: 19),
                              onPressed: () {
                                Clipboard.setData(
                                  ClipboardData(text: widget.tab.url),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('URL copied')),
                                );
                                widget.onClose();
                              },
                            ),
                            IconButton(
                              tooltip: 'Share',
                              icon: const Icon(Icons.ios_share_rounded, size: 19),
                              onPressed: () {
                                final uri = Uri.tryParse(widget.tab.url);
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

                  // Unified "Ask Marv" omnibar shortcut (only shown when AI key is configured)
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
                                    'Ask Marv: "${_ctrl.text.trim()}"',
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

                  // Quick URL / Bang helper bar right above keyboard
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      children: [
                        for (final token in const [
                          '!',
                          '!yt ',
                          '!w ',
                          '!r ',
                          '!gh ',
                          '.com',
                          '.org',
                          '/',
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ActionChip(
                              label: Text(
                                token.trim(),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: palette.inkPrimary,
                                ),
                              ),
                              backgroundColor: palette.surfaceElevated,
                              side: BorderSide(color: palette.hairline),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _insertToken(token),
                            ),
                          ),
                      ],
                    ),
                  ),

                  // Bottom-docked Omnibar Input Pill (thumb-friendly!)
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
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.search_rounded,
                                  size: 19,
                                  color: accent,
                                ),
                                const SizedBox(width: 8),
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
            ),
          ),
        ),
      ),
    );
  }
}
