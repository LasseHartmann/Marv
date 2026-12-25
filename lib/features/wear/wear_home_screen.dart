import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ai/ui/marv_prism_icon.dart';
import '../../app/theme/marv_theme.dart';
import '../../core/providers.dart';
import 'widgets/wear_curved_chrome.dart';

/// Voice-first pure `#000000` OLED launch screen for Pixel Watch 5 (Wear OS 7.1).
/// - Mini interactive spinning Marv logo (touch flick, tap, or rotary crown)
/// - Giant 1-tap Voice Search pill + compact Keyboard & Marvin Prism buttons
/// - Crown-scrollable library rows (Open Tabs, Reading List, Bookmarks, Settings)
class WearHomeScreen extends ConsumerStatefulWidget {
  const WearHomeScreen({
    super.key,
    required this.onSearchSubmitted,
    required this.onOpenTabs,
    required this.onOpenReadingList,
    required this.onOpenBookmarks,
    required this.onOpenMarvin,
    required this.onOpenSettings,
    this.rotaryActive = true,
  });

  final void Function(String input) onSearchSubmitted;
  final VoidCallback onOpenTabs;
  final VoidCallback onOpenReadingList;
  final VoidCallback onOpenBookmarks;
  final VoidCallback onOpenMarvin;
  final VoidCallback onOpenSettings;
  final bool rotaryActive;

  @override
  ConsumerState<WearHomeScreen> createState() => _WearHomeScreenState();
}

class _WearHomeScreenState extends ConsumerState<WearHomeScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  final ValueNotifier<double> _logoImpulse = ValueNotifier<double>(0);
  bool _listeningVoice = false;

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _logoImpulse.dispose();
    super.dispose();
  }

  Future<void> _startVoiceSearch() async {
    if (_listeningVoice) return;
    HapticFeedback.lightImpact();
    setState(() => _listeningVoice = true);
    final bridge = ref.read(wearBridgeProvider);
    final spoken = await bridge.startVoiceInput(prompt: 'Search or say URL');
    if (!mounted) return;
    setState(() => _listeningVoice = false);

    if (spoken != null && spoken.isNotEmpty) {
      widget.onSearchSubmitted(spoken);
    } else {
      // Smooth fallback to watch keyboard if voice wasn't available or cancelled
      await _openKeyboardInput();
    }
  }

  Future<void> _openKeyboardInput() async {
    final typed = await showWearTextInputDialog(
      context,
      title: 'Search or URL',
      hint: 'wikipedia.org or query…',
      keyboardType: TextInputType.url,
    );
    if (mounted && typed != null && typed.isNotEmpty) {
      widget.onSearchSubmitted(typed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wearState = ref.watch(wearBrowserControllerProvider);
    final aiEnabled = ref.watch(
      aiControllerProvider.select((a) => a.isAiEnabled),
    );
    final palette = context.marv;
    final hInset = WearLayout.horizontalInset(context);

    final bookmarkCount =
        wearState.bookmarks.where((b) => !b.isFolder).length;
    final readingCount = wearState.readingList.length;
    final tabCount = wearState.tabs.length;

    return Stack(
      fit: StackFit.expand,
      children: [
        WearRotaryScrollable(
          controller: _scrollCtrl,
          active: widget.rotaryActive,
          onCrownAtTop: (delta) {
            _logoImpulse.value = delta * -0.35;
          },
          child: ListView(
            controller: _scrollCtrl,
            padding: EdgeInsets.fromLTRB(
              hInset,
              WearLayout.topScrollPadding(context) - 4,
              hInset,
              WearLayout.bottomScrollPadding(context),
            ),
            children: [
              // Interactive spinning Marv logo
              Center(
                child: WearMiniSpinLogo(
                  size: 46,
                  impulseNotifier: _logoImpulse,
                ),
              ),
              const SizedBox(height: 12),

              // Primary Voice Search pill
              Material(
                color: palette.accent,
                borderRadius: BorderRadius.circular(999),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const ValueKey('wear_voice_search_btn'),
                  onTap: _startVoiceSearch,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _listeningVoice
                              ? Icons.graphic_eq_rounded
                              : Icons.mic_rounded,
                          size: 16,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            _listeningVoice ? 'Listening…' : 'Voice Search',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),

              // Secondary quick actions row: Keyboard + Marvin AI Prism
              Row(
                children: [
                  Expanded(
                    child: Material(
                      color: palette.surfaceElevated,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                        side: BorderSide(color: palette.hairline),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const ValueKey('wear_keyboard_search_btn'),
                        onTap: _openKeyboardInput,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.keyboard_rounded,
                                size: 15,
                                color: palette.inkPrimary,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  'Type',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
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
                  const SizedBox(width: 8),
                  Expanded(
                    child: Material(
                      color: palette.surfaceElevated,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                        side: BorderSide(
                          color: aiEnabled
                              ? const Color(0xFF7D6CFF).withValues(alpha: 0.65)
                              : palette.hairline,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const ValueKey('wear_marvin_home_btn'),
                        onTap: widget.onOpenMarvin,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              MarvPrismIcon(size: 14, muted: !aiEnabled),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  'Marvin',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: aiEnabled
                                        ? palette.inkPrimary
                                        : palette.inkMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),

              // Open Tabs row
              WearMenuPill(
                icon: Icons.layers_rounded,
                title: 'Tabs',
                subtitle: tabCount == 0
                    ? 'No open tabs'
                    : wearState.activeTab?.title ?? '$tabCount open',
                trailing: tabCount > 0
                    ? Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: palette.accent.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$tabCount',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: palette.accent,
                          ),
                        ),
                      )
                    : null,
                onTap: widget.onOpenTabs,
              ),
              const SizedBox(height: 7),

              // Offline Reading List row
              WearMenuPill(
                icon: Icons.chrome_reader_mode_outlined,
                title: 'Reading List',
                subtitle: readingCount == 0
                    ? 'Save pages offline'
                    : '$readingCount saved',
                onTap: widget.onOpenReadingList,
              ),
              const SizedBox(height: 7),

              // Bookmarks row
              WearMenuPill(
                icon: Icons.bookmark_outline_rounded,
                title: 'Bookmarks',
                subtitle: '$bookmarkCount sites',
                onTap: widget.onOpenBookmarks,
              ),
              const SizedBox(height: 7),

              // Settings & Phone Sync row
              WearMenuPill(
                icon: Icons.tune_rounded,
                title: 'Settings & Sync',
                subtitle: 'Phone QR · Shield · Text',
                onTap: widget.onOpenSettings,
              ),
            ],
          ),
        ),

        // Subtle curved top clock header
        const WearTopClockHeader(),
      ],
    );
  }
}
