import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'domain.dart';
import 'memory_deduper.dart';
import 'memory_extractor.dart';
import 'openai_chat_client.dart';
import 'prompt_compiler.dart';
import 'repository.dart';
import 'token_budget.dart';

enum ConversationExportFormat { markdown, json }

class ConversationExport {
  const ConversationExport({
    required this.fileName,
    required this.mimeType,
    required this.content,
  });

  final String fileName;
  final String mimeType;
  final String content;
}

class NovelAgentController extends ChangeNotifier {
  NovelAgentController({
    required NovelAgentRepository repository,
    required OpenAiChatClient client,
    required PromptCompiler promptCompiler,
    required MemoryExtractor memoryExtractor,
    required ProviderConfig initialConfig,
    MemoryDeduper? memoryDeduper,
    Uuid? uuid,
  }) : _repository = repository,
       _client = client,
       _promptCompiler = promptCompiler,
       _memoryExtractor = memoryExtractor,
       _memoryDeduper = memoryDeduper ?? MemoryDeduper(),
       _uuid = uuid ?? const Uuid(),
       _config = initialConfig;

  final NovelAgentRepository _repository;
  final OpenAiChatClient _client;
  final PromptCompiler _promptCompiler;
  final MemoryExtractor _memoryExtractor;
  final MemoryDeduper _memoryDeduper;
  final Uuid _uuid;

  AppSettings _settings = const AppSettings();
  List<Sandbox> _sandboxes = const [];
  String? _currentSandboxId;
  String? _currentConversationId;
  ProviderConfig _config;
  UserProfile _userProfile = const UserProfile();
  WorldBible _world = const WorldBible(title: '', summary: '');
  List<CharacterCard> _characters = const [];
  List<ChatMessage> _messages = const [];
  List<MemoryItem> _memories = const [];
  String? _activeCharacterId;
  ChatUsage _lastUsage = const ChatUsage();
  int _estimatedContextTokens = 0;
  bool _isLoading = false;
  String? _errorMessage;
  bool _loaded = false;
  int _generationEpoch = 0;
  bool _isRecoveringPending = false;
  bool _messagesHydrated = false;
  bool _isCompressing = false;
  String _scenarioPreview = '';
  String _compressionPreview = '';

  AppThemeMode get themeMode => _settings.themeMode;
  List<Sandbox> get sandboxes => _sandboxes;
  String? get currentSandboxId => _currentSandboxId;
  String? get currentConversationId => _currentConversationId;
  Sandbox get currentSandbox => _sandboxes.firstWhere(
    (sandbox) => sandbox.id == _currentSandboxId,
    orElse: () => _sandboxes.first,
  );
  Conversation get currentConversation =>
      currentSandbox.conversations.firstWhere(
        (conversation) => conversation.id == _currentConversationId,
        orElse: () => currentSandbox.conversations.first,
      );
  ProviderConfig get config => _config;
  UserProfile get userProfile => _userProfile;
  WorldBible get world => _world;
  List<CharacterCard> get characters =>
      _characters.where((character) => !character.isArchived).toList();
  List<CharacterCard> get archivedCharacters =>
      _characters.where((character) => character.isArchived).toList();
  List<CharacterCard> get allCharacters => _characters;
  List<ChatMessage> get messages => _messages;
  List<MemoryItem> get memories => _memories;
  Map<MemoryLayer, List<MemoryItem>> visibleMemoriesByLayerForCharacter(
    String? characterId,
  ) {
    final character = characterId == null
        ? null
        : _characters
              .where((character) => !character.isArchived)
              .cast<CharacterCard?>()
              .firstWhere(
                (character) => character?.id == characterId,
                orElse: () => null,
              );
    final grouped = {
      for (final layer in MemoryLayer.values) layer: <MemoryItem>[],
    };
    for (final memory in _memories) {
      if (!_isMemoryVisibleToCharacter(memory, character)) {
        continue;
      }
      grouped[memory.layer]!.add(memory);
    }
    return grouped;
  }

  List<NovelChapter> get novelChapters => currentConversation.novelChapters;
  String? get activeCharacterId => _activeCharacterId;
  CharacterCard? get activeCharacter {
    if (_activeCharacterId == null) {
      return null;
    }
    for (final character in characters) {
      if (character.id == _activeCharacterId) {
        return character;
      }
    }
    return null;
  }

  bool _isMemoryVisibleToCharacter(
    MemoryItem memory,
    CharacterCard? character,
  ) {
    if (memory.status != MemoryStatus.approved) {
      return false;
    }
    if (memory.target != MemoryTarget.character) {
      return true;
    }
    if (character == null) {
      return false;
    }
    return memory.targetId == character.id ||
        character.visibleMemoryIds.contains(memory.id);
  }

  ChatUsage get lastUsage => _lastUsage;
  int get estimatedContextTokens => _estimatedContextTokens;
  int get currentContextEstimateTokens => _estimatedContextTokens;
  int get realApiUsageTokens => _messages.fold<int>(
    0,
    (sum, message) =>
        message.usageEstimated ? sum : sum + (message.totalTokens ?? 0),
  );
  int get apiUsageTokens => realApiUsageTokens;
  int get estimatedUsageTokens => _messages.fold<int>(
    0,
    (sum, message) =>
        message.usageEstimated ? sum + (message.totalTokens ?? 0) : sum,
  );
  int get totalTrackedTokens => realApiUsageTokens + estimatedUsageTokens;
  int get tokenDisplayCount => totalTrackedTokens;

  bool get tokenDisplayUsesApiUsage => false;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get isLoaded => _loaded;
  bool get messagesHydrated => _messagesHydrated;
  bool get isCompressing => _isCompressing;
  String get scenarioPreview => _scenarioPreview;
  String get compressionPreview => _compressionPreview;

  Future<void> load({bool hydrateMessages = true}) async {
    _settings = (await _repository.loadAppSettings()) ?? const AppSettings();
    _sandboxes = await _repository.loadSandboxes();
    if (_sandboxes.isEmpty) {
      _sandboxes = [_createDefaultSandbox()];
    }
    final savedProviderConfig = await _repository.loadProviderConfig();
    if (savedProviderConfig == null) {
      final selectedId =
          _settings.activeSandboxId ??
          (_sandboxes.isEmpty ? null : _sandboxes.first.id);
      final selectedSandbox = selectedId == null
          ? null
          : _sandboxes.firstWhere(
              (sandbox) => sandbox.id == selectedId,
              orElse: () => _sandboxes.first,
            );
      if (selectedSandbox != null) {
        _config = selectedSandbox.providerConfig;
      }
    } else {
      _config = savedProviderConfig;
      _sandboxes = _sandboxes
          .map(
            (sandbox) => sandbox.copyWith(providerConfig: savedProviderConfig),
          )
          .toList();
    }
    _currentSandboxId = _settings.activeSandboxId;
    if (_currentSandboxId == null ||
        !_sandboxes.any((sandbox) => sandbox.id == _currentSandboxId)) {
      _currentSandboxId = _sandboxes.first.id;
    }
    await _loadCurrentSandboxState(hydrateMessages: hydrateMessages);
    _recalculateEstimatedContextTokens();
    _loaded = true;
    notifyListeners();
  }

  Future<void> hydrateActiveConversationMessages({bool notify = true}) async {
    await _hydrateCurrentConversationMessages();
    _recalculateEstimatedContextTokens();
    if (notify) {
      notifyListeners();
    }
  }

  Future<void> recoverInterruptedGeneration() async {
    if (!_loaded || _isLoading || _isRecoveringPending) {
      return;
    }
    if (!_messagesHydrated) {
      await hydrateActiveConversationMessages();
    }
    final pending = await _repository.loadPendingGeneration();
    if (pending == null) {
      return;
    }
    if (pending.sandboxId != _currentSandboxId ||
        pending.conversationId != _currentConversationId) {
      return;
    }
    final index = _messages.indexWhere(
      (message) => message.id == pending.userMessageId,
    );
    if (index < 0 || _messages[index].role != ChatRole.user) {
      await _repository.savePendingGeneration(null);
      return;
    }
    final userMessage = _messages[index];
    final hasCompletedAssistant = _messages
        .skip(index + 1)
        .any(
          (message) =>
              message.role == ChatRole.assistant &&
              message.content.trim().isNotEmpty,
        );
    if (hasCompletedAssistant) {
      await _repository.savePendingGeneration(null);
      return;
    }

    _isRecoveringPending = true;
    _messages = _messages.take(index + 1).toList();
    _syncCurrentConversation();
    _errorMessage = '正在恢复上次未完成的回复。';
    _recalculateEstimatedContextTokens();
    await _persistConversationProgress();
    notifyListeners();
    try {
      await _generateAssistantForUserMessage(
        userMessage,
        targetCharacterId: pending.targetCharacterId,
      );
    } finally {
      _isRecoveringPending = false;
    }
  }

  void loadSeedData({
    required WorldBible world,
    UserProfile userProfile = const UserProfile(),
    required List<CharacterCard> characters,
    required List<MemoryItem> memories,
    required List<ChatMessage> messages,
  }) {
    _world = world;
    _userProfile = userProfile;
    _characters = characters;
    _activeCharacterId = characters.isEmpty ? null : characters.first.id;
    _memories = memories;
    _messages = messages;
    _messagesHydrated = true;
    final now = DateTime.now();
    final conversation = Conversation(
      id: 'seed-conversation',
      name: '测试对话',
      messages: messages,
      createdAt: now,
      updatedAt: now,
    );
    _sandboxes = [
      Sandbox(
        id: 'seed-sandbox',
        name: '测试沙盒',
        providerConfig: _config,
        userProfile: userProfile,
        world: world,
        characters: characters,
        memories: memories,
        conversations: [conversation],
        activeConversationId: conversation.id,
        activeCharacterId: _activeCharacterId,
        createdAt: now,
        updatedAt: now,
      ),
    ];
    _currentSandboxId = 'seed-sandbox';
    _currentConversationId = conversation.id;
    _recalculateEstimatedContextTokens();
    _loaded = true;
    notifyListeners();
  }

  Future<void> updateProviderConfig(ProviderConfig config) async {
    if (_isLoading) {
      _generationEpoch++;
      _isLoading = false;
      _lastUsage = const ChatUsage();
      await _repository.savePendingGeneration(null);
      _removeTrailingEmptyAssistantPlaceholder();
    }
    final normalizedConfig = config.withActiveProvider(config.activeProviderId);
    _config = normalizedConfig;
    _errorMessage = null;
    _sandboxes = [
      for (final sandbox in _sandboxes)
        sandbox.copyWith(
          providerConfig: normalizedConfig,
          updatedAt: DateTime.now(),
        ),
    ];
    await _repository.saveProviderConfig(normalizedConfig);
    await _repository.saveSandboxes(_sandboxes);
    _recalculateEstimatedContextTokens();
    notifyListeners();
  }

  Future<void> updateThemeMode(AppThemeMode themeMode) async {
    _settings = _settings.copyWith(
      themeMode: themeMode,
      activeSandboxId: _currentSandboxId,
    );
    await _repository.saveAppSettings(_settings);
    notifyListeners();
  }

