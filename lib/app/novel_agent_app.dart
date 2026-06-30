import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'chat_shell_skeleton.dart';
import '../core/domain.dart';
import '../core/novel_agent_controller.dart';

enum _MessageAction { copy, edit, rewind, regenerate }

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
          title: 'Astra',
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
            const Text('Astra'),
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
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${sandbox.conversations.length}'),
                    _SandboxOverflowMenu(
                      key: ValueKey('sandbox-menu-${sandbox.id}'),
                      controller: controller,
                      sandbox: sandbox,
                    ),
                  ],
                ),
                onTap: () async {
                  await controller.selectSandbox(sandbox.id);
                  if (context.mounted) Navigator.of(context).pop();
                },
                onLongPress: () => _showSandboxLongPressActions(
                  context,
                  controller: controller,
                  sandbox: sandbox,
                ),
              ),
            _DrawerAction(
              icon: Icons.add_circle_outline,
              label: '新建沙盒',
              onTap: () => _openNewSandboxPanel(context, controller),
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
                trailing: _ConversationOverflowMenu(
                  key: ValueKey('conversation-menu-${conversation.id}'),
                  controller: controller,
                  conversation: conversation,
                ),
                onTap: () async {
                  await controller.selectConversation(conversation.id);
                  if (context.mounted) Navigator.of(context).pop();
                },
                onLongPress: () => _showConversationLongPressActions(
                  context,
                  controller: controller,
                  conversation: conversation,
                ),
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
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _DrawerShortcut(
                  icon: Icons.public_outlined,
                  title: '世界观',
                  onTap: () => _openPanel(
                    context,
                    controller: controller,
                    title: '世界观',
                    childBuilder: (_) => _WorldPanel(controller: controller),
                  ),
                ),
                _DrawerShortcut(
                  icon: Icons.groups_outlined,
                  title: '角色',
                  onTap: () => _openPanel(
                    context,
                    controller: controller,
                    title: '角色',
                    childBuilder: (_) =>
                        _CharactersPanel(controller: controller),
                  ),
                ),
                _DrawerShortcut(
                  icon: Icons.memory_outlined,
                  title: '记忆',
                  onTap: () => _openPanel(
                    context,
                    controller: controller,
                    title: '记忆',
                    childBuilder: (_) => _MemoryPanel(controller: controller),
                  ),
                ),
                _DrawerShortcut(
                  icon: Icons.auto_stories_outlined,
                  title: '小说',
                  onTap: () => _openPanel(
                    context,
                    controller: controller,
                    title: '小说',
                    childBuilder: (_) => _NovelPanel(controller: controller),
                  ),
                ),
                _DrawerShortcut(
                  icon: Icons.tune_outlined,
                  title: '设置',
                  onTap: () => _openPanel(
                    context,
                    controller: controller,
                    title: '设置',
                    childBuilder: (_) => _SettingsPanel(controller: controller),
                  ),
                ),
              ],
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
        if (controller.isCompressing)
          _CompressionProgressBanner(preview: controller.compressionPreview),
        Expanded(
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _dismissKeyboard(),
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
        ),
        _Composer(
          controller: controller,
          inputController: _inputController,
          pendingImages: _pendingImages,
          onPickImage: _pickImage,
          onRemoveImage: (path) => setState(() => _pendingImages.remove(path)),
          onOpenSettings: () => _openPanel(
            context,
            controller: controller,
            title: '对话设置',
            heightFactor: 0.62,
            childBuilder: (_) => _SettingsPanel(controller: controller),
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
    if (message.speakerId == null) {
      return null;
    }
    for (final character in controller.characters) {
      if (character.id == message.speakerId) return character;
    }
    return null;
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
                      tooltip: controller.config.supportsVision
                          ? '添加图片'
                          : '当前模型不支持图片识别',
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      onPressed:
                          controller.isLoading ||
                              !controller.config.supportsVision
                          ? null
                          : onPickImage,
                    ),
                    const SizedBox(height: 4),
                    Builder(
                      builder: (buttonContext) {
                        return _ComposerToolButton(
                          key: const ValueKey('speaker-switcher'),
                          tooltip:
                              '当前对话角色：${controller.activeCharacter?.name ?? '未选择'}',
                          icon: const Icon(Icons.switch_account),
                          onPressed: () async {
                            final selected = await _openSpeakerSheet(
                              context: buttonContext,
                              controller: controller,
                            );
                            if (selected == null) {
                              return;
                            }
                            if (selected == '__profile__') {
                              if (!buttonContext.mounted) return;
                              await _openParticipantDialog(
                                buttonContext,
                                controller: controller,
                                kind: _ParticipantKind.user,
                              );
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
                    enabled: !controller.isLoading && !controller.isCompressing,
                    controller: inputController,
                    minLines: 1,
                    maxLines: 3,
                    textInputAction: TextInputAction.newline,
                    onTapOutside: (_) => _dismissKeyboard(),
                    decoration: const InputDecoration(
                      hintText: '输入剧情、对白，或上传图片识别',
                      isDense: true,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _ComposerToolButton(
                tooltip:
                    '累计追踪 ${controller.totalTrackedTokens} tokens；当前上下文 ${controller.currentContextEstimateTokens} tokens；真实 API ${controller.realApiUsageTokens} tokens；本地估算 ${controller.estimatedUsageTokens} tokens',
                icon: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _formatCompactCount(controller.tokenDisplayCount),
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
                  onPressed: controller.isLoading
                      ? onCancel
                      : controller.isCompressing
                      ? null
                      : onSend,
                  icon: controller.isLoading
                      ? const Icon(Icons.stop)
                      : controller.isCompressing
                      ? const Icon(Icons.compress_outlined)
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

void _dismissKeyboard() {
  FocusManager.instance.primaryFocus?.unfocus();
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
                                    errorBuilder: (context, error, stackTrace) {
                                      return Container(
                                        width: 88,
                                        height: 88,
                                        alignment: Alignment.center,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.surfaceContainerHighest,
                                        child: Icon(
                                          Icons.broken_image_outlined,
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant,
                                        ),
                                      );
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (!isUser && message.reasoningContent.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: _ReasoningBlock(
                            content: message.reasoningContent,
                            initiallyCollapsed: message.reasoningCollapsed,
                            durationMs: message.reasoningDurationMs,
                          ),
                        ),
                      _MessageContent(
                        content: message.content.isEmpty
                            ? '正在生成...'
                            : message.content,
                      ),
                    ],
                  ),
                ),
                if (message.totalTokens != null && message.totalTokens! > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      message.usageEstimated
                          ? '估算 ${_formatCompactCount(message.totalTokens!)}'
                          : 'tokens ${_formatCompactCount(message.totalTokens!)}',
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
                          case _MessageAction.copy:
                            await Clipboard.setData(
                              ClipboardData(
                                text: [
                                  if (message.role == ChatRole.user)
                                    '${controller.userProfile.name}: ',
                                  message.content,
                                ].join(),
                              ),
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('已复制消息')),
                              );
                            }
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
                          value: _MessageAction.copy,
                          child: Text('复制'),
                        ),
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

class _ReasoningBlock extends StatefulWidget {
  const _ReasoningBlock({
    required this.content,
    required this.initiallyCollapsed,
    this.durationMs,
  });

  final String content;
  final bool initiallyCollapsed;
  final int? durationMs;

  @override
  State<_ReasoningBlock> createState() => _ReasoningBlockState();
}

class _ReasoningBlockState extends State<_ReasoningBlock> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = !widget.initiallyCollapsed;
  }

  @override
  void didUpdateWidget(covariant _ReasoningBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.initiallyCollapsed) {
      _expanded = true;
    } else if (!oldWidget.initiallyCollapsed && widget.initiallyCollapsed) {
      _expanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if ((widget.durationMs ?? 0) > 0)
                  Text(
                    _formatReasoningDuration(widget.durationMs!),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                SizedBox.square(
                  dimension: 28,
                  child: IconButton(
                    tooltip: _expanded ? '折叠思考' : '展开思考',
                    padding: EdgeInsets.zero,
                    iconSize: 16,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _expanded = !_expanded),
                    icon: Icon(
                      _expanded
                          ? Icons.keyboard_arrow_up
                          : Icons.psychology_alt_outlined,
                    ),
                  ),
                ),
              ],
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            child: _expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                    child: Text(
                      widget.content,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _MessageContent extends StatelessWidget {
  const _MessageContent({required this.content});

  final String content;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MarkdownBody(
      data: content,
      selectable: true,
      softLineBreak: true,
      styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
        p: theme.textTheme.bodyMedium,
        strong: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
        listBullet: theme.textTheme.bodyMedium,
        h1: theme.textTheme.titleLarge,
        h2: theme.textTheme.titleMedium,
        h3: theme.textTheme.titleSmall,
        blockquoteDecoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.5,
          ),
          borderRadius: BorderRadius.circular(6),
          border: Border(
            left: BorderSide(color: theme.colorScheme.outlineVariant, width: 3),
          ),
        ),
        code: theme.textTheme.bodySmall?.copyWith(
          fontFamily: 'monospace',
          backgroundColor: theme.colorScheme.surfaceContainerHighest,
        ),
        codeblockDecoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }
}

String _formatReasoningDuration(int milliseconds) {
  if (milliseconds < 1000) {
    return '${milliseconds}ms';
  }
  return '${(milliseconds / 1000).toStringAsFixed(1)}s';
}

class _WorldPanel extends StatefulWidget {
  const _WorldPanel({required this.controller});

  final NovelAgentController controller;

  @override
  State<_WorldPanel> createState() => _WorldPanelState();
}

class _WorldPanelState extends State<_WorldPanel> {
  final _scrollController = ScrollController();
  late final TextEditingController _title;
  late final TextEditingController _summary;
  late final TextEditingController _naturalBackground;
  late final TextEditingController _scene;
  late final TextEditingController _rules;
  late final TextEditingController _worldFacts;
  final _generatePrompt = TextEditingController();
  final _generatePromptFocus = FocusNode();
  final _generatePromptKey = GlobalKey();
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    final world = widget.controller.world;
    _title = TextEditingController(text: world.title);
    _summary = TextEditingController(text: world.summary);
    _naturalBackground = TextEditingController(text: world.narrativeBackground);
    _scene = TextEditingController(text: world.currentScene);
    _rules = TextEditingController(text: world.rules.join('\n'));
    _worldFacts = TextEditingController(
      text: world.stateLedger.facts.join('\n'),
    );
    _generatePromptFocus.addListener(_scrollPromptIntoView);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _title.dispose();
    _summary.dispose();
    _naturalBackground.dispose();
    _scene.dispose();
    _rules.dispose();
    _worldFacts.dispose();
    _generatePrompt.dispose();
    _generatePromptFocus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _WorldPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dirty) {
      _syncFromController();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: _SheetList(
            scrollController: _scrollController,
            children: [
              if (widget.controller.isLoading &&
                  widget.controller.scenarioPreview.isNotEmpty) ...[
                Container(
                  key: const ValueKey('scenario-stream-preview'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: SelectableText(
                    widget.controller.scenarioPreview,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _title,
                onChanged: (_) => _dirty = true,
                decoration: const InputDecoration(labelText: '世界名称'),
              ),
              const SizedBox(height: 14),
              Text('世界事实记忆', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('world-facts-field'),
                controller: _worldFacts,
                onChanged: (_) => _dirty = true,
                minLines: 3,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: '事实记忆，每行一条',
                  hintText: '例如：死亡不可复活 / 北墙已损坏 / 黑塔债务尚未偿还',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _summary,
                onChanged: (_) => _dirty = true,
                maxLines: 4,
                decoration: const InputDecoration(labelText: '世界摘要'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _naturalBackground,
                onChanged: (_) => _dirty = true,
                maxLines: 4,
                decoration: const InputDecoration(labelText: '自然背景'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _scene,
                onChanged: (_) => _dirty = true,
                maxLines: 3,
                decoration: const InputDecoration(labelText: '当前场景'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _rules,
                onChanged: (_) => _dirty = true,
                maxLines: 5,
                decoration: const InputDecoration(labelText: '硬规则，每行一条'),
              ),
              const SizedBox(height: 12),
              TextField(
                key: _generatePromptKey,
                controller: _generatePrompt,
                focusNode: _generatePromptFocus,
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
                              _dirty = false;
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
                              _dirty = false;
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
                    stateLedger: WorldStateLedger(
                      facts: _readLines(_worldFacts),
                    ),
                  ),
                );
                _dirty = false;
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
      _worldFacts.text = world.stateLedger.facts.join('\n');
      _dirty = false;
    });
  }

  List<String> _readLines(TextEditingController controller) {
    return controller.text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
  }

  void _scrollPromptIntoView() {
    if (!_generatePromptFocus.hasFocus) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _generatePromptKey.currentContext;
      if (context == null || !mounted) {
        return;
      }
      Scrollable.ensureVisible(
        context,
        alignment: 0.85,
        duration: const Duration(milliseconds: 180),
      );
    });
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
  final _chatLockedReason = TextEditingController();
  late final TextEditingController _userName;
  late final TextEditingController _userPersona;
  late final TextEditingController _userStatus;
  late final TextEditingController _userAssets;
  late final TextEditingController _userBackground;
  CharacterVisibility _visibility = CharacterVisibility.limited;
  bool _canChat = true;
  bool _dirty = false;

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
    _chatLockedReason.dispose();
    _userName.dispose();
    _userPersona.dispose();
    _userStatus.dispose();
    _userAssets.dispose();
    _userBackground.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _CharactersPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dirty) {
      _syncUserFieldsFromController();
    }
  }

  void _syncUserFieldsFromController() {
    final user = widget.controller.userProfile;
    setState(() {
      _userName.text = user.name;
      _userPersona.text = user.persona;
      _userStatus.text = user.status;
      _userAssets.text = user.assets;
      _userBackground.text = user.background;
      _dirty = false;
    });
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
                            [
                                  character.role,
                                  character.visibility.label,
                                  if (!character.canChat) '不可对话',
                                ]
                                .where((item) => item.trim().isNotEmpty)
                                .join(' · '),
                          ),
                          if (!character.canChat &&
                              character.chatLockedReason.trim().isNotEmpty)
                            Text(
                              character.chatLockedReason,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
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
                      tooltip: character.canChat
                          ? '设为发言角色'
                          : (character.chatLockedReason.trim().isEmpty
                                ? '当前不可直接对话'
                                : character.chatLockedReason),
                      onPressed: character.canChat
                          ? () => controller.selectActiveCharacter(character.id)
                          : null,
                      icon: Icon(
                        character.canChat
                            ? Icons.record_voice_over_outlined
                            : Icons.lock_outline,
                      ),
                    ),
                    IconButton(
                      tooltip: '归档角色',
                      onPressed: () async {
                        final confirmed = await _confirmDanger(
                          context,
                          title: '归档角色',
                          message:
                              '归档后角色不会显示在角色列表和切换列表中，可在已归档角色里恢复：${character.name}',
                        );
                        if (!confirmed) return;
                        await controller.archiveCharacter(character.id);
                      },
                      icon: const Icon(Icons.archive_outlined),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (controller.archivedCharacters.isNotEmpty) ...[
          const SizedBox(height: 6),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            leading: const Icon(Icons.inventory_2_outlined),
            title: const Text('已归档角色'),
            children: [
              for (final character in controller.archivedCharacters)
                ListTile(
                  dense: true,
                  leading: _Avatar(
                    path: character.avatarPath,
                    label: character.name,
                    size: 30,
                  ),
                  title: Text(character.name),
                  subtitle: Text(
                    character.role,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: TextButton.icon(
                    onPressed: () => controller.restoreCharacter(character.id),
                    icon: const Icon(Icons.restore_outlined),
                    label: const Text('恢复'),
                  ),
                ),
            ],
          ),
        ],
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
                  _syncUserFieldsFromController();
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
          onChanged: (_) => _dirty = true,
          decoration: const InputDecoration(labelText: '用户名字'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _userPersona,
          onChanged: (_) => _dirty = true,
          maxLines: 3,
          decoration: const InputDecoration(labelText: '用户人设'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _userStatus,
          onChanged: (_) => _dirty = true,
          maxLines: 2,
          decoration: const InputDecoration(labelText: '用户当前状态'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _userAssets,
          onChanged: (_) => _dirty = true,
          maxLines: 2,
          decoration: const InputDecoration(labelText: '用户资产/持有物'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _userBackground,
          onChanged: (_) => _dirty = true,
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
            _dirty = false;
          },
          icon: const Icon(Icons.save_outlined),
          label: const Text('保存用户设定'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _name,
          onChanged: (_) => _dirty = true,
          decoration: const InputDecoration(labelText: '角色姓名'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _role,
          onChanged: (_) => _dirty = true,
          decoration: const InputDecoration(labelText: '身份'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _voice,
          onChanged: (_) => _dirty = true,
          decoration: const InputDecoration(labelText: '语气'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _goal,
          onChanged: (_) => _dirty = true,
          decoration: const InputDecoration(labelText: '目标'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _status,
          onChanged: (_) => _dirty = true,
          decoration: const InputDecoration(labelText: '状态'),
        ),
        const SizedBox(height: 8),
        SegmentedButton<CharacterVisibility>(
          segments: [
            for (final value in CharacterVisibility.values)
              ButtonSegment(value: value, label: Text(value.label)),
          ],
          selected: {_visibility},
          onSelectionChanged: (value) => setState(() {
            _visibility = value.single;
            _dirty = true;
          }),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('可直接对话'),
          value: _canChat,
          onChanged: (value) => setState(() {
            _canChat = value;
            _dirty = true;
          }),
        ),
        if (!_canChat) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _chatLockedReason,
            onChanged: (_) => _dirty = true,
            decoration: const InputDecoration(
              labelText: '不可对话原因',
              hintText: '未见面 / 已死亡 / 距离过远 / 无法沟通',
            ),
          ),
        ],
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
                canChat: _canChat,
                chatLockedReason: _canChat ? '' : _chatLockedReason.text.trim(),
              ),
            ]);
            _name.clear();
            _role.clear();
            _voice.clear();
            _goal.clear();
            _status.clear();
            _chatLockedReason.clear();
            _visibility = CharacterVisibility.limited;
            _canChat = true;
            _dirty = false;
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
              child: Text(
                '估算上下文 ${_formatCompactCount(controller.estimatedContextTokens)} tokens',
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: controller.isCompressing || controller.isLoading
                  ? null
                  : () => _confirmCompress(context, controller),
              icon: const Icon(Icons.compress_outlined),
              label: Text(
                controller.isCompressing
                    ? '压缩中'
                    : controller.isLoading
                    ? '生成中'
                    : '压缩',
              ),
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
                      TextButton.icon(
                        onPressed: () async {
                          final confirmed = await _confirmDanger(
                            context,
                            title: '删除记忆',
                            message: '这会从长期记忆中真正删除，不能从归档恢复：${memory.text}',
                          );
                          if (!confirmed) return;
                          await controller.deleteMemory(memory.id);
                        },
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('删除'),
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

class _NovelPanel extends StatefulWidget {
  const _NovelPanel({required this.controller});

  final NovelAgentController controller;

  @override
  State<_NovelPanel> createState() => _NovelPanelState();
}

class _NovelPanelState extends State<_NovelPanel> {
  final _instruction = TextEditingController(text: '按主角视角生成下一章');
  bool _generating = false;

  @override
  void dispose() {
    _instruction.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chapters = widget.controller.currentConversation.novelChapters;
    return _SheetList(
      children: [
        TextField(
          key: const ValueKey('novel-chapter-instruction-field'),
          controller: _instruction,
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: '章节需求',
            hintText: '按主角视角生成下一章 / 补充上一章',
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                key: const ValueKey('generate-novel-chapter-button'),
                onPressed: _generating || widget.controller.isLoading
                    ? null
                    : _generateChapter,
                icon: _generating
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_stories_outlined),
                label: Text(_generating ? '生成中' : '生成章节'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              key: const ValueKey('rollback-novel-chapter-button'),
              tooltip: '回退最近章节',
              onPressed: chapters.isEmpty || _generating
                  ? null
                  : () async {
                      await widget.controller.rollbackLatestNovelChapter();
                      if (mounted) setState(() {});
                    },
              icon: const Icon(Icons.undo),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (chapters.isEmpty)
          Text('暂无章节。', style: Theme.of(context).textTheme.bodyMedium)
        else
          for (final chapter in chapters.reversed)
            Container(
              key: ValueKey('novel-chapter-${chapter.id}'),
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: _panelDecoration(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          chapter.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      Chip(
                        label: Text('v${chapter.revision}'),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  MarkdownBody(
                    data: chapter.content,
                    selectable: true,
                    softLineBreak: true,
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      tooltip: '复制章节',
                      onPressed: () => Clipboard.setData(
                        ClipboardData(
                          text: '# ${chapter.title}\n\n${chapter.content}',
                        ),
                      ),
                      icon: const Icon(Icons.copy),
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Future<void> _generateChapter() async {
    setState(() => _generating = true);
    try {
      await widget.controller.generateNovelChapter(
        instruction: _instruction.text,
      );
    } finally {
      if (mounted) {
        setState(() => _generating = false);
      }
    }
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
  late final TextEditingController _maxTokensInput;
  late final TextEditingController _summaryThresholdInput;
  late String _activeProviderId;
  late double _temperature;
  late double _topP;
  late double _maxTokens;
  late double _contextLimit;
  late double _summaryThreshold;
  late bool _stream;
  late bool _supportsVision;
  late bool _reasoningEnabled;
  late String _reasoningEffort;
  late Map<String, ProviderProfile> _cachedProfiles;
  bool _showApiKey = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    final config = widget.controller.config;
    _cachedProfiles = Map<String, ProviderProfile>.from(
      config.providerProfiles,
    );
    _activeProviderId = config.activeProviderId;
    final profile = config.profileFor(_activeProviderId);
    _baseUrl = TextEditingController(text: profile.baseUrl);
    _apiKey = TextEditingController(text: profile.apiKey);
    _model = TextEditingController(text: profile.model);
    _summaryModel = TextEditingController(text: profile.summaryModel);
    _maxTokensInput = TextEditingController(text: config.maxTokens.toString());
    _summaryThresholdInput = TextEditingController(
      text: _formatCompactCount(config.summaryThresholdTokens),
    );
    _temperature = config.temperature;
    _topP = config.topP;
    _maxTokens = config.maxTokens.toDouble();
    _contextLimit = config.contextMessageLimit.toDouble();
    _summaryThreshold = config.summaryThresholdTokens.toDouble();
    _stream = config.stream;
    _supportsVision = profile.supportsVision;
    _reasoningEnabled = profile.reasoningEnabled;
    _reasoningEffort = profile.reasoningEffort;
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _apiKey.dispose();
    _model.dispose();
    _summaryModel.dispose();
    _maxTokensInput.dispose();
    _summaryThresholdInput.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _SettingsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_dirty) {
      return;
    }
    final current = widget.controller.config;
    _activeProviderId = current.activeProviderId;
    final profile = current.profileFor(_activeProviderId);
    _baseUrl.text = profile.baseUrl;
    _apiKey.text = profile.apiKey;
    _model.text = profile.model;
    _summaryModel.text = profile.summaryModel;
    _maxTokensInput.text = current.maxTokens.toString();
    _summaryThresholdInput.text = _formatCompactCount(
      current.summaryThresholdTokens,
    );
    _temperature = current.temperature;
    _topP = current.topP;
    _maxTokens = current.maxTokens.toDouble();
    _contextLimit = current.contextMessageLimit.toDouble();
    _summaryThreshold = current.summaryThresholdTokens.toDouble();
    _stream = current.stream;
    _supportsVision = profile.supportsVision;
    _reasoningEnabled = profile.reasoningEnabled;
    _reasoningEffort = profile.reasoningEffort;
    _cachedProfiles = Map<String, ProviderProfile>.from(
      current.providerProfiles,
    );
  }

  @override
  Widget build(BuildContext context) {
    return _SheetList(
      children: [
        SwitchListTile(
          value: _stream,
          onChanged: (value) => setState(() {
            _stream = value;
            _dirty = true;
          }),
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
          max: 200,
          divisions: 201,
          onChanged: (v) => setState(() {
            _contextLimit = v.roundToDouble();
            _dirty = true;
          }),
        ),
        _NumberSlider(
          icon: Icons.thermostat_outlined,
          label: 'temperature ${_temperature.toStringAsFixed(2)}',
          value: _temperature,
          min: 0,
          max: 2,
          divisions: 40,
          onChanged: (v) => setState(() {
            _temperature = v;
            _dirty = true;
          }),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: _NumberSlider(
                icon: Icons.compress_outlined,
                label:
                    '总结门限 ${_formatCompactCount(_summaryThreshold.round())} tokens',
                value: _summaryThreshold,
                min: 20000,
                max: 200000,
                divisions: 18,
                onChanged: (v) => setState(() {
                  _summaryThreshold = v;
                  _summaryThresholdInput.text = _formatCompactCount(v.round());
                  _dirty = true;
                }),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 92,
              child: TextField(
                key: const ValueKey('summary-threshold-field'),
                controller: _summaryThresholdInput,
                keyboardType: TextInputType.text,
                decoration: const InputDecoration(
                  labelText: '门限',
                  hintText: '70k',
                  isDense: true,
                ),
                onChanged: (value) {
                  final parsed = _parseCompactCount(value);
                  if (parsed != null) {
                    setState(() {
                      _summaryThreshold = parsed
                          .clamp(1000, 1000000)
                          .toDouble();
                      _dirty = true;
                    });
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const ValueKey('settings-save-button'),
          onPressed: _saveConfig,
          icon: const Icon(Icons.save_outlined),
          label: const Text('保存设置'),
        ),
        ExpansionTile(
          key: const ValueKey('advanced-provider-settings'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          leading: const Icon(Icons.tune_outlined),
          title: const Text('高级参数'),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _ProviderChoiceChip(
                    key: const ValueKey('provider-preset-openai'),
                    id: 'openai',
                    label: 'OpenAI',
                    icon: Icons.auto_awesome,
                    selected: _activeProviderId == 'openai',
                    onSelected: _selectProvider,
                  ),
                  _ProviderChoiceChip(
                    key: const ValueKey('provider-preset-grok'),
                    id: 'grok',
                    label: 'Grok',
                    icon: Icons.bolt_outlined,
                    selected: _activeProviderId == 'grok',
                    onSelected: _selectProvider,
                  ),
                  _ProviderChoiceChip(
                    key: const ValueKey('provider-preset-gemini'),
                    id: 'gemini',
                    label: 'Gemini',
                    icon: Icons.diamond_outlined,
                    selected: _activeProviderId == 'gemini',
                    onSelected: _selectProvider,
                  ),
                  _ProviderChoiceChip(
                    key: const ValueKey('provider-preset-deepseek'),
                    id: 'deepseek',
                    label: 'DeepSeek',
                    icon: Icons.notes_outlined,
                    selected: _activeProviderId == 'deepseek',
                    onSelected: _selectProvider,
                  ),
                ],
              ),
            ),
            if (_activeProviderId == 'deepseek') ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _ModelPresetChip(
                      key: const ValueKey('model-preset-deepseek-chat'),
                      label: 'V4 Flash',
                      model: 'deepseek-chat',
                      selected: _model.text.trim() == 'deepseek-chat',
                      onSelected: (model) {
                        _applyModelPreset(model);
                        setState(() {
                          _reasoningEnabled = true;
                          _dirty = true;
                        });
                      },
                    ),
                    _ModelPresetChip(
                      key: const ValueKey('model-preset-deepseek-reasoner'),
                      label: 'V4 Pro',
                      model: 'deepseek-reasoner',
                      selected: _model.text.trim() == 'deepseek-reasoner',
                      onSelected: (model) {
                        _applyModelPreset(model);
                        setState(() {
                          _reasoningEnabled = true;
                          _dirty = true;
                        });
                      },
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                key: const ValueKey('provider-save-button-top'),
                onPressed: _saveConfig,
                icon: const Icon(Icons.save_outlined),
                label: const Text('保存设置'),
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const ValueKey('provider-vision-switch'),
              value: _supportsVision,
              onChanged: (value) => setState(() {
                _supportsVision = value;
                _dirty = true;
              }),
              dense: true,
              visualDensity: VisualDensity.compact,
              contentPadding: EdgeInsets.zero,
              title: const Text('支持图片识别'),
              subtitle: Text(
                _supportsVision ? '上传图片会随请求发送给当前模型' : 'Deepseek 默认不支持图片识别',
              ),
            ),
            SwitchListTile(
              key: const ValueKey('provider-reasoning-switch'),
              value: _reasoningEnabled,
              onChanged: (value) => setState(() {
                _reasoningEnabled = value;
                _dirty = true;
              }),
              dense: true,
              visualDensity: VisualDensity.compact,
              contentPadding: EdgeInsets.zero,
              title: const Text('思考模式'),
              subtitle: const Text('Reasoner 模型会显示思考过程并统计耗时'),
            ),
            SegmentedButton<String>(
              key: const ValueKey('provider-reasoning-effort'),
              segments: const [
                ButtonSegment(value: 'low', label: Text('低')),
                ButtonSegment(value: 'medium', label: Text('中')),
                ButtonSegment(value: 'high', label: Text('高')),
              ],
              selected: {_reasoningEffort},
              onSelectionChanged: _reasoningEnabled
                  ? (value) => setState(() {
                      _reasoningEffort = value.single;
                      _dirty = true;
                    })
                  : null,
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('provider-base-url-field'),
              controller: _baseUrl,
              onChanged: (_) => _dirty = true,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
              minLines: 1,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: '${_providerEnvPrefix(_activeProviderId)}_BASE_URL',
                helperText: '${_providerLabel(_activeProviderId)} 独立请求地址',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('provider-api-key-field'),
              controller: _apiKey,
              onChanged: (_) => _dirty = true,
              obscureText: !_showApiKey,
              enableSuggestions: false,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              minLines: 1,
              maxLines: 1,
              decoration: InputDecoration(
                labelText: '${_providerEnvPrefix(_activeProviderId)}_API_KEY',
                helperText: _showApiKey ? '正在显示真实密钥' : '默认隐藏',
                isDense: true,
                suffixIcon: IconButton(
                  tooltip: _showApiKey ? '隐藏 API Key' : '显示 API Key',
                  onPressed: () => setState(() {
                    _showApiKey = !_showApiKey;
                    _dirty = true;
                  }),
                  icon: Icon(
                    _showApiKey
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('provider-model-field'),
              controller: _model,
              onChanged: (_) => _dirty = true,
              decoration: const InputDecoration(
                labelText: '对话模型',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('provider-summary-model-field'),
              controller: _summaryModel,
              onChanged: (_) => _dirty = true,
              decoration: const InputDecoration(
                labelText: '总结模型',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            _NumberSlider(
              icon: Icons.scatter_plot_outlined,
              label: 'top_p ${_topP.toStringAsFixed(2)}',
              value: _topP,
              min: 0,
              max: 1,
              divisions: 20,
              onChanged: (v) => setState(() {
                _topP = v;
                _dirty = true;
              }),
            ),
            _NumberSlider(
              icon: Icons.data_object,
              label: 'max_tokens ${_formatCompactCount(_maxTokens.round())}',
              value: _maxTokens,
              min: 256,
              max: 262144,
              divisions: 64,
              onChanged: (v) => setState(() {
                _maxTokens = v;
                _maxTokensInput.text = v.round().toString();
                _dirty = true;
              }),
            ),
            TextField(
              key: const ValueKey('provider-max-tokens-field'),
              controller: _maxTokensInput,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'max_tokens 手写',
                helperText: '最高 262144',
                isDense: true,
              ),
              onChanged: (value) {
                final parsed = int.tryParse(value.trim());
                if (parsed != null) {
                  setState(() {
                    _maxTokens = parsed.clamp(256, 262144).toDouble();
                    _dirty = true;
                  });
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const ValueKey('provider-save-button'),
          onPressed: _saveConfig,
          icon: const Icon(Icons.save_outlined),
          label: const Text('保存设置'),
        ),
      ],
    );
  }

  Future<void> _saveConfig() async {
    final maxTokens = _readMaxTokens();
    final summaryThreshold = _readSummaryThreshold();
    _cacheCurrentProfile();
    final providerProfiles = Map<String, ProviderProfile>.from(_cachedProfiles)
      ..[_activeProviderId] = ProviderProfile(
        id: _activeProviderId,
        baseUrl: _baseUrl.text.trim(),
        apiKey: _apiKey.text.trim(),
        model: _model.text.trim(),
        supportsVision: _supportsVision,
        summaryModel: _summaryModel.text.trim(),
        reasoningEnabled: _reasoningEnabled,
        reasoningEffort: _reasoningEffort,
      );
    await widget.controller.updateProviderConfig(
      widget.controller.config.copyWith(
        activeProviderId: _activeProviderId,
        providerProfiles: providerProfiles,
        baseUrl: _baseUrl.text.trim(),
        apiKey: _apiKey.text.trim(),
        model: _model.text.trim(),
        supportsVision: _supportsVision,
        summaryModel: _summaryModel.text.trim(),
        temperature: _temperature,
        topP: _topP,
        maxTokens: maxTokens,
        contextMessageLimit: _contextLimit.round(),
        summaryThresholdTokens: summaryThreshold,
        stream: _stream,
        reasoningEnabled: _reasoningEnabled,
        reasoningEffort: _reasoningEffort,
      ),
    );
    _dirty = false;
    if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  int _readMaxTokens() {
    final parsed = int.tryParse(_maxTokensInput.text.trim());
    return (parsed ?? _maxTokens.round()).clamp(256, 262144).toInt();
  }

  int _readSummaryThreshold() {
    final parsed = _parseCompactCount(_summaryThresholdInput.text.trim());
    return (parsed ?? _summaryThreshold.round()).clamp(1000, 1000000).toInt();
  }

  void _selectProvider(String id) {
    _cacheCurrentProfile();
    final profile = widget.controller.config
        .copyWith(providerProfiles: _cachedProfiles)
        .profileFor(id);
    setState(() {
      _activeProviderId = id;
      _baseUrl.text = profile.baseUrl;
      _apiKey.text = profile.apiKey;
      _model.text = profile.model;
      _summaryModel.text = profile.summaryModel;
      _supportsVision = profile.supportsVision;
      _reasoningEnabled = profile.reasoningEnabled;
      _reasoningEffort = profile.reasoningEffort;
      _dirty = true;
    });
  }

  void _cacheCurrentProfile() {
    _cachedProfiles = Map<String, ProviderProfile>.from(_cachedProfiles)
      ..[_activeProviderId] = ProviderProfile(
        id: _activeProviderId,
        baseUrl: _baseUrl.text.trim(),
        apiKey: _apiKey.text.trim(),
        model: _model.text.trim(),
        supportsVision: _supportsVision,
        summaryModel: _summaryModel.text.trim(),
        reasoningEnabled: _reasoningEnabled,
        reasoningEffort: _reasoningEffort,
      );
  }

  void _applyModelPreset(String model) {
    setState(() {
      _model.text = model;
      _dirty = true;
    });
  }
}

String _providerLabel(String id) {
  return switch (id) {
    'deepseek' => 'DeepSeek',
    'grok' => 'Grok',
    'gemini' => 'Gemini',
    _ => 'OpenAI',
  };
}

String _providerEnvPrefix(String id) {
  return switch (id) {
    'deepseek' => 'DEEPSEEK',
    'grok' => 'GROK',
    'gemini' => 'GEMINI',
    _ => 'OPENAI',
  };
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

class _ProviderChoiceChip extends StatelessWidget {
  const _ProviderChoiceChip({
    super.key,
    required this.id,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onSelected,
  });

  final String id;
  final String label;
  final IconData icon;
  final bool selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      avatar: Icon(icon, size: 18),
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(id),
    );
  }
}

class _ModelPresetChip extends StatelessWidget {
  const _ModelPresetChip({
    super.key,
    required this.label,
    required this.model,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final String model;
  final bool selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(model),
    );
  }
}

String _formatCompactCount(int value) {
  if (value >= 1000000) {
    return '${(value / 1000000).toStringAsFixed(1)}M';
  }
  if (value >= 1000) {
    final compact = value / 1000;
    final text = compact >= 10
        ? compact.toStringAsFixed(0)
        : compact.toStringAsFixed(1);
    return '${text.replaceFirst(RegExp(r'\.0$'), '')}k';
  }
  return value.toString();
}

int? _parseCompactCount(String value) {
  final normalized = value.trim().toLowerCase().replaceAll(' ', '');
  if (normalized.isEmpty) {
    return null;
  }
  final match = RegExp(r'^(\d+(?:\.\d+)?)([km]?)$').firstMatch(normalized);
  if (match == null) {
    return int.tryParse(normalized);
  }
  final number = double.tryParse(match.group(1)!);
  if (number == null) {
    return null;
  }
  final suffix = match.group(2)!;
  final multiplier = switch (suffix) {
    'm' => 1000000,
    'k' => 1000,
    _ => 1,
  };
  return (number * multiplier).round();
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
      return FractionallySizedBox(
        key: const ValueKey('speaker-switcher-sheet'),
        heightFactor: 0.46,
        child: SafeArea(
          child: AnimatedBuilder(
            animation: controller,
            builder: (context, _) {
              final participants = controller.characters;
              return ListView(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '选择对话角色',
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
                    title: const Text('我的资料'),
                    subtitle: Text(
                      controller.userProfile.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => Navigator.of(context).pop('__profile__'),
                  ),
                  for (final item in participants)
                    ListTile(
                      dense: true,
                      enabled: item.canChat,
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
                        item.canChat
                            ? '${item.role} · ${item.visibility.label}'
                            : (item.chatLockedReason.trim().isEmpty
                                  ? '${item.role} · 不可对话'
                                  : item.chatLockedReason),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: item.canChat
                          ? controller.activeCharacterId == item.id
                                ? const Icon(Icons.check, size: 18)
                                : null
                          : const Icon(Icons.lock_outline, size: 18),
                      onTap: item.canChat
                          ? () => Navigator.of(context).pop(item.id)
                          : null,
                    ),
                ],
              );
            },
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
              '进入 ${controller.world.compactTitle}',
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              controller.world.currentScene.isEmpty
                  ? controller.world.summary
                  : controller.world.currentScene,
              textAlign: TextAlign.center,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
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
    final scheme = Theme.of(context).colorScheme;
    return ActionChip(
      key: const ValueKey('model-chip'),
      avatar: Icon(
        controller.config.reasoningEnabled ? Icons.psychology_alt : Icons.bolt,
        size: 15,
      ),
      label: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            controller.config.model,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(
            _providerLabel(controller.config.activeProviderId),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: scheme.onSecondaryContainer,
            ),
          ),
        ],
      ),
      backgroundColor: scheme.secondaryContainer,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onPressed: () => _openQuickModelSheet(context, controller),
    );
  }
}

Future<void> _openQuickModelSheet(
  BuildContext context,
  NovelAgentController controller,
) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => _QuickModelSheet(controller: controller),
  );
}

class _QuickModelSheet extends StatefulWidget {
  const _QuickModelSheet({required this.controller});

  final NovelAgentController controller;

  @override
  State<_QuickModelSheet> createState() => _QuickModelSheetState();
}

class _QuickModelSheetState extends State<_QuickModelSheet> {
  late ProviderConfig _config;
  late String _activeProviderId;
  late ProviderProfile _activeProfile;
  late String _model;
  late bool _reasoningEnabled;
  late String _reasoningEffort;
  late final TextEditingController _modelController;

  @override
  void initState() {
    super.initState();
    _config = widget.controller.config;
    _activeProviderId = _config.activeProviderId;
    _activeProfile = _config.profileFor(_activeProviderId);
    _model = _activeProfile.model;
    _reasoningEnabled = _activeProfile.reasoningEnabled;
    _reasoningEffort = _activeProfile.reasoningEffort;
    _modelController = TextEditingController(text: _model);
  }

  @override
  void dispose() {
    _modelController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _QuickModelSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    final current = widget.controller.config;
    if (current == _config) {
      return;
    }
    _config = current;
    _activeProviderId = current.activeProviderId;
    _activeProfile = current.profileFor(_activeProviderId);
    _model = _activeProfile.model;
    _modelController.text = _model;
    _reasoningEnabled = _activeProfile.reasoningEnabled;
    _reasoningEffort = _activeProfile.reasoningEffort;
  }

  void _selectProvider(String id) {
    final currentProfile = _activeProfile.copyWith(
      model: _model,
      reasoningEnabled: _reasoningEnabled,
      reasoningEffort: _reasoningEffort,
    );
    final profiles = Map<String, ProviderProfile>.from(_config.providerProfiles)
      ..[_activeProviderId] = currentProfile;
    _config = _config.copyWith(providerProfiles: profiles);
    _activeProviderId = id;
    _activeProfile = _config.profileFor(id);
    _model = _activeProfile.model;
    _modelController.text = _model;
    _reasoningEnabled = _activeProfile.reasoningEnabled;
    _reasoningEffort = _activeProfile.reasoningEffort;
  }

  Future<void> _save() async {
    final profiles = Map<String, ProviderProfile>.from(_config.providerProfiles)
      ..[_activeProviderId] = _activeProfile.copyWith(
        model: _model,
        reasoningEnabled: _reasoningEnabled,
        reasoningEffort: _reasoningEffort,
      );
    final nextProfile = profiles[_activeProviderId]!;
    await widget.controller.updateProviderConfig(
      _config.copyWith(
        activeProviderId: _activeProviderId,
        providerProfiles: profiles,
        baseUrl: nextProfile.baseUrl,
        apiKey: nextProfile.apiKey,
        model: nextProfile.model,
        supportsVision: nextProfile.supportsVision,
        summaryModel: nextProfile.summaryModel,
        reasoningEnabled: nextProfile.reasoningEnabled,
        reasoningEffort: nextProfile.reasoningEffort,
      ),
    );
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        16 + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '模型',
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
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final item in const [
                ('openai', 'OpenAI', Icons.auto_awesome),
                ('deepseek', 'DeepSeek', Icons.notes_outlined),
                ('grok', 'Grok', Icons.bolt_outlined),
                ('gemini', 'Gemini', Icons.diamond_outlined),
              ])
                _ProviderChoiceChip(
                  key: ValueKey('quick-provider-${item.$1}'),
                  id: item.$1,
                  label: item.$2,
                  icon: item.$3,
                  selected: _activeProviderId == item.$1,
                  onSelected: (id) => setState(() => _selectProvider(id)),
                ),
            ],
          ),
          if (_activeProviderId == 'deepseek') ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _ModelPresetChip(
                  key: const ValueKey('quick-model-deepseek-chat'),
                  label: 'V4 Flash',
                  model: 'deepseek-chat',
                  selected: _model == 'deepseek-chat',
                  onSelected: (value) => setState(() {
                    _model = value;
                    _modelController.text = value;
                    _reasoningEnabled = true;
                  }),
                ),
                _ModelPresetChip(
                  key: const ValueKey('quick-model-deepseek-reasoner'),
                  label: 'V4 Pro',
                  model: 'deepseek-reasoner',
                  selected: _model == 'deepseek-reasoner',
                  onSelected: (value) => setState(() {
                    _model = value;
                    _modelController.text = value;
                    _reasoningEnabled = true;
                  }),
                ),
              ],
            ),
          ],
          if (_activeProviderId == 'openai') ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final preset in const [
                  ('quick-model-gpt-fast', 'GPT 快速', 'gpt-5.5-none-fast'),
                  ('quick-model-gpt-think', 'GPT 思考', 'gpt-5.5-extra-high-fast'),
                  ('quick-model-gemini-pro', 'Gemini Pro', 'gemini-3.1-pro'),
                  ('quick-model-gemini-flash', 'Gemini Flash', 'gemini-3.5-flash'),
                  ('quick-model-grok', 'Grok', 'grok-4.3'),
                ])
                  _ModelPresetChip(
                    key: ValueKey(preset.$1),
                    label: preset.$2,
                    model: preset.$3,
                    selected: _model == preset.$3,
                    onSelected: (value) => setState(() {
                      _model = value;
                      _modelController.text = value;
                    }),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('quick-model-custom-field'),
            controller: _modelController,
            decoration: const InputDecoration(
              labelText: '模型 ID',
              isDense: true,
            ),
            onChanged: (value) => _model = value.trim(),
          ),
          SwitchListTile(
            key: const ValueKey('quick-reasoning-switch'),
            value: _reasoningEnabled,
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('思考模式'),
            subtitle: const Text('显示思考内容和耗时'),
            onChanged: (value) => setState(() => _reasoningEnabled = value),
          ),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'low', label: Text('低')),
              ButtonSegment(value: 'medium', label: Text('中')),
              ButtonSegment(value: 'high', label: Text('高')),
            ],
            selected: {_reasoningEffort},
            onSelectionChanged: _reasoningEnabled
                ? (value) => setState(() => _reasoningEffort = value.single)
                : null,
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('quick-model-save'),
              onPressed: _save,
              icon: const Icon(Icons.done),
              label: const Text('应用'),
            ),
          ),
        ],
      ),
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
    this.onLongPress,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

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
      onLongPress: onLongPress,
    );
  }
}

class _DrawerShortcut extends StatelessWidget {
  const _DrawerShortcut({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 82,
      height: 54,
      child: Material(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: colorScheme.primary),
                const SizedBox(height: 3),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SandboxOverflowMenu extends StatelessWidget {
  const _SandboxOverflowMenu({
    super.key,
    required this.controller,
    required this.sandbox,
  });

  final NovelAgentController controller;
  final Sandbox sandbox;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: '沙盒操作',
      icon: const Icon(Icons.more_horiz, size: 18),
      padding: EdgeInsets.zero,
      itemBuilder: (context) => const [
        PopupMenuItem(value: 'rename', child: Text('重命名')),
        PopupMenuItem(value: 'delete', child: Text('删除沙盒')),
      ],
      onSelected: (value) async {
        if (value == 'rename') {
          final name = await _askName(
            context,
            title: '重命名沙盒',
            hint: sandbox.name,
            initialValue: sandbox.name,
          );
          if (name != null) {
            await controller.updateSandbox(sandbox.id, name: name);
          }
          return;
        }
        if (value == 'delete') {
          final confirmed = await _confirmDanger(
            context,
            title: '删除沙盒',
            message: sandbox.name,
          );
          if (confirmed) {
            await controller.deleteSandbox(sandbox.id);
          }
        }
      },
    );
  }
}

Future<void> _showSandboxLongPressActions(
  BuildContext context, {
  required NovelAgentController controller,
  required Sandbox sandbox,
}) {
  return _showRenameDeleteActions(
    context,
    title: sandbox.name,
    renameLabel: '重命名沙盒',
    deleteLabel: '删除沙盒',
    onRename: () async {
      final name = await _askName(
        context,
        title: '重命名沙盒',
        hint: sandbox.name,
        initialValue: sandbox.name,
      );
      if (name != null) {
        await controller.updateSandbox(sandbox.id, name: name);
      }
    },
    onDelete: () async {
      final confirmed = await _confirmDanger(
        context,
        title: '删除沙盒',
        message: sandbox.name,
      );
      if (confirmed) {
        await controller.deleteSandbox(sandbox.id);
      }
    },
  );
}

class _ConversationOverflowMenu extends StatelessWidget {
  const _ConversationOverflowMenu({
    super.key,
    required this.controller,
    required this.conversation,
  });

  final NovelAgentController controller;
  final Conversation conversation;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: '对话操作',
      icon: const Icon(Icons.more_horiz, size: 18),
      padding: EdgeInsets.zero,
      itemBuilder: (context) => const [
        PopupMenuItem(value: 'rename', child: Text('重命名')),
        PopupMenuItem(value: 'export-md', child: Text('导出 MD')),
        PopupMenuItem(value: 'export-json', child: Text('导出 JSON')),
        PopupMenuItem(value: 'delete', child: Text('删除对话')),
      ],
      onSelected: (value) async {
        if (value == 'rename') {
          final name = await _askName(
            context,
            title: '重命名对话',
            hint: conversation.name,
            initialValue: conversation.name,
          );
          if (name != null) {
            await controller.updateConversation(conversation.id, name: name);
          }
          return;
        }
        if (value == 'export-md' || value == 'export-json') {
          await controller.selectConversation(conversation.id);
          if (!context.mounted) return;
          final export = controller.exportConversation(
            format: value == 'export-json'
                ? ConversationExportFormat.json
                : ConversationExportFormat.markdown,
          );
          await _showConversationExport(context, export);
          return;
        }
        if (value == 'delete') {
          final confirmed = await _confirmDanger(
            context,
            title: '删除对话',
            message: conversation.name,
          );
          if (confirmed) {
            await controller.deleteConversation(conversation.id);
          }
        }
      },
    );
  }
}

Future<void> _showConversationLongPressActions(
  BuildContext context, {
  required NovelAgentController controller,
  required Conversation conversation,
}) {
  return _showRenameDeleteActions(
    context,
    title: conversation.name,
    renameLabel: '重命名对话',
    deleteLabel: '删除对话',
    onRename: () async {
      final name = await _askName(
        context,
        title: '重命名对话',
        hint: conversation.name,
        initialValue: conversation.name,
      );
      if (name != null) {
        await controller.updateConversation(conversation.id, name: name);
      }
    },
    onDelete: () async {
      final confirmed = await _confirmDanger(
        context,
        title: '删除对话',
        message: conversation.name,
      );
      if (confirmed) {
        await controller.deleteConversation(conversation.id);
      }
    },
  );
}

Future<void> _showRenameDeleteActions(
  BuildContext context, {
  required String title,
  required String renameLabel,
  required String deleteLabel,
  required Future<void> Function() onRename,
  required Future<void> Function() onDelete,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: ListTile(
                      title: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(renameLabel),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await onRename();
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: Text(deleteLabel),
                textColor: Theme.of(sheetContext).colorScheme.error,
                iconColor: Theme.of(sheetContext).colorScheme.error,
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await onDelete();
                },
              ),
            ],
          ),
        ),
      );
    },
  );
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
  const _SheetList({required this.children, this.scrollController});

  final List<Widget> children;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    return ListView(
      controller: scrollController,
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
  var characterId = character?.id;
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
  final chatLockedReasonController = TextEditingController(
    text: character?.chatLockedReason ?? '',
  );
  var avatarPath = kind == _ParticipantKind.user
      ? user.avatarPath
      : character!.avatarPath;
  var visibility = character?.visibility ?? CharacterVisibility.limited;
  var canChat = character?.canChat ?? true;
  final visibleMemoryIds = <String>{...?character?.visibleMemoryIds};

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
      return;
    }

    final currentCharacter = controller.characters.firstWhere(
      (item) => item.id == characterId,
      orElse: () => character!,
    );
    final next = currentCharacter.copyWith(
      name: nameController.text.trim(),
      role: personaOrRoleController.text.trim(),
      status: statusController.text.trim(),
      voice: assetsOrVoiceController.text.trim(),
      goal: backgroundOrGoalController.text.trim(),
      avatarPath: avatarPath,
      visibility: visibility,
      visibleMemoryIds: visibleMemoryIds.toList(),
      canChat: canChat,
      chatLockedReason: canChat ? '' : chatLockedReasonController.text.trim(),
    );
    await controller.updateCharacters([
      for (final item in controller.characters)
        if (item.id == next.id) next else item,
    ]);
    if (selectSpeaker) {
      controller.selectActiveCharacter(next.id);
    }
  }

  await showDialog<void>(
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
                          if (kind == _ParticipantKind.character)
                            AnimatedBuilder(
                              animation: controller,
                              builder: (context, _) {
                                final groupedMemories = controller
                                    .visibleMemoriesByLayerForCharacter(
                                      character?.id,
                                    );
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '分层记忆',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleMedium,
                                    ),
                                    const SizedBox(height: 6),
                                    if (groupedMemories.values.every(
                                      (items) => items.isEmpty,
                                    ))
                                      Text(
                                        '暂无已确认记忆。',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      )
                                    else
                                      for (final layer in MemoryLayer.values)
                                        if (groupedMemories[layer]!.isNotEmpty)
                                          _CharacterMemoryLayerSection(
                                            layer: layer,
                                            memories: groupedMemories[layer]!,
                                            visibleMemoryIds: visibleMemoryIds,
                                            onToggle: (memory, checked) {
                                              setModalState(() {
                                                if (checked) {
                                                  visibleMemoryIds.add(
                                                    memory.id,
                                                  );
                                                } else {
                                                  visibleMemoryIds.remove(
                                                    memory.id,
                                                  );
                                                }
                                              });
                                            },
                                            onDelete: (memory) async {
                                              visibleMemoryIds.remove(
                                                memory.id,
                                              );
                                              await controller.deleteMemory(
                                                memory.id,
                                              );
                                              setModalState(() {});
                                            },
                                          ),
                                    const Divider(height: 22),
                                  ],
                                );
                              },
                            ),
                          TextField(
                            controller: nameController,
                            onChanged: (_) => setModalState(() {}),
                            decoration: const InputDecoration(labelText: '名字'),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: personaOrRoleController,
                            onChanged: (_) => setModalState(() {}),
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
                            onChanged: (_) => setModalState(() {}),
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
                            onChanged: (_) => setModalState(() {}),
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
                            onChanged: (_) => setModalState(() {}),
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
                            const SizedBox(height: 10),
                            SwitchListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: const Text('可直接对话'),
                              value: canChat,
                              onChanged: (value) =>
                                  setModalState(() => canChat = value),
                            ),
                            if (!canChat) ...[
                              const SizedBox(height: 10),
                              TextField(
                                controller: chatLockedReasonController,
                                maxLines: 2,
                                decoration: const InputDecoration(
                                  labelText: '不可对话原因',
                                  hintText: '未见面 / 已死亡 / 距离过远 / 无法沟通',
                                ),
                              ),
                            ],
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
                            onPressed: () async {
                              await save(selectSpeaker: false);
                              if (dialogContext.mounted) {
                                Navigator.of(dialogContext).pop();
                              }
                            },
                            icon: const Icon(Icons.save_outlined),
                            label: const Text('保存'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed:
                                kind == _ParticipantKind.character && !canChat
                                ? null
                                : () async {
                                    await save(selectSpeaker: true);
                                    if (dialogContext.mounted) {
                                      Navigator.of(dialogContext).pop();
                                    }
                                  },
                            icon: const Icon(Icons.record_voice_over_outlined),
                            label: Text(
                              kind == _ParticipantKind.user
                                  ? '保存我的资料'
                                  : '保存并切换到此角色',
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
}

class _CharacterMemoryLayerSection extends StatelessWidget {
  const _CharacterMemoryLayerSection({
    required this.layer,
    required this.memories,
    required this.visibleMemoryIds,
    required this.onToggle,
    required this.onDelete,
  });

  final MemoryLayer layer;
  final List<MemoryItem> memories;
  final Set<String> visibleMemoryIds;
  final void Function(MemoryItem memory, bool checked) onToggle;
  final Future<void> Function(MemoryItem memory) onDelete;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 6, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      layer.label,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  Text(
                    '${memories.length}',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              for (final memory in memories)
                ListTile(
                  dense: true,
                  minLeadingWidth: 24,
                  contentPadding: EdgeInsets.zero,
                  leading: Checkbox(
                    key: ValueKey('character-visible-memory-${memory.id}'),
                    value: visibleMemoryIds.contains(memory.id),
                    onChanged: (checked) => onToggle(memory, checked ?? false),
                  ),
                  title: Text(
                    memory.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${memory.target.label} · v${memory.version} · ${memory.decayScore.toStringAsFixed(2)}',
                  ),
                  trailing: IconButton(
                    key: ValueKey('character-delete-memory-${memory.id}'),
                    tooltip: '删除记忆',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => onDelete(memory),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<String?> _askName(
  BuildContext context, {
  required String title,
  required String hint,
  String initialValue = '',
}) {
  final controller = TextEditingController(text: initialValue);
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

Future<bool> _confirmDanger(
  BuildContext context, {
  required String title,
  required String message,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message, maxLines: 2, overflow: TextOverflow.ellipsis),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('删除'),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<void> _showConversationExport(
  BuildContext context,
  ConversationExport export,
) async {
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      key: const ValueKey('conversation-export-dialog'),
      title: Text(
        export.fileName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      content: SizedBox(
        width: double.maxFinite,
        height: 280,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(10),
            child: SelectableText(
              export.content,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          key: const ValueKey('copy-export-content'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: export.content));
            if (context.mounted) Navigator.of(context).pop();
          },
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('复制'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('完成'),
        ),
      ],
    ),
  );
}

Future<void> _openNewSandboxPanel(
  BuildContext context,
  NovelAgentController controller,
) async {
  final scaffold = Scaffold.maybeOf(context);
  if (scaffold?.isDrawerOpen ?? false) {
    Navigator.of(context).pop();
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      final bottomInset = MediaQuery.of(context).viewInsets.bottom;
      return AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          return AnimatedPadding(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            padding: EdgeInsets.only(bottom: bottomInset),
            child: FractionallySizedBox(
              heightFactor: 0.78,
              child: _NewSandboxPanel(controller: controller),
            ),
          );
        },
      );
    },
  );
}

class _NewSandboxPanel extends StatefulWidget {
  const _NewSandboxPanel({required this.controller});

  final NovelAgentController controller;

  @override
  State<_NewSandboxPanel> createState() => _NewSandboxPanelState();
}

class _NewSandboxPanelState extends State<_NewSandboxPanel> {
  final _name = TextEditingController();
  final _prompt = TextEditingController();
  final _scrollController = ScrollController();
  bool _submitting = false;

  @override
  void dispose() {
    _name.dispose();
    _prompt.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final busy = controller.isLoading || _submitting;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '新建沙盒',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: '关闭',
                onPressed: busy ? null : () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
        Expanded(
          child: _SheetList(
            scrollController: _scrollController,
            children: [
              TextField(
                key: const ValueKey('new-sandbox-name-field'),
                controller: _name,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: '沙盒名称',
                  hintText: '云城铁翼 / 修仙宗门 / 公司经营',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('new-sandbox-prompt-field'),
                controller: _prompt,
                minLines: 4,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: '生成设定需求',
                  hintText: '可粘贴完整纯文本设定；留空则只创建干净沙盒',
                ),
              ),
              if (controller.scenarioPreview.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey('new-sandbox-stream-preview'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: SelectableText(
                    controller.scenarioPreview,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
              if (busy) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(minHeight: 3),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('new-sandbox-create-button'),
                  onPressed: busy ? null : _createOnly,
                  icon: const Icon(Icons.add_circle_outline),
                  label: const Text('创建'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('new-sandbox-create-generate-button'),
                  onPressed: busy ? null : _createAndGenerate,
                  icon: const Icon(Icons.auto_fix_high_outlined),
                  label: const Text('创建并生成'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _createOnly() async {
    setState(() => _submitting = true);
    try {
      await widget.controller.createSandbox(name: _sandboxName());
      if (mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _createAndGenerate() async {
    final prompt = _prompt.text.trim();
    setState(() => _submitting = true);
    try {
      await widget.controller.createSandbox(name: _sandboxName());
      if (prompt.isNotEmpty) {
        await widget.controller.generateScenarioFromPrompt(
          prompt,
          append: false,
        );
      }
      if (mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  String _sandboxName() {
    final explicit = _name.text.trim();
    if (explicit.isNotEmpty) {
      return explicit;
    }
    final firstLine = _prompt.text
        .trim()
        .split(RegExp(r'[\r\n，。,；;]'))
        .first
        .trim();
    if (firstLine.length >= 2 && firstLine.length <= 12) {
      return firstLine;
    }
    return '新沙盒';
  }
}

Future<void> _openPanel(
  BuildContext context, {
  required NovelAgentController controller,
  required String title,
  required WidgetBuilder childBuilder,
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
      final bottomInset = MediaQuery.of(context).viewInsets.bottom;
      Widget buildPanel() {
        return AnimatedPadding(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          padding: EdgeInsets.only(bottom: bottomInset),
          child: FractionallySizedBox(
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
                Expanded(child: childBuilder(context)),
              ],
            ),
          ),
        );
      }

      return AnimatedBuilder(
        animation: controller,
        builder: (context, _) => buildPanel(),
      );
    },
  );
}

Future<void> _confirmCompress(
  BuildContext context,
  NovelAgentController controller,
) async {
  if (controller.isCompressing) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('正在压缩，请稍候。')));
    return;
  }
  if (controller.isLoading) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('正在生成，结束后再压缩。')));
    return;
  }
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('压缩对话'),
      content: const Text('会先生成可编辑草稿，确认后再写入长期记忆和世界状态。'),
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
    final draft = await controller.prepareCompressionDraft(force: true);
    if (draft == null || !context.mounted) {
      return;
    }
    final edited = await _editCompressionDraft(context, draft);
    if (edited == null) {
      return;
    }
    await controller.applyCompressionDraft(edited);
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('压缩完成，已更新长期记忆。')));
    }
  }
}

class _CompressionProgressBanner extends StatelessWidget {
  const _CompressionProgressBanner({required this.preview});

  final String preview;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = preview.trim().isEmpty ? '正在整理状态与角色...' : preview.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.tertiaryContainer.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: scheme.tertiary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '压缩中 · $text',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompressionStatsStrip extends StatelessWidget {
  const _CompressionStatsStrip({required this.draft});

  final CompressionDraft draft;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          _MiniStat(
            icon: Icons.chat_bubble_outline,
            text: '${draft.compressedMessageCount} 条',
          ),
          _MiniStat(
            icon: Icons.token_outlined,
            text:
                '${_formatCompactCount(draft.beforeTokens)} -> ${_formatCompactCount(draft.afterTokens)}',
          ),
          if (draft.newCharacters.isNotEmpty)
            _MiniStat(
              icon: Icons.group_add_outlined,
              text: '新增 ${draft.newCharacters.length}',
            ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14),
            const SizedBox(width: 4),
            Text(text, style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      ),
    );
  }
}

class _CompressionFieldGroup extends StatelessWidget {
  const _CompressionFieldGroup({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.labelMedium),
              const SizedBox(height: 8),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

Future<CompressionDraft?> _editCompressionDraft(
  BuildContext context,
  CompressionDraft draft,
) async {
  final memory = TextEditingController(text: draft.memorySummary);
  final world = TextEditingController(text: draft.worldSummary);
  final scene = TextEditingController(text: draft.currentScene);
  final background = TextEditingController(text: draft.naturalBackground);
  final facts = TextEditingController(text: draft.worldFacts.join('\n'));
  final userStatus = TextEditingController(text: draft.userStatus);
  final userAssets = TextEditingController(text: draft.userAssets);
  final userBackground = TextEditingController(text: draft.userBackground);
  final characterStatus = TextEditingController(
    text: draft.activeCharacterStatus,
  );
  final retainedNewCharacters = [
    for (final item in draft.newCharacters) Map<String, dynamic>.from(item),
  ];
  try {
    return showModalBottomSheet<CompressionDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            return FractionallySizedBox(
              heightFactor: 0.88,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  0,
                  16,
                  16 + MediaQuery.of(sheetContext).viewInsets.bottom,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '压缩结果',
                            style: Theme.of(sheetContext).textTheme.titleLarge,
                          ),
                        ),
                        Text(
                          '${draft.compressedMessageCount} 条',
                          style: Theme.of(sheetContext).textTheme.labelSmall,
                        ),
                        IconButton(
                          tooltip: '关闭',
                          onPressed: () => Navigator.of(sheetContext).pop(),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    _CompressionStatsStrip(
                      draft: draft.copyWith(
                        newCharacters: retainedNewCharacters,
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        children: [
                          TextField(
                            key: const ValueKey(
                              'compression-memory-summary-field',
                            ),
                            controller: memory,
                            minLines: 4,
                            maxLines: 8,
                            decoration: const InputDecoration(
                              labelText: '长期记忆',
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (world.text.trim().isNotEmpty ||
                              scene.text.trim().isNotEmpty ||
                              background.text.trim().isNotEmpty ||
                              facts.text.trim().isNotEmpty)
                            _CompressionFieldGroup(
                              title: '世界状态',
                              children: [
                                if (world.text.trim().isNotEmpty)
                                  TextField(
                                    controller: world,
                                    maxLines: 3,
                                    decoration: const InputDecoration(
                                      labelText: '世界摘要',
                                    ),
                                  ),
                                if (world.text.trim().isNotEmpty &&
                                    (scene.text.trim().isNotEmpty ||
                                        background.text.trim().isNotEmpty ||
                                        facts.text.trim().isNotEmpty))
                                  const SizedBox(height: 10),
                                if (scene.text.trim().isNotEmpty)
                                  TextField(
                                    controller: scene,
                                    maxLines: 2,
                                    decoration: const InputDecoration(
                                      labelText: '当前场景',
                                    ),
                                  ),
                                if (scene.text.trim().isNotEmpty &&
                                    (background.text.trim().isNotEmpty ||
                                        facts.text.trim().isNotEmpty))
                                  const SizedBox(height: 10),
                                if (background.text.trim().isNotEmpty)
                                  TextField(
                                    controller: background,
                                    maxLines: 3,
                                    decoration: const InputDecoration(
                                      labelText: '自然背景',
                                    ),
                                  ),
                                if (background.text.trim().isNotEmpty &&
                                    facts.text.trim().isNotEmpty)
                                  const SizedBox(height: 10),
                                if (facts.text.trim().isNotEmpty)
                                  TextField(
                                    controller: facts,
                                    minLines: 3,
                                    maxLines: 6,
                                    decoration: const InputDecoration(
                                      labelText: '世界事实，每行一条',
                                    ),
                                  ),
                              ],
                            ),
                          if (userStatus.text.trim().isNotEmpty ||
                              userAssets.text.trim().isNotEmpty ||
                              userBackground.text.trim().isNotEmpty)
                            _CompressionFieldGroup(
                              title: '用户状态',
                              children: [
                                if (userStatus.text.trim().isNotEmpty)
                                  TextField(
                                    controller: userStatus,
                                    maxLines: 2,
                                    decoration: const InputDecoration(
                                      labelText: '用户状态',
                                    ),
                                  ),
                                if (userStatus.text.trim().isNotEmpty &&
                                    (userAssets.text.trim().isNotEmpty ||
                                        userBackground.text.trim().isNotEmpty))
                                  const SizedBox(height: 10),
                                if (userAssets.text.trim().isNotEmpty)
                                  TextField(
                                    controller: userAssets,
                                    maxLines: 2,
                                    decoration: const InputDecoration(
                                      labelText: '用户资产',
                                    ),
                                  ),
                                if (userAssets.text.trim().isNotEmpty &&
                                    userBackground.text.trim().isNotEmpty)
                                  const SizedBox(height: 10),
                                if (userBackground.text.trim().isNotEmpty)
                                  TextField(
                                    controller: userBackground,
                                    maxLines: 3,
                                    decoration: const InputDecoration(
                                      labelText: '用户背景',
                                    ),
                                  ),
                              ],
                            ),
                          if (characterStatus.text.trim().isNotEmpty ||
                              retainedNewCharacters.isNotEmpty)
                            _CompressionFieldGroup(
                              title: '角色与新增实体',
                              children: [
                                if (characterStatus.text.trim().isNotEmpty)
                                  TextField(
                                    controller: characterStatus,
                                    maxLines: 2,
                                    decoration: const InputDecoration(
                                      labelText: '当前角色状态',
                                    ),
                                  ),
                                if (characterStatus.text.trim().isNotEmpty &&
                                    retainedNewCharacters.isNotEmpty)
                                  const SizedBox(height: 10),
                                if (retainedNewCharacters.isNotEmpty)
                                  for (final entry
                                      in retainedNewCharacters.indexed)
                                    _CompressionCharacterCandidateTile(
                                      key: ValueKey(
                                        'compression-new-character-${entry.$2['id'] ?? entry.$1}',
                                      ),
                                      character: entry.$2,
                                      onRemove: () => setSheetState(
                                        () => retainedNewCharacters.removeAt(
                                          entry.$1,
                                        ),
                                      ),
                                    ),
                              ],
                            ),
                          if (draft.compressedMessages.isNotEmpty)
                            _CompressionFieldGroup(
                              title: '之前对话',
                              children: [
                                SelectableText(
                                  draft.compressedTranscriptPreview,
                                  style: Theme.of(
                                    sheetContext,
                                  ).textTheme.bodySmall,
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        key: const ValueKey('compression-apply-button'),
                        onPressed: () {
                          Navigator.of(sheetContext).pop(
                            draft.copyWith(
                              memorySummary: memory.text.trim(),
                              worldSummary: world.text.trim(),
                              currentScene: scene.text.trim(),
                              naturalBackground: background.text.trim(),
                              worldFacts: facts.text
                                  .split('\n')
                                  .map((line) => line.trim())
                                  .where((line) => line.isNotEmpty)
                                  .toList(),
                              userStatus: userStatus.text.trim(),
                              userAssets: userAssets.text.trim(),
                              userBackground: userBackground.text.trim(),
                              activeCharacterStatus: characterStatus.text
                                  .trim(),
                              newCharacters: retainedNewCharacters,
                            ),
                          );
                        },
                        icon: const Icon(Icons.done),
                        label: const Text('保存状态并新开对话'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  } finally {
    memory.dispose();
    world.dispose();
    scene.dispose();
    background.dispose();
    facts.dispose();
    userStatus.dispose();
    userAssets.dispose();
    userBackground.dispose();
    characterStatus.dispose();
  }
}

class _CompressionCharacterCandidateTile extends StatelessWidget {
  const _CompressionCharacterCandidateTile({
    super.key,
    required this.character,
    required this.onRemove,
  });

  final Map<String, dynamic> character;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final name = (character['name'] as String? ?? '未命名角色').trim();
    final role = (character['role'] as String? ?? '').trim();
    final status = (character['status'] as String? ?? '').trim();
    final canChat = character['canChat'] is bool
        ? character['canChat'] as bool
        : true;
    final lockedReason = (character['chatLockedReason'] as String? ?? '')
        .trim();
    final subtitle = [
      if (role.isNotEmpty) role,
      if (status.isNotEmpty) status,
      if (!canChat && lockedReason.isNotEmpty) lockedReason,
    ].join('；');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        child: ListTile(
          dense: true,
          contentPadding: const EdgeInsets.only(left: 10, right: 4),
          leading: const Icon(Icons.person_add_alt_1_outlined, size: 18),
          title: Text(
            name.isEmpty ? '未命名角色' : name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: subtitle.isEmpty
              ? null
              : Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: IconButton(
            tooltip: '移除候选角色',
            icon: const Icon(Icons.delete_outline),
            onPressed: onRemove,
          ),
        ),
      ),
    );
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
                      if (textController.text.trim().isEmpty) {
                        return;
                      }
                      await controller.editMessage(
                        messageId: message.id!,
                        content: textController.text,
                      );
                      if (context.mounted) Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.save_outlined),
                    label: Text(message.role == ChatRole.user ? '只保存' : '保存修改'),
                  ),
                ),
                if (message.role == ChatRole.user) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () async {
                        if (textController.text.trim().isEmpty) {
                          return;
                        }
                        await controller.editMessageAndRegenerate(
                          messageId: message.id!,
                          content: textController.text,
                        );
                        if (context.mounted) Navigator.of(context).pop();
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('保存并重发'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      );
    },
  );
  textController.dispose();
}
