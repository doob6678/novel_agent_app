import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novel_agent_app/core/domain.dart';
import 'package:novel_agent_app/core/openai_chat_client.dart';

void main() {
  test('streams delta text and usage from OpenAI-compatible SSE chunks', () async {
    final client = OpenAiChatClient(
      httpClient: MockClient.streaming((request, bodyStream) async {
        final body = jsonDecode(await bodyStream.bytesToString()) as Map<String, dynamic>;
        expect(body['stream'], true);
        expect(body['stream_options'], {'include_usage': true});
        final stream = Stream<List<int>>.fromIterable([
          utf8.encode(
            'data: {"choices":[{"delta":{"reasoning_content":"先检查设定。"}}]}\n\n',
          ),
          utf8.encode('data: {"choices":[{"delta":{"content":"黑塔"}}]}\n\n'),
          utf8.encode('data: {"choices":[{"delta":{"content":"开启。"}}]}\n\n'),
          utf8.encode('data: {"choices":[],"usage":{"prompt_tokens":12,"completion_tokens":3,"total_tokens":15}}\n\n'),
          utf8.encode('data: [DONE]\n\n'),
        ]);
        return http.StreamedResponse(stream, 200);
      }),
    );

    final events = await client
        .completeStream(
          config: const ProviderConfig(
            baseUrl: 'https://api.example.com/v1',
            apiKey: 'test-key',
            model: 'gpt-5.5',
            stream: true,
          ),
          pack: const PromptPack(
            systemPrompt: '规则',
            messages: [ChatMessage(role: ChatRole.user, content: '继续')],
          ),
        )
        .toList();

    expect(events.where((event) => event.delta.isNotEmpty).map((event) => event.delta).join(), '黑塔开启。');
    expect(
      events
          .where((event) => event.reasoningDelta.isNotEmpty)
          .map((event) => event.reasoningDelta)
          .join(),
      '先检查设定。',
    );
    expect(events.where((event) => event.usage != null).single.usage?.totalTokens, 15);
    expect(events.last.isDone, true);
  });
}
