import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../models/ai_models.dart';
import 'ai_provider_adapter.dart';

/// Native Google Gemini REST/SSE adapter (generativelanguage.googleapis.com/v1beta).
/// Supports native multimodal JPEG vision, function calling (including Gemini
/// 2.5/3 thoughtSignature preservation), streaming text, and live /models listing.
class GeminiProviderAdapter implements AiProviderAdapter {
  GeminiProviderAdapter({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 120),
              ),
            );

  final Dio _dio;
  static const _uuid = Uuid();

  String _cleanBase(AiProviderConfig config) {
    final b = config.baseUrl.trim();
    final effective =
        b.isEmpty ? 'https://generativelanguage.googleapis.com/v1beta' : b;
    return effective.endsWith('/')
        ? effective.substring(0, effective.length - 1)
        : effective;
  }

  Map<String, dynamic> buildRequestBody({
    required String systemPrompt,
    required List<AiWireMessage> messages,
    required List<AiToolDeclaration> tools,
  }) {
    final contents = <Map<String, dynamic>>[];

    for (final msg in messages) {
      if (msg.role == 'user') {
        final parts = <Map<String, dynamic>>[];
        if (msg.text.isNotEmpty) parts.add({'text': msg.text});
        if (msg.imageBytes != null && msg.imageBytes!.isNotEmpty) {
          parts.add({
            'inlineData': {
              'mimeType': msg.imageMimeType,
              'data': base64Encode(msg.imageBytes!),
            },
          });
        }
        if (parts.isNotEmpty) {
          contents.add({'role': 'user', 'parts': parts});
        }
      } else if (msg.role == 'assistant') {
        final parts = <Map<String, dynamic>>[];
        if (msg.text.isNotEmpty) parts.add({'text': msg.text});
        for (final tc in msg.toolCalls) {
          final part = <String, dynamic>{
            'functionCall': {
              'name': tc.name,
              'args': tc.arguments,
            },
          };
          final sig = tc.providerMeta?['thoughtSignature'];
          if (sig != null) {
            part['thoughtSignature'] = sig;
          }
          parts.add(part);
        }
        if (parts.isNotEmpty) {
          contents.add({'role': 'model', 'parts': parts});
        }
      } else if (msg.role == 'tool') {
        final parts = <Map<String, dynamic>>[];
        final extraImages = <Uint8List>[];
        for (final res in msg.toolResults) {
          parts.add({
            'functionResponse': {
              'name': res.name,
              'response': {
                'result': res.outputText,
                'isError': res.isError,
              },
            },
          });
          if (res.imageBytes != null && res.imageBytes!.isNotEmpty) {
            extraImages.add(res.imageBytes!);
          }
        }
        // Attach visual viewport screenshots directly alongside function responses
        for (final img in extraImages) {
          parts.add({
            'inlineData': {
              'mimeType': 'image/jpeg',
              'data': base64Encode(img),
            },
          });
        }
        if (parts.isNotEmpty) {
          contents.add({'role': 'user', 'parts': parts});
        }
      }
    }

    final body = <String, dynamic>{
      'contents': contents,
      if (systemPrompt.trim().isNotEmpty)
        'systemInstruction': {
          'parts': [
            {'text': systemPrompt},
          ],
        },
      'generationConfig': {
        'temperature': 0.4,
      },
    };

    if (tools.isNotEmpty) {
      body['tools'] = [
        {
          'functionDeclarations': tools
              .map(
                (t) => {
                  'name': t.name,
                  'description': t.description,
                  'parameters': _sanitizeSchemaForGemini(t.parameters),
                },
              )
              .toList(),
        },
      ];
    }

    return body;
  }

  Map<String, dynamic> _sanitizeSchemaForGemini(Map<String, dynamic> schema) {
    final copy = Map<String, dynamic>.from(schema);
    copy.remove('additionalProperties');
    if (copy['properties'] is Map) {
      final props = <String, dynamic>{};
      (copy['properties'] as Map).forEach((k, v) {
        if (v is Map<String, dynamic>) {
          props[k.toString()] = _sanitizeSchemaForGemini(v);
        } else {
          props[k.toString()] = v;
        }
      });
      copy['properties'] = props;
    }
    return copy;
  }

  /// Parses a single Gemini SSE JSON object into an [AiTurnDelta].
  static AiTurnDelta parseSseChunk(String data) {
    final decoded = jsonDecode(data);
    if (decoded is! Map<String, dynamic>) return const AiTurnDelta();
    if (decoded['error'] is Map) {
      return AiTurnDelta(
        error: decoded['error']['message']?.toString() ?? 'Gemini API error',
        isDone: true,
      );
    }

    final candidates = decoded['candidates'];
    if (candidates is! List || candidates.isEmpty) return const AiTurnDelta();
    final first = candidates.first;
    if (first is! Map) return const AiTurnDelta();
    final content = first['content'];
    if (content is! Map) return const AiTurnDelta();
    final parts = content['parts'];
    if (parts is! List) return const AiTurnDelta();

    final textBuf = StringBuffer();
    final toolCalls = <AiToolCall>[];

    for (final part in parts) {
      if (part is! Map) continue;
      if (part['text'] is String && part['thought'] != true) {
        textBuf.write(part['text'] as String);
      }
      if (part['functionCall'] is Map) {
        final fc = part['functionCall'] as Map;
        final name = fc['name']?.toString() ?? '';
        final args = fc['args'] is Map
            ? Map<String, dynamic>.from(fc['args'] as Map)
            : <String, dynamic>{};
        final meta = part['thoughtSignature'] != null
            ? {'thoughtSignature': part['thoughtSignature']}
            : null;
        if (name.isNotEmpty) {
          toolCalls.add(
            AiToolCall(
              id: 'gem_${_uuid.v4().substring(0, 8)}',
              name: name,
              arguments: args,
              providerMeta: meta,
            ),
          );
        }
      }
    }

    return AiTurnDelta(
      textDelta: textBuf.toString(),
      toolCalls: toolCalls,
    );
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
    final cleanModel =
        model.startsWith('models/') ? model.substring(7) : model.trim();
    final url =
        '${_cleanBase(config)}/models/$cleanModel:streamGenerateContent?alt=sse';
    final body = buildRequestBody(
      systemPrompt: systemPrompt,
      messages: messages,
      tools: tools,
    );

    try {
      final response = await _dio.post<ResponseBody>(
        url,
        data: body,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': apiKey,
          },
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
          final delta = parseSseChunk(data);
          if (delta.textDelta.isNotEmpty ||
              delta.toolCalls.isNotEmpty ||
              delta.error != null) {
            yield delta;
          }
          if (delta.error != null) return;
        } catch (_) {}
      }
      yield const AiTurnDelta(isDone: true);
    } catch (e) {
      yield AiTurnDelta(error: extractDioErrorMessage(e), isDone: true);
    }
  }

  @override
  Future<List<String>> listModels({
    required AiProviderConfig config,
    required String apiKey,
  }) async {
    final url = '${_cleanBase(config)}/models?pageSize=100';
    final response = await _dio.get<Map<String, dynamic>>(
      url,
      options: Options(headers: {'x-goog-api-key': apiKey}),
    );
    final list = response.data?['models'];
    if (list is! List) return const [];

    final models = <String>[];
    for (final item in list) {
      if (item is! Map) continue;
      final methods = item['supportedGenerationMethods'];
      final supportsGen =
          methods is List && methods.contains('generateContent');
      if (!supportsGen) continue;
      var name = item['name']?.toString() ?? '';
      if (name.startsWith('models/')) name = name.substring(7);
      if (name.contains('gemini') && !name.contains('embedding')) {
        models.add(name);
      }
    }
    int rank(String m) {
      if (m.contains('helium')) return 0;
      if (m.startsWith('gemini-4')) return 1;
      if (m.startsWith('gemini-3')) return 2;
      return 3;
    }

    models.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : b.compareTo(a);
    });
    return models;
  }

  @override
  Future<String> testConnection({
    required AiProviderConfig config,
    required String apiKey,
  }) async {
    final models = await listModels(config: config, apiKey: apiKey);
    if (models.isEmpty) {
      throw Exception('Key accepted, but no Gemini generation models returned.');
    }
    return 'Connected · Found ${models.length} Gemini models';
  }
}
