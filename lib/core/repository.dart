import 'package:hive/hive.dart';

import 'domain.dart';

abstract class NovelAgentRepository {
  Future<AppSettings?> loadAppSettings();
  Future<void> saveAppSettings(AppSettings value);
  Future<List<Sandbox>> loadSandboxes();
  Future<void> saveSandboxes(List<Sandbox> value);
  Future<List<ChatMessage>> loadConversationMessages(
    String sandboxId,
    String conversationId,
  );
  Future<void> saveConversationMessages(
    String sandboxId,
    String conversationId,
    List<ChatMessage> value,
  );
  Future<void> deleteConversationMessages(
    String sandboxId,
    String conversationId,
  );
  Future<PendingGeneration?> loadPendingGeneration();
  Future<void> savePendingGeneration(PendingGeneration? value);
  Future<ProviderConfig?> loadProviderConfig();
  Future<void> saveProviderConfig(ProviderConfig value);
  Future<UserProfile?> loadUserProfile();
  Future<void> saveUserProfile(UserProfile value);
  Future<WorldBible> loadWorldBible();
  Future<void> saveWorldBible(WorldBible value);
  Future<List<CharacterCard>> loadCharacters();
  Future<void> saveCharacters(List<CharacterCard> value);
  Future<List<ChatMessage>> loadMessages();
  Future<void> saveMessages(List<ChatMessage> value);
  Future<List<MemoryItem>> loadMemories();
  Future<void> saveMemories(List<MemoryItem> value);
}

class HiveNovelAgentRepository implements NovelAgentRepository {
  HiveNovelAgentRepository(this._box, {LazyBox<dynamic>? conversationBox})
    : _conversationBox = conversationBox;

  static const providerConfigKey = 'provider_config';
  static const appSettingsKey = 'app_settings';
  static const sandboxesKey = 'sandboxes';
  static const userProfileKey = 'user_profile';
  static const worldBibleKey = 'world_bible';
  static const charactersKey = 'characters';
  static const messagesKey = 'messages';
  static const memoriesKey = 'memories';
  static const conversationMessagesPrefix = 'conversation_messages';
  static const pendingGenerationKey = 'pending_generation';

  String _conversationMessagesKey(String sandboxId, String conversationId) {
    return '${conversationMessagesPrefix}_${sandboxId}_$conversationId';
  }

  final Box<dynamic> _box;
  final LazyBox<dynamic>? _conversationBox;

  @override
  Future<AppSettings?> loadAppSettings() async {
    final value = _box.get(appSettingsKey);
    if (value is Map) {
      return AppSettings.fromJson(value);
    }
    return const AppSettings();
  }

  @override
  Future<void> saveAppSettings(AppSettings value) async {
    await _box.put(appSettingsKey, value.toJson());
  }

  @override
  Future<List<Sandbox>> loadSandboxes() async {
    await _migrateConversationMessagesOutOfMetadataBox();
    final value = _box.get(sandboxesKey);
    if (value is List) {
      final sandboxes = value
          .whereType<Map>()
          .map<Sandbox>(Sandbox.fromJson)
          .toList();
      if (sandboxes.isNotEmpty) {
        for (final sandbox in sandboxes) {
          for (final conversation in sandbox.conversations) {
            if (conversation.messages.isNotEmpty) {
              await saveConversationMessages(
                sandbox.id,
                conversation.id,
                conversation.messages,
              );
            }
          }
        }
        return _stripConversationMessages(sandboxes);
      }
    }

    final provider =
        await loadProviderConfig() ??
        const ProviderConfig(
          baseUrl: ProviderConfig.defaultBaseUrl,
          apiKey: '',
          model: ProviderConfig.defaultModel,
        );
    final userProfile = await loadUserProfile() ?? const UserProfile();
    final world = await loadWorldBible();
    final characters = await loadCharacters();
    final memories = await loadMemories();
    final messages = await loadMessages();
    final now = DateTime.now();
    final conversation = Conversation(
      id: Conversation.defaultConversationId,
      name: '默认对话',
      createdAt: now,
      updatedAt: now,
    );
    if (messages.isNotEmpty) {
      await saveConversationMessages(
        Sandbox.defaultSandboxId,
        conversation.id,
        messages,
      );
    }
    return [
      Sandbox(
        id: Sandbox.defaultSandboxId,
        name: '默认沙盒',
        providerConfig: provider,
        userProfile: userProfile,
        world: world,
        characters: characters,
        memories: memories,
        conversations: [conversation],
        activeConversationId: conversation.id,
        activeCharacterId: characters.isEmpty ? null : characters.first.id,
        createdAt: now,
        updatedAt: now,
      ),
    ];
  }

