enum ChatRole {
  system,
  user,
  assistant;

  String get wireName => name;

  static ChatRole fromWireName(String value) {
    return ChatRole.values.firstWhere(
      (role) => role.wireName == value,
      orElse: () => ChatRole.user,
    );
  }
}

enum MemoryTarget {
  world,
  character,
  user,
  plot;

  String get label => switch (this) {
    MemoryTarget.world => '世界观',
    MemoryTarget.character => '角色',
    MemoryTarget.user => '用户偏好',
    MemoryTarget.plot => '情节',
  };
}

enum MemoryStatus {
  pending,
  approved,
  rejected;

  String get label => switch (this) {
    MemoryStatus.pending => '待确认',
    MemoryStatus.approved => '已确认',
    MemoryStatus.rejected => '已拒绝',
  };
}

enum CharacterVisibility {
  public,
  limited,
  private;

  String get label => switch (this) {
    CharacterVisibility.public => '公开',
    CharacterVisibility.limited => '有限可见',
    CharacterVisibility.private => '私密',
  };
}

enum AppThemeMode {
  system,
  light,
  dark;

  String get label => switch (this) {
    AppThemeMode.system => '跟随系统',
    AppThemeMode.light => '浅色',
    AppThemeMode.dark => '深色',
  };
}

class AppSettings {
  const AppSettings({
    this.themeMode = AppThemeMode.system,
    this.activeSandboxId,
  });

  final AppThemeMode themeMode;
  final String? activeSandboxId;

  AppSettings copyWith({AppThemeMode? themeMode, String? activeSandboxId}) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      activeSandboxId: activeSandboxId ?? this.activeSandboxId,
    );
  }

  Map<String, dynamic> toJson() {
    return {'themeMode': themeMode.name, 'activeSandboxId': activeSandboxId};
  }

  static AppSettings fromJson(Map<dynamic, dynamic> json) {
    return AppSettings(
      themeMode: AppThemeMode.values.firstWhere(
        (mode) => mode.name == json['themeMode'],
        orElse: () => AppThemeMode.system,
      ),
      activeSandboxId: json['activeSandboxId'] as String?,
    );
  }
}

class PendingGeneration {
  const PendingGeneration({
    required this.sandboxId,
    required this.conversationId,
    required this.userMessageId,
    this.userContent = '',
    this.imagePaths = const [],
    this.createdAt,
  });

  final String sandboxId;
  final String conversationId;
  final String userMessageId;
  final String userContent;
  final List<String> imagePaths;
  final DateTime? createdAt;

  Map<String, dynamic> toJson() {
    return {
      'sandboxId': sandboxId,
      'conversationId': conversationId,
      'userMessageId': userMessageId,
      'userContent': userContent,
      'imagePaths': imagePaths,
      'createdAt': (createdAt ?? DateTime.now()).toIso8601String(),
    };
  }

  static PendingGeneration fromJson(Map<dynamic, dynamic> json) {
    return PendingGeneration(
      sandboxId: json['sandboxId'] as String? ?? '',
      conversationId: json['conversationId'] as String? ?? '',
      userMessageId: json['userMessageId'] as String? ?? '',
      userContent: json['userContent'] as String? ?? '',
      imagePaths: (json['imagePaths'] as List<dynamic>? ?? const [])
          .cast<String>(),
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
    );
  }
}

class UserProfile {
  const UserProfile({
    this.name = '我',
    this.persona = '',
    this.status = '',
    this.assets = '',
    this.background = '',
    this.avatarPath = '',
  });

  final String name;
  final String persona;
  final String status;
  final String assets;
  final String background;
  final String avatarPath;

