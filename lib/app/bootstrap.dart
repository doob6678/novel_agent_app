import 'package:hive_flutter/hive_flutter.dart';

import '../core/domain.dart';
import '../core/memory_extractor.dart';
import '../core/novel_agent_controller.dart';
import '../core/openai_chat_client.dart';
import '../core/prompt_compiler.dart';
import '../core/repository.dart';

class NovelAgentBootstrap {
  static const _boxName = 'novel_agent';
  static const _conversationBoxName = 'novel_agent_conversation_messages';

  static Future<NovelAgentController> createController({
    bool loadImmediately = true,
  }) async {
    await Hive.initFlutter();
    final box = await Hive.openBox<dynamic>(_boxName);
    final conversationBox = await Hive.openLazyBox<dynamic>(
      _conversationBoxName,
    );
    final repository = HiveNovelAgentRepository(
      box,
      conversationBox: conversationBox,
    );
    final controller = NovelAgentController(
      repository: repository,
      client: OpenAiChatClient(),
      promptCompiler: const PromptCompiler(recentMessageLimit: 12),
      memoryExtractor: MemoryExtractor(),
      initialConfig: _initialProviderConfig(),
    );
    if (loadImmediately) {
      await controller.load(hydrateMessages: false);
    }
    return controller;
  }

  static ProviderConfig _initialProviderConfig() {
    const baseUrl = String.fromEnvironment('OPENAI_BASE_URL', defaultValue: '');
    const apiKey = String.fromEnvironment('OPENAI_API_KEY', defaultValue: '');
    const model = String.fromEnvironment('OPENAI_MODEL', defaultValue: '');

    return ProviderConfig(
      baseUrl: baseUrl.isEmpty ? ProviderConfig.defaultBaseUrl : baseUrl,
      apiKey: apiKey,
      model: model.isEmpty ? ProviderConfig.defaultModel : model,
    );
  }
}
