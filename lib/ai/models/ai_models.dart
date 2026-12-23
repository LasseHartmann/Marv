import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

enum AiProviderType {
  gemini,
  openai,
  anthropic,
  openrouter,
  xai,
  mistral,
  groq,
  deepseek,
  custom,
}

class AiProviderPreset {
  const AiProviderPreset({
    required this.id,
    required this.type,
    required this.name,
    required this.subtitle,
    required this.defaultBaseUrl,
    required this.defaultChatModel,
    required this.defaultVisionModel,
    required this.suggestedModels,
    this.requiresApiKey = true,
  });

  final String id;
  final AiProviderType type;
  final String name;
  final String subtitle;
  final String defaultBaseUrl;
  final String defaultChatModel;
  final String defaultVisionModel;
  final List<String> suggestedModels;
  final bool requiresApiKey;
}

const List<AiProviderPreset> kAiProviderPresets = [
  AiProviderPreset(
    id: 'provider-gemini',
    type: AiProviderType.gemini,
    name: 'Google Gemini',
    subtitle: 'Recommended · Gemini Helium, Gemini 4 & 3.8 Flash vision/agents',
    defaultBaseUrl: 'https://generativelanguage.googleapis.com/v1beta',
    defaultChatModel: 'gemini-helium',
    defaultVisionModel: 'gemini-4-hydrogen',
    suggestedModels: [
      'gemini-helium',
      'gemini-4-hydrogen',
      'gemini-4-carbon',
      'gemini-4-neon',
      'gemini-3.8-flash',
      'gemini-flash-latest',
    ],
  ),
  AiProviderPreset(
    id: 'provider-openai',
    type: AiProviderType.openai,
    name: 'OpenAI',
    subtitle: 'GPT-6.3 Astra & GPT-5.5 multimodal reasoning + web agents',
    defaultBaseUrl: 'https://api.openai.com/v1',
    defaultChatModel: 'gpt-5.5',
    defaultVisionModel: 'gpt-6.3-astra',
    suggestedModels: [
      'gpt-6.3-astra',
      'gpt-5.5',
      'gpt-5.4',
      'gpt-5-mini',
      'gpt-5-nano',
    ],
  ),
  AiProviderPreset(
    id: 'provider-anthropic',
    type: AiProviderType.anthropic,
    name: 'Anthropic Claude',
    subtitle: 'Claude 5.6 Sonnet/Opus, Fable 5.2 & Haiku 5.5',
    defaultBaseUrl: 'https://api.anthropic.com/v1',
    defaultChatModel: 'claude-sonnet-5-6',
    defaultVisionModel: 'claude-opus-5-6',
    suggestedModels: [
      'claude-sonnet-5-6',
      'claude-opus-5-6',
      'claude-haiku-5-5',
      'claude-fable-5-2',
    ],
  ),
  AiProviderPreset(
    id: 'provider-openrouter',
    type: AiProviderType.openrouter,
    name: 'OpenRouter',
    subtitle: 'One key for 100+ models (Gemini Helium, Claude 5.6, GPT-6.3, Grok)',
    defaultBaseUrl: 'https://openrouter.ai/api/v1',
    defaultChatModel: 'google/gemini-helium',
    defaultVisionModel: 'anthropic/claude-sonnet-5-6',
    suggestedModels: [
      'google/gemini-helium',
      'google/gemini-4-hydrogen',
      'anthropic/claude-sonnet-5-6',
      'openai/gpt-6.3-astra',
      'x-ai/grok-4.7',
    ],
  ),
  AiProviderPreset(
    id: 'provider-xai',
    type: AiProviderType.xai,
    name: 'xAI (Grok)',
    subtitle: 'Grok 4.7, 4.6 & 4.5 agentic & vision models',
    defaultBaseUrl: 'https://api.x.ai/v1',
    defaultChatModel: 'grok-4.5',
    defaultVisionModel: 'grok-4.7',
    suggestedModels: ['grok-4.7', 'grok-4.6', 'grok-4.5', 'grok-4.3'],
  ),
  AiProviderPreset(
    id: 'provider-mistral',
    type: AiProviderType.mistral,
    name: 'Mistral',
    subtitle: 'Mistral 5 Flash/Nano & Mistral Large 4 (1M context)',
    defaultBaseUrl: 'https://api.mistral.ai/v1',
    defaultChatModel: 'mistral-5-flash',
    defaultVisionModel: 'mistral-large-latest',
    suggestedModels: [
      'mistral-5-flash',
      'mistral-large-latest',
      'mistral-small-latest',
      'mistral-5-nano',
    ],
  ),
  AiProviderPreset(
    id: 'provider-groq',
    type: AiProviderType.groq,
    name: 'Groq',
    subtitle: 'Ultra-low-latency Qwen 3, GPT-OSS & Llama 4 inference',
    defaultBaseUrl: 'https://api.groq.com/openai/v1',
    defaultChatModel: 'qwen3-32b',
    defaultVisionModel: 'meta-llama/llama-4-scout-17b-16e-instruct',
    suggestedModels: [
      'qwen3-32b',
      'gpt-oss-120b',
      'llama-3.3-70b-versatile',
      'meta-llama/llama-4-scout-17b-16e-instruct',
    ],
  ),
  AiProviderPreset(
    id: 'provider-deepseek',
    type: AiProviderType.deepseek,
    name: 'DeepSeek',
    subtitle: 'DeepSeek V4.1 Flash & V4 Pro frontier reasoning',
    defaultBaseUrl: 'https://api.deepseek.com/v1',
    defaultChatModel: 'deepseek-flash',
    defaultVisionModel: 'deepseek-v4-pro',
    suggestedModels: ['deepseek-flash', 'deepseek-v4-pro'],
  ),
  AiProviderPreset(
    id: 'provider-custom',
    type: AiProviderType.custom,
    name: 'Custom / Local (Ollama)',
    subtitle: 'Any OpenAI-compatible server, Ollama, or LM Studio',
    defaultBaseUrl: 'http://127.0.0.1:11434/v1',
    defaultChatModel: 'gemma4',
    defaultVisionModel: 'qwen3-vl',
    suggestedModels: ['gemma4', 'qwen3-vl', 'gemma3', 'llama3.2-vision'],
    requiresApiKey: false,
  ),
];

