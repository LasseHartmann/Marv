import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Bespoke abstract 2D violety/slightly-bluey fractured prism octagon for Marvin AI.
/// Built from asymmetric staggered prism shards with uneven transparent gaps
/// inside an octagonal silhouette — pure vector [CustomPainter] for razor-sharp
/// edges at every DPI from 18px URL bar buttons up to 48px emblems.
class MarvPrismIcon extends StatelessWidget {
  const MarvPrismIcon({
    super.key,
    this.size = 22.0,
    this.muted = false,
  });

  final double size;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final child = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _AbstractPrismOctagonPainter(muted: muted),
      ),
    );
    if (!muted) return child;
    return Opacity(opacity: 0.45, child: child);
  }
}

class _PrismShard {
  const _PrismShard(this.color, this.mutedColor, this.points);

  final Color color;
  final Color mutedColor;
  final List<Offset> points;
}

class _AbstractPrismOctagonPainter extends CustomPainter {
  const _AbstractPrismOctagonPainter({required this.muted});

  final bool muted;

  /// Precomputed normalized `[-1..1]` asymmetric prism shards forming an
  /// abstract violety / slightly-bluey octagon with uneven transparent gaps.
  static const List<_PrismShard> _shards = [
    // Top violet-amethyst wedge
    _PrismShard(
      Color(0xFF9C6CFF),
      Color(0xFFA4A8B6),
      [
        Offset(-0.2907, -0.4613),
        Offset(-0.4143, -0.8923),
        Offset(-0.3827, -0.9239),
        Offset(0.3460, -0.9239),
      ],
    ),
    // Upper-right vivid electric violet slab
    _PrismShard(
      Color(0xFF5F3AE8),
      Color(0xFF7B8090),
      [
        Offset(0.4496, -0.8570),
        Offset(0.9239, -0.3827),
        Offset(0.9239, -0.2902),
        Offset(-0.1097, 0.1700),
        Offset(-0.2570, -0.3436),
      ],
    ),
    // Tiny top-left slightly-bluey periwinkle shard
    _PrismShard(
      Color(0xFF708AFF),
      Color(0xFF959AA8),
      [
        Offset(-0.6869, -0.6196),
        Offset(-0.4830, -0.8236),
        Offset(-0.4043, -0.5492),
      ],
    ),
    // Left luminous pale lavender-violet mass
    _PrismShard(
      Color(0xFFC6A6FF),
      Color(0xFFB7BBC6),
      [
        Offset(-0.1881, 0.2049),
        Offset(-0.8202, 0.4864),
        Offset(-0.9239, 0.3827),
        Offset(-0.9239, -0.3827),
        Offset(-0.7406, -0.5660),
        Offset(-0.3836, -0.4770),
      ],
    ),
    // Bottom-left deep indigo-blue chip
    _PrismShard(
      Color(0xFF4E46E0),
      Color(0xFF6F7484),
      [
        Offset(-0.5426, 0.7640),
        Offset(-0.7142, 0.5924),
        Offset(-0.2455, 0.3837),
      ],
    ),
    // Bottom dual-faceted purple/violet prism (left fold)
    _PrismShard(
      Color(0xFF662AD6),
      Color(0xFF777C8C),
      [
        Offset(0.0368, 0.9239),
        Offset(-0.3827, 0.9239),
        Offset(-0.4892, 0.8174),
        Offset(-0.0996, 0.3188),
        Offset(-0.0513, 0.2973),
      ],
    ),
    // Bottom dual-faceted purple/violet prism (right fold — seamless crease)
    _PrismShard(
      Color(0xFF8442F4),
      Color(0xFF8A8F9E),
      [
        Offset(0.4224, 0.8842),
        Offset(0.3827, 0.9239),
        Offset(0.0368, 0.9239),
        Offset(-0.0513, 0.2973),
        Offset(0.0794, 0.2391),
      ],
    ),
    // Lower-right slightly-bluey cool prism wedge
    _PrismShard(
      Color(0xFF6898FF),
      Color(0xFF9EA4B2),
      [
        Offset(0.9239, -0.1369),
        Offset(0.9239, 0.3827),
        Offset(0.4926, 0.8139),
        Offset(0.1664, 0.2004),
      ],
    ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = math.min(cx, cy) * 0.98;

    final paint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    for (final shard in _shards) {
      paint.color = muted ? shard.mutedColor : shard.color;
      final path = Path();
      for (var i = 0; i < shard.points.length; i++) {
        final p = shard.points[i];
        final x = cx + p.dx * r;
        final y = cy + p.dy * r;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      path.close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _AbstractPrismOctagonPainter oldDelegate) =>
      oldDelegate.muted != muted;
}