  @override
  Future<void> saveSandboxes(List<Sandbox> value) async {
    for (final sandbox in value) {
      for (final conversation in sandbox.conversations) {
        if (conversation.messages.isNotEmpty) {
          await saveConversationMessages(
            sandbox.id,
            conversation.id,
            conversation.messages,
          );
        }
      }
    }
    final stripped = _stripConversationMessages(value);
    await _box.put(
      sandboxesKey,
      stripped.map((item) => item.toJson()).toList(),
    );
  }

  @override
  Future<List<ChatMessage>> loadConversationMessages(
    String sandboxId,
    String conversationId,
  ) async {
    final key = _conversationMessagesKey(sandboxId, conversationId);
    final value = await _loadConversationValue(key);
    if (value is List) {
      return _messagesFromJsonList(value);
    }
    final legacyValue = await _migrateConversationMessagesOutOfMetadataBoxKey(
      key,
    );
    if (legacyValue is List) {
      return _messagesFromJsonList(legacyValue);
    }
    if (sandboxId == Sandbox.defaultSandboxId &&
        conversationId == Conversation.defaultConversationId) {
      return _loadLegacyMessages();
    }
    return const [];
  }

  @override
  Future<void> saveConversationMessages(
    String sandboxId,
    String conversationId,
    List<ChatMessage> value,
  ) async {
    await _saveConversationValue(
      _conversationMessagesKey(sandboxId, conversationId),
      value.map((item) => item.toJson()).toList(),
    );
    if (_conversationBox != null &&
        sandboxId == Sandbox.defaultSandboxId &&
        conversationId == Conversation.defaultConversationId) {
      await _box.delete(messagesKey);
    }
  }

  @override
  Future<void> deleteConversationMessages(
    String sandboxId,
    String conversationId,
  ) async {
    await _deleteConversationValue(
      _conversationMessagesKey(sandboxId, conversationId),
    );
    if (sandboxId == Sandbox.defaultSandboxId &&
        conversationId == Conversation.defaultConversationId) {
      await _box.delete(messagesKey);
    }
  }

  Future<dynamic> _loadConversationValue(String key) async {
    final conversationBox = _conversationBox;
    if (conversationBox != null) {
      return conversationBox.get(key);
    }
    return _box.get(key);
  }

  Future<void> _saveConversationValue(String key, Object? value) async {
    final conversationBox = _conversationBox;
    if (conversationBox != null) {
      await conversationBox.put(key, value);
      return;
    }
    await _box.put(key, value);
  }

  Future<void> _deleteConversationValue(String key) async {
    final conversationBox = _conversationBox;
    if (conversationBox != null) {
      await conversationBox.delete(key);
      await _box.delete(key);
      return;
    }
    await _box.delete(key);
  }

  Future<void> _migrateConversationMessagesOutOfMetadataBox() async {
    if (_conversationBox == null) {
      return;
    }
    final keys = _box.keys
        .where(
          (key) =>
              key is String && key.startsWith('${conversationMessagesPrefix}_'),
        )
        .cast<String>()
        .toList();
    for (final key in keys) {
      await _migrateConversationMessagesOutOfMetadataBoxKey(key);
    }
  }

  Future<dynamic> _migrateConversationMessagesOutOfMetadataBoxKey(
    String key,
  ) async {
    if (_conversationBox == null) {
      return null;
    }
    final value = _box.get(key);
    if (value == null) {
      return null;
    }
    await _saveConversationValue(key, value);
    await _box.delete(key);
    return value;
  }

  @override
  Future<PendingGeneration?> loadPendingGeneration() async {
    final value = _box.get(pendingGenerationKey);
    if (value is Map) {
      return PendingGeneration.fromJson(value);
    }
    return null;
  }

