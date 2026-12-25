import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/marv_theme.dart';
import '../../../core/providers.dart';

/// Helpers for circular Wear OS ergonomics (Pixel Watch 5 41mm 408×408 &
/// 45mm 456×456 Actua 360 OLED displays).
class WearLayout {
  static double horizontalInset(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return (w * 0.115).clamp(18.0, 34.0);
  }

  static double topScrollPadding(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    return (h * 0.19).clamp(32.0, 62.0);
  }

  static double bottomScrollPadding(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    return (h * 0.23).clamp(44.0, 78.0);
  }

  /// Largest square that fits inside the circular OLED bezel with breathing room.
  static double inscribedSquareSide(BuildContext context) {
    final shortest = MediaQuery.sizeOf(context).shortestSide;
    return (shortest * 0.64).clamp(112.0, 220.0);
  }
}

/// Drives a [ScrollController] smoothly at 120 FPS from Pixel Watch 5's
/// hardware rotary crown (`WearBridge.rotaryDeltas`) with subtle haptic detents,
/// and overlays a Material 3 Expressive right-bezel [WearCurvedScrollbar].
class WearRotaryScrollable extends ConsumerStatefulWidget {
  const WearRotaryScrollable({
    super.key,
    required this.controller,
    required this.child,
    this.active = true,
    this.showScrollbar = true,
    this.onCrownAtTop,
    this.onScrollStart,
  });

  final ScrollController controller;
  final Widget child;
  final bool active;
  final bool showScrollbar;
  final void Function(double delta)? onCrownAtTop;
  final VoidCallback? onScrollStart;

  @override
  ConsumerState<WearRotaryScrollable> createState() =>
      _WearRotaryScrollableState();
}

class _WearRotaryScrollableState extends ConsumerState<WearRotaryScrollable> {
  StreamSubscription<double>? _rotarySub;
  double _detentAccum = 0;

  @override
  void initState() {
    super.initState();
    _syncSub();
  }

  @override
  void didUpdateWidget(covariant WearRotaryScrollable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _syncSub();
    }
  }

  void _syncSub() {
    _rotarySub?.cancel();
    _rotarySub = null;
    if (!widget.active) return;

    final bridge = ref.read(wearBridgeProvider);
    _rotarySub = bridge.rotaryDeltas.listen(_handleDelta);
  }

  void _handleDelta(double delta) {
    if (!mounted || !widget.active) return;
    if (!widget.controller.hasClients) return;

    final pos = widget.controller.position;
    if (pos.pixels <= 1.0 && delta < 0 && widget.onCrownAtTop != null) {
      widget.onCrownAtTop!(delta);
    }

    final target = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    if ((target - pos.pixels).abs() > 0.25) {
      widget.onScrollStart?.call();
      widget.controller.jumpTo(target);
      _detentAccum += delta.abs();
      if (_detentAccum >= 54.0) {
        _detentAccum = 0;
        HapticFeedback.selectionClick();
      }
    }
  }

  @override
  void dispose() {
    _rotarySub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.showScrollbar) return widget.child;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        IgnorePointer(
          child: WearCurvedScrollbar(controller: widget.controller),
        ),
      ],
    );
  }
}

/// Curved scrollbar arc hugging the right bezel of a round Wear OS display.
class WearCurvedScrollbar extends StatefulWidget {
  const WearCurvedScrollbar({
    super.key,
    required this.controller,
  });

  final ScrollController controller;

  @override
  State<WearCurvedScrollbar> createState() => _WearCurvedScrollbarState();
}

