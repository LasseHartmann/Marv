import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../models/ai_models.dart';
import 'ai_provider_adapter.dart';

/// Native Anthropic Claude Messages API adapter with SSE streaming,
/// native image blocks inside tool results, and tool_use orchestration.
class AnthropicProviderAdapter implements AiProviderAdapter {
  AnthropicProviderAdapter({Dio? dio})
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
    final effective = b.isEmpty ? 'https://api.anthropic.com/v1' : b;
    return effective.endsWith('/')
        ? effective.substring(0, effective.length - 1)
        : effective;
  }

  Map<String, dynamic> buildRequestBody({
    required String model,
    required String systemPrompt,
    required List<AiWireMessage> messages,
    required List<AiToolDeclaration> tools,
  }) {
    final wireMessages = <Map<String, dynamic>>[];

    for (final msg in messages) {
      if (msg.role == 'user') {
        final content = <Map<String, dynamic>>[];
        if (msg.imageBytes != null && msg.imageBytes!.isNotEmpty) {
          content.add({
            'type': 'image',
            'source': {
              'type': 'base64',
              'media_type': msg.imageMimeType,
              'data': base64Encode(msg.imageBytes!),
            },
          });
        }
        if (msg.text.isNotEmpty) {
          content.add({'type': 'text', 'text': msg.text});
        }
        if (content.isNotEmpty) {
          wireMessages.add({'role': 'user', 'content': content});
        }
      } else if (msg.role == 'assistant') {
        final content = <Map<String, dynamic>>[];
        if (msg.text.isNotEmpty) {
          content.add({'type': 'text', 'text': msg.text});
        }
        for (final tc in msg.toolCalls) {
          content.add({
            'type': 'tool_use',
            'id': tc.id,
            'name': tc.name,
            'input': tc.arguments,
          });
        }
        if (content.isNotEmpty) {
          wireMessages.add({'role': 'assistant', 'content': content});
        }
      } else if (msg.role == 'tool') {
        final content = <Map<String, dynamic>>[];
        for (final res in msg.toolResults) {
          final inner = <Map<String, dynamic>>[
            {'type': 'text', 'text': res.outputText},
            if (res.imageBytes != null && res.imageBytes!.isNotEmpty)
              {
                'type': 'image',
                'source': {
                  'type': 'base64',
                  'media_type': res.imageMimeType,
                  'data': base64Encode(res.imageBytes!),
                },
              },
          ];
          content.add({
            'type': 'tool_result',
            'tool_use_id': res.toolCallId,
            'is_error': res.isError,
            'content': inner,
          });
        }
        if (content.isNotEmpty) {
          wireMessages.add({'role': 'user', 'content': content});
        }
      }
    }

    return {
      'model': model,
      'max_tokens': 4096,
      'stream': true,
      if (systemPrompt.trim().isNotEmpty) 'system': systemPrompt,
      'messages': wireMessages,
      if (tools.isNotEmpty)
        'tools': tools
            .map(
              (t) => {
                'name': t.name,
                'description': t.description,
                'input_schema': t.parameters,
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
    final url = '${_cleanBase(config)}/messages';
    final body = buildRequestBody(
      model: model,
      systemPrompt: systemPrompt,
      messages: messages,
      tools: tools,
    );

    final pendingTools = <int, ({String id, String name, StringBuffer jsonBuf})>{};
    final completedTools = <AiToolCall>[];

    try {
      final response = await _dio.post<ResponseBody>(
        url,
        data: body,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': apiKey,
            'anthropic-version': '2023-06-01',
          },
        ),
      );

      final stream = response.data?.stream;
      if (stream == null) {
        yield const AiTurnDelta(isDone: true);
        return;
      }

      await for (final data in parseSseDataStream(stream)) {
        try {
          final event = jsonDecode(data);
          if (event is! Map<String, dynamic>) continue;
          final type = event['type']?.toString() ?? '';

          if (type == 'error') {
            final msg = event['error']?['message']?.toString() ??
                'Anthropic stream error';
            yield AiTurnDelta(error: msg, isDone: true);
            return;
          }

          if (type == 'content_block_start') {
            final index = (event['index'] as num? ?? 0).toInt();
            final block = event['content_block'];
            if (block is Map && block['type'] == 'tool_use') {
              pendingTools[index] = (
                id: block['id']?.toString() ?? 'claude_$index',
                name: block['name']?.toString() ?? '',
                jsonBuf: StringBuffer(),
              );
            }
          } else if (type == 'content_block_delta') {
            final index = (event['index'] as num? ?? 0).toInt();
            final delta = event['delta'];
            if (delta is Map) {
              if (delta['type'] == 'text_delta' && delta['text'] is String) {
                yield AiTurnDelta(textDelta: delta['text'] as String);
              } else if (delta['type'] == 'input_json_delta' &&
                  delta['partial_json'] is String) {
                pendingTools[index]?.jsonBuf.write(delta['partial_json']);
              }
            }
          } else if (type == 'content_block_stop') {
            final index = (event['index'] as num? ?? 0).toInt();
            final entry = pendingTools.remove(index);
            if (entry != null && entry.name.isNotEmpty) {
              Map<String, dynamic> args = {};
              final rawJson = entry.jsonBuf.toString().trim();
              if (rawJson.isNotEmpty) {
                try {
                  final parsed = jsonDecode(rawJson);
                  if (parsed is Map) args = Map<String, dynamic>.from(parsed);
                } catch (_) {}
              }
              completedTools.add(
                AiToolCall(id: entry.id, name: entry.name, arguments: args),
              );
            }
          }
        } catch (_) {}
      }

      yield AiTurnDelta(toolCalls: completedTools, isDone: true);
    } catch (e) {
      yield AiTurnDelta(error: extractDioErrorMessage(e), isDone: true);
    }
  }

  @override
  Future<List<String>> listModels({
    required AiProviderConfig config,
    required String apiKey,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '${_cleanBase(config)}/models',
        options: Options(
          headers: {
            'x-api-key': apiKey,
            'anthropic-version': '2023-06-01',
          },
        ),
      );
      final data = response.data?['data'];
      if (data is List) {
        return data
            .whereType<Map>()
            .map((e) => e['id']?.toString() ?? '')
            .where((id) => id.isNotEmpty)
            .toList();
      }
    } catch (_) {
      return presetForType(AiProviderType.anthropic).suggestedModels;
    }
    return presetForType(AiProviderType.anthropic).suggestedModels;
  }

  @override
  Future<String> testConnection({
    required AiProviderConfig config,
    required String apiKey,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '${_cleanBase(config)}/models',
      options: Options(
        headers: {
          'x-api-key': apiKey,
          'anthropic-version': '2023-06-01',
        },
      ),
    );
    final count = (response.data?['data'] as List?)?.length ?? 0;
    return 'Connected · Found $count Claude models';
  }
}
