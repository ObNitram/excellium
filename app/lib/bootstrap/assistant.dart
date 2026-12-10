import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:excellium_assistant_genkit/excellium_assistant_genkit.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../features/assistant/api_key_store.dart';
import 'system_secret.dart';

/// Along with the other files of `bootstrap/`, this is the only place that
/// knows a concrete engine. To change the model provider or the framework that
/// talks to it, change this function; the rest of the application only sees
/// the [AssistantEngine] interface.
AssistantEngine createAssistantEngine({required DateTime Function() clock}) =>
    GenkitAnthropicAssistantEngine(runsInBrowser: kIsWeb, clock: clock);

/// Kept as a [SystemSecret].
final class SystemApiKeyStore implements ApiKeyStore {
  const SystemApiKeyStore();

  static const _apiKey = SystemSecret('anthropic_api_key');

  @override
  Future<String?> read() => _apiKey.read();

  @override
  Future<void> write(String apiKey) => _apiKey.write(apiKey);

  @override
  Future<void> delete() => _apiKey.delete();
}
