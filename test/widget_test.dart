import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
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
  NovelAgentController buildController({FakeNovelAgentRepository? repository}) {
    return NovelAgentController(
      repository: repository ?? FakeNovelAgentRepository(),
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
      expect(find.text('Astra'), findsOneWidget);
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

  testWidgets('new sandbox panel accepts optional generation prompt', (
    tester,
  ) async {
    final controller = buildController();
    await controller.load();

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('打开菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建沙盒'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('new-sandbox-name-field')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('new-sandbox-prompt-field')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('new-sandbox-create-button')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('new-sandbox-create-generate-button')),
      findsOneWidget,
    );
  });

  testWidgets('new sandbox generation closes the panel after completion', (
    tester,
  ) async {
    final controller = buildController();
    await controller.load();

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('打开菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建沙盒'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('new-sandbox-prompt-field')),
      '生成一个高端简洁的测试沙盒，名字短一点。',
    );
    await tester.tap(
      find.byKey(const ValueKey('new-sandbox-create-generate-button')),
    );
    await tester.pumpAndSettle();

    expect(find.text('新建沙盒'), findsNothing);
    expect(controller.currentSandbox.name, isNotEmpty);
    expect(controller.currentSandbox.world.title, isNotEmpty);
  });

  testWidgets('drawer keeps export and delete in compact secondary menus', (
    tester,
  ) async {
    final controller = buildController();
    await controller.load();
    await controller.sendLocalMessage('码头记录');

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('打开菜单'));
    await tester.pumpAndSettle();

    expect(find.text('导出 MD'), findsNothing);
    expect(find.text('删除对话'), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey('conversation-menu-default-conversation')),
    );
    await tester.pumpAndSettle();

    expect(find.text('重命名'), findsOneWidget);
    expect(find.text('导出 MD'), findsOneWidget);
    expect(find.text('导出 JSON'), findsOneWidget);
    expect(find.text('删除对话'), findsOneWidget);
  });

  testWidgets('drawer sandbox and conversation support long press actions', (
    tester,
  ) async {
    final controller = buildController();
    await controller.load();

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('打开菜单'));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('默认沙盒'));
    await tester.pumpAndSettle();
    expect(find.text('重命名沙盒'), findsOneWidget);
    expect(find.text('删除沙盒'), findsOneWidget);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('默认对话'));
    await tester.pumpAndSettle();
    expect(find.text('重命名对话'), findsOneWidget);
    expect(find.text('删除对话'), findsOneWidget);
  });

  testWidgets('conversation export dialog stays secondary and copyable', (
    tester,
  ) async {
    final controller = buildController();
    await controller.load();
    await controller.sendLocalMessage('码头记录');

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('打开菜单'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('conversation-menu-default-conversation')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('导出 MD'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('conversation-export-dialog')),
      findsOneWidget,
    );
    expect(find.textContaining('# 默认沙盒 / 默认对话'), findsOneWidget);
    expect(find.byKey(const ValueKey('copy-export-content')), findsOneWidget);
  });

  testWidgets('drawer novel panel can generate and roll back a chapter', (
    tester,
  ) async {
    final controller = NovelAgentController(
      repository: FakeNovelAgentRepository(),
      client: OpenAiChatClient(
        httpClient: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': jsonEncode({
                      'title': '第一章 黑市码头',
                      'content': '凌带着流浪者穿过黑市码头。',
                    }),
                  },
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
    await tester.tap(find.text('小说'));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('generate-novel-chapter-button')),
    );
    await tester.pumpAndSettle();

    expect(find.text('第一章 黑市码头'), findsOneWidget);
    expect(find.textContaining('凌带着流浪者'), findsOneWidget);
    expect(controller.currentConversation.novelChapters, hasLength(1));

    await tester.tap(
      find.byKey(const ValueKey('rollback-novel-chapter-button')),
    );
    await tester.pumpAndSettle();

    expect(controller.currentConversation.novelChapters, isEmpty);
    expect(find.text('暂无章节。'), findsOneWidget);
  });

  testWidgets(
    'empty chat uses compact world title and clamps long scene text',
    (tester) async {
      final controller = buildController();
      await controller.load();
      await controller.updateWorld(
        const WorldBible(
          title: '云城铁翼超长世界标题会影响手机顶部排版',
          displayTitle: '云城铁翼',
          summary: '第一句。第二句。第三句。第四句。第五句。',
        ),
      );

      await tester.pumpWidget(NovelAgentApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.text('进入 云城铁翼'), findsOneWidget);
      expect(find.textContaining('云城铁翼超长世界标题'), findsNothing);
    },
  );

  testWidgets(
    'renders real app loading shell before controller metadata loads',
    (tester) async {
      final controller = buildController();

      await tester.pumpWidget(NovelAgentApp(controller: controller));
      await tester.pump();

      expect(find.text('Astra'), findsOneWidget);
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
    'composer role sheet keeps active character when opening user profile',
    (tester) async {
      final controller = buildController();
      await controller.load();

      await tester.pumpWidget(NovelAgentApp(controller: controller));
      await tester.pumpAndSettle();

      expect(controller.activeCharacter?.name, '林鸦');
      await tester.tap(find.byKey(const ValueKey('speaker-switcher')));
      await tester.pumpAndSettle();
      expect(find.text('我的资料'), findsOneWidget);

      await tester.tap(find.text('我的资料'));
      await tester.pumpAndSettle();

      expect(find.text('用户信息'), findsOneWidget);
      expect(controller.activeCharacter?.name, '林鸦');
      expect(find.byTooltip('当前对话角色：林鸦'), findsOneWidget);
    },
  );

  testWidgets('role switcher opens a compact bottom sheet', (tester) async {
    final controller = buildController();
    await controller.load();

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('speaker-switcher')));
    await tester.pumpAndSettle();

    final sheet = find.byKey(const ValueKey('speaker-switcher-sheet'));
    expect(sheet, findsOneWidget);
    expect(tester.getSize(sheet).height, lessThanOrEqualTo(300));
    expect(find.text('选择对话角色'), findsOneWidget);
    expect(find.text('我的资料'), findsOneWidget);
  });

  testWidgets('tapping the chat area dismisses the keyboard', (tester) async {
    final controller = buildController();
    await controller.load();
    await controller.sendLocalMessage('一条测试消息');

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(TextField).last);
    await tester.pump();
    EditableText input() => tester.widget(find.byType(EditableText).last);
    expect(input().focusNode.hasFocus, isTrue);

    await tester.tap(find.text('一条测试消息'));
    await tester.pumpAndSettle();

    expect(input().focusNode.hasFocus, isFalse);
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
      final slider = tester.widget<Slider>(
        find.descendant(
          of: find.byKey(const ValueKey('context-window-slider')),
          matching: find.byType(Slider),
        ),
      );
      expect(slider.min, -1);
      expect(slider.max, 200);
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

  testWidgets('large token counters use compact k formatting', (tester) async {
    final controller = buildController();
    await controller.load();
    controller.loadSeedData(
      world: const WorldBible(title: '沙堡之影', summary: ''),
      characters: const [],
      memories: const [],
      messages: [
        ChatMessage(role: ChatRole.user, content: '边境领主继续记录军报。' * 3600),
        const ChatMessage(
          role: ChatRole.assistant,
          content: '已记录。',
          totalTokens: 12800,
        ),
      ],
    );

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            RegExp(r'^\d+(\.\d)?k$').hasMatch(widget.data ?? ''),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('打开菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('记忆'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining(RegExp(r'估算上下文 \d+(\.\d)?k tokens')),
      findsOneWidget,
    );
  });

  testWidgets('compressed conversations keep records without reopening a banner', (
    tester,
  ) async {
    final repository = FakeNovelAgentRepository();
    final controller = buildController(repository: repository);
    await controller.load();
    for (var i = 0; i < 16; i++) {
      await controller.sendLocalMessage('第 $i 轮：沙堡领地和新任务持续变化。');
    }
    await controller.compressConversation(force: true);
    expect(controller.currentSandbox.conversations.length, 2);
    expect(controller.currentConversation.name, endsWith('续'));

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();

    final bannerText =
        '之前对话已压缩 · ${controller.currentConversation.lastCompressionMessageCount} 条 · '
        '${_formatCompactCountForTest(controller.currentConversation.lastCompressionBeforeTokens)} -> '
        '${_formatCompactCountForTest(controller.currentConversation.lastCompressionAfterTokens)} tokens';
    expect(find.text(bannerText), findsNothing);
    expect(
      controller.currentConversation.lastCompressionAfterTokens,
      greaterThan(0),
    );
    expect(controller.currentConversation.compressionSegments, hasLength(1));
    expect(controller.messages.first.content, contains('之前对话已压缩为长期记忆'));
    expect(controller.messages.length, greaterThan(1));

    final reloaded = buildController(repository: repository);
    await reloaded.load();

    await tester.pumpWidget(NovelAgentApp(controller: reloaded));
    await tester.pumpAndSettle();

    expect(find.text(bannerText), findsNothing);
    expect(find.byTooltip('关闭压缩提示'), findsNothing);
    expect(reloaded.currentConversation.compressionSegments, hasLength(1));
    expect(reloaded.messages.first.content, contains('之前对话已压缩为长期记忆'));
  });

  testWidgets(
    'composer token counter shows tracked total and keeps context estimate separate',
    (tester) async {
      final controller = buildController();
      controller.loadSeedData(
        world: const WorldBible(title: '沙堡之影', summary: ''),
        characters: const [],
        memories: const [],
        messages: const [
          ChatMessage(role: ChatRole.user, content: '第一轮'),
          ChatMessage(
            role: ChatRole.assistant,
            content: '第一轮回复',
            totalTokens: 2214,
          ),
          ChatMessage(role: ChatRole.user, content: '第二轮'),
          ChatMessage(
            role: ChatRole.assistant,
            content: '第二轮回复',
            totalTokens: 3016,
          ),
        ],
      );

      await tester.pumpWidget(NovelAgentApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.text('tokens 2.2k'), findsOneWidget);
      expect(find.text('tokens 3k'), findsOneWidget);
      expect(controller.apiUsageTokens, 5230);
      expect(controller.realApiUsageTokens, 5230);
      expect(controller.estimatedUsageTokens, 0);
      expect(controller.tokenDisplayUsesApiUsage, isFalse);
      expect(controller.tokenDisplayCount, controller.totalTrackedTokens);
      expect(controller.tokenDisplayCount, controller.apiUsageTokens);
      expect(
        find.byTooltip(
          '累计追踪 5230 tokens；当前上下文 ${controller.currentContextEstimateTokens} tokens；真实 API 5230 tokens；本地估算 0 tokens',
        ),
        findsOneWidget,
      );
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
    await tester.ensureVisible(
      find.byKey(const ValueKey('provider-api-key-field')),
    );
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

  testWidgets(
    'advanced settings provide GPT, Grok, Gemini, and Deepseek presets',
    (tester) async {
      final controller = buildController();
      await controller.load();

      await tester.pumpWidget(NovelAgentApp(controller: controller));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('对话设置'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('advanced-provider-settings')),
      );
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.byKey(const ValueKey('provider-preset-deepseek')),
        find.byType(ListView).last,
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('provider-preset-deepseek')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('provider-save-button-top')));
      await tester.pumpAndSettle();
      expect(controller.config.baseUrl, ProviderConfig.deepseekBaseUrl);
      expect(controller.config.model, ProviderConfig.deepseekModel);
      expect(controller.config.supportsVision, isFalse);
      expect(controller.config.activeProviderId, 'deepseek');
      expect(
        controller.config.providerProfiles['deepseek']?.model,
        ProviderConfig.deepseekModel,
      );
      expect(
        controller.config.providerProfiles['deepseek']?.reasoningEnabled,
        isTrue,
      );
      expect(find.byKey(const ValueKey('panel-对话设置')), findsNothing);

      await tester.tap(find.byTooltip('对话设置'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('advanced-provider-settings')),
      );
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.byKey(const ValueKey('provider-preset-openai')),
        find.byType(ListView).last,
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('provider-preset-openai')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('provider-api-key-field')),
        'openai-key-1',
      );
      await tester.tap(find.byKey(const ValueKey('provider-save-button-top')));
      await tester.pumpAndSettle();
      expect(controller.config.model, ProviderConfig.defaultModel);
      expect(controller.config.supportsVision, isTrue);
      expect(controller.config.activeProviderId, 'openai');
      expect(
        controller.config.providerProfiles['openai']?.apiKey,
        'openai-key-1',
      );
      expect(
        controller.config.providerProfiles['deepseek']?.apiKey,
        isNot('openai-key-1'),
      );
      expect(find.byKey(const ValueKey('panel-对话设置')), findsNothing);

      await tester.tap(find.byTooltip('对话设置'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('advanced-provider-settings')),
      );
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.byKey(const ValueKey('provider-preset-grok')),
        find.byType(ListView).last,
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('provider-preset-grok')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('provider-save-button-top')));
      await tester.pumpAndSettle();
      expect(controller.config.baseUrl, ProviderConfig.grokBaseUrl);
      expect(controller.config.model, ProviderConfig.grokModel);

      await tester.tap(find.byTooltip('对话设置'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('advanced-provider-settings')),
      );
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.byKey(const ValueKey('provider-preset-gemini')),
        find.byType(ListView).last,
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('provider-preset-gemini')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('provider-save-button-top')));
      await tester.pumpAndSettle();
      expect(controller.config.baseUrl, ProviderConfig.geminiBaseUrl);
      expect(controller.config.model, ProviderConfig.geminiModel);
    },
  );

  testWidgets(
    'deepseek preset keeps its own key and reasoning config separate',
    (tester) async {
      final controller = buildController();
      await controller.load();

      await tester.pumpWidget(NovelAgentApp(controller: controller));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('model-chip')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick-provider-deepseek')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick-model-deepseek-chat')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick-model-save')));
      await tester.pumpAndSettle();

      expect(controller.config.activeProviderId, 'deepseek');
      expect(
        controller.config.providerProfiles['deepseek']?.model,
        'deepseek-chat',
      );
      expect(
        controller.config.providerProfiles['deepseek']?.reasoningEnabled,
        isTrue,
      );

      await tester.tap(find.byKey(const ValueKey('model-chip')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick-provider-deepseek')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('quick-model-deepseek-reasoner')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('quick-model-custom-field')),
        'deepseek-reasoner',
      );
      await tester.tap(find.byKey(const ValueKey('quick-model-save')));
      await tester.pumpAndSettle();

      expect(controller.config.activeProviderId, 'deepseek');
      expect(
        controller.config.providerProfiles['deepseek']?.model,
        'deepseek-reasoner',
      );
      expect(
        controller.config.providerProfiles['deepseek']?.reasoningEnabled,
        isTrue,
      );
      expect(find.byKey(const ValueKey('model-chip')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('model-chip')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick-provider-openai')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('quick-model-custom-field')),
        'gpt-5.5',
      );
      await tester.tap(find.byKey(const ValueKey('quick-model-save')));
      await tester.pumpAndSettle();

      expect(controller.config.activeProviderId, 'openai');
      expect(controller.config.providerProfiles['openai']?.model, 'gpt-5.5');
      expect(
        controller.config.providerProfiles['deepseek']?.model,
        'deepseek-reasoner',
      );
      expect(
        controller.config.providerProfiles['deepseek']?.reasoningEnabled,
        isTrue,
      );
    },
  );

  testWidgets(
    'switching to DeepSeek clears stale OpenAI key banner and leaves no placeholder',
    (tester) async {
      final controller = NovelAgentController(
        repository: FakeNovelAgentRepository(),
        client: OpenAiChatClient(),
        promptCompiler: const PromptCompiler(),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: ProviderConfig.defaultBaseUrl,
          apiKey: '',
          model: ProviderConfig.defaultModel,
          stream: true,
          activeProviderId: 'openai',
        ),
      );
      await controller.load();

      await tester.pumpWidget(NovelAgentApp(controller: controller));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, '输入剧情、对白，或上传图片识别'),
        '先触发 OpenAI 缺 key',
      );
      await tester.tap(find.byTooltip('发送'));
      await tester.pumpAndSettle();

      expect(find.textContaining('缺少 OpenAI API Key'), findsOneWidget);
      expect(find.text('正在生成...'), findsNothing);
      expect(controller.messages, isEmpty);

      await tester.tap(find.byKey(const ValueKey('model-chip')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick-provider-deepseek')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick-model-deepseek-chat')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick-model-save')));
      await tester.pumpAndSettle();

      expect(controller.config.activeProviderId, 'deepseek');
      expect(find.textContaining('缺少 OpenAI API Key'), findsNothing);
      expect(find.text('正在生成...'), findsNothing);

      await tester.enterText(
        find.widgetWithText(TextField, '输入剧情、对白，或上传图片识别'),
        '再触发 DeepSeek 缺 key',
      );
      await tester.tap(find.byTooltip('发送'));
      await tester.pumpAndSettle();

      expect(find.textContaining('缺少 DeepSeek API Key'), findsOneWidget);
      expect(find.textContaining('OpenAI'), findsNothing);
      expect(find.text('正在生成...'), findsNothing);
      expect(controller.messages, isEmpty);
    },
  );

  testWidgets('advanced settings allow handwritten max tokens up to 256k', (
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
      find.byKey(const ValueKey('provider-max-tokens-field')),
      find.byType(ListView).last,
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('provider-max-tokens-field')),
      '262144',
    );
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('provider-save-button')),
      find.byType(ListView).last,
      const Offset(0, -220),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('provider-save-button')));
    await tester.pumpAndSettle();

    expect(controller.config.maxTokens, 262144);
    expect(find.byKey(const ValueKey('panel-对话设置')), findsNothing);
  });

  testWidgets('settings allow handwritten summary threshold with k suffix', (
    tester,
  ) async {
    final controller = buildController();
    await controller.load();

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('对话设置'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('summary-threshold-field')),
      '70k',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('settings-save-button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-save-button')));
    await tester.pumpAndSettle();

    expect(controller.config.summaryThresholdTokens, 70000);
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
      expect(find.text('保存'), findsOneWidget);
      expect(find.text('保存我的资料'), findsOneWidget);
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

  testWidgets('open world panel refreshes when controller world changes', (
    tester,
  ) async {
    final controller = buildController();
    await controller.load();

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('打开菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('世界观'));
    await tester.pumpAndSettle();

    await controller.updateWorld(
      controller.world.copyWith(
        stateLedger: const WorldStateLedger(facts: ['外部压缩写入的新事实。']),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('外部压缩写入的新事实。'), findsOneWidget);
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
    expect(find.text('分层记忆'), findsOneWidget);
    expect(find.text('语义记忆'), findsOneWidget);
    expect(find.text('黑塔密谈内容。'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('character-visible-memory-mem-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(controller.characters.first.visibleMemoryIds, contains('mem-1'));

    await tester.tap(find.byKey(const ValueKey('character-card-c1')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('character-delete-memory-mem-1')),
    );
    await tester.pumpAndSettle();

    expect(
      controller.memories.map((memory) => memory.id),
      isNot(contains('mem-1')),
    );
  });

  testWidgets('assistant reasoning block renders collapsed text and duration', (
    tester,
  ) async {
    final now = DateTime(2026, 5, 31);
    final repository = FakeNovelAgentRepository();
    repository.settings = const AppSettings(activeSandboxId: 'sandbox-1');
    repository.sandboxes = [
      Sandbox(
        id: 'sandbox-1',
        name: '思考渲染沙盒',
        providerConfig: const ProviderConfig(
          baseUrl: ProviderConfig.defaultBaseUrl,
          apiKey: 'test-key',
          model: ProviderConfig.defaultModel,
          stream: false,
        ),
        userProfile: const UserProfile(name: '杜白'),
        world: const WorldBible(title: '雾都边境', summary: '测试世界'),
        characters: const [],
        memories: const [],
        conversations: [
          Conversation(
            id: 'conversation-1',
            name: '主线',
            messages: [
              ChatMessage(
                id: 'assistant-1',
                role: ChatRole.assistant,
                content: '我已经整理完了。',
                reasoningContent: '先检查世界事实，再判断角色身份。',
                reasoningCollapsed: true,
                reasoningDurationMs: 1200,
                createdAt: now,
              ),
            ],
            createdAt: now,
            updatedAt: now,
          ),
        ],
        activeConversationId: 'conversation-1',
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

    expect(find.text('1.2s'), findsOneWidget);
    expect(find.byTooltip('展开思考'), findsOneWidget);
    expect(find.text('先检查世界事实，再判断角色身份。'), findsNothing);

    await tester.tap(find.byTooltip('展开思考'));
    await tester.pumpAndSettle();

    expect(find.text('先检查世界事实，再判断角色身份。'), findsOneWidget);
    expect(find.byTooltip('折叠思考'), findsOneWidget);
  });

  testWidgets('assistant messages render markdown instead of plain text', (
    tester,
  ) async {
    final now = DateTime(2026, 6, 1);
    final repository = FakeNovelAgentRepository();
    repository.settings = const AppSettings(activeSandboxId: 'sandbox-1');
    repository.sandboxes = [
      Sandbox(
        id: 'sandbox-1',
        name: 'Markdown 沙盒',
        providerConfig: const ProviderConfig(
          baseUrl: ProviderConfig.defaultBaseUrl,
          apiKey: 'test-key',
          model: ProviderConfig.defaultModel,
          stream: false,
        ),
        userProfile: const UserProfile(name: '杜白'),
        world: const WorldBible(title: '雾都边境', summary: '测试世界'),
        characters: const [],
        memories: const [],
        conversations: [
          Conversation(
            id: 'conversation-1',
            name: '主线',
            messages: [
              ChatMessage(
                id: 'assistant-md',
                role: ChatRole.assistant,
                content: '**军报**\n\n- 弓兵：10\n- 银币：120',
                createdAt: now,
              ),
            ],
            createdAt: now,
            updatedAt: now,
          ),
        ],
        activeConversationId: 'conversation-1',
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

    expect(find.byType(MarkdownBody), findsOneWidget);
    expect(find.text('军报'), findsOneWidget);
    expect(find.textContaining('**军报**'), findsNothing);
  });
}

String _formatCompactCountForTest(int value) {
  if (value >= 1000000) {
    return '${(value / 1000000).toStringAsFixed(1)}M';
  }
  if (value >= 1000) {
    final compact = value / 1000;
    final text = compact >= 10
        ? compact.toStringAsFixed(0)
        : compact.toStringAsFixed(1);
    return '${text.replaceFirst(RegExp(r'\.0$'), '')}k';
  }
  return value.toString();
}
