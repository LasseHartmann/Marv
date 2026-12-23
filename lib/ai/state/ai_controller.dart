import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/marv_database.dart';
import '../../core/models/browser_models.dart';
import '../../core/utils/url_utils.dart';
import '../../engine/native_input_channel.dart';
import '../../features/tabs/browser_controller.dart';
import '../agent/ai_tool_registry.dart';
import '../agent/browser_agent_runner.dart';
import '../context/tab_content_cache.dart';
import '../models/ai_models.dart';
import '../providers/ai_provider_registry.dart';
import '../storage/ai_key_vault.dart';

class AiState {
  const AiState({
    this.isLoaded = false,
    this.providers = const [],
    this.configuredKeyIds = const {},
    this.settings = const AiSettings(),
    this.skills = const [],
    this.memoryNotes = const [],
    this.conversations = const [],
    this.activeConversationId,
    this.messages = const [],
    this.panelOpen = false,
    this.isStreaming = false,
    this.activeStatus = '',
    this.liveSteps = const [],
    this.pendingApproval,
    this.pendingHandoff,
    this.discoveredModels = const {},
  });

  final bool isLoaded;
  final List<AiProviderConfig> providers;
  final Set<String> configuredKeyIds;
  final AiSettings settings;
  final List<AiSkill> skills;
  final List<AiMemoryNote> memoryNotes;
  final List<AiConversation> conversations;
  final String? activeConversationId;
  final List<AiChatMessage> messages;
  final bool panelOpen;
  final bool isStreaming;
  final String activeStatus;
  final List<AgentStepTrace> liveSteps;
  final AgentApprovalRequest? pendingApproval;
  final AgentHandoffRequest? pendingHandoff;
  final Map<String, List<String>> discoveredModels;

  bool isProviderConfigured(AiProviderConfig cfg) {
    if (cfg.type == AiProviderType.custom) {
      return cfg.enabled && cfg.baseUrl.trim().isNotEmpty;
    }
    return cfg.enabled && configuredKeyIds.contains(cfg.id);
  }

  /// Strict BYOK gate: Marv AI stays completely dormant until a provider key
  /// (or explicit local custom endpoint) is configured in Settings.
  bool get isAiEnabled => providers.any(isProviderConfigured);

  AiProviderConfig? get activeProvider {
    for (final p in providers) {
      if (p.id == settings.activeProviderId && isProviderConfigured(p)) {
        return p;
      }
    }
    for (final p in providers) {
      if (isProviderConfigured(p)) return p;
    }
    return null;
  }

  bool isAvailableForSpace({required bool isPrivateSpace}) {
    if (!isAiEnabled) return false;
    if (isPrivateSpace && !settings.allowInPrivateSpace) return false;
    return true;
  }

  AiState copyWith({
    bool? isLoaded,
    List<AiProviderConfig>? providers,
    Set<String>? configuredKeyIds,
    AiSettings? settings,
    List<AiSkill>? skills,
    List<AiMemoryNote>? memoryNotes,
    List<AiConversation>? conversations,
    String? activeConversationId,
    bool clearActiveConversation = false,
    List<AiChatMessage>? messages,
    bool? panelOpen,
    bool? isStreaming,
    String? activeStatus,
    List<AgentStepTrace>? liveSteps,
    AgentApprovalRequest? pendingApproval,
    bool clearPendingApproval = false,
    AgentHandoffRequest? pendingHandoff,
    bool clearPendingHandoff = false,
    Map<String, List<String>>? discoveredModels,
  }) {
    return AiState(
      isLoaded: isLoaded ?? this.isLoaded,
      providers: providers ?? this.providers,
      configuredKeyIds: configuredKeyIds ?? this.configuredKeyIds,
      settings: settings ?? this.settings,
      skills: skills ?? this.skills,
      memoryNotes: memoryNotes ?? this.memoryNotes,
      conversations: conversations ?? this.conversations,
      activeConversationId: clearActiveConversation
          ? null
          : (activeConversationId ?? this.activeConversationId),
      messages: messages ?? this.messages,
      panelOpen: panelOpen ?? this.panelOpen,
      isStreaming: isStreaming ?? this.isStreaming,
      activeStatus: activeStatus ?? this.activeStatus,
      liveSteps: liveSteps ?? this.liveSteps,
      pendingApproval: clearPendingApproval
          ? null
          : (pendingApproval ?? this.pendingApproval),
      pendingHandoff: clearPendingHandoff
          ? null
          : (pendingHandoff ?? this.pendingHandoff),
      discoveredModels: discoveredModels ?? this.discoveredModels,
    );
  }
}

