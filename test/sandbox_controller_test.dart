import 'package:flutter_test/flutter_test.dart';
import 'package:novel_agent_app/core/domain.dart';
import 'package:novel_agent_app/core/memory_deduper.dart';
import 'package:novel_agent_app/core/memory_extractor.dart';
import 'package:novel_agent_app/core/novel_agent_controller.dart';
import 'package:novel_agent_app/core/openai_chat_client.dart';
import 'package:novel_agent_app/core/prompt_compiler.dart';
import 'fake_repository.dart';

void main() {
  NovelAgentController buildController(FakeNovelAgentRepository repo) {
    return NovelAgentController(
      repository: repo,
      client: OpenAiChatClient(),
      promptCompiler: const PromptCompiler(),
      memoryExtractor: MemoryExtractor(),
      memoryDeduper: MemoryDeduper(),
      initialConfig: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'k',
        model: 'gpt-5.5',
      ),
    );
  }

  test(
    'controller creates sandboxes and conversations with isolated messages',
    () async {
      final repo = FakeNovelAgentRepository();
      final controller = buildController(repo);

      await controller.load();
      final firstSandboxId = controller.currentSandboxId;
      final firstConversationId = controller.currentConversationId;

      await controller.createSandbox(name: '副本一');
      expect(controller.sandboxes, hasLength(2));
      expect(controller.currentSandbox.name, '副本一');

      await controller.createConversation(name: '分支甲');
      expect(controller.currentConversation.name, '分支甲');

      await controller.sendLocalMessage('你好');
      expect(controller.currentConversation.messages, hasLength(1));

      await controller.selectSandbox(firstSandboxId!);
      expect(controller.currentConversationId, firstConversationId);
      expect(controller.currentConversation.messages, isEmpty);
    },
  );

  test('characters are isolated between sandboxes after switching', () async {
    final repo = FakeNovelAgentRepository();
    final controller = buildController(repo);

    await controller.load();
    final defaultSandboxId = controller.currentSandboxId!;
    await controller.createSandbox(name: '规则怪谈');
    final weirdSandboxId = controller.currentSandboxId!;
    await controller.updateCharacters([
      ...controller.characters,
      const CharacterCard(
        id: 'entity-1',
        name: '敲门实体',
        role: '不可沟通实体',
        voice: '只会敲门',
        goal: '诱导开门',
        status: '在走廊徘徊',
      ),
    ]);
    expect(
      controller.characters.map((character) => character.name),
      contains('敲门实体'),
    );

    await controller.selectSandbox(defaultSandboxId);
    expect(
      controller.characters.map((character) => character.name),
      isNot(contains('敲门实体')),
    );

    await controller.selectSandbox(weirdSandboxId);
    expect(
      controller.characters.map((character) => character.name),
      contains('敲门实体'),
    );
  });

  test(
    'new sandbox starts from blank world state instead of current story',
    () async {
      final repo = FakeNovelAgentRepository();
      final controller = buildController(repo);

      await controller.load();
      await controller.updateWorld(
        const WorldBible(title: '雾都边境', summary: '旧世界摘要'),
      );
      await controller.updateCharacters([
        const CharacterCard(
          id: 'old-role',
          name: '旧角色',
          role: '旧世界角色',
          voice: '旧语气',
          goal: '留在旧世界',
          status: '不应带入新沙盒',
        ),
      ]);

      await controller.createSandbox(name: '云城铁翼');

      expect(controller.currentSandbox.name, '云城铁翼');
      expect(controller.world.title, '云城铁翼');
      expect(controller.world.summary, isEmpty);
      expect(controller.world.narrativeBackground, isEmpty);
      expect(controller.world.stateLedger.facts, isEmpty);
      expect(controller.characters, isEmpty);
      expect(controller.memories, isEmpty);
    },
  );

  test('controller updates sandbox and conversation names', () async {
    final repo = FakeNovelAgentRepository();
    final controller = buildController(repo);

    await controller.load();
    final sandboxId = controller.currentSandboxId!;
    final conversationId = controller.currentConversationId!;

    await controller.updateSandbox(sandboxId, name: '云城铁翼');
    await controller.updateConversation(conversationId, name: '黑市码头');

    expect(controller.currentSandbox.name, '云城铁翼');
    expect(controller.currentConversation.name, '黑市码头');
    expect(repo.sandboxes.single.name, '云城铁翼');
    expect(repo.sandboxes.single.conversations.single.name, '黑市码头');
  });

  test(
    'controller exports current conversation as markdown and json',
    () async {
      final repo = FakeNovelAgentRepository();
      final controller = buildController(repo);

      await controller.load();
      await controller.updateSandbox(
        controller.currentSandboxId!,
        name: '云城铁翼',
      );
      await controller.updateConversation(
        controller.currentConversationId!,
        name: '黑市码头',
      );
      await controller.sendLocalMessage('我观察码头。');

      final markdown = controller.exportConversation(
        format: ConversationExportFormat.markdown,
      );
      final jsonExport = controller.exportConversation(
        format: ConversationExportFormat.json,
      );

      expect(markdown.fileName, contains('云城铁翼_黑市码头'));
      expect(markdown.content, contains('# 云城铁翼 / 黑市码头'));
      expect(markdown.content, contains('user: 我观察码头。'));
      expect(jsonExport.fileName, endsWith('.json'));
      expect(jsonExport.content, contains('"sandboxName":"云城铁翼"'));
      expect(jsonExport.content, contains('"content":"我观察码头。"'));
    },
  );

  test(
    'controller deletes conversations and clears stored message bodies',
    () async {
      final repo = FakeNovelAgentRepository();
      final controller = buildController(repo);

      await controller.load();
      final firstConversationId = controller.currentConversationId!;
      await controller.sendLocalMessage('主线消息');
      final second = await controller.createConversation(name: '支线');
      await controller.sendLocalMessage('支线消息');
      expect(repo.conversationMessages, hasLength(2));

      final removed = await controller.deleteConversation(second.id);

      expect(removed, isTrue);
      expect(controller.currentConversationId, firstConversationId);
      expect(controller.currentConversation.messages.single.content, '主线消息');
      expect(
        repo.conversationMessages.containsKey(
          '${controller.currentSandboxId}::${second.id}',
        ),
        isFalse,
      );
    },
  );

  test(
    'deleting the last conversation keeps a fresh default conversation',
    () async {
      final repo = FakeNovelAgentRepository();
      final controller = buildController(repo);

      await controller.load();
      final onlyConversationId = controller.currentConversationId!;
      await controller.sendLocalMessage('会被删除');

      final removed = await controller.deleteConversation(onlyConversationId);

      expect(removed, isTrue);
      expect(controller.currentSandbox.conversations, hasLength(1));
      expect(controller.currentConversation.messages, isEmpty);
      expect(controller.currentConversation.name, '默认对话');
      expect(
        repo.conversationMessages.containsKey(
          '${controller.currentSandboxId}::$onlyConversationId',
        ),
        isFalse,
      );
    },
  );

  test(
    'controller deletes sandboxes and selects a remaining sandbox',
    () async {
      final repo = FakeNovelAgentRepository();
      final controller = buildController(repo);

      await controller.load();
      final defaultSandboxId = controller.currentSandboxId!;
      await controller.sendLocalMessage('默认沙盒消息');
      final second = await controller.createSandbox(name: '云城铁翼');
      await controller.sendLocalMessage('云城消息');
      expect(controller.currentSandboxId, second.id);

      final removed = await controller.deleteSandbox(second.id);

      expect(removed, isTrue);
      expect(controller.sandboxes.map((sandbox) => sandbox.id), [
        defaultSandboxId,
      ]);
      expect(controller.currentSandboxId, defaultSandboxId);
      expect(controller.currentConversation.messages.single.content, '默认沙盒消息');
      expect(
        repo.conversationMessages.keys.any(
          (key) => key.startsWith('${second.id}::'),
        ),
        isFalse,
      );
    },
  );

  test('controller refuses to delete the last sandbox', () async {
    final repo = FakeNovelAgentRepository();
    final controller = buildController(repo);

    await controller.load();

    final removed = await controller.deleteSandbox(
      controller.currentSandboxId!,
    );

    expect(removed, isFalse);
    expect(controller.sandboxes, hasLength(1));
  });

  test(
    'provider config is global across sandbox switches and reloads',
    () async {
      final repo = FakeNovelAgentRepository();
      final controller = buildController(repo);

      await controller.load();
      final firstSandboxId = controller.currentSandboxId!;
      await controller.createSandbox(name: '云城铁翼');
      final secondSandboxId = controller.currentSandboxId!;

      final deepseek = const ProviderConfig(
        baseUrl: ProviderConfig.deepseekBaseUrl,
        apiKey: 'deepseek-key',
        model: 'deepseek-reasoner',
        activeProviderId: 'deepseek',
        supportsVision: false,
        reasoningEnabled: true,
      );
      await controller.updateProviderConfig(deepseek);

      await controller.selectSandbox(firstSandboxId);
      expect(controller.config.activeProviderId, 'deepseek');
      expect(controller.config.apiKey, 'deepseek-key');
      expect(controller.config.model, 'deepseek-reasoner');

      await controller.selectSandbox(secondSandboxId);
      expect(controller.config.activeProviderId, 'deepseek');
      expect(controller.config.apiKey, 'deepseek-key');

      final reloaded = buildController(repo);
      await reloaded.load();
      await reloaded.selectSandbox(firstSandboxId);
      expect(reloaded.config.activeProviderId, 'deepseek');
      expect(reloaded.config.apiKey, 'deepseek-key');
      expect(
        repo.sandboxes.every(
          (sandbox) => sandbox.providerConfig.activeProviderId == 'deepseek',
        ),
        isTrue,
      );
    },
  );

  test(
    'provider config normalizes active provider profile from legacy state',
    () {
      final config = ProviderConfig.fromJson({
        'activeProviderId': 'deepseek',
        'baseUrl': 'https://openai.example.com/v1',
        'apiKey': '',
        'model': 'gpt-5.5',
        'providerProfiles': {
          'deepseek': {
            'id': 'deepseek',
            'baseUrl': 'https://api.deepseek.com/v1',
            'apiKey': 'deepseek-key',
            'model': 'deepseek-reasoner',
            'supportsVision': false,
            'summaryModel': 'deepseek-reasoner',
            'reasoningEnabled': true,
            'reasoningEffort': 'high',
          },
        },
      });

      expect(config.activeProviderId, 'deepseek');
      expect(config.apiKey, 'deepseek-key');
      expect(config.model, 'deepseek-reasoner');
      expect(config.hasApiKey, isTrue);
    },
  );

  test('updating provider config clears stale missing-key errors', () async {
    final repo = FakeNovelAgentRepository();
    final controller = buildController(repo);

    await controller.load();
    await controller.updateProviderConfig(
      const ProviderConfig(
        baseUrl: ProviderConfig.defaultBaseUrl,
        apiKey: '',
        model: ProviderConfig.defaultModel,
      ),
    );
    await controller.generateScenarioFromPrompt('生成设定', append: false);
    expect(controller.errorMessage, contains('OpenAI API Key'));

    await controller.updateProviderConfig(
      const ProviderConfig(
        baseUrl: ProviderConfig.deepseekBaseUrl,
        apiKey: 'deepseek-key',
        model: 'deepseek-chat',
        activeProviderId: 'deepseek',
        supportsVision: false,
      ),
    );

    expect(controller.errorMessage, isNull);
  });
}
