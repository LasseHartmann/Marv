import 'package:flutter/services.dart';

/// OS-level synthetic touch fallback (Android MotionEvent dispatch) for
/// interacting with canvas apps or cross-origin iframes that ignore DOM clicks.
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

  Future<bool> dispatchTap(double physicalX, double physicalY) async {
    try {
      final ok = await _channel.invokeMethod<bool>('dispatchTap', {
        'x': physicalX,
        'y': physicalY,
      });
      return ok == true;
    } catch (_) {
      return false;
    }
  }
}
