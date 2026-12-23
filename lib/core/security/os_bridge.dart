import 'dart:async';

import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:url_launcher/url_launcher.dart';

/// Platform OS integration bridge:
/// - Android FLAG_SECURE for Private Space
/// - Android Default Browser cold/warm-start URL intents
/// - Biometric authentication (Face ID / Touch ID / Fingerprint)
/// - Safe external app handoff (tel:, mailto:, universal links)
class OsBridge {
  OsBridge() : _localAuth = LocalAuthentication() {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static const MethodChannel _channel = MethodChannel('com.marv.browser/os');
  final LocalAuthentication _localAuth;
  final StreamController<String> _incomingUrlController =
      StreamController<String>.broadcast();

  Stream<String> get incomingUrls => _incomingUrlController.stream;

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onNewUrl') {
      final url = call.arguments as String?;
      if (url != null && url.isNotEmpty) {
        _incomingUrlController.add(url);
      }
    }
  }

  Future<String?> consumeInitialUrl() async {
    try {
      return await _channel.invokeMethod<String>('getInitialUrl');
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> setSecureFlag(bool secure) async {
    try {
      await _channel.invokeMethod<bool>('setSecureFlag', {'secure': secure});
    } on MissingPluginException {
      // iOS handles privacy curtain inside Flutter lifecycle overlay.
    } catch (_) {}
  }

  Future<bool> canUseBiometrics() async {
    try {
      final supported = await _localAuth.isDeviceSupported();
      final canCheck = await _localAuth.canCheckBiometrics;
      return supported || canCheck;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticatePrivateSpace() async {
    try {
      return await _localAuth.authenticate(
        localizedReason: 'Unlock Marv Private Space',
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }

  Future<bool> launchExternalUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    _incomingUrlController.close();
  }
}
