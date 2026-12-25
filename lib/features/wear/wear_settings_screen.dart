import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/providers.dart';
import '../../core/widgets/marv_toast.dart';
import 'widgets/wear_curved_chrome.dart';

/// Circular OLED Watch Settings screen:
/// - 1-tap Phone-to-Watch Reverse-QR Wi-Fi Sync (keys, bookmarks, reading list)
/// - Marvin Mode (Douglas Adams persona) toggle
/// - Reader Text Size (`S` / `M` / `L`)
/// - Marv Shield adblock toggle
/// - Clear Watch History
class WearSettingsScreen extends ConsumerStatefulWidget {
  const WearSettingsScreen({
    super.key,
    required this.onOpenSyncFromPhone,
    required this.onBack,
    this.rotaryActive = true,
  });

  final VoidCallback onOpenSyncFromPhone;
  final VoidCallback onBack;
  final bool rotaryActive;

  @override
  ConsumerState<WearSettingsScreen> createState() => _WearSettingsScreenState();
}

class _WearSettingsScreenState extends ConsumerState<WearSettingsScreen> {
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  String _sizeLabel(double scale) {
    if (scale <= 0.92) return 'Small';
    if (scale >= 1.15) return 'Large';
    return 'Medium';
  }

  double _nextTextScale(double current) {
    if (current < 0.95) return 1.0;
    if (current < 1.15) return 1.22;
    return 0.88;
  }

  @override
  Widget build(BuildContext context) {
    final wearState = ref.watch(wearBrowserControllerProvider);
    final aiState = ref.watch(aiControllerProvider);
    final palette = context.marv;
    final hInset = WearLayout.horizontalInset(context);

    return WearSwipeBackWrapper(
      onBack: widget.onBack,
      child: Stack(
        fit: StackFit.expand,
        children: [
          WearRotaryScrollable(
            controller: _scrollCtrl,
            active: widget.rotaryActive,
            child: ListView(
              controller: _scrollCtrl,
              padding: EdgeInsets.fromLTRB(
                hInset,
                WearLayout.topScrollPadding(context),
                hInset,
                WearLayout.bottomScrollPadding(context),
              ),
              children: [
                // Primary Sync with Phone QR entry
                WearMenuPill(
                  icon: Icons.qr_code_2_rounded,
                  title: 'Sync from Phone',
                  subtitle: aiState.isAiEnabled
                      ? 'Marvin connected · Resync QR'
                      : 'Transfer AI keys & bookmarks',
                  onTap: widget.onOpenSyncFromPhone,
                ),
                const SizedBox(height: 8),

                // Marvin Mode toggle
                WearMenuPill(
                  icon: Icons.sentiment_very_dissatisfied_rounded,
                  iconColor: aiState.settings.marvinMode
                      ? palette.privateAccent
                      : palette.inkMuted,
                  title: 'Marvin Mode',
                  subtitle: aiState.settings.marvinMode
                      ? 'Paranoid Android active'
                      : 'Calm assistant',
                  trailing: Switch.adaptive(
                    value: aiState.settings.marvinMode,
                    onChanged: (v) {
                      HapticFeedback.selectionClick();
                      ref.read(aiControllerProvider.notifier).updateSettings(
                            aiState.settings.copyWith(marvinMode: v),
                          );
                    },
                  ),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    ref.read(aiControllerProvider.notifier).updateSettings(
                          aiState.settings.copyWith(
                            marvinMode: !aiState.settings.marvinMode,
                          ),
                        );
                  },
                ),
                const SizedBox(height: 8),

                // Reader Text Size cycle (S -> M -> L)
                WearMenuPill(
                  icon: Icons.text_fields_rounded,
                  title: 'Text Size',
                  subtitle:
                      '${_sizeLabel(wearState.textScale)} (${(wearState.textScale * 100).round()}%)',
                  onTap: () {
                    final next = _nextTextScale(wearState.textScale);
                    ref
                        .read(wearBrowserControllerProvider.notifier)
                        .setTextScale(next);
                  },
                ),
                const SizedBox(height: 8),

                // Marv Shield adblock toggle
                WearMenuPill(
                  icon: Icons.shield_outlined,
                  iconColor: wearState.shieldEnabled
                      ? palette.shieldGreen
                      : palette.inkMuted,
                  title: 'Marv Shield',
                  subtitle: wearState.shieldEnabled
                      ? 'Blocking trackers'
                      : 'Paused',
                  trailing: Switch.adaptive(
                    value: wearState.shieldEnabled,
                    onChanged: (v) {
                      HapticFeedback.selectionClick();
                      ref
                          .read(wearBrowserControllerProvider.notifier)
                          .setShieldEnabled(v);
                    },
                  ),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    ref
                        .read(wearBrowserControllerProvider.notifier)
                        .setShieldEnabled(!wearState.shieldEnabled);
                  },
                ),
                const SizedBox(height: 8),

                // Clear watch history
                WearMenuPill(
                  icon: Icons.delete_sweep_outlined,
                  iconColor: palette.dangerRed,
                  title: 'Clear History',
                  subtitle: 'Remove watch visits & cache',
                  onTap: () async {
                    await ref
                        .read(wearBrowserControllerProvider.notifier)
                        .clearHistory();
                    if (context.mounted) {
                      MarvToast.show(
                        context,
                        'History cleared',
                        icon: Icons.check_rounded,
                      );
                    }
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  'Marv for Wear OS · Zero-WebView Engine',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 10, color: palette.inkMuted),
                ),
              ],
            ),
          ),
          const WearTopClockHeader(subtitle: 'Settings'),
        ],
      ),
    );
  }
}