  UserProfile copyWith({
    String? name,
    String? persona,
    String? status,
    String? assets,
    String? background,
    String? avatarPath,
  }) {
    return UserProfile(
      name: name ?? this.name,
      persona: persona ?? this.persona,
      status: status ?? this.status,
      assets: assets ?? this.assets,
      background: background ?? this.background,
      avatarPath: avatarPath ?? this.avatarPath,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'persona': persona,
      'status': status,
      'assets': assets,
      'background': background,
      'avatarPath': avatarPath,
    };
  }

  static UserProfile fromJson(Map<dynamic, dynamic> json) {
    return UserProfile(
      name: json['name'] as String? ?? '我',
      persona: json['persona'] as String? ?? '',
      status: json['status'] as String? ?? '',
      assets: json['assets'] as String? ?? '',
      background: json['background'] as String? ?? '',
      avatarPath: json['avatarPath'] as String? ?? '',
    );
  }
}

class ChatMessage {
  const ChatMessage({
    required this.role,
    required this.content,
    this.id,
    this.createdAt,
    this.speakerId,
    this.visibleToCharacterIds = const [],
    this.imagePaths = const [],
    this.promptTokens,
    this.completionTokens,
    this.totalTokens,
  });

  final String? id;
  final ChatRole role;
  final String content;
  final DateTime? createdAt;
  final String? speakerId;
  final List<String> visibleToCharacterIds;
  final List<String> imagePaths;
  final int? promptTokens;
  final int? completionTokens;
  final int? totalTokens;

  ChatMessage copyWith({
    String? id,
    ChatRole? role,
    String? content,
    DateTime? createdAt,
    String? speakerId,
    List<String>? visibleToCharacterIds,
    List<String>? imagePaths,
    int? promptTokens,
    int? completionTokens,
    int? totalTokens,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      role: role ?? this.role,
      content: content ?? this.content,
      createdAt: createdAt ?? this.createdAt,
      speakerId: speakerId ?? this.speakerId,
      visibleToCharacterIds:
          visibleToCharacterIds ?? this.visibleToCharacterIds,
      imagePaths: imagePaths ?? this.imagePaths,
      promptTokens: promptTokens ?? this.promptTokens,
      completionTokens: completionTokens ?? this.completionTokens,
      totalTokens: totalTokens ?? this.totalTokens,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'role': role.wireName,
      'content': content,
      'createdAt': (createdAt ?? DateTime.now()).toIso8601String(),
      'speakerId': speakerId,
      'visibleToCharacterIds': visibleToCharacterIds,
      'imagePaths': imagePaths,
      'promptTokens': promptTokens,
      'completionTokens': completionTokens,
      'totalTokens': totalTokens,
    };
  }

  static ChatMessage fromJson(Map<dynamic, dynamic> json) {
    return ChatMessage(
      id: json['id'] as String?,
      role: ChatRole.fromWireName(json['role'] as String? ?? 'user'),
      content: json['content'] as String? ?? '',
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      speakerId: json['speakerId'] as String?,
      visibleToCharacterIds:
          (json['visibleToCharacterIds'] as List<dynamic>? ?? const [])
              .cast<String>(),
      imagePaths: (json['imagePaths'] as List<dynamic>? ?? const [])
          .cast<String>(),
      promptTokens: json['promptTokens'] as int?,
      completionTokens: json['completionTokens'] as int?,
      totalTokens: json['totalTokens'] as int?,
    );
  }
}

class WorldStateLedger {
  const WorldStateLedger({this.facts = const []});

  final List<String> facts;

  bool get hasData => facts.isNotEmpty;

  WorldStateLedger copyWith({List<String>? facts}) {
    return WorldStateLedger(facts: facts ?? this.facts);
  }

  WorldStateLedger merge(WorldStateLedger incoming) {
    return WorldStateLedger(facts: _mergeStringLists(facts, incoming.facts));
  }

  List<String> toPromptLines() => facts;

  Map<String, dynamic> toJson() {
    return {'facts': facts};
  }

