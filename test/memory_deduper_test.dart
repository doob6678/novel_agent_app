import 'package:flutter_test/flutter_test.dart';
import 'package:novel_agent_app/core/domain.dart';
import 'package:novel_agent_app/core/memory_deduper.dart';

void main() {
  test('deduplicates approved memories in the same scope and target', () {
    final deduper = MemoryDeduper();
    final existing = const [
      MemoryItem(
        id: 'm1',
        text: '这个世界没有复活术',
        target: MemoryTarget.world,
        status: MemoryStatus.approved,
      ),
    ];

    final result = deduper.merge(
      existing: existing,
      incoming: const [
        MemoryItem(
          id: 'm2',
          text: '这个世界没有复活术。',
          target: MemoryTarget.world,
          status: MemoryStatus.pending,
        ),
      ],
    );

    expect(result, hasLength(1));
    expect(result.single.id, 'm1');
  });
}
