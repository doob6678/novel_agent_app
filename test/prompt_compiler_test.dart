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
}
