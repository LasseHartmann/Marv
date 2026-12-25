import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:marv/ai/context/tab_content_cache.dart';
import 'package:marv/ai/providers/ai_provider_registry.dart';
import 'package:marv/ai/state/ai_controller.dart';
import 'package:marv/ai/storage/ai_key_vault.dart';
import 'package:marv/app/theme/marv_theme.dart';
import 'package:marv/core/database/marv_database.dart';
import 'package:marv/core/providers.dart';
import 'package:marv/core/security/os_bridge.dart';
import 'package:marv/core/security/password_vault.dart';
import 'package:marv/engine/native_input_channel.dart';
import 'package:marv/features/adblock/adblock_engine.dart';
import 'package:marv/features/tabs/browser_controller.dart';
import 'package:marv/features/wear/wear_browser_controller.dart';
import 'package:marv/features/wear/wear_shell.dart';
import 'package:marv/features/wear/wear_web_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  Future<({
    MarvDatabase db,
    Directory tempDir,
    OsBridge osBridge,
    WearWebEngine engine,
    WearBrowserController wearCtrl,
    BrowserController browserCtrl,
    AiController aiCtrl,
    AiKeyVault keyVault,
    PasswordVault pwVault,
  })> buildTestHarness(WidgetTester tester) async {
    late MarvDatabase db;
    late Directory tempDir;
    late WearBrowserController wearCtrl;
    late BrowserController browserCtrl;
    late AiController aiCtrl;

    final adblock = AdblockEngine();
    final osBridge = OsBridge();
    final tabCache = TabContentCache();
    final keyVault = AiKeyVault(inMemoryForTest: {});
    final pwVault = PasswordVault(inMemoryForTest: {});
    final engine = WearWebEngine(adblock: adblock);

    await tester.runAsync(() async {
      final raw = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      db = await MarvDatabase.open(overrideDb: raw);
      tempDir = await Directory.systemTemp.createTemp('marv_wear_ui_');
      wearCtrl = WearBrowserController(
        db: db,
        engine: engine,
        offlineCacheDirOverride: tempDir,
      );
      await wearCtrl.initialize();

      browserCtrl = BrowserController(
        db: db,
        adblock: adblock,
        osBridge: osBridge,
        tabCache: tabCache,
      );
      await browserCtrl.initialize();

      aiCtrl = AiController(
        db: db,
        keyVault: keyVault,
        providerRegistry: AiProviderRegistry(),
        browserController: browserCtrl,
        tabCache: tabCache,
        nativeInput: NativeInputChannel(),
      );
      await aiCtrl.initialize();
    });

    return (
      db: db,
      tempDir: tempDir,
      osBridge: osBridge,
      engine: engine,
      wearCtrl: wearCtrl,
      browserCtrl: browserCtrl,
      aiCtrl: aiCtrl,
      keyVault: keyVault,
      pwVault: pwVault,
    );
  }

  Widget wrapWatchViewport(
    Widget child, {
    required MarvDatabase db,
    required OsBridge osBridge,
    required WearWebEngine engine,
    required WearBrowserController wearCtrl,
    required BrowserController browserCtrl,
    required AiController aiCtrl,
    required AiKeyVault keyVault,
    required PasswordVault pwVault,
  }) {
    return ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        adblockEngineProvider.overrideWithValue(AdblockEngine()),
        osBridgeProvider.overrideWithValue(osBridge),
        bridgeScriptProvider.overrideWithValue(''),
        aiKeyVaultProvider.overrideWithValue(keyVault),
        passwordVaultProvider.overrideWithValue(pwVault),
        wearWebEngineProvider.overrideWithValue(engine),
        wearBrowserControllerProvider.overrideWith((_) => wearCtrl),
        browserControllerProvider.overrideWith((_) => browserCtrl),
        aiControllerProvider.overrideWith((_) => aiCtrl),
      ],
      child: MaterialApp(
        theme: MarvTheme.wearOled(),
        home: child,
      ),
    );
  }

  testWidgets(
    'WearShell renders Home, Reader, Quick Overlay, Links, Tabs, Marvin, Settings & Sync cleanly on Pixel Watch 5 (45mm 228dp)',
    (tester) async {
      // Pixel Watch 5 45mm: 456x456 physical pixels @ 2.0 DPR = 228x228 logical dp
      tester.view.physicalSize = const Size(456, 456);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      final h = await buildTestHarness(tester);
      addTearDown(() async {
        await tester.runAsync(() async {
          await h.db.close();
          if (await h.tempDir.exists()) {
            await h.tempDir.delete(recursive: true);
          }
        });
        h.osBridge.dispose();
      });

      final sampleDoc = h.engine.parseHtml(
        url: 'https://docs.example.org/pixel-watch',
        html: '''
          <html><head><title>Pixel Watch 5 Guide</title></head>
          <body>
            <article>
              <h1>Circular OLED Browsing</h1>
              <p>Read web pages smoothly with the <a href="/crown">rotary crown</a>.</p>
              <ul><li>Zero WebView crashes</li><li>True black OLED</li></ul>
            </article>
          </body></html>
        ''',
      );

      await tester.pumpWidget(
        wrapWatchViewport(
          const WearShell(syncOverrideIps: ['127.0.0.1']),
          db: h.db,
          osBridge: h.osBridge,
          engine: h.engine,
          wearCtrl: h.wearCtrl,
          browserCtrl: h.browserCtrl,
          aiCtrl: h.aiCtrl,
          keyVault: h.keyVault,
          pwVault: h.pwVault,
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      // 1. Voice-first Home screen
      expect(find.text('Voice Search'), findsOneWidget);
      expect(find.text('Type'), findsOneWidget);
      expect(find.text('Marvin'), findsOneWidget);

      // 2. Open a preloaded page directly into WearReaderScreen
      await tester.runAsync(() async {
        await h.wearCtrl.openUrl(
          sampleDoc.url,
          newTab: true,
          preloadedDoc: sampleDoc,
        );
      });
      await tester.pumpWidget(
        wrapWatchViewport(
          const WearShell(
            key: ValueKey('wear_shell_reader'),
            initialDestination: WearDestination.reader,
            syncOverrideIps: ['127.0.0.1'],
          ),
          db: h.db,
          osBridge: h.osBridge,
          engine: h.engine,
          wearCtrl: h.wearCtrl,
          browserCtrl: h.browserCtrl,
          aiCtrl: h.aiCtrl,
          keyVault: h.keyVault,
          pwVault: h.pwVault,
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Pixel Watch 5 Guide'), findsOneWidget);
      expect(find.text('Circular OLED Browsing'), findsOneWidget);

      // 3. Single tap toggles Quick Action Overlay & opens Links Drawer
      await tester.tapAt(const Offset(114, 114));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.byKey(const ValueKey('wear_quick_action_overlay')), findsOneWidget);
      expect(find.text('Phone'), findsOneWidget);
      expect(find.text('Links'), findsOneWidget);

      await tester.tap(find.text('Links'));
      await tester.pump(const Duration(milliseconds: 220));
      final linksDrawer = find.byKey(const ValueKey('wear_links_drawer'));
      expect(linksDrawer, findsOneWidget);
      expect(
        find.descendant(
          of: linksDrawer,
          matching: find.text('rotary crown'),
        ),
        findsOneWidget,
      );

      // Close Links Drawer and jump to Tabs via overlay
      await tester.tap(find.text('Close'));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.byKey(const ValueKey('wear_links_drawer')), findsNothing);

      await tester.tapAt(const Offset(114, 114));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      await tester.tap(find.text('Tabs'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // 4. Tabs screen displays open tab & closing last tab returns cleanly to Home
      expect(find.text('Pixel Watch 5 Guide'), findsOneWidget);
      final tabId = h.wearCtrl.state.tabs.first.id;
      await tester.tap(find.byKey(ValueKey('wear_close_tab_$tabId')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Voice Search'), findsOneWidget);

      // 5. Marvin screen (unconfigured state prompts Phone Sync)
      await tester.tap(find.byKey(const ValueKey('wear_marvin_home_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Connect Marvin AI'), findsOneWidget);
      expect(find.text('Sync from Phone'), findsOneWidget);

      // 6. Tap Sync from Phone -> Reverse-QR screen binds LAN socket & renders QR code!
      await tester.tap(find.text('Sync from Phone'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const ValueKey('wear_sync_qr_code')), findsOneWidget);
      expect(find.text('Scan in Phone Marv → Settings'), findsOneWidget);

      // Unmount cleanly so WearSyncScreen closes its HttpServer & expiry timer
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    },
  );

  testWidgets(
    'WearShell renders cleanly with zero overflow on Pixel Watch 5 41mm (204dp)',
    (tester) async {
      tester.view.physicalSize = const Size(408, 408);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      final h = await buildTestHarness(tester);
      addTearDown(() async {
        await tester.runAsync(() async {
          await h.db.close();
          if (await h.tempDir.exists()) {
            await h.tempDir.delete(recursive: true);
          }
        });
        h.osBridge.dispose();
      });

      await tester.pumpWidget(
        wrapWatchViewport(
          const WearShell(
            initialDestination: WearDestination.settings,
            syncOverrideIps: ['127.0.0.1'],
          ),
          db: h.db,
          osBridge: h.osBridge,
          engine: h.engine,
          wearCtrl: h.wearCtrl,
          browserCtrl: h.browserCtrl,
          aiCtrl: h.aiCtrl,
          keyVault: h.keyVault,
          pwVault: h.pwVault,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('Sync from Phone'), findsOneWidget);
      expect(find.text('Marvin Mode'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -160));
      await tester.pump();
      expect(find.text('Marv Shield'), findsOneWidget);
    },
  );
}
