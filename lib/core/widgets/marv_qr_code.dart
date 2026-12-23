import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

/// Pure-Dart, razor-sharp QR code widget built on `package:qr` with a generous
/// white quiet zone so phone cameras lock on instantaneously in light or dark mode.
class MarvQrCode extends StatelessWidget {
  const MarvQrCode({
    super.key,
    required this.data,
    this.size = 240,
    this.errorCorrectLevel = QrErrorCorrectLevel.medium,
    this.foregroundColor = const Color(0xFF0E121B),
    this.backgroundColor = Colors.white,
  });

  final String data;
  final double size;
  final QrErrorCorrectLevel errorCorrectLevel;
  final Color foregroundColor;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    final qrCode = QrCode(
      payload: QrPayload.fromString(data),
      errorCorrectLevel: errorCorrectLevel,
    );
    final qrImage = QrImage(qrCode);

    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _QrPainter(
          qrImage: qrImage,
          foregroundColor: foregroundColor,
        ),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  const _QrPainter({
    required this.qrImage,
    required this.foregroundColor,
  });

  final QrImage qrImage;
  final Color foregroundColor;

  @override
  void paint(Canvas canvas, Size size) {
    final modules = qrImage.moduleCount;
    if (modules <= 0) return;

    final cell = size.shortestSide / modules;
    final dx = (size.width - cell * modules) / 2;
    final dy = (size.height - cell * modules) / 2;

    final paint = Paint()
      ..color = foregroundColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = false;

    for (var row = 0; row < modules; row++) {
      for (var col = 0; col < modules; col++) {
        if (qrImage.isDark(row, col)) {
          canvas.drawRect(
            Rect.fromLTWH(
              dx + col * cell,
              dy + row * cell,
              cell + 0.35,
              cell + 0.35,
            ),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) =>
      oldDelegate.qrImage != qrImage ||
      oldDelegate.foregroundColor != foregroundColor;
}
