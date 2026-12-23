import 'package:material_ui/material_ui.dart';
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
import 'package:marv/core/widgets/marv_sheet_drag_header.dart';
import 'package:marv/engine/native_input_channel.dart';
import 'package:marv/features/adblock/adblock_engine.dart';
import 'package:marv/features/shell/phone_shell.dart';
import 'package:marv/features/shell/tablet_shell.dart';
import 'package:marv/features/tabs/browser_controller.dart';
import 'package:marv/features/tabs/window_deck_overview.dart';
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
    // Zero-tabs screen: interactive logo with zero text & ONLY 3 minimal buttons (no search bar!)
    expect(find.byKey(const ValueKey('interactive_empty_logo')), findsOneWidget);
    expect(find.byKey(const ValueKey('empty_group_switch_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('empty_new_tab_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('empty_more_menu_btn')), findsOneWidget);
    expect(find.text('No open tabs'), findsNothing);
    expect(find.text('Search or enter URL'), findsNothing);
    expect(find.byTooltip('Marvin'), findsNothing);

    // Tap interactive logo (Arc-style bounce!)
    await tester.tap(find.byKey(const ValueKey('interactive_empty_logo')));
    await tester.pumpAndSettle();

    // Tapping "+" pops up the bottom search bar (no magnifying glass, no chip strip!)
    await tester.tap(find.byKey(const ValueKey('empty_new_tab_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.byIcon(Icons.search_rounded), findsNothing);
    expect(find.text('!yt'), findsNothing);

    // Dismiss search bar without creating an empty stub tab
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('empty_new_tab_btn')), findsOneWidget);

    // Pull bottom dock upwards -> opens Arc-style WindowDeckOverview with ••• menu
    await tester.fling(
      find.byKey(const ValueKey('empty_new_tab_btn')),
      const Offset(0, -360),
      900,
    );
    await tester.pumpAndSettle();

    expect(find.byType(WindowDeckOverview), findsOneWidget);
    expect(find.byKey(const ValueKey('overview_new_tab_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('overview_more_menu_btn')), findsOneWidget);
    expect(find.byTooltip('New Tab Group'), findsOneWidget);
    expect(find.text('Private'), findsNothing);
  });

  testWidgets(
      'PhoneShell preserves BrowserViewportArea element without unmounting across Window Deck open/close',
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

    final viewportFinder = find.byKey(const ValueKey('phone_browser_viewport'));
    expect(viewportFinder, findsOneWidget);
    final initialElement = tester.element(viewportFinder);

    // Open Arc Window Deck via pull-up gesture on zero-tab dock
    await tester.fling(
      find.byKey(const ValueKey('empty_new_tab_btn')),
      const Offset(0, -360),
      900,
    );
    await tester.pumpAndSettle();
    expect(find.byType(WindowDeckOverview), findsOneWidget);

    // Viewport element stays mounted offstage (identical Element instance!)
    final offstageViewportFinder = find.byKey(
      const ValueKey('phone_browser_viewport'),
      skipOffstage: false,
    );
    expect(offstageViewportFinder, findsOneWidget);
    expect(identical(tester.element(offstageViewportFinder), initialElement),
        isTrue);

    // Dismiss Arc Window Deck by tapping empty deck backdrop
    await tester.tap(find.byType(WindowDeckOverview));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await tester.pumpAndSettle();

    expect(viewportFinder, findsOneWidget);
    expect(identical(tester.element(viewportFinder), initialElement), isTrue);
  });

  testWidgets(
      'blank Start Pages never consume hot WebView pool slots and keepAlive tokens stay stable on tab switch',
      (tester) async {
    final adblock = AdblockEngine()..loadDomainsFromString('doubleclick.net');
    final osBridge = OsBridge();
    final tabCache = TabContentCache();
    late MarvDatabase db;
    late BrowserController controller;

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

      // Initial blank tab should not consume a hot WebView slot
      expect(controller.state.hotTabIds, isEmpty);

      final tabA = await controller.openNewTab(url: 'https://example.com/a');
      final tabB = await controller.openNewTab(url: 'https://example.com/b');
      final blankTab = await controller.openNewTab(); // blank Start Page

      expect(controller.state.hotTabIds, [tabA.id, tabB.id]);
      expect(controller.keepAliveFor(blankTab.id), isNull);

      final tokenA = controller.keepAliveFor(tabA.id);
      final tokenB = controller.keepAliveFor(tabB.id);
      expect(tokenA, isNotNull);
      expect(tokenB, isNotNull);

      // Switching A -> B -> blank -> A keeps exact same mount order and KeepAlive tokens!
      await controller.selectTab(tabA.id);
      await controller.selectTab(tabB.id);
      await controller.selectTab(blankTab.id);
      await controller.selectTab(tabA.id);

      expect(controller.state.hotTabIds, [tabA.id, tabB.id]);
      expect(identical(controller.keepAliveFor(tabA.id), tokenA), isTrue);
      expect(identical(controller.keepAliveFor(tabB.id), tokenB), isTrue);

      await db.close();
      osBridge.dispose();
    });
  });

  testWidgets('unlocks Marvin UI on PhoneShell once a Gemini key is configured',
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

    // Open Marvin panel via Riverpod container (e.g. triggered from Ask Marvin / webpage pill)
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PhoneShell)),
    );
    container.read(aiControllerProvider.notifier).openPanel();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('What can Marvin help with?'), findsOneWidget);
    expect(find.text('/summarize'), findsOneWidget);
    expect(find.text('/compare'), findsOneWidget);

    // Drag Marvin's drag handle downward to dismiss the sheet smoothly
    await tester.fling(find.byType(MarvSheetDragHandle), const Offset(0, 420), 1200);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('/summarize'), findsNothing);
  });

  testWidgets(
      'renders TabletShell with top tab strip, sidebar, and Marvin panel when key is set',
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
    expect(find.byTooltip('Marvin (⌘E)'), findsOneWidget);

    await tester.tap(find.byTooltip('Toggle Sidebar (⌘\\)'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('TAB GROUPS'), findsOneWidget);

    await tester.tap(find.byTooltip('Marvin (⌘E)'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('What can Marvin help with?'), findsOneWidget);
  });
}
