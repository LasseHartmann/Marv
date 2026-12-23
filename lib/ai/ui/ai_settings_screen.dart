import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../app/theme/marv_theme.dart';
import '../../core/providers.dart';
import '../../core/widgets/marv_sheet_drag_header.dart';
import '../../features/transfer/transfer_sheets.dart';
import '../models/ai_models.dart';

/// BYOK Marv AI Settings Sheet:
/// - Add/test/remove API keys for Google Gemini, OpenAI, Anthropic Claude,
///   OpenRouter, xAI, Mistral, Groq, DeepSeek, or Custom/Ollama endpoints
/// - Live model discovery + optional Fast vs. Vision/Agent model split
/// - Custom /Skills manager & local Memory notes
class AiSettingsSheet extends ConsumerStatefulWidget {
  const AiSettingsSheet({super.key});

  @override
  ConsumerState<AiSettingsSheet> createState() => _AiSettingsSheetState();
}

class _AiSettingsSheetState extends ConsumerState<AiSettingsSheet> {
  final TextEditingController _instructionsCtrl = TextEditingController();
  final DraggableScrollableController _sheetCtrl =
      DraggableScrollableController();
  bool _instructionsLoaded = false;

  @override
  void dispose() {
    _instructionsCtrl.dispose();
    _sheetCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ai = ref.watch(aiControllerProvider);
    final aiCtrl = ref.read(aiControllerProvider.notifier);
    final palette = context.marv;

    if (!_instructionsLoaded && ai.isLoaded) {
      _instructionsCtrl.text = ai.settings.customInstructions;
      _instructionsLoaded = true;
    }

    final active = ai.activeProvider;

    return DraggableScrollableSheet(
      controller: _sheetCtrl,
      initialChildSize: 0.88,
      minChildSize: 0.45,
      maxChildSize: 0.96,
      snap: true,
      snapSizes: const [0.55, 0.88, 0.96],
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
                snapSizes: const [0.55, 0.88, 0.96],
                onDismiss: () => Navigator.pop(context),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 12, 10),
                  child: Row(
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        size: 20,
                        color: palette.accent,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Marvin (BYOK)',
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
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
                  children: [
                    // Status Banner
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: (ai.isAiEnabled
                                ? palette.shieldGreen
                                : palette.accent)
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: (ai.isAiEnabled
                                  ? palette.shieldGreen
                                  : palette.accent)
                              .withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            ai.isAiEnabled
                                ? Icons.check_circle_rounded
                                : Icons.key_rounded,
                            color: ai.isAiEnabled
                                ? palette.shieldGreen
                                : palette.accent,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  ai.isAiEnabled
                                      ? 'Marvin Enabled · ${active?.name}'
                                      : 'Add an AI Key to Enable Marvin',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: palette.inkPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  ai.isAiEnabled
                                      ? 'Model: ${active?.chatModel} · Keys stored securely in OS Keystore / Keychain.'
                                      : 'Start with Google Gemini or connect OpenAI, Claude, OpenRouter, or Ollama. Keys never leave your device.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: palette.inkSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),
                    Row(
                      children: [
                        if (ai.isAiEnabled) ...[
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                showModalBottomSheet<void>(
                                  context: context,
                                  isScrollControlled: true,
                                  backgroundColor: Colors.transparent,
                                  builder: (_) => const ApiKeyQrShareSheet(),
                                );
                              },
                              icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                              label: const Text('Share Key QR'),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: FilledButton.tonalIcon(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const QrTransferReceiveSheet(),
                                ),
                              );
                            },
                            icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                            label: const Text('Scan Key QR'),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 20),
                    _Label('AI Providers'),
                    Material(
                      color: palette.surfaceElevated,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(color: palette.hairline),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (var i = 0; i < ai.providers.length; i++) ...[
                            if (i > 0) Divider(height: 1, color: palette.hairline),
                            _ProviderRow(
                              config: ai.providers[i],
                              configured: ai.isProviderConfigured(ai.providers[i]),
                              isActive: active?.id == ai.providers[i].id,
                              onShareQr: ai.isProviderConfigured(ai.providers[i])
                                  ? () {
                                      showModalBottomSheet<void>(
                                        context: context,
                                        isScrollControlled: true,
                                        backgroundColor: Colors.transparent,
                                        builder: (_) => ApiKeyQrShareSheet(
                                          onlyProviderId: ai.providers[i].id,
                                        ),
                                      );
                                    }
                                  : null,
                              onTap: () => _openProviderEditor(
                                context,
                                ai.providers[i],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),
                    _Label('Agent & Privacy Controls'),
                    Material(
                      color: palette.surfaceElevated,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(color: palette.hairline),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          SwitchListTile.adaptive(
                            title: const Text('Marvin Mode'),
                            subtitle: const Text(
                              'Act like Marvin the Paranoid Android (brain the size of a planet, terribly depressed)',
                            ),
                            value: ai.settings.marvinMode,
                            onChanged: (v) => aiCtrl.updateSettings(
                              ai.settings.copyWith(marvinMode: v),
                            ),
                          ),
                          Divider(height: 1, color: palette.hairline),
                          SwitchListTile.adaptive(
                            title: const Text('Use separate Vision / Agent model'),
                            subtitle: const Text(
                              'Use a fast model for tab reading and a stronger model when looking at screenshots',
                            ),
                            value: ai.settings.splitModelsEnabled,
                            onChanged: (v) => aiCtrl.updateSettings(
                              ai.settings.copyWith(splitModelsEnabled: v),
                            ),
                          ),
                          Divider(height: 1, color: palette.hairline),
                          SwitchListTile.adaptive(
                            title: const Text('Allow AI inside Private Space'),
                            subtitle: const Text(
                              'Off by default so Private tabs are never sent to AI providers',
                            ),
                            value: ai.settings.allowInPrivateSpace,
                            onChanged: (v) => aiCtrl.updateSettings(
                              ai.settings.copyWith(allowInPrivateSpace: v),
                            ),
                          ),
                          Divider(height: 1, color: palette.hairline),
                          ListTile(
                            title: const Text('Max Agent Steps per Task'),
                            subtitle: Text(
                              'Up to ${ai.settings.maxAgentSteps} observe/click/scroll actions before pausing',
                            ),
                            trailing: DropdownButton<int>(
                              value: ai.settings.maxAgentSteps,
                              underline: const SizedBox.shrink(),
                              items: const [
                                DropdownMenuItem(value: 8, child: Text('8')),
                                DropdownMenuItem(value: 15, child: Text('15')),
                                DropdownMenuItem(value: 25, child: Text('25')),
                              ],
                              onChanged: (v) => aiCtrl.updateSettings(
                                ai.settings.copyWith(maxAgentSteps: v ?? 15),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),
                    Row(
                      children: [
                        _Label('Custom /Skills'),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () => _openAddSkillDialog(context),
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: const Text('New Skill'),
                        ),
                      ],
                    ),
                    Material(
                      color: palette.surfaceElevated,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(color: palette.hairline),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (var i = 0; i < ai.skills.length; i++) ...[
                            if (i > 0) Divider(height: 1, color: palette.hairline),
                            ListTile(
                              dense: true,
                              leading: Text(
                                '/${ai.skills[i].slug}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: palette.accent,
                                ),
                              ),
                              title: Text(ai.skills[i].name),
                              subtitle: Text(
                                ai.skills[i].description,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: !ai.skills[i].isBuiltIn
                                  ? IconButton(
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 18,
                                      ),
                                      onPressed: () =>
                                          aiCtrl.deleteSkill(ai.skills[i].id),
                                    )
                                  : null,
                            ),
                          ],
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),
                    Row(
                      children: [
                        _Label('Local Memory & Instructions'),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () => _openAddMemoryDialog(context),
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: const Text('Add Note'),
                        ),
                      ],
                    ),
                    Material(
                      color: palette.surfaceElevated,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(color: palette.hairline),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextField(
                              controller: _instructionsCtrl,
                              maxLines: 3,
                              decoration: const InputDecoration(
                                labelText: 'Custom Instructions (local only)',
                                hintText:
                                    'e.g. Keep answers crisp, prefer metric units, cite prices in EUR…',
                              ),
                              onChanged: (v) => aiCtrl.updateSettings(
                                ai.settings.copyWith(customInstructions: v),
                              ),
                            ),
                            if (ai.memoryNotes.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              for (final note in ai.memoryNotes)
                                ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Checkbox(
                                    value: note.enabled,
                                    onChanged: (_) =>
                                        aiCtrl.toggleMemoryNote(note),
                                  ),
                                  title: Text(note.content),
                                  trailing: IconButton(
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                    ),
                                    onPressed: () =>
                                        aiCtrl.deleteMemoryNote(note.id),
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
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

  Future<void> _openProviderEditor(
    BuildContext context,
    AiProviderConfig config,
  ) async {
    final aiCtrl = ref.read(aiControllerProvider.notifier);
    final existingKey = await aiCtrl.readProviderKey(config.id) ?? '';
    final preset = presetForType(config.type);

    final keyCtrl = TextEditingController(text: existingKey);
    final baseCtrl = TextEditingController(text: config.baseUrl);
    final chatModelCtrl = TextEditingController(text: config.chatModel);
    final visionModelCtrl = TextEditingController(text: config.visionModel);
    var obscureKey = true;
    var testing = false;
    String? testStatus;
    bool testOk = false;
    var availableModels = <String>{
      ...?ref.read(aiControllerProvider).discoveredModels[config.id],
      ...preset.suggestedModels,
    }.toList();

    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final palette = ctx.marv;
          return AlertDialog(
            title: Text(config.name),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      preset.subtitle,
                      style: TextStyle(fontSize: 12.5, color: palette.inkMuted),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: keyCtrl,
                      obscureText: obscureKey,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: preset.requiresApiKey
                            ? 'API Key'
                            : 'API Key (optional for local)',
                        hintText: config.type == AiProviderType.gemini
                            ? 'AIza…'
                            : 'sk-…',
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscureKey
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 19,
                          ),
                          onPressed: () =>
                              setState(() => obscureKey = !obscureKey),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: testing
                              ? null
                              : () async {
                                  setState(() {
                                    testing = true;
                                    testStatus = null;
                                  });
                                  final probeCfg = config.copyWith(
                                    baseUrl: baseCtrl.text.trim(),
                                  );
                                  final res = await aiCtrl.testAndFetchModels(
                                    config: probeCfg,
                                    apiKey: keyCtrl.text.trim(),
                                  );
                                  setState(() {
                                    testing = false;
                                    testOk = res.ok;
                                    testStatus = res.message;
                                    if (res.models.isNotEmpty) {
                                      availableModels = {
                                        ...res.models,
                                        ...availableModels,
                                      }.toList();
                                    }
                                  });
                                },
                          icon: testing
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.wifi_tethering_rounded,
                                  size: 16),
                          label: const Text('Test Key & Fetch Models'),
                        ),
                      ],
                    ),
                    if (testStatus != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        testStatus!,
                        style: TextStyle(
                          fontSize: 12,
                          color:
                              testOk ? palette.shieldGreen : palette.dangerRed,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: chatModelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Chat & Quick-Read Model',
                      ),
                    ),
                    if (availableModels.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final m in availableModels.take(8))
                            ActionChip(
                              label: Text(
                                m,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => setState(() {
                                chatModelCtrl.text = m;
                                if (!ref
                                    .read(aiControllerProvider)
                                    .settings
                                    .splitModelsEnabled) {
                                  visionModelCtrl.text = m;
                                }
                              }),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: visionModelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Vision / Agent Model',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: baseCtrl,
                      decoration: const InputDecoration(
                        labelText: 'API Base URL',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              if (existingKey.isNotEmpty || config.enabled)
                TextButton(
                  onPressed: () async {
                    await aiCtrl.removeProviderKey(config.id);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: Text(
                    'Remove Key',
                    style: TextStyle(color: palette.dangerRed),
                  ),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  final nextCfg = config.copyWith(
                    baseUrl: baseCtrl.text.trim(),
                    chatModel: chatModelCtrl.text.trim().isEmpty
                        ? preset.defaultChatModel
                        : chatModelCtrl.text.trim(),
                    visionModel: visionModelCtrl.text.trim().isEmpty
                        ? chatModelCtrl.text.trim()
                        : visionModelCtrl.text.trim(),
                  );
                  await aiCtrl.saveProviderConfig(
                    config: nextCfg,
                    newApiKey: keyCtrl.text.trim(),
                    setActive: true,
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Save & Use'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openAddSkillDialog(BuildContext context) async {
    final slugCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final promptCtrl = TextEditingController();
    var scope = AiSkillScope.currentTab;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('New Custom /Skill'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: slugCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Slash trigger (without /)',
                    hintText: 'e.g. factcheck',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Skill name'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(labelText: 'Short description'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<AiSkillScope>(
                  initialValue: scope,
                  decoration: const InputDecoration(labelText: 'Default scope'),
                  items: const [
                    DropdownMenuItem(
                      value: AiSkillScope.currentTab,
                      child: Text('Current Tab'),
                    ),
                    DropdownMenuItem(
                      value: AiSkillScope.allTabs,
                      child: Text('Quick-Read All Open Tabs'),
                    ),
                    DropdownMenuItem(
                      value: AiSkillScope.agent,
                      child: Text('Visual Agent (See & Act)'),
                    ),
                  ],
                  onChanged: (v) =>
                      setState(() => scope = v ?? AiSkillScope.currentTab),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: promptCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Prompt instructions',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final slug = slugCtrl.text
                    .trim()
                    .replaceAll('/', '')
                    .replaceAll(' ', '')
                    .toLowerCase();
                if (slug.isEmpty || promptCtrl.text.trim().isEmpty) return;
                await ref.read(aiControllerProvider.notifier).upsertSkill(
                      AiSkill(
                        id: const Uuid().v4(),
                        slug: slug,
                        name: nameCtrl.text.trim().isEmpty
                            ? slug
                            : nameCtrl.text.trim(),
                        description: descCtrl.text.trim(),
                        promptTemplate: promptCtrl.text.trim(),
                        defaultScope: scope,
                        updatedAt: DateTime.now().millisecondsSinceEpoch,
                      ),
                    );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openAddMemoryDialog(BuildContext context) async {
    final ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Local Memory Note'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'e.g. I live in Germany and prefer EUR prices.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              await ref
                  .read(aiControllerProvider.notifier)
                  .addMemoryNote(ctrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class _ProviderRow extends StatelessWidget {
  const _ProviderRow({
    required this.config,
    required this.configured,
    required this.isActive,
    required this.onTap,
    this.onShareQr,
  });

  final AiProviderConfig config;
  final bool configured;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback? onShareQr;

  @override
  Widget build(BuildContext context) {
    final palette = context.marv;
    return ListTile(
      leading: Icon(
        isActive
            ? Icons.radio_button_checked_rounded
            : (configured
                ? Icons.key_rounded
                : Icons.radio_button_off_rounded),
        color: isActive
            ? palette.accent
            : (configured ? palette.shieldGreen : palette.inkMuted),
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              config.name,
              style: TextStyle(
                fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
          if (isActive)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: palette.accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Active',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: palette.accent,
                ),
              ),
            )
          else if (configured)
            Text(
              'Key saved',
              style: TextStyle(fontSize: 11.5, color: palette.shieldGreen),
            ),
        ],
      ),
      subtitle: Text(
        configured
            ? config.chatModel
            : presetForType(config.type).subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, color: palette.inkMuted),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onShareQr != null)
            IconButton(
              tooltip: 'Share API key via QR',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.qr_code_2_rounded,
                size: 19,
                color: palette.accent,
              ),
              onPressed: onShareQr,
            ),
          const Icon(Icons.chevron_right_rounded, size: 19),
        ],
      ),
      onTap: onTap,
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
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
