import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'chat_shell_skeleton.dart';
import '../core/domain.dart';
import '../core/novel_agent_controller.dart';

enum _MessageAction { edit, rewind, regenerate }

enum _ParticipantKind { user, character }

class NovelAgentApp extends StatelessWidget {
  const NovelAgentApp({super.key, required this.controller});

  final NovelAgentController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Novel Agent',
          themeMode: _themeMode(controller.themeMode),
          theme: _buildTheme(Brightness.light),
          darkTheme: _buildTheme(Brightness.dark),
          home: HomeShell(controller: controller),
        );
      },
    );
  }

  ThemeMode _themeMode(AppThemeMode mode) {
    return switch (mode) {
      AppThemeMode.system => ThemeMode.system,
      AppThemeMode.light => ThemeMode.light,
      AppThemeMode.dark => ThemeMode.dark,
    };
  }

  ThemeData _buildTheme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: dark ? const Color(0xFFB9794B) : const Color(0xFF28746D),
      brightness: brightness,
      primary: dark ? const Color(0xFFE0A15A) : const Color(0xFF166B64),
      secondary: dark ? const Color(0xFFD7B48A) : const Color(0xFF775418),
      tertiary: dark ? const Color(0xFFC09AB7) : const Color(0xFF315B92),
      surface: dark ? const Color(0xFF1B1714) : const Color(0xFFFAF9F6),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: dark
          ? const Color(0xFF120F0D)
          : const Color(0xFFF0EFEA),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
      ),
      drawerTheme: DrawerThemeData(backgroundColor: scheme.surface),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? const Color(0xFF241E1A) : Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
      ),
      chipTheme: ChipThemeData(
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }
}

class HomeShell extends StatelessWidget {
  const HomeShell({super.key, required this.controller});

  final NovelAgentController controller;

  @override
  Widget build(BuildContext context) {
    if (!controller.isLoaded) {
      return const ChatShellSkeletonScaffold();
    }
    return Scaffold(
      appBar: AppBar(
        leading: Builder(
          builder: (context) {
            return IconButton(
              tooltip: '打开菜单',
              onPressed: () => Scaffold.of(context).openDrawer(),
              icon: const Icon(Icons.menu),
            );
          },
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Novel Agent'),
            Text(
              '${controller.currentSandbox.name} / ${controller.currentConversation.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _ModelChip(controller: controller),
          ),
        ],
      ),
      drawer: _MainDrawer(controller: controller),
      body: SafeArea(child: ChatPage(controller: controller)),
    );
  }
}

class _MainDrawer extends StatelessWidget {
  const _MainDrawer({required this.controller});

  final NovelAgentController controller;

