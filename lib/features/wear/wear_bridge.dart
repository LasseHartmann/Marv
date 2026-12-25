import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Native Wear OS bridge for Pixel Watch 5 / Wear OS 7.1+:
/// - Haptic rotary crown (`MotionEvent.AXIS_SCROLL`) stream
/// - Native Wear OS speech-to-text (`RecognizerIntent`)
/// - 1-tap "Open on Phone" handoff (`RemoteActivityHelper`)
/// - Watch hardware auto-detection (`FEATURE_WATCH`)
class WearBridge {
  WearBridge();

  static const MethodChannel _osChannel = MethodChannel('com.marv.wear/os');
  static const EventChannel _rotaryChannel =
      EventChannel('com.marv.wear/rotary');

  Stream<double>? _rotaryBroadcast;

  /// Broadcast stream of scaled vertical pixel scroll deltas from the Pixel
  /// Watch 5 rotary crown (positive = scroll down / clockwise).
  Stream<double> get rotaryDeltas {
    if (!Platform.isAndroid) {
      return const Stream<double>.empty();
    }
    _rotaryBroadcast ??= _rotaryChannel
        .receiveBroadcastStream()
        .where((e) => e is num)
        .map((e) => (e as num).toDouble())
        .handleError((_) {})
        .asBroadcastStream();
    return _rotaryBroadcast!;
  }

  Future<bool> isWatchDevice() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _osChannel.invokeMethod<bool>('isWatchDevice');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Launches native Wear OS voice dictation and returns spoken text or null.
  Future<String?> startVoiceInput({String prompt = 'Search or ask Marvin'}) async {
    if (!Platform.isAndroid) return null;
    try {
      final spoken = await _osChannel.invokeMethod<String>(
        'startVoiceInput',
        {'prompt': prompt},
      );
      if (spoken == null || spoken.trim().isEmpty) return null;
      return spoken.trim();
    } catch (_) {
      return null;
    }
  }

  /// Opens [url] directly on the paired Android phone using Wear OS
  /// `RemoteActivityHelper`.
  Future<bool> openOnPhone(String url) async {
    if (!Platform.isAndroid || url.trim().isEmpty) return false;
    try {
      final ok = await _osChannel.invokeMethod<bool>(
        'openOnPhone',
        {'url': url},
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}
