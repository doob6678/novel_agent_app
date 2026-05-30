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
{"choices":[{"message":{"content":"{\\"world\\":{\\"title\\":\\"边境领主\\",\\"summary\\":\\"主角经营边境领地并面对兽人和贵族。\\",\\"currentScene\\":\\"冬季征兵前夜\\",\\"narrativeBackground\\":\\"领地缺粮但铁矿尚可开采。\\",\\"rules\\":[\\"阵亡士兵不可复活\\"],\\"stateLedger\\":{\\"assets\\":[\\"银币120枚\\"],\\"forces\\":[\\"弓兵10名\\"],\\"casualties\\":[\\"阵亡2名\\"],\\"tasks\\":[\\"修复北墙\\"],\\"enemies\\":[\\"兽人斥候首领已死亡\\"]}},\\"userProfile\\":{\\"persona\\":\\"穿越领主\\",\\"status\\":\\"体质偏弱，正在恢复\\",\\"assets\\":\\"银币120枚，弓兵10名\\",\\"background\\":\\"来自现代的管理者\\"},\\"characters\\":[{\\"name\\":\\"艾琳\\",\\"role\\":\\"书记官\\",\\"voice\\":\\"克制准确\\",\\"goal\\":\\"维持账册\\",\\"status\\":\\"掌握粮仓缺口\\",\\"visibility\\":\\"public\\"}]}"}}]}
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
      expect(controller.world.stateLedger.assets, contains('银币120枚'));
      expect(controller.world.stateLedger.forces, contains('弓兵10名'));
      expect(controller.world.stateLedger.casualties, contains('阵亡2名'));
      expect(controller.world.stateLedger.tasks, contains('修复北墙'));
      expect(controller.world.stateLedger.enemies, contains('兽人斥候首领已死亡'));
      expect(controller.userProfile.assets, contains('弓兵10名'));
      expect(
        controller.characters.any((character) => character.name == '艾琳'),
        isTrue,
      );
      expect(repository.sandboxes.single.world.title, '边境领主');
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

    client.emitText('第一段已生成');
    await Future<void>.delayed(Duration.zero);

    final persistedMessages =
        repository.sandboxes.single.conversations.single.messages;
    expect(persistedMessages.last.role, ChatRole.assistant);
    expect(persistedMessages.last.content, '第一段已生成');

    client.finish();
    await pending;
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

  void finish() {
    _stream.add(utf8.encode('data: [DONE]\n\n'));
    unawaited(_stream.close());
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