  @override
  Widget build(BuildContext context) {
    final currentSandbox = controller.currentSandbox;
    return Drawer(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
          children: [
            Text('沙盒 / 对话', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _ThemeChoice(
                  controller: controller,
                  mode: AppThemeMode.system,
                  label: '跟随系统',
                ),
                _ThemeChoice(
                  controller: controller,
                  mode: AppThemeMode.light,
                  label: '浅色模式',
                ),
                _ThemeChoice(
                  controller: controller,
                  mode: AppThemeMode.dark,
                  label: '深色模式',
                ),
              ],
            ),
            const Divider(height: 24),
            for (final sandbox in controller.sandboxes)
              _DrawerTile(
                icon: Icons.workspaces_outline,
                title: sandbox.name,
                selected: sandbox.id == controller.currentSandboxId,
                trailing: Text('${sandbox.conversations.length}'),
                onTap: () async {
                  await controller.selectSandbox(sandbox.id);
                  if (context.mounted) Navigator.of(context).pop();
                },
              ),
            _DrawerAction(
              icon: Icons.add_circle_outline,
              label: '新建沙盒',
              onTap: () async {
                final name = await _askName(
                  context,
                  title: '新建沙盒',
                  hint: '边境领主 / 规则怪谈 / 公司经营',
                );
                if (name == null) return;
                await controller.createSandbox(name: name);
              },
            ),
            const SizedBox(height: 16),
            Text('当前沙盒对话', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 6),
            for (final conversation in currentSandbox.conversations)
              _DrawerTile(
                icon: Icons.chat_bubble_outline,
                title: conversation.name,
                subtitle: conversation.summary.isEmpty
                    ? null
                    : conversation.summary,
                selected: conversation.id == controller.currentConversationId,
                onTap: () async {
                  await controller.selectConversation(conversation.id);
                  if (context.mounted) Navigator.of(context).pop();
                },
              ),
            _DrawerAction(
              icon: Icons.add_comment_outlined,
              label: '新建对话',
              onTap: () async {
                final name = await _askName(
                  context,
                  title: '新建对话',
                  hint: '第一幕 / 支线 / 角色私聊',
                );
                if (name == null) return;
                await controller.createConversation(name: name);
              },
            ),
            const Divider(height: 28),
            _DrawerTile(
              icon: Icons.public_outlined,
              title: '世界观',
              onTap: () => _openPanel(
                context,
                title: '世界观',
                child: _WorldPanel(controller: controller),
              ),
            ),
            _DrawerTile(
              icon: Icons.groups_outlined,
              title: '角色',
              onTap: () => _openPanel(
                context,
                title: '角色',
                child: _CharactersPanel(controller: controller),
              ),
            ),
            _DrawerTile(
              icon: Icons.memory_outlined,
              title: '记忆',
              onTap: () => _openPanel(
                context,
                title: '记忆',
                child: _MemoryPanel(controller: controller),
              ),
            ),
            _DrawerTile(
              icon: Icons.tune_outlined,
              title: '设置',
              onTap: () => _openPanel(
                context,
                title: '设置',
                child: _SettingsPanel(controller: controller),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ChatPage extends StatefulWidget {
  const ChatPage({super.key, required this.controller});

  final NovelAgentController controller;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  final _picker = ImagePicker();
  final List<String> _pendingImages = [];

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
    return Column(
      children: [
        if (controller.errorMessage != null)
          _ErrorBanner(message: controller.errorMessage!),
        Expanded(
          child: !controller.messagesHydrated
              ? const _ChatLoadingSkeleton()
              : controller.messages.isEmpty
              ? _EmptyChat(controller: controller)
              : ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  itemCount: controller.messages.length,
                  itemBuilder: (context, index) => _MessageBubble(
                    controller: controller,
                    message: controller.messages[index],
                    userProfile: controller.userProfile,
                    character: _speakerFor(
                      controller,
                      controller.messages[index],
                    ),
                  ),
                ),
        ),
        _Composer(
          controller: controller,
          inputController: _inputController,
          pendingImages: _pendingImages,
          onPickImage: _pickImage,
          onRemoveImage: (path) => setState(() => _pendingImages.remove(path)),
          onOpenSettings: () => _openPanel(
            context,
            title: '对话设置',
            heightFactor: 0.62,
            child: _SettingsPanel(controller: controller),
          ),
          onCompress: () => _confirmCompress(context, controller),
          onCancel: controller.cancelActiveOperation,
          onSend: _send,
        ),
      ],
    );
  }

  CharacterCard? _speakerFor(
    NovelAgentController controller,
    ChatMessage message,
  ) {
    if (message.speakerId == null) return controller.activeCharacter;
    for (final character in controller.characters) {
      if (character.id == message.speakerId) return character;
    }
    return controller.activeCharacter;
  }

  Future<void> _pickImage() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    setState(() => _pendingImages.add(picked.path));
  }

  Future<void> _send() async {
    final text = _inputController.text;
    final images = List<String>.from(_pendingImages);
    _inputController.clear();
    setState(_pendingImages.clear);
    await widget.controller.sendMessage(text, imagePaths: images);
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.inputController,
    required this.pendingImages,
    required this.onPickImage,
    required this.onRemoveImage,
    required this.onOpenSettings,
    required this.onCompress,
    required this.onCancel,
    required this.onSend,
  });

  final NovelAgentController controller;
  final TextEditingController inputController;
  final List<String> pendingImages;
  final VoidCallback onPickImage;
  final ValueChanged<String> onRemoveImage;
  final VoidCallback onOpenSettings;
  final VoidCallback onCompress;
  final VoidCallback onCancel;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        8,
        6,
        8,
        8 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pendingImages.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final path in pendingImages)
                    InputChip(
                      avatar: const Icon(Icons.image, size: 16),
                      label: Text(
                        File(path).uri.pathSegments.last,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onDeleted: () => onRemoveImage(path),
                    ),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(
                width: 38,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ComposerToolButton(
                      tooltip: '添加图片',
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      onPressed: controller.isLoading ? null : onPickImage,
                    ),
                    const SizedBox(height: 4),
                    Builder(
                      builder: (buttonContext) {
                        return _ComposerToolButton(
                          key: const ValueKey('speaker-switcher'),
                          tooltip:
                              '切换发言：${controller.activeCharacter?.name ?? controller.userProfile.name}',
                          icon: const Icon(Icons.switch_account),
                          onPressed: () async {
                            final selected = await _openSpeakerSheet(
                              context: buttonContext,
                              controller: controller,
                            );
                            if (selected == null) {
                              return;
                            }
                            if (selected == '__user__') {
                              controller.selectActiveCharacter(null);
                            } else {
                              controller.selectActiveCharacter(selected);
                            }
                          },
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 88),
                  child: TextField(
                    controller: inputController,
                    minLines: 1,
                    maxLines: 3,
                    textInputAction: TextInputAction.newline,
                    decoration: const InputDecoration(
                      hintText: '输入剧情、对白，或上传图片识别',
                      isDense: true,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _ComposerToolButton(
                tooltip: '压缩对话',
                icon: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${controller.estimatedContextTokens}',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
                onPressed: onCompress,
              ),
              const SizedBox(width: 2),
              _ComposerToolButton(
                tooltip: '对话设置',
                icon: const Icon(Icons.settings_outlined),
                onPressed: onOpenSettings,
              ),
              const SizedBox(width: 2),
              SizedBox.square(
                dimension: 40,
                child: IconButton.filled(
                  tooltip: controller.isLoading ? '中断生成' : '发送',
                  padding: EdgeInsets.zero,
                  iconSize: 20,
                  style: IconButton.styleFrom(
                    fixedSize: const Size.square(40),
                    minimumSize: const Size.square(40),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: controller.isLoading ? onCancel : onSend,
                  icon: controller.isLoading
                      ? const Icon(Icons.stop)
                      : const Icon(Icons.arrow_upward),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ComposerToolButton extends StatelessWidget {
  const _ComposerToolButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final Widget icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 36,
      child: IconButton(
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        iconSize: 19,
        visualDensity: VisualDensity.compact,
        style: IconButton.styleFrom(
          fixedSize: const Size.square(36),
          minimumSize: const Size.square(36),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: onPressed,
        icon: icon,
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.controller,
    required this.message,
    required this.userProfile,
    required this.character,
  });

  final NovelAgentController controller;
  final ChatMessage message;
  final UserProfile userProfile;
  final CharacterCard? character;

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == ChatRole.user;
    final name = isUser ? userProfile.name : character?.name ?? 'Agent';
    final avatarPath = isUser
        ? userProfile.avatarPath
        : character?.avatarPath ?? '';
    final scheme = Theme.of(context).colorScheme;
    final bubbleColor = isUser ? scheme.primaryContainer : scheme.surface;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: isUser
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isUser) ...[
            _Avatar(
              path: avatarPath,
              label: name,
              size: 32,
              tooltip: '打开角色信息',
              onTap: () => _openParticipantDialog(
                context,
                controller: controller,
                kind: _ParticipantKind.character,
                character: character,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: isUser
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                Text(name, style: Theme.of(context).textTheme.labelSmall),
                const SizedBox(height: 3),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: bubbleColor,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (message.imagePaths.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final path in message.imagePaths)
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: Image.file(
                                    File(path),
                                    width: 88,
                                    height: 88,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      Text(
                        message.content.isEmpty ? '正在生成...' : message.content,
                      ),
                    ],
                  ),
                ),
                if (message.totalTokens != null && message.totalTokens! > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      'tokens ${message.totalTokens}',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                if (message.id != null)
                  Align(
                    alignment: isUser
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: PopupMenuButton<_MessageAction>(
                      tooltip: '消息操作',
                      icon: const Icon(Icons.more_horiz, size: 18),
                      padding: EdgeInsets.zero,
                      onSelected: (action) async {
                        switch (action) {
                          case _MessageAction.edit:
                            await _editMessageSheet(
                              context,
                              controller: controller,
                              message: message,
                            );
                          case _MessageAction.rewind:
                            await controller.rewindAfterMessage(message.id!);
                          case _MessageAction.regenerate:
                            await controller.regenerateFromMessage(message.id!);
                        }
                      },
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                          value: _MessageAction.edit,
                          child: Text('编辑'),
                        ),
                        PopupMenuItem(
                          value: _MessageAction.rewind,
                          child: Text('回撤到这里'),
                        ),
                        PopupMenuItem(
                          value: _MessageAction.regenerate,
                          child: Text('重新生成'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (isUser) ...[
            const SizedBox(width: 8),
            _Avatar(
              path: avatarPath,
              label: name,
              size: 32,
              tooltip: '打开用户信息',
              onTap: () => _openParticipantDialog(
                context,
                controller: controller,
                kind: _ParticipantKind.user,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _WorldPanel extends StatefulWidget {
  const _WorldPanel({required this.controller});

  final NovelAgentController controller;

  @override
  State<_WorldPanel> createState() => _WorldPanelState();
}

class _WorldPanelState extends State<_WorldPanel> {
  late final TextEditingController _title;
  late final TextEditingController _summary;
  late final TextEditingController _naturalBackground;
  late final TextEditingController _scene;
  late final TextEditingController _rules;
  late final TextEditingController _ledgerAssets;
  late final TextEditingController _ledgerForces;
  late final TextEditingController _ledgerCasualties;
  late final TextEditingController _ledgerTasks;
  late final TextEditingController _ledgerFactions;
  late final TextEditingController _ledgerEnemies;
  late final TextEditingController _ledgerLocations;
  late final TextEditingController _ledgerCompanies;
  late final TextEditingController _ledgerEntities;
  late final TextEditingController _ledgerNotes;
  final _generatePrompt = TextEditingController();

  @override
  void initState() {
    super.initState();
    final world = widget.controller.world;
    _title = TextEditingController(text: world.title);
    _summary = TextEditingController(text: world.summary);
    _naturalBackground = TextEditingController(text: world.narrativeBackground);
    _scene = TextEditingController(text: world.currentScene);
    _rules = TextEditingController(text: world.rules.join('\n'));
    _ledgerAssets = TextEditingController(
      text: world.stateLedger.assets.join('\n'),
    );
    _ledgerForces = TextEditingController(
      text: world.stateLedger.forces.join('\n'),
    );
    _ledgerCasualties = TextEditingController(
      text: world.stateLedger.casualties.join('\n'),
    );
    _ledgerTasks = TextEditingController(
      text: world.stateLedger.tasks.join('\n'),
    );
    _ledgerFactions = TextEditingController(
      text: world.stateLedger.factions.join('\n'),
    );
    _ledgerEnemies = TextEditingController(
      text: world.stateLedger.enemies.join('\n'),
    );
    _ledgerLocations = TextEditingController(
      text: world.stateLedger.locations.join('\n'),
    );
    _ledgerCompanies = TextEditingController(
      text: world.stateLedger.companies.join('\n'),
    );
    _ledgerEntities = TextEditingController(
      text: world.stateLedger.entities.join('\n'),
    );
    _ledgerNotes = TextEditingController(
      text: world.stateLedger.notes.join('\n'),
    );
  }

  @override
  void dispose() {
    _title.dispose();
    _summary.dispose();
    _naturalBackground.dispose();
    _scene.dispose();
    _rules.dispose();
    _ledgerAssets.dispose();
    _ledgerForces.dispose();
    _ledgerCasualties.dispose();
    _ledgerTasks.dispose();
    _ledgerFactions.dispose();
    _ledgerEnemies.dispose();
    _ledgerLocations.dispose();
    _ledgerCompanies.dispose();
    _ledgerEntities.dispose();
    _ledgerNotes.dispose();
    _generatePrompt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: _SheetList(
            children: [
              TextField(
                controller: _title,
                decoration: const InputDecoration(labelText: '世界名称'),
              ),
              const SizedBox(height: 14),
              Text('世界状态台账', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              _LedgerField(
                key: const ValueKey('world-ledger-assets-field'),
                controller: _ledgerAssets,
                label: '资产/持有物',
              ),
              const SizedBox(height: 8),
              _LedgerField(
                key: const ValueKey('world-ledger-forces-field'),
                controller: _ledgerForces,
                label: '兵力/人员',
              ),
              const SizedBox(height: 8),
              _LedgerField(
                key: const ValueKey('world-ledger-casualties-field'),
                controller: _ledgerCasualties,
                label: '阵亡/损失',
              ),
              const SizedBox(height: 8),
              _LedgerField(
                key: const ValueKey('world-ledger-tasks-field'),
                controller: _ledgerTasks,
                label: '任务/计划',
              ),
              const SizedBox(height: 8),
              _LedgerField(
                key: const ValueKey('world-ledger-factions-field'),
                controller: _ledgerFactions,
                label: '阵营/势力',
              ),
              const SizedBox(height: 8),
              _LedgerField(
                key: const ValueKey('world-ledger-enemies-field'),
                controller: _ledgerEnemies,
                label: '敌人/威胁',
              ),
              const SizedBox(height: 8),
              _LedgerField(
                key: const ValueKey('world-ledger-locations-field'),
                controller: _ledgerLocations,
                label: '地点',
              ),
              const SizedBox(height: 8),
              _LedgerField(
                key: const ValueKey('world-ledger-companies-field'),
                controller: _ledgerCompanies,
                label: '公司/组织',
              ),
              const SizedBox(height: 8),
              _LedgerField(
                key: const ValueKey('world-ledger-entities-field'),
                controller: _ledgerEntities,
                label: '实体/规则对象',
              ),
              const SizedBox(height: 8),
              _LedgerField(
                key: const ValueKey('world-ledger-notes-field'),
                controller: _ledgerNotes,
                label: '其他状态',
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _summary,
                maxLines: 4,
                decoration: const InputDecoration(labelText: '世界摘要'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _naturalBackground,
                maxLines: 4,
                decoration: const InputDecoration(labelText: '自然背景'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _scene,
                maxLines: 3,
                decoration: const InputDecoration(labelText: '当前场景'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _rules,
                maxLines: 5,
                decoration: const InputDecoration(labelText: '硬规则，每行一条'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _generatePrompt,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '输入需求，AI 生成/补充世界观和角色',
                  hintText: '例如：边境领主，有兵种、贵族敌人、财富和阵亡记录',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: widget.controller.isLoading
                          ? null
                          : () async {
                              await widget.controller
                                  .generateScenarioFromPrompt(
                                    _generatePrompt.text,
                                    append: false,
                                  );
                              _syncFromController();
                            },
                      icon: const Icon(Icons.auto_fix_high_outlined),
                      label: const Text('生成设定'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: widget.controller.isLoading
                          ? null
                          : () async {
                              await widget.controller
                                  .generateScenarioFromPrompt(
                                    _generatePrompt.text,
                                  );
                              _syncFromController();
                            },
                      icon: const Icon(Icons.add_link_outlined),
                      label: const Text('补充上一版'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('world-save-button'),
              onPressed: () async {
                await widget.controller.updateWorld(
                  widget.controller.world.copyWith(
                    title: _title.text.trim(),
                    summary: _summary.text.trim(),
                    narrativeBackground: _naturalBackground.text.trim(),
                    currentScene: _scene.text.trim(),
                    rules: _rules.text
                        .split('\n')
                        .map((line) => line.trim())
                        .where((line) => line.isNotEmpty)
                        .toList(),
                    stateLedger: _readLedger(),
                  ),
                );
              },
              icon: const Icon(Icons.save_outlined),
              label: const Text('保存世界观'),
            ),
          ),
        ),
      ],
    );
  }

  void _syncFromController() {
    final world = widget.controller.world;
    setState(() {
      _title.text = world.title;
      _summary.text = world.summary;
      _naturalBackground.text = world.narrativeBackground;
      _scene.text = world.currentScene;
      _rules.text = world.rules.join('\n');
      _ledgerAssets.text = world.stateLedger.assets.join('\n');
      _ledgerForces.text = world.stateLedger.forces.join('\n');
      _ledgerCasualties.text = world.stateLedger.casualties.join('\n');
      _ledgerTasks.text = world.stateLedger.tasks.join('\n');
      _ledgerFactions.text = world.stateLedger.factions.join('\n');
      _ledgerEnemies.text = world.stateLedger.enemies.join('\n');
      _ledgerLocations.text = world.stateLedger.locations.join('\n');
      _ledgerCompanies.text = world.stateLedger.companies.join('\n');
      _ledgerEntities.text = world.stateLedger.entities.join('\n');
      _ledgerNotes.text = world.stateLedger.notes.join('\n');
    });
  }

  WorldStateLedger _readLedger() {
    return WorldStateLedger(
      assets: _readLines(_ledgerAssets),
      forces: _readLines(_ledgerForces),
      casualties: _readLines(_ledgerCasualties),
      tasks: _readLines(_ledgerTasks),
      factions: _readLines(_ledgerFactions),
      enemies: _readLines(_ledgerEnemies),
      locations: _readLines(_ledgerLocations),
      companies: _readLines(_ledgerCompanies),
      entities: _readLines(_ledgerEntities),
      notes: _readLines(_ledgerNotes),
    );
  }

  List<String> _readLines(TextEditingController controller) {
    return controller.text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
  }
}

class _LedgerField extends StatelessWidget {
  const _LedgerField({
    super.key,
    required this.controller,
    required this.label,
  });

  final TextEditingController controller;
  final String label;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      minLines: 1,
      maxLines: 3,
      decoration: InputDecoration(labelText: '$label，每行一条'),
    );
  }
}

class _CharactersPanel extends StatefulWidget {
  const _CharactersPanel({required this.controller});

  final NovelAgentController controller;

  @override
  State<_CharactersPanel> createState() => _CharactersPanelState();
}

class _CharactersPanelState extends State<_CharactersPanel> {
  final _picker = ImagePicker();
  final _name = TextEditingController();
  final _role = TextEditingController();
  final _voice = TextEditingController();
  final _goal = TextEditingController();
  final _status = TextEditingController();
  late final TextEditingController _userName;
  late final TextEditingController _userPersona;
  late final TextEditingController _userStatus;
  late final TextEditingController _userAssets;
  late final TextEditingController _userBackground;
  CharacterVisibility _visibility = CharacterVisibility.limited;

  @override
  void initState() {
    super.initState();
    _userName = TextEditingController(text: widget.controller.userProfile.name);
    _userPersona = TextEditingController(
      text: widget.controller.userProfile.persona,
    );
    _userStatus = TextEditingController(
      text: widget.controller.userProfile.status,
    );
    _userAssets = TextEditingController(
      text: widget.controller.userProfile.assets,
    );
    _userBackground = TextEditingController(
      text: widget.controller.userProfile.background,
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _role.dispose();
    _voice.dispose();
    _goal.dispose();
    _status.dispose();
    _userName.dispose();
    _userPersona.dispose();
    _userStatus.dispose();
    _userAssets.dispose();
    _userBackground.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return _SheetList(
      children: [
        Text('真实角色', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final character in controller.characters)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              key: ValueKey('character-card-${character.id}'),
              borderRadius: BorderRadius.circular(8),
              onTap: () => _openParticipantDialog(
                context,
                controller: controller,
                kind: _ParticipantKind.character,
                character: character,
              ),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: _panelDecoration(context),
                child: Row(
                  children: [
                    _Avatar(
                      path: character.avatarPath,
                      label: character.name,
                      size: 42,
                      tooltip: '打开角色信息',
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            character.name,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            '${character.role} · ${character.visibility.label}',
                          ),
                          Text(
                            '语气：${character.voice}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '目标：${character.goal}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '状态：${character.status}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '额外可见记忆：${character.visibleMemoryIds.length} 条',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '设为发言角色',
                      onPressed: () =>
                          controller.selectActiveCharacter(character.id),
                      icon: const Icon(Icons.record_voice_over_outlined),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const Divider(height: 28),
        Text('用户设定', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Row(
          children: [
            _Avatar(
              path: controller.userProfile.avatarPath,
              label: controller.userProfile.name,
              size: 48,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final picked = await _picker.pickImage(
                    source: ImageSource.gallery,
                  );
                  if (picked == null) return;
                  await controller.updateUserProfile(
                    controller.userProfile.copyWith(avatarPath: picked.path),
                  );
                },
                icon: const Icon(Icons.image_outlined),
                label: const Text('用户头像'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _userName,
          decoration: const InputDecoration(labelText: '用户名字'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _userPersona,
          maxLines: 3,
          decoration: const InputDecoration(labelText: '用户人设'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _userStatus,
          maxLines: 2,
          decoration: const InputDecoration(labelText: '用户当前状态'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _userAssets,
          maxLines: 2,
          decoration: const InputDecoration(labelText: '用户资产/持有物'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _userBackground,
          maxLines: 3,
          decoration: const InputDecoration(labelText: '用户自然背景'),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: () async {
            await controller.updateUserProfile(
              controller.userProfile.copyWith(
                name: _userName.text.trim(),
                persona: _userPersona.text.trim(),
                status: _userStatus.text.trim(),
                assets: _userAssets.text.trim(),
                background: _userBackground.text.trim(),
              ),
            );
          },
          icon: const Icon(Icons.save_outlined),
          label: const Text('保存用户设定'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: '角色姓名'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _role,
          decoration: const InputDecoration(labelText: '身份'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _voice,
          decoration: const InputDecoration(labelText: '语气'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _goal,
          decoration: const InputDecoration(labelText: '目标'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _status,
          decoration: const InputDecoration(labelText: '状态'),
        ),
        const SizedBox(height: 8),
        SegmentedButton<CharacterVisibility>(
          segments: [
            for (final value in CharacterVisibility.values)
              ButtonSegment(value: value, label: Text(value.label)),
          ],
          selected: {_visibility},
          onSelectionChanged: (value) =>
              setState(() => _visibility = value.single),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: () async {
            final name = _name.text.trim();
            if (name.isEmpty) return;
            await controller.updateCharacters([
              ...controller.characters,
              CharacterCard(
                id: DateTime.now().microsecondsSinceEpoch.toString(),
                name: name,
                role: _role.text.trim(),
                voice: _voice.text.trim(),
                goal: _goal.text.trim(),
                status: _status.text.trim(),
                visibility: _visibility,
              ),
            ]);
            _name.clear();
            _role.clear();
            _voice.clear();
            _goal.clear();
            _status.clear();
          },
          icon: const Icon(Icons.add),
          label: const Text('添加角色'),
        ),
      ],
    );
  }
}

class _MemoryPanel extends StatelessWidget {
  const _MemoryPanel({required this.controller});

  final NovelAgentController controller;

  @override
  Widget build(BuildContext context) {
    final grouped = <MemoryTarget, List<MemoryItem>>{};
    for (final memory in controller.memories) {
      grouped.putIfAbsent(memory.target, () => []).add(memory);
    }
    return _SheetList(
      children: [
        Row(
          children: [
            Expanded(
              child: Text('估算上下文 ${controller.estimatedContextTokens} tokens'),
            ),
            FilledButton.tonalIcon(
              onPressed: controller.summarizeNow,
              icon: const Icon(Icons.compress_outlined),
              label: const Text('压缩'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        for (final entry in grouped.entries) ...[
          Text(entry.key.label, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          for (final memory in entry.value)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: _panelDecoration(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    children: [
                      Chip(
                        label: Text(memory.status.label),
                        visualDensity: VisualDensity.compact,
                      ),
                      if (memory.targetId != null)
                        Chip(
                          label: Text('角色 ${memory.targetId}'),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(memory.text),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton.icon(
                        onPressed: memory.status == MemoryStatus.approved
                            ? null
                            : () => controller.approveMemory(memory.id),
                        icon: const Icon(Icons.check),
                        label: const Text('确认'),
                      ),
                      TextButton.icon(
                        onPressed: memory.status == MemoryStatus.rejected
                            ? null
                            : () => controller.rejectMemory(memory.id),
                        icon: const Icon(Icons.close),
                        label: const Text('拒绝'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
        if (controller.memories.isEmpty) const Text('暂无记忆。'),
      ],
    );
  }
}

class _SettingsPanel extends StatefulWidget {
  const _SettingsPanel({required this.controller});

  final NovelAgentController controller;

  @override
  State<_SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<_SettingsPanel> {
  late final TextEditingController _baseUrl;
  late final TextEditingController _apiKey;
  late final TextEditingController _model;
  late final TextEditingController _summaryModel;
  late double _temperature;
  late double _topP;
  late double _maxTokens;
  late double _contextLimit;
  late double _summaryThreshold;
  late bool _stream;

  @override
  void initState() {
    super.initState();
    final config = widget.controller.config;
    _baseUrl = TextEditingController(text: config.baseUrl);
    _apiKey = TextEditingController(text: config.apiKey);
    _model = TextEditingController(text: config.model);
    _summaryModel = TextEditingController(text: config.summaryModel);
    _temperature = config.temperature;
    _topP = config.topP;
    _maxTokens = config.maxTokens.toDouble();
    _contextLimit = config.contextMessageLimit.toDouble();
    _summaryThreshold = config.summaryThresholdTokens.toDouble();
    _stream = config.stream;
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _apiKey.dispose();
    _model.dispose();
    _summaryModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SheetList(
      children: [
        SwitchListTile(
          value: _stream,
          onChanged: (value) => setState(() => _stream = value),
          title: const Text('流式输出'),
          dense: true,
          visualDensity: VisualDensity.compact,
          contentPadding: EdgeInsets.zero,
        ),
        _NumberSlider(
          key: const ValueKey('context-window-slider'),
          icon: Icons.history_outlined,
          label: _contextLimit < 0
              ? '上下文：无限制'
              : '上下文：最近 ${_contextLimit.round()} 条',
          value: _contextLimit,
          min: -1,
          max: 30,
          divisions: 31,
          onChanged: (v) => setState(() => _contextLimit = v.roundToDouble()),
        ),
        _NumberSlider(
          icon: Icons.thermostat_outlined,
          label: 'temperature ${_temperature.toStringAsFixed(2)}',
          value: _temperature,
          min: 0,
          max: 2,
          divisions: 40,
          onChanged: (v) => setState(() => _temperature = v),
        ),
        _NumberSlider(
          icon: Icons.compress_outlined,
          label: '总结门限 ${_summaryThreshold.round()} tokens',
          value: _summaryThreshold,
          min: 20000,
          max: 200000,
          divisions: 18,
          onChanged: (v) => setState(() => _summaryThreshold = v),
        ),
        ExpansionTile(
          key: const ValueKey('advanced-provider-settings'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          leading: const Icon(Icons.tune_outlined),
          title: const Text('高级参数'),
          children: [
            TextField(
              controller: _baseUrl,
              decoration: const InputDecoration(labelText: 'OPENAI_BASE_URL'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _apiKey,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'OPENAI_API_KEY'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _model,
              decoration: const InputDecoration(labelText: '对话模型'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _summaryModel,
              decoration: const InputDecoration(labelText: '总结模型'),
            ),
            const SizedBox(height: 8),
            _NumberSlider(
              icon: Icons.scatter_plot_outlined,
              label: 'top_p ${_topP.toStringAsFixed(2)}',
              value: _topP,
              min: 0,
              max: 1,
              divisions: 20,
              onChanged: (v) => setState(() => _topP = v),
            ),
            _NumberSlider(
              icon: Icons.data_object,
              label: 'max_tokens ${_maxTokens.round()}',
              value: _maxTokens,
              min: 256,
              max: 8192,
              divisions: 31,
              onChanged: (v) => setState(() => _maxTokens = v),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: () async {
            await widget.controller.updateProviderConfig(
              widget.controller.config.copyWith(
                baseUrl: _baseUrl.text.trim(),
                apiKey: _apiKey.text.trim(),
                model: _model.text.trim(),
                summaryModel: _summaryModel.text.trim(),
                temperature: _temperature,
                topP: _topP,
                maxTokens: _maxTokens.round(),
                contextMessageLimit: _contextLimit.round(),
                summaryThresholdTokens: _summaryThreshold.round(),
                stream: _stream,
              ),
            );
          },
          icon: const Icon(Icons.save_outlined),
          label: const Text('保存设置'),
        ),
      ],
    );
  }
}

class _NumberSlider extends StatelessWidget {
  const _NumberSlider({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        SizedBox(
          width: 112,
          child: Text(label, style: Theme.of(context).textTheme.labelMedium),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

Future<String?> _openSpeakerSheet({
  required BuildContext context,
  required NovelAgentController controller,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      final participants = controller.characters;
      return FractionallySizedBox(
        key: const ValueKey('speaker-switcher-sheet'),
        heightFactor: 0.46,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '切换发言',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              ListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                leading: const Icon(Icons.person_outline),
                title: Text('${controller.userProfile.name}（我自己）'),
                trailing: controller.activeCharacter == null
                    ? const Icon(Icons.check, size: 18)
                    : null,
                onTap: () => Navigator.of(context).pop('__user__'),
              ),
              for (final item in participants)
                ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  leading: _Avatar(
                    path: item.avatarPath,
                    label: item.name,
                    size: 30,
                  ),
                  title: Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${item.role} · ${item.visibility.label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: controller.activeCharacterId == item.id
                      ? const Icon(Icons.check, size: 18)
                      : null,
                  onTap: () => Navigator.of(context).pop(item.id),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _EmptyChat extends StatelessWidget {
  const _EmptyChat({required this.controller});

  final NovelAgentController controller;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.auto_stories_outlined,
              size: 44,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(
              '进入 ${controller.world.title}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              controller.world.currentScene.isEmpty
                  ? controller.world.summary
                  : controller.world.currentScene,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatLoadingSkeleton extends StatelessWidget {
  const _ChatLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surfaceContainerHighest;
    return Padding(
      key: const ValueKey('chat-history-skeleton'),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SkeletonBubble(alignRight: false, widthFactor: 0.74, color: surface),
          const SizedBox(height: 12),
          _SkeletonBubble(alignRight: true, widthFactor: 0.66, color: surface),
          const SizedBox(height: 12),
          _SkeletonBubble(alignRight: false, widthFactor: 0.82, color: surface),
          const Spacer(),
          Align(
            alignment: Alignment.center,
            child: Text(
              '正在读取当前会话',
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
        ],
      ),
    );
  }
}

class _SkeletonBubble extends StatelessWidget {
  const _SkeletonBubble({
    required this.alignRight,
    required this.widthFactor,
    required this.color,
  });

  final bool alignRight;
  final double widthFactor;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignRight ? Alignment.centerRight : Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: widthFactor,
        child: Container(
          height: 46,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
      ),
    );
  }
}

class _ModelChip extends StatelessWidget {
  const _ModelChip({required this.controller});

  final NovelAgentController controller;

  @override
  Widget build(BuildContext context) {
    return Chip(
      avatar: Icon(
        controller.config.stream ? Icons.bolt : Icons.circle,
        size: 15,
      ),
      label: Text(controller.config.model, overflow: TextOverflow.ellipsis),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }
}

class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({
    required this.controller,
    required this.mode,
    required this.label,
  });

  final NovelAgentController controller;
  final AppThemeMode mode;
  final String label;

  @override
  Widget build(BuildContext context) {
    final selected = controller.themeMode == mode;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => controller.updateThemeMode(mode),
    );
  }
}

class _DrawerTile extends StatelessWidget {
  const _DrawerTile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.selected = false,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      leading: Icon(icon),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: subtitle == null
          ? null
          : Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: trailing,
      selected: selected,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      onTap: onTap,
    );
  }
}

class _DrawerAction extends StatelessWidget {
  const _DrawerAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onTap,
      icon: Icon(icon),
      label: Text(label),
    );
  }
}

class _SheetList extends StatelessWidget {
  const _SheetList({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        16 + MediaQuery.of(context).padding.bottom,
      ),
      children: children,
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.path,
    required this.label,
    required this.size,
    this.onTap,
    this.tooltip,
  });

  final String path;
  final String label;
  final double size;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final initial = label.trim().isEmpty ? '?' : label.trim().characters.first;
    final file = path.isEmpty ? null : File(path);
    final exists = file != null && file.existsSync();
    final avatar = CircleAvatar(
      radius: size / 2,
      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      backgroundImage: exists ? FileImage(file) : null,
      child: exists
          ? null
          : Text(
              initial,
              style: TextStyle(
                fontSize: size * 0.34,
                fontWeight: FontWeight.w700,
              ),
            ),
    );
    final child = onTap == null
        ? avatar
        : InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: avatar,
          );
    if (tooltip == null) {
      return child;
    }
    return Tooltip(message: tooltip!, child: child);
  }
}

Decoration _panelDecoration(BuildContext context) {
  return BoxDecoration(
    color: Theme.of(context).colorScheme.surface,
    borderRadius: BorderRadius.circular(8),
    border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
  );
}

Future<void> _openParticipantDialog(
  BuildContext context, {
  required NovelAgentController controller,
  required _ParticipantKind kind,
  CharacterCard? character,
}) async {
  if (kind == _ParticipantKind.character && character == null) {
    return;
  }
  final picker = ImagePicker();
  final user = controller.userProfile;
  final nameController = TextEditingController(
    text: kind == _ParticipantKind.user ? user.name : character!.name,
  );
  final personaOrRoleController = TextEditingController(
    text: kind == _ParticipantKind.user ? user.persona : character!.role,
  );
  final statusController = TextEditingController(
    text: kind == _ParticipantKind.user ? user.status : character!.status,
  );
  final assetsOrVoiceController = TextEditingController(
    text: kind == _ParticipantKind.user ? user.assets : character!.voice,
  );
  final backgroundOrGoalController = TextEditingController(
    text: kind == _ParticipantKind.user ? user.background : character!.goal,
  );
  var avatarPath = kind == _ParticipantKind.user
      ? user.avatarPath
      : character!.avatarPath;
  var visibility = character?.visibility ?? CharacterVisibility.limited;
  final visibleMemoryIds = <String>{...?character?.visibleMemoryIds};
  final approvedMemories = controller.memories
      .where((memory) => memory.status == MemoryStatus.approved)
      .toList();

  Future<void> save({required bool selectSpeaker}) async {
    if (kind == _ParticipantKind.user) {
      await controller.updateUserProfile(
        controller.userProfile.copyWith(
          name: nameController.text.trim(),
          persona: personaOrRoleController.text.trim(),
          status: statusController.text.trim(),
          assets: assetsOrVoiceController.text.trim(),
          background: backgroundOrGoalController.text.trim(),
          avatarPath: avatarPath,
        ),
      );
      if (selectSpeaker) {
        controller.selectActiveCharacter(null);
      }
      return;
    }

    final next = character!.copyWith(
      name: nameController.text.trim(),
      role: personaOrRoleController.text.trim(),
      status: statusController.text.trim(),
      voice: assetsOrVoiceController.text.trim(),
      goal: backgroundOrGoalController.text.trim(),
      avatarPath: avatarPath,
      visibility: visibility,
      visibleMemoryIds: visibleMemoryIds.toList(),
    );
    await controller.updateCharacters([
      for (final item in controller.characters)
        if (item.id == next.id) next else item,
    ]);
    if (selectSpeaker) {
      controller.selectActiveCharacter(next.id);
    }
  }

  final selectSpeaker = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight: MediaQuery.of(dialogContext).size.height * 0.82,
          ),
          child: StatefulBuilder(
            builder: (context, setModalState) {
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            kind == _ParticipantKind.user ? '用户信息' : '角色信息',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        IconButton(
                          tooltip: '关闭',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        _Avatar(
                          path: avatarPath,
                          label: nameController.text,
                          size: 56,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await picker.pickImage(
                                source: ImageSource.gallery,
                              );
                              if (picked == null) return;
                              setModalState(() => avatarPath = picked.path);
                            },
                            icon: const Icon(Icons.image_outlined),
                            label: const Text('更换头像'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView(
                        children: [
                          if (kind == _ParticipantKind.character) ...[
                            Text(
                              '可见记忆',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 6),
                            if (approvedMemories.isEmpty)
                              Text(
                                '暂无已确认记忆。',
                                style: Theme.of(context).textTheme.bodySmall,
                              )
                            else
                              for (final memory in approvedMemories)
                                CheckboxListTile(
                                  key: ValueKey(
                                    'character-visible-memory-${memory.id}',
                                  ),
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  value: visibleMemoryIds.contains(memory.id),
                                  title: Text(
                                    memory.text,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(memory.target.label),
                                  onChanged: (checked) => setModalState(() {
                                    if (checked ?? false) {
                                      visibleMemoryIds.add(memory.id);
                                    } else {
                                      visibleMemoryIds.remove(memory.id);
                                    }
                                  }),
                                ),
                            const Divider(height: 22),
                          ],
                          TextField(
                            controller: nameController,
                            decoration: const InputDecoration(labelText: '名字'),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: personaOrRoleController,
                            maxLines: 3,
                            decoration: InputDecoration(
                              labelText: kind == _ParticipantKind.user
                                  ? '用户人设'
                                  : '角色身份',
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: statusController,
                            maxLines: 3,
                            decoration: InputDecoration(
                              labelText: kind == _ParticipantKind.user
                                  ? '当前状态'
                                  : '角色状态',
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: assetsOrVoiceController,
                            maxLines: 3,
                            decoration: InputDecoration(
                              labelText: kind == _ParticipantKind.user
                                  ? '资产/持有物'
                                  : '语气',
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: backgroundOrGoalController,
                            maxLines: 4,
                            decoration: InputDecoration(
                              labelText: kind == _ParticipantKind.user
                                  ? '自然背景'
                                  : '目标',
                            ),
                          ),
                          if (kind == _ParticipantKind.character) ...[
                            const SizedBox(height: 10),
                            SegmentedButton<CharacterVisibility>(
                              segments: [
                                for (final value in CharacterVisibility.values)
                                  ButtonSegment(
                                    value: value,
                                    label: Text(value.label),
                                  ),
                              ],
                              selected: {visibility},
                              onSelectionChanged: (value) => setModalState(
                                () => visibility = value.single,
                              ),
                            ),
                            const SizedBox(height: 14),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => Navigator.of(context).pop(false),
                            icon: const Icon(Icons.save_outlined),
                            label: const Text('只保存'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => Navigator.of(context).pop(true),
                            icon: const Icon(Icons.record_voice_over_outlined),
                            label: Text(
                              kind == _ParticipantKind.user ? '设为我发言' : '设为角色',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
    },
  );
  if (selectSpeaker != null) {
    await Future<void>.delayed(const Duration(milliseconds: 220));
    await save(selectSpeaker: selectSpeaker);
  }

  nameController.dispose();
  personaOrRoleController.dispose();
  statusController.dispose();
  assetsOrVoiceController.dispose();
  backgroundOrGoalController.dispose();
}

Future<String?> _askName(
  BuildContext context, {
  required String title,
  required String hint,
}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(controller.text.trim()),
          child: const Text('创建'),
        ),
      ],
    ),
  );
}

Future<void> _openPanel(
  BuildContext context, {
  required String title,
  required Widget child,
  double heightFactor = 0.88,
}) async {
  final scaffold = Scaffold.maybeOf(context);
  if (scaffold?.isDrawerOpen ?? false) {
    Navigator.of(context).pop();
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      return FractionallySizedBox(
        key: ValueKey('panel-$title'),
        heightFactor: heightFactor,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Expanded(child: child),
          ],
        ),
      );
    },
  );
}

Future<void> _confirmCompress(
  BuildContext context,
  NovelAgentController controller,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('压缩对话'),
      content: const Text('会把较早对话写入长期记忆，并保留最近消息继续上下文。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('压缩'),
        ),
      ],
    ),
  );
  if (confirmed == true) {
    await controller.compressConversation(force: true);
  }
}

Future<void> _editMessageSheet(
  BuildContext context, {
  required NovelAgentController controller,
  required ChatMessage message,
}) async {
  final textController = TextEditingController(text: message.content);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '编辑消息',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: textController,
              autofocus: true,
              minLines: 4,
              maxLines: 10,
              decoration: const InputDecoration(hintText: '修改这条历史消息'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await controller.editMessage(
                        messageId: message.id!,
                        content: textController.text,
                      );
                      if (context.mounted) Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('只保存'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () async {
                      await controller.editMessageAndRegenerate(
                        messageId: message.id!,
                        content: textController.text,
                      );
                      if (context.mounted) Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.refresh),
                    label: Text(
                      message.role == ChatRole.user ? '保存并重发' : '保存并继续',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  textController.dispose();
}
