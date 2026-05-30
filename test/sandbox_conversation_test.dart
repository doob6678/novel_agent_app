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
  test(
    'controller creates sandboxes and conversations and switches active scope',
    () async {
      final repository = FakeNovelAgentRepository();
      final controller = buildController(repository);

      await controller.load();

      expect(controller.sandboxes, hasLength(1));
      expect(controller.currentSandbox.id, Sandbox.defaultSandboxId);
      expect(
        controller.currentConversation.id,
        Conversation.defaultConversationId,
      );

      final secondSandbox = await controller.createSandbox(name: '赛博城');
      final secondConversation = await controller.createConversation(
        name: '第一幕',
      );

      expect(controller.currentSandbox.id, secondSandbox.id);
      expect(controller.currentConversation.id, secondConversation.id);
      expect(
        controller.currentSandbox.conversations.map((item) => item.id),
        contains(secondConversation.id),
      );

      await controller.selectSandbox(Sandbox.defaultSandboxId);
      expect(controller.currentSandbox.id, Sandbox.defaultSandboxId);
      expect(
        controller.currentConversation.id,
        Conversation.defaultConversationId,
      );
    },
  );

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
        .singleWhere(
          (conversation) => conversation.id == secondConversation.id,
        );

    expect(defaultConversation.messages.first.content, '第一条对话');
    expect(branchConversation.messages.first.content, '第二条对话');

    await controller.selectConversation(firstConversationId);
    expect(controller.messages.first.content, '第一条对话');

    await controller.selectConversation(secondConversation.id);
    expect(controller.messages.first.content, '第二条对话');
  });

  test(
    'hive repository migrates legacy single-chat data into the default sandbox conversation',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'novel-agent-sandbox-test-',
      );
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
      expect(migratedConversation.messages, isEmpty);
      final migratedMessages = await repository.loadConversationMessages(
        Sandbox.defaultSandboxId,
        Conversation.defaultConversationId,
      );
      expect(migratedMessages.single.content, '旧消息');
    },
  );

  test(
    'hive repository stores conversation bodies outside sandbox metadata',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'novel-agent-sandbox-test-',
      );
      Hive.init(tempDir.path);
      final box = await Hive.openBox<dynamic>('novel_agent_test');
      addTearDown(() async {
        await box.close();
        await Hive.deleteFromDisk();
        await tempDir.delete(recursive: true);
      });

      final now = DateTime.now();
      final repository = HiveNovelAgentRepository(box);
      await repository.saveSandboxes([
        Sandbox(
          id: 'sandbox-a',
          name: '沙盒 A',
          providerConfig: const ProviderConfig(
            baseUrl: 'https://api.example.com/v1',
            apiKey: 'test-key',
            model: 'gpt-5.5',
          ),
          userProfile: const UserProfile(name: '杜白'),
          world: const WorldBible(title: '边境', summary: '测试世界'),
          characters: const [],
          memories: const [],
          conversations: [
            Conversation(
              id: 'conversation-a',
              name: '主线',
              messages: const [
                ChatMessage(role: ChatRole.user, content: '正文消息'),
              ],
              createdAt: now,
              updatedAt: now,
            ),
          ],
          activeConversationId: 'conversation-a',
          createdAt: now,
          updatedAt: now,
        ),
      ]);

      final rawSandboxes =
          box.get(HiveNovelAgentRepository.sandboxesKey) as List;
      final rawConversation =
          ((rawSandboxes.single as Map)['conversations'] as List).single as Map;
      expect(rawConversation['messages'], isEmpty);

      final loadedSandboxes = await repository.loadSandboxes();
      expect(loadedSandboxes.single.conversations.single.messages, isEmpty);
      final loadedMessages = await repository.loadConversationMessages(
        'sandbox-a',
        'conversation-a',
      );
      expect(loadedMessages.single.content, '正文消息');
    },
  );

  test(
    'hive repository can store conversation bodies in a lazy box for startup speed',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'novel-agent-sandbox-test-',
      );
      Hive.init(tempDir.path);
      final box = await Hive.openBox<dynamic>('novel_agent_test');
      final conversationBox = await Hive.openLazyBox<dynamic>(
        'novel_agent_conversation_test',
      );
      addTearDown(() async {
        await conversationBox.close();
        await box.close();
        await Hive.deleteFromDisk();
        await tempDir.delete(recursive: true);
      });

      final now = DateTime.now();
      final repository = HiveNovelAgentRepository(
        box,
        conversationBox: conversationBox,
      );
      await repository.saveSandboxes([
        Sandbox(
          id: 'sandbox-lazy',
          name: '懒加载沙盒',
          providerConfig: const ProviderConfig(
            baseUrl: 'https://api.example.com/v1',
            apiKey: 'test-key',
            model: 'gpt-5.5',
          ),
          userProfile: const UserProfile(name: '杜白'),
          world: const WorldBible(title: '边境', summary: '测试世界'),
          characters: const [],
          memories: const [],
          conversations: [
            Conversation(
              id: 'conversation-lazy',
              name: '主线',
              messages: const [
                ChatMessage(role: ChatRole.user, content: '懒加载正文'),
              ],
              createdAt: now,
              updatedAt: now,
            ),
          ],
          activeConversationId: 'conversation-lazy',
          createdAt: now,
          updatedAt: now,
        ),
      ]);

      final lazyKey =
          '${HiveNovelAgentRepository.conversationMessagesPrefix}_sandbox-lazy_conversation-lazy';
      expect(box.get(lazyKey), isNull);
      expect(await conversationBox.get(lazyKey), isA<List>());

      final rawSandboxes =
          box.get(HiveNovelAgentRepository.sandboxesKey) as List;
      final rawConversation =
          ((rawSandboxes.single as Map)['conversations'] as List).single as Map;
      expect(rawConversation['messages'], isEmpty);

      final loadedMessages = await repository.loadConversationMessages(
        'sandbox-lazy',
        'conversation-lazy',
      );
      expect(loadedMessages.single.content, '懒加载正文');
    },
  );

  test(
    'hive repository migrates old metadata conversation keys into the lazy box',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'novel-agent-sandbox-test-',
      );
      Hive.init(tempDir.path);
      final box = await Hive.openBox<dynamic>('novel_agent_test');
      final conversationBox = await Hive.openLazyBox<dynamic>(
        'novel_agent_conversation_test',
      );
      addTearDown(() async {
        await conversationBox.close();
        await box.close();
        await Hive.deleteFromDisk();
        await tempDir.delete(recursive: true);
      });

      const lazyKey =
          '${HiveNovelAgentRepository.conversationMessagesPrefix}_sandbox-old_conversation-old';
      await box.put(lazyKey, [
        const ChatMessage(role: ChatRole.user, content: '旧 key 正文').toJson(),
      ]);

      final repository = HiveNovelAgentRepository(
        box,
        conversationBox: conversationBox,
      );
      final loadedMessages = await repository.loadConversationMessages(
        'sandbox-old',
        'conversation-old',
      );

      expect(loadedMessages.single.content, '旧 key 正文');
      expect(box.get(lazyKey), isNull);
      expect(await conversationBox.get(lazyKey), isA<List>());
    },
  );

  test(
    'controller hydrates active conversation from separate message store',
    () async {
      final repository = FakeNovelAgentRepository();
      final now = DateTime.now();
      repository.settings = const AppSettings(activeSandboxId: 'sandbox-a');
      repository.sandboxes = [
        Sandbox(
          id: 'sandbox-a',
          name: '沙盒 A',
          providerConfig: const ProviderConfig(
            baseUrl: 'https://api.example.com/v1',
            apiKey: 'test-key',
            model: 'gpt-5.5',
            stream: false,
          ),
          userProfile: const UserProfile(name: '杜白'),
          world: const WorldBible(title: '边境', summary: '测试世界'),
          characters: const [],
          memories: const [],
          conversations: [
            Conversation(
              id: 'conversation-a',
              name: '主线',
              createdAt: now,
              updatedAt: now,
            ),
          ],
          activeConversationId: 'conversation-a',
          createdAt: now,
          updatedAt: now,
        ),
      ];
      await repository.saveConversationMessages(
        'sandbox-a',
        'conversation-a',
        const [ChatMessage(role: ChatRole.user, content: '单独存储消息')],
      );

      final controller = buildController(repository);
      await controller.load();

      expect(controller.messages.single.content, '单独存储消息');
      expect(controller.currentConversation.messages.single.content, '单独存储消息');
    },
  );
}
