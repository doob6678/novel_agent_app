import 'domain.dart';

class MemoryDeduper {
  List<MemoryItem> merge({
    required List<MemoryItem> existing,
    required List<MemoryItem> incoming,
  }) {
    final merged = List<MemoryItem>.from(existing);
    final seen = {for (final memory in existing) _key(memory)};

    for (final memory in incoming) {
      final key = _key(memory);
      final structuredKey = _structuredKey(memory);
      if (structuredKey != null) {
        final existingIndex = merged.indexWhere(
          (item) => _structuredKey(item) == structuredKey,
        );
        if (existingIndex >= 0) {
          final current = merged[existingIndex];
          if (_shouldDelete(current, memory)) {
            merged.removeAt(existingIndex);
            seen.remove(_key(current));
            continue;
          }
          if (_normalizedValue(current) == _normalizedValue(memory)) {
            continue;
          }
          if (_shouldReplace(current, memory)) {
            merged[existingIndex] = _carryAccessMetadata(
              from: current,
              to: memory,
              version: current.version + 1,
              supersedes: current.id,
            );
          } else {
            final group =
                current.conflictGroup ??
                memory.conflictGroup ??
                'conflict-${current.id}';
            merged[existingIndex] = current.copyWith(conflictGroup: group);
            merged.add(memory.copyWith(conflictGroup: group));
          }
          seen.add(key);
          continue;
        }
      }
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

  String? _structuredKey(MemoryItem memory) {
    if (memory.kind.trim().isEmpty || memory.key.trim().isEmpty) {
      return null;
    }
    return [
      memory.scope.trim().isEmpty ? memory.target.name : memory.scope.trim(),
      memory.targetId ?? '',
      memory.kind.trim().toLowerCase(),
      memory.key.trim().toLowerCase(),
    ].join(':');
  }

  String _normalizedValue(MemoryItem memory) {
    final value = memory.value.trim().isEmpty ? memory.text : memory.value;
    return value
        .toLowerCase()
        .replaceAll(RegExp(r'[\s。！？!?,，；;：:]'), '')
        .trim();
  }

  bool _shouldReplace(MemoryItem current, MemoryItem incoming) {
    if (incoming.confidence > current.confidence) {
      return true;
    }
    if (incoming.confidence == current.confidence) {
      return incoming.createdAt != null &&
          (current.createdAt == null ||
              incoming.createdAt!.isAfter(current.createdAt!));
    }
    return false;
  }

  bool _shouldDelete(MemoryItem current, MemoryItem incoming) {
    return incoming.supersedes == current.id &&
        incoming.text.trim().isEmpty &&
        _normalizedValue(current) == _normalizedValue(incoming);
  }

  MemoryItem _carryAccessMetadata({
    required MemoryItem from,
    required MemoryItem to,
    required int version,
    required String supersedes,
  }) {
    return to.copyWith(
      version: version,
      supersedes: supersedes,
      accessCount: to.accessCount > 0 ? to.accessCount : from.accessCount,
      decayScore: to.decayScore != 1 ? to.decayScore : from.decayScore,
      lastAccessedAt: to.lastAccessedAt ?? from.lastAccessedAt,
    );
  }
}
