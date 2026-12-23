import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/marv_app.dart';
import 'core/database/marv_database.dart';
import 'core/providers.dart';
import 'features/adblock/adblock_engine.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );

  final db = await MarvDatabase.open();
  final adblock = AdblockEngine();
  await adblock.loadAssets();
  final bridgeScript = await rootBundle.loadString('assets/js/marv_bridge.js');

  runApp(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        adblockEngineProvider.overrideWithValue(adblock),
        bridgeScriptProvider.overrideWithValue(bridgeScript),
      ],
      child: const MarvApp(),
    ),
  );
}
