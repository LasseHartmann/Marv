import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../models/ai_models.dart';

abstract class AiProviderAdapter {
  Stream<AiTurnDelta> streamTurn({
    required AiProviderConfig config,
    required String apiKey,
    required String model,
    required String systemPrompt,
    required List<AiWireMessage> messages,
    required List<AiToolDeclaration> tools,
    CancelToken? cancelToken,
  });

  Future<List<String>> listModels({
    required AiProviderConfig config,
    required String apiKey,
  });

  Future<String> testConnection({
    required AiProviderConfig config,
    required String apiKey,
  });
}

/// Converts a raw byte stream from Dio `ResponseType.stream` into SSE data payloads.
Stream<String> parseSseDataStream(Stream<Uint8List> byteStream) async* {
  final buffer = StringBuffer();
  await for (final chunk in byteStream) {
    buffer.write(utf8.decode(chunk, allowMalformed: true));
    final content = buffer.toString();
    final lines = content.split('\n');
    buffer.clear();
    // Keep the last incomplete line in buffer
    buffer.write(lines.removeLast());

    for (var line in lines) {
      line = line.replaceAll('\r', '');
      if (line.startsWith('data:')) {
        final payload = line.substring(5).trim();
        if (payload.isNotEmpty) {
          yield payload;
        }
      }
    }
  }
  final tail = buffer.toString().replaceAll('\r', '').trim();
  if (tail.startsWith('data:')) {
    final payload = tail.substring(5).trim();
    if (payload.isNotEmpty) yield payload;
  }
}

String extractDioErrorMessage(Object error) {
  if (error is DioException) {
    if (CancelToken.isCancel(error)) return 'Stopped by user';
    final status = error.response?.statusCode;
    final data = error.response?.data;
    if (data is Map) {
      final errObj = data['error'];
      if (errObj is Map && errObj['message'] != null) {
        return 'HTTP ${status ?? ''}: ${errObj['message']}'.trim();
      }
      if (data['message'] != null) {
        return 'HTTP ${status ?? ''}: ${data['message']}'.trim();
      }
    } else if (data is String && data.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map && decoded['error'] is Map) {
          final msg = decoded['error']['message'];
          if (msg != null) return 'HTTP ${status ?? ''}: $msg'.trim();
        }
      } catch (_) {}
      final snippet = data.trim();
      return 'HTTP ${status ?? ''}: ${snippet.length > 220 ? snippet.substring(0, 220) : snippet}';
    }
    return error.message ?? 'Network request failed (HTTP ${status ?? 'unknown'})';
  }
  return error.toString();
}
