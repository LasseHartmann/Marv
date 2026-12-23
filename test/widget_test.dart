import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:marv/ai/providers/ai_provider_registry.dart';
import 'package:marv/ai/state/ai_controller.dart';
import 'package:marv/ai/storage/ai_key_vault.dart';
import 'package:marv/ai/context/tab_content_cache.dart';
import 'package:marv/app/marv_app.dart';
import 'package:marv/core/database/marv_database.dart';
import 'package:marv/core/providers.dart';
import 'package:marv/core/security/os_bridge.dart';
import 'package:marv/engine/native_input_channel.dart';
import 'package:marv/features/adblock/adblock_engine.dart';
import 'package:marv/features/shell/phone_shell.dart';
import 'package:marv/features/shell/tablet_shell.dart';
import 'package:marv/features/tabs/browser_controller.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  Future<({Widget app, MarvDatabase db, OsBridge osBridge})> buildTestApp(
    WidgetTester tester,
    Size size, {
    String? geminiKey,
  }) async {
    late MarvDatabase db;
    late BrowserController controller;
    late AiController aiController;
    final adblock = AdblockEngine()..loadDomainsFromString('doubleclick.net');
    final osBridge = OsBridge();
    final keyVault = AiKeyVault(inMemoryForTest: {});
    final tabCache = TabContentCache();

    await tester.runAsync(() async {
      final raw = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      db = await MarvDatabase.open(overrideDb: raw);
      controller = BrowserController(
        db: db,
        adblock: adblock,
        osBridge: osBridge,
        tabCache: tabCache,
      );
      await controller.initialize();

      aiController = AiController(
        db: db,
        keyVault: keyVault,
        providerRegistry: AiProviderRegistry(),
        browserController: controller,
        tabCache: tabCache,
        nativeInput: NativeInputChannel(),
      );
      await aiController.initialize();

      if (geminiKey != null) {
        final gemini = aiController.state.providers.first;
        await aiController.saveProviderConfig(
          config: gemini,
          newApiKey: geminiKey,
          setActive: true,
        );
      }
    });

    final app = ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        adblockEngineProvider.overrideWithValue(adblock),
        osBridgeProvider.overrideWithValue(osBridge),
        aiKeyVaultProvider.overrideWithValue(keyVault),
        tabContentCacheProvider.overrideWithValue(tabCache),
        bridgeScriptProvider.overrideWithValue(''),
        browserControllerProvider.overrideWith((_) => controller),
        aiControllerProvider.overrideWith((_) => aiController),
      ],
      child: MediaQuery(
        data: MediaQueryData(size: size),
        child: const MarvApp(),
      ),
    );
    return (app: app, db: db, osBridge: osBridge);
  }

  testWidgets(
      'renders PhoneShell cleanly with AI hidden when no BYOK key is configured',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final env = await buildTestApp(tester, const Size(390, 844));
    addTearDown(() async {
      await tester.runAsync(() => env.db.close());
      env.osBridge.dispose();
    });

    await tester.pumpWidget(env.app);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(PhoneShell), findsOneWidget);
    expect(find.text('Marv'), findsOneWidget);
    expect(find.text('Personal'), findsOneWidget);
    expect(find.text('Search or enter URL'), findsOneWidget);
    expect(find.byTooltip('Marv AI'), findsNothing);
  });

  testWidgets('unlocks Marv AI UI on PhoneShell once a Gemini key is configured',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final env = await buildTestApp(
      tester,
      const Size(390, 844),
      geminiKey: 'AIzaTestGeminiKey',
    );
    addTearDown(() async {
      await tester.runAsync(() => env.db.close());
      env.osBridge.dispose();
    });

    await tester.pumpWidget(env.app);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byTooltip('Marv AI'), findsOneWidget);
    await tester.tap(find.byTooltip('Marv AI'));
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Marv AI'), findsOneWidget);
    expect(find.text('/summarize'), findsOneWidget);
    expect(find.text('/compare'), findsOneWidget);
  });

  testWidgets(
      'renders TabletShell with top tab strip, sidebar, and AI panel when key is set',
      (tester) async {
    tester.view.physicalSize = const Size(1180, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final env = await buildTestApp(
      tester,
      const Size(1180, 820),
      geminiKey: 'AIzaTestGeminiKey',
    );
    addTearDown(() async {
      await tester.runAsync(() => env.db.close());
      env.osBridge.dispose();
    });

    await tester.pumpWidget(env.app);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(TabletShell), findsOneWidget);
    expect(find.byTooltip('Split View (⌘⇧S)'), findsOneWidget);
    expect(find.byTooltip('Marv AI (⌘E)'), findsOneWidget);

    await tester.tap(find.byTooltip('Toggle Sidebar (⌘\\)'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('SPACES'), findsOneWidget);

    await tester.tap(find.byTooltip('Marv AI (⌘E)'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('What can Marv help with?'), findsOneWidget);
  });
}
