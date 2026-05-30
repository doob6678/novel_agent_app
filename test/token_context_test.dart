import 'package:flutter_test/flutter_test.dart';
import 'package:novel_agent_app/core/domain.dart';
import 'package:novel_agent_app/core/token_budget.dart';

void main() {
  test('context policy supports unlimited and fixed recent turns', () {
    final messages = List.generate(
      8,
      (index) => ChatMessage(role: index.isEven ? ChatRole.user : ChatRole.assistant, content: '消息$index'),
    );

    expect(ContextWindowPolicy.unlimited().select(messages), hasLength(8));
    expect(const ContextWindowPolicy.fixed(2).select(messages).map((message) => message.content), ['消息6', '消息7']);
    expect(const ContextWindowPolicy.fixed(6).select(messages), hasLength(6));
  });

  test('token estimator gives stable local estimates for chinese and english text', () {
    final usage = TokenEstimator.estimateMessages(
      const [
        ChatMessage(role: ChatRole.user, content: '这个世界没有复活术。'),
        ChatMessage(role: ChatRole.assistant, content: 'The gate opens slowly.'),
      ],
    );

    expect(usage.promptTokens, greaterThan(0));
    expect(usage.totalTokens, usage.promptTokens);
  });
}
