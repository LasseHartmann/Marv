import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../app/theme/marv_theme.dart';

/// Interactive drag handle + optional header area bound to a
/// [DraggableScrollableController] so pulling the drag pill (or header)
/// moves the sheet 1:1 with the finger, snaps smoothly to detents, and
/// dismisses cleanly when dragged or flicked downward.
class MarvSheetDragHandle extends StatelessWidget {
  const MarvSheetDragHandle({
    super.key,
    required this.controller,
    required this.minSize,
    required this.maxSize,
    required this.snapSizes,
    required this.onDismiss,
    this.child,
  });

  final DraggableScrollableController controller;
  final double minSize;
  final double maxSize;
  final List<double> snapSizes;
  final VoidCallback onDismiss;
  final Widget? child;

  void _handleDragUpdate(BuildContext context, DragUpdateDetails details) {
    if (!controller.isAttached) return;
    final screenH = MediaQuery.sizeOf(context).height;
    if (screenH <= 0) return;
    final deltaFrac = -details.delta.dy / screenH;
    final next = (controller.size + deltaFrac).clamp(0.0, maxSize);
    controller.jumpTo(next);
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!controller.isAttached) return;
    final velocity = details.primaryVelocity ?? 0;
    final current = controller.size;

    // Fast downward flick or dragged below dismiss threshold -> close sheet
    if (velocity > 900 ||
        (velocity > 350 && current <= minSize + 0.08) ||
        current < minSize * 0.72) {
      HapticFeedback.selectionClick();
      onDismiss();
      return;
    }

    // Fast upward flick -> snap up to next larger detent
    final sorted = List<double>.from(snapSizes)..sort();
    double target;
    if (velocity < -500) {
      target = sorted.firstWhere(
        (s) => s > current + 0.04,
        orElse: () => sorted.last,
      );
    } else if (velocity > 450) {
      target = sorted.reversed.firstWhere(
        (s) => s < current - 0.04,
        orElse: () => sorted.first,
      );
    } else {
      // Nearest detent
      target = sorted.reduce(
        (a, b) => (a - current).abs() < (b - current).abs() ? a : b,
      );
    }

    controller.animateTo(
      target.clamp(minSize, maxSize),
      duration: const Duration(milliseconds: 210),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: (d) => _handleDragUpdate(context, d),
      onVerticalDragEnd: _handleDragEnd,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Generous invisible touch zone around the visible drag pill
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(top: 10, bottom: 6),
            alignment: Alignment.center,
            child: Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(
                color: palette.inkMuted.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          ?child,
        ],
      ),
    );
  }
}
