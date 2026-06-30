import 'package:flutter_test/flutter_test.dart';
import 'package:novel_agent_app/core/domain.dart';

/// Models confirmed callable on the default api.aisz.mom gateway.
/// The gateway rejects the historical defaults (gpt-5.5, gpt-5.4-mini,
/// gemini-2.5-pro) with model_not_found, so defaults must stay inside this set.
const _gatewayModels = {
  'gpt-5.5-none-fast',
  'gpt-5.5-extra-high-fast',
  'gemini-3.1-pro',
  'gemini-3.5-flash',
  'grok-4.3',
};

void main() {
  test('default model is a model the aisz gateway can actually serve', () {
    expect(_gatewayModels, contains(ProviderConfig.defaultModel));
  });

  test('default openai profile talks chat/completions, not responses', () {
    final profile = ProviderConfig.defaultProviderProfile('openai');
    // The gateway returns chat.completion-shaped bodies even on /responses,
    // so the responses parser would extract empty text. Keep it on chat.
    expect(profile.requestMode, ProviderRequestMode.chatCompletions);
    expect(profile.model, ProviderConfig.defaultModel);
  });

  test('default summary model is callable on the gateway', () {
    const config = ProviderConfig(
      baseUrl: ProviderConfig.defaultBaseUrl,
      apiKey: 'k',
      model: ProviderConfig.defaultModel,
    );
    expect(_gatewayModels, contains(config.summaryModel));
  });

  test('a freshly decoded config keeps a callable model and chat mode', () {
    final config = ProviderConfig.fromJson(const {});
    expect(_gatewayModels, contains(config.model));
    expect(config.requestMode, ProviderRequestMode.chatCompletions);
    expect(_gatewayModels, contains(config.summaryModel));
  });
}