  Future<void> updateUserProfile(UserProfile userProfile) async {
    _userProfile = userProfile;
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(userProfile: userProfile),
    );
    await _repository.saveUserProfile(userProfile);
    await _repository.saveSandboxes(_sandboxes);
    notifyListeners();
  }

  Future<void> updateWorld(WorldBible world) async {
    _world = world;
    _updateCurrentSandbox((sandbox) => sandbox.copyWith(world: world));
    await _repository.saveWorldBible(world);
    await _repository.saveSandboxes(_sandboxes);
    notifyListeners();
  }

  Future<void> updateCharacters(List<CharacterCard> characters) async {
    final incomingIds = characters.map((character) => character.id).toSet();
    _characters = [
      ...characters,
      for (final character in _characters)
        if (character.isArchived && !incomingIds.contains(character.id))
          character,
    ];
    if (_activeCharacterId == null ||
        !this.characters.any(
          (character) =>
              character.id == _activeCharacterId && character.canChat,
        )) {
      _activeCharacterId = _firstChatableCharacterId();
    }
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(
        characters: _characters,
        activeCharacterId: _activeCharacterId,
      ),
    );
    await _repository.saveCharacters(characters);
    await _repository.saveSandboxes(_sandboxes);
    notifyListeners();
  }

  void selectActiveCharacter(String? characterId) {
    if (characterId == null) {
      _activeCharacterId = null;
      _errorMessage = null;
    } else {
      final character = characters.cast<CharacterCard?>().firstWhere(
        (item) => item?.id == characterId,
        orElse: () => null,
      );
      if (character == null) {
        _activeCharacterId = null;
      } else if (!character.canChat) {
        final reason = character.chatLockedReason.trim();
        _errorMessage = reason.isEmpty ? '该角色当前不可直接对话。' : reason;
        notifyListeners();
        return;
      } else {
        _activeCharacterId = characterId;
        _errorMessage = null;
      }
    }
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(activeCharacterId: _activeCharacterId),
    );
    _repository.saveSandboxes(_sandboxes);
    notifyListeners();
  }

  String? _firstChatableCharacterId() {
    for (final character in characters) {
      if (character.canChat) {
        return character.id;
      }
    }
    return null;
  }

  Future<void> archiveCharacter(String characterId) async {
    final now = DateTime.now();
    var changed = false;
    _characters = [
      for (final character in _characters)
        if (character.id == characterId && !character.isArchived)
          character.copyWith(archivedAt: now)
        else
          character,
    ];
    changed = _characters.any(
      (character) => character.id == characterId && character.isArchived,
    );
    if (!changed) {
      return;
    }
    if (_activeCharacterId == characterId) {
      _activeCharacterId = _firstChatableCharacterId();
    }
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(
        characters: _characters,
        activeCharacterId: _activeCharacterId,
      ),
    );
    await _repository.saveCharacters(_characters);
    await _repository.saveSandboxes(_sandboxes);
    notifyListeners();
  }

  Future<void> restoreCharacter(String characterId) async {
    var changed = false;
    _characters = [
      for (final character in _characters)
        if (character.id == characterId && character.isArchived)
          character.copyWith(clearArchivedAt: true)
        else
          character,
    ];
    changed = _characters.any(
      (character) => character.id == characterId && !character.isArchived,
    );
    if (!changed) {
      return;
    }
    _activeCharacterId ??= _firstChatableCharacterId();
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(
        characters: _characters,
        activeCharacterId: _activeCharacterId,
      ),
    );
    await _repository.saveCharacters(_characters);
    await _repository.saveSandboxes(_sandboxes);
    notifyListeners();
  }

  Future<Sandbox> createSandbox({required String name}) async {
    final now = DateTime.now();
    final cleanName = name.trim().isEmpty ? '新沙盒' : name.trim();
    final conversation = Conversation(
      id: _uuid.v4(),
      name: '默认对话',
      createdAt: now,
      updatedAt: now,
    );
    final sandbox = Sandbox(
      id: _uuid.v4(),
      name: cleanName,
      providerConfig: _config,
      userProfile: UserProfile(
        name: _userProfile.name,
        avatarPath: _userProfile.avatarPath,
      ),
      world: WorldBible(
        title: cleanName,
        summary: '',
        displayTitle: _compactGeneratedTitle(cleanName),
      ),
      characters: const [],
      memories: const [],
      conversations: [conversation],
      activeConversationId: conversation.id,
      activeCharacterId: null,
      createdAt: now,
      updatedAt: now,
    );
    _sandboxes = [..._sandboxes, sandbox];
    _currentSandboxId = sandbox.id;
    _settings = _settings.copyWith(activeSandboxId: sandbox.id);
    _clearScenarioPreview();
    await _loadCurrentSandboxState();
    await _persist();
    notifyListeners();
    return sandbox;
  }

  Future<void> updateSandbox(String sandboxId, {String? name}) async {
    final trimmedName = name?.trim();
    if (trimmedName == null || trimmedName.isEmpty) {
      return;
    }
    var changed = false;
    _sandboxes = [
      for (final sandbox in _sandboxes)
        if (sandbox.id == sandboxId)
          sandbox.copyWith(name: trimmedName, updatedAt: DateTime.now())
        else
          sandbox,
    ];
    changed = _sandboxes.any(
      (sandbox) => sandbox.id == sandboxId && sandbox.name == trimmedName,
    );
    if (!changed) {
      return;
    }
    await _persist();
    notifyListeners();
  }

  Future<bool> deleteSandbox(String sandboxId) async {
    if (_sandboxes.length <= 1) {
      return false;
    }
    final index = _sandboxes.indexWhere((sandbox) => sandbox.id == sandboxId);
    if (index < 0) {
      return false;
    }
    final removed = _sandboxes[index];
    for (final conversation in removed.conversations) {
      await _repository.deleteConversationMessages(removed.id, conversation.id);
    }
    _sandboxes = [
      for (final sandbox in _sandboxes)
        if (sandbox.id != sandboxId) sandbox,
    ];
    if (_currentSandboxId == sandboxId) {
      _currentSandboxId = _sandboxes[index.clamp(0, _sandboxes.length - 1)].id;
      _settings = _settings.copyWith(activeSandboxId: _currentSandboxId);
      _clearScenarioPreview();
      await _loadCurrentSandboxState();
    }
    await _persist();
    notifyListeners();
    return true;
  }

  Future<void> selectSandbox(String sandboxId) async {
    if (!_sandboxes.any((sandbox) => sandbox.id == sandboxId)) {
      return;
    }
    _currentSandboxId = sandboxId;
    _settings = _settings.copyWith(activeSandboxId: sandboxId);
    _clearScenarioPreview();
    await _loadCurrentSandboxState();
    if (_config.hasApiKey && _isMissingKeyError(_errorMessage)) {
      _errorMessage = null;
    }
    await _repository.saveAppSettings(_settings);
    notifyListeners();
  }

  Future<Conversation> createConversation({required String name}) async {
    final now = DateTime.now();
    final conversation = Conversation(
      id: _uuid.v4(),
      name: name.trim().isEmpty ? '新对话' : name.trim(),
      createdAt: now,
      updatedAt: now,
    );
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(
        conversations: [...sandbox.conversations, conversation],
        activeConversationId: conversation.id,
        updatedAt: now,
      ),
    );
    _currentConversationId = conversation.id;
    _messages = const [];
    _recalculateEstimatedContextTokens();
    await _persist();
    notifyListeners();
    return conversation;
  }

  Future<void> updateConversation(
    String conversationId, {
    String? name,
    String? summary,
  }) async {
    final trimmedName = name?.trim();
    final trimmedSummary = summary?.trim();
    var found = false;
    final now = DateTime.now();
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(
        conversations: [
          for (final conversation in sandbox.conversations)
            if (conversation.id == conversationId) ...[
              conversation.copyWith(
                name: trimmedName?.isEmpty ?? true
                    ? conversation.name
                    : trimmedName,
                summary: trimmedSummary ?? conversation.summary,
                updatedAt: now,
              ),
            ] else
              conversation,
        ],
        updatedAt: now,
      ),
    );
    found = currentSandbox.conversations.any(
      (conversation) => conversation.id == conversationId,
    );
    if (!found) {
      return;
    }
    await _persist();
    notifyListeners();
  }

  Future<bool> deleteConversation(String conversationId) async {
    final sandboxId = _currentSandboxId;
    if (sandboxId == null ||
        !currentSandbox.conversations.any(
          (conversation) => conversation.id == conversationId,
        )) {
      return false;
    }
    await _repository.deleteConversationMessages(sandboxId, conversationId);
    final now = DateTime.now();
    final activeDeleted = conversationId == _currentConversationId;
    final remaining = [
      for (final conversation in currentSandbox.conversations)
        if (conversation.id != conversationId) conversation,
    ];
    final conversations = remaining.isEmpty
        ? [_newDefaultConversation(now, id: _uuid.v4())]
        : remaining;
    final nextConversationId = activeDeleted
        ? conversations.first.id
        : _currentConversationId;
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(
        conversations: conversations,
        activeConversationId: nextConversationId,
        updatedAt: now,
      ),
    );
    _currentConversationId = nextConversationId;
    if (remaining.isEmpty) {
      _messages = const [];
      _messagesHydrated = true;
      _recalculateEstimatedContextTokens();
    } else if (activeDeleted) {
      _messagesHydrated = false;
      await _hydrateCurrentConversationMessages();
      _recalculateEstimatedContextTokens();
    } else {
      _recalculateEstimatedContextTokens();
    }
    await _persist();
    notifyListeners();
    return true;
  }

  ConversationExport exportConversation({
    ConversationExportFormat format = ConversationExportFormat.markdown,
  }) {
    final sandbox = currentSandbox;
    final conversation = currentConversation.copyWith(messages: _messages);
    return switch (format) {
      ConversationExportFormat.markdown => ConversationExport(
        fileName:
            '${_safeFileName(sandbox.name)}_${_safeFileName(conversation.name)}.md',
        mimeType: 'text/markdown',
        content: _conversationMarkdown(sandbox, conversation),
      ),
      ConversationExportFormat.json => ConversationExport(
        fileName:
            '${_safeFileName(sandbox.name)}_${_safeFileName(conversation.name)}.json',
        mimeType: 'application/json',
        content: jsonEncode({
          'sandboxId': sandbox.id,
          'sandboxName': sandbox.name,
          'worldTitle': sandbox.world.title,
          'conversationId': conversation.id,
          'conversationName': conversation.name,
          'exportedAt': DateTime.now().toIso8601String(),
          'messages': conversation.messages
              .map((message) => message.toJson())
              .toList(),
          'novelChapters': conversation.novelChapters
              .map((chapter) => chapter.toJson())
              .toList(),
        }),
      ),
    };
  }

  Future<void> selectConversation(String conversationId) async {
    if (!currentSandbox.conversations.any(
      (conversation) => conversation.id == conversationId,
    )) {
      return;
    }
    _currentConversationId = conversationId;
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(activeConversationId: conversationId),
    );
    await _hydrateCurrentConversationMessages();
    _recalculateEstimatedContextTokens();
    await _persist();
    notifyListeners();
  }

  Future<NovelChapter> generateNovelChapter({
    String instruction = '',
    String? chapterTitleHint,
  }) async {
    if (_isLoading) {
      throw StateError('当前正在生成对话，无法生成章节。');
    }
    if (!_messagesHydrated) {
      await hydrateActiveConversationMessages(notify: false);
    }
    final response = await _client.completeWithUsage(
      config: _config.copyWith(stream: false, maxTokens: 4096),
      pack: PromptPack(
        systemPrompt: [
          '你是手机小说 Agent 的章节编剧。',
          '只输出 JSON，不要 Markdown，不要解释。',
          'JSON 字段：title, content, sourceMessageIds, summary, mergeKey。',
          'title 要短，适合章节标题。',
          'content 要是主角视角的章节正文，保持小说叙事，不要列提纲。',
          '后续章节补写时避免重复已有段落，必要时用相同 title 或 mergeKey 合并。',
        ].join('\n'),
        messages: [
          ChatMessage(
            role: ChatRole.user,
            content: jsonEncode({
              'instruction': instruction.trim().isEmpty
                  ? '根据当前对话生成小说章节。'
                  : instruction.trim(),
              'chapterTitleHint': chapterTitleHint,
              'world': _world.toJson(),
              'userProfile': _userProfile.toJson(),
              'characters': _characters
                  .map((character) => character.toJson())
                  .toList(),
              'memories': _memories
                  .where((memory) => memory.status == MemoryStatus.approved)
                  .map((memory) => memory.toJson())
                  .toList(),
              'existingChapters': currentConversation.novelChapters
                  .map((chapter) => chapter.toJson())
                  .toList(),
              'messages': _messages
                  .map(
                    (message) => {
                      'id': message.id,
                      'role': message.role.wireName,
                      'speakerId': message.speakerId,
                      'content': message.content,
                    },
                  )
                  .toList(),
            }),
          ),
        ],
      ),
    );
    final parsed = _tryReadJsonObject(response.content);
    if (parsed == null) {
      throw const FormatException('章节生成结果不是合法 JSON。');
    }
    final title = _readString(parsed, 'title', chapterTitleHint ?? '未命名章节');
    final content = _readString(parsed, 'content', '');
    if (content.isEmpty) {
      throw const FormatException('章节正文为空。');
    }
    final fallbackSourceIds = [
      for (final message in _messages)
        if (message.id?.trim().isNotEmpty ?? false) message.id!,
    ];
    final sourceMessageIds =
        _readStringList(parsed['sourceMessageIds']) ?? fallbackSourceIds;
    final mergeKey = _readString(parsed, 'mergeKey', title);
    final now = DateTime.now();
    final chapters = currentConversation.novelChapters;
    final existingIndex = chapters.indexWhere(
      (chapter) =>
          _normalizeChapterKey(chapter.title) == _normalizeChapterKey(mergeKey),
    );
    final nextChapter = existingIndex >= 0
        ? chapters[existingIndex].copyWith(
            title: title,
            content: _mergeChapterContent(
              chapters[existingIndex].content,
              content,
            ),
            sourceMessageIds: _mergeStringValues(
              chapters[existingIndex].sourceMessageIds,
              sourceMessageIds,
            ),
            revision: chapters[existingIndex].revision + 1,
            updatedAt: now,
          )
        : NovelChapter(
            id: _uuid.v4(),
            title: title,
            content: content,
            sourceMessageIds: sourceMessageIds,
            createdAt: now,
            updatedAt: now,
          );
    final nextChapters = existingIndex >= 0
        ? [
            for (var i = 0; i < chapters.length; i++)
              if (i == existingIndex) nextChapter else chapters[i],
          ]
        : [...chapters, nextChapter];
    _replaceCurrentConversation(
      (conversation) =>
          conversation.copyWith(novelChapters: nextChapters, updatedAt: now),
    );
    await _persist();
    notifyListeners();
    return nextChapter;
  }

  Future<bool> rollbackLatestNovelChapter() async {
    final chapters = currentConversation.novelChapters;
    if (chapters.isEmpty) {
      return false;
    }
    final now = DateTime.now();
    _replaceCurrentConversation(
      (conversation) => conversation.copyWith(
        novelChapters: chapters.take(chapters.length - 1).toList(),
        updatedAt: now,
      ),
    );
    await _persist();
    notifyListeners();
    return true;
  }

  Future<void> refreshFromRepository() async {
    if (_isLoading) {
      await _persist();
      return;
    }
    final settings = (await _repository.loadAppSettings()) ?? _settings;
    final sandboxes = await _repository.loadSandboxes();
    if (sandboxes.isEmpty) {
      return;
    }
    _settings = settings;
    _sandboxes = sandboxes;
    if (_currentSandboxId == null ||
        !_sandboxes.any((sandbox) => sandbox.id == _currentSandboxId)) {
      _currentSandboxId = _settings.activeSandboxId;
    }
    if (_currentSandboxId == null ||
        !_sandboxes.any((sandbox) => sandbox.id == _currentSandboxId)) {
      _currentSandboxId = _sandboxes.first.id;
    }
    await _loadCurrentSandboxState();
    _recalculateEstimatedContextTokens();
    _loaded = true;
    notifyListeners();
  }

  Future<void> generateScenarioFromPrompt(
    String rawPrompt, {
    bool append = true,
  }) async {
    final prompt = rawPrompt.trim();
    if (prompt.isEmpty || _isLoading) {
      return;
    }
    if (!_config.hasApiKey) {
      _errorMessage = '${_missingApiKeyMessage()} 无法生成世界观和角色。';
      notifyListeners();
      return;
    }

    _isLoading = true;
    final generationEpoch = ++_generationEpoch;
    _errorMessage = null;
    _scenarioPreview = '';
    await _persist();
    notifyListeners();
    try {
      var resultText = await _requestScenarioJson(prompt, append: append);
      if (_tryReadJsonObject(resultText) == null) {
        resultText = await _repairScenarioJson(
          prompt: prompt,
          append: append,
          invalidText: resultText,
        );
      }
      if (_tryReadJsonObject(resultText) == null) {
        resultText = _fallbackScenarioJson(prompt, append: append);
      }
      if (generationEpoch != _generationEpoch) {
        return;
      }
      _applyScenarioJson(resultText, append: append, prompt: prompt);
      await _persist();
    } catch (error) {
      if (generationEpoch != _generationEpoch) {
        return;
      }
      _errorMessage = error.toString();
    } finally {
      if (generationEpoch == _generationEpoch) {
        _isLoading = false;
        _clearScenarioPreview();
        await _persist();
        notifyListeners();
      }
    }
  }

  Future<String> _requestScenarioJson(
    String prompt, {
    required bool append,
  }) async {
    final requestConfig = _config.copyWith(
      stream: _config.stream,
      maxTokens: 1800,
    );
    if (_config.stream) {
      final buffer = StringBuffer();
      await for (final event in _client.completeStream(
        config: requestConfig,
        pack: PromptPack(
          systemPrompt: _scenarioSystemPrompt(append: append),
          messages: [
            ChatMessage(
              role: ChatRole.user,
              content: jsonEncode({
                'mode': append ? 'append' : 'replace',
                'request': prompt,
                if (append) ...{
                  'currentWorld': _world.toJson(),
                  'currentUserProfile': _userProfile.toJson(),
                  'currentCharacters': _characters
                      .map((character) => character.toJson())
                      .toList(),
                  'recentMessages': _messages
                      .take(12)
                      .map(_formatForSummary)
                      .toList(),
                },
              }),
            ),
          ],
        ),
      )) {
        if (event.delta.isNotEmpty) {
          buffer.write(event.delta);
          _scenarioPreview = buffer.toString();
          notifyListeners();
        }
      }
      return buffer.toString();
    }
    final result = await _client.completeWithUsage(
      config: requestConfig.copyWith(stream: false),
      pack: PromptPack(
        systemPrompt: _scenarioSystemPrompt(append: append),
        messages: [
          ChatMessage(
            role: ChatRole.user,
            content: jsonEncode({
              'mode': append ? 'append' : 'replace',
              'request': prompt,
              if (append) ...{
                'currentWorld': _world.toJson(),
                'currentUserProfile': _userProfile.toJson(),
                'currentCharacters': _characters
                    .map((character) => character.toJson())
                    .toList(),
                'recentMessages': _messages
                    .take(12)
                    .map(_formatForSummary)
                    .toList(),
              },
            }),
          ),
        ],
      ),
    );
    return result.content;
  }

  Future<String> _repairScenarioJson({
    required String prompt,
    required bool append,
    required String invalidText,
  }) async {
    try {
      final result = await _client.completeWithUsage(
        config: _config.copyWith(stream: false, maxTokens: 1800),
        pack: PromptPack(
          systemPrompt: [
            _scenarioSystemPrompt(append: append),
            '你正在修复上一轮无效输出。只能返回一个合法 JSON 对象。',
            '不要输出 Markdown 代码块，不要解释，不要在 JSON 外添加任何字符。',
          ].join('\n'),
          messages: [
            ChatMessage(
              role: ChatRole.user,
              content: jsonEncode({
                'request': prompt,
                'mode': append ? 'append' : 'replace',
                'invalidOutput': invalidText,
              }),
            ),
          ],
        ),
      );
      return result.content;
    } catch (_) {
      return invalidText;
    }
  }

  String _fallbackScenarioJson(String prompt, {required bool append}) {
    final structured = _parseStructuredScenarioPrompt(prompt);
    if (structured != null) {
      return jsonEncode(structured);
    }
    final title = append
        ? _world.title
        : _fallbackScenarioTitle(prompt, fallback: _world.title);
    final summarySource = _fallbackScenarioSummary(prompt);
    final summary = summarySource.isEmpty
        ? '根据用户需求生成的新设定。'
        : '根据需求生成：$summarySource';
    return jsonEncode({
      'world': {
        'title': title.trim().isEmpty ? '新世界' : title,
        'displayTitle': _compactGeneratedTitle(
          title.trim().isEmpty ? '新世界' : title,
        ),
        'summary': summary,
        'currentScene': append ? _world.currentScene : '',
        'narrativeBackground': append ? _world.narrativeBackground : '',
        'rules': append ? _world.rules : <String>[],
        'worldFacts': <String>[
          if (prompt.trim().isNotEmpty) '初始需求：${prompt.trim()}',
        ],
      },
      'userProfile': {
        'persona': append ? _userProfile.persona : '',
        'status': append ? _userProfile.status : '',
        'assets': append ? _userProfile.assets : '',
        'background': append ? _userProfile.background : '',
      },
      'characters': <Map<String, String>>[],
    });
  }

  String _scenarioSystemPrompt({required bool append}) {
    return [
      '你是手机小说 Agent 的世界观与角色设定生成器。',
      '必须只输出 JSON 对象，不要 Markdown，不要解释，不要代码块。',
      'JSON 顶层字段必须是：world, userProfile, characters。',
      'world 字段必须包含：title, displayTitle, summary, currentScene, narrativeBackground, rules, worldFacts。',
      'displayTitle 是 2 到 12 个汉字/字符的短显示名，用于手机顶部和列表，不能写长句。',
      'title 必须是用户这次需求对应的新世界/作品/场景名；如果用户提到名称，例如“云城铁翼”或“雾锁”，必须用该名称或高度相关短名；禁止沿用默认名“雾都边境”。',
      'worldFacts 是字符串数组，只写已确认的世界事实记忆；不要拆成资产、兵力、任务等固定表格。',
      'userProfile 字段必须包含：persona, status, assets, background。',
      'characters 是数组，每个角色字段必须包含：id, name, role, voice, goal, status, visibility, canChat, chatLockedReason。',
      'visibility 只能是 public, limited, private。',
      'canChat 表示用户是否能直接和该角色对话；已死亡、未见面、距离过远、语言/规则无法沟通时必须为 false，并在 chatLockedReason 写明原因。',
      if (append)
        '当前模式是 append：新增设定必须兼容现有设定，不得推翻已确认世界观。'
      else
        '当前模式是 replace：必须完全重建世界观和角色，不得继承旧世界标题、背景、规则、事实或角色。',
      '必须适配公司经营、规则怪谈、奇幻穿越、边境领主、兵种资产、敌人死亡记录等长期状态。',
    ].join('\n');
  }

  Map<String, dynamic>? _parseStructuredScenarioPrompt(String prompt) {
    final sections = _extractMarkdownSections(prompt);
    final explicitTitle = sections['世界观名称'] ?? '';
    final summary = _firstNonEmpty([
      sections['世界观一句话概括'] ?? '',
      sections['一句话概括'] ?? '',
      '',
    ]);
    final basic = sections['世界基本设定'] ?? '';
    final history = sections['关键历史事件'] ?? '';
    final power = sections['力量体系'] ?? '';
    final social = sections['社会结构'] ?? '';
    final userSetting = sections['用户初始设定'] ?? '';
    final characters = _parseStructuredCharacters(sections['核心角色'] ?? '');
    if (explicitTitle.trim().isEmpty &&
        summary.trim().isEmpty &&
        basic.trim().isEmpty &&
        history.trim().isEmpty &&
        power.trim().isEmpty &&
        social.trim().isEmpty &&
        userSetting.trim().isEmpty &&
        characters.isEmpty) {
      return null;
    }
    final title = _firstNonEmpty([
      explicitTitle,
      _fallbackScenarioTitle(prompt),
    ]);
    final worldFacts = <String>[
      ..._extractBulletLines(history),
      ..._extractBulletLines(power),
      ..._extractBulletLines(social),
    ];
    return {
      'world': {
        'title': title.trim().isEmpty ? '新世界' : title.trim(),
        'displayTitle': _compactGeneratedTitle(
          title.trim().isEmpty ? '新世界' : title.trim(),
        ),
        'summary': summary.trim().isEmpty ? basic.trim() : summary.trim(),
        'currentScene': _extractInitialScene(userSetting),
        'narrativeBackground': _joinNonEmpty([
          basic.trim(),
          power.trim(),
          social.trim(),
        ]),
        'rules': _extractRules(power),
        'worldFacts': worldFacts,
      },
      'userProfile': _extractUserProfile(userSetting),
      'characters': characters,
    };
  }

  Map<String, String> _extractUserProfile(String text) {
    final joined = text.trim();
    return {
      'persona': _firstSentenceAfterPrefix(joined, '你是一名'),
      'status': _extractStatus(joined),
      'assets': _extractAssets(joined),
      'background': joined,
    };
  }

  List<Map<String, dynamic>> _parseStructuredCharacters(String text) {
    if (text.trim().isEmpty) {
      return const [];
    }
    final lines = text.split('\n');
    final result = <Map<String, dynamic>>[];
    Map<String, String>? current;
    String currentName = '';
    void flush() {
      if (current == null || currentName.trim().isEmpty) {
        return;
      }
      final name = currentName.trim();
      result.add({
        'id': _characterIdFromName(name),
        'name': name,
        'gender': current['性别'] ?? '',
        'role': current['身份'] ?? current['角色'] ?? '',
        'voice': _joinNonEmpty([current['性格'] ?? '', current['语气'] ?? '']),
        'goal': current['目标'] ?? '',
        'status': _joinNonEmpty([
          current['性别'] ?? '',
          current['年龄'] ?? '',
          current['外貌'] ?? '',
          current['能力'] ?? '',
          current['背景'] ?? '',
          current['性格'] ?? '',
        ]),
        'visibility': 'public',
      });
    }

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        continue;
      }
      final heading = RegExp(
        r'^###\s*角色[一二三四五六七八九十\d]+[:：]?\s*(.+)$',
      ).firstMatch(line);
      if (heading != null) {
        flush();
        currentName = heading.group(1)!.trim();
        current = <String, String>{};
        continue;
      }
      if (current == null) {
        continue;
      }
      final kv = RegExp(r'^-\s*([^：:]+)[:：]\s*(.+)$').firstMatch(line);
      if (kv != null) {
        current[kv.group(1)!.trim()] = kv.group(2)!.trim();
      }
    }
    flush();
    return result;
  }

  Map<String, String> _extractMarkdownSections(String prompt) {
    final sections = <String, StringBuffer>{};
    String? current;
    for (final rawLine in prompt.split('\n')) {
      final line = rawLine.trim();
      final heading = RegExp(r'^##\s*(.+)$').firstMatch(line);
      if (heading != null && !line.startsWith('###')) {
        current = heading.group(1)!.trim();
        sections.putIfAbsent(current, () => StringBuffer());
        continue;
      }
      if (current == null) {
        continue;
      }
      sections[current]!.writeln(rawLine);
    }
    return {
      for (final entry in sections.entries)
        entry.key: entry.value.toString().trim(),
    };
  }

  List<String> _extractBulletLines(String text) {
    final lines = <String>[];
    for (final rawLine in text.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        continue;
      }
      final cleaned = line.replaceFirst(
        RegExp(r'^(?:\d+[\.\、\)]|[-*•]+)\s*'),
        '',
      );
      if (cleaned.isNotEmpty) {
        lines.add(cleaned);
      }
    }
    return lines;
  }

  List<String> _extractRules(String text) {
    if (text.trim().isEmpty) {
      return const [];
    }
    final sentences = text
        .split(RegExp(r'[。！？!?]\s*'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .map((line) => line.endsWith('。') ? line : '$line。')
        .toList();
    return sentences;
  }

  String _extractInitialScene(String userSetting) {
    final sentences = userSetting
        .split(RegExp(r'[。！？!?]\s*'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (sentences.isEmpty) {
      return '';
    }
    return sentences.take(2).join('。');
  }

  String _extractStatus(String text) {
    final parts = <String>[];
    final statusMatch = RegExp(r'身上(?:只)?[有剩]*([^\。]+)').firstMatch(text);
    if (statusMatch != null) {
      parts.add(statusMatch.group(0)!.trim());
    }
    final carryMatch = RegExp(r'背包[^。]+').firstMatch(text);
    if (carryMatch != null) {
      parts.add(carryMatch.group(0)!.trim());
    }
    return parts.join('；');
  }

  String _extractAssets(String text) {
    final matches = <String>[];
    for (final pattern in [
      RegExp(r'身上只有[^。]+'),
      RegExp(r'只有少量的蒸汽币[^。]*'),
      RegExp(r'一个破旧的背包'),
    ]) {
      final match = pattern.firstMatch(text);
      if (match != null) {
        matches.add(match.group(0)!.trim());
      }
    }
    return matches.join('，');
  }

  String _firstSentenceAfterPrefix(String text, String prefix) {
    final index = text.indexOf(prefix);
    if (index < 0) {
      return '';
    }
    final tail = text.substring(index + prefix.length);
    final sentence = tail.split(RegExp(r'[。！？!?]')).first.trim();
    return sentence;
  }

  String _characterIdFromName(String name) {
    final normalized = name
        .replaceAll(RegExp(r'\s+'), '-')
        .replaceAll(RegExp(r'[^A-Za-z0-9\u4e00-\u9fff\-]'), '');
    return normalized.isEmpty ? _uuid.v4() : 'character-$normalized';
  }

  String _joinNonEmpty(List<String> values) {
    return values
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .join('；');
  }

  String _firstNonEmpty(List<String> values) {
    for (final value in values) {
      if (value.trim().isNotEmpty) {
        return value.trim();
      }
    }
    return '';
  }

  Future<void> sendLocalMessage(String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty || _isCompressing) {
      return;
    }
    final directedCharacterId = activeCharacter?.id;
    final audienceCharacterIds = _currentSceneAudienceIds(directedCharacterId);
    _messages = [
      ..._messages,
      ChatMessage(
        role: ChatRole.user,
        content: text,
        id: _uuid.v4(),
        createdAt: DateTime.now(),
        speakerId: 'user',
        visibleToCharacterIds: directedCharacterId == null
            ? const []
            : [directedCharacterId],
        sceneId: _currentSceneId(),
        audienceCharacterIds: audienceCharacterIds,
        visibilityScope: audienceCharacterIds.isEmpty
            ? MessageVisibilityScope.legacy
            : MessageVisibilityScope.publicScene,
      ),
    ];
    _syncCurrentConversation();
    _recalculateEstimatedContextTokens();
    await _persist();
    notifyListeners();
  }

  Future<void> editMessage({
    required String messageId,
    required String content,
  }) async {
    final next = content.trim();
    if (next.isEmpty) {
      return;
    }
    _messages = [
      for (final message in _messages)
        if (message.id == messageId)
          message.role == ChatRole.assistant
              ? message.copyWith(
                  content: next,
                  reasoningContent: '',
                  reasoningCollapsed: true,
                  reasoningDurationMs: 0,
                  promptTokens: 0,
                  completionTokens: 0,
                  totalTokens: 0,
                  usageEstimated: true,
                )
              : message.copyWith(content: next)
        else
          message,
    ];
    _syncCurrentConversation();
    _recalculateEstimatedContextTokens();
    await _persist();
    notifyListeners();
  }

  Future<void> rewindAfterMessage(String messageId) async {
    final index = _messages.indexWhere((message) => message.id == messageId);
    if (index < 0) {
      return;
    }
    _messages = _messages.take(index + 1).toList();
    _syncCurrentConversation();
    _recalculateEstimatedContextTokens();
    await _persist();
    notifyListeners();
  }

  Future<void> editMessageAndRegenerate({
    required String messageId,
    required String content,
  }) async {
    final index = _messages.indexWhere((message) => message.id == messageId);
    if (index < 0) {
      return;
    }
    if (_messages[index].role != ChatRole.user) {
      await editMessage(messageId: messageId, content: content);
      return;
    }
    await editMessage(messageId: messageId, content: content);
    await regenerateFromMessage(messageId);
  }

  Future<void> regenerateFromMessage(String messageId) async {
    final index = _messages.indexWhere((message) => message.id == messageId);
    if (index < 0 || _isLoading) {
      return;
    }
    var anchorIndex = _messages[index].role == ChatRole.user ? index : -1;
    if (anchorIndex < 0) {
      for (var i = index - 1; i >= 0; i--) {
        if (_messages[i].role == ChatRole.user) {
          anchorIndex = i;
          break;
        }
      }
    }
    if (anchorIndex < 0) {
      return;
    }
    final anchor = _messages[anchorIndex];
    final targetCharacterId = _targetCharacterIdForUserMessage(
      anchor,
      anchorIndex: anchorIndex,
    );
    _messages = _messages.take(anchorIndex + 1).toList();
    _syncCurrentConversation();
    _recalculateEstimatedContextTokens();
    await _persist();
    notifyListeners();

    await _generateAssistantForUserMessage(
      anchor,
      targetCharacterId: targetCharacterId,
    );
  }

  String? _targetCharacterIdForUserMessage(
    ChatMessage userMessage, {
    int? anchorIndex,
  }) {
    if (userMessage.visibleToCharacterIds.length == 1) {
      return userMessage.visibleToCharacterIds.single;
    }
    final index =
        anchorIndex ??
        _messages.indexWhere((message) => message.id == userMessage.id);
    if (index >= 0) {
      for (final message in _messages.skip(index + 1)) {
        if (message.role == ChatRole.user) {
          break;
        }
        final speakerId = message.speakerId?.trim() ?? '';
        if (message.role == ChatRole.assistant && speakerId.isNotEmpty) {
          return speakerId;
        }
      }
    }
    return activeCharacter?.id;
  }

  Future<void> approveMemory(String memoryId) async {
    _memories = _memories
        .map(
          (memory) => memory.id == memoryId
              ? memory.copyWith(status: MemoryStatus.approved)
              : memory,
        )
        .toList();
    _updateCurrentSandbox((sandbox) => sandbox.copyWith(memories: _memories));
    await _repository.saveMemories(_memories);
    await _repository.saveSandboxes(_sandboxes);
    notifyListeners();
  }

  Future<void> rejectMemory(String memoryId) async {
    _memories = _memories
        .map(
          (memory) => memory.id == memoryId
              ? memory.copyWith(status: MemoryStatus.rejected)
              : memory,
        )
        .toList();
    _updateCurrentSandbox((sandbox) => sandbox.copyWith(memories: _memories));
    await _repository.saveMemories(_memories);
    await _repository.saveSandboxes(_sandboxes);
    notifyListeners();
  }

  Future<void> deleteMemory(String memoryId) async {
    final before = _memories.length;
    _memories = [
      for (final memory in _memories)
        if (memory.id != memoryId) memory,
    ];
    if (_memories.length == before) {
      return;
    }
    _characters = [
      for (final character in _characters)
        character.copyWith(
          visibleMemoryIds: [
            for (final id in character.visibleMemoryIds)
              if (id != memoryId) id,
          ],
        ),
    ];
    _updateCurrentSandbox(
      (sandbox) =>
          sandbox.copyWith(memories: _memories, characters: _characters),
    );
    await _repository.saveMemories(_memories);
    await _repository.saveCharacters(_characters);
    await _repository.saveSandboxes(_sandboxes);
    notifyListeners();
  }

  Future<void> sendMessage(
    String rawText, {
    List<String> imagePaths = const [],
  }) async {
    final text = rawText.trim();
    if ((text.isEmpty && imagePaths.isEmpty) || _isLoading || _isCompressing) {
      return;
    }
    if (!_messagesHydrated) {
      await hydrateActiveConversationMessages(notify: false);
    }
    if (!_config.hasApiKey) {
      _errorMessage = _missingApiKeyMessage();
      _isLoading = false;
      notifyListeners();
      return;
    }

    var priorMessages = List<ChatMessage>.from(_messages);
    final directedCharacterId = activeCharacter?.id;
    final audienceCharacterIds = _currentSceneAudienceIds(directedCharacterId);
    final userMessage = ChatMessage(
      role: ChatRole.user,
      content: text,
      id: _uuid.v4(),
      createdAt: DateTime.now(),
      speakerId: 'user',
      visibleToCharacterIds: directedCharacterId == null
          ? const []
          : [directedCharacterId],
      sceneId: _currentSceneId(),
      audienceCharacterIds: audienceCharacterIds,
      visibilityScope: audienceCharacterIds.isEmpty
          ? MessageVisibilityScope.legacy
          : MessageVisibilityScope.publicScene,
      imagePaths: imagePaths,
    );
    final extracted = _memoryExtractor.extract(userMessage);

    _messages = [..._messages, userMessage];
    if (extracted.isNotEmpty) {
      _memories = _memoryDeduper.merge(
        existing: _memories,
        incoming: extracted,
      );
    }
    _syncCurrentConversation();
    _updateCurrentSandbox((sandbox) => sandbox.copyWith(memories: _memories));
    _errorMessage = null;
    _lastUsage = const ChatUsage();
    _recalculateEstimatedContextTokens();
    await _persist();
    notifyListeners();

    priorMessages = List<ChatMessage>.from(
      _messages.where((message) => message.id != userMessage.id),
    );

    _isLoading = true;
    final generationEpoch = ++_generationEpoch;
    await _persist();
    await _savePendingGeneration(
      userMessage,
      targetCharacterId: directedCharacterId,
    );
    notifyListeners();

    try {
      final completed = await _completeFromUserMessage(
        userMessage: userMessage,
        priorMessages: priorMessages,
        targetCharacterId: directedCharacterId,
        generationEpoch: generationEpoch,
      );
      if (completed) {
        await _repository.savePendingGeneration(null);
      }
      _recalculateEstimatedContextTokens();
      await _persist();
      _isLoading = false;
      notifyListeners();
      await _autoCompressIfNeeded();
    } catch (error) {
      if (generationEpoch != _generationEpoch) {
        return;
      }
      _errorMessage = error.toString();
    } finally {
      if (generationEpoch == _generationEpoch) {
        _isLoading = false;
        await _persist();
        notifyListeners();
      }
    }
  }

  Future<void> _generateAssistantForUserMessage(
    ChatMessage userMessage, {
    String? targetCharacterId,
  }) async {
    if (!_messagesHydrated) {
      await hydrateActiveConversationMessages(notify: false);
    }
    if (!_config.hasApiKey) {
      _errorMessage = _missingApiKeyMessage();
      notifyListeners();
      return;
    }
    final index = _messages.indexWhere(
      (message) => message.id == userMessage.id,
    );
    final priorMessages = index <= 0
        ? const <ChatMessage>[]
        : _messages.take(index).toList();
    _isLoading = true;
    final generationEpoch = ++_generationEpoch;
    _errorMessage = null;
    _lastUsage = const ChatUsage();
    await _persist();
    final resolvedTargetCharacterId =
        targetCharacterId ?? _targetCharacterIdForUserMessage(userMessage);
    await _savePendingGeneration(
      userMessage,
      targetCharacterId: resolvedTargetCharacterId,
    );
    notifyListeners();
    try {
      final completed = await _completeFromUserMessage(
        userMessage: userMessage,
        priorMessages: priorMessages,
        targetCharacterId: resolvedTargetCharacterId,
        generationEpoch: generationEpoch,
      );
      if (completed) {
        await _repository.savePendingGeneration(null);
      }
      _recalculateEstimatedContextTokens();
      await _persist();
    } catch (error) {
      if (generationEpoch != _generationEpoch) {
        return;
      }
      _errorMessage = error.toString();
    } finally {
      if (generationEpoch == _generationEpoch) {
        _isLoading = false;
        await _persist();
        notifyListeners();
      }
    }
  }

  Future<bool> _completeFromUserMessage({
    required ChatMessage userMessage,
    required List<ChatMessage> priorMessages,
    required String? targetCharacterId,
    required int generationEpoch,
  }) async {
    final pack = _promptCompiler.compile(
      userProfile: _userProfile,
      activeCharacterId: targetCharacterId,
      world: _world,
      characters: _characters,
      memories: _memories,
      messages: priorMessages,
      latestUserMessage: userMessage.content,
      latestUserImagePaths: userMessage.imagePaths,
      recentMessageLimitOverride: _config.contextMessageLimit,
    );
    final estimatedUsage = TokenEstimator.estimateMessages([
      ChatMessage(role: ChatRole.system, content: pack.systemPrompt),
      ...pack.messages,
    ]);
    if (_config.stream) {
      return _sendStreaming(
        pack,
        estimatedUsage,
        generationEpoch,
        targetCharacterId: targetCharacterId,
      );
    }
    final responseWatch = Stopwatch()..start();
    final result = await _client.completeWithUsage(config: _config, pack: pack);
    if (generationEpoch != _generationEpoch) {
      return false;
    }
    responseWatch.stop();
    final usage = result.usage ?? estimatedUsage;
    final usageEstimated = result.usage == null;
    final reasoningDurationMs = result.reasoningContent.trim().isEmpty
        ? null
        : responseWatch.elapsedMilliseconds.clamp(1, 1 << 31).toInt();
    _lastUsage = usage;
    _messages = [
      ..._messages,
      ChatMessage(
        role: ChatRole.assistant,
        content: result.content,
        id: _uuid.v4(),
        createdAt: DateTime.now(),
        speakerId: targetCharacterId,
        sceneId: userMessage.sceneId,
        audienceCharacterIds: userMessage.audienceCharacterIds,
        visibilityScope: userMessage.visibilityScope,
        reasoningContent: result.reasoningContent.trim(),
        reasoningCollapsed: result.reasoningContent.trim().isNotEmpty,
        reasoningDurationMs: reasoningDurationMs,
        promptTokens: usage.promptTokens,
        completionTokens: usage.completionTokens,
        totalTokens: usage.totalTokens,
        usageEstimated: usageEstimated,
      ),
    ];
    _syncCurrentConversation();
    return true;
  }

  Future<bool> _sendStreaming(
    PromptPack pack,
    ChatUsage estimatedUsage,
    int generationEpoch, {
    String? targetCharacterId,
  }) async {
    var assistantText = '';
    var reasoningText = '';
    final reasoningWatch = Stopwatch();
    final assistantId = _uuid.v4();
    _messages = [
      ..._messages,
      ChatMessage(
        role: ChatRole.assistant,
        content: '',
        id: assistantId,
        createdAt: DateTime.now(),
        speakerId: targetCharacterId,
        sceneId: _lastUserSceneId(),
        audienceCharacterIds: _lastUserAudienceIds(),
        visibilityScope: _lastUserVisibilityScope(),
        reasoningCollapsed: false,
        promptTokens: estimatedUsage.promptTokens,
        totalTokens: estimatedUsage.totalTokens,
        usageEstimated: true,
      ),
    ];
    _syncCurrentConversation();
    await _persistConversationProgress();
    notifyListeners();

    Future<void> updateAssistant({required bool collapseReasoning}) async {
      final reasoningDurationMs = reasoningText.trim().isEmpty
          ? null
          : reasoningWatch.elapsedMilliseconds.clamp(1, 1 << 31).toInt();
      _messages = [
        for (final message in _messages)
          if (message.id == assistantId)
            message.copyWith(
              content: assistantText,
              reasoningContent: reasoningText,
              reasoningCollapsed: collapseReasoning,
              reasoningDurationMs: reasoningDurationMs,
              promptTokens: _lastUsage.promptTokens == 0
                  ? estimatedUsage.promptTokens
                  : _lastUsage.promptTokens,
              completionTokens: _lastUsage.completionTokens,
              totalTokens: _lastUsage.totalTokens == 0
                  ? estimatedUsage.totalTokens
                  : _lastUsage.totalTokens,
              usageEstimated:
                  _lastUsage.totalTokens == 0 || _lastUsage.estimated,
            )
          else
            message,
      ];
      _syncCurrentConversation();
      await _persistConversationProgress();
      notifyListeners();
    }

    try {
      await for (final event in _client.completeStream(
        config: _config,
        pack: pack,
      )) {
        if (generationEpoch != _generationEpoch) {
          return false;
        }
        if (event.usage != null) {
          _lastUsage = event.usage!;
        }
        if (event.reasoningDelta.isNotEmpty) {
          if (!reasoningWatch.isRunning) {
            reasoningWatch.start();
          }
          reasoningText += event.reasoningDelta;
        }
        if (event.delta.isNotEmpty) {
          if (reasoningWatch.isRunning) {
            reasoningWatch.stop();
          }
          assistantText += event.delta;
        }
        if (event.delta.isNotEmpty ||
            event.reasoningDelta.isNotEmpty ||
            event.usage != null) {
          await updateAssistant(collapseReasoning: false);
        }
      }
    } catch (_) {
      if (generationEpoch != _generationEpoch) {
        return false;
      }
      if (assistantText.trim().isEmpty && reasoningText.trim().isEmpty) {
        _messages = [
          for (final message in _messages)
            if (message.id != assistantId) message,
        ];
        _syncCurrentConversation();
        await _persistConversationProgress();
      }
      rethrow;
    }

    if (_lastUsage.totalTokens == 0) {
      _lastUsage = estimatedUsage.copyWithEstimatedCompletion(assistantText);
    }
    if (reasoningWatch.isRunning) {
      reasoningWatch.stop();
    }
    await updateAssistant(collapseReasoning: reasoningText.trim().isNotEmpty);
    return true;
  }

  Future<void> cancelActiveOperation() async {
    if (!_isLoading) {
      return;
    }
    _generationEpoch++;
    _isLoading = false;
    _errorMessage = '已中断当前生成。';
    final last = _messages.isEmpty ? null : _messages.last;
    if (last?.role == ChatRole.assistant && last!.content.trim().isEmpty) {
      _messages = _messages.take(_messages.length - 1).toList();
      _syncCurrentConversation();
    }
    await _repository.savePendingGeneration(null);
    await _persist();
    notifyListeners();
  }

  Future<void> summarizeNow() async {
    await compressConversation(force: true);
  }

  Future<void> compressConversation({bool force = false}) async {
    final draft = await prepareCompressionDraft(force: force);
    if (draft == null) {
      return;
    }
    await applyCompressionDraft(draft);
  }

  Future<CompressionDraft?> prepareCompressionDraft({
    bool force = false,
  }) async {
    if (_isCompressing || _isLoading) {
      return null;
    }
    final totalTokens = _totalConversationTokens();
    if (!force && totalTokens < _config.summaryThresholdTokens) {
      return null;
    }
    if (_messages.length <= 4 && !force) {
      return null;
    }

    final sourceMessages = _messages
        .where((message) => !_isCompressionBoundaryMessage(message))
        .toList();
    final keepCount = _compressionKeepMessageCount();
    final splitIndex = sourceMessages.length > keepCount
        ? sourceMessages.length - keepCount
        : sourceMessages.length;
    final compressedMessages = sourceMessages.take(splitIndex).toList();
    final keptMessages = sourceMessages.skip(splitIndex).toList();
    if (compressedMessages.isEmpty) {
      return null;
    }
    _isCompressing = true;
    _compressionPreview = '';
    notifyListeners();
    try {
      final compressedText = compressedMessages
          .map(_formatForSummary)
          .join('\n');
      final fullText = sourceMessages.map(_formatForSummary).join('\n');
      final beforeTokens = TokenEstimator.estimateMessages(
        sourceMessages,
      ).totalTokens;
      final digest = await _buildCompressionDigest(
        compressedText: compressedText,
        fullText: fullText,
      );
      return CompressionDraft._(
        digest: digest,
        keptMessages: keptMessages,
        compressedMessages: compressedMessages,
        compressedMessageCount: compressedMessages.length,
        beforeTokens: beforeTokens,
        afterTokens: TokenEstimator.estimateMessages([
          ChatMessage(role: ChatRole.assistant, content: digest.memorySummary),
          ...keptMessages,
        ]).totalTokens,
        memoryTarget: activeCharacter == null
            ? MemoryTarget.plot
            : MemoryTarget.character,
        memoryTargetId: activeCharacter?.id,
      );
    } finally {
      _isCompressing = false;
      notifyListeners();
    }
  }

  Future<void> applyCompressionDraft(CompressionDraft draft) async {
    if (_isCompressing || _isLoading) {
      return;
    }
    _isCompressing = true;
    notifyListeners();
    try {
      final digest = draft._digest;
      _applyCompressionDigest(
        digest,
        activeCharacterId: draft.memoryTarget == MemoryTarget.character
            ? draft.memoryTargetId
            : null,
      );
      final now = DateTime.now();
      final summaryMemory = MemoryItem(
        id: _uuid.v4(),
        text: digest.memorySummary,
        target: draft.memoryTarget,
        targetId: draft.memoryTargetId,
        status: MemoryStatus.approved,
        confidence: 0.86,
        createdAt: now,
      );
      _memories = _memoryDeduper.merge(
        existing: _memories,
        incoming: [
          ..._compressionStateMemories(digest, draft: draft, now: now),
          summaryMemory,
        ],
      );
      final oldConversationId = _currentConversationId;
      final oldConversation = currentConversation;
      final segment = CompressionSegment(
        id: _uuid.v4(),
        summary: digest.memorySummary,
        sourceMessageIds: [
          for (final message in draft.compressedMessages)
            if (message.id != null) message.id!,
        ],
        beforeTokens: draft.beforeTokens,
        afterTokens: draft.afterTokens,
        messageCount: draft.compressedMessageCount,
        createdAt: now,
      );
      final continuationMessage = ChatMessage(
        id: _uuid.v4(),
        role: ChatRole.assistant,
        content: [
          '之前对话已压缩为长期记忆，下面继续。',
          '压缩统计：${draft.compressedMessageCount} 条；${draft.beforeTokens} -> ${draft.afterTokens} tokens。',
        ].join('\n'),
        createdAt: now,
        visibilityScope: MessageVisibilityScope.narrator,
      );
      final nextMessages = [continuationMessage, ...draft.keptMessages];
      final nextConversation = Conversation(
        id: _uuid.v4(),
        name: _continuationConversationName(oldConversation.name),
        summary: digest.memorySummary,
        messages: nextMessages,
        novelChapters: oldConversation.novelChapters,
        compressionSegments: [...oldConversation.compressionSegments, segment],
        createdAt: now,
        updatedAt: now,
        compressedAt: now,
        lastCompressionMessageCount: draft.compressedMessageCount,
        lastCompressionBeforeTokens: draft.beforeTokens,
        lastCompressionAfterTokens: draft.afterTokens,
      );
      _messages = nextMessages;
      _currentConversationId = nextConversation.id;
      _updateCurrentSandbox(
        (sandbox) => sandbox.copyWith(
          memories: _memories,
          activeConversationId: nextConversation.id,
          conversations: [
            for (final conversation in sandbox.conversations)
              if (conversation.id == oldConversationId) ...[
                conversation.copyWith(
                  messages: draft.compressedMessages,
                  summary: digest.memorySummary,
                  compressionSegments: [
                    ...conversation.compressionSegments,
                    segment,
                  ],
                  compressedAt: now,
                  lastCompressionMessageCount: draft.compressedMessageCount,
                  lastCompressionBeforeTokens: draft.beforeTokens,
                  lastCompressionAfterTokens: draft.afterTokens,
                  updatedAt: now,
                ),
                nextConversation,
              ] else
                conversation,
          ],
        ),
      );
      _recalculateEstimatedContextTokens();
      await _repository.saveMemories(_memories);
      await _repository.saveWorldBible(_world);
      await _repository.saveUserProfile(_userProfile);
      await _repository.saveCharacters(_characters);
      if (_currentSandboxId != null && oldConversationId != null) {
        await _repository.saveConversationMessages(
          _currentSandboxId!,
          oldConversationId,
          draft.compressedMessages,
        );
      }
      await _saveCurrentConversationMessages();
      await _repository.saveSandboxes(_sandboxes);
    } finally {
      _isCompressing = false;
      _compressionPreview = '';
      notifyListeners();
    }
  }

  bool _isCompressionBoundaryMessage(ChatMessage message) {
    return message.visibilityScope == MessageVisibilityScope.narrator &&
        message.content.contains('之前对话已压缩为长期记忆');
  }

  List<MemoryItem> _compressionStateMemories(
    _CompressionDigest digest, {
    required CompressionDraft draft,
    required DateTime now,
  }) {
    final memories = <MemoryItem>[];

    void add({
      required String text,
      required MemoryTarget target,
      String? targetId,
      double confidence = 0.82,
    }) {
      final trimmed = text.trim();
      if (trimmed.isEmpty) {
        return;
      }
      memories.add(
        MemoryItem(
          id: _uuid.v4(),
          text: trimmed,
          target: target,
          targetId: targetId,
          status: MemoryStatus.approved,
          confidence: confidence,
          createdAt: now,
        ),
      );
    }

    final worldParts = <String>[
      if (digest.worldSummary.trim().isNotEmpty)
        '世界摘要：${digest.worldSummary.trim()}',
      if (digest.currentScene.trim().isNotEmpty)
        '当前场景：${digest.currentScene.trim()}',
      if (digest.naturalBackground.trim().isNotEmpty)
        '自然背景：${digest.naturalBackground.trim()}',
      for (final fact in digest.stateLedger.facts)
        if (fact.trim().isNotEmpty) '世界事实：${fact.trim()}',
    ];
    add(text: worldParts.join('\n'), target: MemoryTarget.world);

    final userParts = <String>[
      if (digest.userStatus.trim().isNotEmpty)
        '用户状态：${digest.userStatus.trim()}',
      if (digest.userAssets.trim().isNotEmpty)
        '用户资产：${digest.userAssets.trim()}',
      if (digest.userBackground.trim().isNotEmpty)
        '用户背景：${digest.userBackground.trim()}',
    ];
    add(text: userParts.join('\n'), target: MemoryTarget.user);

    final characterMemoryById = <String, List<String>>{};
    void addCharacterPart(String? characterId, String text) {
      final id = characterId?.trim() ?? '';
      final trimmed = text.trim();
      if (id.isEmpty || trimmed.isEmpty) {
        return;
      }
      characterMemoryById.putIfAbsent(id, () => <String>[]).add(trimmed);
    }

    for (final entry in digest.characterStatuses.entries) {
      addCharacterPart(entry.key, '角色状态：${entry.value}');
    }
    if (digest.activeCharacterStatus.trim().isNotEmpty &&
        draft.memoryTarget == MemoryTarget.character &&
        draft.memoryTargetId?.trim().isNotEmpty == true) {
      addCharacterPart(
        draft.memoryTargetId,
        '角色状态：${digest.activeCharacterStatus}',
      );
    }
    for (final value in digest.characterUpdates) {
      final id = _readString(value, 'id', '').trim();
      final name = _readString(value, 'name', '').trim();
      final character = _findCharacterByIdOrName(id, name);
      final characterId = character?.id ?? id;
      addCharacterPart(
        characterId,
        _characterUpdateMemoryText(value, character),
      );
    }
    for (final value in digest.newCharacters) {
      final id = _readString(value, 'id', '').trim();
      final name = _readString(value, 'name', '').trim();
      final character = _findCharacterByIdOrName(id, name);
      addCharacterPart(
        character?.id ?? id,
        _characterUpdateMemoryText(value, character, prefix: '新角色'),
      );
    }
    for (final entry in characterMemoryById.entries) {
      add(
        text: entry.value.toSet().join('\n'),
        target: MemoryTarget.character,
        targetId: entry.key,
      );
    }

    return memories;
  }

  String _characterUpdateMemoryText(
    Map<dynamic, dynamic> value,
    CharacterCard? character, {
    String prefix = '角色更新',
  }) {
    final parts = <String>[
      '$prefix：${character?.name ?? _readString(value, 'name', '未命名角色')}',
      if (_readString(value, 'role', '').isNotEmpty)
        '身份：${_readString(value, 'role', '')}',
      if (_readString(value, 'voice', '').isNotEmpty)
        '语气：${_readString(value, 'voice', '')}',
      if (_readString(value, 'goal', '').isNotEmpty)
        '目标：${_readString(value, 'goal', '')}',
      if (_readString(value, 'status', '').isNotEmpty)
        '状态：${_readString(value, 'status', '')}',
      if (value.containsKey('canChat'))
        _readBool(value['canChat'], character?.canChat ?? true)
            ? '可直接对话'
            : '不可直接对话',
      if (_readString(value, 'chatLockedReason', '').isNotEmpty)
        '不可对话原因：${_readString(value, 'chatLockedReason', '')}',
    ];
    return parts.join('；');
  }

  String _continuationConversationName(String name) {
    final base = name.trim().isEmpty ? '新对话' : name.trim();
    if (base.endsWith('续')) {
      return base;
    }
    return '$base续';
  }

  Future<void> _autoCompressIfNeeded() async {
    if (_totalConversationTokens() >= _config.summaryThresholdTokens) {
      await compressConversation();
    }
  }

  Future<_CompressionDigest> _buildCompressionDigest({
    required String compressedText,
    required String fullText,
  }) async {
    final fallback = _CompressionDigest.fallback(
      rawText: compressedText,
      world: _world,
      userProfile: _userProfile,
      activeCharacter: activeCharacter,
      characters: _characters,
    );
    if (!_config.hasApiKey || compressedText.trim().isEmpty) {
      return fallback;
    }
    try {
      final summaryConfig = _config.copyWith(
        model: _config.summaryModel,
        stream: _config.stream,
        maxTokens: 900,
      );
      final pack = PromptPack(
        systemPrompt: [
          '你是小说 Agent 的长期记忆压缩器和状态同步器。',
          '请只输出 JSON，不要 Markdown，不要解释。',
          'JSON 字段：memorySummary, worldSummary, currentScene, naturalBackground, worldFacts, userStatus, userAssets, userBackground, activeCharacterStatus, characterStatuses, characterUpdates, newCharacters。',
          'worldFacts 是字符串数组，只保留已确认的世界事实记忆；不要拆成资产、兵力、任务等固定表格。',
          'characterStatuses 是对象，key 是角色 id，value 是该角色最新状态。',
          'memorySummary 必须是短事实摘要，不要复述完整对话，不要出现 user:/assistant: 前缀。',
          'characterUpdates 是数组，用于更新已有角色；只根据 existingCharacterIndex 里的 id/name 判断同一角色，字段：id, name, gender, role, voice, goal, status, visibility, canChat, chatLockedReason。',
          '已有角色发生身份、目标、状态、关系或可对话性变化时必须写入 characterUpdates，不要当作 newCharacters；可只填写 id 和变化字段。',
          'newCharacters 只用于新增明确具名、可独立行动、对剧情长期重要的人物或实体；不要把泛称、组织、地点、物品、句子片段、称谓短语放进去。',
          'newCharacters 字段：id, name, gender, role, voice, goal, status, visibility, canChat, chatLockedReason；没有明确身份/状态证据时不要输出。',
          '如果新角色已死亡、距离过远、未见过面或无法沟通，canChat 必须为 false，并写 chatLockedReason；仍然要创建角色卡。',
          '必须保留：人物状态、用户体质/财富/持有物、世界规则、任务、资产、死亡/损失、阵营关系、未解决悬念。',
        ].join('\n'),
        messages: [
          ChatMessage(
            role: ChatRole.user,
            content: jsonEncode({
              'world': _world.toJson(),
              'userProfile': _userProfile.toJson(),
              'existingCharacterIndex': _characters
                  .map(
                    (character) => {
                      'id': character.id,
                      'name': character.name,
                      'role': character.role,
                      'status': character.status,
                    },
                  )
                  .toList(),
              'activeCharacterId': activeCharacter?.id,
              'compressedConversation': compressedText,
              'fullCurrentSegment': fullText,
            }),
          ),
        ],
      );
      final outputBuffer = StringBuffer();
      if (summaryConfig.stream) {
        await for (final event in _client.completeStream(
          config: summaryConfig,
          pack: pack,
        )) {
          if (event.delta.isNotEmpty) {
            outputBuffer.write(event.delta);
            _compressionPreview = outputBuffer.toString();
            notifyListeners();
          }
        }
      } else {
        final result = await _client.completeWithUsage(
          config: summaryConfig,
          pack: pack,
        );
        outputBuffer.write(result.content);
        _compressionPreview = result.content;
        notifyListeners();
      }
      var output = outputBuffer.toString();
      if (_tryReadJsonObject(output) == null) {
        output = await _repairCompressionJson(
          invalidText: output,
          compressedText: compressedText,
          fullText: fullText,
          existingCharacterIndex: _characters
              .map(
                (character) => {
                  'id': character.id,
                  'name': character.name,
                  'role': character.role,
                  'status': character.status,
                },
              )
              .toList(),
        );
        _compressionPreview = output;
        notifyListeners();
      }
      if (_tryReadJsonObject(output) == null) {
        return fallback.copyWith(
          memorySummary: _plainCompressionSummary(output),
          newCharacters: _sanitizeNewCharacterMaps(
            _extractCharacterCandidatesFromText(
              '$compressedText\n$fullText\n$output',
            ),
          ),
        );
      }
      final parsed = _CompressionDigest.fromModelText(output, fallback);
      final sanitizedParsed = parsed.copyWith(
        newCharacters: _sanitizeNewCharacterMaps(parsed.newCharacters),
      );
      final inferredCharacters = _sanitizeNewCharacterMaps(
        _extractCharacterCandidatesFromText(parsed.memorySummary),
      );
      if (inferredCharacters.isEmpty) {
        return sanitizedParsed;
      }
      final parsedNames = sanitizedParsed.newCharacters
          .map((item) => _readString(item, 'name', ''))
          .toSet();
      return sanitizedParsed.copyWith(
        newCharacters: [
          ...sanitizedParsed.newCharacters,
          for (final character in inferredCharacters)
            if (!parsedNames.contains(_readString(character, 'name', '')))
              character,
        ],
      );
    } catch (_) {
      return fallback.copyWith(
        newCharacters: _sanitizeNewCharacterMaps(
          _extractCharacterCandidatesFromText('$compressedText\n$fullText'),
        ),
      );
    }
  }

  String _plainCompressionSummary(String text) {
    final trimmed = text
        .replaceAll(
          RegExp(r'\b(user|assistant)\s*[:：]', caseSensitive: false),
          '',
        )
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .take(4)
        .join('；');
    if (trimmed.isEmpty) {
      return '';
    }
    final compact = trimmed.length > 320 ? trimmed.substring(0, 320) : trimmed;
    return compact.startsWith('自动总结') ? compact : '自动总结：$compact';
  }

  List<Map<String, dynamic>> _extractCharacterCandidatesFromText(String text) {
    final existingNames = _characters
        .map((character) => character.name)
        .toSet();
    final candidates = <String>{};
    final patterns = [
      RegExp(
        r'([\u4e00-\u9fa5]{2,6}(?:叔叔|阿姨|伯父|伯母|先生|女士|伯爵|公爵|男爵|女爵|队长|骑士|法师|学徒|公主|王子|首领|管家|军官|商人|侦探|机械师|祭司|医师|总管))',
      ),
      RegExp(r'(?:遇见|认识|叫做|名叫|称作)([\u4e00-\u9fa5]{2,6})'),
    ];
    for (final pattern in patterns) {
      for (final match in pattern.allMatches(text)) {
        final name = match.group(1)?.trim() ?? '';
        if (name.length >= 2 &&
            !existingNames.contains(name) &&
            !_looksLikeCommonPhrase(name)) {
          candidates.add(name);
        }
      }
    }
    return [
      for (final name in candidates)
        {
          'id': _uuid.v4(),
          'name': name,
          'gender': '',
          'role': '压缩中发现的相关人物',
          'voice': '',
          'goal': '',
          'status': '从压缩对话中提到，细节待确认。',
          'visibility': CharacterVisibility.limited.name,
          'canChat': false,
          'chatLockedReason': '压缩中仅被提到，用户没有见面，也未确认可直接沟通。',
        },
    ];
  }

  List<Map<String, dynamic>> _sanitizeNewCharacterMaps(
    List<Map<String, dynamic>> values,
  ) {
    final seenNames = <String>{};
    final sanitized = <Map<String, dynamic>>[];
    for (final value in values) {
      final name = _readString(value, 'name', '').trim();
      final normalized = _normalizedCharacterName(name);
      if (normalized.isEmpty || seenNames.contains(normalized)) {
        continue;
      }
      if (!_isValidNewCharacterCandidate(value, name)) {
        continue;
      }
      seenNames.add(normalized);
      sanitized.add(value);
    }
    return sanitized;
  }

  bool _isValidNewCharacterCandidate(Map<dynamic, dynamic> value, String name) {
    final trimmed = name.trim();
    if (trimmed.length < 2 || trimmed.length > 10) {
      return false;
    }
    if (_looksLikeCommonPhrase(trimmed)) {
      return false;
    }
    if (RegExp(r'[，。！？、：；“”"\s]').hasMatch(trimmed)) {
      return false;
    }
    if (RegExp(
      r'^(我|你|他|她|它|我们|你们|他们|她们|需要|既然|那些|这个|那个|什么|逐|从|对)',
    ).hasMatch(trimmed)) {
      return false;
    }
    if (RegExp(r'(的|和|或|与|以及|需要|那些|这个|那个)$').hasMatch(trimmed)) {
      return false;
    }
    final role = _readString(value, 'role', '').trim();
    final status = _readString(value, 'status', '').trim();
    final goal = _readString(value, 'goal', '').trim();
    final voice = _readString(value, 'voice', '').trim();
    final hasSpecificEvidence =
        role.isNotEmpty &&
        role != '压缩中发现的相关人物' &&
        role != '相关人物' &&
        !role.contains('细节待确认');
    final hasSpecificStatus =
        status.length >= 8 &&
        status != '从压缩对话中提到，细节待确认。' &&
        !status.contains('细节待确认');
    return hasSpecificEvidence ||
        hasSpecificStatus ||
        goal.length >= 6 ||
        voice.length >= 4;
  }

  bool _looksLikeCommonPhrase(String value) {
    const stopWords = {
      '自动总结',
      '当前角色',
      '世界状态',
      '用户状态',
      '长期记忆',
      '之前对话',
      '规则实体',
      '边境领主',
      '边境士兵',
      '魔法师',
      '人类帝国',
      '沙漠贸易',
      '我是你的',
      '什么尊贵',
      '既然阿来',
      '这么心疼',
      '逐恶意影子',
      '对那些文书',
      '我亲爱的',
      '真正的边境',
      '需要',
    };
    if (stopWords.contains(value)) {
      return true;
    }
    return RegExp(
      r'^(我|你|他|她|它|我们|你们|他们|她们|需要|既然|那些|这个|那个|什么|逐|从|对)',
    ).hasMatch(value);
  }

  Future<String> _repairCompressionJson({
    required String invalidText,
    required String compressedText,
    required String fullText,
    required List<Map<String, dynamic>> existingCharacterIndex,
  }) async {
    try {
      final result = await _client.completeWithUsage(
        config: _config.copyWith(stream: false, maxTokens: 1400),
        pack: PromptPack(
          systemPrompt: [
            '你正在修复小说 Agent 压缩器的无效输出。',
            '只能返回合法 JSON 对象，不要 Markdown，不要解释。',
            '字段：memorySummary, worldSummary, currentScene, naturalBackground, worldFacts, userStatus, userAssets, userBackground, activeCharacterStatus, characterStatuses, characterUpdates, newCharacters。',
            'memorySummary 必须是短事实摘要，不要复述完整对话，不要出现 user:/assistant: 前缀。',
            '只有明确具名、可独立行动、对剧情长期重要的人物或实体才能放入 newCharacters；不要把泛称、组织、地点、物品、句子片段、称谓短语放进去。',
            '如果原输出里提到已有角色的新状态、目标、身份或语气，必须按已有 id 放入 characterUpdates。',
            '同名或同 id 的已有角色只能放 characterUpdates，不要重复放入 newCharacters。',
          ].join('\n'),
          messages: [
            ChatMessage(
              role: ChatRole.user,
              content: jsonEncode({
                'invalidOutput': invalidText,
                'compressedConversation': compressedText,
                'fullCurrentSegment': fullText,
                'existingCharacterIndex': existingCharacterIndex,
              }),
            ),
          ],
        ),
      );
      return result.content;
    } catch (_) {
      return invalidText;
    }
  }

  void _applyCompressionDigest(
    _CompressionDigest digest, {
    String? activeCharacterId,
  }) {
    if (digest.worldSummary.isNotEmpty ||
        digest.currentScene.isNotEmpty ||
        digest.naturalBackground.isNotEmpty ||
        digest.stateLedger.hasData) {
      _world = _world.copyWith(
        summary: digest.worldSummary.isEmpty ? null : digest.worldSummary,
        currentScene: digest.currentScene.isEmpty ? null : digest.currentScene,
        narrativeBackground: digest.naturalBackground.isEmpty
            ? null
            : digest.naturalBackground,
        stateLedger: digest.stateLedger.hasData
            ? _world.stateLedger.merge(digest.stateLedger)
            : null,
      );
    }

    if (digest.userStatus.isNotEmpty ||
        digest.userAssets.isNotEmpty ||
        digest.userBackground.isNotEmpty) {
      _userProfile = _userProfile.copyWith(
        status: digest.userStatus.isEmpty ? null : digest.userStatus,
        assets: digest.userAssets.isEmpty ? null : digest.userAssets,
        background: digest.userBackground.isEmpty
            ? null
            : digest.userBackground,
      );
    }

    if (digest.characterStatuses.isNotEmpty ||
        digest.activeCharacterStatus.isNotEmpty) {
      _characters = [
        for (final character in _characters)
          if (digest.characterStatuses[character.id]?.trim().isNotEmpty ??
              false)
            character.copyWith(
              status: digest.characterStatuses[character.id]!.trim(),
            )
          else if (character.id == activeCharacterId &&
              digest.activeCharacterStatus.isNotEmpty)
            character.copyWith(status: digest.activeCharacterStatus)
          else
            character,
      ];
    }
    if (digest.characterUpdates.isNotEmpty) {
      _characters = _mergeCharacters(
        _characters,
        [
          for (final value in digest.characterUpdates)
            _characterFromMap(value, allowFallbackId: false),
        ].whereType<CharacterCard>().toList(),
      );
    }
    final createdCharacters = <CharacterCard>[];
    for (final value in digest.newCharacters) {
      final character = _characterFromMap(value, allowFallbackId: true);
      if (character != null) {
        createdCharacters.add(character);
      }
    }
    if (createdCharacters.isNotEmpty) {
      _characters = _mergeCharacters(_characters, createdCharacters);
    }
    if (_activeCharacterId != null &&
        !_characters.any(
          (character) =>
              character.id == _activeCharacterId && character.canChat,
        )) {
      _activeCharacterId = _firstChatableCharacterId();
    }

    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(
        world: _world,
        userProfile: _userProfile,
        characters: _characters,
        activeCharacterId: _activeCharacterId,
      ),
    );
  }

  void _applyScenarioJson(
    String rawText, {
    required bool append,
    required String prompt,
  }) {
    final parsed = _tryReadJsonObject(rawText);
    if (parsed == null) {
      throw const FormatException('生成结果不是合法 JSON。');
    }

    final baseWorld = append
        ? _world
        : WorldBible(title: _fallbackScenarioTitle(prompt), summary: '');
    final baseUser = append ? _userProfile : const UserProfile();
    final baseCharacters = append ? _characters : const <CharacterCard>[];

    final worldJson = parsed['world'];
    if (worldJson is Map) {
      _world = baseWorld.copyWith(
        title: _readString(worldJson, 'title', baseWorld.title),
        displayTitle: _readDisplayTitle(worldJson, baseWorld.displayTitle),
        summary: _readString(worldJson, 'summary', baseWorld.summary),
        currentScene: _readString(
          worldJson,
          'currentScene',
          baseWorld.currentScene,
        ),
        narrativeBackground: _readString(
          worldJson,
          'narrativeBackground',
          baseWorld.narrativeBackground,
        ),
        rules:
            _readStringList(worldJson['rules']) ??
            (append ? baseWorld.rules : const []),
        stateLedger: _readScenarioWorldFacts(
          worldJson,
          current: append ? baseWorld.stateLedger : const WorldStateLedger(),
          append: append,
        ),
      );
    } else if (!append) {
      _world = baseWorld;
    }

    final userJson = parsed['userProfile'];
    if (userJson is Map) {
      _userProfile = baseUser.copyWith(
        persona: _readString(userJson, 'persona', baseUser.persona),
        status: _readString(userJson, 'status', baseUser.status),
        assets: _readString(userJson, 'assets', baseUser.assets),
        background: _readString(userJson, 'background', baseUser.background),
      );
    } else if (!append) {
      _userProfile = baseUser;
    }

    final generatedCharacters = <CharacterCard>[];
    final charactersJson = parsed['characters'];
    if (charactersJson is List) {
      for (final value in charactersJson) {
        if (value is! Map) {
          continue;
        }
        final name = _readString(value, 'name', '').trim();
        if (name.isEmpty) {
          continue;
        }
        final existing = append
            ? _findCharacterByIdOrName(_readString(value, 'id', ''), name)
            : null;
        generatedCharacters.add(
          CharacterCard(
            id: existing?.id ?? _readString(value, 'id', _uuid.v4()),
            name: name,
            gender: _inferCharacterGender(value, existing, name),
            role: _readString(value, 'role', existing?.role ?? ''),
            voice: _readString(value, 'voice', existing?.voice ?? ''),
            goal: _readString(value, 'goal', existing?.goal ?? ''),
            status: _readString(value, 'status', existing?.status ?? ''),
            avatarPath: existing?.avatarPath ?? '',
            visibility: _readVisibility(
              value['visibility'],
              existing?.visibility ?? CharacterVisibility.limited,
            ),
            visibleMemoryIds: existing?.visibleMemoryIds ?? const [],
            canChat: _readBool(value['canChat'], existing?.canChat ?? true),
            chatLockedReason: _readString(
              value,
              'chatLockedReason',
              existing?.chatLockedReason ?? '',
            ),
          ),
        );
      }
    }

    if (generatedCharacters.isNotEmpty) {
      _characters = append
          ? _mergeCharacters(baseCharacters, generatedCharacters)
          : generatedCharacters;
      if (_activeCharacterId == null ||
          !_characters.any((character) => character.id == _activeCharacterId)) {
        _activeCharacterId = _characters.first.id;
      }
    } else if (!append) {
      _characters = const [];
      _activeCharacterId = null;
    }

    if (!append) {
      _memories = const [];
    }

    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(
        name: append
            ? sandbox.name
            : _scenarioSandboxNameAfterReplace(sandbox, _world.compactTitle),
        world: _world,
        userProfile: _userProfile,
        characters: _characters,
        memories: _memories,
        activeCharacterId: _activeCharacterId,
      ),
    );
  }

  void _clearScenarioPreview() {
    if (_scenarioPreview.isNotEmpty) {
      _scenarioPreview = '';
    }
  }

  String _fallbackScenarioTitle(String prompt, {String fallback = '新世界'}) {
    final cleaned = prompt.trim();
    if (cleaned.isEmpty) {
      return _validScenarioTitleFallback(fallback);
    }
    final explicitTitle = _extractExplicitScenarioTitle(cleaned);
    if (explicitTitle != null) {
      return explicitTitle;
    }
    if (_isUsefulExistingScenarioTitle(fallback)) {
      return fallback.trim();
    }
    final quotedMatch = RegExp(
      r'[《「“"]([^》」”"]{2,16})[》」”"]',
    ).firstMatch(cleaned);
    if (quotedMatch != null) {
      return quotedMatch.group(1)!.trim();
    }
    final firstSegment = cleaned
        .split(RegExp(r'[，。,；;\n]'))
        .first
        .replaceAll(RegExp(r'^#+\s*'), '')
        .trim();
    final stripped = firstSegment.replaceAll(
      RegExp(r'^(生成|创建|新建|一个|请|帮我|帮忙|构建|设计|设定)+'),
      '',
    );
    if (stripped.length >= 2 && stripped.length <= 16) {
      return stripped;
    }
    return _validScenarioTitleFallback(fallback);
  }

  String? _extractExplicitScenarioTitle(String cleaned) {
    final titleMatch = RegExp(
      r'(?:世界观名称|世界名称|作品名|标题|名字|名为|叫做|叫|(?:生成|创建|新建)?(?:新)?设定)\s*[:：]\s*([^\s，。,；;\n#]{2,16})',
    ).firstMatch(cleaned);
    if (titleMatch != null) {
      return titleMatch.group(1)!.trim();
    }
    final namedMatch = RegExp(
      r'(?:名为|叫做|叫)\s*([^\s，。,；;\n#]{2,16})',
    ).firstMatch(cleaned);
    if (namedMatch != null) {
      return namedMatch.group(1)!.trim();
    }
    return null;
  }

  String _validScenarioTitleFallback(String fallback) {
    return _isUsefulExistingScenarioTitle(fallback) ? fallback.trim() : '新世界';
  }

  bool _isUsefulExistingScenarioTitle(String title) {
    final trimmed = title.trim();
    return trimmed.isNotEmpty &&
        trimmed != '新世界' &&
        trimmed != '雾都边境' &&
        trimmed != '默认沙盒' &&
        trimmed != '新沙盒';
  }

  String _scenarioSandboxNameAfterReplace(
    Sandbox sandbox,
    String generatedName,
  ) {
    final currentName = sandbox.name.trim();
    if (currentName.isNotEmpty &&
        currentName != '默认沙盒' &&
        currentName != '新沙盒' &&
        currentName != '雾都边境') {
      return currentName;
    }
    return generatedName.trim().isEmpty ? '新世界' : generatedName;
  }

  String _fallbackScenarioSummary(String prompt) {
    final lines = prompt
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .where((line) => !line.startsWith('#'))
        .toList();
    if (lines.isEmpty) {
      return '';
    }
    final firstMeaningful = lines.firstWhere(
      (line) => !RegExp(
        r'^(世界观名称|世界观一句话概括|世界基本设定|关键历史事件|力量体系|社会结构|核心角色|用户初始设定)\s*[:：]?$',
      ).hasMatch(line),
      orElse: () => lines.first,
    );
    return firstMeaningful.length <= 120
        ? firstMeaningful
        : firstMeaningful.substring(0, 120);
  }

  String _compactGeneratedTitle(String title) {
    final trimmed = title.trim();
    if (trimmed.length <= 12) {
      return trimmed;
    }
    return trimmed.substring(0, 12);
  }

  CharacterCard? _findCharacterByIdOrName(String id, String name) {
    final normalizedName = _normalizedCharacterName(name);
    for (final character in _characters) {
      if (id.isNotEmpty && character.id == id) {
        return character;
      }
      if (_characterMatchesName(character, normalizedName)) {
        return character;
      }
    }
    return null;
  }

  List<CharacterCard> _mergeCharacters(
    List<CharacterCard> existing,
    List<CharacterCard> incoming,
  ) {
    var result = existing;
    for (final character in incoming) {
      final incomingName = _normalizedCharacterName(character.name);
      final incomingAliases = character.aliases
          .map(_normalizedCharacterName)
          .where((alias) => alias.isNotEmpty)
          .toSet();
      result = [
        for (final item in result)
          if (item.id == character.id ||
              _characterMatchesName(item, incomingName) ||
              incomingAliases.any(
                (alias) => _characterMatchesName(item, alias),
              ))
            _mergeCharacterCard(item, character)
          else
            item,
      ];
      final replaced = result.any(
        (item) =>
            item.id == character.id ||
            _characterMatchesName(item, incomingName) ||
            incomingAliases.any((alias) => _characterMatchesName(item, alias)),
      );
      if (!replaced) {
        result = [...result, character];
      }
    }
    return result;
  }

  CharacterCard? _characterFromMap(
    Map<dynamic, dynamic> value, {
    required bool allowFallbackId,
  }) {
    final explicitName = _readString(value, 'name', '').trim();
    final explicitId = _readString(value, 'id', '').trim();
    final existing = _findCharacterByIdOrName(explicitId, explicitName);
    final name = explicitName.isEmpty
        ? existing?.name.trim() ?? ''
        : explicitName;
    if (name.isEmpty) {
      return null;
    }
    if (existing == null && _looksLikeCommonPhrase(name)) {
      return null;
    }
    if (existing == null && explicitId.isEmpty && !allowFallbackId) {
      return null;
    }
    return CharacterCard(
      id:
          existing?.id ??
          _readString(value, 'id', allowFallbackId ? _uuid.v4() : ''),
      name: name,
      gender: _inferCharacterGender(value, existing, name),
      role: _readString(value, 'role', existing?.role ?? ''),
      voice: _readString(value, 'voice', existing?.voice ?? ''),
      goal: _readString(value, 'goal', existing?.goal ?? ''),
      status: _readString(value, 'status', existing?.status ?? ''),
      aliases: _mergeStringValues(
        existing?.aliases ?? const [],
        _readStringList(value['aliases']) ?? const [],
      ),
      avatarPath: existing?.avatarPath ?? '',
      visibility: _readVisibility(
        value['visibility'],
        existing?.visibility ?? CharacterVisibility.limited,
      ),
      visibleMemoryIds: existing?.visibleMemoryIds ?? const [],
      canChat: _readBool(value['canChat'], existing?.canChat ?? true),
      chatLockedReason: _readString(
        value,
        'chatLockedReason',
        existing?.chatLockedReason ?? '',
      ),
    );
  }

  bool _characterMatchesName(CharacterCard character, String normalizedName) {
    if (normalizedName.isEmpty) {
      return false;
    }
    if (_normalizedCharacterName(character.name) == normalizedName) {
      return true;
    }
    return character.aliases.any(
      (alias) => _normalizedCharacterName(alias) == normalizedName,
    );
  }

  String _normalizedCharacterName(String value) {
    return value.trim().toLowerCase().replaceAll(
      RegExp(r'[\s·・_\-医生先生女士小姐叔叔伯父]'),
      '',
    );
  }

  CharacterCard _mergeCharacterCard(
    CharacterCard existing,
    CharacterCard incoming,
  ) {
    return existing.copyWith(
      gender: incoming.gender.trim().isEmpty
          ? existing.gender
          : incoming.gender,
      role: incoming.role.trim().isEmpty ? existing.role : incoming.role,
      voice: incoming.voice.trim().isEmpty ? existing.voice : incoming.voice,
      goal: incoming.goal.trim().isEmpty ? existing.goal : incoming.goal,
      status: incoming.status.trim().isEmpty
          ? existing.status
          : incoming.status,
      aliases: _mergeStringValues(existing.aliases, [
        incoming.name,
        ...incoming.aliases,
      ]),
      visibility: incoming.visibility,
      visibleMemoryIds: _mergeStringValues(
        existing.visibleMemoryIds,
        incoming.visibleMemoryIds,
      ),
      canChat: incoming.canChat,
      chatLockedReason: incoming.chatLockedReason.trim().isEmpty
          ? existing.chatLockedReason
          : incoming.chatLockedReason,
    );
  }

  String _inferCharacterGender(
    Map<dynamic, dynamic> value,
    CharacterCard? existing,
    String name,
  ) {
    final explicit = _readString(value, 'gender', '').trim();
    if (explicit.isNotEmpty) {
      return explicit;
    }
    final existingGender = existing?.gender.trim() ?? '';
    if (existingGender.isNotEmpty) {
      return existingGender;
    }
    final evidence = [
      name,
      _readString(value, 'role', ''),
      _readString(value, 'voice', ''),
      _readString(value, 'goal', ''),
      _readString(value, 'status', ''),
      _readString(value, 'background', ''),
    ].join(' ');
    if (RegExp(
      r'(男性|男人|男士|男孩|男孩儿|少年|青年|父亲|哥哥|弟弟|叔叔|伯爵|男爵|部长|医生|他)',
    ).hasMatch(evidence)) {
      return '男';
    }
    if (RegExp(
      r'(女性|女人|女士|女孩|女孩儿|少女|母亲|姐姐|妹妹|夫人|女爵|女王|她)',
    ).hasMatch(evidence)) {
      return '女';
    }
    return '';
  }

  CharacterVisibility _readVisibility(
    Object? value,
    CharacterVisibility fallback,
  ) {
    if (value is! String) {
      return fallback;
    }
    return CharacterVisibility.values.firstWhere(
      (visibility) => visibility.name == value,
      orElse: () => fallback,
    );
  }

  String _formatForSummary(ChatMessage message) {
    return jsonEncode({
      'messageId': message.id,
      'role': message.role.wireName,
      'speakerId': message.speakerId,
      'sceneId': message.sceneId,
      'audienceCharacterIds': message.audienceCharacterIds,
      'visibleToCharacterIds': message.visibleToCharacterIds,
      'visibilityScope': message.visibilityScope.name,
      'content': message.content,
      'imageCount': message.imagePaths.length,
    });
  }

  Future<void> _persist() async {
    _syncCurrentConversation();
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(
        providerConfig: _config,
        userProfile: _userProfile,
        world: _world,
        characters: _characters,
        memories: _memories,
        activeCharacterId: _activeCharacterId,
        activeConversationId: _currentConversationId,
        updatedAt: DateTime.now(),
      ),
    );
    _settings = _settings.copyWith(activeSandboxId: _currentSandboxId);
    await _repository.saveAppSettings(_settings);
    await _saveCurrentConversationMessages();
    await _repository.saveSandboxes(_sandboxes);
    await _repository.saveMemories(_memories);
    await _repository.saveWorldBible(_world);
    await _repository.saveCharacters(_characters);
    await _repository.saveUserProfile(_userProfile);
  }

  Future<void> flush() => _persist();

  Future<void> _persistConversationProgress() async {
    _syncCurrentConversation();
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(
        providerConfig: _config,
        userProfile: _userProfile,
        world: _world,
        characters: _characters,
        memories: _memories,
        activeCharacterId: _activeCharacterId,
        activeConversationId: _currentConversationId,
        updatedAt: DateTime.now(),
      ),
    );
    await _saveCurrentConversationMessages();
    await _repository.saveSandboxes(_sandboxes);
  }

  void _recalculateEstimatedContextTokens() {
    final pack = _promptCompiler.compile(
      userProfile: _userProfile,
      activeCharacterId: activeCharacter?.id,
      world: _world,
      characters: _characters,
      memories: _memories,
      messages: _messages,
      latestUserMessage: '',
      recentMessageLimitOverride: _config.contextMessageLimit,
    );
    _estimatedContextTokens = TokenEstimator.estimatePromptPack(
      pack,
    ).totalTokens;
  }

  int _totalConversationTokens() {
    return TokenEstimator.estimateMessages(_messages).totalTokens;
  }

  int _compressionKeepMessageCount() {
    final limit = _config.contextMessageLimit;
    if (limit < 0) {
      return _messages.length <= 8 ? 0 : 8;
    }
    return limit.clamp(2, 6).toInt();
  }

  String _currentSceneId() {
    final scene = _world.currentScene.trim();
    if (scene.isEmpty) {
      return 'default-scene';
    }
    return 'scene-${scene.hashCode}';
  }

  List<String> _currentSceneAudienceIds(String? directedCharacterId) {
    final ids = <String>{
      for (final character in characters)
        if (character.canChat &&
            character.visibility != CharacterVisibility.private)
          character.id,
      if (directedCharacterId != null) directedCharacterId,
    };
    return ids.toList();
  }

  ChatMessage? _lastUserMessage() {
    for (var index = _messages.length - 1; index >= 0; index--) {
      final message = _messages[index];
      if (message.role == ChatRole.user) {
        return message;
      }
    }
    return null;
  }

  String? _lastUserSceneId() => _lastUserMessage()?.sceneId;

  List<String> _lastUserAudienceIds() =>
      _lastUserMessage()?.audienceCharacterIds ?? const [];

  MessageVisibilityScope _lastUserVisibilityScope() =>
      _lastUserMessage()?.visibilityScope ?? MessageVisibilityScope.legacy;

  Future<void> _loadCurrentSandboxState({bool hydrateMessages = true}) async {
    final sandbox = currentSandbox;
    _userProfile = sandbox.userProfile;
    _world = sandbox.world;
    _characters = sandbox.characters;
    _memories = sandbox.memories;
    _activeCharacterId =
        characters.any(
          (character) =>
              character.id == sandbox.activeCharacterId && character.canChat,
        )
        ? sandbox.activeCharacterId
        : _firstChatableCharacterId();
    _currentConversationId = sandbox.activeConversationId;
    if (_currentConversationId == null ||
        !sandbox.conversations.any(
          (conversation) => conversation.id == _currentConversationId,
        )) {
      _currentConversationId = sandbox.conversations.isEmpty
          ? null
          : sandbox.conversations.first.id;
    }
    _messages = _currentConversationId == null
        ? const []
        : currentConversation.messages;
    _messagesHydrated = false;
    if (hydrateMessages) {
      await _hydrateCurrentConversationMessages();
    }
  }

  Future<void> _hydrateCurrentConversationMessages() async {
    final sandboxId = _currentSandboxId;
    final conversationId = _currentConversationId;
    if (sandboxId == null || conversationId == null) {
      _messages = const [];
      _messagesHydrated = true;
      return;
    }
    final embeddedMessages = currentConversation.messages;
    final storedMessages = await _repository.loadConversationMessages(
      sandboxId,
      conversationId,
    );
    final useEmbeddedMessages = embeddedMessages.length > storedMessages.length;
    _messages = useEmbeddedMessages ? embeddedMessages : storedMessages;
    _messagesHydrated = true;
    if (useEmbeddedMessages) {
      await _saveCurrentConversationMessages();
    }
    await _dropStaleAssistantPlaceholderIfNeeded();
    _syncCurrentConversation();
  }

  Future<void> _saveCurrentConversationMessages() async {
    final sandboxId = _currentSandboxId;
    final conversationId = _currentConversationId;
    if (!_messagesHydrated || sandboxId == null || conversationId == null) {
      return;
    }
    await _repository.saveConversationMessages(
      sandboxId,
      conversationId,
      _messages,
    );
  }

  Future<void> _dropStaleAssistantPlaceholderIfNeeded() async {
    if (_messages.isEmpty) {
      return;
    }
    final last = _messages.last;
    if (last.role != ChatRole.assistant ||
        last.content.trim().isNotEmpty ||
        last.reasoningContent.trim().isNotEmpty) {
      return;
    }
    final pending = await _repository.loadPendingGeneration();
    final sandboxId = _currentSandboxId;
    final conversationId = _currentConversationId;
    final hasMatchingPending =
        pending != null &&
        pending.sandboxId == sandboxId &&
        pending.conversationId == conversationId &&
        pending.userMessageId.isNotEmpty;
    if (hasMatchingPending) {
      return;
    }
    _messages = _messages.take(_messages.length - 1).toList();
    _syncCurrentConversation();
    await _saveCurrentConversationMessages();
  }

  Future<void> _savePendingGeneration(
    ChatMessage userMessage, {
    String? targetCharacterId,
  }) async {
    final sandboxId = _currentSandboxId;
    final conversationId = _currentConversationId;
    final userMessageId = userMessage.id;
    if (sandboxId == null || conversationId == null || userMessageId == null) {
      return;
    }
    await _repository.savePendingGeneration(
      PendingGeneration(
        sandboxId: sandboxId,
        conversationId: conversationId,
        userMessageId: userMessageId,
        targetCharacterId: targetCharacterId,
        userContent: userMessage.content,
        imagePaths: userMessage.imagePaths,
        createdAt: userMessage.createdAt,
      ),
    );
  }

  Sandbox _createDefaultSandbox() {
    final now = DateTime.now();
    final conversation = _newDefaultConversation(now);
    return Sandbox(
      id: Sandbox.defaultSandboxId,
      name: '默认沙盒',
      providerConfig: _config,
      userProfile: _userProfile,
      world: const WorldBible(
        title: '雾都边境',
        summary: '蒸汽城邦、旧神遗迹与失控记忆共存的小说世界。',
        currentScene: '第一幕：黑塔下的风暴将起。',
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
      memories: const [],
      conversations: [conversation],
      activeConversationId: conversation.id,
      activeCharacterId: 'c1',
      createdAt: now,
      updatedAt: now,
    );
  }

  void _updateCurrentSandbox(Sandbox Function(Sandbox sandbox) update) {
    _sandboxes = [
      for (final sandbox in _sandboxes)
        if (sandbox.id == _currentSandboxId) update(sandbox) else sandbox,
    ];
  }

  void _syncCurrentConversation() {
    if (_currentSandboxId == null ||
        _currentConversationId == null ||
        _sandboxes.isEmpty) {
      return;
    }
    final now = DateTime.now();
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(
        conversations: [
          for (final conversation in sandbox.conversations)
            if (conversation.id == _currentConversationId)
              conversation.copyWith(messages: _messages, updatedAt: now)
            else
              conversation,
        ],
        updatedAt: now,
      ),
    );
  }

  void _replaceCurrentConversation(
    Conversation Function(Conversation conversation) transform,
  ) {
    if (_currentSandboxId == null || _currentConversationId == null) {
      return;
    }
    final now = DateTime.now();
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(
        conversations: [
          for (final conversation in sandbox.conversations)
            if (conversation.id == _currentConversationId)
              transform(conversation)
            else
              conversation,
        ],
        updatedAt: now,
      ),
    );
  }

  Conversation _newDefaultConversation(DateTime now, {String? id}) {
    return Conversation(
      id: id ?? Conversation.defaultConversationId,
      name: '默认对话',
      createdAt: now,
      updatedAt: now,
    );
  }

  String _conversationMarkdown(Sandbox sandbox, Conversation conversation) {
    final buffer = StringBuffer()
      ..writeln('# ${sandbox.name} / ${conversation.name}')
      ..writeln()
      ..writeln('- 世界：${sandbox.world.title}')
      ..writeln('- 导出时间：${DateTime.now().toIso8601String()}')
      ..writeln();
    for (final message in conversation.messages) {
      final time = message.createdAt?.toIso8601String() ?? '';
      buffer
        ..writeln(
          '## ${message.role.wireName}${time.isEmpty ? '' : ' · $time'}',
        )
        ..writeln()
        ..writeln('${message.role.wireName}: ${message.content}')
        ..writeln();
      if (message.reasoningContent.trim().isNotEmpty) {
        buffer
          ..writeln('<details><summary>reasoning</summary>')
          ..writeln()
          ..writeln(message.reasoningContent.trim())
          ..writeln()
          ..writeln('</details>')
          ..writeln();
      }
      if (message.imagePaths.isNotEmpty) {
        buffer
          ..writeln('图片：${message.imagePaths.join(', ')}')
          ..writeln();
      }
    }
    if (conversation.novelChapters.isNotEmpty) {
      buffer
        ..writeln('## 小说章节')
        ..writeln();
      for (final chapter in conversation.novelChapters) {
        buffer
          ..writeln('### ${chapter.title} (v${chapter.revision})')
          ..writeln()
          ..writeln(chapter.content)
          ..writeln();
      }
    }
    return buffer.toString().trimRight();
  }

  String _safeFileName(String value) {
    final cleaned = value
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    if (cleaned.isEmpty) {
      return 'conversation';
    }
    return cleaned.length <= 40 ? cleaned : cleaned.substring(0, 40);
  }

  String _normalizeChapterKey(String value) {
    return value.trim().toLowerCase().replaceAll(
      RegExp(r'[\s\p{P}]+', unicode: true),
      '',
    );
  }

  String _mergeChapterContent(String existing, String incoming) {
    final seen = <String>{};
    final merged = <String>[];
    for (final block in [
      ..._splitChapterBlocks(existing),
      ..._splitChapterBlocks(incoming),
    ]) {
      final normalized = block.trim();
      if (normalized.isEmpty || !seen.add(normalized)) {
        continue;
      }
      merged.add(normalized);
    }
    return merged.join('\n');
  }

  List<String> _splitChapterBlocks(String text) {
    return text
        .split(RegExp(r'\n+'))
        .map((block) => block.trim())
        .where((block) => block.isNotEmpty)
        .toList();
  }

  List<String> _mergeStringValues(
    List<String> existing,
    List<String> incoming,
  ) {
    final seen = <String>{};
    final merged = <String>[];
    for (final value in [...existing, ...incoming]) {
      final normalized = value.trim();
      if (normalized.isEmpty || !seen.add(normalized)) {
        continue;
      }
      merged.add(normalized);
    }
    return merged;
  }

  String _missingApiKeyMessage() {
    return '缺少 ${_providerDisplayName(_config.activeProviderId)} API Key，请在设置页填写。';
  }

  bool _isMissingKeyError(String? message) {
    return message != null &&
        (message.contains('API Key') || message.contains('OPENAI_API_KEY'));
  }

  String _providerDisplayName(String id) {
    return switch (id) {
      'deepseek' => 'DeepSeek',
      'grok' => 'Grok',
      'gemini' => 'Gemini',
      _ => 'OpenAI',
    };
  }

  void _removeTrailingEmptyAssistantPlaceholder() {
    if (_messages.isEmpty) {
      return;
    }
    final last = _messages.last;
    if (last.role != ChatRole.assistant ||
        last.content.trim().isNotEmpty ||
        last.reasoningContent.trim().isNotEmpty) {
      return;
    }
    _messages = _messages.take(_messages.length - 1).toList();
    _syncCurrentConversation();
  }
}

