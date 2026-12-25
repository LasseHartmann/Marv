import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../ai/ui/marv_prism_icon.dart';
import '../../app/theme/marv_theme.dart';
import '../../core/providers.dart';
import '../../core/transfer/wifi_transfer_service.dart';
import '../../core/widgets/marv_qr_code.dart';
import '../../core/widgets/marv_sheet_drag_header.dart';
import '../../core/widgets/marv_toast.dart';

// ---------------------------------------------------------------------------
// 1. Direct Offline Marvin API Key QR Share Sheet
// ---------------------------------------------------------------------------

class ApiKeyQrShareSheet extends ConsumerStatefulWidget {
  const ApiKeyQrShareSheet({
    super.key,
    this.onlyProviderId,
  });

  /// When set, shares only this provider's API key; otherwise shares all
  /// configured API keys.
  final String? onlyProviderId;

  @override
  ConsumerState<ApiKeyQrShareSheet> createState() => _ApiKeyQrShareSheetState();
}

class _ApiKeyQrShareSheetState extends ConsumerState<ApiKeyQrShareSheet> {
  final DraggableScrollableController _sheetCtrl =
      DraggableScrollableController();
  String? _qrData;
  List<String> _providerNames = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _prepareQr();
  }

  @override
  void dispose() {
    _sheetCtrl.dispose();
    super.dispose();
  }

  Future<void> _prepareQr() async {
    try {
      final db = ref.read(databaseProvider);
      final vault = ref.read(aiKeyVaultProvider);
      final transfer = ref.read(wifiTransferServiceProvider);

      final configs = await db.getAiProviderConfigs();
      final keys = await vault.readAllKeys();
      final settings = await db.getAiSettings();

      final entries = <QrSharedApiKeyEntry>[];
      for (final cfg in configs) {
        if (widget.onlyProviderId != null && cfg.id != widget.onlyProviderId) {
          continue;
        }
        final key = keys[cfg.id];
        if (key == null || key.trim().isEmpty) continue;
        entries.add(
          QrSharedApiKeyEntry(
            providerId: cfg.id,
            name: cfg.name,
            type: cfg.type,
            baseUrl: cfg.baseUrl,
            chatModel: cfg.chatModel,
            visionModel: cfg.visionModel,
            apiKey: key.trim(),
          ),
        );
      }

      if (entries.isEmpty) {
        if (mounted) {
          setState(() => _error = 'No configured API keys found to share.');
        }
        return;
      }

      final activeId = widget.onlyProviderId ??
          (entries.any((e) => e.providerId == settings.activeProviderId)
              ? settings.activeProviderId
              : entries.first.providerId);

      final qr = transfer.encodeApiKeyQr(
        entries: entries,
        activeProviderId: activeId,
      );
      if (mounted) {
        setState(() {
          _qrData = qr;
          _providerNames = entries.map((e) => '${e.name} (${e.chatModel})').toList();
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Failed to generate QR: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return DraggableScrollableSheet(
      controller: _sheetCtrl,
      initialChildSize: 0.76,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      snap: true,
      snapSizes: const [0.55, 0.76, 0.92],
      expand: false,
      builder: (context, scrollController) {
        return Material(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              MarvSheetDragHandle(
                controller: _sheetCtrl,
                minSize: 0.45,
                maxSize: 0.92,
                snapSizes: const [0.55, 0.76, 0.92],
                onDismiss: () => Navigator.pop(context),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 12, 10),
                  child: Row(
                    children: [
                      Icon(Icons.qr_code_2_rounded,
                          size: 22, color: palette.accent),
                      const SizedBox(width: 8),
                      Text(
                        'Share Marvin API Key',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: palette.inkPrimary,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: palette.hairline),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
                  children: [
                    if (_error != null)
                      Center(
                        child: Text(
                          _error!,
                          style: TextStyle(color: palette.dangerRed),
                        ),
                      )
                    else if (_qrData == null)
                      const Center(child: CircularProgressIndicator())
                    else ...[
                      Center(
                        child: MarvQrCode(
                          data: _qrData!,
                          size: 248,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Scan this QR code from Marv on your other phone or iPad (Settings → Receive via QR / Wi-Fi, or Marvin Settings → Scan Key QR). Works completely offline.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: palette.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final label in _providerNames)
                            Chip(
                              avatar: const MarvPrismIcon(size: 16),
                              label: Text(
                                label,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Colors.amber.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.warning_amber_rounded,
                                size: 18, color: Colors.amber),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Keep this QR private — anyone who scans it receives your API key.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.inkPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: _qrData!));
                          MarvToast.show(
                            context,
                            'Marvin key code copied',
                            icon: Icons.check_rounded,
                          );
                        },
                        icon: const Icon(Icons.copy_rounded, size: 17),
                        label: const Text('Copy Code (Manual Fallback)'),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// 2. QR-Paired Encrypted Local Wi-Fi Transfer — SENDER Sheet
// ---------------------------------------------------------------------------

class WifiTransferSendSheet extends ConsumerStatefulWidget {
  const WifiTransferSendSheet({super.key});

  @override
  ConsumerState<WifiTransferSendSheet> createState() =>
      _WifiTransferSendSheetState();
}

class _WifiTransferSendSheetState extends ConsumerState<WifiTransferSendSheet> {
  final DraggableScrollableController _sheetCtrl =
      DraggableScrollableController();

  TransferSelection _selection = const TransferSelection();
  WifiTransferSenderSession? _session;
  StreamSubscription<WifiSenderStatus>? _statusSub;
  WifiSenderStatus _status = WifiSenderStatus.waiting;
  bool _starting = false;
  String? _error;

  @override
  void dispose() {
    _statusSub?.cancel();
    _session?.close();
    _sheetCtrl.dispose();
    super.dispose();
  }

  Future<void> _startTransfer() async {
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      final transfer = ref.read(wifiTransferServiceProvider);
      final bundle = await transfer.buildBundle(
        db: ref.read(databaseProvider),
        keyVault: ref.read(aiKeyVaultProvider),
        passwordVault: ref.read(passwordVaultProvider),
        selection: _selection,
      );
      final session = await transfer.startSenderSession(bundle: bundle);
      if (!mounted) {
        await session.close();
        return;
      }
      _statusSub?.cancel();
      _statusSub = session.statusStream.listen((next) {
        if (mounted) setState(() => _status = next);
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

  Future<void> _stopSession() async {
    await _session?.close();
    if (mounted) {
      setState(() {
        _session = null;
        _status = WifiSenderStatus.waiting;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return DraggableScrollableSheet(
      controller: _sheetCtrl,
      initialChildSize: 0.86,
      minChildSize: 0.5,
      maxChildSize: 0.96,
      snap: true,
      snapSizes: const [0.6, 0.86, 0.96],
      expand: false,
      builder: (context, scrollController) {
        return Material(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              MarvSheetDragHandle(
                controller: _sheetCtrl,
                minSize: 0.5,
                maxSize: 0.96,
                snapSizes: const [0.6, 0.86, 0.96],
                onDismiss: () => Navigator.pop(context),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 12, 10),
                  child: Row(
                    children: [
                      Icon(Icons.wifi_tethering_rounded,
                          size: 22, color: palette.accent),
                      const SizedBox(width: 8),
                      Text(
                        'Share via Wi-Fi (QR)',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: palette.inkPrimary,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: palette.hairline),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 36),
                  children: [
                    if (_session == null) ...[
                      Text(
                        'Choose what to transfer directly to another device on the same Wi-Fi network. Everything is end-to-end encrypted with a one-time AES-256-GCM key embedded in the QR code.',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.42,
                          color: palette.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Material(
                        color: palette.surfaceElevated,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                          side: BorderSide(color: palette.hairline),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            CheckboxListTile(
                              title: const Text('Tab Groups & Open Tabs'),
                              subtitle: const Text('Excludes Private Space'),
                              value: _selection.includeTabGroupsAndTabs,
                              onChanged: (v) => setState(
                                () => _selection = _selection.copyWith(
                                  includeTabGroupsAndTabs: v ?? true,
                                ),
                              ),
                            ),
                            Divider(height: 1, color: palette.hairline),
                            CheckboxListTile(
                              title:
                                  const Text('Bookmarks, Favorites & Reading List'),
                              value: _selection.includeBookmarksAndReadingList,
                              onChanged: (v) => setState(
                                () => _selection = _selection.copyWith(
                                  includeBookmarksAndReadingList: v ?? true,
                                ),
                              ),
                            ),
                            Divider(height: 1, color: palette.hairline),
                            CheckboxListTile(
                              title: const Text('Browsing History'),
                              value: _selection.includeHistory,
                              onChanged: (v) => setState(
                                () => _selection = _selection.copyWith(
                                  includeHistory: v ?? true,
                                ),
                              ),
                            ),
                            Divider(height: 1, color: palette.hairline),
                            CheckboxListTile(
                              title:
                                  const Text('Search Engines & Site Settings'),
                              value: _selection.includeSearchAndSettings,
                              onChanged: (v) => setState(
                                () => _selection = _selection.copyWith(
                                  includeSearchAndSettings: v ?? true,
                                ),
                              ),
                            ),
                            Divider(height: 1, color: palette.hairline),
                            CheckboxListTile(
                              title: const Text(
                                'Marvin AI Keys, Custom /Skills & Memories',
                              ),
                              subtitle: const Text(
                                'Transfers API keys straight into Keystore / Keychain',
                              ),
                              value: _selection.includeAiKeysAndSkills,
                              onChanged: (v) => setState(
                                () => _selection = _selection.copyWith(
                                  includeAiKeysAndSkills: v ?? true,
                                ),
                              ),
                            ),
                            Divider(height: 1, color: palette.hairline),
                            CheckboxListTile(
                              title: const Text('Saved Passwords'),
                              subtitle: const Text(
                                'End-to-end encrypted in transit & re-encrypted on target',
                              ),
                              value: _selection.includePasswords,
                              onChanged: (v) => setState(
                                () => _selection = _selection.copyWith(
                                  includePasswords: v ?? true,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          style: TextStyle(
                            color: palette.dangerRed,
                            fontSize: 13,
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed:
                            (!_selection.hasAnySelected || _starting)
                                ? null
                                : _startTransfer,
                        icon: _starting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.qr_code_2_rounded),
                        label: Text(
                          _starting
                              ? 'Encrypting & Starting Wi-Fi Server…'
                              : 'Generate Pairing QR Code',
                        ),
                      ),
                    ] else ...[
                      Center(
                        child: _status == WifiSenderStatus.completed
                            ? Column(
                                children: [
                                  const SizedBox(height: 18),
                                  Icon(
                                    Icons.check_circle_rounded,
                                    size: 68,
                                    color: palette.shieldGreen,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'Transfer Complete!',
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700,
                                      color: palette.inkPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Your temporary Wi-Fi server has been shut down and the one-time encryption key discarded.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: palette.inkSecondary,
                                    ),
                                  ),
                                ],
                              )
                            : MarvQrCode(
                                data: _session!.pairingUri,
                                size: 256,
                              ),
                      ),
                      const SizedBox(height: 16),
                      Center(
                        child: Chip(
                          avatar: Icon(
                            switch (_status) {
                              WifiSenderStatus.completed =>
                                Icons.check_circle_rounded,
                              WifiSenderStatus.transferring =>
                                Icons.sync_rounded,
                              WifiSenderStatus.expired => Icons.timer_off_outlined,
                              _ => Icons.wifi_rounded,
                            },
                            size: 16,
                            color: _status == WifiSenderStatus.completed
                                ? palette.shieldGreen
                                : palette.accent,
                          ),
                          label: Text(
                            switch (_status) {
                              WifiSenderStatus.waiting =>
                                'Ready on ${_session!.candidateIps.first}:${_session!.port} · AES-256-GCM',
                              WifiSenderStatus.transferring =>
                                'Sending encrypted bundle…',
                              WifiSenderStatus.completed =>
                                'Received & verified',
                              WifiSenderStatus.expired =>
                                'Session expired (5 min timeout)',
                              WifiSenderStatus.closed => 'Stopped',
                            },
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_session!.summaryLines.isNotEmpty)
                        Material(
                          color: palette.surfaceElevated,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(color: palette.hairline),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'INCLUDED (${(_session!.payloadBytes / 1024).toStringAsFixed(1)} KB encrypted)',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.6,
                                    color: palette.inkMuted,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                for (final line in _session!.summaryLines)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 3),
                                    child: Text(
                                      '• $line',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: palette.inkPrimary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 14),
                      if (_status != WifiSenderStatus.completed) ...[
                        OutlinedButton.icon(
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: _session!.pairingUri),
                            );
                            MarvToast.show(
                              context,
                              'Pairing code copied',
                              icon: Icons.check_rounded,
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 17),
                          label: const Text('Copy Pairing Code'),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _stopSession,
                          child: const Text('Change Selection / Stop Server'),
                        ),
                      ] else
                        FilledButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Done'),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// 3. Unified QR Camera Scanner & Receiver Sheet (API Keys + Wi-Fi All-Data)
// ---------------------------------------------------------------------------

class QrTransferReceiveSheet extends ConsumerStatefulWidget {
  const QrTransferReceiveSheet({super.key});

  @override
  ConsumerState<QrTransferReceiveSheet> createState() =>
      _QrTransferReceiveSheetState();
}

class _QrTransferReceiveSheetState
    extends ConsumerState<QrTransferReceiveSheet> {
  final MobileScannerController _scannerCtrl = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _handling = false;
  bool _torchOn = false;
  String? _statusText;
  String? _errorText;

  @override
  void dispose() {
    _scannerCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleCode(String raw) async {
    if (_handling) return;
    final trimmed = raw.trim();
    final transfer = ref.read(wifiTransferServiceProvider);

    final keyPayload = transfer.decodeApiKeyQr(trimmed);
    final wifiPairing = transfer.parsePairingUri(trimmed);
    final watchReceivePairing = transfer.parseWatchReceiveUri(trimmed);
    if (keyPayload == null &&
        wifiPairing == null &&
        watchReceivePairing == null) {
      if (mounted) {
        setState(() {
          _errorText =
              'Not a Marv QR code. Scan a Marvin API Key QR, Wi-Fi Transfer QR, or Pixel Watch Sync QR.';
        });
      }
      return;
    }

    setState(() {
      _handling = true;
      _errorText = null;
      _statusText = keyPayload != null
          ? 'Detected Marvin API key QR…'
          : watchReceivePairing != null
              ? 'Detected Marv for Wear OS QR…'
              : 'Connecting over local Wi-Fi & decrypting…';
    });
    await _scannerCtrl.stop();

    try {
      if (watchReceivePairing != null) {
        final confirmed = await _confirmWatchPush();
        if (confirmed != true) {
          if (mounted) {
            setState(() {
              _handling = false;
              _statusText = null;
            });
            await _scannerCtrl.start();
          }
          return;
        }
        setState(() => _statusText = 'Encrypting & syncing to Pixel Watch…');
        final bundle = await transfer.buildBundle(
          db: ref.read(databaseProvider),
          keyVault: ref.read(aiKeyVaultProvider),
          passwordVault: ref.read(passwordVaultProvider),
          selection: const TransferSelection(
            includeTabGroupsAndTabs: false,
            includeBookmarksAndReadingList: true,
            includeHistory: false,
            includeSearchAndSettings: true,
            includeAiKeysAndSkills: true,
            includePasswords: false,
          ),
        );
        final summary = await transfer.pushBundleToWatchUri(
          rawWatchUri: trimmed,
          bundle: bundle,
        );
        if (mounted) {
          Navigator.pop(context);
          MarvToast.show(
            context,
            summary.isEmpty
                ? 'Synced with Marv on Watch'
                : 'Synced to Watch: ${summary.join(', ')}',
            icon: Icons.watch_rounded,
            duration: const Duration(milliseconds: 2600),
          );
        }
        return;
      }

      if (keyPayload != null) {
        final confirmed = await _confirmApiKeyImport(keyPayload);
        if (confirmed != true) {
          if (mounted) {
            setState(() {
              _handling = false;
              _statusText = null;
            });
            await _scannerCtrl.start();
          }
          return;
        }
        final count = await transfer.importApiKeyPayload(
          db: ref.read(databaseProvider),
          keyVault: ref.read(aiKeyVaultProvider),
          payload: keyPayload,
        );
        await ref.read(aiControllerProvider.notifier).initialize();
        if (mounted) {
          Navigator.pop(context);
          MarvToast.show(
            context,
            'Imported $count Marvin API key${count == 1 ? '' : 's'} into secure vault',
            icon: Icons.key_rounded,
            duration: const Duration(milliseconds: 2400),
          );
        }
        return;
      }

      // Wi-Fi encrypted transfer!
      final received = await transfer.fetchAndDecryptFromPairingUri(trimmed);
      if (!mounted) return;
      final confirmed = await _confirmWifiBundleImport(received.bundle);
      if (confirmed != true) {
        if (mounted) {
          setState(() {
            _handling = false;
            _statusText = null;
          });
          await _scannerCtrl.start();
        }
        return;
      }

      setState(() => _statusText = 'Importing into Marv…');
      await transfer.applyReceivedTransfer(
        db: ref.read(databaseProvider),
        keyVault: ref.read(aiKeyVaultProvider),
        passwordVault: ref.read(passwordVaultProvider),
        transfer: received,
      );
      await ref.read(browserControllerProvider.notifier).reloadAfterBackupImport();
      await ref.read(aiControllerProvider.notifier).initialize();

      if (mounted) {
        Navigator.pop(context);
        MarvToast.show(
          context,
          'Wi-Fi transfer complete: ${received.bundle.summaryLines().join(', ')}',
          icon: Icons.wifi_rounded,
          duration: const Duration(milliseconds: 2600),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _handling = false;
          _statusText = null;
          _errorText = e.toString();
        });
        await _scannerCtrl.start();
      }
    }
  }

  Future<bool?> _confirmWatchPush() {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sync to Marv on Watch?'),
        content: const Text(
          'Sends your Marvin AI API keys, Marvin Mode setting, Bookmarks, Reading List, and Search Engines directly to your Watch over local Wi-Fi (AES-256-GCM). Passwords and private tabs are never sent.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sync to Watch'),
          ),
        ],
      ),
    );
  }

  Future<bool?> _confirmApiKeyImport(QrKeySharePayload payload) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Marvin API Key?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('The following provider(s) will be stored securely in OS Keystore / Keychain:'),
            const SizedBox(height: 10),
            for (final e in payload.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('• ${e.name} (${e.chatModel})'),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Import Key'),
          ),
        ],
      ),
    );
  }

  Future<bool?> _confirmWifiBundleImport(MarvTransferBundle bundle) {
    final lines = bundle.summaryLines();
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Wi-Fi Transfer?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Decrypted & verified over local Wi-Fi (AES-256-GCM):'),
            const SizedBox(height: 10),
            if (lines.isEmpty)
              const Text('• Empty transfer bundle')
            else
              for (final line in lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('• $line'),
                ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Import All'),
          ),
        ],
      ),
    );
  }

  Future<void> _pasteCodeDialog() async {
    final ctrl = TextEditingController();
    final pasted = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste Pairing / Key Code'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'marv-key://v1?... or marv-sync://v1?...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (pasted != null && pasted.isNotEmpty) {
      await _handleCode(pasted);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scan Marv QR Code'),
        actions: [
          IconButton(
            tooltip: 'Toggle Flashlight',
            icon: Icon(_torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded),
            onPressed: () {
              _scannerCtrl.toggleTorch();
              setState(() => _torchOn = !_torchOn);
            },
          ),
          IconButton(
            tooltip: 'Switch Camera',
            icon: const Icon(Icons.cameraswitch_rounded),
            onPressed: _scannerCtrl.switchCamera,
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _scannerCtrl,
            onDetect: (capture) {
              for (final barcode in capture.barcodes) {
                final raw = barcode.rawValue;
                if (raw != null && raw.isNotEmpty) {
                  _handleCode(raw);
                  break;
                }
              }
            },
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.videocam_off_rounded,
                        size: 46, color: Colors.white54),
                    const SizedBox(height: 12),
                    Text(
                      'Camera unavailable (${error.errorCode.name}). You can still paste a Marv pairing code below.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Viewfinder reticle
          IgnorePointer(
            child: Center(
              child: Container(
                width: 244,
                height: 244,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: palette.accent.withValues(alpha: 0.9),
                    width: 2.5,
                  ),
                ),
              ),
            ),
          ),

          // Status / Error / Paste Fallback footer
          Positioned(
            left: 18,
            right: 18,
            bottom: MediaQuery.paddingOf(context).bottom + 24,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_statusText != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            _statusText!,
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_errorText != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: palette.dangerRed.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      _errorText!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      const Text(
                        'Point at a Marvin API Key QR, Wi-Fi Transfer QR, or Watch Sync QR',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70, fontSize: 12.5),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white38),
                        ),
                        onPressed: _handling ? null : _pasteCodeDialog,
                        icon: const Icon(Icons.content_paste_rounded, size: 16),
                        label: const Text('Paste Code Manually'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