class AiController extends StateNotifier<AiState> {
  AiController({
    required this._db,
    required this._keyVault,
    required AiProviderRegistry providerRegistry,
    required BrowserController browserController,
    required TabContentCache tabCache,
    required NativeInputChannel nativeInput,
  })  : _providerRegistry = providerRegistry,
        _browserController = browserController,
        _tabCache = tabCache,
        _runner = BrowserAgentRunner(
          providers: providerRegistry,
          tools: AiToolRegistry(
            browserController: browserController,
            tabCache: tabCache,
            nativeInput: nativeInput,
          ),
        ),
        super(const AiState());

  final MarvDatabase _db;
  final AiKeyVault _keyVault;
  final AiProviderRegistry _providerRegistry;
  final BrowserController _browserController;
  final TabContentCache _tabCache;
  final BrowserAgentRunner _runner;
  CancelToken? _activeCancel;
  static const _uuid = Uuid();

  Future<void> initialize() async {
    final providers = await _db.getAiProviderConfigs();
    final settings = await _db.getAiSettings();
    final skills = await _db.getAiSkills();
    final memories = await _db.getAiMemoryNotes();
    final allKeys = await _keyVault.readAllKeys();
    final spaceId = _browserController.currentState.activeSpaceId;
    final convs = await _db.getAiConversations(spaceId);

    if (!mounted) return;
    state = state.copyWith(
      isLoaded: true,
      providers: providers,
      configuredKeyIds: allKeys.keys.toSet(),
      settings: settings,
      skills: skills,
      memoryNotes: memories,
      conversations: convs,
    );
  }

  void openPanel() {
    if (!state.isAiEnabled) return;
    state = state.copyWith(panelOpen: true);
  }

  void closePanel() {
    state = state.copyWith(panelOpen: false);
  }

  void togglePanel() {
    if (!state.isAiEnabled) return;
    state = state.copyWith(panelOpen: !state.panelOpen);
  }

  // ---- Provider Key & Configuration Management ----

  Future<String?> readProviderKey(String providerId) =>
      _keyVault.readKey(providerId);

