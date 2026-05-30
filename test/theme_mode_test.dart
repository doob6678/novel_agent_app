import 'package:flutter_test/flutter_test.dart';
import 'package:novel_agent_app/core/domain.dart';
import 'package:novel_agent_app/core/memory_deduper.dart';
import 'package:novel_agent_app/core/memory_extractor.dart';
import 'package:novel_agent_app/core/novel_agent_controller.dart';
import 'package:novel_agent_app/core/openai_chat_client.dart';
import 'package:novel_agent_app/core/prompt_compiler.dart';
import 'fake_repository.dart';

void main() {
  test('controller updates theme mode preferences', () async {
    final controller = NovelAgentController(
      repository: FakeNovelAgentRepository(),
      client: OpenAiChatClient(),
      promptCompiler: const PromptCompiler(),
      memoryExtractor: MemoryExtractor(),
      memoryDeduper: MemoryDeduper(),
      initialConfig: const ProviderConfig(baseUrl: 'https://api.example.com/v1', apiKey: 'k', model: 'gpt-5.5'),
    );

    await controller.load();
    expect(controller.themeMode, AppThemeMode.system);

    await controller.updateThemeMode(AppThemeMode.dark);
    expect(controller.themeMode, AppThemeMode.dark);
  });
}
