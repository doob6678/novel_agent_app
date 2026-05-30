import 'package:flutter_test/flutter_test.dart';
import 'package:novel_agent_app/core/domain.dart';
import 'package:novel_agent_app/core/memory_deduper.dart';
import 'package:novel_agent_app/core/memory_extractor.dart';
import 'package:novel_agent_app/core/novel_agent_controller.dart';
import 'package:novel_agent_app/core/openai_chat_client.dart';
import 'package:novel_agent_app/core/prompt_compiler.dart';
import 'fake_repository.dart';

void main() {
  test(
    'controller creates sandboxes and conversations with isolated messages',
    () async {
      final repo = FakeNovelAgentRepository();
      final controller = NovelAgentController(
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
    final controller = NovelAgentController(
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
}