  Future<void> saveProviderConfig({
    required AiProviderConfig config,
    String? newApiKey,
    bool setActive = true,
  }) async {
    if (newApiKey != null) {
      await _keyVault.writeKey(config.id, newApiKey);
    }
    final existingKey = await _keyVault.readKey(config.id);
    final hasKey = existingKey != null && existingKey.trim().isNotEmpty;
    final shouldEnable = config.type == AiProviderType.custom
        ? config.baseUrl.trim().isNotEmpty
        : hasKey;

    final updated = config.copyWith(
      enabled: shouldEnable,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _db.upsertAiProviderConfig(updated);

    final providers = await _db.getAiProviderConfigs();
    final allKeys = await _keyVault.readAllKeys();
    var nextSettings = state.settings;
    if (setActive && shouldEnable) {
      nextSettings = nextSettings.copyWith(activeProviderId: updated.id);
      await _db.saveAiSettings(nextSettings);
    }

    if (!mounted) return;
    state = state.copyWith(
      providers: providers,
      configuredKeyIds: allKeys.keys.toSet(),
      settings: nextSettings,
    );
  }

  Future<void> removeProviderKey(String providerId) async {
    await _keyVault.deleteKey(providerId);
    final target =
        state.providers.where((p) => p.id == providerId).firstOrNull;
    if (target != null) {
      await _db.upsertAiProviderConfig(
        target.copyWith(
          enabled: false,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }
    final providers = await _db.getAiProviderConfigs();
    final allKeys = await _keyVault.readAllKeys();

    if (!mounted) return;
    final nextState = state.copyWith(
      providers: providers,
      configuredKeyIds: allKeys.keys.toSet(),
    );
    state = nextState.isAiEnabled
        ? nextState
        : nextState.copyWith(panelOpen: false);
  }

  Future<({bool ok, String message, List<String> models})> testAndFetchModels({
    required AiProviderConfig config,
    required String apiKey,
  }) async {
    try {
      final msg = await _providerRegistry.testConnection(
        config: config,
        apiKey: apiKey.trim(),
      );
      final models = await _providerRegistry.listModels(
        config: config,
        apiKey: apiKey.trim(),
      );
      if (mounted && models.isNotEmpty) {
        state = state.copyWith(
          discoveredModels: {...state.discoveredModels, config.id: models},
        );
      }
      return (ok: true, message: msg, models: models);
    } catch (e) {
      return (
        ok: false,
        message: e.toString().replaceFirst('Exception: ', ''),
        models: const <String>[],
      );
    }
  }

  Future<void> updateSettings(AiSettings next) async {
    await _db.saveAiSettings(next);
    if (!mounted) return;
    state = state.copyWith(settings: next);
  }

  // ---- Skills & Local Memory ----

  Future<void> upsertSkill(AiSkill skill) async {
    await _db.upsertAiSkill(skill);
    final skills = await _db.getAiSkills();
    if (mounted) state = state.copyWith(skills: skills);
  }

  Future<void> deleteSkill(String id) async {
    await _db.deleteAiSkill(id);
    final skills = await _db.getAiSkills();
    if (mounted) state = state.copyWith(skills: skills);
  }

  Future<void> addMemoryNote(String content) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.upsertAiMemoryNote(
      AiMemoryNote(
        id: _uuid.v4(),
        content: trimmed,
        enabled: true,
        createdAt: now,
        updatedAt: now,
      ),
    );
    final notes = await _db.getAiMemoryNotes();
    if (mounted) state = state.copyWith(memoryNotes: notes);
  }

  Future<void> toggleMemoryNote(AiMemoryNote note) async {
    await _db.upsertAiMemoryNote(
      note.copyWith(
        enabled: !note.enabled,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    final notes = await _db.getAiMemoryNotes();
    if (mounted) state = state.copyWith(memoryNotes: notes);
  }

  Future<void> deleteMemoryNote(String id) async {
    await _db.deleteAiMemoryNote(id);
    final notes = await _db.getAiMemoryNotes();
    if (mounted) state = state.copyWith(memoryNotes: notes);
  }

  // ---- Conversations ----

  void startNewChat() {
    stopGeneration();
    state = state.copyWith(
      clearActiveConversation: true,
      messages: const [],
      liveSteps: const [],
      activeStatus: '',
    );
  }

  Future<void> refreshConversationsForCurrentSpace() async {
    final spaceId = _browserController.currentState.activeSpaceId;
    final convs = await _db.getAiConversations(spaceId);
    if (mounted) state = state.copyWith(conversations: convs);
  }

  Future<void> selectConversation(String conversationId) async {
    stopGeneration();
    final msgs = await _db.getAiMessages(conversationId);
    if (!mounted) return;
    state = state.copyWith(
      activeConversationId: conversationId,
      messages: msgs,
      liveSteps: const [],
    );
  }

  Future<void> deleteConversation(String conversationId) async {
    await _db.deleteAiConversation(conversationId);
    final spaceId = _browserController.currentState.activeSpaceId;
    final convs = await _db.getAiConversations(spaceId);
    if (!mounted) return;
    state = state.copyWith(
      conversations: convs,
      clearActiveConversation: state.activeConversationId == conversationId,
      messages:
          state.activeConversationId == conversationId ? const [] : state.messages,
    );
  }

  // ---- Sending Prompts & Running Agent Loop ----

  void stopGeneration() {
    _activeCancel?.cancel('Stopped by user');
    _activeCancel = null;
    if (state.pendingApproval != null &&
        !state.pendingApproval!.completer.isCompleted) {
      state.pendingApproval!.completer.complete(false);
    }
    if (state.pendingHandoff != null &&
        !state.pendingHandoff!.completer.isCompleted) {
      state.pendingHandoff!.completer.complete(false);
    }
    if (mounted) {
      state = state.copyWith(
        isStreaming: false,
        activeStatus: '',
        clearPendingApproval: true,
        clearPendingHandoff: true,
      );
    }
  }

  void resolveApproval(bool approved) {
    final req = state.pendingApproval;
    if (req != null && !req.completer.isCompleted) {
      req.completer.complete(approved);
    }
    state = state.copyWith(clearPendingApproval: true);
  }

  void resolveHandoff(bool resume) {
    final req = state.pendingHandoff;
    if (req != null && !req.completer.isCompleted) {
      req.completer.complete(resume);
    }
    state = state.copyWith(clearPendingHandoff: true);
  }

  Future<void> sendPrompt({
    required String prompt,
    List<String> attachedTabIds = const [],
    bool attachAllSpaceTabs = false,
    AiSkill? skill,
    String? selectionExcerpt,
    bool openPanelIfClosed = true,
  }) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty && skill == null) return;

    final browserState = _browserController.currentState;
    if (!state.isAvailableForSpace(
      isPrivateSpace: browserState.isPrivateSpaceActive,
    )) {
      return;
    }

    final provider = state.activeProvider;
    if (provider == null) return;
    final apiKey = (await _keyVault.readKey(provider.id)) ?? '';
    if (provider.type != AiProviderType.custom && apiKey.isEmpty) return;

    if (state.isStreaming) stopGeneration();

    final now = DateTime.now().millisecondsSinceEpoch;
    final isPrivate = browserState.isPrivateSpaceActive;

    // Ensure conversation record exists (in-memory only for Private Space)
    var convId = state.activeConversationId;
    if (convId == null) {
      convId = _uuid.v4();
      final titleSource = skill != null ? '/${skill.slug} $trimmed' : trimmed;
      final title = titleSource.length > 48
          ? '${titleSource.substring(0, 48)}…'
          : titleSource;
      final conv = AiConversation(
        id: convId,
        spaceId: browserState.activeSpaceId,
        title: title.trim().isEmpty ? 'Marvin Chat' : title.trim(),
        createdAt: now,
        updatedAt: now,
      );
      if (!isPrivate) {
        await _db.upsertAiConversation(conv);
      }
      state = state.copyWith(
        activeConversationId: convId,
        conversations: [conv, ...state.conversations],
      );
    }

    // Build visible context chips + preloaded prompt context for @mentions
    final contextChips = <String>[
      if (skill != null) '/${skill.slug}',
      if (attachAllSpaceTabs || skill?.defaultScope == AiSkillScope.allTabs)
        '@All Tabs (${browserState.activeSpaceTabs.where((t) => !t.isBlank).length})',
      if (selectionExcerpt != null && selectionExcerpt.isNotEmpty)
        'Selection',
    ];
    final preloadedContext = StringBuffer();

    if (selectionExcerpt != null && selectionExcerpt.trim().isNotEmpty) {
      preloadedContext
        ..writeln('Highlighted text on active page:')
        ..writeln('"""\n${selectionExcerpt.trim()}\n"""\n');
    }

    final explicitTabs = <BrowserTab>[];
    for (final tid in attachedTabIds) {
      final t = browserState.tabById(tid);
      if (t != null && !t.isBlank) {
        explicitTabs.add(t);
        contextChips.add('@${UrlUtils.displayDomain(t.url)}');
      }
    }

    if (attachAllSpaceTabs || skill?.defaultScope == AiSkillScope.allTabs) {
      final allEntries = await _tabCache.quickReadAllTabs(
        tabs: browserState.activeSpaceTabs,
        liveSessions: _browserController.liveSessions,
        maxCharsPerTab: 2800,
      );
      if (allEntries.isNotEmpty) {
        preloadedContext.writeln('Pre-loaded Quick-Read of all open tabs in Space:');
        for (var i = 0; i < allEntries.length; i++) {
          final e = allEntries[i];
          preloadedContext
            ..writeln('--- Tab ${i + 1}: "${e.title}" (${e.url}) [tabId=${e.tabId}] ---')
            ..writeln(e.text)
            ..writeln();
        }
      }
    } else if (explicitTabs.isNotEmpty) {
      preloadedContext.writeln('User-mentioned tabs:');
      for (final t in explicitTabs) {
        final e = await _tabCache.readTab(
          tab: t,
          liveSession: _browserController.sessionFor(t.id),
          maxChars: 5000,
        );
        preloadedContext
          ..writeln('--- @${e.title} (${e.url}) [tabId=${e.tabId}] ---')
          ..writeln(e.text)
          ..writeln();
      }
    }

    final displayPrompt = skill != null
        ? (trimmed.isEmpty ? '/${skill.slug}' : '/${skill.slug} $trimmed')
        : trimmed;

    final userMsg = AiChatMessage(
      id: _uuid.v4(),
      conversationId: convId,
      role: 'user',
      content: displayPrompt,
      contextChips: contextChips,
      createdAt: now,
    );

    final assistantMsgId = _uuid.v4();
    final assistantPlaceholder = AiChatMessage(
      id: assistantMsgId,
      conversationId: convId,
      role: 'assistant',
      content: '',
      createdAt: now + 1,
    );

    if (!isPrivate) {
      await _db.upsertAiMessage(userMsg);
    }

    final priorMessages = List<AiChatMessage>.from(state.messages);
    state = state.copyWith(
      panelOpen: openPanelIfClosed ? true : state.panelOpen,
      messages: [...priorMessages, userMsg, assistantPlaceholder],
      isStreaming: true,
      activeStatus: state.settings.marvinMode ? 'Sighing deeply…' : 'Thinking…',
      liveSteps: const [],
    );

    // Construct LLM wire history (last 12 turns for crisp context)
    final wireMessages = <AiWireMessage>[];
    for (final m in priorMessages.reversed.take(12).toList().reversed) {
      wireMessages.add(AiWireMessage(role: m.role, text: m.content));
    }

    final effectiveUserText = StringBuffer();
    if (skill != null) {
      effectiveUserText
        ..writeln('[Skill: /${skill.slug} — ${skill.name}]')
        ..writeln(skill.promptTemplate);
      if (trimmed.isNotEmpty) {
        effectiveUserText
          ..writeln()
          ..writeln('User request: $trimmed');
      }
    } else {
      effectiveUserText.writeln(trimmed);
    }
    if (preloadedContext.isNotEmpty) {
      effectiveUserText
        ..writeln()
        ..writeln(preloadedContext.toString());
    }
    wireMessages.add(
      AiWireMessage(role: 'user', text: effectiveUserText.toString().trim()),
    );

    final activeTab = browserState.focusedTab;
    final systemPrompt = _runner.buildSystemPrompt(
      spaceName: browserState.activeSpace.name,
      openTabCount: browserState.activeSpaceTabs.length,
      activeTabTitle: activeTab?.isBlank == true ? null : activeTab?.title,
      activeTabUrl: activeTab?.isBlank == true ? null : activeTab?.url,
      customInstructions: state.settings.customInstructions,
      memoryNotes: state.memoryNotes,
      marvinMode: state.settings.marvinMode,
    );

    final cancelToken = CancelToken();
    _activeCancel = cancelToken;

    final result = await _runner.run(
      provider: provider,
      apiKey: apiKey,
      settings: state.settings,
      systemPrompt: systemPrompt,
      initialMessages: wireMessages,
      preferVisionModel: skill?.defaultScope == AiSkillScope.agent,
      cancelToken: cancelToken,
      onTextUpdate: (cumulative) {
        if (!mounted) return;
        _updateAssistantMessage(
          assistantMsgId,
          (m) => m.copyWith(content: cumulative),
        );
      },
      onStatusUpdate: (status) {
        if (mounted) state = state.copyWith(activeStatus: status);
      },
      onStepTrace: (step) {
        if (!mounted) return;
        final nextSteps = [...state.liveSteps, step];
        state = state.copyWith(liveSteps: nextSteps);
        _updateAssistantMessage(
          assistantMsgId,
          (m) => m.copyWith(agentSteps: nextSteps),
        );
      },
      onApprovalRequired: (req) async {
        if (!mounted) return false;
        state = state.copyWith(pendingApproval: req);
        return req.completer.future;
      },
      onHandoffRequired: (req) async {
        if (!mounted) return false;
        state = state.copyWith(pendingHandoff: req);
        return req.completer.future;
      },
    );

    if (!mounted) return;
    final finalContent = result.error != null
        ? (result.finalText.isEmpty
            ? '⚠️ ${result.error}'
            : '${result.finalText}\n\n⚠️ ${result.error}')
        : (result.finalText.isEmpty ? 'Done.' : result.finalText);

    final completedMsg = _updateAssistantMessage(
      assistantMsgId,
      (m) => m.copyWith(
        content: finalContent,
        agentSteps: result.steps,
        citations: result.citations,
      ),
    );

    if (!isPrivate && completedMsg != null) {
      await _db.upsertAiMessage(completedMsg);
    }

    _activeCancel = null;
    state = state.copyWith(
      isStreaming: false,
      activeStatus: '',
      clearPendingApproval: true,
      clearPendingHandoff: true,
    );
  }

  AiChatMessage? _updateAssistantMessage(
    String id,
    AiChatMessage Function(AiChatMessage) transform,
  ) {
    AiChatMessage? updated;
    state = state.copyWith(
      messages: [
        for (final m in state.messages)
          if (m.id == id) (updated = transform(m)) else m,
      ],
    );
    return updated;
  }

  @override
  void dispose() {
    _activeCancel?.cancel();
    super.dispose();
  }
}
