import 'package:uuid/uuid.dart';

import 'domain.dart';

class MemoryExtractor {
  MemoryExtractor({Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final Uuid _uuid;

  List<MemoryItem> extract(ChatMessage message) {
    if (message.role != ChatRole.user) {
      return const [];
    }

    final content = message.content.trim();
    final explicitPrefixes = ['设定：', '设定:', '世界观：', '世界观:', '记住：', '记住:'];
    for (final prefix in explicitPrefixes) {
      if (content.startsWith(prefix)) {
        final text = content.substring(prefix.length).trim();
        if (text.isEmpty) {
          return const [];
        }
        return [
          MemoryItem(
            id: _uuid.v4(),
            text: text,
            target: _targetForPrefix(prefix),
            status: MemoryStatus.pending,
            confidence: 0.95,
            createdAt: DateTime.now(),
          ),
        ];
      }
    }

    return const [];
  }

  MemoryTarget _targetForPrefix(String prefix) {
    if (prefix.startsWith('记住')) {
      return MemoryTarget.user;
    }
    return MemoryTarget.world;
  }
}
