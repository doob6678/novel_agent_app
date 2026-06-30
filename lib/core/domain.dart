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

enum MessageVisibilityScope {
  legacy,
  publicScene,
  directed,
  private,
  narrator;

  String get label => switch (this) {
    MessageVisibilityScope.legacy => '兼容',
    MessageVisibilityScope.publicScene => '场景公开',
    MessageVisibilityScope.directed => '定向',
    MessageVisibilityScope.private => '私密',
    MessageVisibilityScope.narrator => '旁白',
  };

  static MessageVisibilityScope fromWireName(String value) {
    return MessageVisibilityScope.values.firstWhere(
      (scope) => scope.name == value,
      orElse: () => MessageVisibilityScope.legacy,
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

enum MemoryLayer {
  working,
  episodic,
  semantic,
  pinned;

  String get label => switch (this) {
    MemoryLayer.working => '工作记忆',
    MemoryLayer.episodic => '情节记忆',
    MemoryLayer.semantic => '语义记忆',
    MemoryLayer.pinned => '置顶记忆',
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
    this.targetCharacterId,
    this.userContent = '',
    this.imagePaths = const [],
    this.createdAt,
  });

  final String sandboxId;
  final String conversationId;
  final String userMessageId;
  final String? targetCharacterId;
  final String userContent;
  final List<String> imagePaths;
  final DateTime? createdAt;

  Map<String, dynamic> toJson() {
    return {
      'sandboxId': sandboxId,
      'conversationId': conversationId,
      'userMessageId': userMessageId,
      'targetCharacterId': targetCharacterId,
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
      targetCharacterId: json['targetCharacterId'] as String?,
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
    this.sceneId,
    this.audienceCharacterIds = const [],
    this.visibilityScope = MessageVisibilityScope.legacy,
    this.imagePaths = const [],
    this.reasoningContent = '',
    this.reasoningCollapsed = true,
    this.reasoningDurationMs,
    this.promptTokens,
    this.completionTokens,
    this.totalTokens,
    this.usageEstimated = false,
  });

  final String? id;
  final ChatRole role;
  final String content;
  final DateTime? createdAt;
  final String? speakerId;
  final List<String> visibleToCharacterIds;
  final String? sceneId;
  final List<String> audienceCharacterIds;
  final MessageVisibilityScope visibilityScope;
  final List<String> imagePaths;
  final String reasoningContent;
  final bool reasoningCollapsed;
  final int? reasoningDurationMs;
  final int? promptTokens;
  final int? completionTokens;
  final int? totalTokens;
  final bool usageEstimated;

  ChatMessage copyWith({
    String? id,
    ChatRole? role,
    String? content,
    DateTime? createdAt,
    String? speakerId,
    List<String>? visibleToCharacterIds,
    String? sceneId,
    List<String>? audienceCharacterIds,
    MessageVisibilityScope? visibilityScope,
    List<String>? imagePaths,
    String? reasoningContent,
    bool? reasoningCollapsed,
    int? reasoningDurationMs,
    int? promptTokens,
    int? completionTokens,
    int? totalTokens,
    bool? usageEstimated,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      role: role ?? this.role,
      content: content ?? this.content,
      createdAt: createdAt ?? this.createdAt,
      speakerId: speakerId ?? this.speakerId,
      visibleToCharacterIds:
          visibleToCharacterIds ?? this.visibleToCharacterIds,
      sceneId: sceneId ?? this.sceneId,
      audienceCharacterIds: audienceCharacterIds ?? this.audienceCharacterIds,
      visibilityScope: visibilityScope ?? this.visibilityScope,
      imagePaths: imagePaths ?? this.imagePaths,
      reasoningContent: reasoningContent ?? this.reasoningContent,
      reasoningCollapsed: reasoningCollapsed ?? this.reasoningCollapsed,
      reasoningDurationMs: reasoningDurationMs ?? this.reasoningDurationMs,
      promptTokens: promptTokens ?? this.promptTokens,
      completionTokens: completionTokens ?? this.completionTokens,
      totalTokens: totalTokens ?? this.totalTokens,
      usageEstimated: usageEstimated ?? this.usageEstimated,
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
      'sceneId': sceneId,
      'audienceCharacterIds': audienceCharacterIds,
      'visibilityScope': visibilityScope.name,
      'imagePaths': imagePaths,
      'reasoningContent': reasoningContent,
      'reasoningCollapsed': reasoningCollapsed,
      'reasoningDurationMs': reasoningDurationMs,
      'promptTokens': promptTokens,
      'completionTokens': completionTokens,
      'totalTokens': totalTokens,
      'usageEstimated': usageEstimated,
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
      sceneId: json['sceneId'] as String?,
      audienceCharacterIds:
          (json['audienceCharacterIds'] as List<dynamic>? ?? const [])
              .cast<String>(),
      visibilityScope: MessageVisibilityScope.fromWireName(
        json['visibilityScope'] as String? ?? 'legacy',
      ),
      imagePaths: (json['imagePaths'] as List<dynamic>? ?? const [])
          .cast<String>(),
      reasoningContent: json['reasoningContent'] as String? ?? '',
      reasoningCollapsed: json['reasoningCollapsed'] as bool? ?? true,
      reasoningDurationMs: json['reasoningDurationMs'] as int?,
      promptTokens: json['promptTokens'] as int?,
      completionTokens: json['completionTokens'] as int?,
      totalTokens: json['totalTokens'] as int?,
      usageEstimated: json.containsKey('usageEstimated')
          ? json['usageEstimated'] as bool? ?? true
          : json['totalTokens'] != null,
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
    this.displayTitle = '',
    this.rules = const [],
    this.currentScene = '',
    this.narrativeBackground = '',
    this.stateLedger = const WorldStateLedger(),
  });

  final String title;
  final String summary;
  final String displayTitle;
  final List<String> rules;
  final String currentScene;
  final String narrativeBackground;
  final WorldStateLedger stateLedger;

  String get compactTitle {
    final source = displayTitle.trim().isNotEmpty
        ? displayTitle.trim()
        : title.trim();
    if (source.length <= 12) {
      return source;
    }
    return '${source.substring(0, 12)}...';
  }

  WorldBible copyWith({
    String? title,
    String? summary,
    String? displayTitle,
    List<String>? rules,
    String? currentScene,
    String? narrativeBackground,
    WorldStateLedger? stateLedger,
  }) {
    return WorldBible(
      title: title ?? this.title,
      summary: summary ?? this.summary,
      displayTitle: displayTitle ?? this.displayTitle,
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
      'displayTitle': displayTitle,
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
      displayTitle:
          json['displayTitle'] as String? ??
          json['shortTitle'] as String? ??
          '',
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
    this.gender = '',
    required this.role,
    required this.voice,
    required this.goal,
    required this.status,
    this.aliases = const [],
    this.avatarPath = '',
    this.visibility = CharacterVisibility.limited,
    this.visibleMemoryIds = const [],
    this.canChat = true,
    this.chatLockedReason = '',
    this.archivedAt,
  });

  final String id;
  final String name;
  final String gender;
  final String role;
  final String voice;
  final String goal;
  final String status;
  final List<String> aliases;
  final String avatarPath;
  final CharacterVisibility visibility;
  final List<String> visibleMemoryIds;
  final bool canChat;
  final String chatLockedReason;
  final DateTime? archivedAt;

  bool get isArchived => archivedAt != null;

  CharacterCard copyWith({
    String? id,
    String? name,
    String? gender,
    String? role,
    String? voice,
    String? goal,
    String? status,
    List<String>? aliases,
    String? avatarPath,
    CharacterVisibility? visibility,
    List<String>? visibleMemoryIds,
    bool? canChat,
    String? chatLockedReason,
    DateTime? archivedAt,
    bool clearArchivedAt = false,
  }) {
    return CharacterCard(
      id: id ?? this.id,
      name: name ?? this.name,
      gender: gender ?? this.gender,
      role: role ?? this.role,
      voice: voice ?? this.voice,
      goal: goal ?? this.goal,
      status: status ?? this.status,
      aliases: aliases ?? this.aliases,
      avatarPath: avatarPath ?? this.avatarPath,
      visibility: visibility ?? this.visibility,
      visibleMemoryIds: visibleMemoryIds ?? this.visibleMemoryIds,
      canChat: canChat ?? this.canChat,
      chatLockedReason: chatLockedReason ?? this.chatLockedReason,
      archivedAt: clearArchivedAt ? null : archivedAt ?? this.archivedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'gender': gender,
      'role': role,
      'voice': voice,
      'goal': goal,
      'status': status,
      'aliases': aliases,
      'avatarPath': avatarPath,
      'visibility': visibility.name,
      'visibleMemoryIds': visibleMemoryIds,
      'canChat': canChat,
      'chatLockedReason': chatLockedReason,
      'archivedAt': archivedAt?.toIso8601String(),
    };
  }

  static CharacterCard fromJson(Map<dynamic, dynamic> json) {
    return CharacterCard(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      gender: json['gender'] as String? ?? '',
      role: json['role'] as String? ?? '',
      voice: json['voice'] as String? ?? '',
      goal: json['goal'] as String? ?? '',
      status: json['status'] as String? ?? '',
      aliases: (json['aliases'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(),
      avatarPath: json['avatarPath'] as String? ?? '',
      visibility: CharacterVisibility.values.firstWhere(
        (visibility) => visibility.name == json['visibility'],
        orElse: () => CharacterVisibility.limited,
      ),
      visibleMemoryIds: (json['visibleMemoryIds'] as List<dynamic>? ?? const [])
          .cast<String>(),
      canChat: json['canChat'] as bool? ?? true,
      chatLockedReason: json['chatLockedReason'] as String? ?? '',
      archivedAt: DateTime.tryParse(json['archivedAt'] as String? ?? ''),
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
    this.kind = '',
    this.key = '',
    this.value = '',
    this.scope = '',
    this.sourceMessageIds = const [],
    this.version = 1,
    this.supersedes,
    this.conflictGroup,
    this.createdAt,
    this.layer = MemoryLayer.semantic,
    this.lastAccessedAt,
    this.accessCount = 0,
    this.decayScore = 1,
  });

  final String id;
  final String text;
  final MemoryTarget target;
  final MemoryStatus status;
  final String? targetId;
  final double confidence;
  final String kind;
  final String key;
  final String value;
  final String scope;
  final List<String> sourceMessageIds;
  final int version;
  final String? supersedes;
  final String? conflictGroup;
  final DateTime? createdAt;
  final MemoryLayer layer;
  final DateTime? lastAccessedAt;
  final int accessCount;
  final double decayScore;

  MemoryItem copyWith({
    String? id,
    String? text,
    MemoryTarget? target,
    MemoryStatus? status,
    String? targetId,
    double? confidence,
    String? kind,
    String? key,
    String? value,
    String? scope,
    List<String>? sourceMessageIds,
    int? version,
    String? supersedes,
    String? conflictGroup,
    DateTime? createdAt,
    MemoryLayer? layer,
    DateTime? lastAccessedAt,
    int? accessCount,
    double? decayScore,
  }) {
    return MemoryItem(
      id: id ?? this.id,
      text: text ?? this.text,
      target: target ?? this.target,
      status: status ?? this.status,
      targetId: targetId ?? this.targetId,
      confidence: confidence ?? this.confidence,
      kind: kind ?? this.kind,
      key: key ?? this.key,
      value: value ?? this.value,
      scope: scope ?? this.scope,
      sourceMessageIds: sourceMessageIds ?? this.sourceMessageIds,
      version: version ?? this.version,
      supersedes: supersedes ?? this.supersedes,
      conflictGroup: conflictGroup ?? this.conflictGroup,
      createdAt: createdAt ?? this.createdAt,
      layer: layer ?? this.layer,
      lastAccessedAt: lastAccessedAt ?? this.lastAccessedAt,
      accessCount: accessCount ?? this.accessCount,
      decayScore: decayScore ?? this.decayScore,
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
      'kind': kind,
      'key': key,
      'value': value,
      'scope': scope,
      'sourceMessageIds': sourceMessageIds,
      'version': version,
      'supersedes': supersedes,
      'conflictGroup': conflictGroup,
      'createdAt': (createdAt ?? DateTime.now()).toIso8601String(),
      'layer': layer.name,
      'lastAccessedAt': lastAccessedAt?.toIso8601String(),
      'accessCount': accessCount,
      'decayScore': decayScore,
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
      kind: json['kind'] as String? ?? '',
      key: json['key'] as String? ?? '',
      value: json['value'] as String? ?? '',
      scope: json['scope'] as String? ?? '',
      sourceMessageIds: (json['sourceMessageIds'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(),
      version: json['version'] as int? ?? 1,
      supersedes: json['supersedes'] as String?,
      conflictGroup: json['conflictGroup'] as String?,
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      layer: MemoryLayer.values.firstWhere(
        (layer) => layer.name == json['layer'],
        orElse: () => MemoryLayer.semantic,
      ),
      lastAccessedAt: DateTime.tryParse(
        json['lastAccessedAt'] as String? ?? '',
      ),
      accessCount: json['accessCount'] as int? ?? 0,
      decayScore: (json['decayScore'] as num?)?.toDouble() ?? 1,
    );
  }
}

class PromptPack {
  const PromptPack({required this.systemPrompt, required this.messages});

  final String systemPrompt;
  final List<ChatMessage> messages;
}

enum ProviderRequestMode {
  chatCompletions,
  responses;

  static ProviderRequestMode fromWireName(String value) {
    return ProviderRequestMode.values.firstWhere(
      (mode) => mode.name == value,
      orElse: () => ProviderRequestMode.chatCompletions,
    );
  }
}

class ProviderProfile {
  const ProviderProfile({
    required this.id,
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    this.supportsVision = true,
    this.requestMode = ProviderRequestMode.chatCompletions,
    this.summaryModel = 'gemini-3.5-flash',
    this.reasoningEnabled = false,
    this.reasoningEffort = 'high',
  });

  final String id;
  final String baseUrl;
  final String apiKey;
  final String model;
  final bool supportsVision;
  final ProviderRequestMode requestMode;
  final String summaryModel;
  final bool reasoningEnabled;
  final String reasoningEffort;

  ProviderProfile copyWith({
    String? id,
    String? baseUrl,
    String? apiKey,
    String? model,
    bool? supportsVision,
    ProviderRequestMode? requestMode,
    String? summaryModel,
    bool? reasoningEnabled,
    String? reasoningEffort,
  }) {
    return ProviderProfile(
      id: id ?? this.id,
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      supportsVision: supportsVision ?? this.supportsVision,
      requestMode: requestMode ?? this.requestMode,
      summaryModel: summaryModel ?? this.summaryModel,
      reasoningEnabled: reasoningEnabled ?? this.reasoningEnabled,
      reasoningEffort: reasoningEffort ?? this.reasoningEffort,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'baseUrl': baseUrl,
      'apiKey': apiKey,
      'model': model,
      'supportsVision': supportsVision,
      'requestMode': requestMode.name,
      'summaryModel': summaryModel,
      'reasoningEnabled': reasoningEnabled,
      'reasoningEffort': reasoningEffort,
    };
  }

  static ProviderProfile fromJson(Map<dynamic, dynamic> json) {
    return ProviderProfile(
      id: json['id'] as String? ?? 'openai',
      baseUrl: json['baseUrl'] as String? ?? ProviderConfig.defaultBaseUrl,
      apiKey: json['apiKey'] as String? ?? '',
      model: json['model'] as String? ?? ProviderConfig.defaultModel,
      supportsVision: json['supportsVision'] as bool? ?? true,
      requestMode: ProviderRequestMode.fromWireName(
        json['requestMode'] as String? ??
            ProviderRequestMode.chatCompletions.name,
      ),
      summaryModel: json['summaryModel'] as String? ?? 'gemini-3.5-flash',
      reasoningEnabled: json['reasoningEnabled'] as bool? ?? false,
      reasoningEffort: json['reasoningEffort'] as String? ?? 'high',
    );
  }
}

class ProviderConfig {
  const ProviderConfig({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    this.activeProviderId = 'openai',
    this.providerProfiles = const {},
    this.supportsVision = true,
    this.requestMode = ProviderRequestMode.chatCompletions,
    this.temperature = 0.8,
    this.topP = 1,
    this.maxTokens = 1200,
    this.stream = true,
    this.contextMessageLimit = 6,
    this.summaryModel = 'gemini-3.5-flash',
    this.summaryThresholdTokens = 200000,
    this.reasoningEnabled = false,
    this.reasoningEffort = 'high',
  });

  static const defaultBaseUrl = 'https://api.aisz.mom/v1/chat/completions';
  static const defaultModel = 'gpt-5.5-none-fast';
  static const openAiBaseUrl = String.fromEnvironment(
    'OPENAI_BASE_URL',
    defaultValue: defaultBaseUrl,
  );
  static const openAiModel = String.fromEnvironment(
    'OPENAI_MODEL',
    defaultValue: defaultModel,
  );
  static const openAiApiKey = String.fromEnvironment(
    'OPENAI_API_KEY',
    defaultValue: '',
  );
  static const grokBaseUrl = String.fromEnvironment(
    'GROK_BASE_URL',
    defaultValue: 'https://api.x.ai/v1',
  );
  static const grokModel = String.fromEnvironment(
    'GROK_MODEL',
    defaultValue: 'grok-3',
  );
  static const grokApiKey = String.fromEnvironment(
    'GROK_API_KEY',
    defaultValue: '',
  );
  static const geminiBaseUrl = String.fromEnvironment(
    'GEMINI_BASE_URL',
    defaultValue:
        'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
  );
  static const geminiModel = String.fromEnvironment(
    'GEMINI_MODEL',
    defaultValue: 'gemini-2.5-pro',
  );
  static const geminiApiKey = String.fromEnvironment(
    'GEMINI_API_KEY',
    defaultValue: '',
  );
  static const deepseekDirectBaseUrl = 'https://api.deepseek.com/v1';
  static const deepseekBaseUrl = String.fromEnvironment(
    'DEEPSEEK_BASE_URL',
    defaultValue: deepseekDirectBaseUrl,
  );
  static const deepseekModel = String.fromEnvironment(
    'DEEPSEEK_MODEL',
    defaultValue: 'deepseek-chat',
  );
  static const deepSeekUpperApiKey = String.fromEnvironment(
    'DEEPSEEK_API_KEY',
    defaultValue: '',
  );
  static const deepSeekApiKey = String.fromEnvironment(
    'DeepSeek_API_KEY',
    defaultValue: '',
  );
  static String get deepseekPresetApiKey =>
      deepSeekApiKey.isNotEmpty ? deepSeekApiKey : deepSeekUpperApiKey;

  final String baseUrl;
  final String apiKey;
  final String model;
  final String activeProviderId;
  final Map<String, ProviderProfile> providerProfiles;
  final bool supportsVision;
  final ProviderRequestMode requestMode;
  final double temperature;
  final double topP;
  final int maxTokens;
  final bool stream;
  final int contextMessageLimit;
  final String summaryModel;
  final int summaryThresholdTokens;
  final bool reasoningEnabled;
  final String reasoningEffort;

  bool get hasApiKey => profileFor(activeProviderId).apiKey.trim().isNotEmpty;

  ProviderProfile profileFor(String id) {
    final saved = providerProfiles[id];
    if (saved != null) {
      return saved;
    }
    if (id == activeProviderId) {
      return ProviderProfile(
        id: id,
        baseUrl: baseUrl,
        apiKey: apiKey,
        model: model,
        supportsVision: supportsVision,
        requestMode: requestMode,
        summaryModel: summaryModel,
        reasoningEnabled: reasoningEnabled,
        reasoningEffort: reasoningEffort,
      );
    }
    return defaultProviderProfile(id);
  }

  static ProviderProfile defaultProviderProfile(String id) {
    return switch (id) {
      'grok' => ProviderProfile(
        id: 'grok',
        baseUrl: grokBaseUrl,
        apiKey: grokApiKey,
        model: grokModel,
        supportsVision: false,
        requestMode: ProviderRequestMode.chatCompletions,
        summaryModel: openAiModel,
        reasoningEnabled: true,
        reasoningEffort: 'high',
      ),
      'gemini' => ProviderProfile(
        id: 'gemini',
        baseUrl: geminiBaseUrl,
        apiKey: geminiApiKey,
        model: geminiModel,
        supportsVision: true,
        requestMode: ProviderRequestMode.chatCompletions,
        summaryModel: openAiModel,
        reasoningEnabled: false,
        reasoningEffort: 'high',
      ),
      'deepseek' => ProviderProfile(
        id: 'deepseek',
        baseUrl: deepseekBaseUrl,
        apiKey: deepseekPresetApiKey,
        model: deepseekModel,
        supportsVision: false,
        requestMode: ProviderRequestMode.chatCompletions,
        summaryModel: deepseekModel,
        reasoningEnabled: true,
        reasoningEffort: 'high',
      ),
      _ => ProviderProfile(
        id: 'openai',
        baseUrl: openAiBaseUrl,
        apiKey: openAiApiKey,
        model: openAiModel,
        supportsVision: true,
        requestMode: ProviderRequestMode.chatCompletions,
        summaryModel: 'gemini-3.5-flash',
        reasoningEnabled: false,
        reasoningEffort: 'high',
      ),
    };
  }

  ProviderConfig withActiveProvider(String id) {
    final profile = profileFor(id);
    return copyWith(
      activeProviderId: id,
      baseUrl: profile.baseUrl,
      apiKey: profile.apiKey,
      model: profile.model,
      supportsVision: profile.supportsVision,
      requestMode: profile.requestMode,
      summaryModel: profile.summaryModel,
      reasoningEnabled: profile.reasoningEnabled,
      reasoningEffort: profile.reasoningEffort,
    );
  }

  ProviderConfig updateActiveProvider({
    String? baseUrl,
    String? apiKey,
    String? model,
    bool? supportsVision,
    ProviderRequestMode? requestMode,
    String? summaryModel,
    bool? reasoningEnabled,
    String? reasoningEffort,
  }) {
    final nextProfile = profileFor(activeProviderId).copyWith(
      baseUrl: baseUrl,
      apiKey: apiKey,
      model: model,
      supportsVision: supportsVision,
      requestMode: requestMode,
      summaryModel: summaryModel,
      reasoningEnabled: reasoningEnabled,
      reasoningEffort: reasoningEffort,
    );
    final nextProfiles = Map<String, ProviderProfile>.from(providerProfiles)
      ..[activeProviderId] = nextProfile;
    return copyWith(
      providerProfiles: nextProfiles,
      baseUrl: nextProfile.baseUrl,
      apiKey: nextProfile.apiKey,
      model: nextProfile.model,
      supportsVision: nextProfile.supportsVision,
      requestMode: nextProfile.requestMode,
      summaryModel: nextProfile.summaryModel,
      reasoningEnabled: nextProfile.reasoningEnabled,
      reasoningEffort: nextProfile.reasoningEffort,
    );
  }

  ProviderConfig copyWith({
    String? baseUrl,
    String? apiKey,
    String? model,
    String? activeProviderId,
    Map<String, ProviderProfile>? providerProfiles,
    bool? supportsVision,
    ProviderRequestMode? requestMode,
    double? temperature,
    double? topP,
    int? maxTokens,
    bool? stream,
    int? contextMessageLimit,
    String? summaryModel,
    int? summaryThresholdTokens,
    bool? reasoningEnabled,
    String? reasoningEffort,
  }) {
    return ProviderConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      activeProviderId: activeProviderId ?? this.activeProviderId,
      providerProfiles: providerProfiles ?? this.providerProfiles,
      supportsVision: supportsVision ?? this.supportsVision,
      requestMode: requestMode ?? this.requestMode,
      temperature: temperature ?? this.temperature,
      topP: topP ?? this.topP,
      maxTokens: maxTokens ?? this.maxTokens,
      stream: stream ?? this.stream,
      contextMessageLimit: contextMessageLimit ?? this.contextMessageLimit,
      summaryModel: summaryModel ?? this.summaryModel,
      summaryThresholdTokens:
          summaryThresholdTokens ?? this.summaryThresholdTokens,
      reasoningEnabled: reasoningEnabled ?? this.reasoningEnabled,
      reasoningEffort: reasoningEffort ?? this.reasoningEffort,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'baseUrl': baseUrl,
      'apiKey': apiKey,
      'model': model,
      'activeProviderId': activeProviderId,
      'providerProfiles': providerProfiles.map(
        (key, value) => MapEntry(key, value.toJson()),
      ),
      'supportsVision': supportsVision,
      'requestMode': requestMode.name,
      'temperature': temperature,
      'topP': topP,
      'maxTokens': maxTokens,
      'stream': stream,
      'contextMessageLimit': contextMessageLimit,
      'summaryModel': summaryModel,
      'summaryThresholdTokens': summaryThresholdTokens,
      'reasoningEnabled': reasoningEnabled,
      'reasoningEffort': reasoningEffort,
    };
  }

  static ProviderConfig fromJson(Map<dynamic, dynamic> json) {
    final rawProfiles = json['providerProfiles'] as Map<dynamic, dynamic>?;
    final providerProfiles = <String, ProviderProfile>{};
    if (rawProfiles != null) {
      for (final entry in rawProfiles.entries) {
        if (entry.key is String && entry.value is Map) {
          providerProfiles[entry.key as String] = ProviderProfile.fromJson(
            entry.value as Map<dynamic, dynamic>,
          );
        }
      }
    }
    final activeProviderId = json['activeProviderId'] as String? ?? 'openai';
    final config = ProviderConfig(
      baseUrl: json['baseUrl'] as String? ?? defaultBaseUrl,
      apiKey: json['apiKey'] as String? ?? '',
      model: json['model'] as String? ?? defaultModel,
      activeProviderId: activeProviderId,
      providerProfiles: providerProfiles,
      supportsVision: json['supportsVision'] as bool? ?? true,
      requestMode: ProviderRequestMode.fromWireName(
        json['requestMode'] as String? ??
            ProviderRequestMode.chatCompletions.name,
      ),
      temperature: (json['temperature'] as num?)?.toDouble() ?? 0.8,
      topP: (json['topP'] as num?)?.toDouble() ?? 1,
      maxTokens: json['maxTokens'] as int? ?? 1200,
      stream: json['stream'] as bool? ?? true,
      contextMessageLimit: json['contextMessageLimit'] as int? ?? 6,
      summaryModel: json['summaryModel'] as String? ?? 'gemini-3.5-flash',
      summaryThresholdTokens: json['summaryThresholdTokens'] as int? ?? 200000,
      reasoningEnabled: json['reasoningEnabled'] as bool? ?? false,
      reasoningEffort: json['reasoningEffort'] as String? ?? 'high',
    );
    return config.withActiveProvider(activeProviderId);
  }
}

class NovelChapter {
  const NovelChapter({
    required this.id,
    required this.title,
    required this.content,
    this.sourceMessageIds = const [],
    this.revision = 1,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String title;
  final String content;
  final List<String> sourceMessageIds;
  final int revision;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  NovelChapter copyWith({
    String? id,
    String? title,
    String? content,
    List<String>? sourceMessageIds,
    int? revision,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return NovelChapter(
      id: id ?? this.id,
      title: title ?? this.title,
      content: content ?? this.content,
      sourceMessageIds: sourceMessageIds ?? this.sourceMessageIds,
      revision: revision ?? this.revision,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'content': content,
      'sourceMessageIds': sourceMessageIds,
      'revision': revision,
      'createdAt': (createdAt ?? DateTime.now()).toIso8601String(),
      'updatedAt': (updatedAt ?? DateTime.now()).toIso8601String(),
    };
  }

  static NovelChapter fromJson(Map<dynamic, dynamic> json) {
    return NovelChapter(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '未命名章节',
      content: json['content'] as String? ?? '',
      sourceMessageIds: (json['sourceMessageIds'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(),
      revision: json['revision'] as int? ?? 1,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
    );
  }
}

class CompressionSegment {
  const CompressionSegment({
    required this.id,
    required this.summary,
    this.sourceMessageIds = const [],
    this.beforeTokens = 0,
    this.afterTokens = 0,
    this.messageCount = 0,
    this.createdAt,
  });

  final String id;
  final String summary;
  final List<String> sourceMessageIds;
  final int beforeTokens;
  final int afterTokens;
  final int messageCount;
  final DateTime? createdAt;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'summary': summary,
      'sourceMessageIds': sourceMessageIds,
      'beforeTokens': beforeTokens,
      'afterTokens': afterTokens,
      'messageCount': messageCount,
      'createdAt': (createdAt ?? DateTime.now()).toIso8601String(),
    };
  }

  static CompressionSegment fromJson(Map<dynamic, dynamic> json) {
    return CompressionSegment(
      id: json['id'] as String? ?? '',
      summary: json['summary'] as String? ?? '',
      sourceMessageIds: (json['sourceMessageIds'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(),
      beforeTokens: json['beforeTokens'] as int? ?? 0,
      afterTokens: json['afterTokens'] as int? ?? 0,
      messageCount: json['messageCount'] as int? ?? 0,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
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
    this.novelChapters = const [],
    this.compressionSegments = const [],
    this.createdAt,
    this.updatedAt,
    this.compressedAt,
    this.lastCompressionMessageCount = 0,
    this.lastCompressionBeforeTokens = 0,
    this.lastCompressionAfterTokens = 0,
  });

  final String id;
  final String name;
  final String summary;
  final List<ChatMessage> messages;
  final List<NovelChapter> novelChapters;
  final List<CompressionSegment> compressionSegments;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? compressedAt;
  final int lastCompressionMessageCount;
  final int lastCompressionBeforeTokens;
  final int lastCompressionAfterTokens;

  Conversation copyWith({
    String? id,
    String? name,
    String? summary,
    List<ChatMessage>? messages,
    List<NovelChapter>? novelChapters,
    List<CompressionSegment>? compressionSegments,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? compressedAt,
    int? lastCompressionMessageCount,
    int? lastCompressionBeforeTokens,
    int? lastCompressionAfterTokens,
  }) {
    return Conversation(
      id: id ?? this.id,
      name: name ?? this.name,
      summary: summary ?? this.summary,
      messages: messages ?? this.messages,
      novelChapters: novelChapters ?? this.novelChapters,
      compressionSegments: compressionSegments ?? this.compressionSegments,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      compressedAt: compressedAt ?? this.compressedAt,
      lastCompressionMessageCount:
          lastCompressionMessageCount ?? this.lastCompressionMessageCount,
      lastCompressionBeforeTokens:
          lastCompressionBeforeTokens ?? this.lastCompressionBeforeTokens,
      lastCompressionAfterTokens:
          lastCompressionAfterTokens ?? this.lastCompressionAfterTokens,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'summary': summary,
      'messages': messages.map((message) => message.toJson()).toList(),
      'novelChapters': novelChapters
          .map((chapter) => chapter.toJson())
          .toList(),
      'compressionSegments': compressionSegments
          .map((segment) => segment.toJson())
          .toList(),
      'createdAt': (createdAt ?? DateTime.now()).toIso8601String(),
      'updatedAt': (updatedAt ?? DateTime.now()).toIso8601String(),
      'compressedAt': compressedAt?.toIso8601String(),
      'lastCompressionMessageCount': lastCompressionMessageCount,
      'lastCompressionBeforeTokens': lastCompressionBeforeTokens,
      'lastCompressionAfterTokens': lastCompressionAfterTokens,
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
      novelChapters: (json['novelChapters'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map(NovelChapter.fromJson)
          .toList(),
      compressionSegments:
          (json['compressionSegments'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map(CompressionSegment.fromJson)
              .toList(),
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
      compressedAt: DateTime.tryParse(json['compressedAt'] as String? ?? ''),
      lastCompressionMessageCount:
          json['lastCompressionMessageCount'] as int? ?? 0,
      lastCompressionBeforeTokens:
          json['lastCompressionBeforeTokens'] as int? ?? 0,
      lastCompressionAfterTokens:
          json['lastCompressionAfterTokens'] as int? ?? 0,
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
  const ChatCompletionResult({
    required this.content,
    this.reasoningContent = '',
    this.usage,
  });

  final String content;
  final String reasoningContent;
  final ChatUsage? usage;
}

class ChatStreamEvent {
  const ChatStreamEvent({
    this.delta = '',
    this.reasoningDelta = '',
    this.usage,
    this.isDone = false,
  });

  final String delta;
  final String reasoningDelta;
  final ChatUsage? usage;
  final bool isDone;
}