class CompressionDraft {
  const CompressionDraft._({
    required _CompressionDigest digest,
    required this.keptMessages,
    required this.compressedMessages,
    required this.compressedMessageCount,
    required this.beforeTokens,
    required this.afterTokens,
    required this.memoryTarget,
    required this.memoryTargetId,
  }) : _digest = digest;

  final _CompressionDigest _digest;
  final List<ChatMessage> keptMessages;
  final List<ChatMessage> compressedMessages;
  final int compressedMessageCount;
  final int beforeTokens;
  final int afterTokens;
  final MemoryTarget memoryTarget;
  final String? memoryTargetId;

  String get memorySummary => _digest.memorySummary;
  String get worldSummary => _digest.worldSummary;
  String get currentScene => _digest.currentScene;
  String get naturalBackground => _digest.naturalBackground;
  List<String> get worldFacts => _digest.stateLedger.facts;
  String get userStatus => _digest.userStatus;
  String get userAssets => _digest.userAssets;
  String get userBackground => _digest.userBackground;
  String get activeCharacterStatus => _digest.activeCharacterStatus;
  Map<String, String> get characterStatuses => _digest.characterStatuses;
  List<Map<String, dynamic>> get characterUpdates => _digest.characterUpdates;
  List<Map<String, dynamic>> get newCharacters => _digest.newCharacters;
  String get compressedTranscriptPreview => compressedMessages
      .map((message) => '${message.role.wireName}: ${message.content}')
      .join('\n\n');

