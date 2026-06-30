import 'package:flutter_test/flutter_test.dart';
import 'package:novel_agent_app/core/domain.dart';
import 'package:novel_agent_app/core/memory_deduper.dart';

void main() {
  test('memory item persists layer and decay metadata', () {
    final memory = MemoryItem.fromJson(
      const MemoryItem(
            id: 'm-layer',
            text: '林鸦知道铁翼暗号。',
            target: MemoryTarget.character,
            targetId: 'linya',
            status: MemoryStatus.approved,
            layer: MemoryLayer.episodic,
            accessCount: 3,
            decayScore: 0.72,
          )
          .copyWith(
            createdAt: DateTime.utc(2026, 6, 1),
            lastAccessedAt: DateTime.utc(2026, 6, 5),
          )
          .toJson(),
    );

    expect(memory.layer, MemoryLayer.episodic);
    expect(memory.accessCount, 3);
    expect(memory.decayScore, 0.72);
    expect(memory.lastAccessedAt, DateTime.utc(2026, 6, 5));
  });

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

  test('structured facts replace older values in the same scope key', () {
    final deduper = MemoryDeduper();
    final result = deduper.merge(
      existing: const [
        MemoryItem(
          id: 'asset-1',
          text: '用户有 3 枚银币',
          target: MemoryTarget.user,
          status: MemoryStatus.approved,
          kind: 'asset',
          key: 'silver_coin',
          value: '3',
          scope: 'user',
          confidence: 0.8,
        ),
      ],
      incoming: const [
        MemoryItem(
          id: 'asset-2',
          text: '用户有 5 枚银币',
          target: MemoryTarget.user,
          status: MemoryStatus.approved,
          kind: 'asset',
          key: 'silver_coin',
          value: '5',
          scope: 'user',
          confidence: 0.95,
        ),
      ],
    );

    expect(result, hasLength(1));
    expect(result.single.id, 'asset-2');
    expect(result.single.value, '5');
    expect(result.single.supersedes, 'asset-1');
    expect(result.single.version, 2);
  });

  test(
    'structured facts with unresolved conflict keep both in a conflict group',
    () {
      final deduper = MemoryDeduper();
      final result = deduper.merge(
        existing: const [
          MemoryItem(
            id: 'rule-1',
            text: '世界没有复活术',
            target: MemoryTarget.world,
            status: MemoryStatus.approved,
            kind: 'rule',
            key: 'resurrection',
            value: 'forbidden',
            scope: 'world',
            confidence: 0.9,
          ),
        ],
        incoming: const [
          MemoryItem(
            id: 'rule-2',
            text: '世界存在一次性复活术',
            target: MemoryTarget.world,
            status: MemoryStatus.pending,
            kind: 'rule',
            key: 'resurrection',
            value: 'limited',
            scope: 'world',
            confidence: 0.7,
          ),
        ],
      );

      expect(result, hasLength(2));
      expect(
        result.map((memory) => memory.conflictGroup).toSet(),
        hasLength(1),
      );
      expect(result.first.conflictGroup, isNotEmpty);
    },
  );

  test('incoming fact can delete obsolete structured memory', () {
    final deduper = MemoryDeduper();
    final result = deduper.merge(
      existing: const [
        MemoryItem(
          id: 'scene-1',
          text: '用户仍在黑市码头。',
          target: MemoryTarget.plot,
          status: MemoryStatus.approved,
          kind: 'location',
          key: 'user_location',
          value: 'black_market_dock',
          scope: 'plot',
        ),
      ],
      incoming: const [
        MemoryItem(
          id: 'scene-delete',
          text: '',
          target: MemoryTarget.plot,
          status: MemoryStatus.approved,
          kind: 'location',
          key: 'user_location',
          value: 'black_market_dock',
          scope: 'plot',
          supersedes: 'scene-1',
        ),
      ],
    );

    expect(result, isEmpty);
  });

  test(
    'replacement keeps stronger fact and carries access metadata forward',
    () {
      final deduper = MemoryDeduper();
      final result = deduper.merge(
        existing: [
          MemoryItem(
            id: 'asset-1',
            text: '用户有 3 枚银币',
            target: MemoryTarget.user,
            status: MemoryStatus.approved,
            kind: 'asset',
            key: 'silver_coin',
            value: '3',
            scope: 'user',
            confidence: 0.8,
            layer: MemoryLayer.semantic,
            accessCount: 4,
            decayScore: 0.6,
            lastAccessedAt: DateTime.utc(2026, 6, 4),
          ),
        ],
        incoming: [
          MemoryItem(
            id: 'asset-2',
            text: '用户有 5 枚银币',
            target: MemoryTarget.user,
            status: MemoryStatus.approved,
            kind: 'asset',
            key: 'silver_coin',
            value: '5',
            scope: 'user',
            confidence: 0.95,
            layer: MemoryLayer.semantic,
            createdAt: DateTime.utc(2026, 6, 5),
          ),
        ],
      );

      expect(result, hasLength(1));
      expect(result.single.id, 'asset-2');
      expect(result.single.supersedes, 'asset-1');
      expect(result.single.accessCount, 4);
      expect(result.single.decayScore, 0.6);
      expect(result.single.lastAccessedAt, DateTime.utc(2026, 6, 4));
    },
  );
}