AiProviderPreset presetForType(AiProviderType type) =>
    kAiProviderPresets.firstWhere(
      (p) => p.type == type,
      orElse: () => kAiProviderPresets.first,
    );

class AiProviderConfig {
  const AiProviderConfig({
    required this.id,
    required this.type,
    required this.name,
    required this.baseUrl,
    required this.chatModel,
    required this.visionModel,
    this.enabled = false,
    required this.updatedAt,
  });

  final String id;
  final AiProviderType type;
  final String name;
  final String baseUrl;
  final String chatModel;
  final String visionModel;
  final bool enabled;
  final int updatedAt;

  AiProviderConfig copyWith({
    String? name,
    String? baseUrl,
    String? chatModel,
    String? visionModel,
    bool? enabled,
    int? updatedAt,
  }) {
    return AiProviderConfig(
      id: id,
      type: type,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      chatModel: chatModel ?? this.chatModel,
      visionModel: visionModel ?? this.visionModel,
      enabled: enabled ?? this.enabled,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'provider_type': type.name,
        'name': name,
        'base_url': baseUrl,
        'chat_model': chatModel,
        'vision_model': visionModel,
        'enabled': enabled ? 1 : 0,
        'updated_at': updatedAt,
      };

  factory AiProviderConfig.fromMap(Map<String, Object?> m) => AiProviderConfig(
        id: m['id'] as String,
        type: AiProviderType.values.firstWhere(
          (e) => e.name == (m['provider_type'] as String? ?? 'gemini'),
          orElse: () => AiProviderType.gemini,
        ),
        name: m['name'] as String? ?? 'Google Gemini',
        baseUrl: m['base_url'] as String? ?? '',
        chatModel: m['chat_model'] as String? ?? 'gemini-helium',
        visionModel: m['vision_model'] as String? ?? 'gemini-4-hydrogen',
        enabled: (m['enabled'] as int? ?? 0) == 1,
        updatedAt: m['updated_at'] as int? ?? 0,
      );
}

class AiSettings {
  const AiSettings({
    this.activeProviderId = 'provider-gemini',
    this.splitModelsEnabled = false,
    this.allowInPrivateSpace = false,
    this.maxAgentSteps = 15,
    this.customInstructions = '',
    this.marvinMode = false,
  });

  final String activeProviderId;
  final bool splitModelsEnabled;
  final bool allowInPrivateSpace;
  final int maxAgentSteps;
  final String customInstructions;
  final bool marvinMode;

  AiSettings copyWith({
    String? activeProviderId,
    bool? splitModelsEnabled,
    bool? allowInPrivateSpace,
    int? maxAgentSteps,
    String? customInstructions,
    bool? marvinMode,
  }) {
    return AiSettings(
      activeProviderId: activeProviderId ?? this.activeProviderId,
      splitModelsEnabled: splitModelsEnabled ?? this.splitModelsEnabled,
      allowInPrivateSpace: allowInPrivateSpace ?? this.allowInPrivateSpace,
      maxAgentSteps: maxAgentSteps ?? this.maxAgentSteps,
      customInstructions: customInstructions ?? this.customInstructions,
      marvinMode: marvinMode ?? this.marvinMode,
    );
  }
}

class AiToolDeclaration {
  const AiToolDeclaration({
    required this.name,
    required this.description,
    required this.parameters,
  });

