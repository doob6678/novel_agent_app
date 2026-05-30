import 'domain.dart';

import 'token_budget.dart';

class PromptCompiler {
  const PromptCompiler({this.recentMessageLimit = 12});

  final int recentMessageLimit;

  PromptPack compile({
    UserProfile userProfile = const UserProfile(),
    String? activeCharacterId,
    required WorldBible world,
    required List<CharacterCard> characters,
    required List<MemoryItem> memories,
    required List<ChatMessage> messages,
    required String latestUserMessage,
    List<String> latestUserImagePaths = const [],
  }) {
    final activeCharacter = activeCharacterId == null
        ? null
        : characters.cast<CharacterCard?>().firstWhere(
            (character) => character?.id == activeCharacterId,
            orElse: () => null,
          );
    final approvedMemories = memories
        .where((memory) => _isMemoryVisible(memory, activeCharacter))
        .toList();
    final visibleCharacters = characters.where((character) {
      if (activeCharacterId == null) {
        return character.visibility != CharacterVisibility.private;
      }
      return character.id == activeCharacterId ||
          character.visibility == CharacterVisibility.public;
    }).toList();
    final recentMessages = ContextWindowPolicy.fixed(
      recentMessageLimit,
    ).select(messages);

    return PromptPack(
      systemPrompt: [
        '你正在和用户共同创作一个连续小说世界。',
        '不得推翻已确认世界观。不得把角色临时猜测当成事实。',
        '新增重要设定必须与已确认设定兼容；如果不确定，请在剧情中自然提出并保持为待确认。',
        '保持小说感：优先写场景、行动、对白和悬念，不要像问答助手一样解释。',
        '当前可见性边界：角色只能知道本轮注入给它的角色卡、世界观、对话和记忆；不得读取其他私密角色设定。',
        '',
        '# User Profile',
        '用户名字：${userProfile.name}',
        if (userProfile.persona.trim().isNotEmpty)
          '用户人设：${userProfile.persona}',
        if (userProfile.status.trim().isNotEmpty)
          '用户当前状态：${userProfile.status}',
        if (userProfile.assets.trim().isNotEmpty)
          '用户资产/持有物：${userProfile.assets}',
        if (userProfile.background.trim().isNotEmpty)
          '用户自然背景：${userProfile.background}',
        '',
        '# Active Speaker',
        if (activeCharacter == null)
          '当前没有指定发言角色。'
        else
          _formatCharacter(activeCharacter),
        '',
        '# Active World Bible',
        '标题：${world.title}',
        if (world.summary.trim().isNotEmpty) '摘要：${world.summary}',
        if (world.narrativeBackground.trim().isNotEmpty)
          '自然背景：${world.narrativeBackground}',
        if (world.currentScene.trim().isNotEmpty) '当前场景：${world.currentScene}',
        if (world.rules.isNotEmpty) '硬规则：${world.rules.join('；')}',
        if (world.stateLedger.hasData) '',
        if (world.stateLedger.hasData) '# Structured World State',
        if (world.stateLedger.hasData) ...world.stateLedger.toPromptLines(),
        '',
        '# Active Character Cards',
        if (visibleCharacters.isEmpty)
          '暂无可见角色卡。'
        else
          ...visibleCharacters.map(_formatCharacter),
        '',
        '# Retrieved Memories',
        if (approvedMemories.isEmpty)
          '暂无已确认长期记忆。'
        else
          ...approvedMemories.map(_formatMemory),
        '',
        '# Output Contract',
        '直接续写当前剧情。需要新增世界观时，用自然叙事呈现，不要擅自改写已确认设定。',
      ].join('\n'),
      messages: [
        ...recentMessages,
        ChatMessage(
          role: ChatRole.user,
          content: latestUserMessage,
          imagePaths: latestUserImagePaths,
        ),
      ],
    );
  }

  bool _isMemoryVisible(MemoryItem memory, CharacterCard? activeCharacter) {
    if (memory.status != MemoryStatus.approved) {
      return false;
    }
    if (memory.target != MemoryTarget.character) {
      return true;
    }
    if (activeCharacter == null) {
      return false;
    }
    return memory.targetId == activeCharacter.id ||
        activeCharacter.visibleMemoryIds.contains(memory.id);
  }

  String _formatCharacter(CharacterCard character) {
    return '- ${character.name}：${character.role}；目标：${character.goal}；语气：${character.voice}；状态：${character.status}；可见性：${character.visibility.label}；额外可见记忆：${character.visibleMemoryIds.length}条';
  }

  String _formatMemory(MemoryItem memory) {
    return '- [${memory.target.label}] ${memory.text}';
  }
}
