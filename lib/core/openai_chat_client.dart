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
      throw const OpenAiChatException('缺少当前模型 API Key，请在设置页填写。');
    }

    final response = await _httpClient
        .post(
          _requestUri(config),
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
    final content = _assistantTextFromJson(config.requestMode, json);
    if (content.trim().isEmpty) {
      throw const OpenAiChatException('模型响应没有 assistant 文本。');
    }
    return ChatCompletionResult(
      content: content.trim(),
      reasoningContent: _assistantReasoningFromJson(config.requestMode, json),
      usage: _usageFromJson(json['usage']),
    );
  }

  Stream<ChatStreamEvent> completeStream({
    required ProviderConfig config,
    required PromptPack pack,
  }) async* {
    if (!config.hasApiKey) {
      throw const OpenAiChatException('缺少当前模型 API Key，请在设置页填写。');
    }

    final request = http.Request('POST', _requestUri(config))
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
    if (config.requestMode == ProviderRequestMode.responses) {
      return {
        'model': config.model,
        'instructions': pack.systemPrompt,
        'input': pack.messages.map(
          (message) => {
            'role': message.role.wireName,
            'content': _responseMessageContent(message),
          },
        ).toList(),
        'max_output_tokens': config.maxTokens,
        'temperature': config.temperature,
        'top_p': config.topP,
        'stream': stream,
        if (config.reasoningEnabled && config.reasoningEffort.trim().isNotEmpty)
          'reasoning': {'effort': config.reasoningEffort.trim()},
      };
    }
    return {
      'model': config.model,
      'temperature': config.temperature,
      'top_p': config.topP,
      'max_tokens': config.maxTokens,
      'stream': stream,
      if (config.reasoningEnabled && config.reasoningEffort.trim().isNotEmpty)
        'reasoning_effort': config.reasoningEffort.trim(),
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

  Object _responseMessageContent(ChatMessage message) {
    if (message.imagePaths.isEmpty) {
      return [
        {'type': 'input_text', 'text': message.content},
      ];
    }
    return [
      {
        'type': 'input_text',
        'text': message.content.trim().isEmpty
            ? '请识别并结合这张图片继续对话。'
            : message.content,
      },
      for (final path in message.imagePaths)
        {
          'type': 'input_image',
          'image_url': _imageDataUrl(path),
        },
    ];
  }

  String _imageDataUrl(String path) {
    final file = File(path);
    if (!file.existsSync()) {
      throw OpenAiChatException('图片文件不存在或已被清理：$path');
    }
    final bytes = file.readAsBytesSync();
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
    final eventType = json['type'] as String? ?? '';
    final choices = json['choices'] as List<dynamic>? ?? const [];
    var delta = '';
    var reasoningDelta = '';
    if (choices.isNotEmpty) {
      final deltaJson = choices.first['delta'] as Map<String, dynamic>?;
      final content = deltaJson?['content'];
      if (content is String) {
        delta = content;
      }
      reasoningDelta = _firstString(deltaJson, const [
        'reasoning_content',
        'reasoning',
        'thinking',
      ]);
    }
    if (delta.isEmpty && reasoningDelta.isEmpty) {
      final extracted = _assistantDeltaFromResponseEvent(json);
      delta = extracted.$1;
      reasoningDelta = extracted.$2;
    }
    if (eventType == 'response.completed' && usage == null) {
      return const ChatStreamEvent(isDone: true);
    }
    return ChatStreamEvent(
      delta: delta,
      reasoningDelta: reasoningDelta,
      usage: usage,
      isDone: eventType == 'response.completed',
    );
  }

  String _firstString(Map<String, dynamic>? json, List<String> keys) {
    if (json == null) {
      return '';
    }
    for (final key in keys) {
      final value = json[key];
      if (value is String && value.isNotEmpty) {
        return value;
      }
    }
    return '';
  }

  ChatUsage? _usageFromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }
    if (value.containsKey('input_tokens') || value.containsKey('output_tokens')) {
      return ChatUsage(
        promptTokens: value['input_tokens'] as int? ?? 0,
        completionTokens: value['output_tokens'] as int? ?? 0,
        totalTokens: value['total_tokens'] as int? ?? 0,
      );
    }
    return ChatUsage(
      promptTokens: value['prompt_tokens'] as int? ?? 0,
      completionTokens: value['completion_tokens'] as int? ?? 0,
      totalTokens: value['total_tokens'] as int? ?? 0,
    );
  }

  Uri _requestUri(ProviderConfig config) {
    return config.requestMode == ProviderRequestMode.responses
        ? _endpointUri(config.baseUrl, 'responses')
        : _endpointUri(config.baseUrl, 'chat/completions');
  }

  Uri _endpointUri(String baseUrl, String endpoint) {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.endsWith('/chat/completions')) {
      return Uri.parse(
        '${trimmed.substring(0, trimmed.length - '/chat/completions'.length)}/$endpoint',
      );
    }
    if (trimmed.endsWith('/v1')) {
      return Uri.parse('$trimmed/$endpoint');
    }
    return Uri.parse('$trimmed/v1/$endpoint');
  }

  String _assistantTextFromJson(
    ProviderRequestMode mode,
    Map<String, dynamic> json,
  ) {
    if (mode == ProviderRequestMode.responses) {
      return _responseOutputText(json);
    }
    final choices = json['choices'] as List<dynamic>? ?? const [];
    if (choices.isEmpty) {
      return '';
    }
    final message = choices.first['message'] as Map<String, dynamic>?;
    final content = message?['content'];
    return content is String ? content : '';
  }

  String _assistantReasoningFromJson(
    ProviderRequestMode mode,
    Map<String, dynamic> json,
  ) {
    if (mode == ProviderRequestMode.responses) {
      return _responseReasoningText(json);
    }
    final choices = json['choices'] as List<dynamic>? ?? const [];
    if (choices.isEmpty) {
      return '';
    }
    final message = choices.first['message'] as Map<String, dynamic>?;
    return _firstString(message, const [
      'reasoning_content',
      'reasoning',
      'thinking',
    ]);
  }

  String _responseOutputText(Map<String, dynamic> json) {
    final outputText = json['output_text'];
    if (outputText is String && outputText.trim().isNotEmpty) {
      return outputText.trim();
    }
    final output = json['output'];
    if (output is List) {
      final buffer = StringBuffer();
      for (final item in output) {
        if (item is! Map) continue;
        final content = item['content'];
        if (content is List) {
          for (final part in content) {
            if (part is! Map) continue;
            final type = part['type'] as String? ?? '';
            if (type == 'output_text' || type == 'text') {
              final text = part['text'];
              if (text is String) {
                buffer.write(text);
              }
            }
          }
        }
        final text = item['text'];
        if (text is String) {
          buffer.write(text);
        }
        final message = item['message'];
        if (message is Map) {
          final messageContent = message['content'];
          if (messageContent is String) {
            buffer.write(messageContent);
          } else if (messageContent is List) {
            for (final part in messageContent) {
              if (part is Map &&
                  (part['type'] == 'output_text' || part['type'] == 'text')) {
                final textPart = part['text'];
                if (textPart is String) {
                  buffer.write(textPart);
                }
              }
            }
          }
        }
      }
      return buffer.toString();
    }
    return '';
  }

  String _responseReasoningText(Map<String, dynamic> json) {
    final reasoning = json['reasoning'];
    if (reasoning is String && reasoning.trim().isNotEmpty) {
      return reasoning.trim();
    }
    final output = json['output'];
    if (output is List) {
      final buffer = StringBuffer();
      for (final item in output) {
        if (item is! Map) continue;
        final parts = item['content'];
        if (parts is! List) continue;
        for (final part in parts) {
          if (part is! Map) continue;
          final type = part['type'] as String? ?? '';
          if (type.contains('reasoning')) {
            final text = part['text'] ?? part['delta'] ?? part['reasoning'];
            if (text is String) {
              buffer.write(text);
            }
          }
        }
      }
      return buffer.toString();
    }
    return '';
  }

  (String, String) _assistantDeltaFromResponseEvent(Map<String, dynamic> json) {
    final type = json['type'] as String? ?? '';
    final delta = _stringFromAny([
      json['delta'],
      json['text'],
      json['output_text'],
      json['content'],
    ]);
    if (delta.isNotEmpty) {
      return (delta, '');
    }
    if (type.contains('output_text')) {
      final text = _stringFromAny([json['delta'], json['text']]);
      return (text, '');
    }
    if (type.contains('reasoning')) {
      final text = _stringFromAny([json['delta'], json['text'], json['reasoning']]);
      return ('', text);
    }
    final output = json['output'];
    if (output is List) {
      final buffer = StringBuffer();
      for (final item in output) {
        if (item is! Map) continue;
        final content = item['content'];
        if (content is List) {
          for (final part in content) {
            if (part is! Map) continue;
            final partType = part['type'] as String? ?? '';
            final text = _stringFromAny([part['delta'], part['text']]);
            if (partType.contains('reasoning')) {
              if (text.isNotEmpty) {
                return ('', text);
              }
            } else if (partType.contains('output_text') || partType == 'text') {
              if (text.isNotEmpty) {
                buffer.write(text);
              }
            }
          }
        }
      }
      return (buffer.toString(), '');
    }
    return ('', '');
  }

  String _stringFromAny(List<Object?> values) {
    for (final value in values) {
      if (value is String && value.trim().isNotEmpty) {
        return value;
      }
    }
    return '';
  }
}

class OpenAiChatException implements Exception {
  const OpenAiChatException(this.message);

  final String message;

  @override
  String toString() => message;
}