  @override
  Future<void> savePendingGeneration(PendingGeneration? value) async {
    if (value == null) {
      await _box.delete(pendingGenerationKey);
      return;
    }
    await _box.put(pendingGenerationKey, value.toJson());
  }

  List<Sandbox> _stripConversationMessages(List<Sandbox> value) {
    return value
        .map(
          (sandbox) => sandbox.copyWith(
            conversations: [
              for (final conversation in sandbox.conversations)
                conversation.copyWith(messages: const []),
            ],
          ),
        )
        .toList();
  }

  @override
  Future<ProviderConfig?> loadProviderConfig() async {
    final value = _box.get(providerConfigKey);
    if (value is Map) {
      return ProviderConfig.fromJson(value);
    }
    return null;
  }

  @override
  Future<void> saveProviderConfig(ProviderConfig value) async {
    await _box.put(providerConfigKey, value.toJson());
  }

  @override
  Future<UserProfile?> loadUserProfile() async {
    final value = _box.get(userProfileKey);
    if (value is Map) {
      return UserProfile.fromJson(value);
    }
    return const UserProfile(name: '我', persona: '慢热剧情玩家');
  }

  @override
  Future<void> saveUserProfile(UserProfile value) async {
    await _box.put(userProfileKey, value.toJson());
  }

  @override
  Future<WorldBible> loadWorldBible() async {
    final value = _box.get(worldBibleKey);
    if (value is Map) {
      return WorldBible.fromJson(value);
    }
    return const WorldBible(
      title: '雾都边境',
      summary: '蒸汽城邦、旧神遗迹与失控记忆共存的小说世界。',
      rules: ['不得推翻已确认世界观', '新增设定必须兼容现有设定'],
      currentScene: '第一幕：黑塔下的风暴将起。',
    );
  }

  @override
  Future<void> saveWorldBible(WorldBible value) async {
    await _box.put(worldBibleKey, value.toJson());
  }

  @override
  Future<List<CharacterCard>> loadCharacters() async {
    final value = _box.get(charactersKey);
    if (value is List) {
      return value
          .whereType<Map>()
          .map<CharacterCard>((json) => CharacterCard.fromJson(json))
          .toList();
    }
    return const [
      CharacterCard(
        id: 'c1',
        name: '林鸦',
        role: '边境侦探',
        voice: '冷静、短句、习惯反问',
        goal: '查清黑塔失踪案',
        status: '刚拿到煤晶怀表',
      ),
    ];
  }

  @override
  Future<void> saveCharacters(List<CharacterCard> value) async {
    await _box.put(charactersKey, value.map((item) => item.toJson()).toList());
  }

  @override
  Future<List<ChatMessage>> loadMessages() async {
    final migratedMessages = await _loadConversationValue(
      _conversationMessagesKey(
        Sandbox.defaultSandboxId,
        Conversation.defaultConversationId,
      ),
    );
    if (migratedMessages is List) {
      return _messagesFromJsonList(migratedMessages);
    }
    return _loadLegacyMessages();
  }

  Future<List<ChatMessage>> _loadLegacyMessages() async {
    final value = _box.get(messagesKey);
    if (value is List) {
      return _messagesFromJsonList(value);
    }
    return const [];
  }

  List<ChatMessage> _messagesFromJsonList(List<dynamic> value) {
    return value
        .whereType<Map>()
        .map<ChatMessage>((json) => ChatMessage.fromJson(json))
        .toList();
  }

  @override
  Future<void> saveMessages(List<ChatMessage> value) async {
    await saveConversationMessages(
      Sandbox.defaultSandboxId,
      Conversation.defaultConversationId,
      value,
    );
    await _box.delete(messagesKey);
  }

  @override
  Future<List<MemoryItem>> loadMemories() async {
    final value = _box.get(memoriesKey);
    if (value is List) {
      return value
          .whereType<Map>()
          .map<MemoryItem>((json) => MemoryItem.fromJson(json))
          .toList();
    }
    return const [];
  }

  @override
  Future<void> saveMemories(List<MemoryItem> value) async {
    await _box.put(memoriesKey, value.map((item) => item.toJson()).toList());
  }
}
