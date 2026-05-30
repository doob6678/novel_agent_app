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
    'manual compression writes an approved summary memory and keeps recent messages',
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
      expect(controller.messages.length, lessThan(16));
      expect(controller.currentConversation.summary, contains('自动总结'));
      expect(
        repository.sandboxes.single.conversations.single.messages.length,
        controller.messages.length,
      );
    },
  );

  test(
    'compression updates world background, user state, assets, and character status',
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
      expect(controller.world.stateLedger.assets, contains('银币120枚'));
      expect(controller.world.stateLedger.forces, contains('弓兵10名'));
      expect(controller.world.stateLedger.casualties, contains('阵亡2名'));
      expect(controller.world.stateLedger.tasks, contains('调查黑塔债务'));
      expect(controller.world.stateLedger.enemies, contains('灰牙兽人首领死亡'));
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
}