  final String name;
  final String description;
  final Map<String, dynamic> parameters;
}

class AiToolCall {
  const AiToolCall({
    required this.id,
    required this.name,
    required this.arguments,
    this.providerMeta,
  });

  final String id;
  final String name;
  final Map<String, dynamic> arguments;
  final Map<String, dynamic>? providerMeta;
}

class AiToolResult {
  const AiToolResult({
    required this.toolCallId,
    required this.name,
    required this.outputText,
    this.imageBytes,
    this.imageMimeType = 'image/jpeg',
    this.isError = false,
    this.summary,
  });

  final String toolCallId;
  final String name;
  final String outputText;
  final Uint8List? imageBytes;
  final String imageMimeType;
  final bool isError;
  final String? summary;
}

/// Wire message passed into provider adapters during multi-step tool loops.
class AiWireMessage {
  const AiWireMessage({
    required this.role, // 'user', 'assistant', 'tool'
    this.text = '',
    this.imageBytes,
    this.imageMimeType = 'image/jpeg',
    this.toolCalls = const [],
    this.toolResults = const [],
  });

  final String role;
  final String text;
  final Uint8List? imageBytes;
  final String imageMimeType;
  final List<AiToolCall> toolCalls;
  final List<AiToolResult> toolResults;
}

class AiTurnDelta {
  const AiTurnDelta({
    this.textDelta = '',
    this.toolCalls = const [],
    this.isDone = false,
    this.error,
  });

  final String textDelta;
  final List<AiToolCall> toolCalls;
  final bool isDone;
  final String? error;
}

class AiCitation {
  const AiCitation({
    required this.label,
    required this.url,
    this.tabId,
  });

  final String label;
  final String url;
  final String? tabId;

  Map<String, dynamic> toJson() => {
        'label': label,
        'url': url,
        if (tabId != null) 'tabId': tabId,
      };

  factory AiCitation.fromJson(Map<dynamic, dynamic> j) => AiCitation(
        label: j['label'] as String? ?? '',
        url: j['url'] as String? ?? '',
        tabId: j['tabId'] as String?,
      );
}

class AgentStepTrace {
  const AgentStepTrace({
    required this.stepNumber,
    required this.toolName,
    required this.summary,
    required this.timestampMs,
    this.isError = false,
    this.thumbnailBytes,
  });

  final int stepNumber;
  final String toolName;
  final String summary;
  final int timestampMs;
  final bool isError;
  final Uint8List? thumbnailBytes;

  Map<String, dynamic> toJson() => {
        'stepNumber': stepNumber,
        'toolName': toolName,
        'summary': summary,
        'timestampMs': timestampMs,
        'isError': isError,
      };

  factory AgentStepTrace.fromJson(Map<dynamic, dynamic> j) => AgentStepTrace(
        stepNumber: (j['stepNumber'] as num? ?? 0).toInt(),
        toolName: j['toolName'] as String? ?? '',
        summary: j['summary'] as String? ?? '',
        timestampMs: (j['timestampMs'] as num? ?? 0).toInt(),
        isError: j['isError'] == true,
      );
}

class AiChatMessage {
  const AiChatMessage({
    required this.id,
    required this.conversationId,
    required this.role,
    required this.content,
    this.citations = const [],
    this.agentSteps = const [],
    this.contextChips = const [],
    required this.createdAt,
  });

  final String id;
  final String conversationId;
  final String role; // 'user' | 'assistant'
  final String content;
  final List<AiCitation> citations;
  final List<AgentStepTrace> agentSteps;
  final List<String> contextChips;
  final int createdAt;

