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
          (_) async => http.Response('{"choices":[{"message":{"content":"继续。"}}]}', 200),
        ),
      ),
      promptCompiler: const PromptCompiler(),
      memoryExtractor: MemoryExtractor(),
      initialConfig: const ProviderConfig(
        baseUrl: ProviderConfig.defaultBaseUrl,
        apiKey: 'test-key',
        model: ProviderConfig.defaultModel,
      ),
    );
  }

  testWidgets('starts on chat page without bottom navigation and opens drawer menu', (tester) async {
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
  });

  testWidgets('can manually switch from system theme to dark mode', (tester) async {
    final controller = NovelAgentController(
      repository: FakeNovelAgentRepository(),
      client: OpenAiChatClient(
        httpClient: MockClient(
          (_) async => http.Response('{"choices":[{"message":{"content":"继续。"}}]}', 200),
        ),
      ),
      promptCompiler: const PromptCompiler(),
      memoryExtractor: MemoryExtractor(),
      initialConfig: const ProviderConfig(
        baseUrl: ProviderConfig.defaultBaseUrl,
        apiKey: 'test-key',
        model: ProviderConfig.defaultModel,
      ),
    );
    await controller.load();

    await tester.pumpWidget(NovelAgentApp(controller: controller));
    await tester.pumpAndSettle();

    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode, ThemeMode.system);

    await tester.tap(find.byTooltip('打开菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色模式'));
    await tester.pumpAndSettle();

    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode, ThemeMode.dark);
  });
}
