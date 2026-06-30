import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_agent_app/core/domain.dart';
import 'package:novel_agent_app/core/memory_extractor.dart';
import 'package:novel_agent_app/core/novel_agent_controller.dart';
import 'package:novel_agent_app/core/openai_chat_client.dart';
import 'package:novel_agent_app/core/prompt_compiler.dart';

import 'fake_repository.dart';

void main() {
  test(
    'live full novel agent acceptance flow',
    () async {
      if (Platform.environment['RUN_LIVE_ACCEPTANCE'] != '1') {
        return;
      }
      final apiKey = Platform.environment['OPENAI_API_KEY'] ?? '';
      final baseUrl =
          Platform.environment['OPENAI_BASE_URL'] ??
          ProviderConfig.defaultBaseUrl;
      final model =
          Platform.environment['OPENAI_MODEL'] ?? ProviderConfig.defaultModel;
      if (apiKey.trim().isEmpty) {
        fail('OPENAI_API_KEY is missing.');
      }

      final imagePath =
          r'C:\Users\doob\Documents\xwechat_files\wxid_4o23y4ktrzsx22_7541\temp\RWTemp\2026-05\28ee8f52138cb69e5bee9bd3322d2e65\4eccd7096c65b247fa629bd0f3595435.jpg';
      final repository = FakeNovelAgentRepository();
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(),
        promptCompiler: const PromptCompiler(recentMessageLimit: 12),
        memoryExtractor: MemoryExtractor(),
        initialConfig: ProviderConfig(
          baseUrl: baseUrl,
          apiKey: apiKey,
          model: model,
          stream: true,
          maxTokens: 260,
          temperature: 0.7,
          summaryThresholdTokens: 70000,
        ),
      );

      final log = <String, Object?>{
        'startedAt': DateTime.now().toIso8601String(),
        'model': model,
        'baseUrlPresent': baseUrl.isNotEmpty,
        'apiKeyPresent': apiKey.isNotEmpty,
        'checks': <Map<String, Object?>>[],
      };
      final checks = log['checks']! as List<Map<String, Object?>>;
      void record(String name, bool passed, [Object? detail]) {
        checks.add({'name': name, 'passed': passed, 'detail': detail});
        stdout.writeln('${passed ? 'PASS' : 'FAIL'} $name ${detail ?? ''}');
        if (!passed) {
          fail('$name failed: $detail');
        }
      }

      await controller.load();
      record(
        'starts on default chat state',
        controller.messages.isEmpty,
        controller.world.title,
      );

      await controller.generateScenarioFromPrompt(
        '生成一个完整版手机小说 Agent 测试沙盒：边境领主穿越，含公司模拟经营账本、规则怪谈实体、奇幻种族、兵种数量、贵族敌人、财富资产、死亡不可复活规则。',
        append: false,
      );
      record(
        'scenario generation updates world',
        controller.world.title.trim().isNotEmpty,
        controller.world.toJson(),
      );
      record(
        'scenario generation creates characters',
        controller.characters.isNotEmpty,
        controller.characters.map((e) => e.name).toList(),
      );

      final firstWorldTitle = controller.world.title;
      await controller.updateProviderConfig(
        controller.config.copyWith(
          temperature: 0.2,
          topP: 0.8,
          maxTokens: 180,
          stream: false,
        ),
      );
      await controller.sendMessage('用低温参数回复：记录当前领地兵种、银币、公司账本、敌人关系。');
      final lowTempReply = controller.messages.last.content;
      await controller.updateProviderConfig(
        controller.config.copyWith(
          temperature: 1.1,
          topP: 1,
          maxTokens: 180,
          stream: false,
        ),
      );
      await controller.sendMessage('用高温参数回复：同样记录当前领地兵种、银币、公司账本、敌人关系。');
      final highTempReply = controller.messages.last.content;
      record(
        'different parameters produce different replies',
        lowTempReply != highTempReply,
        {'lowLength': lowTempReply.length, 'highLength': highTempReply.length},
      );

      await controller.updateProviderConfig(
        controller.config.copyWith(
          temperature: 0.75,
          maxTokens: 220,
          stream: true,
        ),
      );
      final prompts = <String>[
        '公司模拟经营：新增一个本月现金流危机，保留资产数字。',
        '规则怪谈：出现三个实体，其中一个可沟通，两个不可沟通。',
        '边境领主：列出步兵、弓兵、骑兵、民兵数量和损失。',
        '奇幻穿越：补充矮人、精灵、人类商队之间的关系。',
        '敌袭：一个侦察兵阵亡，记录不可复活。',
        '贵族谈判：侯爵提出粮税条件，记录立场。',
        '用户状态：主角体质偏弱但获得治疗药剂。',
        '角色隔离：只让当前角色知道密谈内容。',
        '切换到用户自己视角，记录用户持有物。',
        '切换回角色，继续推进主线任务。',
        '新增支线：矿洞塌方与欠薪。',
        '更新世界观：死亡、债务、兵员士气都要连续。',
        '规则实体对话：可沟通实体给出一条禁忌。',
        '公司经营：员工、库存、合同、现金余额变化。',
        '边境战斗：敌方两个小队被击退，一个俘虏。',
        '奇幻外交：精灵拒绝出兵但提供药草。',
        '用户计划：三天内修城墙、买粮、训练弓兵。',
        '角色状态：书记官过劳，侦察队恐惧。',
        '世界背景自然更新：把经济和战争压力合并进背景。',
        '收束总结：确认当前资产、任务、敌人和死亡记录。',
      ];

      for (var i = 0; i < prompts.length; i++) {
        if (i == 8) {
          controller.selectActiveCharacter(null);
        }
        if (i == 9 && controller.characters.isNotEmpty) {
          controller.selectActiveCharacter(controller.characters.first.id);
        }
        await controller.sendMessage('第${i + 1}轮：${prompts[i]}');
        record(
          'round ${i + 1} assistant reply saved',
          controller.messages.last.role == ChatRole.assistant &&
              controller.messages.last.content.isNotEmpty,
          controller.messages.last.content.length,
        );
      }
      record(
        '20 rounds produced persisted history',
        repository.sandboxes.single.conversations.fold<int>(
              0,
              (sum, conversation) => sum + conversation.messages.length,
            ) >=
            40,
        repository.sandboxes.single.conversations
            .map((conversation) => conversation.messages.length)
            .toList(),
      );

      if (File(imagePath).existsSync()) {
        await controller.sendMessage(
          '识别这张截图/图片，并指出对 UI 或剧情有什么可用信息。',
          imagePaths: [imagePath],
        );
        record(
          'image recognition reply saved',
          controller.messages.last.content.isNotEmpty,
          controller.messages.last.content.take(120),
        );
      } else {
        record(
          'image recognition skipped because file is missing',
          true,
          imagePath,
        );
      }

      final editableId = controller.messages
          .firstWhere((message) => message.role == ChatRole.user)
          .id!;
      await controller.editMessage(
        messageId: editableId,
        content: '编辑后不发送：开局设定为边境领主兼公司经营者。',
      );
      record(
        'edit without resend persists',
        controller.messages.first.content.contains('编辑后不发送'),
        controller.messages.first.content,
      );
      await controller.editMessageAndRegenerate(
        messageId: editableId,
        content: '编辑后发送：开局设定为边境领主兼公司经营者，死亡不可复活。',
      );
      record(
        'edit and resend rewinds history',
        controller.messages.length == 2,
        controller.messages.map((e) => e.content).toList(),
      );

      final block =
          '边境领主压缩测试：银币120、弓兵10、步兵24、骑兵3、阵亡侦察兵1、敌方黑旗团、规则实体不可直视、公司账本亏损。';
      final longMessages = List<ChatMessage>.generate(
        1800,
        (index) => ChatMessage(
          role: index.isEven ? ChatRole.user : ChatRole.assistant,
          content: '长上下文$index：$block ${'记录'.padRight(80, '记')}',
        ),
      );
      controller.loadSeedData(
        world: controller.world.copyWith(title: firstWorldTitle),
        userProfile: controller.userProfile,
        characters: controller.characters,
        memories: controller.memories,
        messages: longMessages,
      );
      await controller.updateProviderConfig(
        controller.config.copyWith(
          summaryThresholdTokens: 70000,
          maxTokens: 160,
          stream: false,
        ),
      );
      record(
        'loaded more than 200k chars',
        controller.messages.fold<int>(
              0,
              (sum, item) => sum + item.content.length,
            ) >
            200000,
      );
      await controller.sendMessage('触发70k门限压缩，并继续保持资产、兵种、阵亡、世界观一致。');
      record(
        '70k threshold compressed old messages',
        controller.messages.length < longMessages.length,
        controller.messages.length,
      );
      record(
        'compression updated memory',
        controller.memories.any(
          (memory) => memory.status == MemoryStatus.approved,
        ),
        controller.memories.map((e) => e.text.take(80)).toList(),
      );
      record(
        'compression keeps world/user/character state',
        controller.world.summary.isNotEmpty &&
            controller.userProfile.assets.isNotEmpty &&
            controller.characters.isNotEmpty,
        {
          'world': controller.world.summary,
          'assets': controller.userProfile.assets,
          'characters': controller.characters
              .map((e) => '${e.name}:${e.status}')
              .toList(),
        },
      );

      await controller.flush();
      final reloaded = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(),
        promptCompiler: const PromptCompiler(recentMessageLimit: 12),
        memoryExtractor: MemoryExtractor(),
        initialConfig: controller.config,
      );
      await reloaded.load();
      record(
        'reload restores compressed conversation',
        reloaded.messages.isNotEmpty && reloaded.memories.isNotEmpty,
        {
          'messages': reloaded.messages.length,
          'memories': reloaded.memories.length,
        },
      );

      final sandboxA = controller.currentSandboxId!;
      await controller.createSandbox(name: '规则怪谈隔离沙盒');
      await controller.updateCharacters([
        ...controller.characters,
        const CharacterCard(
          id: 'live-isolated-entity',
          name: '隔离实体',
          role: '只存在于规则怪谈沙盒',
          voice: '敲击声',
          goal: '测试沙盒角色隔离',
          status: '等待验证',
        ),
      ]);
      record(
        'new sandbox has its own generated role',
        controller.characters.any((character) => character.name == '隔离实体'),
      );
      await controller.selectSandbox(sandboxA);
      record(
        'switching sandbox isolates roles',
        !controller.characters.any((character) => character.name == '隔离实体'),
        controller.characters.map((e) => e.name).toList(),
      );

      log['finishedAt'] = DateTime.now().toIso8601String();
      log['world'] = controller.world.toJson();
      log['userProfile'] = controller.userProfile.toJson();
      log['characters'] = controller.characters
          .map((character) => character.toJson())
          .toList();
      log['messageCount'] = controller.messages.length;
      log['memoryCount'] = controller.memories.length;
      final outDir = Directory('acceptance_logs')..createSync(recursive: true);
      final out = File(
        '${outDir.path}/live_acceptance_${DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-')}.json',
      );
      out.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(log),
        encoding: utf8,
      );
      stdout.writeln('WROTE ${out.absolute.path}');
    },
    timeout: const Timeout(Duration(minutes: 30)),
  );
}

extension on String {
  String take(int maxLength) =>
      length <= maxLength ? this : substring(0, maxLength);
}
