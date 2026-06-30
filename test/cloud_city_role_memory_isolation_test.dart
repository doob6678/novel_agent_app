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
import 'fixtures/cloud_city_iron_wings.dart';

void main() {
  NovelAgentController buildController({
    required FakeNovelAgentRepository repository,
    required http.Client httpClient,
  }) {
    return NovelAgentController(
      repository: repository,
      client: OpenAiChatClient(httpClient: httpClient),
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

  List<ChatMessage> cloudCityRounds() {
    return const [
      ChatMessage(role: ChatRole.user, content: '凌把我带进管道区，告诉我避开议会巡逻。'),
      ChatMessage(role: ChatRole.assistant, content: '凌压低声音，示意你藏好破旧背包。'),
      ChatMessage(role: ChatRole.user, content: '我答应帮凌把钩爪模块送到修理铺。'),
      ChatMessage(role: ChatRole.assistant, content: '凌只把备用暗号告诉了你：铁翼不落。'),
      ChatMessage(role: ChatRole.user, content: '凯恩正在上层城区排查反抗军线索。'),
      ChatMessage(role: ChatRole.assistant, content: '安全部长凯恩命令封锁三号升降井。'),
      ChatMessage(role: ChatRole.user, content: '艾拉在修理铺测试蒸汽义体，暂时保持中立。'),
      ChatMessage(role: ChatRole.assistant, content: '艾拉提醒你别让议会看到非法强化接口。'),
      ChatMessage(role: ChatRole.user, content: '凌决定今晚带我穿过黑市码头的废弃管道。'),
      ChatMessage(role: ChatRole.assistant, content: '凌的机械义眼闪过热成像光点。'),
    ];
  }

  test('cloud city fixture keeps role memories isolated when switching speakers', () {
    expect(cloudCityIronWingsPlainText, contains('云城铁翼'));
    expect(cloudCityIronWingsPlainText, contains('凌'));
    expect(cloudCityIronWingsPlainText, contains('凯恩'));
    expect(cloudCityIronWingsPlainText, contains('艾拉'));

    final memories = const [
      MemoryItem(
        id: 'ling-secret',
        text: '凌只告诉用户备用暗号是铁翼不落。',
        target: MemoryTarget.character,
        targetId: 'ling',
        status: MemoryStatus.approved,
      ),
      MemoryItem(
        id: 'kane-secret',
        text: '凯恩掌握三号升降井的封锁令。',
        target: MemoryTarget.character,
        targetId: 'kane',
        status: MemoryStatus.approved,
      ),
      MemoryItem(
        id: 'world-fact',
        text: '七座浮空城依靠反重力核心维持运转。',
        target: MemoryTarget.world,
        status: MemoryStatus.approved,
      ),
    ];
    final compiler = const PromptCompiler(recentMessageLimit: 6);

    final lingPack = compiler.compile(
      userProfile: cloudCityUser,
      activeCharacterId: 'ling',
      world: cloudCityWorld,
      characters: cloudCityCharacters,
      memories: memories,
      messages: cloudCityRounds(),
      latestUserMessage: '凌还记得什么？',
    );
    expect(lingPack.systemPrompt, contains('凌只告诉用户备用暗号'));
    expect(lingPack.systemPrompt, contains('七座浮空城依靠反重力核心'));
    expect(lingPack.systemPrompt, isNot(contains('凯恩掌握三号升降井')));
    expect(lingPack.systemPrompt, isNot(contains('安全部长')));

    final kanePack = compiler.compile(
      userProfile: cloudCityUser,
      activeCharacterId: 'kane',
      world: cloudCityWorld,
      characters: cloudCityCharacters,
      memories: memories,
      messages: cloudCityRounds(),
      latestUserMessage: '凯恩开始追捕。',
    );
    expect(kanePack.systemPrompt, contains('凯恩掌握三号升降井'));
    expect(kanePack.systemPrompt, contains('七座浮空城依靠反重力核心'));
    expect(kanePack.systemPrompt, isNot(contains('凌只告诉用户备用暗号')));
    expect(kanePack.systemPrompt, isNot(contains('铁翼反抗军侦察兵')));
  });

  test(
    'cloud city compression applies prepared draft to original role after role switch',
    () async {
      final repository = FakeNovelAgentRepository();
      final digest = jsonEncode({
        'memorySummary': '自动总结：凌与用户确认备用暗号“铁翼不落”，并约定从废弃管道潜入。',
        'worldSummary': '云城铁翼的下层黑市码头进入议会封锁阶段。',
        'currentScene': '天穹城下层黑市码头的废弃管道口。',
        'naturalBackground': '蒸汽、机油味和义体改造者的脚步声混在一起。',
        'worldFacts': ['七座浮空城依靠反重力核心维持运转。', '三号升降井被议会临时封锁。'],
        'userStatus': '流浪者正在协助凌避开议会巡逻。',
        'userAssets': '少量蒸汽币、破旧背包、钩爪模块。',
        'activeCharacterStatus': '凌已把备用暗号“铁翼不落”告诉用户，准备带路穿过废弃管道。',
        'characterStatuses': {
          'ling': '凌已把备用暗号“铁翼不落”告诉用户，准备带路穿过废弃管道。',
        },
      });
      final controller = buildController(
        repository: repository,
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
      );
      controller.loadSeedData(
        world: cloudCityWorld,
        userProfile: cloudCityUser,
        characters: cloudCityCharacters,
        memories: const [],
        messages: cloudCityRounds(),
      );
      controller.selectActiveCharacter('ling');

      final draft = await controller.prepareCompressionDraft(force: true);
      expect(draft, isNotNull);
      controller.selectActiveCharacter('kane');
      await controller.applyCompressionDraft(draft!);

      final ling = controller.characters.singleWhere(
        (character) => character.id == 'ling',
      );
      final kane = controller.characters.singleWhere(
        (character) => character.id == 'kane',
      );
      final aila = controller.characters.singleWhere(
        (character) => character.id == 'aila',
      );
      expect(ling.status, contains('铁翼不落'));
      expect(kane.status, isNot(contains('铁翼不落')));
      expect(kane.status, contains('调动安保系统'));
      expect(aila.status, '守着继承来的修理铺。');

      final summaryMemory = controller.memories.last;
      expect(summaryMemory.target, MemoryTarget.character);
      expect(summaryMemory.targetId, 'ling');
      expect(controller.world.stateLedger.facts, contains('三号升降井被议会临时封锁。'));
      expect(
        controller.world.stateLedger.facts.join('\n'),
        isNot(contains('钩爪模块')),
      );
      expect(controller.userProfile.assets, contains('钩爪模块'));
      expect(repository.sandboxes.single.memories.last.targetId, 'ling');
      expect(
        repository.sandboxes.single.characters
            .singleWhere((character) => character.id == 'kane')
            .status,
        isNot(contains('铁翼不落')),
      );

      final compiler = const PromptCompiler(recentMessageLimit: 6);
      final kanePack = compiler.compile(
        userProfile: controller.userProfile,
        activeCharacterId: 'kane',
        world: controller.world,
        characters: controller.characters,
        memories: controller.memories,
        messages: controller.messages,
        latestUserMessage: '凯恩审问线索。',
      );
      expect(kanePack.systemPrompt, isNot(contains('备用暗号')));
      expect(kanePack.systemPrompt, isNot(contains('铁翼不落')));

      final lingPack = compiler.compile(
        userProfile: controller.userProfile,
        activeCharacterId: 'ling',
        world: controller.world,
        characters: controller.characters,
        memories: controller.memories,
        messages: controller.messages,
        latestUserMessage: '凌继续带路。',
      );
      expect(lingPack.systemPrompt, contains('备用暗号'));
      expect(lingPack.systemPrompt, contains('铁翼不落'));
    },
  );

  test(
    'cloud city compression discovers Lu Chen from dialogue as a male character',
    () async {
      final repository = FakeNovelAgentRepository();
      var compressionRequestCaptured = false;
      final digest = jsonEncode({
        'memorySummary': '自动总结：黑市码头接应中，陆沉作为温和的男性医生登场。',
        'worldSummary': '云城铁翼的黑市码头接应线出现医疗支援与议会追捕压力。',
        'currentScene': '天穹城下层黑市码头，凌和陆沉正在接应流浪者。',
        'naturalBackground': '蒸汽管道、义体损伤、议会追捕和医疗救助交织。',
        'worldFacts': ['重度改造者可能遭受神经侵蚀并变成铁傀儡。'],
        'characterStatuses': {
          'ling': '凌信任陆沉，准备接应刚从地表来到天穹城的流浪者。',
        },
        'newCharacters': [
          {
            'id': 'luchen',
            'name': '陆沉',
            'role': '男性医生、义体维护者、凌的同伴',
            'voice': '温和、克制，倾向救治而非制造武器',
            'goal': '优化神经接驳，缓解重度改造者的神经侵蚀',
            'status': '携带医疗箱和医疗机械义手，在黑市码头陪同凌接应用户',
            'visibility': 'limited',
          },
        ],
      });
      final controller = buildController(
        repository: repository,
        httpClient: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List<dynamic>;
          final content = messages.last['content'] as String;
          expect(content, contains('fullCurrentSegment'));
          expect(content, contains('陆沉'));
          expect(content, contains('神经接驳'));
          compressionRequestCaptured = true;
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
      );
      controller.loadSeedData(
        world: cloudCityWorld,
        userProfile: cloudCityUser,
        characters: cloudCityCharacters,
        memories: const [],
        messages: [
          ...cloudCityRounds(),
          const ChatMessage(
            role: ChatRole.assistant,
            content: cloudCityLuChenDialogue,
            speakerId: 'ling',
          ),
        ],
      );
      controller.selectActiveCharacter('ling');

      await controller.compressConversation(force: true);

      expect(compressionRequestCaptured, isTrue);
      final luChen = controller.characters.singleWhere(
        (character) => character.id == 'luchen',
      );
      expect(luChen.name, '陆沉');
      expect(luChen.gender, '男');
      expect(luChen.role, contains('男性医生'));
      expect(luChen.role, contains('义体维护者'));
      expect(luChen.goal, contains('神经接驳'));
      expect(luChen.status, contains('医疗箱'));
      expect(luChen.status, contains('黑市码头'));
      expect(luChen.visibility, CharacterVisibility.limited);
      expect(controller.memories.last.targetId, 'ling');
      expect(controller.memories.last.text, contains('陆沉'));
      expect(
        controller.world.stateLedger.facts,
        contains('重度改造者可能遭受神经侵蚀并变成铁傀儡。'),
      );
      expect(
        controller.world.stateLedger.facts.join('\n'),
        isNot(contains('男性医生')),
      );
      expect(
        repository.sandboxes.single.characters.map((character) => character.id),
        contains('luchen'),
      );
      expect(
        repository.characters.map((character) => character.id),
        contains('luchen'),
      );
    },
  );
}
