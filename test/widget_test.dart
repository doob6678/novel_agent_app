import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novel_agent_app/app/novel_agent_app.dart';
import 'package:novel_agent_app/core/domain.dart';
import 'package:novel_agent_app/core/memory_extractor.dart';
import 'package:novel_agent_app/core/novel_agent_controller.dart';
import 'package:novel_agent_app/core/openai_chat_client.dart';
import 'package:novel_agent_app/core/prompt_compiler.dart';
import 'fake_repository.dart';

void main() {
  NovelAgentController buildController() {
    return NovelAgentController(
      repository: FakeNovelAgentRepository(),
      client: OpenAiChatClient(
        httpClient: MockClient(
          (_) async =>
              http.Response('{"choices":[{"message":{"content":"继续。"}}]}', 200),
        ),
      ),
      promptCompiler: const PromptCompiler(),
      memoryExtractor: MemoryExtractor(),
      initialConfig: const ProviderConfig(
        baseUrl: ProviderConfig.defaultBaseUrl,
        apiKey: 'test-key',
        model: ProviderConfig.defaultModel,
        stream: false,
      ),
    );
  }

  testWidgets(
    'starts on chat page without bottom navigation and opens drawer menu',
    (tester) async {
      final controller = buildController();
      await controller.load();

      await tester.pumpWidget(NovelAgentApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('Novel Agent'), findsOneWidget);
      expect(find.text('世界观'), findsNothing);

      await tester.tap(find.byTooltip('打开菜单'));
      await tester.pumpAndSettle();

      expect(find.byType(Drawer), findsOneWidget);
      expect(find.text('沙盒 / 对话'), findsOneWidget);
      expect(find.text('世界观'), findsOneWidget);
      expect(find.text('角色'), findsOneWidget);
      expect(find.text('记忆'), findsOneWidget);
      expect(find.text('设置'), findsOneWidget);
    },
  );

  testWidgets(
    'renders real app loading shell before controller metadata loads',
    (tester) async {
      final controller = buildController();

      await tester.pumpWidget(NovelAgentApp(controller: controller));
      await tester.pump();

      expect(find.text('Novel Agent'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('chat-history-skeleton')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('loading-composer-skeleton')),
        findsOneWidget,
      );
      expect(find.byType(NavigationBar), findsNothing);
    },
  );

  testWidgets('can manually switch from system theme to dark mode', (
    tester,
  ) async {
    final controller = NovelAgentController(
      repository: FakeNovelAgentRepository(),
      client: OpenAiChatClient(
        httpClient: MockClient(
          (_) async =>
              http.Response('{"choices":[{"message":{"content":"继续。"}}]}', 200),
        ),
      ),
      promptCompiler: const PromptCompiler(),
      memoryExtractor: MemoryExtractor(),
      initialConfig: const ProviderConfig(
        baseUrl: ProviderConfig.defaultBaseUrl,
        apiKey: 'test-key',
        model: ProviderConfig.defaultModel,
        stream: false,
      ),
    );
    await controller.load();

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();

    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.system,
    );

    await tester.tap(find.byTooltip('打开菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色模式'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
  });

  testWidgets(
    'dark mode uses warm sleep-friendly colors instead of green accent',
    (tester) async {
      final controller = buildController();
      await controller.load();
      await controller.updateThemeMode(AppThemeMode.dark);

      await tester.pumpWidget(NovelAgentApp(controller: controller));
      await tester.pumpAndSettle();

      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.darkTheme?.colorScheme.primary, const Color(0xFFE0A15A));
      expect(app.darkTheme?.scaffoldBackgroundColor, const Color(0xFF120F0D));
      expect(
        app.darkTheme?.inputDecorationTheme.fillColor,
        const Color(0xFF241E1A),
      );
    },
  );

  testWidgets(
    'composer keeps the speaker switcher compact so the input stays wide',
    (tester) async {
      final controller = buildController();
      await controller.load();

      await tester.pumpWidget(NovelAgentApp(controller: controller));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('speaker-switcher')),
          matching: find.byType(IconButton),
        ),
        findsOneWidget,
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('speaker-switcher'))).width,
        lessThanOrEqualTo(40),
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).first).maxLines,
        3,
      );
    },
  );

  testWidgets('chat page shows message skeleton while history hydrates', (
    tester,
  ) async {
    final repository = FakeNovelAgentRepository();
    final now = DateTime(2026, 5, 31);
    repository.settings = const AppSettings(activeSandboxId: 'sandbox-1');
    repository.sandboxes = [
      Sandbox(
        id: 'sandbox-1',
        name: '已有沙盒',
        providerConfig: const ProviderConfig(
          baseUrl: ProviderConfig.defaultBaseUrl,
          apiKey: 'test-key',
          model: ProviderConfig.defaultModel,
          stream: false,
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
      ChatMessage(role: ChatRole.user, content: '稍后补载的历史'),
    ];
    final controller = NovelAgentController(
      repository: repository,
      client: OpenAiChatClient(),
      promptCompiler: const PromptCompiler(),
      memoryExtractor: MemoryExtractor(),
      initialConfig: const ProviderConfig(
        baseUrl: ProviderConfig.defaultBaseUrl,
        apiKey: 'test-key',
        model: ProviderConfig.defaultModel,
        stream: false,
      ),
    );
    await controller.load(hydrateMessages: false);

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pump();

    expect(find.byKey(const ValueKey('chat-history-skeleton')), findsOneWidget);
    expect(find.text('进入 已有世界'), findsNothing);

    await controller.hydrateActiveConversationMessages();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('chat-history-skeleton')), findsNothing);
    expect(find.text('稍后补载的历史'), findsOneWidget);
  });

  testWidgets(
    'composer can switch speaker between sandbox character and user',
    (tester) async {
      final controller = buildController();
      await controller.load();

      await tester.pumpWidget(NovelAgentApp(controller: controller));
      await tester.pumpAndSettle();

      expect(controller.activeCharacter?.name, '林鸦');
      await tester.tap(find.byKey(const ValueKey('speaker-switcher')));
      await tester.pumpAndSettle();
      expect(find.text('我（我自己）'), findsOneWidget);

      await tester.tap(find.text('我（我自己）'));
      await tester.pumpAndSettle();

      expect(controller.activeCharacter, isNull);
      expect(find.byTooltip('切换发言：我'), findsOneWidget);
    },
  );

  testWidgets('speaker switcher opens a compact bottom sheet', (tester) async {
    final controller = buildController();
    await controller.load();

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('speaker-switcher')));
    await tester.pumpAndSettle();

    final sheet = find.byKey(const ValueKey('speaker-switcher-sheet'));
    expect(sheet, findsOneWidget);
    expect(tester.getSize(sheet).height, lessThanOrEqualTo(300));
    expect(find.text('切换发言'), findsOneWidget);
    expect(find.text('我（我自己）'), findsOneWidget);
  });

  testWidgets(
    'composer settings sheet keeps core controls visible and hides advanced fields',
    (tester) async {
      final controller = buildController();
      await controller.load();

      await tester.pumpWidget(NovelAgentApp(controller: controller));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('对话设置'));
      await tester.pumpAndSettle();

      final panel = find.byKey(const ValueKey('panel-对话设置'));
      expect(panel, findsOneWidget);
      expect(tester.getSize(panel).height, lessThanOrEqualTo(390));
      expect(find.text('流式输出'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('context-window-slider')),
        findsOneWidget,
      );
      expect(find.text('高级参数'), findsOneWidget);
      expect(find.text('总结门限 200k tokens'), findsOneWidget);
      expect(find.text('OPENAI_BASE_URL'), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey('advanced-provider-settings')),
      );
      await tester.pumpAndSettle();

      expect(find.text('OPENAI_BASE_URL'), findsOneWidget);
    },
  );

  testWidgets('advanced settings can reveal and hide the real api key', (
    tester,
  ) async {
    final controller = buildController();
    await controller.load();
    await controller.updateProviderConfig(
      controller.config.copyWith(apiKey: 'sk-real-secret-for-ui-test'),
    );

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('对话设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('advanced-provider-settings')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('provider-api-key-field')));
    await tester.ensureVisible(find.byTooltip('显示 API Key'));
    await tester.pumpAndSettle();

    TextField apiKeyField() =>
        tester.widget(find.byKey(const ValueKey('provider-api-key-field')));

    expect(apiKeyField().obscureText, isTrue);
    expect(find.byTooltip('显示 API Key'), findsOneWidget);

    await tester.tap(find.byTooltip('显示 API Key'));
    await tester.pumpAndSettle();

    expect(apiKeyField().obscureText, isFalse);
    expect(find.byTooltip('隐藏 API Key'), findsOneWidget);

    await tester.tap(find.byTooltip('隐藏 API Key'));
    await tester.pumpAndSettle();

    expect(apiKeyField().obscureText, isTrue);
  });

  testWidgets('advanced settings provide OpenAI and Deepseek presets', (
    tester,
  ) async {
    final controller = buildController();
    await controller.load();

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('对话设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('advanced-provider-settings')));
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('provider-preset-deepseek')),
      find.byType(ListView).last,
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('provider-preset-deepseek')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('provider-save-button')));
    await tester.pumpAndSettle();
    expect(controller.config.baseUrl, ProviderConfig.deepseekBaseUrl);
    expect(controller.config.model, ProviderConfig.deepseekModel);
    expect(controller.config.supportsVision, isFalse);
    expect(find.byKey(const ValueKey('panel-对话设置')), findsNothing);

    await tester.tap(find.byTooltip('对话设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('advanced-provider-settings')));
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('provider-preset-openai')),
      find.byType(ListView).last,
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('provider-preset-openai')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('provider-save-button')));
    await tester.pumpAndSettle();
    expect(controller.config.model, ProviderConfig.defaultModel);
    expect(controller.config.supportsVision, isTrue);
    expect(find.byKey(const ValueKey('panel-对话设置')), findsNothing);
  });

  testWidgets(
    'tapping a message avatar opens a centered editable user dialog',
    (tester) async {
      final controller = buildController();
      await controller.load();
      await controller.sendLocalMessage('用户消息');

      await tester.pumpWidget(NovelAgentApp(controller: controller));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('打开用户信息'));
      await tester.pumpAndSettle();

      expect(find.text('用户信息'), findsOneWidget);
      expect(find.text('只保存'), findsOneWidget);
      expect(find.text('设为我发言'), findsOneWidget);
    },
  );

  testWidgets('world panel shows and saves plain world fact memories', (
    tester,
  ) async {
    final controller = buildController();
    await controller.load();
    await controller.updateWorld(
      controller.world.copyWith(
        stateLedger: const WorldStateLedger(
          facts: ['领地现有银币120枚。', '弓兵10名驻守北墙。', '兽人斥候首领已死亡。'],
        ),
      ),
    );

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('打开菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('世界观'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('world-facts-field')), findsOneWidget);
    expect(find.text('世界事实记忆'), findsOneWidget);
    expect(find.textContaining('领地现有银币120枚。'), findsOneWidget);
    expect(find.textContaining('弓兵10名驻守北墙。'), findsOneWidget);
    expect(find.textContaining('兽人斥候首领已死亡。'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('world-facts-field')),
      '领地现有银币200枚。\n煤晶还剩5块。',
    );
    await tester.tap(find.byKey(const ValueKey('world-save-button')));
    await tester.pumpAndSettle();

    expect(controller.world.stateLedger.facts, ['领地现有银币200枚。', '煤晶还剩5块。']);
  });

  testWidgets('character dialog can authorize visible memories', (
    tester,
  ) async {
    final repository = FakeNovelAgentRepository();
    final now = DateTime(2026, 5, 31);
    const memory = MemoryItem(
      id: 'mem-1',
      text: '黑塔密谈内容。',
      target: MemoryTarget.world,
      status: MemoryStatus.approved,
    );
    repository.settings = const AppSettings(activeSandboxId: 'sandbox-1');
    repository.sandboxes = [
      Sandbox(
        id: 'sandbox-1',
        name: '角色记忆沙盒',
        providerConfig: const ProviderConfig(
          baseUrl: ProviderConfig.defaultBaseUrl,
          apiKey: 'test-key',
          model: ProviderConfig.defaultModel,
          stream: false,
        ),
        userProfile: const UserProfile(name: '杜白'),
        world: const WorldBible(title: '雾都边境', summary: '测试世界'),
        characters: const [
          CharacterCard(
            id: 'c1',
            name: '林鸦',
            role: '边境侦探',
            voice: '冷静',
            goal: '查案',
            status: '待命',
          ),
        ],
        memories: const [memory],
        conversations: [
          Conversation(
            id: 'conversation-1',
            name: '主线',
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
    final controller = NovelAgentController(
      repository: repository,
      client: OpenAiChatClient(
        httpClient: MockClient(
          (_) async =>
              http.Response('{"choices":[{"message":{"content":"继续。"}}]}', 200),
        ),
      ),
      promptCompiler: const PromptCompiler(),
      memoryExtractor: MemoryExtractor(),
      initialConfig: const ProviderConfig(
        baseUrl: ProviderConfig.defaultBaseUrl,
        apiKey: 'test-key',
        model: ProviderConfig.defaultModel,
        stream: false,
      ),
    );
    await controller.load();

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('打开菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('角色'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('character-card-c1')));
    await tester.pumpAndSettle();

    expect(find.text('角色信息'), findsOneWidget);
    expect(find.text('可见记忆'), findsOneWidget);
    expect(find.text('黑塔密谈内容。'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('character-visible-memory-mem-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('只保存'));
    await tester.pumpAndSettle();

    expect(controller.characters.first.visibleMemoryIds, contains('mem-1'));
  });
}