class _WearCurvedScrollbarState extends State<WearCurvedScrollbar> {
  double _fraction = 0;
  double _thumbRatio = 0.28;
  bool _hasOverflow = false;
  bool _visible = false;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMetrics(show: false));
  }

  @override
  void didUpdateWidget(covariant WearCurvedScrollbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScroll);
      widget.controller.addListener(_onScroll);
      _syncMetrics(show: false);
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    widget.controller.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() => _syncMetrics(show: true);

  void _syncMetrics({required bool show}) {
    if (!mounted || !widget.controller.hasClients) return;
    final pos = widget.controller.position;
    final maxExtent = pos.maxScrollExtent;
    final viewport = pos.viewportDimension;
    if (maxExtent <= 4 || viewport <= 0) {
      if (_hasOverflow) {
        setState(() {
          _hasOverflow = false;
          _visible = false;
        });
      }
      return;
    }

    final frac = (pos.pixels / maxExtent).clamp(0.0, 1.0);
    final ratio = (viewport / (viewport + maxExtent)).clamp(0.16, 0.72);
    setState(() {
      _hasOverflow = true;
      _fraction = frac;
      _thumbRatio = ratio;
      if (show) _visible = true;
    });

    if (show) {
      _hideTimer?.cancel();
      _hideTimer = Timer(const Duration(milliseconds: 1100), () {
        if (mounted) setState(() => _visible = false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasOverflow) return const SizedBox.shrink();
    final accent = context.marv.accent;
    return AnimatedOpacity(
      opacity: _visible ? 0.92 : 0.28,
      duration: const Duration(milliseconds: 220),
      child: CustomPaint(
        painter: _CurvedScrollbarPainter(
          fraction: _fraction,
          thumbRatio: _thumbRatio,
          trackColor: Colors.white.withValues(alpha: 0.14),
          thumbColor: accent,
        ),
      ),
    );
  }
}

class _CurvedScrollbarPainter extends CustomPainter {
  const _CurvedScrollbarPainter({
    required this.fraction,
    required this.thumbRatio,
    required this.trackColor,
    required this.thumbColor,
  });

  final double fraction;
  final double thumbRatio;
  final Color trackColor;
  final Color thumbColor;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 2 - 5.5;
    if (radius <= 20) return;
    final center = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: center, radius: radius);

    const startAngle = -0.58; // ~ -33 deg on right arc
    const totalSweep = 1.16; // ~ 66 deg arc

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, startAngle, totalSweep, false, trackPaint);

    final thumbSweep = totalSweep * thumbRatio;
    final thumbStart = startAngle + (totalSweep - thumbSweep) * fraction;

    final thumbPaint = Paint()
      ..color = thumbColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.8
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, thumbStart, thumbSweep, false, thumbPaint);
  }

  @override
  bool shouldRepaint(covariant _CurvedScrollbarPainter old) =>
      (old.fraction - fraction).abs() > 0.002 ||
      (old.thumbRatio - thumbRatio).abs() > 0.005 ||
      old.thumbColor != thumbColor;
}

/// Top circular-safe status header showing live watch clock or compact label.
class WearTopClockHeader extends StatefulWidget {
  const WearTopClockHeader({
    super.key,
    this.subtitle,
    this.showProgress = false,
  });

  final String? subtitle;
  final bool showProgress;

  @override
  State<WearTopClockHeader> createState() => _WearTopClockHeaderState();
}

class _WearTopClockHeaderState extends State<WearTopClockHeader> {
  late Timer _timer;
  late DateTime _now;

  @override
  void initState() {
    super.initState();
    _now = DateTime.now();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final text = (widget.subtitle != null && widget.subtitle!.isNotEmpty)
        ? widget.subtitle!
        : _formatTime(_now);

    return IgnorePointer(
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          padding: const EdgeInsets.only(top: 6, bottom: 8),
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: 0.92),
                Colors.black.withValues(alpha: 0.0),
              ],
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.showProgress) ...[
                    SizedBox(
                      width: 10,
                      height: 10,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: palette.accent,
                      ),
                    ),
                    const SizedBox(width: 5),
                  ],
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * 0.52,
                    ),
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.3,
                        color: palette.inkSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Edge-hugging bottom circular pill button inspired by Wear OS 7 Material 3 Expressive.
