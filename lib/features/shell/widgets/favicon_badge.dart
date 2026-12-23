import 'package:material_ui/material_ui.dart';

import '../../../app/theme/marv_theme.dart';
import '../../../core/utils/url_utils.dart';

IconData spaceIconData(String iconName) {
  return switch (iconName) {
    'briefcase' => Icons.work_outline_rounded,
    'shield' => Icons.shield_outlined,
    'code' => Icons.code_rounded,
    'book' => Icons.auto_stories_outlined,
    'sparkles' => Icons.auto_awesome_outlined,
    'flame' => Icons.local_fire_department_outlined,
    'globe' => Icons.public_rounded,
    'heart' => Icons.favorite_border_rounded,
    _ => Icons.explore_outlined,
  };
}

const List<String> kSpaceIconOptions = [
  'compass',
  'briefcase',
  'code',
  'book',
  'sparkles',
  'flame',
  'globe',
  'heart',
];

const List<int> kSpaceColorOptions = [
  0xFF3E63DD, // Indigo
  0xFF0E8A78, // Calm Teal
  0xFFD97706, // Warm Amber
  0xFFC2415E, // Rose
  0xFF6D5BD0, // Iris
  0xFF2B7A9B, // Ocean Slate
  0xFF4C8C4A, // Sage
  0xFF5B616E, // Graphite
];

class FaviconBadge extends StatelessWidget {
  const FaviconBadge({
    super.key,
    required this.url,
    this.faviconUrl,
    this.size = 20,
    this.borderRadius = 6,
  });

  final String url;
  final String? faviconUrl;
  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final domain = UrlUtils.displayDomain(url);
    final letter = domain.isNotEmpty ? domain[0].toUpperCase() : 'M';
    final effectiveFav = (faviconUrl != null && faviconUrl!.isNotEmpty)
        ? faviconUrl!
        : UrlUtils.fallbackFaviconUrl(url);

    if (effectiveFav.isEmpty || url.isEmpty) {
      return _fallback(palette, letter);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Image.network(
        effectiveFav,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallback(palette, letter),
      ),
    );
  }

  Widget _fallback(MarvPalette palette, String letter) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: palette.hairline.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Text(
        letter,
        style: TextStyle(
          fontSize: size * 0.56,
          fontWeight: FontWeight.w600,
          color: palette.inkSecondary,
        ),
      ),
    );
  }
}
