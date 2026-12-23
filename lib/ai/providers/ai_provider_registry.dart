import 'package:dio/dio.dart';

import '../models/ai_models.dart';
import 'ai_provider_adapter.dart';
import 'anthropic_adapter.dart';
import 'gemini_adapter.dart';
import 'openai_compat_adapter.dart';

class AiProviderRegistry {
  AiProviderRegistry({
    GeminiProviderAdapter? gemini,
    AnthropicProviderAdapter? anthropic,
    OpenAiCompatProviderAdapter? openAiCompat,
  })  : _gemini = gemini ?? GeminiProviderAdapter(),
        _anthropic = anthropic ?? AnthropicProviderAdapter(),
        _openAiCompat = openAiCompat ?? OpenAiCompatProviderAdapter();

  final GeminiProviderAdapter _gemini;
  final AnthropicProviderAdapter _anthropic;
  final OpenAiCompatProviderAdapter _openAiCompat;

  AiProviderAdapter adapterFor(AiProviderType type) {
    return switch (type) {
      AiProviderType.gemini => _gemini,
      AiProviderType.anthropic => _anthropic,
      _ => _openAiCompat,
    };
  }

  Stream<AiTurnDelta> streamTurn({
    required AiProviderConfig config,
    required String apiKey,
    required String model,
    required String systemPrompt,
    required List<AiWireMessage> messages,
    required List<AiToolDeclaration> tools,
    CancelToken? cancelToken,
  }) {
    return adapterFor(config.type).streamTurn(
      config: config,
      apiKey: apiKey,
      model: model,
      systemPrompt: systemPrompt,
      messages: messages,
      tools: tools,
      cancelToken: cancelToken,
    );
  }

  Future<List<String>> listModels({
    required AiProviderConfig config,
    required String apiKey,
  }) {
    return adapterFor(config.type).listModels(config: config, apiKey: apiKey);
  }

  Future<String> testConnection({
    required AiProviderConfig config,
    required String apiKey,
  }) {
    return adapterFor(config.type)
        .testConnection(config: config, apiKey: apiKey);
  }
}
