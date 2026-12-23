import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import '../../core/widgets/marv_toast.dart';

/// Site Info, Marv Shield per-site Adblock toggle, Zoom & Desktop Mode sheet.
class SiteInfoSheet extends ConsumerWidget {
  const SiteInfoSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(browserControllerProvider);
    final ctrl = ref.read(browserControllerProvider.notifier);
    final palette = context.marv;
    final tab = state.focusedTab;

    if (tab == null || tab.isBlank) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'Open a page to inspect site privacy and controls.',
          style: TextStyle(color: palette.inkMuted),
        ),
      );
    }

    final host = UrlUtils.extractHost(tab.url);
    final shieldOn = state.isShieldEnabledForHost(host);
    final zoomPct = (tab.zoomScale * 100).round();
    final bookmarked = ctrl.isBookmarked(tab.url);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: palette.hairline,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),

            // Site header + SSL badge
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: (tab.isSecure
                            ? palette.shieldGreen
                            : palette.dangerRed)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    tab.isSecure
                        ? Icons.lock_outline_rounded
                        : Icons.lock_open_rounded,
                    size: 20,
                    color: tab.isSecure
                        ? palette.shieldGreen
                        : palette.dangerRed,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        UrlUtils.displayDomain(tab.url),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: palette.inkPrimary,
                        ),
                      ),
                      Text(
                        tab.isSecure
                            ? 'Connection is encrypted (HTTPS)'
                            : 'Unencrypted connection (HTTP)',
                        style: TextStyle(
                          fontSize: 12.5,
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
                    Clipboard.setData(ClipboardData(text: tab.url));
                    Navigator.pop(context);
                    MarvToast.show(context, 'Link copied', icon: Icons.check_rounded);
                  },
                ),
              ],
            ),

            const SizedBox(height: 18),

            // Marv Shield (Ad & Tracker Blocker) Card
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: palette.surfaceElevated,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: palette.hairline),
              ),
              child: Row(
                children: [
                  Icon(
                    shieldOn
                        ? Icons.verified_user_rounded
                        : Icons.shield_outlined,
                    color: shieldOn ? palette.shieldGreen : palette.inkMuted,
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Marv Shield',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: palette.inkPrimary,
                          ),
                        ),
                        Text(
                          shieldOn
                              ? '${tab.blockedCount} ads & trackers blocked on this page'
                              : 'Shield paused for $host',
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    value: shieldOn,
                    onChanged: state.appSettings.adblockGlobalEnabled
                        ? (_) => ctrl.toggleSiteShield(host)
                        : null,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // Text Zoom Control
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: palette.surfaceElevated,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: palette.hairline),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.text_fields_rounded,
                    size: 20,
                    color: palette.inkSecondary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Page Zoom',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        color: palette.inkPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline_rounded),
                    onPressed: tab.zoomScale > 0.5
                        ? () => ctrl.setPageZoom(tab.zoomScale - 0.1)
                        : null,
                  ),
                  GestureDetector(
                    onTap: () => ctrl.setPageZoom(1.0),
                    child: SizedBox(
                      width: 48,
                      child: Text(
                        '$zoomPct%',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: palette.inkPrimary,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline_rounded),
                    onPressed: tab.zoomScale < 2.0
                        ? () => ctrl.setPageZoom(tab.zoomScale + 0.1)
                        : null,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // Quick Action Chips
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _ToolChip(
                  icon: tab.isDesktopMode
                      ? Icons.smartphone_rounded
                      : Icons.desktop_mac_outlined,
                  label: tab.isDesktopMode ? 'Mobile Site' : 'Desktop Site',
                  active: tab.isDesktopMode,
                  onTap: () {
                    ctrl.toggleDesktopMode();
                    Navigator.pop(context);
                  },
                ),
                _ToolChip(
                  icon: Icons.find_in_page_outlined,
                  label: 'Find in Page',
                  onTap: () {
                    Navigator.pop(context);
                    ctrl.openFindInPage();
                  },
                ),
                _ToolChip(
                  icon: bookmarked
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  label: bookmarked ? 'Bookmarked' : 'Bookmark',
                  active: bookmarked,
                  onTap: () => ctrl.toggleBookmarkForFocusedTab(),
                ),
                _ToolChip(
                  icon: Icons.push_pin_outlined,
                  label: 'Pin Favorite',
                  onTap: () async {
                    await ctrl.toggleBookmarkForFocusedTab(asFavorite: true);
                    if (context.mounted) {
                      Navigator.pop(context);
                      MarvToast.show(
                        context,
                        'Pinned to Favorites',
                        icon: Icons.star_rounded,
                      );
                    }
                  },
                ),
                _ToolChip(
                  icon: Icons.chrome_reader_mode_outlined,
                  label: 'Reading List',
                  onTap: () async {
                    await ctrl.saveFocusedTabToReadingList();
                    if (context.mounted) {
                      Navigator.pop(context);
                      MarvToast.show(
                        context,
                        'Saved to Reading List',
                        icon: Icons.bookmark_added_rounded,
                      );
                    }
                  },
                ),
                _ToolChip(
                  icon: Icons.ios_share_rounded,
                  label: 'Share',
                  onTap: () {
                    Navigator.pop(context);
                    final uri = Uri.tryParse(tab.url);
                    if (uri != null) {
                      SharePlus.instance.share(ShareParams(uri: uri));
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolChip extends StatelessWidget {
  const _ToolChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return Material(
      color: active
          ? palette.accent.withValues(alpha: 0.14)
          : palette.surfaceElevated,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: active
                  ? palette.accent.withValues(alpha: 0.45)
                  : palette.hairline,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 17,
                color: active ? palette.accent : palette.inkSecondary,
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: active ? palette.accent : palette.inkPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
