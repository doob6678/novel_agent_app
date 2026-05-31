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
  List<CharacterCard> get characters => _characters;
  List<ChatMessage> get messages => _messages;
  List<MemoryItem> get memories => _memories;
  String? get activeCharacterId => _activeCharacterId;
  CharacterCard? get activeCharacter {
    if (_activeCharacterId == null) {
      return null;
    }
    for (final character in _characters) {
      if (character.id == _activeCharacterId) {
        return character;
      }
    }
    return null;
  }

  ChatUsage get lastUsage => _lastUsage;
  int get estimatedContextTokens => _estimatedContextTokens;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get isLoaded => _loaded;
  bool get messagesHydrated => _messagesHydrated;

  Future<void> load({bool hydrateMessages = true}) async {
    _settings = (await _repository.loadAppSettings()) ?? const AppSettings();
    _sandboxes = await _repository.loadSandboxes();
    if (_sandboxes.isEmpty) {
      _sandboxes = [_createDefaultSandbox()];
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
      await _generateAssistantForUserMessage(userMessage);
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
    _config = config;
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(providerConfig: config),
    );
    await _repository.saveProviderConfig(config);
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
    _characters = characters;
    if (_activeCharacterId == null && characters.isNotEmpty) {
      _activeCharacterId = characters.first.id;
    }
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(
        characters: characters,
        activeCharacterId: _activeCharacterId,
      ),
    );
    await _repository.saveCharacters(characters);
    await _repository.saveSandboxes(_sandboxes);
    notifyListeners();
  }

  void selectActiveCharacter(String? characterId) {
    _activeCharacterId =
        _characters.any((character) => character.id == characterId)
        ? characterId
        : null;
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(activeCharacterId: _activeCharacterId),
    );
    _repository.saveSandboxes(_sandboxes);
    notifyListeners();
  }

  Future<Sandbox> createSandbox({required String name}) async {
    final now = DateTime.now();
    final conversation = Conversation(
      id: _uuid.v4(),
      name: '默认对话',
      createdAt: now,
      updatedAt: now,
    );
    final sandbox = Sandbox(
      id: _uuid.v4(),
      name: name.trim().isEmpty ? '新沙盒' : name.trim(),
      providerConfig: _config,
      userProfile: _userProfile,
      world: _world,
      characters: _characters,
      memories: const [],
      conversations: [conversation],
      activeConversationId: conversation.id,
      activeCharacterId: _characters.isEmpty ? null : _characters.first.id,
      createdAt: now,
      updatedAt: now,
    );
    _sandboxes = [..._sandboxes, sandbox];
    _currentSandboxId = sandbox.id;
    _settings = _settings.copyWith(activeSandboxId: sandbox.id);
    await _loadCurrentSandboxState();
    await _persist();
    notifyListeners();
    return sandbox;
  }

  Future<void> selectSandbox(String sandboxId) async {
    if (!_sandboxes.any((sandbox) => sandbox.id == sandboxId)) {
      return;
    }
    _currentSandboxId = sandboxId;
    _settings = _settings.copyWith(activeSandboxId: sandboxId);
    await _loadCurrentSandboxState();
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
      _errorMessage = '缺少 OPENAI_API_KEY，无法生成世界观和角色。';
      notifyListeners();
      return;
    }

    _isLoading = true;
    final generationEpoch = ++_generationEpoch;
    _errorMessage = null;
    await _persist();
    notifyListeners();
    try {
      final result = await _client.completeWithUsage(
        config: _config.copyWith(stream: false, maxTokens: 1600),
        pack: PromptPack(
          systemPrompt: [
            '你是手机小说 Agent 的世界观与角色设定生成器。',
            '请只输出 JSON，不要 Markdown，不要解释。',
            'JSON 字段：world, userProfile, characters。',
            'world 字段：title, summary, currentScene, narrativeBackground, rules, worldFacts。',
            'worldFacts 是字符串数组，只写已确认的世界事实记忆；不要拆成资产、兵力、任务等固定表格。',
            'userProfile 字段：persona, status, assets, background。',
            'characters 是数组，每个角色字段：id, name, role, voice, goal, status, visibility。',
            'visibility 只能是 public, limited, private。',
            '必须适配公司经营、规则怪谈、奇幻穿越、边境领主、兵种资产、敌人死亡记录等长期状态。',
          ].join('\n'),
          messages: [
            ChatMessage(
              role: ChatRole.user,
              content: jsonEncode({
                'request': prompt,
                'appendToExisting': append,
                'currentWorld': _world.toJson(),
                'currentUserProfile': _userProfile.toJson(),
                'currentCharacters': _characters
                    .map((character) => character.toJson())
                    .toList(),
                'recentMessages': _messages
                    .take(12)
                    .map(_formatForSummary)
                    .toList(),
              }),
            ),
          ],
        ),
      );
      if (generationEpoch != _generationEpoch) {
        return;
      }
      _applyScenarioJson(result.content, append: append);
      await _persist();
    } catch (error) {
      _errorMessage = error.toString();
    } finally {
      _isLoading = false;
      await _persist();
      notifyListeners();
    }
  }

  Future<void> sendLocalMessage(String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty) {
      return;
    }
    _messages = [
      ..._messages,
      ChatMessage(
        role: ChatRole.user,
        content: text,
        id: _uuid.v4(),
        createdAt: DateTime.now(),
        speakerId: 'user',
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
    _messages = [
      for (final message in _messages)
        if (message.id == messageId)
          message.copyWith(content: next)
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
    await editMessage(messageId: messageId, content: content);
    await regenerateFromMessage(messageId);
  }

  Future<void> regenerateFromMessage(String messageId) async {
    final index = _messages.indexWhere((message) => message.id == messageId);
    if (index < 0 || _isLoading) {
      return;
    }
    final anchor = _messages[index];
    _messages = _messages.take(index + 1).toList();
    _syncCurrentConversation();
    _recalculateEstimatedContextTokens();
    await _persist();
    notifyListeners();

    if (anchor.role == ChatRole.user) {
      await _generateAssistantForUserMessage(anchor);
      return;
    }

    await sendMessage('继续');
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

  Future<void> sendMessage(
    String rawText, {
    List<String> imagePaths = const [],
  }) async {
    final text = rawText.trim();
    if ((text.isEmpty && imagePaths.isEmpty) || _isLoading) {
      return;
    }
    if (!_messagesHydrated) {
      await hydrateActiveConversationMessages(notify: false);
    }

    var priorMessages = List<ChatMessage>.from(_messages);
    final userMessage = ChatMessage(
      role: ChatRole.user,
      content: text,
      id: _uuid.v4(),
      createdAt: DateTime.now(),
      speakerId: 'user',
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
    _isLoading = true;
    final generationEpoch = ++_generationEpoch;
    _errorMessage = null;
    _lastUsage = const ChatUsage();
    _recalculateEstimatedContextTokens();
    await _persist();
    await _savePendingGeneration(userMessage);
    notifyListeners();

    await _autoCompressIfNeeded();
    priorMessages = List<ChatMessage>.from(
      _messages.where((message) => message.id != userMessage.id),
    );

    try {
      final completed = await _completeFromUserMessage(
        userMessage: userMessage,
        priorMessages: priorMessages,
        generationEpoch: generationEpoch,
      );
      if (completed) {
        await _repository.savePendingGeneration(null);
      }
      _recalculateEstimatedContextTokens();
      await _persist();
    } catch (error) {
      _errorMessage = error.toString();
    } finally {
      _isLoading = false;
      await _persist();
      notifyListeners();
    }
  }

  Future<void> _generateAssistantForUserMessage(ChatMessage userMessage) async {
    if (!_messagesHydrated) {
      await hydrateActiveConversationMessages(notify: false);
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
    await _savePendingGeneration(userMessage);
    notifyListeners();
    try {
      final completed = await _completeFromUserMessage(
        userMessage: userMessage,
        priorMessages: priorMessages,
        generationEpoch: generationEpoch,
      );
      if (completed) {
        await _repository.savePendingGeneration(null);
      }
      _recalculateEstimatedContextTokens();
      await _persist();
    } catch (error) {
      _errorMessage = error.toString();
    } finally {
      _isLoading = false;
      await _persist();
      notifyListeners();
    }
  }

  Future<bool> _completeFromUserMessage({
    required ChatMessage userMessage,
    required List<ChatMessage> priorMessages,
    required int generationEpoch,
  }) async {
    final pack = _promptCompiler.compile(
      userProfile: _userProfile,
      activeCharacterId: activeCharacter?.id,
      world: _world,
      characters: _characters,
      memories: _memories,
      messages: priorMessages,
      latestUserMessage: userMessage.content,
      latestUserImagePaths: userMessage.imagePaths,
    );
    final estimatedUsage = TokenEstimator.estimateMessages([
      ChatMessage(role: ChatRole.system, content: pack.systemPrompt),
      ...pack.messages,
    ]);
    if (_config.stream) {
      return _sendStreaming(pack, estimatedUsage, generationEpoch);
    }
    final result = await _client.completeWithUsage(config: _config, pack: pack);
    if (generationEpoch != _generationEpoch) {
      return false;
    }
    final usage = result.usage ?? estimatedUsage;
    _lastUsage = usage;
    _messages = [
      ..._messages,
      ChatMessage(
        role: ChatRole.assistant,
        content: result.content,
        id: _uuid.v4(),
        createdAt: DateTime.now(),
        speakerId: activeCharacter?.id,
        promptTokens: usage.promptTokens,
        completionTokens: usage.completionTokens,
        totalTokens: usage.totalTokens,
      ),
    ];
    _syncCurrentConversation();
    return true;
  }

  Future<bool> _sendStreaming(
    PromptPack pack,
    ChatUsage estimatedUsage,
    int generationEpoch,
  ) async {
    var assistantText = '';
    final assistantId = _uuid.v4();
    _messages = [
      ..._messages,
      ChatMessage(
        role: ChatRole.assistant,
        content: '',
        id: assistantId,
        createdAt: DateTime.now(),
        speakerId: activeCharacter?.id,
        promptTokens: estimatedUsage.promptTokens,
        totalTokens: estimatedUsage.totalTokens,
      ),
    ];
    _syncCurrentConversation();
    await _persistConversationProgress();
    notifyListeners();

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
      if (event.delta.isNotEmpty) {
        assistantText += event.delta;
        _messages = [
          for (final message in _messages)
            if (message.id == assistantId)
              message.copyWith(
                content: assistantText,
                promptTokens: _lastUsage.promptTokens == 0
                    ? estimatedUsage.promptTokens
                    : _lastUsage.promptTokens,
                completionTokens: _lastUsage.completionTokens,
                totalTokens: _lastUsage.totalTokens == 0
                    ? estimatedUsage.totalTokens
                    : _lastUsage.totalTokens,
              )
            else
              message,
        ];
        _syncCurrentConversation();
        await _persistConversationProgress();
        notifyListeners();
      }
    }

    if (_lastUsage.totalTokens == 0) {
      _lastUsage = estimatedUsage.copyWithEstimatedCompletion(assistantText);
    }
    await _persistConversationProgress();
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
    final totalTokens = _totalConversationTokens();
    if (!force && totalTokens < _config.summaryThresholdTokens) {
      return;
    }
    if (_messages.length <= 4 && !force) {
      return;
    }

    final keepCount = _messages.length <= 12
        ? (_messages.length / 2).ceil().clamp(1, _messages.length).toInt()
        : 12;
    final splitIndex = (_messages.length - keepCount).clamp(
      0,
      _messages.length,
    );
    final compressedMessages = _messages.take(splitIndex).toList();
    if (compressedMessages.isEmpty) {
      return;
    }
    final keptMessages = _messages.skip(splitIndex).toList();
    final rawText = compressedMessages.map(_formatForSummary).join('\n');
    final digest = await _buildCompressionDigest(rawText);
    _applyCompressionDigest(digest);
    final summaryMemory = MemoryItem(
      id: _uuid.v4(),
      text: digest.memorySummary,
      target: activeCharacter == null
          ? MemoryTarget.plot
          : MemoryTarget.character,
      targetId: activeCharacter?.id,
      status: MemoryStatus.approved,
      confidence: 0.86,
      createdAt: DateTime.now(),
    );
    _memories = _memoryDeduper.merge(
      existing: _memories,
      incoming: [summaryMemory],
    );
    _messages = keptMessages;
    _syncCurrentConversation();
    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(
        memories: _memories,
        conversations: [
          for (final conversation in sandbox.conversations)
            if (conversation.id == _currentConversationId)
              conversation.copyWith(
                messages: keptMessages,
                summary: digest.memorySummary,
                compressedAt: DateTime.now(),
                updatedAt: DateTime.now(),
              )
            else
              conversation,
        ],
      ),
    );
    _recalculateEstimatedContextTokens();
    await _repository.saveMemories(_memories);
    await _repository.saveWorldBible(_world);
    await _repository.saveUserProfile(_userProfile);
    await _repository.saveCharacters(_characters);
    await _saveCurrentConversationMessages();
    await _repository.saveSandboxes(_sandboxes);
    notifyListeners();
  }

  Future<void> _autoCompressIfNeeded() async {
    if (_totalConversationTokens() >= _config.summaryThresholdTokens) {
      await compressConversation();
    }
  }

  Future<_CompressionDigest> _buildCompressionDigest(String rawText) async {
    final fallback = _CompressionDigest.fallback(
      rawText: rawText,
      world: _world,
      userProfile: _userProfile,
      activeCharacter: activeCharacter,
      characters: _characters,
    );
    if (!_config.hasApiKey || rawText.trim().isEmpty) {
      return fallback;
    }
    try {
      final summaryConfig = _config.copyWith(
        model: _config.summaryModel,
        stream: false,
        maxTokens: 900,
      );
      final result = await _client.completeWithUsage(
        config: summaryConfig,
        pack: PromptPack(
          systemPrompt: [
            '你是小说 Agent 的长期记忆压缩器和状态同步器。',
            '请只输出 JSON，不要 Markdown，不要解释。',
            'JSON 字段：memorySummary, worldSummary, currentScene, naturalBackground, worldFacts, userStatus, userAssets, userBackground, activeCharacterStatus, characterStatuses, newCharacters。',
            'worldFacts 是字符串数组，只保留已确认的世界事实记忆；不要拆成资产、兵力、任务等固定表格。',
            'characterStatuses 是对象，key 是角色 id，value 是该角色最新状态。',
            'newCharacters 是数组，用于新增压缩中发现的真实角色、实体、贵族、敌人、士兵队长或公司成员；字段：id, name, role, voice, goal, status, visibility。',
            '必须保留：人物状态、用户体质/财富/持有物、世界规则、任务、资产、死亡/损失、阵营关系、未解决悬念。',
          ].join('\n'),
          messages: [
            ChatMessage(
              role: ChatRole.user,
              content: jsonEncode({
                'world': _world.toJson(),
                'userProfile': _userProfile.toJson(),
                'characters': _characters
                    .map((character) => character.toJson())
                    .toList(),
                'activeCharacterId': activeCharacter?.id,
                'conversation': rawText,
              }),
            ),
          ],
        ),
      );
      return _CompressionDigest.fromModelText(result.content, fallback);
    } catch (_) {
      return fallback;
    }
  }

  void _applyCompressionDigest(_CompressionDigest digest) {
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
          else if (character.id == activeCharacter?.id &&
              digest.activeCharacterStatus.isNotEmpty)
            character.copyWith(status: digest.activeCharacterStatus)
          else
            character,
      ];
    }
    final createdCharacters = <CharacterCard>[];
    for (final value in digest.newCharacters) {
      final name = _readString(value, 'name', '').trim();
      if (name.isEmpty) {
        continue;
      }
      final existing = _findCharacterByIdOrName(
        _readString(value, 'id', ''),
        name,
      );
      createdCharacters.add(
        CharacterCard(
          id: existing?.id ?? _readString(value, 'id', _uuid.v4()),
          name: name,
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
        ),
      );
    }
    if (createdCharacters.isNotEmpty) {
      _characters = _mergeCharacters(_characters, createdCharacters);
    }

    _updateCurrentSandbox(
      (sandbox) => sandbox.copyWith(
        world: _world,
        userProfile: _userProfile,
        characters: _characters,
      ),
    );
  }

  void _applyScenarioJson(String rawText, {required bool append}) {
    final parsed = _tryReadJsonObject(rawText);
    if (parsed == null) {
      throw const FormatException('生成结果不是合法 JSON。');
    }

    final worldJson = parsed['world'];
    if (worldJson is Map) {
      _world = _world.copyWith(
        title: _readString(worldJson, 'title', _world.title),
        summary: _readString(worldJson, 'summary', _world.summary),
        currentScene: _readString(
          worldJson,
          'currentScene',
          _world.currentScene,
        ),
        narrativeBackground: _readString(
          worldJson,
          'narrativeBackground',
          _world.narrativeBackground,
        ),
        rules: _readStringList(worldJson['rules']) ?? _world.rules,
        stateLedger: _readScenarioWorldFacts(
          worldJson,
          current: _world.stateLedger,
          append: append,
        ),
      );
    }

    final userJson = parsed['userProfile'];
    if (userJson is Map) {
      _userProfile = _userProfile.copyWith(
        persona: _readString(userJson, 'persona', _userProfile.persona),
        status: _readString(userJson, 'status', _userProfile.status),
        assets: _readString(userJson, 'assets', _userProfile.assets),
        background: _readString(
          userJson,
          'background',
          _userProfile.background,
        ),
      );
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
        final existing = _findCharacterByIdOrName(
          _readString(value, 'id', ''),
          name,
        );
        generatedCharacters.add(
          CharacterCard(
            id: existing?.id ?? _readString(value, 'id', _uuid.v4()),
            name: name,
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
          ),
        );
      }
    }

    if (generatedCharacters.isNotEmpty) {
      _characters = append
          ? _mergeCharacters(_characters, generatedCharacters)
          : generatedCharacters;
      if (_activeCharacterId == null ||
          !_characters.any((character) => character.id == _activeCharacterId)) {
        _activeCharacterId = _characters.first.id;
      }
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

  CharacterCard? _findCharacterByIdOrName(String id, String name) {
    for (final character in _characters) {
      if (id.isNotEmpty && character.id == id) {
        return character;
      }
      if (character.name == name) {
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
      var replaced = false;
      result = [
        for (final item in result)
          if (item.id == character.id || item.name == character.name) ...[
            character,
          ] else
            item,
      ];
      replaced = existing.any(
        (item) => item.id == character.id || item.name == character.name,
      );
      if (!replaced) {
        result = [...result, character];
      }
    }
    return result;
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
    final images = message.imagePaths.isEmpty
        ? ''
        : ' [图片${message.imagePaths.length}张]';
    return '${message.role.wireName}: ${message.content}$images';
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
    final selected = ContextWindowPolicy.fixed(
      _config.contextMessageLimit,
    ).select(_messages);
    _estimatedContextTokens = TokenEstimator.estimateMessages(
      selected,
    ).totalTokens;
  }

  int _totalConversationTokens() {
    return TokenEstimator.estimateMessages(_messages).totalTokens;
  }

  Future<void> _loadCurrentSandboxState({bool hydrateMessages = true}) async {
    final sandbox = currentSandbox;
    _config = sandbox.providerConfig;
    _userProfile = sandbox.userProfile;
    _world = sandbox.world;
    _characters = sandbox.characters;
    _memories = sandbox.memories;
    _activeCharacterId =
        _characters.any(
          (character) => character.id == sandbox.activeCharacterId,
        )
        ? sandbox.activeCharacterId
        : null;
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
    if (useEmbeddedMessages) {
      await _saveCurrentConversationMessages();
    }
    _messagesHydrated = true;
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

  Future<void> _savePendingGeneration(ChatMessage userMessage) async {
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
        userContent: userMessage.content,
        imagePaths: userMessage.imagePaths,
        createdAt: userMessage.createdAt,
      ),
    );
  }

  Sandbox _createDefaultSandbox() {
    final now = DateTime.now();
    final conversation = Conversation(
      id: Conversation.defaultConversationId,
      name: '默认对话',
      createdAt: now,
      updatedAt: now,
    );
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
  final trimmed = text.trim();
  final start = trimmed.indexOf('{');
  final end = trimmed.lastIndexOf('}');
  if (start >= 0 && end > start) {
    return trimmed.substring(start, end + 1);
  }
  return trimmed;
}

String _readString(Map<dynamic, dynamic> parsed, String key, String fallback) {
  final value = parsed[key];
  if (value is String && value.trim().isNotEmpty) {
    return value.trim();
  }
  return fallback;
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
  final explicit = json['worldFacts'] ?? json['facts'] ?? json['stateLedger'];
  if (explicit == null) {
    return null;
  }
  final ledger = WorldStateLedger.fromJson(explicit);
  return ledger.hasData ? ledger : null;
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
    final characterStatuses = <String, String>{
      for (final character in characters)
        if (character.status.trim().isNotEmpty)
          character.id: character.status.trim(),
    };
    return _CompressionDigest(
      memorySummary: summary,
      worldSummary: world.summary,
      currentScene: world.currentScene,
      naturalBackground: _composeNaturalBackground(
        world: world,
        userProfile: userProfile,
        activeCharacter: activeCharacter,
        characters: characters,
      ),
      stateLedger: world.stateLedger,
      userStatus: userProfile.status,
      userAssets: userProfile.assets,
      userBackground: userProfile.background,
      activeCharacterStatus: activeCharacter?.status ?? '',
      characterStatuses: characterStatuses,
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
        newCharacters:
            _readMapList(parsed['newCharacters']) ?? fallback.newCharacters,
      );
    } catch (_) {
      final trimmed = text.trim();
      if (trimmed.isEmpty) {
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
      newCharacters: newCharacters ?? this.newCharacters,
    );
  }

  static String _extractJson(String text) {
    final trimmed = text.trim();
    final start = trimmed.indexOf('{');
    final end = trimmed.lastIndexOf('}');
    if (start >= 0 && end > start) {
      return trimmed.substring(start, end + 1);
    }
    return trimmed;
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

String _composeNaturalBackground({
  required WorldBible world,
  required UserProfile userProfile,
  required CharacterCard? activeCharacter,
  required List<CharacterCard> characters,
}) {
  final parts = <String>[
    if (world.summary.trim().isNotEmpty) world.summary.trim(),
    if (world.currentScene.trim().isNotEmpty) world.currentScene.trim(),
    if (userProfile.persona.trim().isNotEmpty)
      '用户人设：${userProfile.persona.trim()}',
    if (userProfile.status.trim().isNotEmpty)
      '用户状态：${userProfile.status.trim()}',
    if (userProfile.assets.trim().isNotEmpty)
      '用户资产：${userProfile.assets.trim()}',
    if (world.stateLedger.hasData)
      '世界事实：${world.stateLedger.toPromptLines().join('；')}',
    if (activeCharacter?.name.trim().isNotEmpty ?? false)
      '当前角色：${activeCharacter!.name}（${activeCharacter.status.trim()}）',
    if (characters.isNotEmpty)
      '角色：${characters.take(4).map((character) => '${character.name}=${character.status}').join('；')}',
  ];
  return parts.join('｜');
}
