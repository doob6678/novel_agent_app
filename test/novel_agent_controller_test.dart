import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novel_agent_app/core/domain.dart';
import 'package:novel_agent_app/core/memory_extractor.dart';
import 'package:novel_agent_app/core/novel_agent_controller.dart';
import 'package:novel_agent_app/core/openai_chat_client.dart';
import 'package:novel_agent_app/core/prompt_compiler.dart';
import 'fake_repository.dart';

void main() {
  test('sendMessage extracts memory, calls model, and persists assistant reply', () async {
    final repository = FakeNovelAgentRepository();
    final controller = NovelAgentController(
      repository: repository,
      client: OpenAiChatClient(
        httpClient: MockClient((request) async {
          return http.Response(
            '{"choices":[{"message":{"content":"主角推开门，走廊里响起齿轮声。"}}]}',
            200,
            headers: const {'content-type': 'application/json'},
          );
        }),
      ),
      promptCompiler: const PromptCompiler(recentMessageLimit: 8),
      memoryExtractor: MemoryExtractor(),
      initialConfig: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'gpt-5.5',
      ),
    );

    await controller.load();

    await controller.sendMessage('设定：这个世界没有复活术。');

    expect(controller.messages, hasLength(2));
    expect(repository.memories, hasLength(1));
    expect(repository.memories.single.text, contains('没有复活术'));
    expect(controller.messages.last.role, ChatRole.assistant);
  });

  test('editing an earlier user message can rewind and regenerate from that point', () async {
    final repository = FakeNovelAgentRepository();
    var call = 0;
    final controller = NovelAgentController(
      repository: repository,
      client: OpenAiChatClient(
        httpClient: MockClient((request) async {
          call++;
          return http.Response(
            '{"choices":[{"message":{"content":"回复 $call"}}]}',
            200,
            headers: const {'content-type': 'application/json'},
          );
        }),
      ),
      promptCompiler: const PromptCompiler(recentMessageLimit: 8),
      memoryExtractor: MemoryExtractor(),
      initialConfig: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'gpt-5.5',
        stream: false,
      ),
    );

    await controller.load();
    await controller.sendMessage('第一条');
    final firstUserId = controller.messages.first.id!;
    await controller.sendMessage('第二条');
    expect(controller.messages, hasLength(4));

    await controller.editMessageAndRegenerate(messageId: firstUserId, content: '改写后的第一条');

    expect(controller.messages, hasLength(2));
    expect(controller.messages.first.content, '改写后的第一条');
    expect(controller.messages.last.content, '回复 3');
    expect(repository.sandboxes.single.conversations.single.messages, hasLength(2));
  });
}