  CompressionDraft copyWith({
    String? memorySummary,
    String? worldSummary,
    String? currentScene,
    String? naturalBackground,
    List<String>? worldFacts,
    String? userStatus,
    String? userAssets,
    String? userBackground,
    String? activeCharacterStatus,
    List<Map<String, dynamic>>? newCharacters,
  }) {
    return CompressionDraft._(
      digest: _digest.copyWith(
        memorySummary: memorySummary,
        worldSummary: worldSummary,
        currentScene: currentScene,
        naturalBackground: naturalBackground,
        stateLedger: worldFacts == null
            ? null
            : WorldStateLedger(facts: worldFacts),
        userStatus: userStatus,
        userAssets: userAssets,
        userBackground: userBackground,
        activeCharacterStatus: activeCharacterStatus,
        newCharacters: newCharacters,
      ),
      keptMessages: keptMessages,
      compressedMessages: compressedMessages,
      compressedMessageCount: compressedMessageCount,
      beforeTokens: beforeTokens,
      afterTokens: afterTokens,
      memoryTarget: memoryTarget,
      memoryTargetId: memoryTargetId,
    );
  }
}

extension on ChatUsage {
  ChatUsage copyWithEstimatedCompletion(String content) {
    final completion = TokenEstimator.estimateText(content);
    return ChatUsage(
      promptTokens: promptTokens,
      completionTokens: completion,
      totalTokens: promptTokens + completion,
      estimated: true,
    );
  }
}

