import 'domain.dart';

class MemoryDeduper {
  List<MemoryItem> merge({
    required List<MemoryItem> existing,
    required List<MemoryItem> incoming,
  }) {
    final merged = List<MemoryItem>.from(existing);
    final seen = {
      for (final memory in existing) _key(memory),
    };

    for (final memory in incoming) {
      final key = _key(memory);
      if (seen.contains(key)) {
        continue;
      }
      seen.add(key);
      merged.add(memory);
    }
    return merged;
  }

  String _key(MemoryItem memory) {
    final normalizedText = memory.text
        .toLowerCase()
        .replaceAll(RegExp(r'[\s。！？!?,，；;：:]'), '')
        .trim();
    return '${memory.target.name}:${memory.targetId ?? ''}:$normalizedText';
  }
}
