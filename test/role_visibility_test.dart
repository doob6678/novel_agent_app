import 'package:flutter_test/flutter_test.dart';
import 'package:novel_agent_app/core/domain.dart';
import 'package:novel_agent_app/core/prompt_compiler.dart';

void main() {
  test(
    'prompt compiler isolates character memories by active speaker visibility',
    () {
      final compiler = const PromptCompiler(recentMessageLimit: 6);
      final pack = compiler.compile(
        userProfile: const UserProfile(name: '杜白', persona: '慢热剧情玩家'),
        activeCharacterId: 'detective',
        world: const WorldBible(title: '雾都边境', summary: '蒸汽城邦。'),
        characters: const [
          CharacterCard(
            id: 'detective',
            name: '林鸦',
            role: '侦探',
            voice: '冷静',
            goal: '查案',
            status: '在黑塔门口',
            visibility: CharacterVisibility.limited,
          ),
          CharacterCard(
            id: 'princess',
            name: '伊莲',
            role: '失踪公主',
            voice: '克制',
            goal: '隐藏身份',
            status: '未登场',
            visibility: CharacterVisibility.private,
          ),
        ],
        memories: const [
          MemoryItem(
            id: 'w1',
            text: '王都北方有黑塔。',
            target: MemoryTarget.world,
            status: MemoryStatus.approved,
          ),
          MemoryItem(
            id: 'd1',
            text: '林鸦知道煤晶怀表来自黑塔。',
            target: MemoryTarget.character,
            targetId: 'detective',
            status: MemoryStatus.approved,
          ),
          MemoryItem(
            id: 'p1',
            text: '伊莲真实身份是公主。',
            target: MemoryTarget.character,
            targetId: 'princess',
            status: MemoryStatus.approved,
          ),
        ],
        messages: const [],
        latestUserMessage: '你看到了什么？',
      );

      expect(pack.systemPrompt, contains('杜白'));
      expect(pack.systemPrompt, contains('林鸦知道煤晶怀表'));
      expect(pack.systemPrompt, contains('王都北方有黑塔'));
      expect(pack.systemPrompt, isNot(contains('伊莲真实身份')));
      expect(pack.systemPrompt, isNot(contains('失踪公主')));
    },
  );

  test(
    'prompt compiler includes memories explicitly authorized for active character',
    () {
      final compiler = const PromptCompiler(recentMessageLimit: 6);
      final pack = compiler.compile(
        activeCharacterId: 'detective',
        world: const WorldBible(title: '雾都边境', summary: '蒸汽城邦。'),
        characters: const [
          CharacterCard(
            id: 'detective',
            name: '林鸦',
            role: '侦探',
            voice: '冷静',
            goal: '查案',
            status: '在黑塔门口',
            visibleMemoryIds: ['p1'],
          ),
          CharacterCard(
            id: 'princess',
            name: '伊莲',
            role: '失踪公主',
            voice: '克制',
            goal: '隐藏身份',
            status: '未登场',
            visibility: CharacterVisibility.private,
          ),
        ],
        memories: const [
          MemoryItem(
            id: 'p1',
            text: '伊莲真实身份是公主。',
            target: MemoryTarget.character,
            targetId: 'princess',
            status: MemoryStatus.approved,
          ),
        ],
        messages: const [],
        latestUserMessage: '继续调查。',
      );

      expect(pack.systemPrompt, contains('伊莲真实身份是公主'));
      expect(pack.systemPrompt, isNot(contains('失踪公主')));
    },
  );
}