Map<String, dynamic>? _tryReadJsonObject(String text) {
  try {
    return jsonDecode(_extractJson(text)) as Map<String, dynamic>;
  } catch (_) {
    return null;
  }
}

String _extractJson(String text) {
  return _extractFirstBalancedJsonObject(text) ?? text.trim();
}

String _readString(Map<dynamic, dynamic> parsed, String key, String fallback) {
  final value = parsed[key];
  if (value is String && value.trim().isNotEmpty) {
    return value.trim();
  }
  return fallback;
}

bool _readBool(Object? value, bool fallback) {
  if (value is bool) {
    return value;
  }
  if (value is String) {
    final normalized = value.trim().toLowerCase();
    if (normalized == 'true' || normalized == 'yes' || normalized == '可对话') {
      return true;
    }
    if (normalized == 'false' || normalized == 'no' || normalized == '不可对话') {
      return false;
    }
  }
  return fallback;
}

String _readDisplayTitle(Map<dynamic, dynamic> parsed, String fallback) {
  final explicit = _readString(parsed, 'displayTitle', '');
  if (explicit.isNotEmpty) {
    return explicit.length <= 12 ? explicit : explicit.substring(0, 12);
  }
  final shortTitle = _readString(parsed, 'shortTitle', '');
  if (shortTitle.isNotEmpty) {
    return shortTitle.length <= 12 ? shortTitle : shortTitle.substring(0, 12);
  }
  final title = _readString(parsed, 'title', fallback);
  if (title.length <= 12) {
    return title;
  }
  return title.substring(0, 12);
}