  AiChatMessage copyWith({
    String? content,
    List<AiCitation>? citations,
    List<AgentStepTrace>? agentSteps,
    List<String>? contextChips,
  }) {
    return AiChatMessage(
      id: id,
      conversationId: conversationId,
      role: role,
      content: content ?? this.content,
      citations: citations ?? this.citations,
      agentSteps: agentSteps ?? this.agentSteps,
      contextChips: contextChips ?? this.contextChips,
      createdAt: createdAt,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'conversation_id': conversationId,
        'role': role,
        'content_markdown': content,
        'citations_json': jsonEncode(citations.map((c) => c.toJson()).toList()),
        'tool_trace_json':
            jsonEncode(agentSteps.map((s) => s.toJson()).toList()),
        'context_chips_json': jsonEncode(contextChips),
        'created_at': createdAt,
      };

  factory AiChatMessage.fromMap(Map<String, Object?> m) {
    List<AiCitation> parseCitations() {
      try {
        final raw = jsonDecode(m['citations_json'] as String? ?? '[]');
        if (raw is List) {
          return raw.whereType<Map>().map(AiCitation.fromJson).toList();
        }
      } catch (_) {}
      return const [];
    }

    List<AgentStepTrace> parseSteps() {
      try {
        final raw = jsonDecode(m['tool_trace_json'] as String? ?? '[]');
        if (raw is List) {
          return raw.whereType<Map>().map(AgentStepTrace.fromJson).toList();
        }
      } catch (_) {}
      return const [];
    }

    List<String> parseChips() {
      try {
        final raw = jsonDecode(m['context_chips_json'] as String? ?? '[]');
        if (raw is List) return raw.map((e) => e.toString()).toList();
      } catch (_) {}
      return const [];
    }

    return AiChatMessage(
      id: m['id'] as String,
      conversationId: m['conversation_id'] as String,
      role: m['role'] as String? ?? 'assistant',
      content: m['content_markdown'] as String? ?? '',
      citations: parseCitations(),
      agentSteps: parseSteps(),
      contextChips: parseChips(),
      createdAt: m['created_at'] as int? ?? 0,
    );
  }
}

class AiConversation {
  const AiConversation({
    required this.id,
    required this.spaceId,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String spaceId;
  final String title;
  final int createdAt;
  final int updatedAt;

  Map<String, Object?> toMap() => {
        'id': id,
        'space_id': spaceId,
        'title': title,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory AiConversation.fromMap(Map<String, Object?> m) => AiConversation(
        id: m['id'] as String,
        spaceId: m['space_id'] as String,
        title: m['title'] as String? ?? 'New Chat',
        createdAt: m['created_at'] as int? ?? 0,
        updatedAt: m['updated_at'] as int? ?? 0,
      );
}

enum AiSkillScope { currentTab, allTabs, agent, none }

class AiSkill {
  const AiSkill({
    required this.id,
    required this.slug,
    required this.name,
    required this.description,
    required this.promptTemplate,
    this.defaultScope = AiSkillScope.currentTab,
    this.isBuiltIn = false,
    required this.updatedAt,
  });

  final String id;
  final String slug; // without leading /
  final String name;
  final String description;
  final String promptTemplate;
  final AiSkillScope defaultScope;
  final bool isBuiltIn;
  final int updatedAt;

  Map<String, Object?> toMap() => {
        'id': id,
        'slug': slug,
        'name': name,
        'description': description,
        'prompt_template': promptTemplate,
        'default_scope': defaultScope.name,
        'is_built_in': isBuiltIn ? 1 : 0,
        'updated_at': updatedAt,
      };

  factory AiSkill.fromMap(Map<String, Object?> m) => AiSkill(
        id: m['id'] as String,
        slug: m['slug'] as String,
        name: m['name'] as String,
        description: m['description'] as String? ?? '',
        promptTemplate: m['prompt_template'] as String? ?? '',
        defaultScope: AiSkillScope.values.firstWhere(
          (e) => e.name == (m['default_scope'] as String? ?? 'currentTab'),
          orElse: () => AiSkillScope.currentTab,
        ),
        isBuiltIn: (m['is_built_in'] as int? ?? 0) == 1,
        updatedAt: m['updated_at'] as int? ?? 0,
      );
}

class AiMemoryNote {
  const AiMemoryNote({
    required this.id,
    required this.content,
    this.enabled = true,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String content;
  final bool enabled;
  final int createdAt;
  final int updatedAt;

  AiMemoryNote copyWith({
    String? content,
    bool? enabled,
    int? updatedAt,
  }) {
    return AiMemoryNote(
      id: id,
      content: content ?? this.content,
      enabled: enabled ?? this.enabled,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'content': content,
        'enabled': enabled ? 1 : 0,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory AiMemoryNote.fromMap(Map<String, Object?> m) => AiMemoryNote(
        id: m['id'] as String,
        content: m['content'] as String? ?? '',
        enabled: (m['enabled'] as int? ?? 1) == 1,
        createdAt: m['created_at'] as int? ?? 0,
        updatedAt: m['updated_at'] as int? ?? 0,
      );
}

class AgentApprovalRequest {
  AgentApprovalRequest({
    required this.title,
    required this.details,
    required this.riskReason,
  }) : completer = Completer<bool>();

  final String title;
  final String details;
  final String riskReason;
  final Completer<bool> completer;
}

class AgentHandoffRequest {
  AgentHandoffRequest({
    required this.reason,
    required this.instruction,
  }) : completer = Completer<bool>();

  final String reason;
  final String instruction;
  final Completer<bool> completer;
}
