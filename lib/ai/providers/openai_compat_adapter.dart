import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../models/ai_models.dart';
import 'ai_provider_adapter.dart';

/// Unified OpenAI-Compatible SSE adapter covering:
/// OpenAI, OpenRouter, xAI (Grok), Mistral, Groq, DeepSeek, and Custom/Ollama.
class OpenAiCompatProviderAdapter implements AiProviderAdapter {
  OpenAiCompatProviderAdapter({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 120),
              ),
            );

  final Dio _dio;

  String _cleanBase(AiProviderConfig config) {
    final b = config.baseUrl.trim();
    final effective = b.isEmpty ? 'https://api.openai.com/v1' : b;
    return effective.endsWith('/')
        ? effective.substring(0, effective.length - 1)
        : effective;
  }

  Map<String, String> _headers(AiProviderConfig config, String apiKey) {
    final h = <String, String>{'Content-Type': 'application/json'};
    if (apiKey.trim().isNotEmpty) {
      h['Authorization'] = 'Bearer ${apiKey.trim()}';
    }
    if (config.type == AiProviderType.openrouter) {
      h['HTTP-Referer'] = 'https://github.com/LasseHartmann/Marv';
      h['X-Title'] = 'Marv Browser';
    }
    return h;
  }

  Map<String, dynamic> buildRequestBody({
    required String model,
    required String systemPrompt,
    required List<AiWireMessage> messages,
    required List<AiToolDeclaration> tools,
  }) {
    final wire = <Map<String, dynamic>>[];

    if (systemPrompt.trim().isNotEmpty) {
      wire.add({'role': 'system', 'content': systemPrompt});
    }

    for (final msg in messages) {
      if (msg.role == 'user') {
        if (msg.imageBytes != null && msg.imageBytes!.isNotEmpty) {
          wire.add({
            'role': 'user',
            'content': [
              if (msg.text.isNotEmpty) {'type': 'text', 'text': msg.text},
              {
                'type': 'image_url',
                'image_url': {
                  'url':
                      'data:${msg.imageMimeType};base64,${base64Encode(msg.imageBytes!)}',
                },
              },
            ],
          });
        } else {
          wire.add({'role': 'user', 'content': msg.text});
        }
      } else if (msg.role == 'assistant') {
        final m = <String, dynamic>{
          'role': 'assistant',
          'content': msg.text.isEmpty ? null : msg.text,
        };
        if (msg.toolCalls.isNotEmpty) {
          m['tool_calls'] = msg.toolCalls
              .map(
                (tc) => {
                  'id': tc.id,
                  'type': 'function',
                  'function': {
                    'name': tc.name,
                    'arguments': jsonEncode(tc.arguments),
                  },
                },
              )
              .toList();
        }
        wire.add(m);
      } else if (msg.role == 'tool') {
        final attachedImages = <Uint8List>[];
        for (final res in msg.toolResults) {
          wire.add({
            'role': 'tool',
            'tool_call_id': res.toolCallId,
            'name': res.name,
            'content': res.outputText,
          });
          if (res.imageBytes != null && res.imageBytes!.isNotEmpty) {
            attachedImages.add(res.imageBytes!);
          }
        }
        // Attach observed viewport screenshot cleanly as follow-up vision frame
        if (attachedImages.isNotEmpty) {
          wire.add({
            'role': 'user',
            'content': [
              {
                'type': 'text',
                'text':
                    'Here is the current viewport screenshot captured by the tool above (numbered boxes match element IDs):',
              },
              for (final img in attachedImages)
                {
                  'type': 'image_url',
                  'image_url': {
                    'url': 'data:image/jpeg;base64,${base64Encode(img)}',
                  },
                },
            ],
          });
        }
      }
    }

    return {
      'model': model,
      'stream': true,
      'messages': wire,
      if (tools.isNotEmpty)
        'tools': tools
            .map(
              (t) => {
                'type': 'function',
                'function': {
                  'name': t.name,
                  'description': t.description,
                  'parameters': t.parameters,
                },
              },
            )
            .toList(),
    };
  }

  @override
  Stream<AiTurnDelta> streamTurn({
    required AiProviderConfig config,
    required String apiKey,
    required String model,
    required String systemPrompt,
    required List<AiWireMessage> messages,
    required List<AiToolDeclaration> tools,
    CancelToken? cancelToken,
  }) async* {
    final url = '${_cleanBase(config)}/chat/completions';
    final body = buildRequestBody(
      model: model,
      systemPrompt: systemPrompt,
      messages: messages,
      tools: tools,
    );

    final accumTools = <int, _ToolAccum>{};

    try {
      final response = await _dio.post<ResponseBody>(
        url,
        data: body,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: _headers(config, apiKey),
        ),
      );

      final stream = response.data?.stream;
      if (stream == null) {
        yield const AiTurnDelta(isDone: true);
        return;
      }

      await for (final data in parseSseDataStream(stream)) {
        if (data == '[DONE]') break;
        try {
          final decoded = jsonDecode(data);
          if (decoded is! Map<String, dynamic>) continue;
          if (decoded['error'] is Map) {
            yield AiTurnDelta(
              error: decoded['error']['message']?.toString() ?? 'Provider error',
              isDone: true,
            );
            return;
          }

          final choices = decoded['choices'];
          if (choices is! List || choices.isEmpty) continue;
          final delta = choices.first['delta'];
          if (delta is! Map) continue;

          if (delta['content'] is String && (delta['content'] as String).isNotEmpty) {
            yield AiTurnDelta(textDelta: delta['content'] as String);
          }

          if (delta['tool_calls'] is List) {
            for (final tc in (delta['tool_calls'] as List).whereType<Map>()) {
              final idx = (tc['index'] as num? ?? 0).toInt();
              final slot = accumTools.putIfAbsent(idx, () => _ToolAccum(idx));
              if (tc['id'] is String && (tc['id'] as String).isNotEmpty) {
                slot.id = tc['id'] as String;
              }
              final fn = tc['function'];
              if (fn is Map) {
                if (fn['name'] is String && (fn['name'] as String).isNotEmpty) {
                  slot.name = fn['name'] as String;
                }
                if (fn['arguments'] is String) {
                  slot.argsBuf.write(fn['arguments'] as String);
                }
              }
            }
          }
        } catch (_) {}
      }

      final finalizedTools = <AiToolCall>[];
      final sortedKeys = accumTools.keys.toList()..sort();
      for (final key in sortedKeys) {
        final slot = accumTools[key]!;
        if (slot.name.isEmpty) continue;
        Map<String, dynamic> parsedArgs = {};
        final rawArgs = slot.argsBuf.toString().trim();
        if (rawArgs.isNotEmpty) {
          try {
            final decoded = jsonDecode(rawArgs);
            if (decoded is Map) parsedArgs = Map<String, dynamic>.from(decoded);
          } catch (_) {}
        }
        finalizedTools.add(
          AiToolCall(
            id: slot.id.isNotEmpty ? slot.id : 'call_$key',
            name: slot.name,
            arguments: parsedArgs,
          ),
        );
      }

      yield AiTurnDelta(toolCalls: finalizedTools, isDone: true);
    } catch (e) {
      yield AiTurnDelta(error: extractDioErrorMessage(e), isDone: true);
    }
  }

  @override
  Future<List<String>> listModels({
    required AiProviderConfig config,
    required String apiKey,
  }) async {
    final response = await _dio.get<dynamic>(
      '${_cleanBase(config)}/models',
      options: Options(headers: _headers(config, apiKey)),
    );
    final raw = response.data;
    List<dynamic>? items;
    if (raw is Map && raw['data'] is List) {
      items = raw['data'] as List;
    } else if (raw is Map && raw['models'] is List) {
      items = raw['models'] as List;
    }
    if (items == null) return presetForType(config.type).suggestedModels;

    final ids = items
        .whereType<Map>()
        .map((m) => (m['id'] ?? m['name'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toList()
      ..sort();
    return ids.isEmpty ? presetForType(config.type).suggestedModels : ids;
  }

  @override
  Future<String> testConnection({
    required AiProviderConfig config,
    required String apiKey,
  }) async {
    final models = await listModels(config: config, apiKey: apiKey);
    return 'Connected · Found ${models.length} models';
  }
}

class _ToolAccum {
  _ToolAccum(this.index);
  final int index;
  String id = '';
  String name = '';
  final StringBuffer argsBuf = StringBuffer();
}