  static WorldStateLedger fromJson(Object? value) {
    if (value is String && value.trim().isNotEmpty) {
      return WorldStateLedger(facts: [value.trim()]);
    }
    if (value is List) {
      return WorldStateLedger(facts: _readLedgerList(value));
    }
    if (value is! Map) {
      return const WorldStateLedger();
    }
    final facts = <String>[
      ..._readLedgerList(value['facts']),
      ..._readLedgerList(value['worldFacts']),
      ..._readLedgerList(value['assets']),
      ..._readLedgerList(value['forces']),
      ..._readLedgerList(value['casualties']),
      ..._readLedgerList(value['tasks']),
      ..._readLedgerList(value['factions']),
      ..._readLedgerList(value['enemies']),
      ..._readLedgerList(value['locations']),
      ..._readLedgerList(value['companies']),
      ..._readLedgerList(value['entities']),
      ..._readLedgerList(value['notes']),
    ];
    return WorldStateLedger(facts: _mergeStringLists(const [], facts));
  }

  static List<String> _readLedgerList(Object? value) {
    if (value is String && value.trim().isNotEmpty) {
      return [value.trim()];
    }
    if (value is! List) {
      return const [];
    }
    return [
      for (final item in value)
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
  }

  static List<String> _mergeStringLists(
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
}

class WorldBible {
  const WorldBible({
    required this.title,
    required this.summary,
    this.rules = const [],
    this.currentScene = '',
    this.narrativeBackground = '',
    this.stateLedger = const WorldStateLedger(),
  });

  final String title;
  final String summary;
  final List<String> rules;
  final String currentScene;
  final String narrativeBackground;
  final WorldStateLedger stateLedger;

  WorldBible copyWith({
    String? title,
    String? summary,
    List<String>? rules,
    String? currentScene,
    String? narrativeBackground,
    WorldStateLedger? stateLedger,
  }) {
    return WorldBible(
      title: title ?? this.title,
      summary: summary ?? this.summary,
      rules: rules ?? this.rules,
      currentScene: currentScene ?? this.currentScene,
      narrativeBackground: narrativeBackground ?? this.narrativeBackground,
      stateLedger: stateLedger ?? this.stateLedger,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'title': title,
      'summary': summary,
      'rules': rules,
      'currentScene': currentScene,
      'narrativeBackground': narrativeBackground,
      'stateLedger': stateLedger.toJson(),
    };
  }

  static WorldBible fromJson(Map<dynamic, dynamic> json) {
    return WorldBible(
      title: json['title'] as String? ?? '未命名世界',
      summary: json['summary'] as String? ?? '',
      rules: (json['rules'] as List<dynamic>? ?? const []).cast<String>(),
      currentScene: json['currentScene'] as String? ?? '',
      narrativeBackground: json['narrativeBackground'] as String? ?? '',
      stateLedger: WorldStateLedger.fromJson(json['stateLedger']),
    );
  }
}

class CharacterCard {
  const CharacterCard({
    required this.id,
    required this.name,
    required this.role,
    required this.voice,
    required this.goal,
    required this.status,
    this.avatarPath = '',
    this.visibility = CharacterVisibility.limited,
    this.visibleMemoryIds = const [],
  });

  final String id;
  final String name;
  final String role;
  final String voice;
  final String goal;
  final String status;
  final String avatarPath;
  final CharacterVisibility visibility;
  final List<String> visibleMemoryIds;

  CharacterCard copyWith({
    String? id,
    String? name,
    String? role,
    String? voice,
    String? goal,
    String? status,
    String? avatarPath,
    CharacterVisibility? visibility,
    List<String>? visibleMemoryIds,
  }) {
    return CharacterCard(
      id: id ?? this.id,
      name: name ?? this.name,
      role: role ?? this.role,
      voice: voice ?? this.voice,
      goal: goal ?? this.goal,
      status: status ?? this.status,
      avatarPath: avatarPath ?? this.avatarPath,
      visibility: visibility ?? this.visibility,
      visibleMemoryIds: visibleMemoryIds ?? this.visibleMemoryIds,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'role': role,
      'voice': voice,
      'goal': goal,
      'status': status,
      'avatarPath': avatarPath,
      'visibility': visibility.name,
      'visibleMemoryIds': visibleMemoryIds,
    };
  }

  static CharacterCard fromJson(Map<dynamic, dynamic> json) {
    return CharacterCard(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      role: json['role'] as String? ?? '',
      voice: json['voice'] as String? ?? '',
      goal: json['goal'] as String? ?? '',
      status: json['status'] as String? ?? '',
      avatarPath: json['avatarPath'] as String? ?? '',
      visibility: CharacterVisibility.values.firstWhere(
        (visibility) => visibility.name == json['visibility'],
        orElse: () => CharacterVisibility.limited,
      ),
      visibleMemoryIds: (json['visibleMemoryIds'] as List<dynamic>? ?? const [])
          .cast<String>(),
    );
  }
}

class MemoryItem {
  const MemoryItem({
    required this.id,
    required this.text,
    required this.target,
    required this.status,
    this.targetId,
    this.confidence = 1,
    this.createdAt,
  });

  final String id;
  final String text;
  final MemoryTarget target;
  final MemoryStatus status;
  final String? targetId;
  final double confidence;
  final DateTime? createdAt;

  MemoryItem copyWith({
    String? id,
    String? text,
    MemoryTarget? target,
    MemoryStatus? status,
    String? targetId,
    double? confidence,
    DateTime? createdAt,
  }) {
    return MemoryItem(
      id: id ?? this.id,
      text: text ?? this.text,
      target: target ?? this.target,
      status: status ?? this.status,
      targetId: targetId ?? this.targetId,
      confidence: confidence ?? this.confidence,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'text': text,
      'target': target.name,
      'status': status.name,
      'targetId': targetId,
      'confidence': confidence,
      'createdAt': (createdAt ?? DateTime.now()).toIso8601String(),
    };
  }

  static MemoryItem fromJson(Map<dynamic, dynamic> json) {
    return MemoryItem(
      id: json['id'] as String? ?? '',
      text: json['text'] as String? ?? '',
      target: MemoryTarget.values.firstWhere(
        (target) => target.name == json['target'],
        orElse: () => MemoryTarget.world,
      ),
      status: MemoryStatus.values.firstWhere(
        (status) => status.name == json['status'],
        orElse: () => MemoryStatus.pending,
      ),
      targetId: json['targetId'] as String?,
      confidence: (json['confidence'] as num?)?.toDouble() ?? 1,
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}

class PromptPack {
  const PromptPack({required this.systemPrompt, required this.messages});

  final String systemPrompt;
  final List<ChatMessage> messages;
}

class ProviderConfig {
  const ProviderConfig({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    this.supportsVision = true,
    this.temperature = 0.8,
    this.topP = 1,
    this.maxTokens = 1200,
    this.stream = true,
    this.contextMessageLimit = 6,
    this.summaryModel = 'gpt-5.4-mini',
    this.summaryThresholdTokens = 200000,
  });

  static const defaultBaseUrl = 'https://api.aisz.mom/v1/chat/completions';
  static const defaultModel = 'gpt-5.5';
  static const openAiBaseUrl = defaultBaseUrl;
  static const openAiModel = defaultModel;
  static const deepseekBaseUrl = 'https://api.deepseek.com/v1';
  static const deepseekModel = 'deepseek-chat';

  final String baseUrl;
  final String apiKey;
  final String model;
  final bool supportsVision;
  final double temperature;
  final double topP;
  final int maxTokens;
  final bool stream;
  final int contextMessageLimit;
  final String summaryModel;
  final int summaryThresholdTokens;

  bool get hasApiKey => apiKey.trim().isNotEmpty;

  ProviderConfig copyWith({
    String? baseUrl,
    String? apiKey,
    String? model,
    bool? supportsVision,
    double? temperature,
    double? topP,
    int? maxTokens,
    bool? stream,
    int? contextMessageLimit,
    String? summaryModel,
    int? summaryThresholdTokens,
  }) {
    return ProviderConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      supportsVision: supportsVision ?? this.supportsVision,
      temperature: temperature ?? this.temperature,
      topP: topP ?? this.topP,
      maxTokens: maxTokens ?? this.maxTokens,
      stream: stream ?? this.stream,
      contextMessageLimit: contextMessageLimit ?? this.contextMessageLimit,
      summaryModel: summaryModel ?? this.summaryModel,
      summaryThresholdTokens:
          summaryThresholdTokens ?? this.summaryThresholdTokens,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'baseUrl': baseUrl,
      'apiKey': apiKey,
      'model': model,
      'supportsVision': supportsVision,
      'temperature': temperature,
      'topP': topP,
      'maxTokens': maxTokens,
      'stream': stream,
      'contextMessageLimit': contextMessageLimit,
      'summaryModel': summaryModel,
      'summaryThresholdTokens': summaryThresholdTokens,
    };
  }

  static ProviderConfig fromJson(Map<dynamic, dynamic> json) {
    return ProviderConfig(
      baseUrl: json['baseUrl'] as String? ?? defaultBaseUrl,
      apiKey: json['apiKey'] as String? ?? '',
      model: json['model'] as String? ?? defaultModel,
      supportsVision: json['supportsVision'] as bool? ?? true,
      temperature: (json['temperature'] as num?)?.toDouble() ?? 0.8,
      topP: (json['topP'] as num?)?.toDouble() ?? 1,
      maxTokens: json['maxTokens'] as int? ?? 1200,
      stream: json['stream'] as bool? ?? true,
      contextMessageLimit: json['contextMessageLimit'] as int? ?? 6,
      summaryModel: json['summaryModel'] as String? ?? 'gpt-5.4-mini',
      summaryThresholdTokens: json['summaryThresholdTokens'] as int? ?? 200000,
    );
  }
}

class Conversation {
  static const defaultConversationId = 'default-conversation';

  const Conversation({
    required this.id,
    required this.name,
    this.summary = '',
    this.messages = const [],
    this.createdAt,
    this.updatedAt,
    this.compressedAt,
  });

  final String id;
  final String name;
  final String summary;
  final List<ChatMessage> messages;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? compressedAt;

  Conversation copyWith({
    String? id,
    String? name,
    String? summary,
    List<ChatMessage>? messages,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? compressedAt,
  }) {
    return Conversation(
      id: id ?? this.id,
      name: name ?? this.name,
      summary: summary ?? this.summary,
      messages: messages ?? this.messages,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      compressedAt: compressedAt ?? this.compressedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'summary': summary,
      'messages': messages.map((message) => message.toJson()).toList(),
      'createdAt': (createdAt ?? DateTime.now()).toIso8601String(),
      'updatedAt': (updatedAt ?? DateTime.now()).toIso8601String(),
      'compressedAt': compressedAt?.toIso8601String(),
    };
  }

  static Conversation fromJson(Map<dynamic, dynamic> json) {
    return Conversation(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '未命名对话',
      summary: json['summary'] as String? ?? '',
      messages: (json['messages'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map(ChatMessage.fromJson)
          .toList(),
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
      compressedAt: DateTime.tryParse(json['compressedAt'] as String? ?? ''),
    );
  }
}

class Sandbox {
  static const defaultSandboxId = 'default-sandbox';

  const Sandbox({
    required this.id,
    required this.name,
    required this.providerConfig,
    required this.userProfile,
    required this.world,
    required this.characters,
    required this.memories,
    required this.conversations,
    this.activeConversationId,
    this.activeCharacterId,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final ProviderConfig providerConfig;
  final UserProfile userProfile;
  final WorldBible world;
  final List<CharacterCard> characters;
  final List<MemoryItem> memories;
  final List<Conversation> conversations;
  final String? activeConversationId;
  final String? activeCharacterId;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  Sandbox copyWith({
    String? id,
    String? name,
    ProviderConfig? providerConfig,
    UserProfile? userProfile,
    WorldBible? world,
    List<CharacterCard>? characters,
    List<MemoryItem>? memories,
    List<Conversation>? conversations,
    String? activeConversationId,
    String? activeCharacterId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Sandbox(
      id: id ?? this.id,
      name: name ?? this.name,
      providerConfig: providerConfig ?? this.providerConfig,
      userProfile: userProfile ?? this.userProfile,
      world: world ?? this.world,
      characters: characters ?? this.characters,
      memories: memories ?? this.memories,
      conversations: conversations ?? this.conversations,
      activeConversationId: activeConversationId ?? this.activeConversationId,
      activeCharacterId: activeCharacterId ?? this.activeCharacterId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'providerConfig': providerConfig.toJson(),
      'userProfile': userProfile.toJson(),
      'world': world.toJson(),
      'characters': characters.map((item) => item.toJson()).toList(),
      'memories': memories.map((item) => item.toJson()).toList(),
      'conversations': conversations.map((item) => item.toJson()).toList(),
      'activeConversationId': activeConversationId,
      'activeCharacterId': activeCharacterId,
      'createdAt': (createdAt ?? DateTime.now()).toIso8601String(),
      'updatedAt': (updatedAt ?? DateTime.now()).toIso8601String(),
    };
  }

  static Sandbox fromJson(Map<dynamic, dynamic> json) {
    return Sandbox(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '默认沙盒',
      providerConfig: json['providerConfig'] is Map
          ? ProviderConfig.fromJson(
              json['providerConfig'] as Map<dynamic, dynamic>,
            )
          : const ProviderConfig(
              baseUrl: ProviderConfig.defaultBaseUrl,
              apiKey: '',
              model: ProviderConfig.defaultModel,
            ),
      userProfile: json['userProfile'] is Map
          ? UserProfile.fromJson(json['userProfile'] as Map<dynamic, dynamic>)
          : const UserProfile(),
      world: json['world'] is Map
          ? WorldBible.fromJson(json['world'] as Map<dynamic, dynamic>)
          : const WorldBible(title: '未命名世界', summary: ''),
      characters: (json['characters'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map(CharacterCard.fromJson)
          .toList(),
      memories: (json['memories'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map(MemoryItem.fromJson)
          .toList(),
      conversations: (json['conversations'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map(Conversation.fromJson)
          .toList(),
      activeConversationId: json['activeConversationId'] as String?,
      activeCharacterId: json['activeCharacterId'] as String?,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
    );
  }
}

class ChatUsage {
  const ChatUsage({
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.totalTokens = 0,
    this.estimated = false,
  });

  final int promptTokens;
  final int completionTokens;
  final int totalTokens;
  final bool estimated;

  Map<String, dynamic> toJson() {
    return {
      'promptTokens': promptTokens,
      'completionTokens': completionTokens,
      'totalTokens': totalTokens,
      'estimated': estimated,
    };
  }

  static ChatUsage fromJson(Map<dynamic, dynamic> json) {
    return ChatUsage(
      promptTokens: json['promptTokens'] as int? ?? 0,
      completionTokens: json['completionTokens'] as int? ?? 0,
      totalTokens: json['totalTokens'] as int? ?? 0,
      estimated: json['estimated'] as bool? ?? false,
    );
  }
}

class ChatCompletionResult {
  const ChatCompletionResult({required this.content, this.usage});

  final String content;
  final ChatUsage? usage;
}

class ChatStreamEvent {
  const ChatStreamEvent({this.delta = '', this.usage, this.isDone = false});

  final String delta;
  final ChatUsage? usage;
  final bool isDone;
}
