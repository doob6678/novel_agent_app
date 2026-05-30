import 'dart:async';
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
    'sendMessage extracts memory, calls model, and persists assistant reply',
    () async {
      final repository = FakeNovelAgentRepository();
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            return http.Response(
              '{"choices":[{"message":{"content":"主角推开门，走廊里响起齿轮声。"}}]}',
              200,
              headers: const {'content-type': 'application/json'},
            );
          }),
        ),
        promptCompiler: const PromptCompiler(recentMessageLimit: 8),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
        ),
      );

      await controller.load();

      await controller.sendMessage('设定：这个世界没有复活术。');

      expect(controller.messages, hasLength(2));
      expect(repository.memories, hasLength(1));
      expect(repository.memories.single.text, contains('没有复活术'));
      expect(controller.messages.last.role, ChatRole.assistant);
    },
  );

  test(
    'editing an earlier user message can rewind and regenerate from that point',
    () async {
      final repository = FakeNovelAgentRepository();
      var call = 0;
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            call++;
            return http.Response(
              '{"choices":[{"message":{"content":"回复 $call"}}]}',
              200,
              headers: const {'content-type': 'application/json'},
            );
          }),
        ),
        promptCompiler: const PromptCompiler(recentMessageLimit: 8),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
          stream: false,
        ),
      );

      await controller.load();
      await controller.sendMessage('第一条');
      final firstUserId = controller.messages.first.id!;
      await controller.sendMessage('第二条');
      expect(controller.messages, hasLength(4));

      await controller.editMessageAndRegenerate(
        messageId: firstUserId,
        content: '改写后的第一条',
      );

      expect(controller.messages, hasLength(2));
      expect(controller.messages.first.content, '改写后的第一条');
      expect(controller.messages.last.content, '回复 3');
      expect(
        repository.sandboxes.single.conversations.single.messages,
        hasLength(2),
      );
    },
  );

  test('refreshFromRepository reloads persisted foreground state', () async {
    final repository = FakeNovelAgentRepository();
    final controller = NovelAgentController(
      repository: repository,
      client: OpenAiChatClient(
        httpClient: MockClient(
          (_) async =>
              http.Response('{"choices":[{"message":{"content":"继续。"}}]}', 200),
        ),
      ),
      promptCompiler: const PromptCompiler(recentMessageLimit: 8),
      memoryExtractor: MemoryExtractor(),
      initialConfig: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'gpt-5.5',
      ),
    );

    await controller.load();
    await controller.sendLocalMessage('前台消息');

    final sandbox = repository.sandboxes.single;
    final conversation = sandbox.conversations.single;
    repository.sandboxes = [
      sandbox.copyWith(
        conversations: [
          conversation.copyWith(
            messages: [
              ...conversation.messages,
              const ChatMessage(role: ChatRole.assistant, content: '后台完成的回复'),
            ],
          ),
        ],
      ),
    ];

    await controller.refreshFromRepository();

    expect(controller.messages.last.content, '后台完成的回复');
  });

  test(
    'generateScenarioFromPrompt updates world, user profile, and characters from model json',
    () async {
      final repository = FakeNovelAgentRepository();
      final controller = NovelAgentController(
        repository: repository,
        client: OpenAiChatClient(
          httpClient: MockClient((request) async {
            return http.Response(
              '''
{"choices":[{"message":{"content":"{\\"world\\":{\\"title\\":\\"边境领主\\",\\"summary\\":\\"主角经营边境领地并面对兽人和贵族。\\",\\"currentScene\\":\\"冬季征兵前夜\\",\\"narrativeBackground\\":\\"领地缺粮但铁矿尚可开采。\\",\\"rules\\":[\\"阵亡士兵不可复活\\"]},\\"userProfile\\":{\\"persona\\":\\"穿越领主\\",\\"status\\":\\"体质偏弱，正在恢复\\",\\"assets\\":\\"银币120枚，弓兵10名\\",\\"background\\":\\"来自现代的管理者\\"},\\"characters\\":[{\\"name\\":\\"艾琳\\",\\"role\\":\\"书记官\\",\\"voice\\":\\"克制准确\\",\\"goal\\":\\"维持账册\\",\\"status\\":\\"掌握粮仓缺口\\",\\"visibility\\":\\"public\\"}]}"}}]}
''',
              200,
              headers: const {'content-type': 'application/json'},
            );
          }),
        ),
        promptCompiler: const PromptCompiler(recentMessageLimit: 8),
        memoryExtractor: MemoryExtractor(),
        initialConfig: const ProviderConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'test-key',
          model: 'gpt-5.5',
        ),
      );

      await controller.load();

      await controller.generateScenarioFromPrompt('开公司模拟经营，也支持边境领主兵种资产。');

      expect(controller.world.title, '边境领主');
      expect(controller.world.rules, contains('阵亡士兵不可复活'));
      expect(controller.userProfile.assets, contains('弓兵10名'));
      expect(
        controller.characters.any((character) => character.name == '艾琳'),
        isTrue,
      );
      expect(repository.sandboxes.single.world.title, '边境领主');
    },
  );

  test('cancelActiveOperation ignores a late model response', () async {
    final repository = FakeNovelAgentRepository();
    final completer = Completer<void>();
    final controller = NovelAgentController(
      repository: repository,
      client: OpenAiChatClient(
        httpClient: MockClient((request) async {
          await completer.future;
          return http.Response(
            '{"choices":[{"message":{"content":"这条迟到回复不应落盘。"}}]}',
            200,
            headers: const {'content-type': 'application/json'},
          );
        }),
      ),
      promptCompiler: const PromptCompiler(recentMessageLimit: 8),
      memoryExtractor: MemoryExtractor(),
      initialConfig: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'gpt-5.5',
        stream: false,
      ),
    );

    await controller.load();
    final pending = controller.sendMessage('开始生成');
    await Future<void>.delayed(Duration.zero);
    await controller.cancelActiveOperation();
    completer.complete();
    await pending;

    expect(controller.isLoading, isFalse);
    expect(controller.errorMessage, '已中断当前生成。');
    expect(
      controller.messages.where(
        (message) => message.role == ChatRole.assistant,
      ),
      isEmpty,
    );
  });

  test('streaming deltas are persisted before the response finishes', () async {
    final repository = FakeNovelAgentRepository();
    final client = _ManualStreamClient();
    final controller = NovelAgentController(
      repository: repository,
      client: OpenAiChatClient(httpClient: client),
      promptCompiler: const PromptCompiler(recentMessageLimit: 8),
      memoryExtractor: MemoryExtractor(),
      initialConfig: const ProviderConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'gpt-5.5',
        stream: true,
      ),
    );

    await controller.load();
    final pending = controller.sendMessage('开始流式生成');
    await client.requestStarted.future;

    client.emitText('第一段已生成');
    await Future<void>.delayed(Duration.zero);

    final persistedMessages =
        repository.sandboxes.single.conversations.single.messages;
    expect(persistedMessages.last.role, ChatRole.assistant);
    expect(persistedMessages.last.content, '第一段已生成');

    client.finish();
    await pending;
  });
}

class _ManualStreamClient extends http.BaseClient {
  final requestStarted = Completer<void>();
  final _stream = StreamController<List<int>>();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!requestStarted.isCompleted) {
      requestStarted.complete();
    }
    return http.StreamedResponse(_stream.stream, 200);
  }

  void emitText(String text) {
    final payload = jsonEncode({
      'choices': [
        {
          'delta': {'content': text},
        },
      ],
    });
    _stream.add(utf8.encode('data: $payload\n\n'));
  }

  void finish() {
    _stream.add(utf8.encode('data: [DONE]\n\n'));
    unawaited(_stream.close());
  }
}
