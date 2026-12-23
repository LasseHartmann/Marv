import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/marv_theme.dart';
import '../database/marv_database.dart';
import '../providers.dart';

/// Biometric lock screen shown when Private Space lock is enabled,
/// plus frosted privacy curtain shown in the OS app-switcher.
class PrivateSpaceGateOverlay extends ConsumerWidget {
  const PrivateSpaceGateOverlay({
    super.key,
    required this.isCurtainOnly,
  });

  final bool isCurtainOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.marv;
    final ctrl = ref.read(browserControllerProvider.notifier);

    return Positioned.fill(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: Container(
          color: palette.canvas.withValues(alpha: 0.92),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: palette.privateAccent.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.shield_outlined,
                  size: 34,
                  color: palette.privateAccent,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Private Space Locked',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: palette.inkPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Authenticate to view your private tabs.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: palette.inkMuted,
                ),
              ),
              if (!isCurtainOnly) ...[
                const SizedBox(height: 24),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.privateAccent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 13,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  onPressed: ctrl.unlockPrivateSpace,
                  icon: const Icon(Icons.fingerprint_rounded, size: 20),
                  label: const Text('Unlock Private Space'),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () =>
                      ctrl.switchSpace(MarvDatabase.personalSpaceId),
                  child: const Text('Switch to Personal Space'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