List<String>? _readStringList(Object? value) {
  if (value is! List) {
    return null;
  }
  return [
    for (final item in value)
      if (item is String && item.trim().isNotEmpty) item.trim(),
  ];
}

WorldStateLedger _readScenarioWorldFacts(
  Map<dynamic, dynamic> worldJson, {
  required WorldStateLedger current,
  required bool append,
}) {
  final incoming = _readWorldFacts(worldJson);
  if (incoming == null) {
    return current;
  }
  return append ? current.merge(incoming) : incoming;
}

WorldStateLedger _mergeWorldFactsFromJson(
  Map<dynamic, dynamic> json,
  WorldStateLedger fallback,
) {
  final incoming = _readWorldFacts(json);
  return incoming == null ? fallback : fallback.merge(incoming);
}

WorldStateLedger? _readWorldFacts(Map<dynamic, dynamic> json) {
  final parts = <WorldStateLedger>[];
  final explicit = json['worldFacts'] ?? json['facts'];
  if (explicit != null) {
    final ledger = WorldStateLedger.fromJson(explicit);
    if (ledger.hasData) {
      parts.add(ledger);
    }
  }
  final stateLedger = WorldStateLedger.fromJson(json['stateLedger']);
  if (stateLedger.hasData) {
    parts.add(stateLedger);
  }
  final topLevelLedger = WorldStateLedger.fromJson(json);
  if (topLevelLedger.hasData) {
    parts.add(topLevelLedger);
  }
  if (parts.isEmpty) {
    return null;
  }
  var merged = const WorldStateLedger();
  for (final part in parts) {
    merged = merged.merge(part);
  }
  return merged;
}

