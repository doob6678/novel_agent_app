import 'package:flutter/material.dart';

class ChatShellSkeletonScaffold extends StatelessWidget {
  const ChatShellSkeletonScaffold({
    super.key,
    this.chatKey = const ValueKey('chat-history-skeleton'),
    this.composerKey = const ValueKey('loading-composer-skeleton'),
  });

  final Key chatKey;
  final Key composerKey;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const IconButton(
          tooltip: '打开菜单',
          onPressed: null,
          icon: Icon(Icons.menu),
        ),
        title: const Text('Novel Agent'),
      ),
      body: Column(
        children: [
          Expanded(child: ChatHistorySkeleton(skeletonKey: chatKey)),
          ChatComposerSkeleton(skeletonKey: composerKey),
        ],
      ),
    );
  }
}

class ChatHistorySkeleton extends StatelessWidget {
  const ChatHistorySkeleton({
    super.key,
    this.skeletonKey = const ValueKey('chat-history-skeleton'),
  });

  final Key skeletonKey;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surfaceContainerHighest;
    return Padding(
      key: skeletonKey,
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

class ChatComposerSkeleton extends StatelessWidget {
  const ChatComposerSkeleton({
    super.key,
    this.skeletonKey = const ValueKey('loading-composer-skeleton'),
  });

  final Key skeletonKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: skeletonKey,
      padding: EdgeInsets.fromLTRB(
        8,
        6,
        8,
        8 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SizedBox(
            width: 38,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _SkeletonSquare(color: scheme.surfaceContainerHighest),
                const SizedBox(height: 4),
                _SkeletonSquare(color: scheme.surfaceContainerHighest),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Container(
              height: 44,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          const SizedBox(width: 6),
          _SkeletonSquare(color: scheme.surfaceContainerHighest),
          const SizedBox(width: 2),
          _SkeletonSquare(color: scheme.surfaceContainerHighest),
          const SizedBox(width: 2),
          SizedBox.square(
            dimension: 40,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
              ),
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

class _SkeletonSquare extends StatelessWidget {
  const _SkeletonSquare({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 36,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(18),
        ),
      ),
    );
  }
}
