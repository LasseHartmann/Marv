import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/providers.dart';

/// Visual agent feedback over the browser viewport while Marv is reading
/// or interacting with a website:
/// - Soft glowing accent frame so it's unmistakable when Marv is controlling the page
/// - Floating status pill with one-tap Stop button
/// - Interactive Approval & Human Handoff cards for safety guardrails
class AgentLiveOverlay extends ConsumerWidget {
  const AgentLiveOverlay({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ai = ref.watch(aiControllerProvider);
    final aiCtrl = ref.read(aiControllerProvider.notifier);
    final palette = context.marv;

    if (!ai.isStreaming &&
        ai.pendingApproval == null &&
        ai.pendingHandoff == null) {
      return const SizedBox.shrink();
    }

    return Stack(
      children: [
        // Glowing Marv Agent frame around viewport (non-blocking!)
        if (ai.isStreaming)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: palette.accent.withValues(alpha: 0.72),
                    width: 2.5,
                  ),
                ),
              ),
            ),
          ),

        // Top floating status pill with instant Stop button
        if (ai.isStreaming)
          Positioned(
            top: 12,
            left: 16,
            right: 16,
            child: Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 7, 8, 7),
                    decoration: BoxDecoration(
                      color: palette.surfaceElevated.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: palette.accent.withValues(alpha: 0.55),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.16),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: palette.accent,
                          ),
                        ),
                        const SizedBox(width: 9),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 210),
                          child: Text(
                            ai.activeStatus.isEmpty
                                ? 'Marvin is working…'
                                : ai.activeStatus,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: palette.inkPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            backgroundColor:
                                palette.dangerRed.withValues(alpha: 0.14),
                            foregroundColor: palette.dangerRed,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: aiCtrl.stopGeneration,
                          child: const Text(
                            'Stop',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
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

        // Sensitive Action Approval Card
        if (ai.pendingApproval != null)
          Positioned(
            left: 16,
            right: 16,
            top: 66,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Material(
                  color: palette.surfaceElevated,
                  elevation: 10,
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: palette.accent.withValues(alpha: 0.55),
                        width: 1.2,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.gpp_maybe_outlined,
                              color: palette.accent,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                ai.pendingApproval!.title,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: palette.inkPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          ai.pendingApproval!.details,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: palette.inkSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          ai.pendingApproval!.riskReason,
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.inkMuted,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              onPressed: () => aiCtrl.resolveApproval(false),
                              child: Text(
                                'Decline',
                                style: TextStyle(color: palette.dangerRed),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              onPressed: () => aiCtrl.resolveApproval(true),
                              child: const Text('Allow Action'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

        // Human Handoff Card (CAPTCHA / Login)
        if (ai.pendingHandoff != null)
          Positioned(
            left: 16,
            right: 16,
            top: 66,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Material(
                  color: palette.surfaceElevated,
                  elevation: 10,
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: palette.hairline),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.pan_tool_outlined,
                              color: palette.accent,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                ai.pendingHandoff!.reason,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: palette.inkPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          ai.pendingHandoff!.instruction,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: palette.inkSecondary,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              onPressed: () => aiCtrl.resolveHandoff(false),
                              child: const Text('Stop Agent'),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              onPressed: () => aiCtrl.resolveHandoff(true),
                              child: const Text('I’m Done · Resume'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
