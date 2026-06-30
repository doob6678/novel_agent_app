import 'package:novel_agent_app/core/domain.dart';
import 'package:novel_agent_app/core/repository.dart';

class FakeNovelAgentRepository implements NovelAgentRepository {
  AppSettings settings = const AppSettings(themeMode: AppThemeMode.system);
  ProviderConfig? config;
  UserProfile userProfile = const UserProfile(name: '杜白');
  WorldBible world = const WorldBible(title: '雾都边境', summary: '蒸汽城邦与旧神遗迹并存。');
  List<CharacterCard> characters = const [
    CharacterCard(
      id: 'c1',
      name: '林鸦',
      role: '边境侦探',
      voice: '冷静',
      goal: '查案',
      status: '待命',
    ),
  ];
  List<ChatMessage> messages = const [];
  List<MemoryItem> memories = const [];
  List<Sandbox> sandboxes = const [];
  PendingGeneration? pendingGeneration;
  final Map<String, List<ChatMessage>> conversationMessages = {};

  String _conversationKey(String sandboxId, String conversationId) {
    return '$sandboxId::$conversationId';
  }

  @override
  Future<AppSettings?> loadAppSettings() async => settings;

  @override
  Future<void> saveAppSettings(AppSettings value) async {
    settings = value;
  }

  @override
  Future<List<Sandbox>> loadSandboxes() async => sandboxes;

  @override
  Future<void> saveSandboxes(List<Sandbox> value) async {
    sandboxes = value;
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
  }

  @override
  Future<List<ChatMessage>> loadConversationMessages(
    String sandboxId,
    String conversationId,
  ) async {
    return conversationMessages[_conversationKey(sandboxId, conversationId)] ??
        const [];
  }

  @override
  Future<void> saveConversationMessages(
    String sandboxId,
    String conversationId,
    List<ChatMessage> value,
  ) async {
    conversationMessages[_conversationKey(sandboxId, conversationId)] = value;
    if (sandboxId == Sandbox.defaultSandboxId &&
        conversationId == Conversation.defaultConversationId) {
      messages = value;
    }
  }

  @override
  Future<void> deleteConversationMessages(
    String sandboxId,
    String conversationId,
  ) async {
    conversationMessages.remove(_conversationKey(sandboxId, conversationId));
    if (sandboxId == Sandbox.defaultSandboxId &&
        conversationId == Conversation.defaultConversationId) {
      messages = const [];
    }
  }

  @override
  Future<PendingGeneration?> loadPendingGeneration() async => pendingGeneration;

  @override
  Future<void> savePendingGeneration(PendingGeneration? value) async {
    pendingGeneration = value;
  }

  @override
  Future<ProviderConfig?> loadProviderConfig() async => config;

  @override
  Future<void> saveProviderConfig(ProviderConfig value) async {
    config = value;
  }

  @override
  Future<UserProfile?> loadUserProfile() async => userProfile;

  @override
  Future<void> saveUserProfile(UserProfile value) async {
    userProfile = value;
  }

  @override
  Future<WorldBible> loadWorldBible() async => world;

  @override
  Future<void> saveWorldBible(WorldBible value) async {
    world = value;
  }

  @override
  Future<List<CharacterCard>> loadCharacters() async => characters;

  @override
  Future<void> saveCharacters(List<CharacterCard> value) async {
    characters = value;
  }

  @override
  Future<List<ChatMessage>> loadMessages() async => messages;

  @override
  Future<void> saveMessages(List<ChatMessage> value) async {
    messages = value;
  }

  @override
  Future<List<MemoryItem>> loadMemories() async => memories;

  @override
  Future<void> saveMemories(List<MemoryItem> value) async {
    memories = value;
  }
}
