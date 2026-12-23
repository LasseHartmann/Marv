import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/models/browser_models.dart';
import '../../core/providers.dart';
import '../../core/utils/url_utils.dart';
import '../../core/widgets/marv_sheet_drag_header.dart';
import '../shell/widgets/favicon_badge.dart';

/// Hardware-encrypted Saved Passwords Vault (imported from Chrome, Safari,
/// Firefox, Edge, Brave, Bitwarden, 1Password, or added manually).
class PasswordsSheet extends ConsumerStatefulWidget {
  const PasswordsSheet({super.key});

  @override
  ConsumerState<PasswordsSheet> createState() => _PasswordsSheetState();
}

class _PasswordsSheetState extends ConsumerState<PasswordsSheet> {
  final DraggableScrollableController _sheetCtrl =
      DraggableScrollableController();
  final TextEditingController _searchCtrl = TextEditingController();

  List<SavedLoginRecord> _logins = const [];
  final Map<String, String> _revealedPasswords = {};
  bool _loading = true;
  bool _locked = false;

  @override
  void initState() {
    super.initState();
    _initVault();
  }

  @override
  void dispose() {
    _sheetCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initVault() async {
    final bioRequired = ref
        .read(browserControllerProvider)
        .appSettings
        .privateBiometricLock;
    if (bioRequired) {
      setState(() => _locked = true);
      final ok = await ref.read(osBridgeProvider).authenticatePrivateSpace();
      if (!mounted) return;
      if (!ok) {
        setState(() => _loading = false);
        return;
      }
      setState(() => _locked = false);
    }
    await _reload();
  }

  Future<void> _reload() async {
    final db = ref.read(databaseProvider);
    final list = await db.getSavedLogins(query: _searchCtrl.text);
    if (!mounted) return;
    setState(() {
      _logins = list;
      _loading = false;
    });
  }

  Future<void> _toggleReveal(SavedLoginRecord rec) async {
    if (_revealedPasswords.containsKey(rec.id)) {
      setState(() => _revealedPasswords.remove(rec.id));
      return;
    }
    try {
      final pw = await ref.read(passwordVaultProvider).decryptPassword(rec);
      if (mounted) setState(() => _revealedPasswords[rec.id] = pw);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not decrypt password: $e')),
        );
      }
    }
  }

  Future<void> _copyPassword(SavedLoginRecord rec) async {
    try {
      final pw = _revealedPasswords[rec.id] ??
          await ref.read(passwordVaultProvider).decryptPassword(rec);
      await Clipboard.setData(ClipboardData(text: pw));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Password copied to clipboard')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not decrypt password: $e')),
        );
      }
    }
  }

  Future<void> _fillOnActivePage(SavedLoginRecord rec) async {
    final session = ref.read(browserControllerProvider.notifier).focusedSession;
    if (session == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Open a login page first to autofill.')),
        );
      }
      return;
    }

    try {
      final pw = _revealedPasswords[rec.id] ??
          await ref.read(passwordVaultProvider).decryptPassword(rec);
      final uJson = jsonEncode(rec.username);
      final pJson = jsonEncode(pw);
      final js = '''
        (function() {
          function setVal(el, val) {
            if (!el) return false;
            const proto = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value');
            if (proto && proto.set) { proto.set.call(el, val); } else { el.value = val; }
            el.dispatchEvent(new Event('input', { bubbles: true }));
            el.dispatchEvent(new Event('change', { bubbles: true }));
            return true;
          }
          const inputs = Array.from(document.querySelectorAll('input')).filter(i => i.offsetParent !== null && !i.disabled);
          const pwEl = inputs.find(i => i.type === 'password');
          let userEl = inputs.find(i => ['email', 'text', 'tel'].includes(i.type) && /user|email|login|account|id/i.test((i.name || '') + ' ' + (i.id || '') + ' ' + (i.autocomplete || '') + ' ' + (i.placeholder || '')));
          if (!userEl && pwEl) {
            const idx = inputs.indexOf(pwEl);
            for (let j = idx - 1; j >= 0; j--) {
              if (['email', 'text', 'tel'].includes(inputs[j].type)) { userEl = inputs[j]; break; }
            }
          }
          const okU = setVal(userEl, $uJson);
          const okP = setVal(pwEl, $pJson);
          return (okU || okP) ? 'filled' : 'none';
        })();
      ''';
      final result = await session.webViewController.evaluateJavascript(source: js);
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result == 'filled'
                  ? 'Filled credentials for ${rec.title}'
                  : 'No visible login fields found on this page',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Autofill failed: $e')),
        );
      }
    }
  }

  Future<void> _importPasswordsFile() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['csv', 'zip'],
      );
      if (file == null || file.path == null) return;
      final bytes = await File(file.path!).readAsBytes();
      if (bytes.isEmpty) return;

      final summary = await ref.read(browserDataImporterProvider).importFileBytes(
            db: ref.read(databaseProvider),
            passwordVault: ref.read(passwordVaultProvider),
            fileName: file.name,
            bytes: bytes,
          );
      await _reload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(summary.describe())),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Import failed: $e')),
        );
      }
    }
  }

  Future<void> _showAddLoginDialog() async {
    final activeTab = ref.read(browserControllerProvider).focusedTab;
    final urlCtrl = TextEditingController(
      text: (activeTab != null && !activeTab.isBlank) ? activeTab.url : '',
    );
    final titleCtrl = TextEditingController(
      text: (activeTab != null && !activeTab.isBlank)
          ? UrlUtils.displayDomain(activeTab.url)
          : '',
    );
    final userCtrl = TextEditingController();
    final pwCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Saved Login'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'Website URL',
                  hintText: 'https://example.com',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Site Name (optional)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: userCtrl,
                decoration: const InputDecoration(labelText: 'Username / Email'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: pwCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Password'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(labelText: 'Notes (optional)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved == true &&
        urlCtrl.text.trim().isNotEmpty &&
        (userCtrl.text.trim().isNotEmpty || pwCtrl.text.isNotEmpty)) {
      await ref.read(passwordVaultProvider).saveLogin(
            ref.read(databaseProvider),
            originUrl: urlCtrl.text.trim().contains('://')
                ? urlCtrl.text.trim()
                : 'https://${urlCtrl.text.trim()}',
            title: titleCtrl.text.trim(),
            username: userCtrl.text.trim(),
            password: pwCtrl.text,
            notes: notesCtrl.text.trim(),
          );
      await _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    final activeHost = UrlUtils.extractHost(
      ref.watch(browserControllerProvider).focusedTab?.url ?? '',
    );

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
                  padding: const EdgeInsets.fromLTRB(20, 4, 10, 10),
                  child: Row(
                    children: [
                      Icon(
                        Icons.vpn_key_outlined,
                        size: 20,
                        color: palette.accent,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Saved Passwords',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: palette.inkPrimary,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Import Passwords CSV',
                        icon: const Icon(Icons.file_upload_outlined, size: 20),
                        onPressed: _importPasswordsFile,
                      ),
                      IconButton(
                        tooltip: 'Add Login',
                        icon: const Icon(Icons.add_rounded, size: 22),
                        onPressed: _showAddLoginDialog,
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: palette.hairline),

              if (_locked)
                Expanded(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.lock_outline_rounded,
                            size: 42, color: palette.accent),
                        const SizedBox(height: 12),
                        Text(
                          'Unlock Saved Passwords',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: palette.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _initVault,
                          icon: const Icon(Icons.fingerprint_rounded),
                          label: const Text('Authenticate'),
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Search accounts by site or username…',
                      prefixIcon: Icon(Icons.search_rounded, size: 19),
                      isDense: true,
                    ),
                    onChanged: (_) => _reload(),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                  child: Row(
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        size: 14,
                        color: palette.shieldGreen,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'AES-256-GCM encrypted with OS Keystore / Keychain',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: palette.inkMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _logins.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.key_off_outlined,
                                      size: 40,
                                      color: palette.inkMuted
                                          .withValues(alpha: 0.55),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      'No saved passwords yet',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: palette.inkPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Import a Passwords CSV from Chrome, Safari, Firefox, Edge, Brave, Bitwarden, or 1Password.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: palette.inkMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    FilledButton.tonalIcon(
                                      onPressed: _importPasswordsFile,
                                      icon: const Icon(
                                        Icons.file_upload_outlined,
                                        size: 18,
                                      ),
                                      label: const Text('Import Passwords CSV'),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ListView.separated(
                              controller: scrollController,
                              padding:
                                  const EdgeInsets.fromLTRB(16, 4, 16, 36),
                              itemCount: _logins.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, idx) {
                                final rec = _logins[idx];
                                final revealed = _revealedPasswords[rec.id];
                                final matchesCurrent = activeHost.isNotEmpty &&
                                    (rec.domain.toLowerCase() ==
                                            activeHost.toLowerCase() ||
                                        activeHost
                                            .toLowerCase()
                                            .endsWith('.${rec.domain.toLowerCase()}'));

                                return Material(
                                  color: palette.surfaceElevated,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    side: BorderSide(
                                      color: matchesCurrent
                                          ? palette.accent
                                              .withValues(alpha: 0.55)
                                          : palette.hairline,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        14, 12, 10, 10),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            FaviconBadge(
                                              url: rec.originUrl,
                                              size: 22,
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    rec.title,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 14.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: palette.inkPrimary,
                                                    ),
                                                  ),
                                                  Text(
                                                    rec.username.isNotEmpty
                                                        ? rec.username
                                                        : rec.domain,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 12.5,
                                                      color:
                                                          palette.inkSecondary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: 'Delete',
                                              visualDensity:
                                                  VisualDensity.compact,
                                              icon: Icon(
                                                Icons.delete_outline_rounded,
                                                size: 18,
                                                color: palette.inkMuted,
                                              ),
                                              onPressed: () async {
                                                await ref
                                                    .read(databaseProvider)
                                                    .deleteSavedLogin(rec.id);
                                                await _reload();
                                              },
                                            ),
                                          ],
                                        ),
                                        if (revealed != null) ...[
                                          const SizedBox(height: 8),
                                          Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 6,
                                            ),
                                            decoration: BoxDecoration(
                                              color: palette.canvas,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            child: SelectableText(
                                              revealed,
                                              style: TextStyle(
                                                fontFamily: 'monospace',
                                                fontSize: 13,
                                                color: palette.inkPrimary,
                                              ),
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: [
                                            if (activeHost.isNotEmpty)
                                              ActionChip(
                                                avatar: Icon(
                                                  Icons.auto_fix_high_rounded,
                                                  size: 15,
                                                  color: palette.accent,
                                                ),
                                                label: const Text(
                                                  'Fill Page',
                                                  style:
                                                      TextStyle(fontSize: 12),
                                                ),
                                                onPressed: () =>
                                                    _fillOnActivePage(rec),
                                              ),
                                            ActionChip(
                                              avatar: const Icon(
                                                Icons.person_outline_rounded,
                                                size: 15,
                                              ),
                                              label: const Text(
                                                'Copy User',
                                                style: TextStyle(fontSize: 12),
                                              ),
                                              onPressed: () {
                                                Clipboard.setData(
                                                  ClipboardData(
                                                      text: rec.username),
                                                );
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(
                                                  const SnackBar(
                                                    content: Text(
                                                      'Username copied',
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                            ActionChip(
                                              avatar: const Icon(
                                                Icons.key_rounded,
                                                size: 15,
                                              ),
                                              label: const Text(
                                                'Copy Pass',
                                                style: TextStyle(fontSize: 12),
                                              ),
                                              onPressed: () =>
                                                  _copyPassword(rec),
                                            ),
                                            ActionChip(
                                              avatar: Icon(
                                                revealed != null
                                                    ? Icons
                                                        .visibility_off_outlined
                                                    : Icons.visibility_outlined,
                                                size: 15,
                                              ),
                                              label: Text(
                                                revealed != null
                                                    ? 'Hide'
                                                    : 'Show',
                                                style: const TextStyle(
                                                    fontSize: 12),
                                              ),
                                              onPressed: () =>
                                                  _toggleReveal(rec),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
