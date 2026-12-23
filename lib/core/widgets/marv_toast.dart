import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/marv_theme.dart';

/// Compact, unobtrusive top-edge capsule toast that never blocks the bottom
/// pill, `+` New Tab button, keyboard, or web page bottom controls.
class MarvToast {
  static OverlayEntry? _activeEntry;
  static Timer? _dismissTimer;
  static VoidCallback? _activeDismiss;

  /// Displays a brief top-anchored pill notification (auto-fades in [duration]).
  static void show(
    BuildContext context,
    String message, {
    IconData? icon,
    Duration duration = const Duration(milliseconds: 1650),
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    dismiss();

    late OverlayEntry entry;
    final key = GlobalKey<_MarvToastPillState>();

    void removeEntry() {
      _dismissTimer?.cancel();
      _dismissTimer = null;
      if (_activeEntry == entry) {
        _activeEntry = null;
        _activeDismiss = null;
      }
      if (entry.mounted) {
        entry.remove();
      }
    }

    entry = OverlayEntry(
      builder: (ctx) => _MarvToastPill(
        key: key,
        message: message,
        icon: icon,
        onDismissed: removeEntry,
      ),
    );

    _activeEntry = entry;
    _activeDismiss = () {
      final state = key.currentState;
      if (state != null) {
        state.dismiss();
      } else {
        removeEntry();
      }
    };

    overlay.insert(entry);
    _dismissTimer = Timer(duration, () {
      _activeDismiss?.call();
    });
  }

  static void dismiss() {
    _dismissTimer?.cancel();
    _dismissTimer = null;
    final existing = _activeEntry;
    _activeEntry = null;
    _activeDismiss = null;
    if (existing != null && existing.mounted) {
      existing.remove();
    }
  }
}

class _MarvToastPill extends StatefulWidget {
  const _MarvToastPill({
    super.key,
    required this.message,
    this.icon,
    required this.onDismissed,
  });

  final String message;
  final IconData? icon;
  final VoidCallback onDismissed;

  @override
  State<_MarvToastPill> createState() => _MarvToastPillState();
}

class _MarvToastPillState extends State<_MarvToastPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;
  bool _dismissing = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 170),
      reverseDuration: const Duration(milliseconds: 140),
    );
    _opacity = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    _slide = Tween<Offset>(
      begin: const Offset(0, -0.55),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic));
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> dismiss() async {
    if (_dismissing || !mounted) return;
    _dismissing = true;
    try {
      await _ctrl.reverse();
    } catch (_) {}
    widget.onDismissed();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final topPad = MediaQuery.paddingOf(context).top;

    return Positioned(
      top: topPad + 10,
      left: 20,
      right: 20,
      child: Align(
        alignment: Alignment.topCenter,
        child: FadeTransition(
          opacity: _opacity,
          child: SlideTransition(
            position: _slide,
            child: GestureDetector(
              onTap: dismiss,
              onVerticalDragEnd: (d) {
                if ((d.primaryVelocity ?? 0) < -120) {
                  dismiss();
                }
              },
              child: Material(
                color: palette.inkPrimary.withValues(alpha: 0.94),
                elevation: 6,
                shadowColor: Colors.black.withValues(alpha: 0.24),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                  side: BorderSide(
                    color: palette.surfaceElevated.withValues(alpha: 0.14),
                    width: 0.8,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.icon != null) ...[
                        Icon(
                          widget.icon,
                          size: 15,
                          color: palette.surfaceElevated,
                        ),
                        const SizedBox(width: 7),
                      ],
                      Flexible(
                        child: Text(
                          widget.message,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: palette.surfaceElevated,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