class _CompressionDigest {
  const _CompressionDigest({
    required this.memorySummary,
    required this.worldSummary,
    required this.currentScene,
    required this.naturalBackground,
    required this.stateLedger,
    required this.userStatus,
    required this.userAssets,
    required this.userBackground,
    required this.activeCharacterStatus,
    required this.characterStatuses,
    required this.characterUpdates,
    required this.newCharacters,
  });

  final String memorySummary;
  final String worldSummary;
  final String currentScene;
  final String naturalBackground;
  final WorldStateLedger stateLedger;
  final String userStatus;
  final String userAssets;
  final String userBackground;
  final String activeCharacterStatus;
  final Map<String, String> characterStatuses;
  final List<Map<String, dynamic>> characterUpdates;
  final List<Map<String, dynamic>> newCharacters;

  factory _CompressionDigest.fallback({
    required String rawText,
    required WorldBible world,
    required UserProfile userProfile,
    required CharacterCard? activeCharacter,
    required List<CharacterCard> characters,
  }) {
    final summary =
        '自动总结：${rawText.length > 900 ? '${rawText.substring(0, 900)}...' : rawText}';
    return _CompressionDigest(
      memorySummary: summary,
      worldSummary: '',
      currentScene: '',
      naturalBackground: '',
      stateLedger: const WorldStateLedger(),
      userStatus: '',
      userAssets: '',
      userBackground: '',
      activeCharacterStatus: '',
      characterStatuses: const {},
      characterUpdates: const [],
      newCharacters: const [],
    );
  }

