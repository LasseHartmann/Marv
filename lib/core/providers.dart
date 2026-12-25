import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ai/context/tab_content_cache.dart';
import '../ai/providers/ai_provider_registry.dart';
import '../ai/state/ai_controller.dart';
import '../ai/storage/ai_key_vault.dart';
import '../engine/native_input_channel.dart';
import '../features/adblock/adblock_engine.dart';
import '../features/downloads/download_controller.dart';
import '../features/omnibar/omnibar_parser.dart';
import '../features/tabs/browser_controller.dart';
import '../features/wear/wear_bridge.dart';
import '../features/wear/wear_browser_controller.dart';
import '../features/wear/wear_web_engine.dart';
import 'backup/backup_service.dart';
import 'backup/browser_data_importer.dart';
import 'database/marv_database.dart';
import 'models/browser_models.dart';
import 'security/os_bridge.dart';
import 'security/password_vault.dart';
import 'transfer/wifi_transfer_service.dart';

final databaseProvider = Provider<MarvDatabase>((ref) {
  throw UnimplementedError('MarvDatabase must be overridden in ProviderScope');
});

final adblockEngineProvider = Provider<AdblockEngine>((ref) {
  throw UnimplementedError('AdblockEngine must be overridden in ProviderScope');
});

final osBridgeProvider = Provider<OsBridge>((ref) {
  final bridge = OsBridge();
  ref.onDispose(bridge.dispose);
  return bridge;
});

final nativeInputChannelProvider = Provider<NativeInputChannel>((ref) {
  return NativeInputChannel();
});

final backupServiceProvider = Provider<BackupService>((ref) {
  return BackupService();
});

final browserDataImporterProvider = Provider<BrowserDataImporter>((ref) {
  return BrowserDataImporter();
});

final wifiTransferServiceProvider = Provider<WifiTransferService>((ref) {
  return WifiTransferService();
});

final liveSuggestionServiceProvider = Provider<LiveSuggestionService>((ref) {
  return LiveSuggestionService();
});

final bridgeScriptProvider = Provider<String>((ref) {
  throw UnimplementedError('Bridge JS script must be overridden in ProviderScope');
});

final aiKeyVaultProvider = Provider<AiKeyVault>((ref) {
  return AiKeyVault();
});

final passwordVaultProvider = Provider<PasswordVault>((ref) {
  return PasswordVault();
});

final tabContentCacheProvider = Provider<TabContentCache>((ref) {
  return TabContentCache();
});

final aiProviderRegistryProvider = Provider<AiProviderRegistry>((ref) {
  return AiProviderRegistry();
});

final wearBridgeProvider = Provider<WearBridge>((ref) {
  return WearBridge();
});

final wearWebEngineProvider = Provider<WearWebEngine>((ref) {
  final adblock = ref.watch(adblockEngineProvider);
  return WearWebEngine(adblock: adblock);
});

final wearBrowserControllerProvider =
    StateNotifierProvider<WearBrowserController, WearBrowserState>((ref) {
  final db = ref.watch(databaseProvider);
  final engine = ref.watch(wearWebEngineProvider);
  final ctrl = WearBrowserController(db: db, engine: engine);
  ctrl.initialize();
  return ctrl;
});

final downloadControllerProvider =
    StateNotifierProvider<DownloadController, List<DownloadItem>>((ref) {
  final db = ref.watch(databaseProvider);
  final ctrl = DownloadController(db);
  ctrl.load();
  return ctrl;
});

final browserControllerProvider =
    StateNotifierProvider<BrowserController, BrowserState>((ref) {
  final db = ref.watch(databaseProvider);
  final adblock = ref.watch(adblockEngineProvider);
  final osBridge = ref.watch(osBridgeProvider);
  final tabCache = ref.watch(tabContentCacheProvider);
  final ctrl = BrowserController(
    db: db,
    adblock: adblock,
    osBridge: osBridge,
    tabCache: tabCache,
  );
  ctrl.initialize();
  return ctrl;
});

final aiControllerProvider = StateNotifierProvider<AiController, AiState>((ref) {
  final db = ref.watch(databaseProvider);
  final keyVault = ref.watch(aiKeyVaultProvider);
  final registry = ref.watch(aiProviderRegistryProvider);
  final browserCtrl = ref.watch(browserControllerProvider.notifier);
  final tabCache = ref.watch(tabContentCacheProvider);
  final nativeInput = ref.watch(nativeInputChannelProvider);
  final ctrl = AiController(
    db: db,
    keyVault: keyVault,
    providerRegistry: registry,
    browserController: browserCtrl,
    tabCache: tabCache,
    nativeInput: nativeInput,
  );
  ctrl.initialize();
  return ctrl;
});
