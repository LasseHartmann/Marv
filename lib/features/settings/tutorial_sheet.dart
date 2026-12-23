import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ai/ui/marv_prism_icon.dart';
import '../../app/theme/marv_theme.dart';
import '../../core/providers.dart';
import '../../core/widgets/marv_sheet_drag_header.dart';

/// Clean, scannable Gestures & Shortcuts Tutorial accessible from Settings.
/// Documents browser gestures, Marvin `@` / `/` shortcuts, Search `!bangs`,
/// and zero-tabs interactive logo physics.
class TutorialSheet extends ConsumerStatefulWidget {
  const TutorialSheet({super.key});

  @override
  ConsumerState<TutorialSheet> createState() => _TutorialSheetState();
}

class _TutorialSheetState extends ConsumerState<TutorialSheet> {
  final DraggableScrollableController _sheetCtrl =
      DraggableScrollableController();

  @override
  void dispose() {
    _sheetCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final engines = ref.watch(
      browserControllerProvider.select((s) => s.searchEngines),
    );
    final skills = ref.watch(
      aiControllerProvider.select((a) => a.skills),
    );

    return DraggableScrollableSheet(
      controller: _sheetCtrl,
      initialChildSize: 0.88,
      minChildSize: 0.5,
      maxChildSize: 0.96,
      expand: false,
      builder: (context, scrollCtrl) {
        return Container(
          decoration: BoxDecoration(
            color: palette.canvas,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              MarvSheetDragHandle(
                controller: _sheetCtrl,
                minSize: 0.5,
                maxSize: 0.96,
                snapSizes: const [0.5, 0.88, 0.96],
                onDismiss: () => Navigator.of(context).pop(),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 12, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Gestures & Shortcuts',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: palette.inkPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
                  children: [
                    const _GuideHeader('Browser Gestures'),
                    const _GuideCard(
                      items: [
                        _GuideRow(
                          badge: 'Pull ↑',
                          title: 'Open Window Deck',
                          detail: 'Pull the expanded URL bar upward',
                        ),
                        _GuideRow(
                          badge: 'Swipe ↔',
                          title: 'Switch Tabs',
                          detail: 'Slide the bottom URL bar left or right',
                        ),
                        _GuideRow(
                          badge: 'Pull ↓',
                          title: 'Tuck URL Bar',
                          detail: 'Pull downward to shrink into a slim strip',
                        ),
                        _GuideRow(
                          badge: 'Edges',
                          title: 'Back & Forward',
                          detail: 'Swipe inward from the left or right edge',
                        ),
                        _GuideRow(
                          badge: 'Fling ↑',
                          title: 'Close Window',
                          detail: 'Swipe up on the active card in Window Deck',
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    const _GuideHeader('Marvin AI Shortcuts'),
                    _GuideCard(
                      items: [
                        const _GuideRow(
                          badgeWidget: MarvPrismIcon(size: 18),
                          title: 'Ask from Search Bar',
                          detail:
                              'Tap the prism on the right inside the search or URL bar',
                        ),
                        const _GuideRow(
                          badge: '@tab',
                          title: 'Reference Open Tabs',
                          detail:
                              'Type @ in Marvin chat to attach a tab or @All Tabs',
                        ),
                        const _GuideRow(
                          badge: '/skill',
                          title: 'Run Slash Skills',
                          detail: 'Type / in Marvin chat to trigger a skill',
                        ),
                        for (final skill in skills)
                          _GuideRow(
                            badge: '/${skill.slug}',
                            title: skill.name,
                            detail: skill.description,
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    const _GuideHeader('Search !Bangs'),
                    _GuideCard(
                      items: [
                        for (final eng in engines)
                          _GuideRow(
                            badge: '!${eng.bang}',
                            title: eng.name,
                            detail: 'Type "!${eng.bang} query" in the search bar',
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    const _GuideHeader('Zero-Tabs Logo'),
                    const _GuideCard(
                      items: [
                        _GuideRow(
                          badge: 'Flick',
                          title: 'Physics Spin',
                          detail:
                              'Flick off-center or orbit to spin; auto-straightens',
                        ),
                        _GuideRow(
                          badge: 'Tap ×2',
                          title: 'Bounce & 3D Flip',
                          detail: 'Tap to poke/bounce, double-tap to flip',
                        ),
                        _GuideRow(
                          badge: 'Hold',
                          title: 'Charge & Pop',
                          detail: 'Press and hold, then release to burst',
                        ),
                        _GuideRow(
                          badge: 'Pinch',
                          title: 'Stretch & Twist',
                          detail: 'Use two fingers to stretch, squish, or spin',
                        ),
                      ],
                    ),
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

class _GuideHeader extends StatelessWidget {
  const _GuideHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 6, bottom: 8),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.8,
          color: context.marv.inkMuted,
        ),
      ),
    );
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard({required this.items});
  final List<_GuideRow> items;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return Material(
      color: palette.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: palette.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 16, color: palette.hairline),
            items[i],
          ],
        ],
      ),
    );
  }
}

class _GuideRow extends StatelessWidget {
  const _GuideRow({
    this.badge,
    this.badgeWidget,
    required this.title,
    required this.detail,
  });

  final String? badge;
  final Widget? badgeWidget;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Container(
            constraints: const BoxConstraints(minWidth: 64),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: palette.accent.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(8),
            ),
            child: badgeWidget ??
                Text(
                  badge ?? '',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: palette.accent,
                  ),
                ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: palette.inkPrimary,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 12,
                    color: palette.inkMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
