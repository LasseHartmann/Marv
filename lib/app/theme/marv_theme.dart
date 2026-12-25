import 'package:material_ui/material_ui.dart';

/// Dia Calm Craft visual design tokens and adaptive page-color tinting.
class MarvMotion {
  static const Duration tintTransition = Duration(milliseconds: 280);
  static const Duration chromeCollapse = Duration(milliseconds: 220);
  static const Duration panelSlide = Duration(milliseconds: 260);
  static const Curve calmCurve = Curves.easeOutCubic;
  static const SpringDescription crispSpring = SpringDescription(
    mass: 1.0,
    stiffness: 340.0,
    damping: 30.0,
  );
}

class MarvPalette extends ThemeExtension<MarvPalette> {
  const MarvPalette({
    required this.canvas,
    required this.surface,
    required this.surfaceElevated,
    required this.pillGlass,
    required this.hairline,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.inkMuted,
    required this.accent,
    required this.privateAccent,
    required this.shieldGreen,
    required this.dangerRed,
    required this.isDark,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceElevated;
  final Color pillGlass;
  final Color hairline;
  final Color inkPrimary;
  final Color inkSecondary;
  final Color inkMuted;
  final Color accent;
  final Color privateAccent;
  final Color shieldGreen;
  final Color dangerRed;
  final bool isDark;

  static const MarvPalette light = MarvPalette(
    canvas: Color(0xFFF6F5F1),
    surface: Color(0xFFFCFBF8),
    surfaceElevated: Color(0xFFFFFFFF),
    pillGlass: Color(0xE8FFFFFF),
    hairline: Color(0xFFE5E1D8),
    inkPrimary: Color(0xFF171614),
    inkSecondary: Color(0xFF4D4A44),
    inkMuted: Color(0xFF837E75),
    accent: Color(0xFF3E63DD),
    privateAccent: Color(0xFF7C66DC),
    shieldGreen: Color(0xFF288B59),
    dangerRed: Color(0xFFD14343),
    isDark: false,
  );

  static const MarvPalette dark = MarvPalette(
    canvas: Color(0xFF121316),
    surface: Color(0xFF1A1C21),
    surfaceElevated: Color(0xFF22252C),
    pillGlass: Color(0xDC1E2128),
    hairline: Color(0xFF2D313B),
    inkPrimary: Color(0xFFF3F2EE),
    inkSecondary: Color(0xFFB7B9C2),
    inkMuted: Color(0xFF7A7E8A),
    accent: Color(0xFF6B8BFF),
    privateAccent: Color(0xFF9F8CFF),
    shieldGreen: Color(0xFF46B97E),
    dangerRed: Color(0xFFF16A6A),
    isDark: true,
  );

  /// True `#000000` OLED Wear OS palette for Pixel Watch 5 (Actua 360 display).
  static const MarvPalette wearOled = MarvPalette(
    canvas: Color(0xFF000000),
    surface: Color(0xFF111319),
    surfaceElevated: Color(0xFF1B1E28),
    pillGlass: Color(0xE6141720),
    hairline: Color(0xFF2A2F3D),
    inkPrimary: Color(0xFFF6F7FB),
    inkSecondary: Color(0xFFC2C6D4),
    inkMuted: Color(0xFF83899B),
    accent: Color(0xFF849BFF),
    privateAccent: Color(0xFFA78BFF),
    shieldGreen: Color(0xFF49C988),
    dangerRed: Color(0xFFFF7272),
    isDark: true,
  );

  /// Dia signature fluid tinting: gently blends an extracted page theme color
  /// into the chrome/pill surface while preserving crisp contrast and calmness.
  Color tintedChrome(Color? pageColor, {Color? fallbackAccent, double strength = 0.16}) {
    final source = pageColor ?? fallbackAccent;
    if (source == null) {
      return surfaceElevated.withValues(alpha: isDark ? 0.96 : 0.97);
    }
    final blended = Color.lerp(surfaceElevated, source, strength) ?? surfaceElevated;
    return blended.withValues(alpha: isDark ? 0.96 : 0.97);
  }

  /// Subtle canvas wash for the active tab capsule (iPad) or top safe-area tint.
  Color tintedFrame(Color? pageColor, {Color? fallbackAccent, double strength = 0.12}) {
    final source = pageColor ?? fallbackAccent;
    if (source == null) return canvas;
    return Color.lerp(canvas, source, strength) ?? canvas;
  }

  /// Guarantees legible foreground ink over any dynamically tinted surface.
  Color readableInkOn(Color background) {
    return background.computeLuminance() > 0.45
        ? const Color(0xFF171614)
        : const Color(0xFFF3F2EE);
  }

  @override
  MarvPalette copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceElevated,
    Color? pillGlass,
    Color? hairline,
    Color? inkPrimary,
    Color? inkSecondary,
    Color? inkMuted,
    Color? accent,
    Color? privateAccent,
    Color? shieldGreen,
    Color? dangerRed,
    bool? isDark,
  }) {
    return MarvPalette(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      pillGlass: pillGlass ?? this.pillGlass,
      hairline: hairline ?? this.hairline,
      inkPrimary: inkPrimary ?? this.inkPrimary,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      inkMuted: inkMuted ?? this.inkMuted,
      accent: accent ?? this.accent,
      privateAccent: privateAccent ?? this.privateAccent,
      shieldGreen: shieldGreen ?? this.shieldGreen,
      dangerRed: dangerRed ?? this.dangerRed,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  MarvPalette lerp(ThemeExtension<MarvPalette>? other, double t) {
    if (other is! MarvPalette) return this;
    return MarvPalette(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      pillGlass: Color.lerp(pillGlass, other.pillGlass, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      inkPrimary: Color.lerp(inkPrimary, other.inkPrimary, t)!,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      privateAccent: Color.lerp(privateAccent, other.privateAccent, t)!,
      shieldGreen: Color.lerp(shieldGreen, other.shieldGreen, t)!,
      dangerRed: Color.lerp(dangerRed, other.dangerRed, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

class MarvTheme {
  static ThemeData light() => _build(MarvPalette.light, Brightness.light);
  static ThemeData dark() => _build(MarvPalette.dark, Brightness.dark);
  static ThemeData wearOled() => _build(MarvPalette.wearOled, Brightness.dark);

  static ThemeData _build(MarvPalette p, Brightness brightness) {
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: p.accent,
      onPrimary: Colors.white,
      secondary: p.privateAccent,
      onSecondary: Colors.white,
      error: p.dangerRed,
      onError: Colors.white,
      surface: p.surface,
      onSurface: p.inkPrimary,
      outline: p.hairline,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: p.canvas,
      dividerColor: p.hairline,
      extensions: [p],
      appBarTheme: AppBarTheme(
        backgroundColor: p.canvas,
        foregroundColor: p.inkPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surfaceElevated,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.accent, width: 1.4),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.inkPrimary,
        contentTextStyle: TextStyle(color: p.surfaceElevated, fontSize: 13.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}

extension MarvThemeContext on BuildContext {
  MarvPalette get marv =>
      Theme.of(this).extension<MarvPalette>() ?? MarvPalette.light;
}
