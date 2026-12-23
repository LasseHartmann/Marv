import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'backup/backup_service.dart';
import 'database/marv_database.dart';
import 'models/browser_models.dart';
import 'security/os_bridge.dart';
import '../engine/native_input_channel.dart';
import '../features/adblock/adblock_engine.dart';
import '../features/downloads/download_controller.dart';
import '../features/omnibar/omnibar_parser.dart';
import '../features/tabs/browser_controller.dart';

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

final liveSuggestionServiceProvider = Provider<LiveSuggestionService>((ref) {
  return LiveSuggestionService();
});

final bridgeScriptProvider = Provider<String>((ref) {
  throw UnimplementedError('Bridge JS script must be overridden in ProviderScope');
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
  final ctrl = BrowserController(
    db: db,
    adblock: adblock,
    osBridge: osBridge,
  );
  ctrl.initialize();
  return ctrl;
});
