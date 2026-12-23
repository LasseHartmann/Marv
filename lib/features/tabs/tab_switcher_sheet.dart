import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/browser_models.dart';
import '../../core/providers.dart';
import 'window_deck_overview.dart';

export 'window_deck_overview.dart' show showTabGroupEditorDialog;

/// Full-screen route host for the Arc-style Window Deck (used by TabletShell's
/// Tab Overview button). PhoneShell renders [WindowDeckOverview] directly inline
/// for the interactive 1:1 pull-up morph transition from the expanded bottom pill!
class TabSwitcherSheet extends ConsumerWidget {
  const TabSwitcherSheet({
    super.key,
    required this.isTablet,
    this.onOpenQuickMenu,
  });

  final bool isTablet;
  final VoidCallback? onOpenQuickMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctrl = ref.read(browserControllerProvider.notifier);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: WindowDeckOverview(
        isTablet: isTablet,
        onSelectTab: (tabId) async {
          await ctrl.selectTab(tabId);
          if (context.mounted) Navigator.pop(context);
        },
        onDismiss: () => Navigator.pop(context),
        onCreateNewTab: () async {
          if (context.mounted) Navigator.pop(context);
          ctrl.setOmnibarOpen(true, forNewTab: true);
        },
        onOpenQuickMenu: onOpenQuickMenu,
      ),
    );
  }
}

/// Kept as an alias so any callers referencing `showSpaceEditorDialog` continue working.
Future<void> showSpaceEditorDialog(
  BuildContext context,
  WidgetRef ref, {
  BrowserSpace? editing,
}) =>
    showTabGroupEditorDialog(context, ref, editing: editing);
