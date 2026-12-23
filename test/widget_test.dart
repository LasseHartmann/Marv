import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:marv/ai/providers/ai_provider_registry.dart';
import 'package:marv/ai/state/ai_controller.dart';
import 'package:marv/ai/storage/ai_key_vault.dart';
import 'package:marv/ai/context/tab_content_cache.dart';
import 'package:marv/app/marv_app.dart';
import 'package:marv/app/theme/marv_theme.dart';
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
    // Zero-tabs screen: interactive logo with zero text & ONLY + New Tab and ••• Menu (no Tab Groups, no search bar!)
    final logoFinder = find.byKey(const ValueKey('interactive_empty_logo'));
    expect(logoFinder, findsOneWidget);
    expect(find.byKey(const ValueKey('empty_group_switch_btn')), findsNothing);
    expect(find.byKey(const ValueKey('empty_new_tab_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('empty_more_menu_btn')), findsOneWidget);
    expect(find.text('No open tabs'), findsNothing);
    expect(find.text('Search or enter URL'), findsNothing);
    expect(find.byTooltip('Marvin'), findsNothing);

    // Multi-gesture interactive logo: tap, double-tap, press-and-hold, drag, and 2-finger pinch + spin!
    await tester.tap(logoFinder);
    await tester.pumpAndSettle();

    // Double-tap 3D flip
    final center = tester.getCenter(logoFinder);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(center);
    await tester.pumpAndSettle();

    // Press-and-hold charge & release burst
    final holdGesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 950));
    await holdGesture.moveBy(const Offset(24, -18));
    await tester.pump(const Duration(milliseconds: 80));
    await holdGesture.up();
    await tester.pumpAndSettle();

    // 1-finger Arc fidget-spinner momentum flick -> freewheels then auto-straightens upright!
    await tester.flingFrom(
      center + const Offset(0, -42),
      const Offset(120, 0),
      1400,
    );
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pumpAndSettle();

    // 2-finger pinch (stretch) + spin (Z rotation)
    final p1 = await tester.startGesture(center + const Offset(-30, 0));
    final p2 = await tester.startGesture(center + const Offset(30, 0));
    await tester.pump(const Duration(milliseconds: 30));
    await p1.moveTo(center + const Offset(-20, -65));
    await p2.moveTo(center + const Offset(20, 65));
    await tester.pump(const Duration(milliseconds: 50));
    await p1.up();
    await p2.up();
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

    // Opening Arc WindowDeckOverview on Phone has NO Tab Groups strip and keeps ••• menu
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PhoneShell)),
    );
    container.read(browserControllerProvider.notifier).setTabOverviewOpen(true);
    await tester.pumpAndSettle();

    expect(find.byType(WindowDeckOverview), findsOneWidget);
    expect(find.byKey(const ValueKey('overview_new_tab_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('overview_more_menu_btn')), findsOneWidget);
    expect(find.byTooltip('New Tab Group'), findsNothing);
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

    // Open Arc Window Deck
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PhoneShell)),
    );
    container.read(browserControllerProvider.notifier).setTabOverviewOpen(true);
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
      'Phone WindowDeckOverview hides Tab Groups and pops into zero-tabs homescreen when last tab closes',
      (tester) async {
    final adblock = AdblockEngine()..loadDomainsFromString('doubleclick.net');
    final osBridge = OsBridge();
    final tabCache = TabContentCache();
    late MarvDatabase db;
    late BrowserController controller;
    late String tabId;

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
      final tab = await controller.openNewTab(url: 'https://example.com');
      tabId = tab.id;
    });
    addTearDown(() async {
      await tester.runAsync(() => db.close());
      osBridge.dispose();
    });

    var dismissed = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          browserControllerProvider.overrideWith((_) => controller),
        ],
        child: MaterialApp(
          theme: MarvTheme.light(),
          home: Scaffold(
            body: WindowDeckOverview(
              isTablet: false,
              onSelectTab: (_) async {},
              onDismiss: () => dismissed = true,
              onCreateNewTab: () async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Phone WindowDeckOverview has NO Tab Group controls
    expect(find.byTooltip('New Tab Group'), findsNothing);
    final cardFinder = find.byKey(ValueKey('deck_window_$tabId'));
    expect(cardFinder, findsOneWidget);

    // Swipe UP on the last remaining tab -> closes it & dismisses into zero-tabs homescreen
    // with ZERO intrusive bottom SnackBar popup!
    await tester.fling(cardFinder, const Offset(0, -320), 1200);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pumpAndSettle();

    expect(controller.state.tabs, isEmpty);
    expect(controller.state.activeTab, isNull);
    expect(dismissed, isTrue);
    expect(find.byType(SnackBar), findsNothing);
    expect(controller.state.recentlyClosedTabs, hasLength(1));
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

    // Open Search Overlay via "+" -> right-side Marvin AI button appears when key is set
    await tester.tap(find.byKey(const ValueKey('empty_new_tab_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('omnibar_ask_marvin_btn')), findsOneWidget);

    // Capture EditableTextState before typing -> must stay mounted & focused when
    // suggestions appear after typing the first letter (no keyboard collapse!)
    final initialEditableState =
        tester.state<EditableTextState>(find.byType(EditableText));
    expect(FocusManager.instance.primaryFocus, isNotNull);

    // Typing "!" yields bottom-up suggestions capped at <= 4 items
    await tester.enterText(find.byType(TextField), '!');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await tester.pumpAndSettle();
    final suggestionTiles = find.descendant(
      of: find.byKey(const ValueKey('omnibar_suggestions_list')),
      matching: find.byType(ListTile),
    );
    expect(suggestionTiles.evaluate().length, lessThanOrEqualTo(4));
    expect(suggestionTiles.evaluate().length, greaterThan(0));
    expect(
      identical(
        tester.state<EditableTextState>(find.byType(EditableText)),
        initialEditableState,
      ),
      isTrue,
    );
    expect(FocusManager.instance.primaryFocus, isNotNull);

    // Clear text and tap right-side AI button inside search bar -> opens clean Marvin sheet!
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('omnibar_ask_marvin_btn')));
    await tester.pump(const Duration(milliseconds: 350));

    // Ultra-clean Marvin UI: no starter cards, no @ or / buttons, no header tune icon; has ••• menu
    expect(find.text('Ask Marvin anything'), findsOneWidget);
    expect(find.text('/summarize'), findsNothing);
    expect(find.text('/compare'), findsNothing);
    expect(find.byIcon(Icons.alternate_email_rounded), findsNothing);
    expect(find.byIcon(Icons.bolt_rounded), findsNothing);
    expect(find.byIcon(Icons.tune_rounded), findsNothing);
    expect(find.byKey(const ValueKey('marvin_more_menu_btn')), findsOneWidget);

    // Drag Marvin's drag handle downward to dismiss the sheet smoothly
    await tester.fling(find.byType(MarvSheetDragHandle), const Offset(0, 420), 1200);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Ask Marvin anything'), findsNothing);

    // Open ••• Quick Menu -> Settings -> toggle Marvin Mode & open Gestures & Shortcuts tutorial
    await tester.tap(find.byKey(const ValueKey('empty_more_menu_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    final marvinModeSwitch = find.byKey(const ValueKey('settings_marvin_mode_switch'));
    expect(marvinModeSwitch, findsOneWidget);
    await tester.tap(marvinModeSwitch);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(PhoneShell)),
    );
    expect(container.read(aiControllerProvider).settings.marvinMode, isTrue);

    await tester.tap(find.byKey(const ValueKey('settings_tutorial_tile')));
    await tester.pumpAndSettle();

    expect(find.text('Gestures & Shortcuts'), findsAtLeastNWidgets(1));
    expect(find.text('@tab'), findsOneWidget);
    expect(find.text('/summarize'), findsOneWidget);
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
    expect(find.byIcon(Icons.verified_user_outlined), findsNothing);

    await tester.tap(find.byTooltip('Toggle Sidebar (⌘\\)'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('TAB GROUPS'), findsOneWidget);

    await tester.tap(find.byTooltip('Marvin (⌘E)'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Ask Marvin anything'), findsOneWidget);
  });
}
