import 'package:flutter/services.dart';

/// Reserved Phase 2 seam for OS-level synthetic touch/scroll input
/// (e.g. Android MotionEvent injection when interacting with canvas apps
/// or cross-origin iframes that ignore DOM synthetic events).
class NativeInputChannel {
  static const MethodChannel _channel =
      MethodChannel('com.marv.browser/native_input');

  Future<Map<String, dynamic>> getCapabilities() async {
    try {
      final res =
          await _channel.invokeMapMethod<String, dynamic>('getCapabilities');
      return res ?? const {'phase2Ready': false};
    } on MissingPluginException {
      return const {'phase2Ready': false};
    } catch (_) {
      return const {'phase2Ready': false};
    }
  }
}
