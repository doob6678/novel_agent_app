import 'domain.dart';

class ContextWindowPolicy {
  const ContextWindowPolicy.fixed(this.limit);

  const ContextWindowPolicy.unlimited() : limit = -1;

  final int limit;

  List<ChatMessage> select(List<ChatMessage> messages) {
    if (limit < 0 || messages.length <= limit) {
      return List<ChatMessage>.from(messages);
    }
    return messages.sublist(messages.length - limit);
  }
}

class TokenEstimator {
  const TokenEstimator._();

  static ChatUsage estimateMessages(List<ChatMessage> messages) {
    final promptTokens = messages.fold<int>(
      0,
      (sum, message) => sum + estimateText(message.content) + 4,
    );
    return ChatUsage(promptTokens: promptTokens, totalTokens: promptTokens, estimated: true);
  }

  static ChatUsage estimatePromptPack(PromptPack pack) {
    final systemTokens = estimateText(pack.systemPrompt) + 4;
    final messageTokens = estimateMessages(pack.messages).promptTokens;
    final promptTokens = systemTokens + messageTokens;
    return ChatUsage(
      promptTokens: promptTokens,
      totalTokens: promptTokens,
      estimated: true,
    );
  }

  static int estimateText(String text) {
    var ascii = 0;
    var nonAscii = 0;
    for (final codePoint in text.runes) {
      if (codePoint <= 0x7f) {
        ascii++;
      } else {
        nonAscii++;
      }
    }
    return ((ascii / 4) + (nonAscii / 1.5)).ceil().clamp(1, 1 << 30);
  }
}
