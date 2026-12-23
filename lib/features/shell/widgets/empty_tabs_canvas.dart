import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/marv_theme.dart';
import '../../../core/providers.dart';

/// Text-free Arc Mobile-inspired zero-tabs canvas with an interactive, tactile
/// floating Marv logo you can tap, press, pull around with 3D tilt, and flick
/// back with spring physics.
class EmptyTabsCanvas extends ConsumerStatefulWidget {
  const EmptyTabsCanvas({
    super.key,
    required this.onCreateTab,
    this.showInlineCreateButton = false,
  });

  final VoidCallback onCreateTab;
  final bool showInlineCreateButton;

  @override
  ConsumerState<EmptyTabsCanvas> createState() => _EmptyTabsCanvasState();
}

class _EmptyTabsCanvasState extends ConsumerState<EmptyTabsCanvas>
    with TickerProviderStateMixin {
  late final AnimationController _springCtrl;
  late final AnimationController _pulseCtrl;
  late final AnimationController _spinCtrl;

  Offset _dragOffset = Offset.zero;
  Offset _springStart = Offset.zero;
  bool _isPressed = false;
  double _tapScale = 1.0;

  @override
  void initState() {
    super.initState();
    _springCtrl = AnimationController.unbounded(vsync: this)
      ..addListener(() {
        if (!mounted) return;
        setState(() {
          _dragOffset = Offset.lerp(_springStart, Offset.zero, _springCtrl.value) ??
              Offset.zero;
        });
      });

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );

    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    );
  }

  @override
  void dispose() {
    _springCtrl.dispose();
    _pulseCtrl.dispose();
    _spinCtrl.dispose();
    super.dispose();
  }

  void _triggerBounce() {
    HapticFeedback.lightImpact();
    _pulseCtrl.forward(from: 0.0);
    setState(() => _tapScale = 1.12);
    Future<void>.delayed(const Duration(milliseconds: 120), () {
      if (mounted) setState(() => _tapScale = 1.0);
    });
  }

  void _triggerSpinFlourish() {
    HapticFeedback.mediumImpact();
    _pulseCtrl.forward(from: 0.0);
    _spinCtrl.forward(from: 0.0);
  }

  void _springBack(Offset velocity) {
    _springStart = _dragOffset;
    final dist = _dragOffset.distance.clamp(1.0, 260.0);
    final vMag = (velocity.distance / dist).clamp(0.0, 6.0);
    const spring = SpringDescription(mass: 1.0, stiffness: 210.0, damping: 14.0);
    final sim = SpringSimulation(spring, 0.0, 1.0, vMag * 0.25);
    _springCtrl.animateWith(sim);
  }

  @override
  Widget build(BuildContext context) {
    final space = ref.watch(
      browserControllerProvider.select((s) => s.activeSpace),
    );
    final palette = context.marv;
    final accent = space.isPrivate ? palette.privateAccent : space.accentColor;

    final clampedDx = _dragOffset.dx.clamp(-140.0, 140.0);
    final clampedDy = _dragOffset.dy.clamp(-140.0, 140.0);
    final tiltY = (clampedDx / 140.0) * 0.34;
    final tiltX = -(clampedDy / 140.0) * 0.34;
    final pullStrength = (_dragOffset.distance / 140.0).clamp(0.0, 1.0);
    final scale = (_isPressed ? 0.92 : _tapScale) + pullStrength * 0.06;

    return AnimatedContainer(
      duration: MarvMotion.tintTransition,
      curve: MarvMotion.calmCurve,
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(
            (clampedDx / 420.0).clamp(-0.35, 0.35),
            -0.12 + (clampedDy / 420.0).clamp(-0.35, 0.35),
          ),
          radius: 1.08,
          colors: [
            accent.withValues(
              alpha: (palette.isDark ? 0.18 : 0.11) + pullStrength * 0.10,
            ),
            palette.canvas,
          ],
        ),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 52),
          child: AnimatedBuilder(
            animation: Listenable.merge([_pulseCtrl, _spinCtrl]),
            builder: (context, child) {
              final pulseT = _pulseCtrl.value;
              final spinAngle =
                  Curves.easeOutBack.transform(_spinCtrl.value) * math.pi * 2;
              final ringOpacity =
                  pulseT > 0.001 && pulseT < 0.99 ? (1.0 - pulseT) * 0.45 : 0.0;
              final ringScale = 1.0 + Curves.easeOut.transform(pulseT) * 0.85;

              final matrix = Matrix4.identity()
                ..setEntry(3, 2, 0.0018)
                ..rotateX(tiltX)
                ..rotateY(tiltY + spinAngle);

              return Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  // Tactile ripple glow ring on tap/spin
                  if (ringOpacity > 0.005)
                    Transform.translate(
                      offset: _dragOffset,
                      child: Transform.scale(
                        scale: ringScale,
                        child: Container(
                          width: 108,
                          height: 108,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(32),
                            border: Border.all(
                              color: accent.withValues(alpha: ringOpacity),
                              width: 2.5,
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Interactive rubber-band floating Marv Logo
                  Transform.translate(
                    offset: _dragOffset,
                    child: Transform(
                      alignment: Alignment.center,
                      transform: matrix,
                      child: AnimatedScale(
                        scale: scale,
                        duration: const Duration(milliseconds: 130),
                        curve: Curves.easeOutBack,
                        child: GestureDetector(
                          key: const ValueKey('interactive_empty_logo'),
                          onTapDown: (_) {
                            _springCtrl.stop();
                            setState(() => _isPressed = true);
                          },
                          onTapUp: (_) {
                            setState(() => _isPressed = false);
                            _triggerBounce();
                          },
                          onTapCancel: () => setState(() => _isPressed = false),
                          onDoubleTap: _triggerSpinFlourish,
                          onLongPress: _triggerSpinFlourish,
                          onPanStart: (_) {
                            _springCtrl.stop();
                            setState(() => _isPressed = true);
                          },
                          onPanUpdate: (d) {
                            setState(() {
                              // Smooth rubber-band damping as you pull further from center
                              final next = _dragOffset + d.delta;
                              final dist = next.distance;
                              final dampedDist =
                                  145.0 * (1.0 - math.exp(-dist / 145.0));
                              _dragOffset = dist > 0.001
                                  ? Offset(
                                      next.dx / dist * dampedDist,
                                      next.dy / dist * dampedDist,
                                    )
                                  : Offset.zero;
                            });
                          },
                          onPanEnd: (details) {
                            setState(() => _isPressed = false);
                            HapticFeedback.selectionClick();
                            _springBack(details.velocity.pixelsPerSecond);
                          },
                          onPanCancel: () {
                            setState(() => _isPressed = false);
                            _springBack(Offset.zero);
                          },
                          child: Container(
                            width: 98,
                            height: 98,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(28),
                              border: Border.all(
                                color: accent.withValues(
                                  alpha: 0.32 + pullStrength * 0.45,
                                ),
                                width: 2.0,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: accent.withValues(
                                    alpha: (palette.isDark ? 0.34 : 0.22) +
                                        pullStrength * 0.22,
                                  ),
                                  blurRadius: 34 + pullStrength * 18,
                                  spreadRadius: 2,
                                  offset: Offset(
                                    -clampedDx * 0.08,
                                    12 - clampedDy * 0.08,
                                  ),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(26),
                              child: Image.asset(
                                'assets/icon/marv_logo.png',
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
