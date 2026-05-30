import 'package:flutter_test/flutter_test.dart';
import 'package:novel_agent_app/core/domain.dart';
import 'package:novel_agent_app/core/memory_extractor.dart';

void main() {
  test('extracts explicit user setting as a high confidence world candidate', () {
    final extractor = MemoryExtractor();

    final candidates = extractor.extract(
      const ChatMessage(role: ChatRole.user, content: '设定：这个世界没有复活术，死亡不可逆。'),
    );

    expect(candidates, hasLength(1));
    expect(candidates.single.target, MemoryTarget.world);
    expect(candidates.single.status, MemoryStatus.pending);
    expect(candidates.single.confidence, greaterThanOrEqualTo(0.9));
    expect(candidates.single.text, contains('死亡不可逆'));
  });

  test('does not promote speculation to formal memory', () {
    final extractor = MemoryExtractor();

    final candidates = extractor.extract(
      const ChatMessage(role: ChatRole.assistant, content: '也许黑塔属于旧神，但没人能确认。'),
    );

    expect(candidates, isEmpty);
  });
}
