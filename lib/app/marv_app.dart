import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers.dart';
import '../features/shell/marv_browser_home.dart';
import 'theme/marv_theme.dart';

class MarvApp extends ConsumerWidget {
  const MarvApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(
      browserControllerProvider.select((s) => s.appSettings.themeMode),
    );

    return MaterialApp(
      title: 'Marv',
      debugShowCheckedModeBanner: false,
      theme: MarvTheme.light(),
      darkTheme: MarvTheme.dark(),
      themeMode: themeMode,
      builder: (context, child) {
        // Bridges legacy Flutter Material dependencies (e.g. flutter_markdown_plus)
        // to package:material_ui's Theme and Localizations cleanly.
        // ignore: deprecated_member_use
        return MaterialUiCompatibilityBridge(
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const MarvBrowserHome(),
    );
  }
}
