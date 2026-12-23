import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../ai/ui/marv_prism_icon.dart';
import '../../app/theme/marv_theme.dart';
import '../../core/models/browser_models.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import '../../core/widgets/marv_toast.dart';
import 'omnibar_parser.dart';

/// Minimal bottom-anchored Search Overlay:
/// - Suggestions grow upward right above the bottom search bar (capped at 4)
/// - Right-side Marvin AI sparkle button built directly into the search pill
/// - Compact 1-line Copy/Share row only when editing an existing URL
/// - Zero magnifying glass, zero quick-chip row; tap open backdrop to dismiss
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
  static const int _maxSuggestions = 4;

  late final TextEditingController _ctrl;
  late final AnimationController _enterCtrl;
  late final Animation<Offset> _slideAnim;
  late final Animation<double> _fadeAnim;
  final FocusNode _focusNode = FocusNode();
  Timer? _debounce;
  List<OmnibarSuggestion> _suggestions = const [];
  bool _hasText = false;

  bool get _isNewTabMode =>
      widget.forNewTab || widget.tab == null || widget.tab!.isBlank;

  @override
  void initState() {
    super.initState();
    final initialText = _isNewTabMode ? '' : widget.tab!.url;
    _ctrl = TextEditingController(text: initialText);
    _hasText = initialText.trim().isNotEmpty;
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 175),
    );
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.12),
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
    final nextHasText = trimmed.isNotEmpty;
    if (nextHasText != _hasText) {
      setState(() => _hasText = nextHasText);
    }
    if (!nextHasText) {
      if (_suggestions.isNotEmpty) {
        setState(() => _suggestions = const []);
      }
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 110), () {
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
          if (list.length >= _maxSuggestions) break;
        }
      }
    }

    if (list.length < _maxSuggestions) {
      final openTabs = state.openTabs(useTabGroups: false);
      for (final t in openTabs) {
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
            if (list.length >= _maxSuggestions) break;
          }
        }
      }
    }

    if (list.length < _maxSuggestions) {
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
            if (list.length >= _maxSuggestions) break;
          }
        }
      }
    }

    if (list.length < _maxSuggestions) {
      final hist = await browserCtrl.searchHistory(query);
      for (final h in hist.take(3)) {
        if (seen.add(h.url.toLowerCase())) {
          list.add(
            OmnibarSuggestion(
              kind: SuggestionKind.history,
              title: h.title,
              subtitle: UrlUtils.displayDomain(h.url),
              target: h.url,
            ),
          );
          if (list.length >= _maxSuggestions) break;
        }
      }
    }

    if (list.length < _maxSuggestions &&
        state.appSettings.liveSuggestionsEnabled &&
        !state.isPrivateSpaceActive) {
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
              subtitle: state.defaultSearchEngine.name,
              target: w,
            ),
          );
          if (list.length >= _maxSuggestions) break;
        }
      }
    }

    if (mounted && _ctrl.text.trim() == query) {
      setState(() => _suggestions = list.take(_maxSuggestions).toList());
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

  void _askMarvin() {
    final q = _ctrl.text.trim();
    final isUneditedUrl =
        !_isNewTabMode && widget.tab != null && q == widget.tab!.url;
    HapticFeedback.lightImpact();
    widget.onClose();
    final aiCtrl = ref.read(aiControllerProvider.notifier);
    if (q.isNotEmpty && !isUneditedUrl) {
      aiCtrl.sendPrompt(prompt: q);
    } else {
      aiCtrl.openPanel();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final info = ref.watch(
      browserControllerProvider.select(
        (s) => (
          isPrivate: s.isPrivateSpaceActive,
          accentValue: s.activeSpace.accentColorValue,
          engineName: s.defaultSearchEngine.name,
        ),
      ),
    );
    final aiAvailable = ref.watch(
      aiControllerProvider.select(
        (a) => a.isAvailableForSpace(isPrivateSpace: info.isPrivate),
      ),
    );
    final accent =
        info.isPrivate ? palette.privateAccent : Color(info.accentValue);
    final currentTab = widget.tab;

    return Positioned.fill(
      child: FadeTransition(
        opacity: _fadeAnim,
        child: Material(
          color: palette.canvas.withValues(alpha: 0.96),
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
                        // Slot 0 (invariant!): open backdrop + bottom-anchored
                        // Copy/Share strip & upward-growing suggestions.
                        // Keeping the input bar permanently at Column index 1
                        // guarantees typing 1 letter NEVER shifts/unmounts the
                        // TextField or collapses the Android/iOS keyboard!
                        Expanded(
                          key: const ValueKey('omnibar_upper_area'),
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: widget.onClose,
                                  child: const SizedBox.expand(),
                                ),
                              ),
                              Align(
                                alignment: Alignment.bottomCenter,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // Compact 1-line Copy/Share bar when editing an existing page URL
                                    if (!_isNewTabMode &&
                                        currentTab != null &&
                                        _suggestions.isEmpty)
                                      Padding(
                                        key: const ValueKey(
                                          'omnibar_page_actions_slot',
                                        ),
                                        padding: const EdgeInsets.fromLTRB(
                                          16,
                                          0,
                                          16,
                                          8,
                                        ),
                                        child: Container(
                                          height: 42,
                                          padding: const EdgeInsets.only(
                                            left: 14,
                                            right: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: palette.surfaceElevated,
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            border: Border.all(
                                              color: palette.hairline,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  UrlUtils.displayDomain(
                                                    currentTab.url,
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w500,
                                                    color: palette.inkSecondary,
                                                  ),
                                                ),
                                              ),
                                              IconButton(
                                                tooltip: 'Copy URL',
                                                visualDensity:
                                                    VisualDensity.compact,
                                                icon: Icon(
                                                  Icons.copy_rounded,
                                                  size: 17,
                                                  color: palette.inkSecondary,
                                                ),
                                                onPressed: () {
                                                  Clipboard.setData(
                                                    ClipboardData(
                                                      text: currentTab.url,
                                                    ),
                                                  );
                                                  MarvToast.show(
                                                    context,
                                                    'URL copied',
                                                    icon: Icons.check_rounded,
                                                  );
                                                  widget.onClose();
                                                },
                                              ),
                                              IconButton(
                                                tooltip: 'Share',
                                                visualDensity:
                                                    VisualDensity.compact,
                                                icon: Icon(
                                                  Icons.ios_share_rounded,
                                                  size: 17,
                                                  color: palette.inkSecondary,
                                                ),
                                                onPressed: () {
                                                  final uri = Uri.tryParse(
                                                    currentTab.url,
                                                  );
                                                  if (uri != null) {
                                                    SharePlus.instance.share(
                                                      ShareParams(uri: uri),
                                                    );
                                                  }
                                                  widget.onClose();
                                                },
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),

                                    // Bottom-up Search Suggestions (max 4, closest match sits right above search bar!)
                                    if (_suggestions.isNotEmpty)
                                      Flexible(
                                        child: Padding(
                                          key: const ValueKey(
                                            'omnibar_suggestions_slot',
                                          ),
                                          padding: const EdgeInsets.fromLTRB(
                                            14,
                                            8,
                                            14,
                                            6,
                                          ),
                                          child: Material(
                                            color: palette.surfaceElevated,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(18),
                                              side: BorderSide(
                                                color: palette.hairline,
                                              ),
                                            ),
                                            clipBehavior: Clip.antiAlias,
                                            child: ListView.separated(
                                              key: const ValueKey(
                                                'omnibar_suggestions_list',
                                              ),
                                              reverse: true,
                                              shrinkWrap: true,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                vertical: 4,
                                              ),
                                              itemCount: _suggestions.length,
                                              separatorBuilder: (_, _) =>
                                                  Divider(
                                                height: 1,
                                                indent: 44,
                                                color: palette.hairline
                                                    .withValues(alpha: 0.6),
                                              ),
                                              itemBuilder: (context, index) {
                                                final s = _suggestions[index];
                                                final icon = switch (s.kind) {
                                                  SuggestionKind.openTab =>
                                                    Icons.tab_rounded,
                                                  SuggestionKind.bookmark =>
                                                    Icons.star_rounded,
                                                  SuggestionKind.history =>
                                                    Icons.history_rounded,
                                                  SuggestionKind.bang =>
                                                    Icons.bolt_rounded,
                                                  SuggestionKind.webSearch =>
                                                    Icons.north_west_rounded,
                                                };
                                                return ListTile(
                                                  dense: true,
                                                  visualDensity:
                                                      const VisualDensity(
                                                    vertical: -1,
                                                  ),
                                                  leading: Icon(
                                                    icon,
                                                    size: 17,
                                                    color: s.kind ==
                                                                SuggestionKind
                                                                    .openTab ||
                                                            s.kind ==
                                                                SuggestionKind
                                                                    .bang
                                                        ? accent
                                                        : palette.inkMuted,
                                                  ),
                                                  title: Text(
                                                    s.title,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 14,
                                                      color: palette.inkPrimary,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                    ),
                                                  ),
                                                  subtitle: s.kind ==
                                                          SuggestionKind
                                                              .webSearch
                                                      ? null
                                                      : Text(
                                                          s.subtitle,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 11.5,
                                                            color: palette
                                                                .inkMuted,
                                                          ),
                                                        ),
                                                  onTap: () {
                                                    if (s.kind ==
                                                        SuggestionKind.bang) {
                                                      _ctrl.text = s.target;
                                                      _ctrl.selection =
                                                          TextSelection
                                                              .collapsed(
                                                        offset: s.target.length,
                                                      );
                                                      _onChanged(s.target);
                                                    } else if (s.kind ==
                                                            SuggestionKind
                                                                .openTab &&
                                                        s.tabId != null) {
                                                      ref
                                                          .read(
                                                            browserControllerProvider
                                                                .notifier,
                                                          )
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
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Slot 1 (invariant & keyed!): Bottom-docked Search Pill
                        Padding(
                          key: const ValueKey('omnibar_input_bar'),
                          padding: const EdgeInsets.fromLTRB(14, 4, 10, 12),
                          child: Row(
                            children: [
                              Expanded(
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: palette.surfaceElevated,
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(
                                      color: accent.withValues(alpha: 0.65),
                                      width: 1.2,
                                    ),
                                  ),
                                  padding: EdgeInsets.only(
                                    left: 16,
                                    right: aiAvailable ? 6 : 12,
                                  ),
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
                                            fontSize: 15,
                                            color: palette.inkPrimary,
                                          ),
                                          decoration: InputDecoration(
                                            hintText:
                                                'Search ${info.engineName} or enter URL…',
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
                                      if (_hasText)
                                        GestureDetector(
                                          onTap: () {
                                            _ctrl.clear();
                                            setState(() {
                                              _hasText = false;
                                              _suggestions = const [];
                                            });
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 8,
                                            ),
                                            child: Icon(
                                              Icons.cancel_rounded,
                                              size: 17,
                                              color: palette.inkMuted,
                                            ),
                                          ),
                                        ),
                                      if (aiAvailable)
                                        IconButton(
                                          key: const ValueKey(
                                            'omnibar_ask_marvin_btn',
                                          ),
                                          tooltip: 'Ask Marvin',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: _askMarvin,
                                          icon: const MarvPrismIcon(size: 23),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              TextButton(
                                onPressed: widget.onClose,
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  minimumSize: const Size(0, 42),
                                ),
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
