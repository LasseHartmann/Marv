import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../ai/ui/ai_settings_screen.dart';
import '../../app/theme/marv_theme.dart';
import '../../core/database/marv_database.dart';
import '../../core/providers.dart';
import '../../core/security/private_space_gate.dart';
import '../../core/widgets/marv_toast.dart';
import '../downloads/downloads_sheet.dart';
import '../library/library_sheet.dart';
import '../page_tools/site_info_sheet.dart';
import '../settings/settings_sheet.dart';
import '../tabs/tab_switcher_sheet.dart';
import '../wear/wear_shell.dart';
import 'phone_shell.dart';
import 'tablet_shell.dart';

class MarvBrowserHome extends ConsumerStatefulWidget {
  const MarvBrowserHome({super.key});

  @override
  ConsumerState<MarvBrowserHome> createState() => _MarvBrowserHomeState();
}

class _MarvBrowserHomeState extends ConsumerState<MarvBrowserHome>
    with WidgetsBindingObserver {
  bool _detectedWatchHardware = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_formFactorOverride == 'auto') {
      _detectWatchHardware();
    }
  }

  Future<void> _detectWatchHardware() async {
    final isWatch = await ref.read(wearBridgeProvider).isWatchDevice();
    if (mounted && isWatch) {
      setState(() => _detectedWatchHardware = true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool get _isWear => _formFactorOverride == 'wear' || _detectedWatchHardware;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isWear) return;
    ref.read(browserControllerProvider.notifier).onAppLifecycleChanged(state);
  }

  @override
  void didHaveMemoryPressure() {
    if (_isWear) return;
    ref.read(browserControllerProvider.notifier).onMemoryPressure();
  }

  void _openTabSwitcher(bool isTablet) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (_, _, _) => TabSwitcherSheet(
          isTablet: isTablet,
          onOpenQuickMenu: _openPhoneQuickMenu,
        ),
        transitionsBuilder: (_, anim, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
          child: child,
        ),
      ),
    );
  }

  void _openSiteInfo() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const SiteInfoSheet(),
    );
  }

  void _openLibrary(int initialTab) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => LibrarySheet(initialTabIndex: initialTab),
    );
  }

  void _openDownloads() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const DownloadsSheet(),
    );
  }

  void _openSettings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const SettingsSheet(),
    );
  }

  void _openAiSettings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const AiSettingsSheet(),
    );
  }

  void _openPhoneQuickMenu() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PhoneQuickMenuSheet(
        onOpenBookmarks: () {
          Navigator.pop(context);
          _openLibrary(0);
        },
        onOpenReadingList: () {
          Navigator.pop(context);
          _openLibrary(1);
        },
        onOpenHistory: () {
          Navigator.pop(context);
          _openLibrary(2);
        },
        onOpenDownloads: () {
          Navigator.pop(context);
          _openDownloads();
        },
        onOpenSiteInfo: () {
          Navigator.pop(context);
          _openSiteInfo();
        },
        onOpenSettings: () {
          Navigator.pop(context);
          _openSettings();
        },
      ),
    );
  }

  static const String _formFactorOverride = String.fromEnvironment(
    'MARV_FORM_FACTOR',
    defaultValue: 'auto',
  );

  @override
  Widget build(BuildContext context) {
    final isWear = _formFactorOverride == 'wear' || _detectedWatchHardware;
    if (isWear) {
      return const WearShell();
    }

    final isInitialized = ref.watch(
      browserControllerProvider.select((s) => s.isInitialized),
    );
    final privateGate = ref.watch(
      browserControllerProvider.select(
        (s) => (
          show: s.isPrivateSpaceActive &&
              (s.privateSpaceLocked || s.privacyCurtainActive),
          curtainOnly: s.privacyCurtainActive && !s.privateSpaceLocked,
        ),
      ),
    );
    final ctrl = ref.read(browserControllerProvider.notifier);
    final width = MediaQuery.sizeOf(context).width;
    final isTablet = switch (_formFactorOverride) {
      'phone' => false,
      'tablet' => true,
      _ => width >= 768,
    };

    ctrl.updatePoolCapacityForScreen(isTablet ? 1024 : 390);

    if (!isInitialized) {
      return Scaffold(
        backgroundColor: context.marv.canvas,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.asset(
                  'assets/icon/marv_logo.png',
                  width: 58,
                  height: 58,
                  cacheWidth: 180,
                  cacheHeight: 180,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Marv',
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.9,
                  color: context.marv.inkPrimary,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: context.marv.accent,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final state = ref.read(browserControllerProvider);
        if (state.tabOverviewOpen) {
          ctrl.setTabOverviewOpen(false);
          return;
        }
        final aiState = ref.read(aiControllerProvider);
        if (aiState.panelOpen) {
          ref.read(aiControllerProvider.notifier).closePanel();
          return;
        }
        if (state.omnibarOpen) {
          ctrl.setOmnibarOpen(false);
          return;
        }
        if (state.findInPageOpen) {
          await ctrl.closeFindInPage();
          return;
        }
        final activeTab = state.focusedTab;
        if (activeTab != null && activeTab.canGoBack) {
          await ctrl.goBack();
          return;
        }
        await SystemNavigator.pop();
      },
      child: Stack(
        children: [
          if (isTablet)
            TabletShell(
              onOpenTabSwitcher: () => _openTabSwitcher(true),
              onOpenSiteInfo: _openSiteInfo,
              onOpenBookmarks: () => _openLibrary(0),
              onOpenReadingList: () => _openLibrary(1),
              onOpenHistory: () => _openLibrary(2),
              onOpenDownloads: _openDownloads,
              onOpenSettings: _openSettings,
              onCreateSpace: () => showSpaceEditorDialog(context, ref),
              onOpenAiSettings: _openAiSettings,
            )
          else
            PhoneShell(
              onOpenSiteInfo: _openSiteInfo,
              onOpenQuickMenu: _openPhoneQuickMenu,
              onOpenBookmarks: () => _openLibrary(0),
              onOpenReadingList: () => _openLibrary(1),
              onOpenHistory: () => _openLibrary(2),
              onOpenDownloads: _openDownloads,
              onOpenAiSettings: _openAiSettings,
            ),

          // Private Space Biometric Lock / App-Switcher Privacy Curtain
          if (privateGate.show)
            PrivateSpaceGateOverlay(
              isCurtainOnly: privateGate.curtainOnly,
            ),
        ],
      ),
    );
  }
}