class WearEdgeButton extends StatelessWidget {
  const WearEdgeButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.backgroundColor,
    this.foregroundColor,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? backgroundColor;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final bg = backgroundColor ?? palette.accent;
    final fg = foregroundColor ?? Colors.white;

    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Material(
          color: bg,
          elevation: 4,
          shadowColor: Colors.black,
          borderRadius: BorderRadius.circular(999),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              HapticFeedback.lightImpact();
              onTap();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: fg),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// High-contrast OLED row pill for watch menus (minimum 46dp tap target).
class WearMenuPill extends StatelessWidget {
  const WearMenuPill({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.iconColor,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Color? iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return Material(
      color: palette.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: palette.hairline, width: 0.9),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          child: Row(
            children: [
              Icon(icon, size: 18, color: iconColor ?? palette.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: palette.inkPrimary,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: palette.inkMuted,
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 6),
                trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Left-edge swipe-right-to-go-back gesture detector tuned for round Wear OS.
class WearSwipeBackWrapper extends StatefulWidget {
  const WearSwipeBackWrapper({
    super.key,
    required this.onBack,
    required this.child,
    this.enabled = true,
  });

  final VoidCallback onBack;
  final Widget child;
  final bool enabled;

  @override
  State<WearSwipeBackWrapper> createState() => _WearSwipeBackWrapperState();
}

class _WearSwipeBackWrapperState extends State<WearSwipeBackWrapper> {
  double _startX = 999;
  double _dragDx = 0;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (d) {
        _startX = d.localPosition.dx;
        _dragDx = 0;
      },
      onHorizontalDragUpdate: (d) {
        if (_startX <= 42) {
          _dragDx += d.delta.dx;
        }
      },
      onHorizontalDragEnd: (d) {
        if (_startX <= 42 &&
            (_dragDx > 52 || (d.primaryVelocity ?? 0) > 360)) {
          HapticFeedback.lightImpact();
          widget.onBack();
        }
        _startX = 999;
        _dragDx = 0;
      },
      child: widget.child,
    );
  }
}

/// Mini interactive Marv logo for the Pixel Watch 5 launch screen:
/// pure physics-based pendulum spin driven by touch flick, tap impulse, OR
/// rotary crown twist — zero widget rebuilds (`ValueNotifier` + `RepaintBoundary`).
class WearMiniSpinLogo extends StatefulWidget {
  const WearMiniSpinLogo({
    super.key,
    this.size = 46,
    this.impulseNotifier,
  });

  final double size;
  final ValueNotifier<double>? impulseNotifier;

  @override
  State<WearMiniSpinLogo> createState() => _WearMiniSpinLogoState();
}

class _WearMiniSpinLogoState extends State<WearMiniSpinLogo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinCtrl;
  final ValueNotifier<double> _angle = ValueNotifier<double>(0);
  final ValueNotifier<double> _scale = ValueNotifier<double>(1);

  static const _spring = SpringDescription(
    mass: 1.0,
    stiffness: 185.0,
    damping: 11.5,
  );

  @override
  void initState() {
    super.initState();
    _spinCtrl = AnimationController.unbounded(vsync: this)
      ..addListener(() => _angle.value = _spinCtrl.value);
    widget.impulseNotifier?.addListener(_onExternalImpulse);
  }

  @override
  void didUpdateWidget(covariant WearMiniSpinLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.impulseNotifier != widget.impulseNotifier) {
      oldWidget.impulseNotifier?.removeListener(_onExternalImpulse);
      widget.impulseNotifier?.addListener(_onExternalImpulse);
    }
  }

  @override
  void dispose() {
    widget.impulseNotifier?.removeListener(_onExternalImpulse);
    _spinCtrl.dispose();
    _angle.dispose();
    _scale.dispose();
    super.dispose();
  }

  void _onExternalImpulse() {
    final v = widget.impulseNotifier?.value ?? 0;
    if (v.abs() > 0.01) {
      _kickVelocity(v.clamp(-14.0, 14.0));
    }
  }

  void _kickVelocity(double velocityRadPerSec) {
    final current = _spinCtrl.value;
    final target = (current / (2 * math.pi)).round() * (2 * math.pi);
    final sim = SpringSimulation(_spring, current, target, velocityRadPerSec);
    _spinCtrl.animateWith(sim);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) {
        _scale.value = 0.9;
        HapticFeedback.selectionClick();
      },
      onPointerUp: (_) => _scale.value = 1.0,
      onPointerCancel: (_) => _scale.value = 1.0,
      child: GestureDetector(
        onTap: () => _kickVelocity(11.5),
        onPanUpdate: (d) {
          _spinCtrl.stop();
          _spinCtrl.value += (d.delta.dx - d.delta.dy) * 0.045;
        },
        onPanEnd: (d) {
          final v = (d.velocity.pixelsPerSecond.dx -
                  d.velocity.pixelsPerSecond.dy) *
              0.018;
          _kickVelocity(v.clamp(-24.0, 24.0));
        },
        child: RepaintBoundary(
          child: ValueListenableBuilder<double>(
            valueListenable: _scale,
            builder: (_, scale, child) {
              return AnimatedScale(
                scale: scale,
                duration: const Duration(milliseconds: 90),
                child: ValueListenableBuilder<double>(
                  valueListenable: _angle,
                  builder: (_, angle, inner) => Transform.rotate(
                    angle: angle,
                    child: inner,
                  ),
                  child: child,
                ),
              );
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(widget.size * 0.28),
              child: Image.asset(
                'assets/icon/marv_logo.png',
                width: widget.size,
                height: widget.size,
                cacheWidth: 160,
                cacheHeight: 160,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Circular-safe text input dialog for typing a URL, search query, or prompt
/// on Wear OS's Gboard keyboard (fallback alongside native voice dictation).
Future<String?> showWearTextInputDialog(
  BuildContext context, {
  required String title,
  required String hint,
  String initialText = '',
  TextInputType keyboardType = TextInputType.text,
}) async {
  final ctrl = TextEditingController(text: initialText);
  final result = await showDialog<String>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.92),
    builder: (ctx) {
      final palette = ctx.marv;
      return Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: palette.inkPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  keyboardType: keyboardType,
                  textInputAction: TextInputAction.search,
                  style: TextStyle(fontSize: 13.5, color: palette.inkPrimary),
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle:
                        TextStyle(fontSize: 12.5, color: palette.inkMuted),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: palette.inkMuted,
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                      ),
                      child: const Text('Go', style: TextStyle(fontSize: 12.5)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  ctrl.dispose();
  if (result == null || result.trim().isEmpty) return null;
  return result.trim();
}
