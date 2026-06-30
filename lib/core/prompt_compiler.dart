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
    int? recentMessageLimitOverride,
  }) {
    final contextPolicy = _contextPolicy(recentMessageLimitOverride);
    final activeCharacter = activeCharacterId == null
        ? null
        : characters.cast<CharacterCard?>().firstWhere(
            (character) => character?.id == activeCharacterId,
            orElse: () => null,
          );
    final visibleMemories = memories
        .where((memory) => _isMemoryVisible(memory, activeCharacter))
        .toList();
    final approvedMemories = _retrieveRelevantMemories(
      visibleMemories: visibleMemories,
      activeCharacter: activeCharacter,
      activeCharacterId: activeCharacterId,
      world: world,
      messages: messages,
      latestUserMessage: latestUserMessage,
      contextPolicy: contextPolicy,
    );
    final scopedMessages = _scopeMessagesToActiveCharacter(
      messages,
      activeCharacter,
      activeCharacterId: activeCharacterId,
    );
    final recentMessages = contextPolicy.select(scopedMessages);
    final presentCharacterIds = _presentCharacterIds(recentMessages);
    final visibleCharacters = characters.where((character) {
      if (activeCharacterId == null) {
        return character.visibility != CharacterVisibility.private;
      }
      return character.id == activeCharacterId ||
          character.visibility == CharacterVisibility.public ||
          presentCharacterIds.contains(character.id);
    }).toList();
    final contextualMessages = recentMessages
        .map(_sanitizeContextMessage)
        .toList();
    final immediateRecap = _buildImmediateRecap(contextualMessages);

    return PromptPack(
      systemPrompt: [
        '你正在和用户共同创作一个连续小说世界。',
        '不得推翻已确认世界观。不得把角色临时猜测当成事实。',
        '新增重要设定必须与已确认设定兼容；如果不确定，请在剧情中自然提出并保持为待确认。',
        '保持小说感：优先写场景、行动、对白和悬念，不要像问答助手一样解释。',
        '当前可见性边界：角色只能知道本轮注入给它的角色卡、世界观、对话和记忆；不得读取其他私密角色设定。',
        '图片是当前剧情和设定中的视觉线索；历史图片不要重复发送，只保留最近一轮图片输入。',
        if (activeCharacter == null)
          '当前没有指定角色时，你是小说旁白与主持者，不要假装自己是用户。'
        else ...[
          '你现在扮演角色【${activeCharacter.name}】，正在与用户【${userProfile.name}】对话。',
          '所有回复、思考和行动判断都必须从【${activeCharacter.name}】的身份、记忆、语气、目标和可见信息出发。',
          '不得把用户【${userProfile.name}】写成【${activeCharacter.name}】，也不得让【${activeCharacter.name}】替用户说话或和自己对话。',
        ],
        if (immediateRecap.isNotEmpty) ...[
          '',
          '# 刚刚发生',
          ...immediateRecap,
        ],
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
        if (world.stateLedger.hasData) '# World Fact Memory',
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
        '如果用户发图或追问图片，仍必须以当前发言角色和世界视角回答，不要自称通用 AI 助手。',
      ].join('\n'),
      messages: [
        ...contextualMessages,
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

  List<MemoryItem> _retrieveRelevantMemories({
    required List<MemoryItem> visibleMemories,
    required CharacterCard? activeCharacter,
    required String? activeCharacterId,
    required WorldBible world,
    required List<ChatMessage> messages,
    required String latestUserMessage,
    required ContextWindowPolicy contextPolicy,
  }) {
    const maxRetrievedMemories = 8;
    if (visibleMemories.length <= maxRetrievedMemories) {
      return visibleMemories;
    }

    final queryTerms = _keywordSet(
      [
        latestUserMessage,
        world.title,
        world.summary,
        world.currentScene,
        if (activeCharacter != null) activeCharacter.name,
        if (activeCharacter != null) activeCharacter.role,
        if (activeCharacter != null) activeCharacter.status,
        ...contextPolicy
            .select(
              _scopeMessagesToActiveCharacter(
                messages,
                activeCharacter,
                activeCharacterId: activeCharacterId,
              ),
            )
            .map((message) => message.content),
      ].join('\n'),
    );
    final pinned = visibleMemories.where(
      (memory) => _isPinnedMemory(memory, activeCharacter),
    );
    final pinnedIds = pinned.map((memory) => memory.id).toSet();
    final scored = [
      for (final memory in visibleMemories)
        if (!pinnedIds.contains(memory.id))
          (memory: memory, score: _memoryScore(memory, queryTerms)),
    ]..sort((a, b) => b.score.compareTo(a.score));
    final relevant = scored
        .where((item) => item.score > 0)
        .map((item) => item.memory)
        .take(maxRetrievedMemories - pinnedIds.length)
        .toList();
    final selected = [...pinned, ...relevant];
    if (selected.isNotEmpty) {
      return selected.take(maxRetrievedMemories).toList();
    }
    return visibleMemories.take(4).toList();
  }

  List<ChatMessage> _scopeMessagesToActiveCharacter(
    List<ChatMessage> messages,
    CharacterCard? activeCharacter,
    {String? activeCharacterId,
  }) {
    if (activeCharacter == null && activeCharacterId == null) {
      return messages;
    }
    final activeId = activeCharacter?.id ?? activeCharacterId!;
    return [
      for (final message in messages)
        if (_isMessageVisibleToActiveCharacter(message, activeId)) message,
    ];
  }

  bool _isMessageVisibleToActiveCharacter(
    ChatMessage message,
    String activeCharacterId,
  ) {
    if (message.visibilityScope != MessageVisibilityScope.legacy) {
      return _isScopedMessageVisible(message, activeCharacterId);
    }
    if (message.visibleToCharacterIds.contains(activeCharacterId)) {
      return true;
    }
    if (message.role == ChatRole.user) {
      return message.visibleToCharacterIds.isEmpty;
    }
    if (message.speakerId == activeCharacterId) {
      return true;
    }
    return false;
  }

  bool _isScopedMessageVisible(ChatMessage message, String activeCharacterId) {
    if (message.speakerId == activeCharacterId) {
      return true;
    }
    if (message.visibleToCharacterIds.contains(activeCharacterId) ||
        message.audienceCharacterIds.contains(activeCharacterId)) {
      return true;
    }
    return switch (message.visibilityScope) {
      MessageVisibilityScope.publicScene => message.role == ChatRole.user &&
          message.audienceCharacterIds.isEmpty &&
          message.visibleToCharacterIds.isEmpty,
      MessageVisibilityScope.narrator => true,
      MessageVisibilityScope.directed ||
      MessageVisibilityScope.private ||
      MessageVisibilityScope.legacy => false,
    };
  }

  Set<String> _presentCharacterIds(List<ChatMessage> messages) {
    final ids = <String>{};
    for (final message in messages) {
      if (message.visibilityScope != MessageVisibilityScope.publicScene) {
        continue;
      }
      final speakerId = message.speakerId;
      if (speakerId != null && speakerId.isNotEmpty) {
        ids.add(speakerId);
      }
      ids.addAll(message.audienceCharacterIds);
    }
    return ids;
  }

  ContextWindowPolicy _contextPolicy(int? override) {
    final limit = override ?? recentMessageLimit;
    return limit < 0
        ? const ContextWindowPolicy.unlimited()
        : ContextWindowPolicy.fixed(limit);
  }

  bool _isPinnedMemory(MemoryItem memory, CharacterCard? activeCharacter) {
    if (activeCharacter == null || memory.target != MemoryTarget.character) {
      return false;
    }
    return memory.targetId == activeCharacter.id ||
        activeCharacter.visibleMemoryIds.contains(memory.id);
  }

  int _memoryScore(MemoryItem memory, Set<String> queryTerms) {
    if (queryTerms.isEmpty) {
      return 0;
    }
    final memoryTerms = _keywordSet(memory.text);
    var score = 0;
    for (final term in queryTerms) {
      if (memoryTerms.contains(term)) {
        score += term.length >= 3 ? 2 : 1;
      }
    }
    return score;
  }

  Set<String> _keywordSet(String text) {
    final normalized = text.toLowerCase();
    final tokens = normalized
        .split(RegExp(r'[^a-z0-9\u4e00-\u9fff]+'))
        .map((token) => token.trim())
        .where((token) => token.length >= 2)
        .toSet();
    final terms = <String>{...tokens};
    for (final token in tokens) {
      if (!_containsCjk(token)) {
        continue;
      }
      for (var i = 0; i < token.length - 1; i++) {
        terms.add(token.substring(i, i + 2));
      }
      for (var i = 0; i < token.length - 2; i++) {
        terms.add(token.substring(i, i + 3));
      }
    }
    return terms;
  }

  bool _containsCjk(String token) {
    return RegExp(r'[\u4e00-\u9fff]').hasMatch(token);
  }

  String _formatCharacter(CharacterCard character) {
    final gender = character.gender.trim().isEmpty
        ? ''
        : '；性别：${character.gender.trim()}';
    final chatState = character.canChat
        ? '可直接对话'
        : '不可直接对话：${character.chatLockedReason.trim().isEmpty ? '原因未确认' : character.chatLockedReason.trim()}';
    return '- ${character.name}：${character.role}$gender；目标：${character.goal}；语气：${character.voice}；状态：${character.status}；可见性：${character.visibility.label}；对话状态：$chatState；额外可见记忆：${character.visibleMemoryIds.length}条';
  }

  String _formatMemory(MemoryItem memory) {
    return '- [${memory.target.label}] ${memory.text}';
  }

  ChatMessage _sanitizeContextMessage(ChatMessage message) {
    if (message.imagePaths.isEmpty) {
      return message;
    }
    final note = ' [历史图片${message.imagePaths.length}张]';
    final content = message.content.trim().isEmpty
        ? note.trim()
        : '${message.content}$note';
    return message.copyWith(content: content, imagePaths: const []);
  }

  List<String> _buildImmediateRecap(List<ChatMessage> messages) {
    if (messages.isEmpty) {
      return const [];
    }
    final lastMessages = messages.length <= 4
        ? messages
        : messages.sublist(messages.length - 4);
    final recap = <String>[];
    for (final message in lastMessages) {
      final text = message.content.trim();
      if (text.isEmpty) {
        continue;
      }
      final label = switch (message.role) {
        ChatRole.user => '用户',
        ChatRole.assistant => message.speakerId?.trim().isNotEmpty == true
            ? message.speakerId!
            : '旁白',
        ChatRole.system => '系统',
      };
      recap.add('- $label：$text');
    }
    return recap;
  }
}