class _PhoneQuickMenuSheet extends ConsumerWidget {
  const _PhoneQuickMenuSheet({
    required this.onOpenBookmarks,
    required this.onOpenReadingList,
    required this.onOpenHistory,
    required this.onOpenDownloads,
    required this.onOpenSiteInfo,
    required this.onOpenSettings,
  });

  final VoidCallback onOpenBookmarks;
  final VoidCallback onOpenReadingList;
  final VoidCallback onOpenHistory;
  final VoidCallback onOpenDownloads;
  final VoidCallback onOpenSiteInfo;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(browserControllerProvider);
    final ctrl = ref.read(browserControllerProvider.notifier);
    final palette = context.marv;
    final tab = state.activeTab;
    final hasPage = tab != null && !tab.isBlank;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 4,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: palette.hairline,
                borderRadius: BorderRadius.circular(999),
              ),
            ),

            // Top Nav Row (Back, Forward, New Tab, Private, Share)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _CircleMenuButton(
                  icon: Icons.arrow_back_rounded,
                  label: 'Back',
                  enabled: tab?.canGoBack ?? false,
                  onTap: () {
                    Navigator.pop(context);
                    ctrl.goBack();
                  },
                ),
                _CircleMenuButton(
                  icon: Icons.arrow_forward_rounded,
                  label: 'Forward',
                  enabled: tab?.canGoForward ?? false,
                  onTap: () {
                    Navigator.pop(context);
                    ctrl.goForward();
                  },
                ),
                _CircleMenuButton(
                  icon: Icons.add_rounded,
                  label: 'New Tab',
                  onTap: () {
                    Navigator.pop(context);
                    ctrl.setTabOverviewOpen(false);
                    ctrl.setOmnibarOpen(true, forNewTab: true);
                  },
                ),
                _CircleMenuButton(
                  icon: Icons.shield_outlined,
                  label: state.isPrivateSpaceActive ? 'Main' : 'Private',
                  highlight: state.isPrivateSpaceActive,
                  onTap: () {
                    Navigator.pop(context);
                    ctrl.switchSpace(
                      state.isPrivateSpaceActive
                          ? MarvDatabase.mainGroupId
                          : MarvDatabase.privateSpaceId,
                    );
                  },
                ),
                _CircleMenuButton(
                  icon: Icons.ios_share_rounded,
                  label: 'Share',
                  enabled: hasPage,
                  onTap: () {
                    Navigator.pop(context);
                    if (hasPage) {
                      final uri = Uri.tryParse(tab.url);
                      if (uri != null) {
                        SharePlus.instance.share(ShareParams(uri: uri));
                      }
                    }
                  },
                ),
              ],
            ),

            const SizedBox(height: 16),
            Divider(height: 1, color: palette.hairline),
            const SizedBox(height: 8),

            // Page actions when viewing a web page
            if (hasPage) ...[
              Row(
                children: [
                  Expanded(
                    child: _MenuTile(
                      icon: Icons.find_in_page_outlined,
                      label: 'Find in Page',
                      onTap: () {
                        Navigator.pop(context);
                        ctrl.openFindInPage();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MenuTile(
                      icon: tab.isDesktopMode
                          ? Icons.smartphone_rounded
                          : Icons.desktop_mac_outlined,
                      label: tab.isDesktopMode ? 'Mobile Site' : 'Desktop Site',
                      onTap: () {
                        Navigator.pop(context);
                        ctrl.toggleDesktopMode();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _MenuTile(
                      icon: Icons.verified_user_outlined,
                      label: 'Site Shield & Zoom',
                      onTap: onOpenSiteInfo,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MenuTile(
                      icon: Icons.bookmark_add_outlined,
                      label: 'Save to Reading List',
                      onTap: () async {
                        Navigator.pop(context);
                        await ctrl.saveFocusedTabToReadingList();
                        if (context.mounted) {
                          MarvToast.show(
                            context,
                            'Saved to Reading List',
                            icon: Icons.bookmark_added_rounded,
                          );
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],

            // Reopen most recently closed tab (replaces intrusive bottom Undo popup)
            if (state.recentlyClosedTabs.isNotEmpty) ...[
              _MenuTile(
                icon: Icons.restore_rounded,
                label: 'Reopen "${state.recentlyClosedTabs.first.title}"',
                onTap: () {
                  Navigator.pop(context);
                  ctrl.setTabOverviewOpen(false);
                  ctrl.reopenLastClosedTab();
                },
              ),
              const SizedBox(height: 8),
            ],

            // Library & Settings Grid
            Row(
              children: [
                Expanded(
                  child: _MenuTile(
                    icon: Icons.bookmark_outline_rounded,
                    label: 'Bookmarks',
                    onTap: onOpenBookmarks,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _MenuTile(
                    icon: Icons.chrome_reader_mode_outlined,
                    label: 'Reading List',
                    onTap: onOpenReadingList,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _MenuTile(
                    icon: Icons.history_rounded,
                    label: 'History',
                    onTap: onOpenHistory,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _MenuTile(
                    icon: Icons.download_outlined,
                    label: 'Downloads',
                    onTap: onOpenDownloads,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _MenuTile(
              icon: Icons.tune_rounded,
              label: 'Settings',
              onTap: onOpenSettings,
            ),
          ],
        ),
      ),
    );
  }
}

class _CircleMenuButton extends StatelessWidget {
  const _CircleMenuButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.enabled = true,
    this.highlight = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool enabled;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return Opacity(
      opacity: enabled ? 1.0 : 0.38,
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: Column(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: highlight
                    ? palette.privateAccent.withValues(alpha: 0.18)
                    : palette.surfaceElevated,
                shape: BoxShape.circle,
                border: Border.all(
                  color: highlight ? palette.privateAccent : palette.hairline,
                ),
              ),
              child: Icon(
                icon,
                size: 20,
                color: highlight ? palette.privateAccent : palette.inkPrimary,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              label,
              style: TextStyle(fontSize: 11.5, color: palette.inkSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return Material(
      color: palette.surfaceElevated,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: palette.hairline),
          ),
          child: Row(
            children: [
              Icon(icon, size: 18, color: palette.inkSecondary),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: palette.inkPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
