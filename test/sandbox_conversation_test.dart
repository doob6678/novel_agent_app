import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novel_agent_app/core/domain.dart';
import 'package:novel_agent_app/core/memory_extractor.dart';
import 'package:novel_agent_app/core/novel_agent_controller.dart';
import 'package:novel_agent_app/core/openai_chat_client.dart';
import 'package:novel_agent_app/core/prompt_compiler.dart';
import 'package:novel_agent_app/core/repository.dart';

import 'fake_repository.dart';

NovelAgentController buildController(FakeNovelAgentRepository repository) {
  return NovelAgentController(
    repository: repository,
    client: OpenAiChatClient(
      httpClient: MockClient((request) async {
        return http.Response(
          '{"choices":[{"message":{"content":"收到。"}}]}',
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
}

void main() {
  test('controller creates sandboxes and conversations and switches active scope', () async {
    final repository = FakeNovelAgentRepository();
    final controller = buildController(repository);

    await controller.load();

    expect(controller.sandboxes, hasLength(1));
    expect(controller.currentSandbox.id, Sandbox.defaultSandboxId);
    expect(controller.currentConversation.id, Conversation.defaultConversationId);

    final secondSandbox = await controller.createSandbox(name: '赛博城');
    final secondConversation = await controller.createConversation(name: '第一幕');

    expect(controller.currentSandbox.id, secondSandbox.id);
    expect(controller.currentConversation.id, secondConversation.id);
    expect(controller.currentSandbox.conversations.map((item) => item.id), contains(secondConversation.id));

    await controller.selectSandbox(Sandbox.defaultSandboxId);
    expect(controller.currentSandbox.id, Sandbox.defaultSandboxId);
    expect(controller.currentConversation.id, Conversation.defaultConversationId);
  });

  test('messages are saved and loaded per conversation', () async {
    final repository = FakeNovelAgentRepository();
    final controller = buildController(repository);

    await controller.load();
    await controller.sendMessage('第一条对话');
    final firstConversationId = controller.currentConversation.id;

    final secondConversation = await controller.createConversation(name: '支线');
    await controller.sendMessage('第二条对话');

    final defaultConversation = repository.sandboxes
        .singleWhere((sandbox) => sandbox.id == Sandbox.defaultSandboxId)
        .conversations
        .singleWhere((conversation) => conversation.id == firstConversationId);
    final branchConversation = repository.sandboxes
        .singleWhere((sandbox) => sandbox.id == Sandbox.defaultSandboxId)
        .conversations
        .singleWhere((conversation) => conversation.id == secondConversation.id);

    expect(defaultConversation.messages.first.content, '第一条对话');
    expect(branchConversation.messages.first.content, '第二条对话');

    await controller.selectConversation(firstConversationId);
    expect(controller.messages.first.content, '第一条对话');

    await controller.selectConversation(secondConversation.id);
    expect(controller.messages.first.content, '第二条对话');
  });

  test('hive repository migrates legacy single-chat data into the default sandbox conversation', () async {
    final tempDir = await Directory.systemTemp.createTemp('novel-agent-sandbox-test-');
    Hive.init(tempDir.path);
    final box = await Hive.openBox<dynamic>('novel_agent_test');
    addTearDown(() async {
      await box.close();
      await Hive.deleteFromDisk();
      await tempDir.delete(recursive: true);
    });

    await box.put(HiveNovelAgentRepository.messagesKey, [
      const ChatMessage(role: ChatRole.user, content: '旧消息').toJson(),
    ]);

    final repository = HiveNovelAgentRepository(box);
    final sandboxes = await repository.loadSandboxes();
    final migratedConversation = sandboxes.single.conversations.single;

    expect(sandboxes.single.id, Sandbox.defaultSandboxId);
    expect(migratedConversation.id, Conversation.defaultConversationId);
    expect(migratedConversation.messages.single.content, '旧消息');
  });
}
