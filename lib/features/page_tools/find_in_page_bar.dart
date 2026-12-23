import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/providers.dart';

class FindInPageBar extends ConsumerStatefulWidget {
  const FindInPageBar({super.key});

  @override
  ConsumerState<FindInPageBar> createState() => _FindInPageBarState();
}

class _FindInPageBarState extends ConsumerState<FindInPageBar> {
  final TextEditingController _ctrl = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(browserControllerProvider);
    final ctrl = ref.read(browserControllerProvider.notifier);
    final palette = context.marv;

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: palette.surfaceElevated.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: palette.hairline),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              Icon(Icons.search_rounded, size: 18, color: palette.inkMuted),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  focusNode: _focusNode,
                  style: TextStyle(fontSize: 14.5, color: palette.inkPrimary),
                  decoration: InputDecoration(
                    hintText: 'Find in page…',
                    hintStyle: TextStyle(color: palette.inkMuted, fontSize: 14),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  onChanged: ctrl.updateFindQuery,
                  onSubmitted: (_) => ctrl.findNext(forward: true),
                ),
              ),
              if (state.findQuery.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    state.findTotalMatches > 0
                        ? '${state.findActiveMatch}/${state.findTotalMatches}'
                        : '0/0',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: palette.inkMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Previous match',
                icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 20),
                onPressed: () => ctrl.findNext(forward: false),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Next match',
                icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
                onPressed: () => ctrl.findNext(forward: true),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Close',
                icon: const Icon(Icons.close_rounded, size: 19),
                onPressed: ctrl.closeFindInPage,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
