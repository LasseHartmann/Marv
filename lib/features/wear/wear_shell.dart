import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/models/browser_models.dart';
import '../../core/providers.dart';
import 'wear_home_screen.dart';
import 'wear_library_screen.dart';
import 'wear_marvin_screen.dart';
import 'wear_reader_screen.dart';
import 'wear_settings_screen.dart';
import 'wear_sync_screen.dart';
import 'wear_tabs_screen.dart';

enum WearDestination {
  home,
  reader,
  tabs,
  marvin,
  readingList,
  bookmarks,
  settings,
  sync,
}

/// Root Wear OS 7.1 smartwatch shell for Google Pixel Watch 5:
/// - True `#000000` OLED theme (`MarvTheme.wearOled()`)
/// - Never instantiates `InAppWebView` or `MobileScanner` (zero Wear OS crashes)
/// - Coordinates Home, Native Wrist Reader, Tabs Deck, Marvin Brief, Offline
///   Reading List, Bookmarks, Settings, and Reverse-QR Phone Sync cleanly.
class WearShell extends ConsumerStatefulWidget {
  const WearShell({
    super.key,
    this.initialDestination = WearDestination.home,
    this.syncOverrideIps,
  });

  final WearDestination initialDestination;
  final List<String>? syncOverrideIps;

  @override
  ConsumerState<WearShell> createState() => _WearShellState();
}

class _WearShellState extends ConsumerState<WearShell> {
  late WearDestination _destination;
  WearDestination _marvinReturnTo = WearDestination.home;
  WearDestination _syncReturnTo = WearDestination.settings;
  bool _autoSummarizeOnMarvin = false;
  StreamSubscription<String>? _incomingUrlSub;

  @override
  void initState() {
    super.initState();
    _destination = widget.initialDestination;
    _wireIncomingUrls();
  }

  Future<void> _wireIncomingUrls() async {
    final osBridge = ref.read(osBridgeProvider);
    _incomingUrlSub = osBridge.incomingUrls.listen((url) {
      if (mounted && url.trim().isNotEmpty) {
        _handleOpenUrl(url, newTab: true);
      }
    });
    final initial = await osBridge.consumeInitialUrl();
    if (mounted && initial != null && initial.trim().isNotEmpty) {
      _handleOpenUrl(initial, newTab: true);
    }
  }

  @override
  void dispose() {
    _incomingUrlSub?.cancel();
    super.dispose();
  }

  void _go(WearDestination dest) {
    if (!mounted) return;
    setState(() => _destination = dest);
  }

  Future<void> _handleSearchInput(String rawInput, {bool newTab = true}) async {
    _go(WearDestination.reader);
    await ref
        .read(wearBrowserControllerProvider.notifier)
        .openInput(rawInput, newTab: newTab);
  }

  Future<void> _handleOpenUrl(String url, {bool newTab = true}) async {
    _go(WearDestination.reader);
    await ref
        .read(wearBrowserControllerProvider.notifier)
        .openUrl(url, newTab: newTab);
  }

  Future<void> _handleOpenReadingListItem(ReadingListItem item) async {
    _go(WearDestination.reader);
    await ref
        .read(wearBrowserControllerProvider.notifier)
        .openReadingListItem(item);
  }

  void _openMarvin({
    required WearDestination returnTo,
    bool autoSummarize = false,
  }) {
    setState(() {
      _marvinReturnTo = returnTo;
      _autoSummarizeOnMarvin = autoSummarize;
      _destination = WearDestination.marvin;
    });
  }

  void _openSync({required WearDestination returnTo}) {
    setState(() {
      _syncReturnTo = returnTo;
      _destination = WearDestination.sync;
    });
  }

  Future<void> _handleSystemBack() async {
    switch (_destination) {
      case WearDestination.home:
        await SystemNavigator.pop();
        return;
      case WearDestination.reader:
        final wentBack =
            await ref.read(wearBrowserControllerProvider.notifier).goBack();
        if (!wentBack) _go(WearDestination.home);
        return;
      case WearDestination.marvin:
        _go(_marvinReturnTo);
        return;
      case WearDestination.sync:
        _go(_syncReturnTo);
        return;
      case WearDestination.tabs:
      case WearDestination.readingList:
      case WearDestination.bookmarks:
      case WearDestination.settings:
        _go(WearDestination.home);
        return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final initialized = ref.watch(
      wearBrowserControllerProvider.select((s) => s.isInitialized),
    );

    return Theme(
      data: MarvTheme.wearOled(),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          await _handleSystemBack();
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: !initialized
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.asset(
                          'assets/icon/marv_logo.png',
                          width: 44,
                          height: 44,
                          cacheWidth: 140,
                          cacheHeight: 140,
                        ),
                      ),
                      const SizedBox(height: 10),
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ],
                  ),
                )
              : AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: KeyedSubtree(
                    key: ValueKey(_destination),
                    child: _buildCurrentDestination(),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildCurrentDestination() {
    switch (_destination) {
      case WearDestination.home:
        return WearHomeScreen(
          onSearchSubmitted: (q) => _handleSearchInput(q, newTab: true),
          onOpenTabs: () => _go(WearDestination.tabs),
          onOpenReadingList: () => _go(WearDestination.readingList),
          onOpenBookmarks: () => _go(WearDestination.bookmarks),
          onOpenMarvin: () => _openMarvin(
            returnTo: WearDestination.home,
            autoSummarize: false,
          ),
          onOpenSettings: () => _go(WearDestination.settings),
        );

      case WearDestination.reader:
        return WearReaderScreen(
          onBackToHome: () => _go(WearDestination.home),
          onOpenMarvinForPage: () => _openMarvin(
            returnTo: WearDestination.reader,
            autoSummarize: true,
          ),
          onOpenTabs: () => _go(WearDestination.tabs),
        );

      case WearDestination.tabs:
        return WearTabsScreen(
          onSelectTab: (tabId) {
            ref.read(wearBrowserControllerProvider.notifier).selectTab(tabId);
            _go(WearDestination.reader);
          },
          onNewTabInput: (q) => _handleSearchInput(q, newTab: true),
          onBackToHome: () => _go(WearDestination.home),
        );

      case WearDestination.marvin:
        return WearMarvinScreen(
          autoSummarizePage: _autoSummarizeOnMarvin,
          onBack: () => _go(_marvinReturnTo),
          onOpenSyncFromPhone: () => _openSync(returnTo: WearDestination.marvin),
          onOpenUrl: (url) => _handleOpenUrl(url, newTab: true),
        );

      case WearDestination.readingList:
        return WearLibraryScreen(
          mode: WearLibraryMode.readingList,
          onOpenUrl: (url) => _handleOpenUrl(url, newTab: true),
          onOpenReadingListItem: _handleOpenReadingListItem,
          onBack: () => _go(WearDestination.home),
        );

      case WearDestination.bookmarks:
        return WearLibraryScreen(
          mode: WearLibraryMode.bookmarks,
          onOpenUrl: (url) => _handleOpenUrl(url, newTab: true),
          onOpenReadingListItem: _handleOpenReadingListItem,
          onBack: () => _go(WearDestination.home),
        );

      case WearDestination.settings:
        return WearSettingsScreen(
          onOpenSyncFromPhone: () =>
              _openSync(returnTo: WearDestination.settings),
          onBack: () => _go(WearDestination.home),
        );

      case WearDestination.sync:
        return WearSyncScreen(
          overrideIps: widget.syncOverrideIps,
          onBack: () => _go(_syncReturnTo),
        );
    }
  }
}
