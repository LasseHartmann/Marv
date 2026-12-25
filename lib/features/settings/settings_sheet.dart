import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../ai/ui/ai_settings_screen.dart';
import '../../ai/ui/marv_prism_icon.dart';
import '../../app/theme/marv_theme.dart';
import '../../core/database/marv_database.dart';
import '../../core/models/browser_models.dart';
import '../../core/providers.dart';
import '../../core/widgets/marv_sheet_drag_header.dart';
import '../../core/widgets/marv_toast.dart';
import '../passwords/passwords_sheet.dart';
import '../transfer/transfer_sheets.dart';
import 'tutorial_sheet.dart';

class SettingsSheet extends ConsumerStatefulWidget {
  const SettingsSheet({super.key});

  @override
  ConsumerState<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends ConsumerState<SettingsSheet> {
  final DraggableScrollableController _sheetCtrl =
      DraggableScrollableController();

  @override
  void dispose() {
    _sheetCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(browserControllerProvider);
    final ai = ref.watch(aiControllerProvider);
    final ctrl = ref.read(browserControllerProvider.notifier);
    final settings = state.appSettings;
    final palette = context.marv;

    return DraggableScrollableSheet(
      controller: _sheetCtrl,
      initialChildSize: 0.85,
      minChildSize: 0.45,
      maxChildSize: 0.96,
      snap: true,
      snapSizes: const [0.55, 0.85, 0.96],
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
                maxSize: 0.96,
                snapSizes: const [0.55, 0.85, 0.96],
                onDismiss: () => Navigator.pop(context),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 14, 10),
                  child: Row(
                    children: [
                      Text(
                        'Settings',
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
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
                  children: [
                    _SectionTitle('Marvin'),
                    _SettingsCard(
                      children: [
                        ListTile(
                          leading: MarvPrismIcon(
                            size: 24,
                            muted: !ai.isAiEnabled,
                          ),
                          title: const Text('Marvin AI'),
                          subtitle: Text(
                            ai.isAiEnabled && ai.activeProvider != null
                                ? '${ai.activeProvider!.name} · ${ai.activeProvider!.chatModel}'
                                : 'Add an API key to enable',
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () {
                            showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              backgroundColor: Colors.transparent,
                              builder: (_) => const AiSettingsSheet(),
                            );
                          },
                        ),
                        Divider(height: 1, color: palette.hairline),
                        SwitchListTile.adaptive(
                          key: const ValueKey('settings_marvin_mode_switch'),
                          secondary: Icon(
                            Icons.sentiment_very_dissatisfied_rounded,
                            color: ai.settings.marvinMode
                                ? palette.accent
                                : palette.inkMuted,
                          ),
                          title: const Text('Marvin Mode'),
                          subtitle: const Text(
                            'Brain the size of a planet, terribly depressed',
                          ),
                          value: ai.settings.marvinMode,
                          onChanged: (v) => ref
                              .read(aiControllerProvider.notifier)
                              .updateSettings(
                                ai.settings.copyWith(marvinMode: v),
                              ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 18),
                    _SectionTitle('Guide'),
                    _SettingsCard(
                      children: [
                        ListTile(
                          key: const ValueKey('settings_tutorial_tile'),
                          leading: Icon(
                            Icons.auto_stories_outlined,
                            color: palette.accent,
                          ),
                          title: const Text('Gestures & Shortcuts'),
                          subtitle: const Text(
                            'Tab gestures, @tabs, /skills, !bangs & logo physics',
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () {
                            showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              backgroundColor: Colors.transparent,
                              builder: (_) => const TutorialSheet(),
                            );
                          },
                        ),
                      ],
                    ),

                    const SizedBox(height: 18),
                    _SectionTitle('Appearance'),
                    _SettingsCard(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Theme',
                                style: TextStyle(fontWeight: FontWeight.w500),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: SegmentedButton<ThemeMode>(
                                  segments: const [
                                    ButtonSegment(
                                      value: ThemeMode.system,
                                      label: Text('System'),
                                    ),
                                    ButtonSegment(
                                      value: ThemeMode.light,
                                      label: Text('Light'),
                                    ),
                                    ButtonSegment(
                                      value: ThemeMode.dark,
                                      label: Text('Dark'),
                                    ),
                                  ],
                                  selected: {settings.themeMode},
                                  onSelectionChanged: (sel) =>
                                      ctrl.updateAppSettings(
                                    settings.copyWith(themeMode: sel.first),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 18),
                    _SectionTitle('Search'),
                    _SettingsCard(
                      children: [
                        ListTile(
                          title: const Text('Default Search Engine'),
                          subtitle: Text(
                            '${state.defaultSearchEngine.name} (!${state.defaultSearchEngine.bang})',
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => _showSearchEnginesDialog(context, ref),
                        ),
                        Divider(height: 1, color: palette.hairline),
                        SwitchListTile.adaptive(
                          title: const Text('Live Suggestions'),
                          value: settings.liveSuggestionsEnabled,
                          onChanged: (v) => ctrl.updateAppSettings(
                            settings.copyWith(liveSuggestionsEnabled: v),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 18),
                    _SectionTitle('Privacy'),
                    _SettingsCard(
                      children: [
                        SwitchListTile.adaptive(
                          title: const Text('Private Browsing'),
                          subtitle: const Text('History & cookies stay off disk'),
                          value: state.isPrivateSpaceActive,
                          onChanged: (v) {
                            ctrl.switchSpace(
                              v
                                  ? MarvDatabase.privateSpaceId
                                  : MarvDatabase.mainGroupId,
                            );
                          },
                        ),
                        if (state.isPrivateSpaceActive) ...[
                          Divider(height: 1, color: palette.hairline),
                          ListTile(
                            leading: Icon(
                              Icons.delete_sweep_outlined,
                              color: palette.dangerRed,
                            ),
                            title: Text(
                              'Erase Private Tabs & Cookies',
                              style: TextStyle(color: palette.dangerRed),
                            ),
                            onTap: () async {
                              await ctrl.closeAllPrivateTabs();
                              if (context.mounted) {
                                MarvToast.show(
                                  context,
                                  'Cleared all Private tabs & cookies',
                                  icon: Icons.shield_outlined,
                                );
                              }
                            },
                          ),
                        ],
                        Divider(height: 1, color: palette.hairline),
                        ListTile(
                          leading: Icon(
                            Icons.vpn_key_outlined,
                            color: palette.accent,
                          ),
                          title: const Text('Saved Passwords'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () {
                            showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              backgroundColor: Colors.transparent,
                              builder: (_) => const PasswordsSheet(),
                            );
                          },
                        ),
                        Divider(height: 1, color: palette.hairline),
                        SwitchListTile.adaptive(
                          title: const Text('Marv Shield'),
                          subtitle: Text(
                            'Blocks ${ref.read(adblockEngineProvider).domainCount}+ tracker domains',
                          ),
                          value: settings.adblockGlobalEnabled,
                          onChanged: (v) => ctrl.updateAppSettings(
                            settings.copyWith(adblockGlobalEnabled: v),
                          ),
                        ),
                        Divider(height: 1, color: palette.hairline),
                        SwitchListTile.adaptive(
                          title: const Text('Biometric Lock (Private)'),
                          value: settings.privateBiometricLock,
                          onChanged: (v) async {
                            if (v) {
                              final canBio = await ref
                                  .read(osBridgeProvider)
                                  .canUseBiometrics();
                              if (!canBio && context.mounted) {
                                MarvToast.show(
                                  context,
                                  'Biometrics unavailable on this device',
                                  icon: Icons.fingerprint_rounded,
                                );
                                return;
                              }
                            }
                            await ctrl.updateAppSettings(
                              settings.copyWith(privateBiometricLock: v),
                            );
                          },
                        ),
                      ],
                    ),

                    const SizedBox(height: 18),
                    _SectionTitle('Tabs'),
                    _SettingsCard(
                      children: [
                        ListTile(
                          title: const Text('Auto-Archive'),
                          subtitle: Text(
                            switch (settings.defaultAutoArchiveHours) {
                              24 => 'After 24 hours',
                              168 => 'After 7 days',
                              _ => 'Off',
                            },
                          ),
                          trailing: DropdownButton<int>(
                            value: settings.defaultAutoArchiveHours,
                            underline: const SizedBox.shrink(),
                            items: const [
                              DropdownMenuItem(value: 0, child: Text('Off')),
                              DropdownMenuItem(value: 24, child: Text('24h')),
                              DropdownMenuItem(value: 168, child: Text('7d')),
                            ],
                            onChanged: (v) => ctrl.updateAppSettings(
                              settings.copyWith(
                                defaultAutoArchiveHours: v ?? 0,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 18),
                    _SectionTitle('Import & Transfer'),
                    _SettingsCard(
                      children: [
                        ListTile(
                          leading: Icon(
                            Icons.drive_file_move_outlined,
                            color: palette.accent,
                          ),
                          title: const Text('Import from Browser'),
                          subtitle: const Text(
                            'Chrome, Safari, Firefox, Edge, CSV or ZIP',
                          ),
                          onTap: () => _handleExternalBrowserImport(context, ref),
                        ),
                        Divider(height: 1, color: palette.hairline),
                        ListTile(
                          leading: Icon(
                            Icons.wifi_tethering_rounded,
                            color: palette.accent,
                          ),
                          title: const Text('Share All Data via Wi-Fi'),
                          subtitle: const Text('Encrypted local QR pairing'),
                          onTap: () {
                            showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              backgroundColor: Colors.transparent,
                              builder: (_) => const WifiTransferSendSheet(),
                            );
                          },
                        ),
                        if (ai.isAiEnabled) ...[
                          Divider(height: 1, color: palette.hairline),
                          ListTile(
                            leading: Icon(
                              Icons.qr_code_2_rounded,
                              color: palette.accent,
                            ),
                            title: const Text('Share Marvin Key via QR'),
                            onTap: () {
                              showModalBottomSheet<void>(
                                context: context,
                                isScrollControlled: true,
                                backgroundColor: Colors.transparent,
                                builder: (_) => const ApiKeyQrShareSheet(),
                              );
                            },
                          ),
                        ],
                        Divider(height: 1, color: palette.hairline),
                        ListTile(
                          leading: Icon(
                            Icons.qr_code_scanner_rounded,
                            color: palette.shieldGreen,
                          ),
                          title: const Text('Receive via QR / Wi-Fi'),
                          subtitle: const Text(
                            'Scan a device QR or sync with Wear OS Watch',
                          ),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const QrTransferReceiveSheet(),
                              ),
                            );
                          },
                        ),
                        Divider(height: 1, color: palette.hairline),
                        ListTile(
                          leading: const Icon(Icons.upload_file_outlined),
                          title: const Text('Export Backup'),
                          onTap: () => _showExportBackupDialog(context, ref),
                        ),
                        Divider(height: 1, color: palette.hairline),
                        ListTile(
                          leading: const Icon(Icons.download_for_offline_outlined),
                          title: const Text('Import Backup'),
                          onTap: () => _handleImportBackup(context, ref),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showSearchEnginesDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => Consumer(
        builder: (ctx, dialogRef, _) {
          final state = dialogRef.watch(browserControllerProvider);
          final ctrl = dialogRef.read(browserControllerProvider.notifier);
          return AlertDialog(
            title: const Text('Search Engines & !Bangs'),
            content: SizedBox(
              width: 380,
              height: 360,
              child: ListView(
                children: [
                  for (final eng in state.searchEngines)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        eng.isDefault
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        color: eng.isDefault
                            ? ctx.marv.accent
                            : ctx.marv.inkMuted,
                      ),
                      title: Text('${eng.name}  (!${eng.bang})'),
                      subtitle: Text(
                        eng.queryTemplate,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      trailing: !eng.isBuiltIn
                          ? IconButton(
                              icon: const Icon(Icons.delete_outline_rounded, size: 18),
                              onPressed: () => ctrl.deleteSearchEngine(eng.id),
                            )
                          : null,
                      onTap: () => ctrl.setDefaultSearchEngine(eng.id),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: () => _showAddCustomEngineDialog(ctx, dialogRef),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add Custom'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Done'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showAddCustomEngineDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final nameCtrl = TextEditingController();
    final bangCtrl = TextEditingController();
    final urlCtrl = TextEditingController(
      text: 'https://example.com/search?q={query}',
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Custom Engine / Bang'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: bangCtrl,
              decoration: const InputDecoration(
                labelText: 'Bang shortcut (without !)',
                hintText: 'e.g. pub',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: urlCtrl,
              decoration: const InputDecoration(
                labelText: 'URL template ({query})',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final bang = bangCtrl.text.trim().replaceAll('!', '').toLowerCase();
              final name = nameCtrl.text.trim();
              final tmpl = urlCtrl.text.trim();
              if (bang.isEmpty || name.isEmpty || !tmpl.contains('{query}')) {
                return;
              }
              await ref
                  .read(browserControllerProvider.notifier)
                  .upsertSearchEngine(
                    SearchEngineConfig(
                      id: const Uuid().v4(),
                      name: name,
                      bang: bang,
                      queryTemplate: tmpl,
                      updatedAt: DateTime.now().millisecondsSinceEpoch,
                    ),
                  );
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _showExportBackupDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    var includeHistory = false;
    final passCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Export Marv Backup'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Include browsing history'),
                value: includeHistory,
                onChanged: (v) => setState(() => includeHistory = v ?? false),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Optional passphrase (AES-256 encryption)',
                  hintText: 'Leave blank for plain JSON',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final db = ref.read(databaseProvider);
                final backup = ref.read(backupServiceProvider);
                final pass = passCtrl.text.trim();
                final content = await backup.exportJson(
                  db,
                  includeHistory: includeHistory,
                  passphrase: pass.isEmpty ? null : pass,
                );
                final dir = await getTemporaryDirectory();
                final ext = pass.isEmpty ? 'json' : 'marvbackup';
                final path = p.join(dir.path, 'marv_backup.$ext');
                await File(path).writeAsString(content);
                if (ctx.mounted) Navigator.pop(ctx);
                await SharePlus.instance.share(
                  ShareParams(
                    files: [XFile(path)],
                    subject: 'Marv Browser Backup',
                  ),
                );
              },
              child: const Text('Export & Share'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleImportBackup(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final picked = await FilePicker.pickFile(type: FileType.any);
    if (picked == null || picked.path == null) return;

    final raw = await File(picked.path!).readAsString();
    final backup = ref.read(backupServiceProvider);
    final isEncrypted = backup.isEncryptedPayload(raw);

    String? passphrase;
    var merge = true;

    if (!context.mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final passCtrl = TextEditingController();
        return StatefulBuilder(
          builder: (ctx, setState) => AlertDialog(
            title: const Text('Import Marv Backup'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('Merge')),
                    ButtonSegment(value: false, label: Text('Replace')),
                  ],
                  selected: {merge},
                  onSelectionChanged: (s) => setState(() => merge = s.first),
                ),
                if (isEncrypted) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Backup passphrase',
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  passphrase = passCtrl.text.trim();
                  Navigator.pop(ctx, true);
                },
                child: const Text('Import'),
              ),
            ],
          ),
        );
      },
    );

    if (confirmed != true) return;
    try {
      final summary = await backup.importJson(
        ref.read(databaseProvider),
        raw,
        merge: merge,
        passphrase: passphrase,
      );
      await ref
          .read(browserControllerProvider.notifier)
          .reloadAfterBackupImport();
      if (context.mounted) {
        MarvToast.show(
          context,
          'Imported ${summary.spacesCount} spaces, ${summary.bookmarksCount} bookmarks, ${summary.readingListCount} reading items.',
          icon: Icons.check_circle_outline_rounded,
          duration: const Duration(milliseconds: 2400),
        );
      }
    } catch (e) {
      if (context.mounted) {
        MarvToast.show(
          context,
          'Import failed: $e',
          icon: Icons.error_outline_rounded,
          duration: const Duration(milliseconds: 2600),
        );
      }
    }
  }

  Future<void> _handleExternalBrowserImport(
    BuildContext context,
    WidgetRef ref,
  ) async {
    try {
      final picked = await FilePicker.pickFile(type: FileType.any);
      if (picked == null || picked.path == null) return;

      final bytes = await File(picked.path!).readAsBytes();
      if (bytes.isEmpty) return;

      // Seamless fallback if user selected a native Marv backup file here
      final lowerName = picked.name.toLowerCase();
      if (lowerName.endsWith('.marvbackup')) {
        if (context.mounted) {
          await _handleImportBackup(context, ref);
        }
        return;
      }

      final summary = await ref.read(browserDataImporterProvider).importFileBytes(
            db: ref.read(databaseProvider),
            passwordVault: ref.read(passwordVaultProvider),
            fileName: picked.name,
            bytes: bytes,
          );
      await ref.read(browserControllerProvider.notifier).reloadAfterBackupImport();

      if (context.mounted) {
        MarvToast.show(
          context,
          summary.describe(),
          icon: Icons.check_circle_outline_rounded,
          duration: const Duration(milliseconds: 2400),
        );
      }
    } catch (e) {
      if (context.mounted) {
        MarvToast.show(
          context,
          'Browser import failed: $e',
          icon: Icons.error_outline_rounded,
          duration: const Duration(milliseconds: 2600),
        );
      }
    }
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 6, bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.7,
          color: context.marv.inkMuted,
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return Material(
      color: palette.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: palette.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}
