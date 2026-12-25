import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/providers.dart';
import '../../core/transfer/wifi_transfer_service.dart';
import '../../core/widgets/marv_qr_code.dart';
import 'widgets/wear_curved_chrome.dart';

/// Zero-typing Reverse-QR Phone-to-Watch Wi-Fi Sync screen:
/// Because Pixel Watch 5 has no camera, the Watch starts an ephemeral
/// AES-256-GCM LAN HTTP receiver and shows a circular-safe QR code that
/// Phone Marv scans (`Settings -> Receive via QR / Wi-Fi`) to push AI API
/// keys, Marvin Mode, bookmarks, reading list, and search engines in 1 tap.
class WearSyncScreen extends ConsumerStatefulWidget {
  const WearSyncScreen({
    super.key,
    required this.onBack,
    this.overrideIps,
  });

  final VoidCallback onBack;
  final List<String>? overrideIps;

  @override
  ConsumerState<WearSyncScreen> createState() => _WearSyncScreenState();
}

class _WearSyncScreenState extends ConsumerState<WearSyncScreen> {
  WifiWatchReceiveSession? _session;
  StreamSubscription<WifiWatchReceiverStatus>? _statusSub;
  WifiWatchReceiverStatus _status = WifiWatchReceiverStatus.waiting;
  bool _starting = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _startReceiver();
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    _session?.close();
    super.dispose();
  }

  Future<void> _startReceiver() async {
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      final transfer = ref.read(wifiTransferServiceProvider);
      final session = await transfer.startWatchReceiveSession(
        db: ref.read(databaseProvider),
        keyVault: ref.read(aiKeyVaultProvider),
        passwordVault: ref.read(passwordVaultProvider),
        overrideIps: widget.overrideIps,
      );
      if (!mounted) {
        await session.close();
        return;
      }
      _statusSub?.cancel();
      _statusSub = session.statusStream.listen((next) async {
        if (!mounted) return;
        setState(() => _status = next);
        if (next == WifiWatchReceiverStatus.completed) {
          HapticFeedback.heavyImpact();
          await ref
              .read(wearBrowserControllerProvider.notifier)
              .reloadAfterSync();
          await ref.read(aiControllerProvider.notifier).initialize();
        }
      });
      setState(() {
        _session = session;
        _status = session.status;
        _starting = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _starting = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final hInset = WearLayout.horizontalInset(context);
    final qrSide = WearLayout.inscribedSquareSide(context);

    return WearSwipeBackWrapper(
      onBack: widget.onBack,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: hInset,
                vertical: 22,
              ),
              child: _buildBody(palette, qrSide),
            ),
          ),
          const WearTopClockHeader(subtitle: 'Phone Sync'),
        ],
      ),
    );
  }

  Widget _buildBody(MarvPalette palette, double qrSide) {
    if (_starting) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: palette.accent,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Starting encrypted Wi-Fi receiver…',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: palette.inkSecondary),
          ),
        ],
      );
    }

    if (_error != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.wifi_off_rounded, size: 28, color: palette.dangerRed),
          const SizedBox(height: 8),
          Text(
            _error!,
            textAlign: TextAlign.center,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.2, color: palette.inkSecondary),
          ),
          const SizedBox(height: 10),
          WearMenuPill(
            icon: Icons.refresh_rounded,
            title: 'Retry',
            onTap: _startReceiver,
          ),
        ],
      );
    }

    if (_status == WifiWatchReceiverStatus.completed) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.check_circle_rounded,
            size: 46,
            color: palette.shieldGreen,
          ),
          const SizedBox(height: 8),
          Text(
            'Synced with Phone!',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: palette.inkPrimary,
            ),
          ),
          const SizedBox(height: 4),
          if (_session != null && _session!.summaryLines.isNotEmpty)
            Text(
              _session!.summaryLines.join(' · '),
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.8, color: palette.inkSecondary),
            ),
          const SizedBox(height: 10),
          WearMenuPill(
            icon: Icons.check_rounded,
            title: 'Done',
            onTap: widget.onBack,
          ),
        ],
      );
    }

    if (_status == WifiWatchReceiverStatus.expired) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.timer_off_outlined, size: 28, color: palette.inkMuted),
          const SizedBox(height: 8),
          Text(
            'QR expired',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: palette.inkPrimary,
            ),
          ),
          const SizedBox(height: 10),
          WearMenuPill(
            icon: Icons.refresh_rounded,
            title: 'New QR Code',
            onTap: _startReceiver,
          ),
        ],
      );
    }

    final qrData = _session!.pairingUri;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 10),
        MarvQrCode(
          key: const ValueKey('wear_sync_qr_code'),
          data: qrData,
          size: qrSide * 0.9,
        ),
        const SizedBox(height: 7),
        Text(
          _status == WifiWatchReceiverStatus.receiving
              ? 'Receiving encrypted data…'
              : 'Scan in Phone Marv → Settings',
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w500,
            color: palette.inkSecondary,
          ),
        ),
      ],
    );
  }
}
