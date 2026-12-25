import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import 'wear_browser_controller.dart';
import 'widgets/wear_curved_chrome.dart';

/// Crown-scrollable circular Watch Tabs Deck:
/// Thick-bordered mini Marv windows, swipe-left to close, closing the last
/// tab pops straight back to Home, plus an edge-hugging `+ New` bottom pill.
class WearTabsScreen extends ConsumerStatefulWidget {
  const WearTabsScreen({
    super.key,
    required this.onSelectTab,
    required this.onNewTabInput,
    required this.onBackToHome,
    this.rotaryActive = true,
  });

  final void Function(String tabId) onSelectTab;
  final void Function(String input) onNewTabInput;
  final VoidCallback onBackToHome;
  final bool rotaryActive;

  @override
  ConsumerState<WearTabsScreen> createState() => _WearTabsScreenState();
}

class _WearTabsScreenState extends ConsumerState<WearTabsScreen> {
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _promptNewTab() async {
    final bridge = ref.read(wearBridgeProvider);
    final spoken = await bridge.startVoiceInput(prompt: 'New tab search or URL');
    if (!mounted) return;
    if (spoken != null && spoken.isNotEmpty) {
      widget.onNewTabInput(spoken);
      return;
    }
    final typed = await showWearTextInputDialog(
      context,
      title: 'New Tab',
      hint: 'Search or URL…',
      keyboardType: TextInputType.url,
    );
    if (mounted && typed != null && typed.isNotEmpty) {
      widget.onNewTabInput(typed);
    }
  }

  void _closeTab(String tabId) {
    HapticFeedback.lightImpact();
    final ctrl = ref.read(wearBrowserControllerProvider.notifier);
    ctrl.closeTab(tabId);
    if (ref.read(wearBrowserControllerProvider).tabs.isEmpty) {
      widget.onBackToHome();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(wearBrowserControllerProvider);
    final palette = context.marv;
    final hInset = WearLayout.horizontalInset(context);

    return WearSwipeBackWrapper(
      onBack: widget.onBackToHome,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (state.tabs.isEmpty)
            Center(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: hInset + 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.layers_clear_rounded,
                      size: 32,
                      color: palette.inkMuted,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'No open tabs',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: palette.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Tap + New below to start browsing.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: palette.inkMuted,
                      ),
                    ),
                  ],
                ),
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
                  WearLayout.bottomScrollPadding(context) + 18,
                ),
                itemCount: state.tabs.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final tab = state.tabs[state.tabs.length - 1 - index];
                  final isActive = tab.id == state.activeTabId;
                  return _WearWindowCard(
                    tab: tab,
                    isActive: isActive,
                    onTap: () => widget.onSelectTab(tab.id),
                    onClose: () => _closeTab(tab.id),
                  );
                },
              ),
            ),
          WearTopClockHeader(
            subtitle: state.tabs.isEmpty ? 'Tabs' : 'Tabs (${state.tabs.length})',
          ),
          WearEdgeButton(
            icon: Icons.add_rounded,
            label: 'New',
            onTap: _promptNewTab,
          ),
        ],
      ),
    );
  }
}

class _WearWindowCard extends StatelessWidget {
  const _WearWindowCard({
    required this.tab,
    required this.isActive,
    required this.onTap,
    required this.onClose,
  });

  final WearTab tab;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final domain = tab.document?.domain ?? UrlUtils.displayDomain(tab.url);

    return Dismissible(
      key: ValueKey('wear_tab_${tab.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onClose(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        decoration: BoxDecoration(
          color: palette.dangerRed.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Icon(Icons.close_rounded, color: palette.dangerRed, size: 18),
      ),
      child: Material(
        color: palette.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: isActive ? palette.accent : palette.hairline,
            width: isActive ? 2.2 : 1.4,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 6, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        tab.title.isNotEmpty ? tab.title : domain,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: palette.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tab.isLoading ? 'Loading…' : domain,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: isActive ? palette.accent : palette.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: ValueKey('wear_close_tab_${tab.id}'),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: palette.inkMuted,
                  ),
                  onPressed: onClose,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
