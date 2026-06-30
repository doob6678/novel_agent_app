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

  test(
    'generates a novel chapter from current conversation and persists it',
    () async {
      final repository = FakeNovelAgentRepository();
      var capturedPrompt = '';
      final controller = buildController(
        repository: repository,
        httpClient: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final messages = body['messages'] as List<dynamic>;
          capturedPrompt = messages.last['content'] as String;
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': jsonEncode({
                      'title': '第一章 黑市码头',
                      'content': '蒸汽从管道缝隙里喷出，凌带着流浪者穿过黑市码头。',
                    }),
                  },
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
        messages: const [
          ChatMessage(id: 'u1', role: ChatRole.user, content: '我从走私飞艇下来。'),
          ChatMessage(
            id: 'a1',
            role: ChatRole.assistant,
            speakerId: 'ling',
            content: '凌向我招手，示意我避开议会巡逻。',
          ),
        ],
      );

      final chapter = await controller.generateNovelChapter(
        instruction: '按主角视角整理成第一章。',
      );

      expect(capturedPrompt, contains('云城铁翼'));
      expect(capturedPrompt, contains('我从走私飞艇下来'));
      expect(capturedPrompt, contains('主角视角'));
      expect(chapter.title, '第一章 黑市码头');
      expect(chapter.content, contains('黑市码头'));
      expect(chapter.sourceMessageIds, ['u1', 'a1']);
      expect(controller.currentConversation.novelChapters, hasLength(1));
      expect(
        repository.sandboxes.single.conversations.single.novelChapters.single
            .title,
        '第一章 黑市码头',
      );

      final markdown = controller.exportConversation(
        format: ConversationExportFormat.markdown,
      );
      final jsonExport = controller.exportConversation(
        format: ConversationExportFormat.json,
      );
      expect(markdown.content, contains('## 小说章节'));
      expect(markdown.content, contains('### 第一章 黑市码头'));
      expect(jsonExport.content, contains('"novelChapters"'));
      expect(jsonExport.content, contains('"title":"第一章 黑市码头"'));
    },
  );

  test(
    'merges duplicate chapter titles and can roll back the latest chapter',
    () async {
      final repository = FakeNovelAgentRepository();
      var callCount = 0;
      final controller = buildController(
        repository: repository,
        httpClient: MockClient((request) async {
          callCount++;
          final content = callCount == 1
              ? '蒸汽从管道缝隙里喷出。\n凌把暗号交给流浪者。'
              : '凌把暗号交给流浪者。\n陆沉提着医疗箱走出阴影。';
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': jsonEncode({
                      'title': '第一章 黑市码头',
                      'content': content,
                    }),
                  },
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
        messages: const [
          ChatMessage(id: 'u1', role: ChatRole.user, content: '我进入黑市码头。'),
          ChatMessage(id: 'a1', role: ChatRole.assistant, content: '凌说出暗号。'),
          ChatMessage(id: 'a2', role: ChatRole.assistant, content: cloudCityLuChenDialogue),
        ],
      );

      await controller.generateNovelChapter(instruction: '生成第一章。');
      final merged = await controller.generateNovelChapter(
        instruction: '继续补充第一章，加入陆沉。',
      );

      expect(controller.currentConversation.novelChapters, hasLength(1));
      expect(merged.revision, 2);
      expect(merged.content, contains('蒸汽从管道缝隙里喷出'));
      expect(merged.content, contains('凌把暗号交给流浪者'));
      expect(merged.content, contains('陆沉提着医疗箱走出阴影'));
      expect(
        RegExp('凌把暗号交给流浪者').allMatches(merged.content).length,
        1,
      );

      final removed = await controller.rollbackLatestNovelChapter();

      expect(removed, isTrue);
      expect(controller.currentConversation.novelChapters, isEmpty);
      expect(
        repository.sandboxes.single.conversations.single.novelChapters,
        isEmpty,
      );
    },
  );
}
