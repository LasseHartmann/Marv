import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/marv_theme.dart';
import '../../../core/providers.dart';

/// Text-free Arc Mobile-inspired zero-tabs homescreen with a 120fps GPU-isolated
/// rigid-body interactive Marv logo:
/// - **Pure physics spin (damped weighted rotor):**
///   Only real finger lever-arm torque ($\mathbf{r} \times \Delta\mathbf{p}$ /
///   $\mathbf{r} \times \mathbf{v}$) or 2-finger twist drives rotation. Fast
///   flicks freewheel smoothly with low bearing drag and subtle half-turn haptic
///   clicks, then gravity + smooth magnetic detent damping naturally settle the
///   logo straight upright (`0°`).
/// - **Zero-lag Tap & Double-Tap:** raw `Listener.onPointerDown` + manual
///   double-tap detection inside `onTapUp` eliminates Flutter's 100ms press and
///   300ms double-tap arena delays completely.
/// - **Press & Hold (+ drag):** charging halo + shimmer + escalating haptics ->
///   elastic pop burst on release.
/// - **2-finger Pinch:** stretch/squish with elastic spring rebound.
/// - **Performance:** 120Hz transforms run inside a `ValueListenableBuilder`
///   around a `RepaintBoundary`-cached `256px` logo texture (zero `setState`
///   widget rebuilds or `AnimatedContainer` gradient tweens while spinning!).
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
  static const double _rubberLimit = 72.0;
  static const double _twoPi = math.pi * 2.0;

  // Pure continuous damped-pendulum / weighted-rotor constants
  static const double _gravity = 20.0;
  static const double _bearingDrag = 1.05;
  static const double _detentDamping = 5.6;
  static const double _detentVelScale = 3.6;

  // Soft lever-arm core radius (px) preventing singularity at r -> 0
  static const double _torqueCoreRadius = 26.0;

  late final Ticker _ticker;
  Duration _lastTickElapsed = Duration.zero;

  /// Drives ONLY the lightweight transform/ripple layer at 120Hz (never rebuilds
  /// the background gradient, GestureDetector, or static logo texture!).
  final ValueNotifier<int> _motionTick = ValueNotifier<int>(0);

  late final AnimationController _pulseCtrl;
  late final AnimationController _flipCtrl;
  late final AnimationController _holdCtrl;

  // Position spring state (elastic tether while interacting)
  Offset _rawDragOffset = Offset.zero;
  Offset _dragOffset = Offset.zero;
  Offset _posVel = Offset.zero;
  Offset _holdBaseOffset = Offset.zero;
  Offset? _lastTapLocalOffset;

  // Scale spring state (instant tap squish/pop + 2-finger pinch + hold burst)
  double _pinchScale = 1.0;
  double _basePinchScale = 1.0;
  double _scaleVel = 0.0;

  // Pure rigid-body rotational physics state
  double _spinZ = 0.0;
  double _velZ = 0.0; // rad/s
  double _dragAngVel = 0.0;
  int _lastHalfTurnBucket = 0;
  int _lastHapticMicros = 0;

  // Pointer tracking for physical lever-arm torque & 2-finger pinch/twist
  Offset _lastTouchLocal = Offset.zero;
  int _lastPointerCount = 0;
  double _lastRawPinchRot = 0.0;
  int _lastUpdateMicros = 0;
  int _lastTapUpMicros = 0;
  Offset _canvasCenter = const Offset(195, 360);

  bool _isInteracting = false;
  bool _isHolding = false;
  int _activePointers = 0;
  Timer? _holdHapticTimer;

  @override
  void initState() {
    super.initState();

    _ticker = createTicker(_onTick);

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );

    _flipCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    );

    _holdCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void dispose() {
    _holdHapticTimer?.cancel();
    _ticker.dispose();
    _motionTick.dispose();
    _pulseCtrl.dispose();
    _flipCtrl.dispose();
    _holdCtrl.dispose();
    super.dispose();
  }

  void _notifyMotion() {
    if (mounted) {
      _motionTick.value++;
    }
  }

  void _ensureTickerRunning() {
    if (!_ticker.isActive) {
      _lastTickElapsed = Duration.zero;
      _ticker.start();
    }
  }

  void _maybeBearingHaptic() {
    final bucket = (_spinZ / math.pi).floor();
    if (bucket != _lastHalfTurnBucket) {
      _lastHalfTurnBucket = bucket;
      final now = DateTime.now().microsecondsSinceEpoch;
      if (now - _lastHapticMicros > 55000) {
        _lastHapticMicros = now;
        HapticFeedback.selectionClick();
      }
    }
  }

  void _onTick(Duration elapsed) {
    final dtRaw = _lastTickElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastTickElapsed).inMicroseconds / 1e6;
    _lastTickElapsed = elapsed;
    final dt = dtRaw.clamp(0.001, 0.045);

    if (_isInteracting || _isHolding) {
      _ticker.stop();
      return;
    }

    const subSteps = 4;
    final h = dt / subSteps;

    for (var i = 0; i < subSteps; i++) {
      // 1. Elastic position spring back to center
      const kPos = 210.0;
      const cPos = 15.5;
      final ax = -kPos * _dragOffset.dx - cPos * _posVel.dx;
      final ay = -kPos * _dragOffset.dy - cPos * _posVel.dy;
      _posVel = Offset(_posVel.dx + ax * h, _posVel.dy + ay * h);
      _dragOffset = Offset(
        _dragOffset.dx + _posVel.dx * h,
        _dragOffset.dy + _posVel.dy * h,
      );

      // 2. Elastic scale spring back to 1.0
      const kScale = 260.0;
      const cScale = 15.0;
      final aScale = -kScale * (_pinchScale - 1.0) - cScale * _scaleVel;
      _scaleVel += aScale * h;
      _pinchScale = (_pinchScale + _scaleVel * h).clamp(0.42, 2.05);

      // 3. Pure continuous damped weighted-rotor ODE (zero hard switches!):
      //    θ̈ = -g·sin(θ) - (c_bearing + c_detent·exp(-(θ̇/ω_s)²))·θ̇
      final wRatio = _velZ / _detentVelScale;
      final detent = _detentDamping * math.exp(-(wRatio * wRatio));
      var aRot = -_gravity * math.sin(_spinZ) - (_bearingDrag + detent) * _velZ;

      if (math.cos(_spinZ) < -0.99 && _velZ.abs() < 0.25) {
        aRot += _velZ >= 0 ? 6.0 : -6.0;
      }

      _velZ += aRot * h;
      _spinZ += _velZ * h;
      if (_velZ.abs() > 2.2) {
        _maybeBearingHaptic();
      }
    }

    _rawDragOffset = _invertRubberBand(_dragOffset);

    final nearestUpright = (_spinZ / _twoPi).round() * _twoPi;
    final posAtRest = _dragOffset.distance < 0.15 && _posVel.distance < 1.5;
    final scaleAtRest =
        (_pinchScale - 1.0).abs() < 0.002 && _scaleVel.abs() < 0.02;
    final rotAtRest =
        (_spinZ - nearestUpright).abs() < 0.003 && _velZ.abs() < 0.03;

    if (posAtRest && scaleAtRest && rotAtRest) {
      _dragOffset = Offset.zero;
      _rawDragOffset = Offset.zero;
      _posVel = Offset.zero;
      _pinchScale = 1.0;
      _scaleVel = 0.0;
      _spinZ = 0.0;
      _velZ = 0.0;
      _lastHalfTurnBucket = 0;
      _ticker.stop();
    }

    _notifyMotion();
  }

  Offset _applyRubberBand(Offset raw) {
    final dist = raw.distance;
    if (dist <= 0.001) return Offset.zero;
    final damped = _rubberLimit * (1.0 - math.exp(-dist / _rubberLimit));
    return Offset(raw.dx / dist * damped, raw.dy / dist * damped);
  }

  Offset _invertRubberBand(Offset damped) {
    final dist = damped.distance;
    if (dist <= 0.001) return Offset.zero;
    final ratio = (dist / _rubberLimit).clamp(0.0, 0.96);
    final rawDist = -_rubberLimit * math.log(1.0 - ratio);
    return Offset(damped.dx / dist * rawDist, damped.dy / dist * rawDist);
  }

  void _triggerInstantTap() {
    final now = DateTime.now().microsecondsSinceEpoch;
    final isDoubleTap = now - _lastTapUpMicros < 280000;
    if (isDoubleTap) {
      _lastTapUpMicros = 0;
      _triggerDoubleTapFlip();
      return;
    }
    _lastTapUpMicros = now;

    HapticFeedback.lightImpact();
    _pulseCtrl.forward(from: 0.0);

    _pinchScale = math.max(_pinchScale, 1.0) * 1.15;
    if (_pinchScale > 1.46) _pinchScale = 1.46;
    _scaleVel = 4.2;

    final poke = _lastTapLocalOffset;
    if (poke != null && poke.distance > 10) {
      final dir = poke / poke.distance;
      _dragOffset =
          _applyRubberBand(_rawDragOffset + Offset(dir.dx * 12, dir.dy * 12));
      _rawDragOffset = _invertRubberBand(_dragOffset);
      _posVel = Offset(dir.dx * 85, dir.dy * 85);
    }

    _ensureTickerRunning();
    _notifyMotion();
  }

  void _triggerDoubleTapFlip() {
    HapticFeedback.mediumImpact();
    _pulseCtrl.forward(from: 0.0);
    _flipCtrl.forward(from: 0.0);
    _pinchScale = 1.16;
    _scaleVel = 3.2;
    _ensureTickerRunning();
    _notifyMotion();
  }

  void _startHoldCharge() {
    _holdHapticTimer?.cancel();
    _ticker.stop();
    _velZ *= 0.25;
    _posVel = Offset.zero;
    _pinchScale = 1.0;
    _scaleVel = 0.0;
    _holdBaseOffset = _rawDragOffset;
    _isHolding = true;
    _holdCtrl.forward(from: 0.0);
    HapticFeedback.selectionClick();
    var ticks = 0;
    _holdHapticTimer = Timer.periodic(const Duration(milliseconds: 180), (t) {
      ticks++;
      if (!mounted || !_isHolding || ticks >= 4) {
        t.cancel();
        return;
      }
      if (ticks == 3) {
        HapticFeedback.mediumImpact();
      } else {
        HapticFeedback.selectionClick();
      }
    });
    _notifyMotion();
  }

  void _updateHoldDrag(Offset offsetFromOrigin) {
    if (!_isHolding) return;
    _rawDragOffset = _holdBaseOffset + offsetFromOrigin * 0.65;
    _dragOffset = _applyRubberBand(_rawDragOffset);
    _notifyMotion();
  }

  void _releaseHoldCharge() {
    _holdHapticTimer?.cancel();
    if (!_isHolding) return;
    final charge = _holdCtrl.value;
    _isHolding = false;
    _holdCtrl.reverse();
    HapticFeedback.heavyImpact();
    _pulseCtrl.forward(from: 0.0);

    _pinchScale = 1.18 + charge * 0.24;
    _scaleVel = 3.8 + charge * 3.2;
    _ensureTickerRunning();
    _notifyMotion();
  }

  double _computePhysicalTorqueDelta({
    required Offset prevLocal,
    required Offset currLocal,
    required Offset delta,
  }) {
    final center = _canvasCenter + _dragOffset;
    final rMid = ((prevLocal + currLocal) * 0.5) - center;
    final cross = rMid.dx * delta.dy - rMid.dy * delta.dx;
    final denom = rMid.distanceSquared + _torqueCoreRadius * _torqueCoreRadius;
    return cross / denom;
  }

  double _computePhysicalReleaseOmega(Offset linearVelocity) {
    final center = _canvasCenter + _dragOffset;
    final r = _lastTouchLocal - center;
    final cross = r.dx * linearVelocity.dy - r.dy * linearVelocity.dx;
    final denom = r.distanceSquared + _torqueCoreRadius * _torqueCoreRadius;
    return (cross / denom).clamp(-46.0, 46.0);
  }

  @override
  Widget build(BuildContext context) {
    final accentValue = ref.watch(
      browserControllerProvider.select(
        (s) => s.isPrivateSpaceActive ? null : s.activeSpace.accentColorValue,
      ),
    );
    final palette = context.marv;
    final accent =
        accentValue == null ? palette.privateAccent : Color(accentValue);

    // Pre-cached 100x100 logo surface inside its own RepaintBoundary so 120Hz
    // spin/scale/translate is a single GPU texture transform!
    final cachedLogoTile = RepaintBoundary(
      child: Container(
        width: 100,
        height: 100,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: accent.withValues(alpha: 0.52),
            width: 2.3,
          ),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: palette.isDark ? 0.36 : 0.22),
              blurRadius: 28,
              spreadRadius: 1,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Image.asset(
            'assets/icon/marv_logo.png',
            cacheWidth: 256,
            cacheHeight: 256,
            fit: BoxFit.cover,
          ),
        ),
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.10),
          radius: 1.08,
          colors: [
            accent.withValues(alpha: palette.isDark ? 0.20 : 0.12),
            palette.canvas,
          ],
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          _canvasCenter = Offset(
            constraints.maxWidth / 2,
            (constraints.maxHeight - 52) / 2,
          );
          return Listener(
            behavior: HitTestBehavior.translucent,
            // Raw pointer-down gives true 0ms frame-0 press feedback
            onPointerDown: (event) {
              _activePointers++;
              if (_activePointers == 1) {
                if (_velZ.abs() > 3.0) {
                  HapticFeedback.selectionClick();
                }
                _velZ *= 0.25;
                _pinchScale = 0.91;
                _scaleVel = 0.0;
                _lastTapLocalOffset = event.localPosition - _canvasCenter;
                _notifyMotion();
              } else if (_activePointers == 2 && _pinchScale < 0.96) {
                _pinchScale = 1.0;
                _notifyMotion();
              }
            },
            onPointerUp: (_) {
              _activePointers = math.max(0, _activePointers - 1);
            },
            onPointerCancel: (_) {
              _activePointers = math.max(0, _activePointers - 1);
            },
            child: GestureDetector(
              key: const ValueKey('interactive_empty_logo'),
              behavior: HitTestBehavior.opaque,
              onTapUp: (_) => _triggerInstantTap(),
              onTapCancel: () {
                if (!_isInteracting && !_isHolding) {
                  _ensureTickerRunning();
                }
              },
              onLongPressStart: (_) => _startHoldCharge(),
              onLongPressMoveUpdate: (details) =>
                  _updateHoldDrag(details.offsetFromOrigin),
              onLongPressEnd: (_) => _releaseHoldCharge(),
              onLongPressCancel: _releaseHoldCharge,
              onScaleStart: (details) {
                _ticker.stop();
                _velZ *= 0.25;
                _dragAngVel = 0.0;
                _posVel = Offset.zero;
                _scaleVel = 0.0;
                _rawDragOffset = _invertRubberBand(_dragOffset);
                if (_pinchScale < 0.96) _pinchScale = 1.0;
                _basePinchScale = _pinchScale;
                _lastRawPinchRot = 0.0;
                _lastTouchLocal = details.localFocalPoint;
                _lastPointerCount = details.pointerCount;
                _lastUpdateMicros = DateTime.now().microsecondsSinceEpoch;
                _lastHalfTurnBucket = (_spinZ / math.pi).floor();
                _isInteracting = true;
                _notifyMotion();
              },
              onScaleUpdate: (details) {
                final nowMicros = DateTime.now().microsecondsSinceEpoch;
                final frameDt =
                    ((nowMicros - _lastUpdateMicros) / 1e6).clamp(0.004, 0.05);
                _lastUpdateMicros = nowMicros;

                if (details.pointerCount != _lastPointerCount) {
                  _lastPointerCount = details.pointerCount;
                  if (details.pointerCount >= 2) {
                    final safeScale =
                        details.scale > 0.01 ? details.scale : 1.0;
                    _basePinchScale = _pinchScale / safeScale;
                    _lastRawPinchRot = details.rotation;
                  }
                  _lastTouchLocal = details.localFocalPoint;
                }

                _rawDragOffset += details.focalPointDelta * 0.55;
                _dragOffset = _applyRubberBand(_rawDragOffset);

                double dTheta = 0.0;
                if (details.pointerCount >= 2) {
                  _pinchScale =
                      (_basePinchScale * details.scale).clamp(0.48, 1.92);
                  dTheta = details.rotation - _lastRawPinchRot;
                  _lastRawPinchRot = details.rotation;
                } else {
                  dTheta = _computePhysicalTorqueDelta(
                    prevLocal: _lastTouchLocal,
                    currLocal: details.localFocalPoint,
                    delta: details.focalPointDelta,
                  );
                }

                _spinZ += dTheta;
                final instVel = (dTheta / frameDt).clamp(-46.0, 46.0);
                _dragAngVel = _dragAngVel * 0.55 + instVel * 0.45;
                _lastTouchLocal = details.localFocalPoint;
                _maybeBearingHaptic();
                _notifyMotion();
              },
              onScaleEnd: (details) {
                final linVel = details.velocity.pixelsPerSecond;
                final releaseOmega = _lastPointerCount >= 2
                    ? _dragAngVel
                    : _computePhysicalReleaseOmega(linVel);

                _velZ = (releaseOmega.abs() > _dragAngVel.abs()
                        ? releaseOmega
                        : _dragAngVel)
                    .clamp(-46.0, 46.0);

                _posVel = Offset(
                  (linVel.dx * 0.16).clamp(-480.0, 480.0),
                  (linVel.dy * 0.16).clamp(-480.0, 480.0),
                );
                _lastPointerCount = 0;
                _isInteracting = false;
                if (_isHolding) _releaseHoldCharge();
                _ensureTickerRunning();
                _notifyMotion();
              },
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 52),
                  child: AnimatedBuilder(
                    animation: Listenable.merge([
                      _motionTick,
                      _pulseCtrl,
                      _flipCtrl,
                      _holdCtrl,
                    ]),
                    child: cachedLogoTile,
                    builder: (context, logoChild) {
                      final holdT = _holdCtrl.value;
                      final pulseT = _pulseCtrl.value;
                      final flipAngle =
                          Curves.easeOutBack.transform(_flipCtrl.value) *
                              _twoPi;

                      final clampedDx = _dragOffset.dx.clamp(-100.0, 100.0);
                      final clampedDy = _dragOffset.dy.clamp(-100.0, 100.0);
                      final tiltY = (clampedDx / 95.0) * 0.28;
                      final tiltX = -(clampedDy / 95.0) * 0.28;

                      final holdBreath = _isHolding
                          ? (1.0 - holdT * 0.08) +
                              math.sin(holdT * math.pi * 6) * 0.025
                          : 1.0;
                      final holdWiggle = _isHolding
                          ? math.sin(holdT * math.pi * 10) * 0.065 * holdT
                          : 0.0;
                      final effectiveScale =
                          (_pinchScale * holdBreath).clamp(0.42, 2.05);

                      final ring1Opacity = pulseT > 0.001 && pulseT < 0.99
                          ? (1.0 - pulseT) * 0.50
                          : 0.0;
                      final ring1Scale =
                          1.0 + Curves.easeOut.transform(pulseT) * 0.95;
                      final ring2T = ((pulseT - 0.14) / 0.86).clamp(0.0, 1.0);
                      final ring2Opacity = ring2T > 0.001 && ring2T < 0.99
                          ? (1.0 - ring2T) * 0.34
                          : 0.0;
                      final ring2Scale =
                          1.0 + Curves.easeOut.transform(ring2T) * 1.28;

                      final matrix = Matrix4.identity()
                        ..setEntry(3, 2, 0.0018)
                        ..rotateX(tiltX)
                        ..rotateY(tiltY + flipAngle)
                        ..rotateZ(_spinZ + holdWiggle);

                      return Stack(
                        alignment: Alignment.center,
                        clipBehavior: Clip.none,
                        children: [
                          if (holdT > 0.02)
                            Transform.translate(
                              offset: _dragOffset,
                              child: Container(
                                width: 112 + holdT * 42,
                                height: 112 + holdT * 42,
                                decoration: BoxDecoration(
                                  borderRadius:
                                      BorderRadius.circular(34 + holdT * 10),
                                  border: Border.all(
                                    color:
                                        accent.withValues(alpha: 0.48 * holdT),
                                    width: 2.5 + holdT * 1.6,
                                  ),
                                ),
                              ),
                            ),
                          if (ring1Opacity > 0.005)
                            Transform.translate(
                              offset: _dragOffset,
                              child: Transform.scale(
                                scale: ring1Scale,
                                child: Container(
                                  width: 108,
                                  height: 108,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(32),
                                    border: Border.all(
                                      color: accent.withValues(
                                        alpha: ring1Opacity,
                                      ),
                                      width: 2.6,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (ring2Opacity > 0.005)
                            Transform.translate(
                              offset: _dragOffset,
                              child: Transform.scale(
                                scale: ring2Scale,
                                child: Container(
                                  width: 108,
                                  height: 108,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(34),
                                    border: Border.all(
                                      color: accent.withValues(
                                        alpha: ring2Opacity,
                                      ),
                                      width: 1.8,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Transform.translate(
                            offset: _dragOffset,
                            child: Transform(
                              alignment: Alignment.center,
                              transform: matrix,
                              child: Transform.scale(
                                scale: effectiveScale,
                                child: logoChild,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
