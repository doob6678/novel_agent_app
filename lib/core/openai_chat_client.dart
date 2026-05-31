import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'domain.dart';

class OpenAiChatClient {
  OpenAiChatClient({http.Client? httpClient})
    : _httpClient = httpClient ?? http.Client();

  static const _requestTimeout = Duration(seconds: 120);
  static const _streamIdleTimeout = Duration(seconds: 60);

  final http.Client _httpClient;

  Future<String> complete({
    required ProviderConfig config,
    required PromptPack pack,
  }) async {
    final result = await completeWithUsage(config: config, pack: pack);
    return result.content;
  }

  Future<ChatCompletionResult> completeWithUsage({
    required ProviderConfig config,
    required PromptPack pack,
  }) async {
    if (!config.hasApiKey) {
      throw const OpenAiChatException('缺少 OPENAI_API_KEY，请在设置页填写或构建 APK 时注入。');
    }

    final response = await _httpClient
        .post(
          _chatCompletionsUri(config.baseUrl),
          headers: {
            'content-type': 'application/json',
            'authorization': 'Bearer ${config.apiKey}',
          },
          body: jsonEncode(
            _requestBody(config: config, pack: pack, stream: false),
          ),
        )
        .timeout(_requestTimeout);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw OpenAiChatException(
        '模型请求失败：HTTP ${response.statusCode} ${response.body}',
      );
    }

    final json =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final choices = json['choices'] as List<dynamic>? ?? const [];
    if (choices.isEmpty) {
      throw const OpenAiChatException('模型响应没有 choices。');
    }
    final message = choices.first['message'] as Map<String, dynamic>?;
    final content = message?['content'];
    if (content is String && content.trim().isNotEmpty) {
      return ChatCompletionResult(
        content: content.trim(),
        usage: _usageFromJson(json['usage']),
      );
    }
    throw const OpenAiChatException('模型响应没有 assistant 文本。');
  }

  Stream<ChatStreamEvent> completeStream({
    required ProviderConfig config,
    required PromptPack pack,
  }) async* {
    if (!config.hasApiKey) {
      throw const OpenAiChatException('缺少 OPENAI_API_KEY，请在设置页填写或构建 APK 时注入。');
    }

    final request = http.Request('POST', _chatCompletionsUri(config.baseUrl))
      ..headers.addAll({
        'content-type': 'application/json',
        'authorization': 'Bearer ${config.apiKey}',
      })
      ..body = jsonEncode(
        _requestBody(config: config, pack: pack, stream: true),
      );

    final response = await _httpClient.send(request).timeout(_requestTimeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = await response.stream.bytesToString();
      throw OpenAiChatException('模型请求失败：HTTP ${response.statusCode} $body');
    }

    var buffer = '';
    await for (final chunk
        in response.stream
            .transform(utf8.decoder)
            .timeout(_streamIdleTimeout)) {
      buffer += chunk;
      while (buffer.contains('\n\n')) {
        final splitIndex = buffer.indexOf('\n\n');
        final frame = buffer.substring(0, splitIndex);
        buffer = buffer.substring(splitIndex + 2);
        final event = _eventFromSseFrame(frame);
        if (event != null) {
          yield event;
        }
      }
    }
  }

  Map<String, dynamic> _requestBody({
    required ProviderConfig config,
    required PromptPack pack,
    required bool stream,
  }) {
    if (!config.supportsVision &&
        pack.messages.any((message) => message.imagePaths.isNotEmpty)) {
      throw const OpenAiChatException('当前模型配置不支持图片识别，请切换到支持视觉的模型或关闭图片。');
    }
    return {
      'model': config.model,
      'temperature': config.temperature,
      'top_p': config.topP,
      'max_tokens': config.maxTokens,
      'stream': stream,
      if (stream) 'stream_options': {'include_usage': true},
      'messages': [
        {'role': 'system', 'content': pack.systemPrompt},
        ...pack.messages.map(
          (message) => {
            'role': message.role.wireName,
            'content': _messageContent(message),
          },
        ),
      ],
    };
  }

  Object _messageContent(ChatMessage message) {
    if (message.imagePaths.isEmpty) {
      return message.content;
    }
    return [
      {
        'type': 'text',
        'text': message.content.trim().isEmpty
            ? '请识别并结合这张图片继续对话。'
            : message.content,
      },
      for (final path in message.imagePaths)
        {
          'type': 'image_url',
          'image_url': {'url': _imageDataUrl(path)},
        },
    ];
  }

  String _imageDataUrl(String path) {
    final bytes = File(path).readAsBytesSync();
    final lower = path.toLowerCase();
    final mimeType = lower.endsWith('.png')
        ? 'image/png'
        : lower.endsWith('.webp')
        ? 'image/webp'
        : 'image/jpeg';
    return 'data:$mimeType;base64,${base64Encode(bytes)}';
  }

  ChatStreamEvent? _eventFromSseFrame(String frame) {
    final dataLines = frame
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.startsWith('data:'))
        .map((line) => line.substring(5).trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (dataLines.isEmpty) {
      return null;
    }
    final data = dataLines.join('\n');
    if (data == '[DONE]') {
      return const ChatStreamEvent(isDone: true);
    }
    final json = jsonDecode(data) as Map<String, dynamic>;
    final usage = _usageFromJson(json['usage']);
    final choices = json['choices'] as List<dynamic>? ?? const [];
    var delta = '';
    if (choices.isNotEmpty) {
      final deltaJson = choices.first['delta'] as Map<String, dynamic>?;
      final content = deltaJson?['content'];
      if (content is String) {
        delta = content;
      }
    }
    return ChatStreamEvent(delta: delta, usage: usage);
  }

  ChatUsage? _usageFromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }
    return ChatUsage(
      promptTokens: value['prompt_tokens'] as int? ?? 0,
      completionTokens: value['completion_tokens'] as int? ?? 0,
      totalTokens: value['total_tokens'] as int? ?? 0,
    );
  }

  Uri _chatCompletionsUri(String baseUrl) {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.endsWith('/chat/completions')) {
      return Uri.parse(trimmed);
    }
    if (trimmed.endsWith('/v1')) {
      return Uri.parse('$trimmed/chat/completions');
    }
    return Uri.parse('$trimmed/v1/chat/completions');
  }
}

class OpenAiChatException implements Exception {
  const OpenAiChatException(this.message);

  final String message;

  @override
  String toString() => message;
}
