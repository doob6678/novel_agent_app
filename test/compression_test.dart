import 'dart:convert';
import 'dart:async';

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
    'manual compression writes summary memory and starts a fresh continuation',
    () async {
      final repository = FakeNovelAgentRepository();
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            return http.Response(
              '{"choices":[{"message":{"content":"公司现金流紧张，边境守军损失两人，领主决定先修粮仓。"}}]}',
              200,
              headers: const {'content-type': 'application/json'},
            );
          }),
        ),
        promptCompiler: const PromptCompiler(),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
          stream: false,
        ),
      );
      await controller.load();

      for (var i = 0; i < 16; i++) {
        await controller.sendLocalMessage('第 $i 轮：公司经营、边境领主、规则怪谈实体和兵种状态持续变化。');
      }

      await controller.compressConversation(force: true);

      expect(controller.memories, isNotEmpty);
      expect(controller.memories.last.status, MemoryStatus.approved);
      expect(controller.memories.last.text, contains('自动总结'));
      expect(controller.messages.length, greaterThan(1));
      expect(controller.messages.first.content, contains('之前对话已压缩为长期记忆'));
      expect(
        controller.messages.map((message) => message.content).join('\n'),
        contains('第 15 轮'),
      );
      expect(controller.currentConversation.summary, contains('自动总结'));
      expect(controller.currentConversation.compressedAt, isNotNull);
      expect(controller.currentConversation.lastCompressionMessageCount, 10);
      expect(
        controller.currentConversation.lastCompressionBeforeTokens,
        greaterThan(controller.currentConversation.lastCompressionAfterTokens),
      );
      expect(
        controller.currentConversation.lastCompressionAfterTokens,
        greaterThan(0),
      );
      expect(controller.currentConversation.compressionSegments, hasLength(1));
      expect(
        controller.currentConversation.compressionSegments.single.messageCount,
        10,
      );
      expect(
        controller.currentConversation.compressionSegments.single.messageCount +
            controller.messages.skip(1).length,
        16,
      );
      expect(repository.sandboxes.single.conversations.length, 2);
      final currentStoredConversation = repository
          .sandboxes
          .single
          .conversations
          .singleWhere(
            (conversation) =>
                conversation.id == controller.currentConversationId,
          );
      expect(
        currentStoredConversation.messages.length,
        controller.messages.length,
      );
      expect(currentStoredConversation.compressionSegments, hasLength(1));
      final archivedConversation = repository.sandboxes.single.conversations
          .firstWhere(
            (conversation) =>
                conversation.id != controller.currentConversationId,
          );
      expect(archivedConversation.messages, hasLength(10));
      expect(
        archivedConversation.messages.length +
            controller.messages.skip(1).length,
        16,
      );
    },
  );

  test('manual compression draft can be edited before applying', () async {
    final repository = FakeNovelAgentRepository();
    final digest = jsonEncode({
      'memorySummary': '模型草稿摘要。',
      'worldSummary': '模型世界。',
      'currentScene': '模型场景。',
      'naturalBackground': '模型背景。',
      'worldFacts': ['旧事实'],
      'userStatus': '旧状态',
      'userAssets': '旧资产',
      'userBackground': '旧背景',
      'activeCharacterStatus': '旧角色状态',
    });
    final controller = NovelAgentController(
      repository: repository,
      client: OpenAiChatClient(
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': digest},
                },
              ],
            }),
            200,
            headers: const {'content-type': 'application/json'},
          );
        }),
      ),
      promptCompiler: const PromptCompiler(),
      memoryExtractor: MemoryExtractor(),
      initialConfig: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'gpt-5.5',
        stream: false,
      ),
    );
    await controller.load();
    for (var i = 0; i < 12; i++) {
      await controller.sendLocalMessage('第 $i 轮：需要压缩但先给用户编辑。');
    }

    final draft = await controller.prepareCompressionDraft(force: true);
    expect(draft, isNotNull);
    expect(draft!.memorySummary, '模型草稿摘要。');

    await controller.applyCompressionDraft(
      draft.copyWith(
        memorySummary: '用户校正后的长期记忆。',
        worldFacts: ['用户确认事实A', '用户确认事实B'],
        userAssets: '银币200枚。',
      ),
    );

    expect(controller.memories.last.text, '用户校正后的长期记忆。');
    expect(controller.currentConversation.summary, '用户校正后的长期记忆。');
    expect(controller.world.stateLedger.facts, contains('用户确认事实A'));
    expect(controller.userProfile.assets, '银币200枚。');
  });

  test(
    'compression updates world background, world facts, user state, and character status',
    () async {
      final repository = FakeNovelAgentRepository();
      final digest = jsonEncode({
        'memorySummary': '自动总结：用户获得三枚银币，林鸦受伤但确认黑塔线索。',
        'worldSummary': '雾都边境进入黑塔调查阶段。',
        'currentScene': '黑塔下的雨夜。',
        'naturalBackground': '煤雾、旧神遗迹和边境哨兵传闻交织。',
        'userStatus': '扮演边境士兵，体质偏敏捷，左臂擦伤。',
        'userAssets': '三枚银币、一把短刀、半袋干粮。',
        'userBackground': '从外城巡逻队调入黑塔案。',
        'activeCharacterStatus': '林鸦确认黑塔线索，脸色发白，仍保持侦探身份。',
        'characterStatuses': {'c1': '林鸦确认黑塔线索，脸色发白。'},
        'stateLedger': {
          'assets': ['银币120枚', '短刀1把'],
          'forces': ['弓兵10名'],
          'casualties': ['阵亡2名'],
          'tasks': ['调查黑塔债务'],
          'enemies': ['灰牙兽人首领死亡'],
        },
      });
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': digest},
                  },
                ],
              }),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }),
        ),
        promptCompiler: const PromptCompiler(),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
          stream: false,
        ),
      );
      await controller.load();

      for (var i = 0; i < 8; i++) {
        await controller.sendLocalMessage('第 $i 轮：用户获得银币，林鸦发现黑塔线索。');
      }

      await controller.compressConversation(force: true);

      expect(controller.world.summary, contains('黑塔调查'));
      expect(controller.world.currentScene, '黑塔下的雨夜。');
      expect(controller.world.narrativeBackground, contains('煤雾'));
      expect(controller.userProfile.status, contains('边境士兵'));
      expect(controller.userProfile.assets, contains('三枚银币'));
      expect(controller.userProfile.background, contains('外城巡逻队'));
      expect(controller.characters.single.status, contains('黑塔线索'));
      expect(controller.memories.last.text, contains('用户获得三枚银币'));
      expect(controller.world.stateLedger.facts, contains('银币120枚'));
      expect(controller.world.stateLedger.facts, contains('弓兵10名'));
      expect(controller.world.stateLedger.facts, contains('阵亡2名'));
      expect(controller.world.stateLedger.facts, contains('调查黑塔债务'));
      expect(controller.world.stateLedger.facts, contains('灰牙兽人首领死亡'));
    },
  );

  test(
    'compression distributes saved state into world user and character memories',
    () async {
      final repository = FakeNovelAgentRepository();
      final digest = jsonEncode({
        'memorySummary': '自动总结：黑塔债务、用户伤势和林鸦状态都已更新。',
        'worldSummary': '雾都边境进入黑塔债务调查阶段。',
        'currentScene': '黑塔下的雨夜。',
        'naturalBackground': '煤雾、债务契约和旧神遗迹交织。',
        'worldFacts': ['黑塔债务与旧神契约有关。', '灰牙兽人首领已经死亡。'],
        'userStatus': '用户左臂擦伤，体质偏敏捷。',
        'userAssets': '三枚银币、一把短刀。',
        'userBackground': '用户从外城巡逻队调入黑塔案。',
        'activeCharacterStatus': '林鸦脸色发白，但确认黑塔债务线索。',
        'characterStatuses': {'c1': '林鸦脸色发白，但确认黑塔债务线索。'},
      });
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': digest},
                  },
                ],
              }),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }),
        ),
        promptCompiler: const PromptCompiler(),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
          stream: false,
        ),
      );
      await controller.load();

      for (var i = 0; i < 8; i++) {
        await controller.sendLocalMessage('第 $i 轮：黑塔债务、用户伤势和林鸦状态需要分开记忆。');
      }

      await controller.compressConversation(force: true);

      expect(
        controller.memories.where(
          (memory) => memory.target == MemoryTarget.world,
        ),
        isNotEmpty,
      );
      expect(
        controller.memories.where(
          (memory) => memory.target == MemoryTarget.user,
        ),
        isNotEmpty,
      );
      expect(
        controller.memories.where(
          (memory) =>
              memory.target == MemoryTarget.character &&
              memory.targetId == 'c1',
        ),
        isNotEmpty,
      );
      expect(
        controller.memories
            .where((memory) => memory.target == MemoryTarget.world)
            .map((memory) => memory.text)
            .join('\n'),
        contains('旧神契约'),
      );
      expect(
        controller.memories
            .where((memory) => memory.target == MemoryTarget.user)
            .map((memory) => memory.text)
            .join('\n'),
        contains('三枚银币'),
      );
      expect(
        controller.memories
            .where((memory) => memory.target == MemoryTarget.character)
            .map((memory) => memory.text)
            .join('\n'),
        contains('林鸦脸色发白'),
      );
      expect(
        repository.sandboxes.single.memories,
        hasLength(controller.memories.length),
      );
    },
  );

  test(
    'compression can create newly discovered characters from model digest',
    () async {
      final repository = FakeNovelAgentRepository();
      final digest = jsonEncode({
        'memorySummary': '自动总结：规则怪谈实体白伞人出现并可沟通。',
        'worldSummary': '雾都边境出现可沟通规则实体。',
        'currentScene': '雨巷尽头。',
        'naturalBackground': '规则怪谈开始侵入边境城。',
        'userStatus': '保持警戒。',
        'userAssets': '短刀。',
        'userBackground': '边境巡逻者。',
        'activeCharacterStatus': '林鸦追踪白伞人。',
        'characterStatuses': {'c1': '林鸦追踪白伞人。'},
        'newCharacters': [
          {
            'id': 'entity-white-umbrella',
            'name': '白伞人',
            'role': '可沟通规则实体',
            'voice': '缓慢、重复禁忌词',
            'goal': '交换通行规则',
            'status': '站在雨巷尽头，不能被直视三秒',
            'visibility': 'public',
          },
        ],
      });
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': digest},
                  },
                ],
              }),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }),
        ),
        promptCompiler: const PromptCompiler(),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
          stream: false,
        ),
      );
      await controller.load();

      for (var i = 0; i < 8; i++) {
        await controller.sendLocalMessage('第 $i 轮：白伞人出现，可能可以沟通。');
      }

      await controller.compressConversation(force: true);

      final created = controller.characters.singleWhere(
        (character) => character.id == 'entity-white-umbrella',
      );
      expect(created.name, '白伞人');
      expect(created.role, contains('规则实体'));
      expect(
        repository.sandboxes.single.characters.map(
          (character) => character.name,
        ),
        contains('白伞人'),
      );
    },
  );

  test(
    'compression repairs invalid json and still creates discovered characters',
    () async {
      final repository = FakeNovelAgentRepository();
      var callCount = 0;
      final repaired = jsonEncode({
        'memorySummary': '自动总结：库珀斯叔叔的领地被确认。',
        'worldSummary': '沙堡之影的边境领地关系被补充。',
        'newCharacters': [
          {
            'id': 'lord-coopers',
            'name': '库珀斯叔叔',
            'role': '远房叔叔与邻近领主',
            'voice': '稳重、带贵族腔调',
            'goal': '守住石脊高原领地',
            'status': '拥有两座城堡、三条溪流和两百名轻骑兵',
            'visibility': 'public',
          },
        ],
      });
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            callCount++;
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            final messages = body['messages'] as List<dynamic>;
            final content = messages.last['content'] as String;
            if (callCount == 1) {
              expect(content, contains('fullCurrentSegment'));
              expect(content, contains('库珀斯叔叔'));
              return http.Response(
                '{"choices":[{"message":{"content":"自动总结：{ \\"memorySummary\\": \\"坏 JSON\\", "}}]}',
                200,
                headers: const {'content-type': 'application/json'},
              );
            }
            expect(content, contains('invalidOutput'));
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': repaired},
                  },
                ],
              }),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }),
        ),
        promptCompiler: const PromptCompiler(),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
          stream: false,
        ),
      );
      await controller.load();

      for (var i = 0; i < 14; i++) {
        await controller.sendLocalMessage('旧任务 $i：经营沙堡。');
      }
      await controller.sendLocalMessage('新任务：调查库珀斯叔叔的石脊高原领地。');

      await controller.compressConversation(force: true);

      expect(callCount, 2);
      expect(controller.memories.last.text, contains('库珀斯叔叔'));
      expect(
        controller.characters.map((character) => character.name),
        contains('库珀斯叔叔'),
      );
      expect(controller.currentConversation.summary, isNot(contains('{')));
    },
  );

  test(
    'compression repairs plain prose output so discovered people become roles',
    () async {
      final repository = FakeNovelAgentRepository();
      var callCount = 0;
      final repaired = jsonEncode({
        'memorySummary': '自动总结：库伯特叔叔被确认是邻近绿洲的旧男爵。',
        'newCharacters': [
          {
            'id': 'uncle-kubert',
            'name': '库伯特叔叔',
            'role': '邻近绿洲旧男爵',
            'voice': '粗哑、带酒意',
            'goal': '维持旧领地的影响力',
            'status': '尚未与用户直接见面，只在谈话中被提及',
            'visibility': 'limited',
            'canChat': false,
            'chatLockedReason': '只在对话中被提及，当前没有见面。',
          },
        ],
      });
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            callCount++;
            if (callCount == 1) {
              return http.Response(
                '{"choices":[{"message":{"content":"自动总结：阿来提到库伯特叔叔欠马库斯一瓶月光酒。"}}]}',
                200,
                headers: const {'content-type': 'application/json'},
              );
            }
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': repaired},
                  },
                ],
              }),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }),
        ),
        promptCompiler: const PromptCompiler(),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
          stream: false,
        ),
      );
      await controller.load();
      for (var i = 0; i < 8; i++) {
        await controller.sendLocalMessage('第 $i 轮：阿来提到库伯特叔叔。');
      }

      await controller.compressConversation(force: true);

      expect(callCount, 2);
      final kubert = controller.characters.singleWhere(
        (character) => character.name == '库伯特叔叔',
      );
      expect(kubert.canChat, isFalse);
      expect(kubert.chatLockedReason, contains('没有见面'));
      expect(controller.memories.last.text, contains('库伯特叔叔'));
    },
  );

  test(
    'compression updates existing characters from characterUpdates even when name is omitted and falls back from locked active character',
    () async {
      final repository = FakeNovelAgentRepository();
      final digest = jsonEncode({
        'memorySummary': '自动总结：林鸦确认前线状态变化，陆沉继续待命。',
        'characterUpdates': [
          {
            'id': 'c1',
            'role': '边境侦探兼情报联络人',
            'status': '已离开前线，转为暗线支援。',
            'canChat': false,
            'chatLockedReason': '已离开当前区域，暂时不能直接沟通。',
          },
        ],
      });
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': digest},
                  },
                ],
              }),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }),
        ),
        promptCompiler: const PromptCompiler(),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
          stream: false,
        ),
      );
      await controller.load();
      controller.loadSeedData(
        world: const WorldBible(title: '雾都边境', summary: '蒸汽城邦与旧神遗迹并存。'),
        userProfile: const UserProfile(name: '杜白'),
        characters: const [
          CharacterCard(
            id: 'c1',
            name: '林鸦',
            role: '边境侦探',
            voice: '冷静',
            goal: '查案',
            status: '待命',
          ),
          CharacterCard(
            id: 'c2',
            name: '陆沉',
            role: '医疗支援者',
            voice: '温和',
            goal: '救治伤员',
            status: '在黑市码头待命',
          ),
        ],
        memories: const [],
        messages: [
          for (var i = 0; i < 6; i++)
            ChatMessage(role: ChatRole.user, content: '第 $i 轮：林鸦与陆沉协作推进线索。'),
        ],
      );
      controller.selectActiveCharacter('c1');

      await controller.compressConversation(force: true);

      expect(controller.characters, hasLength(2));
      final ling = controller.characters.singleWhere((item) => item.id == 'c1');
      expect(ling.name, '林鸦');
      expect(ling.role, '边境侦探兼情报联络人');
      expect(ling.status, '已离开前线，转为暗线支援。');
      expect(ling.canChat, isFalse);
      expect(ling.chatLockedReason, '已离开当前区域，暂时不能直接沟通。');

      expect(controller.activeCharacterId, 'c2');
      expect(
        controller.characters.where((item) => item.id == 'c1'),
        hasLength(1),
      );
    },
  );

  test(
    'compression merges discovered character aliases instead of duplicating roles',
    () async {
      final repository = FakeNovelAgentRepository();
      final digest = jsonEncode({
        'memorySummary': '自动总结：陆医生确认黑市码头的伤员情况。',
        'newCharacters': [
          {
            'id': 'doctor-lu',
            'name': '陆医生',
            'aliases': ['Lu Chen', '陆沉'],
            'role': '医疗支援者',
            'voice': '温和',
            'goal': '救治伤员',
            'status': '正在黑市码头处理伤员',
            'visibility': 'limited',
          },
        ],
      });
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': digest},
                  },
                ],
              }),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }),
        ),
        promptCompiler: const PromptCompiler(),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
          stream: false,
        ),
      );
      await controller.load();
      controller.loadSeedData(
        world: const WorldBible(title: '云城铁翼', summary: ''),
        characters: const [
          CharacterCard(
            id: 'luchen',
            name: '陆沉',
            aliases: ['Lu Chen'],
            role: '医生',
            voice: '温和',
            goal: '治疗改造者',
            status: '在修理铺待命',
          ),
        ],
        memories: const [],
        messages: [
          for (var i = 0; i < 6; i++)
            const ChatMessage(role: ChatRole.user, content: '陆医生正在检查伤员。'),
        ],
      );

      await controller.compressConversation(force: true);

      expect(controller.characters, hasLength(1));
      final luChen = controller.characters.single;
      expect(luChen.id, 'luchen');
      expect(luChen.name, '陆沉');
      expect(luChen.aliases, containsAll(['Lu Chen', '陆医生']));
      expect(luChen.status, contains('伤员'));
    },
  );

  test('compression exposes streamed preview before it finishes', () async {
    final repository = FakeNovelAgentRepository();
    final client = _ManualCompressionStreamClient();
    final controller = NovelAgentController(
      repository: repository,
      client: client,
      promptCompiler: const PromptCompiler(),
      memoryExtractor: MemoryExtractor(),
      initialConfig: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'gpt-5.5',
        stream: true,
      ),
    );
    await controller.load();
    for (var i = 0; i < 10; i++) {
      await controller.sendLocalMessage('第 $i 轮：压缩时需要实时预览。');
    }

    final pending = controller.prepareCompressionDraft(force: true);
    await client.started.future;

    expect(controller.isCompressing, isTrue);
    expect(controller.compressionPreview, isEmpty);

    client.emitDelta('{"memorySummary":"自动总结：');
    await Future<void>.delayed(Duration.zero);

    expect(controller.compressionPreview, contains('自动总结：'));

    client.emitDelta('压缩中实时预览。","worldSummary":"世界摘要"}');
    client.finish();
    final draft = await pending;

    expect(draft, isNotNull);
    expect(controller.compressionPreview, contains('压缩中实时预览'));
    expect(controller.isCompressing, isFalse);
  });

  test(
    'threshold compression triggers when conversation estimate crosses configured limit',
    () async {
      final repository = FakeNovelAgentRepository();
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            return http.Response(
              '{"choices":[{"message":{"content":"阈值压缩摘要。"}}]}',
              200,
              headers: const {'content-type': 'application/json'},
            );
          }),
        ),
        promptCompiler: const PromptCompiler(),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
          stream: false,
          summaryThresholdTokens: 80,
        ),
      );
      await controller.load();

      for (var i = 0; i < 5; i++) {
        await controller.sendLocalMessage('铺垫 $i：边境领主已经登记了十名弓手和三名阵亡士兵。');
      }
      await controller.sendMessage(
        List.filled(8, '继续记录：粮仓、敌人、贵族关系、规则实体全部要保持一致。').join(),
      );

      expect(
        controller.memories.any((memory) => memory.text.contains('自动总结')),
        true,
      );
      expect(controller.currentConversation.summary, contains('自动总结'));
    },
  );

  test(
    '70k threshold compresses a large 200k-character conversation snapshot',
    () async {
      final repository = FakeNovelAgentRepository();
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            return http.Response(
              '{"choices":[{"message":{"content":"70k门限摘要：公司现金、规则实体、边境兵种、敌人击杀和贵族关系已归档。"}}]}',
              200,
              headers: const {'content-type': 'application/json'},
            );
          }),
        ),
        promptCompiler: const PromptCompiler(),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
          stream: false,
          summaryThresholdTokens: 70000,
        ),
      );
      await controller.load();

      final block = List.filled(
        500,
        '公司现金流、规则怪谈实体、边境领主兵种、种族、贵族敌人、阵亡记录、资产计划必须保持一致。',
      ).join();
      for (var i = 0; i < 10; i++) {
        await controller.sendLocalMessage('长上下文轮次 $i：$block');
      }

      expect(
        controller.messages
            .map((message) => message.content.length)
            .reduce((a, b) => a + b),
        greaterThan(200000),
      );

      await controller.compressConversation();

      expect(controller.memories.last.text, contains('70k门限摘要'));
      expect(controller.messages.length, lessThan(10));
      expect(controller.currentConversation.summary, contains('70k门限摘要'));
    },
  );

  test(
    'compression ignores duplicate requests while one compression is running',
    () async {
      final repository = FakeNovelAgentRepository();
      final requestStarted = Completer<void>();
      final releaseResponse = Completer<void>();
      var callCount = 0;
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            callCount++;
            if (!requestStarted.isCompleted) {
              requestStarted.complete();
            }
            await releaseResponse.future;
            return http.Response(
              '{"choices":[{"message":{"content":"防重入压缩摘要。"}}]}',
              200,
              headers: const {'content-type': 'application/json'},
            );
          }),
        ),
        promptCompiler: const PromptCompiler(),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
          stream: false,
        ),
      );
      await controller.load();
      for (var i = 0; i < 16; i++) {
        await controller.sendLocalMessage('第 $i 轮：边境兵种、资产和敌人状态需要压缩。');
      }

      final first = controller.compressConversation(force: true);
      await requestStarted.future;
      expect(controller.isCompressing, isTrue);

      await controller.sendMessage('压缩中不应发送出去');
      expect(
        controller.messages.any((message) => message.content == '压缩中不应发送出去'),
        isFalse,
      );

      await controller.compressConversation(force: true);
      expect(callCount, 1);

      releaseResponse.complete();
      await first;

      expect(controller.isCompressing, isFalse);
      expect(controller.memories.last.text, contains('防重入压缩摘要'));
    },
  );

  test(
    'compression filters sentence fragments and weak character candidates',
    () async {
      final repository = FakeNovelAgentRepository();
      final digest = jsonEncode({
        'memorySummary': '自动总结：本段只有阿来、林雅和马库斯的场景推进，没有确认新增人物。',
        'worldSummary': '绿洲酒馆的争执继续。',
        'currentScene': '酒馆后门。',
        'newCharacters': [
          {
            'id': 'bad-phrase-1',
            'name': '什么尊贵',
            'role': '压缩中发现的相关人物',
            'status': '从压缩对话中提到，细节待确认。',
            'chatLockedReason': '压缩中仅被提到，用户没有见面，也未确认可直接沟通。',
          },
          {
            'id': 'bad-phrase-2',
            'name': '既然阿来',
            'role': '相关人物',
            'status': '从压缩对话中提到，细节待确认。',
            'chatLockedReason': '压缩中仅被提到，用户没有见面，也未确认可直接沟通。',
          },
          {
            'id': 'bad-phrase-3',
            'name': '对那些文书',
            'role': '相关人物',
            'status': '从压缩对话中提到，细节待确认。',
            'chatLockedReason': '压缩中仅被提到，用户没有见面，也未确认可直接沟通。',
          },
          {
            'id': 'weak-uncle',
            'name': '库伯特叔叔',
            'role': '压缩中发现的相关人物',
            'status': '从压缩对话中提到，细节待确认。',
            'chatLockedReason': '压缩中仅被提到，用户没有见面，也未确认可直接沟通。',
          },
        ],
      });
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': digest},
                  },
                ],
              }),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }),
        ),
        promptCompiler: const PromptCompiler(),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
          stream: false,
        ),
      );
      await controller.load();
      final initialNames = controller.characters
          .map((character) => character.name)
          .toSet();
      for (var i = 0; i < 8; i++) {
        await controller.sendLocalMessage('第 $i 轮：什么尊贵、既然阿来、对那些文书都只是句子碎片。');
      }

      final draft = await controller.prepareCompressionDraft(force: true);
      expect(draft, isNotNull);
      expect(draft!.newCharacters, isEmpty);

      await controller.applyCompressionDraft(draft);

      expect(
        controller.characters.map((character) => character.name).toSet(),
        initialNames,
      );
    },
  );
}

class _ManualCompressionStreamClient extends OpenAiChatClient {
  final started = Completer<void>();
  final _controller = StreamController<ChatStreamEvent>();

  @override
  Stream<ChatStreamEvent> completeStream({
    required ProviderConfig config,
    required PromptPack pack,
  }) async* {
    if (!started.isCompleted) {
      started.complete();
    }
    yield* _controller.stream;
  }

  void emitDelta(String text) {
    _controller.add(ChatStreamEvent(delta: text));
  }

  void finish() {
    _controller.close();
  }
}