  factory _CompressionDigest.fromModelText(
    String text,
    _CompressionDigest fallback,
  ) {
    try {
      final parsed = jsonDecode(_extractJson(text)) as Map<String, dynamic>;
      return _CompressionDigest(
        memorySummary: _readString(
          parsed,
          'memorySummary',
          fallback.memorySummary,
        ),
        worldSummary: _readString(
          parsed,
          'worldSummary',
          fallback.worldSummary,
        ),
        currentScene: _readString(
          parsed,
          'currentScene',
          fallback.currentScene,
        ),
        naturalBackground: _readString(
          parsed,
          'naturalBackground',
          fallback.naturalBackground,
        ),
        stateLedger: _mergeWorldFactsFromJson(parsed, fallback.stateLedger),
        userStatus: _readString(parsed, 'userStatus', fallback.userStatus),
        userAssets: _readString(parsed, 'userAssets', fallback.userAssets),
        userBackground: _readString(
          parsed,
          'userBackground',
          fallback.userBackground,
        ),
        activeCharacterStatus: _readString(
          parsed,
          'activeCharacterStatus',
          fallback.activeCharacterStatus,
        ),
        characterStatuses:
            _readStringMap(parsed['characterStatuses']) ??
            fallback.characterStatuses,
        characterUpdates:
            _readMapList(parsed['characterUpdates']) ??
            fallback.characterUpdates,
        newCharacters:
            _readMapList(parsed['newCharacters']) ?? fallback.newCharacters,
      );
    } catch (_) {
      final trimmed = text.trim();
      if (trimmed.isEmpty) {
        return fallback;
      }
      if (trimmed.contains('{') || trimmed.contains('}')) {
        return fallback;
      }
      return fallback.copyWith(
        memorySummary: trimmed.startsWith('自动总结') ? trimmed : '自动总结：$trimmed',
      );
    }
  }

  _CompressionDigest copyWith({
    String? memorySummary,
    String? worldSummary,
    String? currentScene,
    String? naturalBackground,
    WorldStateLedger? stateLedger,
    String? userStatus,
    String? userAssets,
    String? userBackground,
    String? activeCharacterStatus,
    Map<String, String>? characterStatuses,
    List<Map<String, dynamic>>? characterUpdates,
    List<Map<String, dynamic>>? newCharacters,
  }) {
    return _CompressionDigest(
      memorySummary: memorySummary ?? this.memorySummary,
      worldSummary: worldSummary ?? this.worldSummary,
      currentScene: currentScene ?? this.currentScene,
      naturalBackground: naturalBackground ?? this.naturalBackground,
      stateLedger: stateLedger ?? this.stateLedger,
      userStatus: userStatus ?? this.userStatus,
      userAssets: userAssets ?? this.userAssets,
      userBackground: userBackground ?? this.userBackground,
      activeCharacterStatus:
          activeCharacterStatus ?? this.activeCharacterStatus,
      characterStatuses: characterStatuses ?? this.characterStatuses,
      characterUpdates: characterUpdates ?? this.characterUpdates,
      newCharacters: newCharacters ?? this.newCharacters,
    );
  }

  static String _extractJson(String text) {
    return _extractFirstBalancedJsonObject(text) ?? text.trim();
  }

  static String _readString(
    Map<String, dynamic> parsed,
    String key,
    String fallback,
  ) {
    final value = parsed[key];
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
    return fallback;
  }

  static Map<String, String>? _readStringMap(Object? value) {
    if (value is! Map) {
      return null;
    }
    return {
      for (final entry in value.entries)
        if (entry.key is String &&
            entry.value is String &&
            (entry.value as String).trim().isNotEmpty)
          entry.key as String: (entry.value as String).trim(),
    };
  }

  static List<Map<String, dynamic>>? _readMapList(Object? value) {
    if (value is! List) {
      return null;
    }
    return [
      for (final item in value)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }
}

String? _extractFirstBalancedJsonObject(String text) {
  var start = -1;
  var depth = 0;
  var inString = false;
  var escaped = false;
  for (var index = 0; index < text.length; index++) {
    final char = text[index];
    if (start < 0) {
      if (char == '{') {
        start = index;
        depth = 1;
      }
      continue;
    }
    if (inString) {
      if (escaped) {
        escaped = false;
        continue;
      }
      if (char == '\\') {
        escaped = true;
        continue;
      }
      if (char == '"') {
        inString = false;
      }
      continue;
    }
    if (char == '"') {
      inString = true;
      continue;
    }
    if (char == '{') {
      depth++;
      continue;
    }
    if (char == '}') {
      depth--;
      if (depth == 0) {
        return text.substring(start, index + 1);
      }
    }
  }
  return null;
}
