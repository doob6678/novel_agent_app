import 'dart:async';
import 'dart:convert';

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
  test(
    'sendMessage extracts memory, calls model, and persists assistant reply',
    () async {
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
    },
  );

  test(
    'sendMessage without active provider key shows provider error without placeholder',
    () async {
      final repository = FakeNovelAgentRepository();
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(),
        promptCompiler: const PromptCompiler(recentMessageLimit: 8),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: ProviderConfig.deepseekBaseUrl,
          apiKey: '',
          model: 'deepseek-chat',
          activeProviderId: 'deepseek',
        ),
      );

      await controller.load();
      await controller.updateProviderConfig(
        const ProviderConfig(
          baseUrl: ProviderConfig.deepseekBaseUrl,
          apiKey: '',
          model: 'deepseek-chat',
          activeProviderId: 'deepseek',
        ),
      );

      await controller.sendMessage('给我讲一个诗歌吧');

      expect(controller.errorMessage, contains('DeepSeek'));
      expect(controller.errorMessage, isNot(contains('OPENAI_API_KEY')));
      expect(controller.messages, isEmpty);
      expect(controller.isLoading, isFalse);
    },
  );

  test(
    'sendMessage snapshots active character for prompt and assistant speaker',
    () async {
      final repository = FakeNovelAgentRepository();
      final requestStarted = Completer<void>();
      final releaseResponse = Completer<void>();
      Map<String, dynamic>? requestBody;
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            requestBody = jsonDecode(request.body) as Map<String, dynamic>;
            if (!requestStarted.isCompleted) {
              requestStarted.complete();
            }
            await releaseResponse.future;
            return http.Response(
              '{"choices":[{"message":{"content":"林鸦压低声音回应你。"}}]}',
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
      await controller.updateCharacters(const [
        CharacterCard(
          id: 'linya',
          name: '林鸦',
          role: '边境侦探',
          voice: '冷静',
          goal: '查案',
          status: '正在黑塔外接应用户',
        ),
        CharacterCard(
          id: 'kane',
          name: '凯恩',
          role: '安全部长',
          voice: '冷硬',
          goal: '追捕反抗军',
          status: '在上层城区调动安保系统',
        ),
      ]);
      controller.selectActiveCharacter('linya');

      final pending = controller.sendMessage('林鸦，你看见黑塔门口的人了吗？');
      await requestStarted.future;
      controller.selectActiveCharacter('kane');
      releaseResponse.complete();
      await pending;

      final messages = requestBody!['messages'] as List<dynamic>;
      final systemPrompt = messages.first['content'] as String;
      expect(systemPrompt, contains('林鸦'));
      expect(systemPrompt, contains('边境侦探'));
      expect(systemPrompt, isNot(contains('当前没有指定发言角色')));
      expect(controller.messages.last.speakerId, 'linya');
      final userMessage = controller.messages.first;
      final assistantMessage = controller.messages.last;
      expect(userMessage.visibilityScope, MessageVisibilityScope.publicScene);
      expect(userMessage.audienceCharacterIds, containsAll(['linya', 'kane']));
      expect(
        assistantMessage.visibilityScope,
        MessageVisibilityScope.publicScene,
      );
      expect(
        assistantMessage.audienceCharacterIds,
        containsAll(['linya', 'kane']),
      );
      expect(assistantMessage.sceneId, userMessage.sceneId);
    },
  );

  test(
    'archiveCharacter hides active role and restoreCharacter brings it back',
    () async {
      final repository = FakeNovelAgentRepository();
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(),
        promptCompiler: const PromptCompiler(recentMessageLimit: 8),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
        ),
      );

      await controller.load();
      await controller.updateCharacters(const [
        CharacterCard(
          id: 'linya',
          name: '林鸦',
          role: '边境侦探',
          voice: '冷静',
          goal: '查案',
          status: '待命',
        ),
        CharacterCard(
          id: 'kane',
          name: '凯恩',
          role: '安全部长',
          voice: '冷硬',
          goal: '追捕反抗军',
          status: '上层城区',
        ),
      ]);
      controller.selectActiveCharacter('linya');

      await controller.archiveCharacter('linya');

      expect(controller.characters.map((character) => character.id), ['kane']);
      expect(controller.archivedCharacters.single.id, 'linya');
      expect(controller.archivedCharacters.single.isArchived, isTrue);
      expect(controller.activeCharacter?.id, 'kane');
      expect(
        repository.characters
            .singleWhere((character) => character.id == 'linya')
            .isArchived,
        isTrue,
      );

      await controller.restoreCharacter('linya');

      expect(
        controller.characters.map((character) => character.id),
        contains('linya'),
      );
      expect(controller.archivedCharacters, isEmpty);
      expect(
        repository.characters
            .singleWhere((character) => character.id == 'linya')
            .isArchived,
        isFalse,
      );
    },
  );

  test(
    'deleteMemory truly removes memory and character visibility references',
    () async {
      final repository = FakeNovelAgentRepository();
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(),
        promptCompiler: const PromptCompiler(recentMessageLimit: 8),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
        ),
      );
      controller.loadSeedData(
        world: const WorldBible(title: '云城铁翼', summary: ''),
        characters: const [
          CharacterCard(
            id: 'linya',
            name: '林鸦',
            role: '侦察兵',
            voice: '冷静',
            goal: '接应用户',
            status: '黑市码头',
            visibleMemoryIds: ['m-delete', 'm-keep'],
          ),
        ],
        memories: const [
          MemoryItem(
            id: 'm-delete',
            text: '要删除的细节记忆。',
            target: MemoryTarget.character,
            targetId: 'linya',
            status: MemoryStatus.approved,
          ),
          MemoryItem(
            id: 'm-keep',
            text: '要保留的细节记忆。',
            target: MemoryTarget.character,
            targetId: 'linya',
            status: MemoryStatus.approved,
          ),
        ],
        messages: const [],
      );

      await controller.deleteMemory('m-delete');

      expect(controller.memories.map((memory) => memory.id), ['m-keep']);
      expect(controller.characters.single.visibleMemoryIds, ['m-keep']);
      expect(repository.memories.map((memory) => memory.id), ['m-keep']);
      expect(repository.characters.single.visibleMemoryIds, ['m-keep']);
    },
  );

  test('legacy message token totals are migrated as estimated usage', () {
    final message = ChatMessage.fromJson({
      'role': 'assistant',
      'content': '历史回复',
      'totalTokens': 2048,
    });

    expect(message.totalTokens, 2048);
    expect(message.usageEstimated, isTrue);

    final explicitRealUsage = ChatMessage.fromJson({
      'role': 'assistant',
      'content': '新回复',
      'totalTokens': 128,
      'usageEstimated': false,
    });

    expect(explicitRealUsage.usageEstimated, isFalse);
  });

  test('groups role-visible memories by layer', () {
    final repository = FakeNovelAgentRepository();
    final controller = NovelAgentController(
      repository: repository,
      client: OpenAiChatClient(),
      promptCompiler: const PromptCompiler(recentMessageLimit: 8),
      memoryExtractor: MemoryExtractor(),
      initialConfig: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'gpt-5.5',
      ),
    );
    controller.loadSeedData(
      world: const WorldBible(title: '云城铁翼', summary: ''),
      characters: const [
        CharacterCard(
          id: 'linya',
          name: '林鸦',
          role: '侦察兵',
          voice: '冷静',
          goal: '接应用户',
          status: '黑市码头',
          visibleMemoryIds: ['shared-secret'],
        ),
        CharacterCard(
          id: 'kane',
          name: '凯恩',
          role: '军官',
          voice: '克制',
          goal: '封锁码头',
          status: '城防塔',
        ),
      ],
      memories: const [
        MemoryItem(
          id: 'world-rule',
          text: '云城禁止公开飞行。',
          target: MemoryTarget.world,
          status: MemoryStatus.approved,
          layer: MemoryLayer.semantic,
        ),
        MemoryItem(
          id: 'linya-episode',
          text: '林鸦在废弃管道接应过用户。',
          target: MemoryTarget.character,
          targetId: 'linya',
          status: MemoryStatus.approved,
          layer: MemoryLayer.episodic,
        ),
        MemoryItem(
          id: 'shared-secret',
          text: '凯恩知道铁翼暗号。',
          target: MemoryTarget.character,
          targetId: 'kane',
          status: MemoryStatus.approved,
          layer: MemoryLayer.pinned,
        ),
        MemoryItem(
          id: 'kane-private',
          text: '凯恩私下怀疑林鸦。',
          target: MemoryTarget.character,
          targetId: 'kane',
          status: MemoryStatus.approved,
          layer: MemoryLayer.working,
        ),
        MemoryItem(
          id: 'draft',
          text: '未确认草稿。',
          target: MemoryTarget.world,
          status: MemoryStatus.pending,
          layer: MemoryLayer.working,
        ),
      ],
      messages: const [],
    );

    final grouped = controller.visibleMemoriesByLayerForCharacter('linya');

    expect(grouped[MemoryLayer.semantic]!.map((memory) => memory.id), [
      'world-rule',
    ]);
    expect(grouped[MemoryLayer.episodic]!.map((memory) => memory.id), [
      'linya-episode',
    ]);
    expect(grouped[MemoryLayer.pinned]!.map((memory) => memory.id), [
      'shared-secret',
    ]);
    expect(grouped[MemoryLayer.working], isEmpty);
    expect(
      grouped.values.expand((memories) => memories).map((memory) => memory.id),
      isNot(contains('kane-private')),
    );
    expect(
      grouped.values.expand((memories) => memories).map((memory) => memory.id),
      isNot(contains('draft')),
    );
  });

  test(
    'provider switch cancels active stream and ignores stale OpenAI errors',
    () async {
      final repository = FakeNovelAgentRepository();
      final client = _ControlledFailingStreamClient();
      final controller = NovelAgentController(
        repository: repository,
        client: client,
        promptCompiler: const PromptCompiler(recentMessageLimit: 8),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: ProviderConfig.defaultBaseUrl,
          apiKey: 'openai-key',
          model: ProviderConfig.defaultModel,
          stream: true,
          activeProviderId: 'openai',
        ),
      );

      await controller.load();
      final pendingSend = controller.sendMessage('旧 OpenAI 请求');
      await client.started.future;

      expect(controller.isLoading, isTrue);
      expect(
        controller.messages.where(
          (message) =>
              message.role == ChatRole.assistant &&
              message.content.trim().isEmpty,
        ),
        isNotEmpty,
      );

      await controller.updateProviderConfig(
        const ProviderConfig(
          baseUrl: ProviderConfig.deepseekBaseUrl,
          apiKey: 'deepseek-key',
          model: 'deepseek-chat',
          stream: true,
          activeProviderId: 'deepseek',
        ),
      );

      expect(controller.config.activeProviderId, 'deepseek');
      expect(controller.errorMessage, isNull);
      expect(controller.isLoading, isFalse);
      expect(
        controller.messages.where(
          (message) =>
              message.role == ChatRole.assistant &&
              message.content.trim().isEmpty,
        ),
        isEmpty,
      );

      client.failWith(const OpenAiChatException('缺少 OPENAI_API_KEY'));
      await pendingSend;

      expect(controller.errorMessage, isNull);
      expect(controller.config.activeProviderId, 'deepseek');
      expect(controller.isLoading, isFalse);
      expect(
        controller.messages.where(
          (message) =>
              message.role == ChatRole.assistant &&
              message.content.trim().isEmpty,
        ),
        isEmpty,
      );
    },
  );

  test(
    'load drops stale empty assistant placeholder without pending recovery',
    () async {
      final repository = FakeNovelAgentRepository();
      final now = DateTime(2026, 6, 1);
      repository.sandboxes = [
        Sandbox(
          id: Sandbox.defaultSandboxId,
          name: '默认沙盒',
          providerConfig: const ProviderConfig(
            baseUrl: ProviderConfig.defaultBaseUrl,
            apiKey: 'test-key',
            model: ProviderConfig.defaultModel,
          ),
          userProfile: const UserProfile(),
          world: const WorldBible(title: '测试世界', summary: ''),
          characters: const [],
          memories: const [],
          conversations: [
            Conversation(
              id: Conversation.defaultConversationId,
              name: '默认对话',
              messages: [
                ChatMessage(
                  id: 'u1',
                  role: ChatRole.user,
                  content: '上一条',
                  createdAt: now,
                ),
                ChatMessage(
                  id: 'a-empty',
                  role: ChatRole.assistant,
                  content: '',
                  createdAt: now,
                ),
              ],
              createdAt: now,
              updatedAt: now,
            ),
          ],
          activeConversationId: Conversation.defaultConversationId,
          createdAt: now,
          updatedAt: now,
        ),
      ];

      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(),
        promptCompiler: const PromptCompiler(recentMessageLimit: 8),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: ProviderConfig.defaultBaseUrl,
          apiKey: 'test-key',
          model: ProviderConfig.defaultModel,
        ),
      );

      await controller.load();

      expect(controller.messages.map((message) => message.id), ['u1']);
      expect(repository.messages.map((message) => message.id), ['u1']);
    },
  );

  test(
    'load restores existing state without rewriting large persisted data',
    () async {
      final repository = _CountingRepository();
      final now = DateTime(2026, 5, 31);
      repository.sandboxes = [
        Sandbox(
          id: 'sandbox-1',
          name: '已有沙盒',
          providerConfig: const ProviderConfig(
            baseUrl: 'https://api.example.com/v1',
            apiKey: 'test-key',
            model: 'gpt-5.5',
          ),
          userProfile: const UserProfile(name: '我'),
          world: const WorldBible(title: '已有世界', summary: '已有摘要'),
          characters: const [
            CharacterCard(
              id: 'c1',
              name: '已有角色',
              role: '书记官',
              voice: '简洁',
              goal: '记账',
              status: '待命',
            ),
          ],
          memories: const [],
          conversations: [
            Conversation(
              id: 'conversation-1',
              name: '已有对话',
              messages: [ChatMessage(role: ChatRole.user, content: '已有大段历史')],
              createdAt: now,
              updatedAt: now,
            ),
          ],
          activeConversationId: 'conversation-1',
          activeCharacterId: 'c1',
          createdAt: now,
          updatedAt: now,
        ),
      ];
      repository.settings = const AppSettings(activeSandboxId: 'sandbox-1');
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(),
        promptCompiler: const PromptCompiler(recentMessageLimit: 8),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
        ),
      );

      await controller.load();

      expect(controller.currentSandbox.name, '已有沙盒');
      expect(controller.currentConversation.messages.single.content, '已有大段历史');
      expect(repository.saveAppSettingsCalls, 0);
      expect(repository.saveSandboxesCalls, 0);
      expect(repository.saveMessagesCalls, 0);
      expect(repository.saveMemoriesCalls, 0);
      expect(repository.saveWorldBibleCalls, 0);
      expect(repository.saveCharactersCalls, 0);
      expect(repository.saveUserProfileCalls, 0);
    },
  );

  test(
    'selectActiveCharacter refuses characters that cannot be directly chatted',
    () async {
      final repository = FakeNovelAgentRepository();
      final now = DateTime(2026, 6);
      repository.settings = const AppSettings(activeSandboxId: 'sandbox-1');
      repository.sandboxes = [
        Sandbox(
          id: 'sandbox-1',
          name: '规则怪谈',
          providerConfig: const ProviderConfig(
            baseUrl: 'https://api.example.com/v1',
            apiKey: 'test-key',
            model: 'gpt-5.5',
          ),
          userProfile: const UserProfile(name: '我'),
          world: const WorldBible(title: '规则怪谈', summary: '测试'),
          characters: const [
            CharacterCard(
              id: 'guide',
              name: '引路人',
              role: '可沟通角色',
              voice: '低声',
              goal: '带路',
              status: '站在门口',
            ),
            CharacterCard(
              id: 'dead',
              name: '旧队长',
              role: '已死亡角色',
              voice: '沉默',
              goal: '无',
              status: '已经阵亡',
              canChat: false,
              chatLockedReason: '已死亡，不能直接沟通',
            ),
          ],
          memories: const [],
          conversations: [
            Conversation(
              id: 'conversation-1',
              name: '默认对话',
              createdAt: now,
              updatedAt: now,
            ),
          ],
          activeConversationId: 'conversation-1',
          activeCharacterId: 'guide',
          createdAt: now,
          updatedAt: now,
        ),
      ];
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(),
        promptCompiler: const PromptCompiler(recentMessageLimit: 8),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
        ),
      );
      await controller.load();

      controller.selectActiveCharacter('dead');

      expect(controller.activeCharacterId, 'guide');
      expect(controller.errorMessage, contains('已死亡，不能直接沟通'));
      expect(repository.sandboxes.single.activeCharacterId, 'guide');
    },
  );

  test(
    'load can skip current conversation hydration so first paint is not blocked',
    () async {
      final repository = _CountingRepository();
      final now = DateTime(2026, 5, 31);
      repository.settings = const AppSettings(activeSandboxId: 'sandbox-1');
      repository.sandboxes = [
        Sandbox(
          id: 'sandbox-1',
          name: '已有沙盒',
          providerConfig: const ProviderConfig(
            baseUrl: 'https://api.example.com/v1',
            apiKey: 'test-key',
            model: 'gpt-5.5',
          ),
          userProfile: const UserProfile(name: '我'),
          world: const WorldBible(title: '已有世界', summary: '已有摘要'),
          characters: const [],
          memories: const [],
          conversations: [
            Conversation(
              id: 'conversation-1',
              name: '已有对话',
              createdAt: now,
              updatedAt: now,
            ),
          ],
          activeConversationId: 'conversation-1',
          createdAt: now,
          updatedAt: now,
        ),
      ];
      repository.conversationMessages['sandbox-1::conversation-1'] = const [
        ChatMessage(role: ChatRole.user, content: '延后加载的大段历史'),
      ];
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(),
        promptCompiler: const PromptCompiler(recentMessageLimit: 8),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
        ),
      );

      await controller.load(hydrateMessages: false);

      expect(controller.isLoaded, isTrue);
      expect(controller.messagesHydrated, isFalse);
      expect(controller.messages, isEmpty);
      expect(repository.loadConversationMessagesCalls, 0);

      await controller.hydrateActiveConversationMessages();

      expect(repository.loadConversationMessagesCalls, 1);
      expect(controller.messagesHydrated, isTrue);
      expect(controller.messages.single.content, '延后加载的大段历史');
    },
  );

  test(
    'editing an earlier user message can rewind and regenerate from that point',
    () async {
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

      await controller.editMessageAndRegenerate(
        messageId: firstUserId,
        content: '改写后的第一条',
      );

      expect(controller.messages, hasLength(2));
      expect(controller.messages.first.content, '改写后的第一条');
      expect(controller.messages.last.content, '回复 3');
      expect(
        repository.sandboxes.single.conversations.single.messages,
        hasLength(2),
      );
    },
  );

  test(
    'editing assistant content clears stale reasoning and token metadata',
    () async {
      final controller = NovelAgentController(
        repository: FakeNovelAgentRepository(),
        client: OpenAiChatClient(),
        promptCompiler: const PromptCompiler(recentMessageLimit: 8),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
        ),
      );
      await controller.load();
      controller.loadSeedData(
        world: const WorldBible(title: '测试世界', summary: '测试'),
        characters: const [],
        memories: const [],
        messages: [
          ChatMessage(
            id: 'assistant-1',
            role: ChatRole.assistant,
            content: '旧回复',
            reasoningContent: '旧思考',
            reasoningCollapsed: false,
            reasoningDurationMs: 1200,
            promptTokens: 10,
            completionTokens: 20,
            totalTokens: 30,
          ),
        ],
      );

      await controller.editMessage(messageId: 'assistant-1', content: '新回复');

      final edited = controller.messages.single;
      expect(edited.content, '新回复');
      expect(edited.reasoningContent, isEmpty);
      expect(edited.reasoningCollapsed, isTrue);
      expect(edited.reasoningDurationMs, 0);
      expect(edited.totalTokens, 0);
    },
  );

  test(
    'non-streaming assistant replies persist reasoning content when returned by model',
    () async {
      final controller = NovelAgentController(
        repository: FakeNovelAgentRepository(),
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {
                      'reasoning_content': '先检查世界观，再推断角色状态。',
                      'content': '收到。',
                    },
                  },
                ],
                'usage': {
                  'prompt_tokens': 9,
                  'completion_tokens': 5,
                  'total_tokens': 14,
                },
              }),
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
          model: 'deepseek-reasoner',
          stream: false,
          reasoningEnabled: true,
        ),
      );
      await controller.load();

      await controller.sendMessage('开始');

      final assistant = controller.messages.last;
      expect(assistant.role, ChatRole.assistant);
      expect(assistant.content, '收到。');
      expect(assistant.reasoningContent, '先检查世界观，再推断角色状态。');
      expect(assistant.reasoningCollapsed, isTrue);
      expect(assistant.reasoningDurationMs, isNotNull);
      expect(assistant.totalTokens, 14);
    },
  );

  test('empty message edits are ignored', () async {
    final controller = NovelAgentController(
      repository: FakeNovelAgentRepository(),
      client: OpenAiChatClient(),
      promptCompiler: const PromptCompiler(recentMessageLimit: 8),
      memoryExtractor: MemoryExtractor(),
      initialConfig: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'gpt-5.5',
      ),
    );
    await controller.load();
    controller.loadSeedData(
      world: const WorldBible(title: '测试世界', summary: '测试'),
      characters: const [],
      memories: const [],
      messages: const [
        ChatMessage(id: 'user-1', role: ChatRole.user, content: '保留原文'),
      ],
    );

    await controller.editMessage(messageId: 'user-1', content: '   ');

    expect(controller.messages.single.content, '保留原文');
  });

  test(
    'regenerating an assistant reply resends the previous user message instead of continue',
    () async {
      final repository = FakeNovelAgentRepository();
      final requestBodies = <Map<String, dynamic>>[];
      var call = 0;
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            call++;
            requestBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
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
      await controller.sendMessage('第二条');
      final assistantId = controller.messages.last.id!;

      await controller.regenerateFromMessage(assistantId);

      expect(controller.messages, hasLength(4));
      expect(
        controller.messages
            .where((message) => message.role == ChatRole.user)
            .map((message) => message.content),
        ['第一条', '第二条'],
      );
      expect(controller.messages.last.content, '回复 3');
      final sentMessages = requestBodies.last['messages'] as List<dynamic>;
      expect(
        sentMessages
            .where((message) => message['role'] == 'user')
            .last['content'],
        '第二条',
      );
      expect(
        controller.messages.any((message) => message.content == '继续'),
        isFalse,
      );
    },
  );

  test('refreshFromRepository reloads persisted foreground state', () async {
    final repository = FakeNovelAgentRepository();
    final controller = NovelAgentController(
      repository: repository,
      client: OpenAiChatClient(
        httpClient: MockClient(
          (_) async =>
              http.Response('{"choices":[{"message":{"content":"继续。"}}]}', 200),
        ),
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
    await controller.sendLocalMessage('前台消息');

    final sandbox = repository.sandboxes.single;
    final conversation = sandbox.conversations.single;
    repository.sandboxes = [
      sandbox.copyWith(
        conversations: [
          conversation.copyWith(
            messages: [
              ...conversation.messages,
              const ChatMessage(role: ChatRole.assistant, content: '后台完成的回复'),
            ],
          ),
        ],
      ),
    ];

    await controller.refreshFromRepository();

    expect(controller.messages.last.content, '后台完成的回复');
  });

  test(
    'generateScenarioFromPrompt updates world, user profile, and characters from model json',
    () async {
      final repository = FakeNovelAgentRepository();
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            return http.Response(
              '''
{"choices":[{"message":{"content":"{\\"world\\":{\\"title\\":\\"边境领主\\",\\"summary\\":\\"主角经营边境领地并面对兽人和贵族。\\",\\"currentScene\\":\\"冬季征兵前夜\\",\\"narrativeBackground\\":\\"领地缺粮但铁矿尚可开采。\\",\\"rules\\":[\\"阵亡士兵不可复活\\"],\\"assets\\":[\\"煤晶5块\\"],\\"forces\\":[\\"民兵3名\\"],\\"tasks\\":[\\"联系机械师\\"],\\"stateLedger\\":{\\"assets\\":[\\"银币120枚\\"],\\"forces\\":[\\"弓兵10名\\"],\\"casualties\\":[\\"阵亡2名\\"],\\"tasks\\":[\\"修复北墙\\"],\\"enemies\\":[\\"兽人斥候首领已死亡\\"]}},\\"userProfile\\":{\\"persona\\":\\"穿越领主\\",\\"status\\":\\"体质偏弱，正在恢复\\",\\"assets\\":\\"银币120枚，弓兵10名\\",\\"background\\":\\"来自现代的管理者\\"},\\"characters\\":[{\\"name\\":\\"艾琳\\",\\"role\\":\\"书记官\\",\\"voice\\":\\"克制准确\\",\\"goal\\":\\"维持账册\\",\\"status\\":\\"掌握粮仓缺口\\",\\"visibility\\":\\"public\\"}]}"}}]}
''',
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

      await controller.generateScenarioFromPrompt('开公司模拟经营，也支持边境领主兵种资产。');

      expect(controller.world.title, '边境领主');
      expect(controller.world.rules, contains('阵亡士兵不可复活'));
      expect(controller.world.stateLedger.facts, contains('银币120枚'));
      expect(controller.world.stateLedger.facts, contains('弓兵10名'));
      expect(controller.world.stateLedger.facts, contains('阵亡2名'));
      expect(controller.world.stateLedger.facts, contains('修复北墙'));
      expect(controller.world.stateLedger.facts, contains('兽人斥候首领已死亡'));
      expect(controller.world.stateLedger.facts, contains('煤晶5块'));
      expect(controller.world.stateLedger.facts, contains('民兵3名'));
      expect(controller.world.stateLedger.facts, contains('联系机械师'));
      expect(controller.userProfile.assets, contains('弓兵10名'));
      expect(
        controller.characters.any((character) => character.name == '艾琳'),
        isTrue,
      );
      expect(repository.sandboxes.single.world.title, '边境领主');
    },
  );

  test(
    'replace mode clears previous world state instead of inheriting old facts',
    () async {
      final repository = FakeNovelAgentRepository();
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            return http.Response(
              '''
{"choices":[{"message":{"content":"{\\"world\\":{\\"title\\":\\"雾锁\\",\\"summary\\":\\"全新设定。\\",\\"currentScene\\":\\"雾港初启\\",\\"narrativeBackground\\":\\"没有继承旧世界。\\",\\"rules\\":[\\"新规则A\\"],\\"stateLedger\\":{\\"facts\\":[\\"新事实1\\"]}},\\"userProfile\\":{\\"persona\\":\\"全新用户\\",\\"status\\":\\"重置\\",\\"assets\\":\\"空\\",\\"background\\":\\"重开\\"},\\"characters\\":[{\\"name\\":\\"雾灯\\",\\"role\\":\\"引路人\\",\\"voice\\":\\"简短\\",\\"goal\\":\\"带路\\",\\"status\\":\\"待命\\",\\"visibility\\":\\"public\\"}]}"}}]}
''',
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
      controller.loadSeedData(
        world: const WorldBible(
          title: '雾都边境',
          summary: '旧摘要',
          currentScene: '旧场景',
          narrativeBackground: '旧背景',
          rules: ['旧规则'],
          stateLedger: WorldStateLedger(facts: ['旧事实']),
        ),
        userProfile: const UserProfile(
          persona: '旧人设',
          status: '旧状态',
          assets: '旧资产',
          background: '旧背景',
        ),
        characters: const [
          CharacterCard(
            id: 'old',
            name: '旧角色',
            role: '旧职务',
            voice: '旧语气',
            goal: '旧目标',
            status: '旧状态',
          ),
        ],
        memories: const [],
        messages: const [],
      );

      await controller.generateScenarioFromPrompt(
        '生成新设定：雾锁，边境巡防。',
        append: false,
      );

      expect(controller.world.title, '雾锁');
      expect(controller.world.summary, '全新设定。');
      expect(controller.world.rules, ['新规则A']);
      expect(controller.world.stateLedger.facts, ['新事实1']);
      expect(controller.world.stateLedger.facts, isNot(contains('旧事实')));
      expect(controller.userProfile.persona, '全新用户');
      expect(controller.characters.single.name, '雾灯');
      expect(controller.characters.single.id, isNotEmpty);
    },
  );

  test(
    'scenario generation repairs invalid json and falls back to a prompt-based title',
    () async {
      final repository = FakeNovelAgentRepository();
      var call = 0;
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            call++;
            if (call == 1) {
              return http.Response(
                '{"choices":[{"message":{"content":"输出不是 JSON"}}]}',
                200,
                headers: const {'content-type': 'application/json'},
              );
            }
            return http.Response(
              '{"choices":[{"message":{"content":"还是不是 JSON"}}]}',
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

      await controller.generateScenarioFromPrompt(
        '生成新设定：雾锁，边境巡防。',
        append: false,
      );

      expect(call, 2);
      expect(controller.world.title, '雾锁');
      expect(controller.world.summary, isNotEmpty);
    },
  );

  test(
    'scenario fallback preserves named sandbox title for plain markdown text',
    () async {
      final repository = FakeNovelAgentRepository();
      final now = DateTime(2026, 6);
      repository.settings = const AppSettings(activeSandboxId: 'sandbox-1');
      repository.sandboxes = [
        Sandbox(
          id: 'sandbox-1',
          name: '沙漠男爵',
          providerConfig: const ProviderConfig(
            baseUrl: 'https://api.example.com/v1',
            apiKey: 'test-key',
            model: 'gpt-5.5',
            stream: false,
          ),
          userProfile: const UserProfile(name: '我'),
          world: const WorldBible(
            title: '沙漠男爵',
            displayTitle: '沙漠男爵',
            summary: '',
          ),
          characters: const [],
          memories: const [],
          conversations: [
            Conversation(
              id: 'conversation-1',
              name: '默认对话',
              createdAt: now,
              updatedAt: now,
            ),
          ],
          activeConversationId: 'conversation-1',
          createdAt: now,
          updatedAt: now,
        ),
      ];
      var call = 0;
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            call++;
            return http.Response(
              '{"choices":[{"message":{"content":"不是 JSON"}}]}',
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

      await controller.generateScenarioFromPrompt('''
# Roleplay Settings: The Apprentice Marcus & Baron Alai

## 1. 世界观与基调
沙漠边境的男爵领，学徒马库斯刚抵达绿洲城堡。
''', append: false);

      expect(call, 2);
      expect(controller.world.title, '沙漠男爵');
      expect(controller.world.displayTitle, '沙漠男爵');
      expect(controller.world.compactTitle, '沙漠男爵');
      expect(controller.currentSandbox.name, '沙漠男爵');
      expect(controller.world.summary, contains('沙漠边境的男爵领'));
      expect(controller.world.summary, isNot(contains('观与基调')));
    },
  );

  test(
    'scenario fallback extracts structured plain text world and characters',
    () async {
      final repository = FakeNovelAgentRepository();
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            return http.Response(
              '{"choices":[{"message":{"content":"不是 JSON"}}]}',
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

      await controller.generateScenarioFromPrompt(
        _cloudIronWingCase,
        append: false,
      );

      expect(controller.world.title, '云城铁翼');
      expect(controller.world.displayTitle, '云城铁翼');
      expect(controller.world.compactTitle, '云城铁翼');
      expect(controller.currentSandbox.name, '云城铁翼');
      expect(controller.world.summary, '漂浮在云端的蒸汽机械城市，义体改造者与纯人类的矛盾日益激化');
      expect(controller.world.narrativeBackground, contains('七座悬浮于万米高空'));
      expect(controller.world.narrativeBackground, contains('社会分为三层'));
      expect(controller.world.narrativeBackground, isNot(contains('凌')));
      expect(controller.world.narrativeBackground, isNot(contains('凯恩')));
      expect(controller.world.narrativeBackground, isNot(contains('艾拉')));
      expect(controller.world.currentScene, contains('黑市码头'));
      expect(controller.world.rules, contains('改造程度越高，能力越强，但也越容易失去人性。'));
      expect(
        controller.world.stateLedger.facts,
        contains('大灾变第37年，第一座浮空城"天穹"建成'),
      );
      expect(controller.world.stateLedger.facts, contains('纯人类议会颁布《义体限制法案》'));
      expect(
        controller.world.stateLedger.facts,
        isNot(contains(contains('手上总是沾满机油'))),
      );
      expect(controller.userProfile.persona, contains('流浪者'));
      expect(controller.userProfile.assets, contains('少量的蒸汽币'));
      expect(controller.characters.map((character) => character.name), [
        '凌',
        '凯恩',
        '艾拉',
      ]);
      expect(controller.characters.first.role, '铁翼反抗军侦察兵');
      expect(controller.characters.first.voice, contains('冷静果断'));
      expect(controller.characters.first.status, contains('左眼替换为机械义眼'));
      expect(controller.characters.first.goal, contains('推翻纯人类议会'));
    },
  );

  test(
    'scenario generation exposes streamed preview while building settings',
    () async {
      final repository = FakeNovelAgentRepository();
      final client = _ManualStreamClient();
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(httpClient: client),
        promptCompiler: const PromptCompiler(recentMessageLimit: 8),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
          stream: true,
        ),
      );

      await controller.load();
      final pending = controller.generateScenarioFromPrompt(
        '生成云城铁翼',
        append: false,
      );
      await client.requestStarted.future;

      client.emitText('{"world":{"title":"云城铁翼",');
      await Future<void>.delayed(Duration.zero);

      expect(controller.scenarioPreview, contains('云城铁翼'));
      expect(controller.isLoading, isTrue);

      client.emitText(
        '"summary":"漂浮云城","currentScene":"黑市码头","narrativeBackground":"蒸汽浮空城","rules":[],"worldFacts":[]},"userProfile":{"persona":"流浪者","status":"","assets":"","background":""},"characters":[]}',
      );
      client.finish();
      await pending;

      expect(controller.world.title, '云城铁翼');
      expect(controller.scenarioPreview, isEmpty);
      expect(controller.isLoading, isFalse);
    },
  );

  test('cancelActiveOperation ignores a late model response', () async {
    final repository = FakeNovelAgentRepository();
    final completer = Completer<void>();
    final controller = NovelAgentController(
      repository: repository,
      client: OpenAiChatClient(
        httpClient: MockClient((request) async {
          await completer.future;
          return http.Response(
            '{"choices":[{"message":{"content":"这条迟到回复不应落盘。"}}]}',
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
    final pending = controller.sendMessage('开始生成');
    await Future<void>.delayed(Duration.zero);
    await controller.cancelActiveOperation();
    completer.complete();
    await pending;

    expect(controller.isLoading, isFalse);
    expect(controller.errorMessage, '已中断当前生成。');
    expect(
      controller.messages.where(
        (message) => message.role == ChatRole.assistant,
      ),
      isEmpty,
    );
  });

  test('streaming deltas are persisted before the response finishes', () async {
    final repository = FakeNovelAgentRepository();
    final client = _ManualStreamClient();
    final controller = NovelAgentController(
      repository: repository,
      client: OpenAiChatClient(httpClient: client),
      promptCompiler: const PromptCompiler(recentMessageLimit: 8),
      memoryExtractor: MemoryExtractor(),
      initialConfig: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'gpt-5.5',
        stream: true,
      ),
    );

    await controller.load();
    final pending = controller.sendMessage('开始流式生成');
    await client.requestStarted.future;

    client.emitReasoning('先检查角色记忆。');
    await Future<void>.delayed(Duration.zero);

    client.emitText('第一段已生成');
    await Future<void>.delayed(Duration.zero);

    final persistedMessages =
        repository.sandboxes.single.conversations.single.messages;
    expect(persistedMessages.last.role, ChatRole.assistant);
    expect(persistedMessages.last.content, '第一段已生成');
    expect(persistedMessages.last.reasoningContent, '先检查角色记忆。');
    expect(persistedMessages.last.reasoningCollapsed, isFalse);

    client.emitUsage(promptTokens: 12, completionTokens: 4, totalTokens: 16);
    client.finish();
    await pending;

    final finalMessages =
        repository.sandboxes.single.conversations.single.messages;
    expect(finalMessages.last.reasoningCollapsed, isTrue);
    expect(finalMessages.last.totalTokens, 16);
    expect(finalMessages.last.usageEstimated, isFalse);
    expect(controller.realApiUsageTokens, 16);
    expect(controller.estimatedUsageTokens, 0);
  });

  test(
    'streaming without usage is kept out of real api usage totals',
    () async {
      final repository = FakeNovelAgentRepository();
      final client = _ManualStreamClient();
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(httpClient: client),
        promptCompiler: const PromptCompiler(recentMessageLimit: 8),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
          stream: true,
        ),
      );

      await controller.load();
      final pending = controller.sendMessage('开始无 usage 流式生成');
      await client.requestStarted.future;

      client.emitText('没有 usage 的回复');
      client.finish();
      await pending;

      final assistant = controller.messages.last;
      expect(assistant.role, ChatRole.assistant);
      expect(assistant.content, '没有 usage 的回复');
      expect(assistant.usageEstimated, isTrue);
      expect(assistant.totalTokens, greaterThan(0));
      expect(controller.realApiUsageTokens, 0);
      expect(controller.apiUsageTokens, 0);
      expect(controller.estimatedUsageTokens, assistant.totalTokens);
    },
  );

  test('context message limit controls prompt messages and estimate', () async {
    final repository = FakeNovelAgentRepository();
    Map<String, dynamic>? requestBody;
    final controller = NovelAgentController(
      repository: repository,
      client: OpenAiChatClient(
        httpClient: MockClient((request) async {
          requestBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            '{"choices":[{"message":{"content":"收到"}}],"usage":{"prompt_tokens":20,"completion_tokens":2,"total_tokens":22}}',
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
        contextMessageLimit: 2,
      ),
    );
    await controller.load();
    controller.loadSeedData(
      world: const WorldBible(title: '测试世界', summary: ''),
      characters: const [],
      memories: const [],
      messages: const [
        ChatMessage(role: ChatRole.user, content: '旧一'),
        ChatMessage(role: ChatRole.assistant, content: '旧二'),
        ChatMessage(role: ChatRole.user, content: '保留一'),
        ChatMessage(role: ChatRole.assistant, content: '保留二'),
      ],
    );
    final before = controller.currentContextEstimateTokens;

    await controller.sendMessage('最新');

    final messages = requestBody!['messages'] as List<dynamic>;
    final contents = messages.map((item) => item['content']).join('\n');
    expect(contents, isNot(contains('旧一')));
    expect(contents, isNot(contains('旧二')));
    expect(contents, contains('保留一'));
    expect(contents, contains('保留二'));
    expect(contents, contains('最新'));
    expect(controller.currentContextEstimateTokens, lessThan(before + 500));
  });

  test(
    'recoverInterruptedGeneration resumes a persisted pending reply',
    () async {
      final repository = FakeNovelAgentRepository();
      final now = DateTime(2026, 5, 31);
      const userMessage = ChatMessage(
        id: 'user-pending-1',
        role: ChatRole.user,
        content: '后台时这条生成断了',
        createdAt: null,
      );
      repository.settings = const AppSettings(activeSandboxId: 'sandbox-1');
      repository.sandboxes = [
        Sandbox(
          id: 'sandbox-1',
          name: '后台恢复沙盒',
          providerConfig: const ProviderConfig(
            baseUrl: 'https://api.example.com/v1',
            apiKey: 'test-key',
            model: 'gpt-5.5',
            stream: false,
          ),
          userProfile: const UserProfile(name: '我'),
          world: const WorldBible(title: '后台世界', summary: '恢复测试'),
          characters: const [],
          memories: const [],
          conversations: [
            Conversation(
              id: 'conversation-1',
              name: '主线',
              messages: [userMessage],
              createdAt: now,
              updatedAt: now,
            ),
          ],
          activeConversationId: 'conversation-1',
          createdAt: now,
          updatedAt: now,
        ),
      ];
      repository.pendingGeneration = const PendingGeneration(
        sandboxId: 'sandbox-1',
        conversationId: 'conversation-1',
        userMessageId: 'user-pending-1',
        userContent: '后台时这条生成断了',
      );
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            return http.Response(
              '{"choices":[{"message":{"content":"恢复后的回复"}}]}',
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
      await controller.recoverInterruptedGeneration();

      expect(controller.messages.last.role, ChatRole.assistant);
      expect(controller.messages.last.content, '恢复后的回复');
      expect(repository.pendingGeneration, isNull);
    },
  );
}

class _ManualStreamClient extends http.BaseClient {
  final requestStarted = Completer<void>();
  final _stream = StreamController<List<int>>();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!requestStarted.isCompleted) {
      requestStarted.complete();
    }
    return http.StreamedResponse(_stream.stream, 200);
  }

  void emitText(String text) {
    final payload = jsonEncode({
      'choices': [
        {
          'delta': {'content': text},
        },
      ],
    });
    _stream.add(utf8.encode('data: $payload\n\n'));
  }

  void emitReasoning(String text) {
    final payload = jsonEncode({
      'choices': [
        {
          'delta': {'reasoning_content': text},
        },
      ],
    });
    _stream.add(utf8.encode('data: $payload\n\n'));
  }

  void emitUsage({
    required int promptTokens,
    required int completionTokens,
    required int totalTokens,
  }) {
    final payload = jsonEncode({
      'choices': [],
      'usage': {
        'prompt_tokens': promptTokens,
        'completion_tokens': completionTokens,
        'total_tokens': totalTokens,
      },
    });
    _stream.add(utf8.encode('data: $payload\n\n'));
  }

  void finish() {
    _stream.add(utf8.encode('data: [DONE]\n\n'));
    unawaited(_stream.close());
  }
}

class _ControlledFailingStreamClient extends OpenAiChatClient {
  final started = Completer<void>();
  final _failure = Completer<Object>();

  @override
  Stream<ChatStreamEvent> completeStream({
    required ProviderConfig config,
    required PromptPack pack,
  }) async* {
    if (!started.isCompleted) {
      started.complete();
    }
    throw await _failure.future;
  }

  void failWith(Object error) {
    if (!_failure.isCompleted) {
      _failure.complete(error);
    }
  }
}

class _CountingRepository extends FakeNovelAgentRepository {
  int loadConversationMessagesCalls = 0;
  int saveAppSettingsCalls = 0;
  int saveSandboxesCalls = 0;
  int saveMessagesCalls = 0;
  int saveMemoriesCalls = 0;
  int saveWorldBibleCalls = 0;
  int saveCharactersCalls = 0;
  int saveUserProfileCalls = 0;

  @override
  Future<List<ChatMessage>> loadConversationMessages(
    String sandboxId,
    String conversationId,
  ) async {
    loadConversationMessagesCalls++;
    return super.loadConversationMessages(sandboxId, conversationId);
  }

  @override
  Future<void> saveAppSettings(AppSettings value) async {
    saveAppSettingsCalls++;
    await super.saveAppSettings(value);
  }

  @override
  Future<void> saveSandboxes(List<Sandbox> value) async {
    saveSandboxesCalls++;
    await super.saveSandboxes(value);
  }

  @override
  Future<void> saveMessages(List<ChatMessage> value) async {
    saveMessagesCalls++;
    await super.saveMessages(value);
  }

  @override
  Future<void> saveMemories(List<MemoryItem> value) async {
    saveMemoriesCalls++;
    await super.saveMemories(value);
  }

  @override
  Future<void> saveWorldBible(WorldBible value) async {
    saveWorldBibleCalls++;
    await super.saveWorldBible(value);
  }

  @override
  Future<void> saveCharacters(List<CharacterCard> value) async {
    saveCharactersCalls++;
    await super.saveCharacters(value);
  }

  @override
  Future<void> saveUserProfile(UserProfile value) async {
    saveUserProfileCalls++;
    await super.saveUserProfile(value);
  }
}

const _cloudIronWingCase = '''
# 测试用例：云城铁翼（纯文本版）

## 世界观一句话概括
漂浮在云端的蒸汽机械城市，义体改造者与纯人类的矛盾日益激化

## 世界观名称
云城铁翼

## 世界基本设定
地表因大灾变沦为毒雾笼罩的废土，人类文明仅存于七座悬浮于万米高空的蒸汽机械城市。城市依靠巨大的蒸汽引擎和反重力核心维持运转，金属管道与齿轮构成了城市的血管与骨骼。

## 关键历史事件
1. 大灾变第37年，第一座浮空城"天穹"建成
2. 义体改造技术诞生，迅速成为生存必需品
3. 纯人类议会颁布《义体限制法案》
4. 铁翼反抗军在下层城区成立

## 力量体系
力量来源于蒸汽机械技术与生物义体的结合。改造程度越高，能力越强，但也越容易失去人性。纯人类则掌握着核心能源和政治权力，通过科技压制改造者。

## 社会结构
社会分为三层：上层是纯人类贵族和议会成员，居住在阳光充足的顶层；中层是技术工人和普通市民；下层是重度义体改造者和贫民，生活在阴暗潮湿的管道区。

## 核心角色
### 角色一：凌
- 性别：女
- 年龄：24岁
- 身份：铁翼反抗军侦察兵
- 外貌：短发利落，左眼替换为机械义眼，右臂是可变形的蒸汽机械臂，常穿深色工装裤和防风外套
- 性格：冷静果断，警惕性高，外冷内热
- 能力：机械义眼可进行热成像和夜视，机械臂能发射钩爪和短程蒸汽冲击
- 背景：父母因反抗《义体限制法案》被议会处决，她被反抗军收养，从小在管道区长大
- 目标：推翻纯人类议会的统治，为改造者争取平等权利

### 角色二：凯恩
- 性别：男
- 年龄：38岁
- 身份：纯人类议会安全部长
- 外貌：身材高大，面容冷峻，总是穿着笔挺的黑色制服，佩戴银色议会徽章
- 性格：冷酷无情，极端偏执，坚信纯人类才是人类文明的未来
- 能力：精通战术指挥和情报收集，掌握着城市最先进的安保系统
- 背景：出身贵族世家，弟弟在一次改造者袭击中身亡，从此对所有改造者怀有深仇大恨
- 目标：彻底消灭铁翼反抗军，将所有改造者驱逐出浮空城

### 角色三：艾拉
- 性别：女
- 年龄：19岁
- 身份：中立机械师
- 外貌：扎着双马尾，手上总是沾满机油，戴着一副护目镜，身上挂满了各种工具
- 性格：活泼开朗，好奇心强，对所有人都一视同仁
- 能力：天才机械师，能修理任何蒸汽机械和义体，甚至能进行非法的强化改造
- 背景：父母是著名的机械工程师，在一次引擎爆炸中去世，她继承了父母的修理铺
- 目标：打造出最完美的机械义体，让所有人都能平等地使用科技

## 用户初始设定
你是一名刚刚从地表乘坐走私飞艇来到天穹城的流浪者。飞艇降落在下层城区最混乱的黑市码头，你身上只有少量的蒸汽币和一个破旧的背包。不远处，一个穿着深色外套的年轻女子（凌）正在向你招手，似乎在等待着什么人。周围的街道上到处都是义体改造者和各种可疑的交易，空气中弥漫着机油和蒸汽的味道。
''';
