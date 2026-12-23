import 'package:flutter/material.dart';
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
      home: const MarvBrowserHome(),
    );
  }
}
