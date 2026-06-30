import 'package:flutter_test/flutter_test.dart';
import 'package:novel_agent_app/core/domain.dart';
import 'package:novel_agent_app/core/prompt_compiler.dart';

void main() {
  test(
    'builds prompt pack with rules, world, characters, memories, and recent messages',
    () {
      final compiler = PromptCompiler(recentMessageLimit: 2);

      final pack = compiler.compile(
        world: const WorldBible(
          title: '雾都边境',
          summary: '蒸汽城邦与旧神遗迹并存。',
          rules: ['没有万能魔法', '机械义肢需要煤晶驱动'],
          stateLedger: WorldStateLedger(
            facts: ['领地现有银币120枚。', '弓兵10名驻守北墙。', '黑塔债务尚未偿还。'],
          ),
        ),
        characters: const [
          CharacterCard(
            id: 'c1',
            name: '林鸦',
            role: '边境侦探',
            voice: '冷静、短句、习惯反问',
            goal: '查清黑塔失踪案',
            status: '刚拿到煤晶怀表',
          ),
        ],
        memories: const [
          MemoryItem(
            id: 'm1',
            text: '用户偏好慢热剧情，不要突然恋爱。',
            target: MemoryTarget.user,
            status: MemoryStatus.approved,
          ),
        ],
        messages: const [
          ChatMessage(role: ChatRole.user, content: '第一句'),
          ChatMessage(role: ChatRole.assistant, content: '第二句'),
          ChatMessage(role: ChatRole.user, content: '继续调查黑塔。'),
        ],
        latestUserMessage: '门后有什么？',
      );

      expect(pack.systemPrompt, contains('不得推翻已确认世界观'));
      expect(pack.systemPrompt, contains('雾都边境'));
      expect(pack.systemPrompt, contains('银币120枚'));
      expect(pack.systemPrompt, contains('弓兵10名'));
      expect(pack.systemPrompt, contains('黑塔债务'));
      expect(pack.systemPrompt, contains('# World Fact Memory'));
      expect(pack.systemPrompt, isNot(contains('# Structured World State')));
      expect(pack.systemPrompt, isNot(contains('资产/持有物')));
      expect(pack.systemPrompt, contains('林鸦'));
      expect(pack.systemPrompt, contains('慢热剧情'));
      expect(
        pack.messages.map((message) => message.content),
        isNot(contains('第一句')),
      );
      expect(pack.messages.last.content, '门后有什么？');
    },
  );

  test('active character prompt assigns the model to that role', () {
    final pack = const PromptCompiler().compile(
      userProfile: const UserProfile(name: '陆衡'),
      activeCharacterId: 'c1',
      world: const WorldBible(title: '雾都边境', summary: '蒸汽城邦。'),
      characters: const [
        CharacterCard(
          id: 'c1',
          name: '林鸦',
          role: '边境侦探',
          voice: '冷静、短句',
          goal: '查清黑塔失踪案',
          status: '刚拿到煤晶怀表',
        ),
      ],
      memories: const [],
      messages: const [],
      latestUserMessage: '你是谁？',
    );

    expect(pack.systemPrompt, contains('你现在扮演角色【林鸦】，正在与用户【陆衡】对话。'));
    expect(pack.systemPrompt, contains('所有回复、思考和行动判断都必须从【林鸦】的身份'));
    expect(pack.systemPrompt, contains('不得把用户【陆衡】写成【林鸦】'));
  });

  test('active character prompt includes a short immediate context recap', () {
    final pack = const PromptCompiler(recentMessageLimit: 4).compile(
      userProfile: const UserProfile(name: '陆衡'),
      activeCharacterId: 'c1',
      world: const WorldBible(title: '云城铁翼', summary: '浮空城群戏。'),
      characters: const [
        CharacterCard(
          id: 'c1',
          name: '林雅',
          role: '领航员',
          voice: '沉稳',
          goal: '护送阿来',
          status: '在黑市码头',
        ),
      ],
      memories: const [],
      messages: const [
        ChatMessage(role: ChatRole.user, content: '刚刚阿来问过你是否认识马库斯。'),
        ChatMessage(
          role: ChatRole.assistant,
          content: '林雅刚刚确认过码头东侧还能通行。',
          speakerId: 'c1',
          sceneId: 'dock',
          audienceCharacterIds: ['c1'],
          visibilityScope: MessageVisibilityScope.publicScene,
        ),
      ],
      latestUserMessage: '继续。',
    );

    expect(pack.systemPrompt, contains('刚刚发生'));
    expect(pack.systemPrompt, contains('阿来问过你'));
    expect(pack.systemPrompt, contains('东侧还能通行'));
  });

  test('world ledger is plain fact memory text without category labels', () {
    final ledger = WorldStateLedger.fromJson({
      'assets': ['银币120枚'],
      'tasks': ['修复北墙'],
    });

    expect(ledger.toPromptLines(), ['银币120枚', '修复北墙']);
    expect(ledger.toJson(), {
      'facts': ['银币120枚', '修复北墙'],
    });
  });

  test(
    'retrieved memories prefer keyword overlap when visible memory grows large',
    () {
      final compiler = const PromptCompiler(recentMessageLimit: 2);
      final memories = [
        const MemoryItem(
          id: 'related-1',
          text: '北墙弓兵只剩10名，缺少煤晶弩。',
          target: MemoryTarget.world,
          status: MemoryStatus.approved,
        ),
        const MemoryItem(
          id: 'related-2',
          text: '黑塔债务必须用银币偿还。',
          target: MemoryTarget.world,
          status: MemoryStatus.approved,
        ),
        for (var i = 0; i < 10; i++)
          MemoryItem(
            id: 'unrelated-$i',
            text: '南港商会第$i号香料账本只记录海运税。',
            target: MemoryTarget.world,
            status: MemoryStatus.approved,
          ),
      ];

      final pack = compiler.compile(
        world: const WorldBible(title: '雾都边境', summary: '蒸汽城邦。'),
        characters: const [],
        memories: memories,
        messages: const [
          ChatMessage(role: ChatRole.assistant, content: '北墙守军正在清点箭矢。'),
        ],
        latestUserMessage: '继续处理北墙弓兵和黑塔银币债务。',
      );

      expect(pack.systemPrompt, contains('北墙弓兵只剩10名'));
      expect(pack.systemPrompt, contains('黑塔债务必须用银币偿还'));
      expect(pack.systemPrompt, isNot(contains('南港商会第9号')));
    },
  );

  test(
    'image turns keep story context without replaying old image payloads',
    () {
      final compiler = const PromptCompiler(recentMessageLimit: 4);

      final pack = compiler.compile(
        userProfile: const UserProfile(name: '陆衡', persona: '穿越领主'),
        activeCharacterId: 'c1',
        world: const WorldBible(title: '霜岭哨站', summary: '边境领地正在备战。'),
        characters: const [
          CharacterCard(
            id: 'c1',
            name: '艾琳',
            role: '书记官',
            voice: '克制准确',
            goal: '维持领地账册',
            status: '正在清点粮仓',
          ),
        ],
        memories: const [
          MemoryItem(
            id: 'm1',
            text: '陆衡刚接管霜岭哨站，必须优先保护北墙。',
            target: MemoryTarget.world,
            status: MemoryStatus.approved,
          ),
        ],
        messages: const [
          ChatMessage(
            role: ChatRole.user,
            content: '这张图里的物资是什么？',
            imagePaths: ['old-supply.png'],
          ),
          ChatMessage(role: ChatRole.assistant, content: '艾琳记下了物资清单。'),
        ],
        latestUserMessage: '这张图继续看。',
        latestUserImagePaths: const ['new-scout.jpg'],
      );

      expect(pack.systemPrompt, contains('图片是当前剧情和设定中的视觉线索'));
      expect(pack.systemPrompt, contains('艾琳'));
      expect(pack.systemPrompt, contains('霜岭哨站'));
      expect(pack.systemPrompt, contains('保护北墙'));
      expect(pack.messages.first.imagePaths, isEmpty);
      expect(pack.messages.first.content, contains('[历史图片1张]'));
      expect(pack.messages.last.imagePaths, ['new-scout.jpg']);
    },
  );

  test(
    'prompt compiler scopes conversation context to the active character',
    () {
      final compiler = const PromptCompiler(recentMessageLimit: 6);

      final pack = compiler.compile(
        world: const WorldBible(title: '雾都边境', summary: '蒸汽城邦。'),
        characters: const [
          CharacterCard(
            id: 'ling',
            name: '凌',
            role: '侦察兵',
            voice: '冷静',
            goal: '护送流浪者',
            status: '戒备中',
          ),
          CharacterCard(
            id: 'kane',
            name: '凯恩',
            role: '议会部长',
            voice: '冷硬',
            goal: '清剿反抗军',
            status: '在上层城区',
          ),
        ],
        memories: const [
          MemoryItem(
            id: 'ling-memory',
            text: '凌知道备用暗号。',
            target: MemoryTarget.character,
            targetId: 'ling',
            status: MemoryStatus.approved,
          ),
          MemoryItem(
            id: 'kane-memory',
            text: '凯恩正在追捕凌。',
            target: MemoryTarget.character,
            targetId: 'kane',
            status: MemoryStatus.approved,
          ),
        ],
        messages: const [
          ChatMessage(
            role: ChatRole.user,
            content: '对凌说，备用暗号是什么？',
            visibleToCharacterIds: ['ling'],
          ),
          ChatMessage(
            role: ChatRole.assistant,
            content: '凌回答备用暗号。',
            speakerId: 'ling',
          ),
          ChatMessage(
            role: ChatRole.assistant,
            content: '凯恩下令封锁码头。',
            speakerId: 'kane',
          ),
        ],
        activeCharacterId: 'ling',
        latestUserMessage: '继续和凌对话。',
      );

      expect(pack.systemPrompt, contains('凌'));
      expect(pack.systemPrompt, isNot(contains('凯恩正在追捕凌。')));
      expect(
        pack.messages.map((message) => message.content),
        isNot(contains('凯恩下令封锁码头。')),
      );
    },
  );

  test(
    'prompt compiler hides speakerless assistant history when a character is active',
    () {
      final compiler = const PromptCompiler(recentMessageLimit: 6);

      final pack = compiler.compile(
        world: const WorldBible(title: '雾都边境', summary: '蒸汽城邦。'),
        characters: const [
          CharacterCard(
            id: 'ling',
            name: '凌',
            role: '侦察兵',
            voice: '冷静',
            goal: '护送流浪者',
            status: '戒备中',
          ),
        ],
        memories: const [],
        messages: const [
          ChatMessage(
            role: ChatRole.assistant,
            content: '这段旁白不该跟着角色切换。',
          ),
        ],
        activeCharacterId: 'ling',
        latestUserMessage: '继续。',
      );

      expect(pack.messages.map((message) => message.content), isNot(contains('这段旁白不该跟着角色切换。')));
    },
  );

  test(
    'prompt compiler keeps scoped history when active character id is stale',
    () {
      final compiler = const PromptCompiler(recentMessageLimit: 8);

      final pack = compiler.compile(
        world: const WorldBible(title: '雾都边境', summary: '蒸汽城邦。'),
        characters: const [
          CharacterCard(
            id: 'kane',
            name: '凯恩',
            role: '安全部长',
            voice: '冷峻',
            goal: '追捕反抗军',
            status: '正在封锁码头',
          ),
        ],
        memories: const [],
        messages: const [
          ChatMessage(
            role: ChatRole.user,
            content: '只对凌说备用暗号。',
            visibleToCharacterIds: ['ling'],
          ),
          ChatMessage(
            role: ChatRole.assistant,
            content: '凌记住了备用暗号。',
            speakerId: 'ling',
          ),
          ChatMessage(
            role: ChatRole.assistant,
            content: '凯恩封锁码头。',
            speakerId: 'kane',
          ),
          ChatMessage(
            role: ChatRole.assistant,
            content: '无归属旁白。',
          ),
        ],
        activeCharacterId: 'ling',
        latestUserMessage: '继续。',
      );

      final context = pack.messages.map((message) => message.content);
      expect(context, contains('只对凌说备用暗号。'));
      expect(context, contains('凌记住了备用暗号。'));
      expect(context, isNot(contains('凯恩封锁码头。')));
      expect(context, isNot(contains('无归属旁白。')));
    },
  );

  test(
    'same scene public messages and present limited characters are visible to active role',
    () {
      final compiler = const PromptCompiler(recentMessageLimit: 8);

      final pack = compiler.compile(
        world: const WorldBible(title: '云城铁翼', summary: '浮空城群戏。'),
        characters: const [
          CharacterCard(
            id: 'linya',
            name: '林雅',
            role: '领航员',
            voice: '沉稳',
            goal: '护送阿来',
            status: '在黑市码头',
          ),
          CharacterCard(
            id: 'marcus',
            name: '马库斯',
            role: '佣兵队长',
            voice: '粗粝',
            goal: '守住码头',
            status: '和林雅同处码头',
          ),
          CharacterCard(
            id: 'alai',
            name: '阿来',
            role: '流浪者',
            voice: '谨慎',
            goal: '寻找落脚点',
            status: '站在两人身边',
          ),
        ],
        memories: const [],
        messages: const [
          ChatMessage(
            role: ChatRole.assistant,
            content: '马库斯当众说：东侧升降梯还能用。',
            speakerId: 'marcus',
            sceneId: 'dock',
            audienceCharacterIds: ['linya', 'marcus', 'alai'],
            visibilityScope: MessageVisibilityScope.publicScene,
          ),
          ChatMessage(
            role: ChatRole.assistant,
            content: '马库斯低声只告诉阿来一条私密暗号。',
            speakerId: 'marcus',
            sceneId: 'dock',
            audienceCharacterIds: ['alai'],
            visibilityScope: MessageVisibilityScope.directed,
          ),
        ],
        activeCharacterId: 'linya',
        latestUserMessage: '林雅继续观察。',
      );

      expect(pack.systemPrompt, contains('马库斯'));
      expect(pack.systemPrompt, contains('阿来'));
      final context = pack.messages.map((message) => message.content).join('\n');
      expect(context, contains('东侧升降梯还能用'));
      expect(context, isNot(contains('私密暗号')));
    },
  );
}
