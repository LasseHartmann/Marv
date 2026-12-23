import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../engine/viewport_metrics.dart';

/// Pure-Dart Set-of-Mark (SoM) screenshot annotator.
/// Draws crisp numbered bounding boxes (`1`, `2`, `3`...) onto a scaled copy of
/// the captured viewport screenshot without touching the website's live DOM.
class SetOfMarkAnnotator {
  static Future<({Uint8List bytes, String mimeType})> annotate({
    required Uint8List rawScreenshot,
    required List<InteractiveElementNode> elements,
    required ViewportMetrics? metrics,
    double maxWidth = 900,
  }) async {
    try {
      final codec = await ui.instantiateImageCodec(rawScreenshot);
      final frame = await codec.getNextFrame();
      final srcImage = frame.image;

      final srcW = srcImage.width.toDouble();
      final srcH = srcImage.height.toDouble();
      final scale = srcW > maxWidth ? (maxWidth / srcW) : 1.0;
      final outW = (srcW * scale).round().clamp(1, 2048);
      final outH = (srcH * scale).round().clamp(1, 4096);

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
      );

      // Draw resized screenshot
      canvas.drawImageRect(
        srcImage,
        Rect.fromLTWH(0, 0, srcW, srcH),
        Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        Paint()..filterQuality = FilterQuality.medium,
      );

      // Compute CSS -> output canvas scaling accurately even if OS screenshot DPR differs
      final cssW = (metrics != null && metrics.cssWidth > 0)
          ? metrics.cssWidth
          : (srcW / (metrics?.devicePixelRatio ?? 1.0));
      final cssH = (metrics != null && metrics.cssHeight > 0)
          ? metrics.cssHeight
          : (srcH / (metrics?.devicePixelRatio ?? 1.0));
      final scaleX = cssW > 0 ? (outW / cssW) : scale;
      final scaleY = cssH > 0 ? (outH / cssH) : scale;

      final boxPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = const Color(0xCC4F6BFF);

      final sensitiveBoxPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..color = const Color(0xCCD14343);

      final badgeBgPaint = Paint()
        ..style = PaintingStyle.fill
        ..color = const Color(0xEE1F2937);

      final sensitiveBadgePaint = Paint()
        ..style = PaintingStyle.fill
        ..color = const Color(0xEEB91C1C);

      for (final el in elements.take(75)) {
        final left = (el.cssRect.x * scaleX).clamp(0.0, outW - 2.0);
        final top = (el.cssRect.y * scaleY).clamp(0.0, outH - 2.0);
        final width = (el.cssRect.width * scaleX).clamp(4.0, outW - left);
        final height = (el.cssRect.height * scaleY).clamp(4.0, outH - top);

        final rect = Rect.fromLTWH(left, top, width, height);
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(4)),
          el.isSensitive ? sensitiveBoxPaint : boxPaint,
        );

        // Draw crisp numbered pill at top-left corner of element
        final tp = TextPainter(
          text: TextSpan(
            text: '${el.id}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              height: 1.0,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();

        final badgeW = tp.width + 7;
        final badgeH = tp.height + 5;
        final bx = left.clamp(0.0, (outW - badgeW).clamp(0.0, outW.toDouble()));
        final by = (top - badgeH * 0.4)
            .clamp(0.0, (outH - badgeH).clamp(0.0, outH.toDouble()));

        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(bx, by, badgeW, badgeH),
            const Radius.circular(4),
          ),
          el.isSensitive ? sensitiveBadgePaint : badgeBgPaint,
        );
        tp.paint(canvas, Offset(bx + 3.5, by + 2.5));
      }

      final picture = recorder.endRecording();
      final outImage = await picture.toImage(outW, outH);
      final byteData =
          await outImage.toByteData(format: ui.ImageByteFormat.png);
      srcImage.dispose();
      outImage.dispose();

      if (byteData != null) {
        return (
          bytes: byteData.buffer.asUint8List(),
          mimeType: 'image/png',
        );
      }
    } catch (_) {}

    return (bytes: rawScreenshot, mimeType: 'image/jpeg');
  }
}
