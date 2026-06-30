import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novel_agent_app/core/domain.dart';
import 'package:novel_agent_app/core/openai_chat_client.dart';

void main() {
  test('posts OpenAI-compatible chat completions request and parses assistant text', () async {
    Uri? capturedUrl;
    Map<String, dynamic>? capturedBody;

    final client = OpenAiChatClient(
      httpClient: MockClient((request) async {
        capturedUrl = request.url;
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        expect(request.headers['authorization'], 'Bearer test-key');
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'content': '黑塔门后传来齿轮声。'},
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final text = await client.complete(
      config: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'gpt-5.5',
      ),
      pack: const PromptPack(
        systemPrompt: '规则',
        messages: [ChatMessage(role: ChatRole.user, content: '开始')],
      ),
    );

    expect(capturedUrl.toString(), 'https://api.example.com/v1/chat/completions');
    expect(capturedBody?['model'], 'gpt-5.5');
    expect(capturedBody?['messages'], hasLength(2));
    expect(text, '黑塔门后传来齿轮声。');
  });

  test('includes reasoning effort when reasoning mode is enabled', () async {
    Map<String, dynamic>? capturedBody;

    final client = OpenAiChatClient(
      httpClient: MockClient((request) async {
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'content': '明白。'},
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    await client.complete(
      config: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'deepseek-reasoner',
        reasoningEnabled: true,
        reasoningEffort: 'high',
      ),
      pack: const PromptPack(
        systemPrompt: '规则',
        messages: [ChatMessage(role: ChatRole.user, content: '开始')],
      ),
    );

    expect(capturedBody?['reasoning_effort'], 'high');
  });

  test('builds OpenAI responses request bodies and parses responses usage', () async {
    Uri? capturedUrl;
    Map<String, dynamic>? capturedBody;

    final client = OpenAiChatClient(
      httpClient: MockClient((request) async {
        capturedUrl = request.url;
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'output': [
              {
                'type': 'message',
                'role': 'assistant',
                'content': [
                  {'type': 'output_text', 'text': '压缩后继续。'},
                ],
              },
            ],
            'usage': {
              'input_tokens': 19,
              'output_tokens': 7,
              'total_tokens': 26,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final result = await client.completeWithUsage(
      config: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'gpt-5.5',
        requestMode: ProviderRequestMode.responses,
      ),
      pack: const PromptPack(
        systemPrompt: '规则',
        messages: [ChatMessage(role: ChatRole.user, content: '开始')],
      ),
    );

    expect(capturedUrl.toString(), 'https://api.example.com/v1/responses');
    expect(capturedBody?['instructions'], '规则');
    expect(capturedBody?['input'], hasLength(1));
    expect(capturedBody?['messages'], isNull);
    expect(result.content, '压缩后继续。');
    expect(result.usage?.promptTokens, 19);
    expect(result.usage?.completionTokens, 7);
    expect(result.usage?.totalTokens, 26);
  });

  test('parses non-streaming reasoning content from assistant message', () async {
    final client = OpenAiChatClient(
      httpClient: MockClient((request) async {
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'reasoning_content': '先核对角色可见记忆，再生成回答。',
                  'content': '林鸦只知道黑塔线索。',
                },
              },
            ],
            'usage': {
              'prompt_tokens': 11,
              'completion_tokens': 7,
              'total_tokens': 18,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final result = await client.completeWithUsage(
      config: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'deepseek-reasoner',
        stream: false,
        reasoningEnabled: true,
      ),
      pack: const PromptPack(
        systemPrompt: '规则',
        messages: [ChatMessage(role: ChatRole.user, content: '开始')],
      ),
    );

    expect(result.content, '林鸦只知道黑塔线索。');
    expect(result.reasoningContent, '先核对角色可见记忆，再生成回答。');
    expect(result.usage?.totalTokens, 18);
  });

  test('parses assistant text from a wrapped responses payload', () async {
    final client = OpenAiChatClient(
      httpClient: MockClient((request) async {
        return http.Response(
          jsonEncode({
            'output': [
              {
                'type': 'message',
                'role': 'assistant',
                'content': [
                  {'type': 'output_text', 'text': '第一段。'},
                  {'type': 'output_text', 'text': '第二段。'},
                ],
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final result = await client.completeWithUsage(
      config: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'gpt-5.5',
        requestMode: ProviderRequestMode.responses,
      ),
      pack: const PromptPack(
        systemPrompt: '规则',
        messages: [ChatMessage(role: ChatRole.user, content: '开始')],
      ),
    );

    expect(result.content, '第一段。第二段。');
    expect(result.usage, isNull);
  });

  test('encodes image messages into multimodal chat request bodies', () async {
    Map<String, dynamic>? capturedBody;
    final tempFile = await File('${Directory.systemTemp.path}\\novel-agent-image-test.png').writeAsBytes([1, 2, 3, 4]);
    addTearDown(() async {
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
    });

    final client = OpenAiChatClient(
      httpClient: MockClient((request) async {
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'content': '看到了。'},
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    await client.complete(
      config: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'gpt-5.5',
      ),
      pack: PromptPack(
        systemPrompt: '规则',
        messages: [
          ChatMessage(role: ChatRole.user, content: '识别图片', imagePaths: [tempFile.path]),
        ],
      ),
    );

    final content = (capturedBody?['messages'] as List<dynamic>)[1]['content'] as List<dynamic>;
    expect(content.first['type'], 'text');
    expect(content.last['type'], 'image_url');
    expect((content.last['image_url'] as Map<String, dynamic>)['url'], startsWith('data:image/png;base64,'));
  });

  test('rejects image messages when the selected provider has no vision support', () async {
    final tempFile = await File('${Directory.systemTemp.path}\\novel-agent-image-no-vision.png').writeAsBytes([1, 2, 3, 4]);
    addTearDown(() async {
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
    });

    final client = OpenAiChatClient(
      httpClient: MockClient((request) async {
        fail('image request should not be sent to a text-only provider');
      }),
    );

    expect(
      () => client.complete(
        config: const ProviderConfig(
          baseUrl: ProviderConfig.deepseekBaseUrl,
          apiKey: 'test-key',
          model: ProviderConfig.deepseekModel,
          supportsVision: false,
        ),
        pack: PromptPack(
          systemPrompt: '规则',
          messages: [
            ChatMessage(role: ChatRole.user, content: '识别图片', imagePaths: [tempFile.path]),
          ],
        ),
      ),
      throwsA(isA<OpenAiChatException>()),
    );
  });
}
