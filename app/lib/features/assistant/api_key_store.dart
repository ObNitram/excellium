import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where the key of the model provider is kept between two sessions.
///
/// The actual implementation is in `bootstrap/assistant.dart`; tests replace it
/// with [InMemoryApiKeyStore].
abstract interface class ApiKeyStore {
  /// Returns `null` when no key was saved.
  Future<String?> read();

  Future<void> write(String apiKey);

  Future<void> delete();
}

final class InMemoryApiKeyStore implements ApiKeyStore {
  InMemoryApiKeyStore([this._apiKey]);

  String? _apiKey;

  @override
  Future<String?> read() async => _apiKey;

  @override
  Future<void> write(String apiKey) async => _apiKey = apiKey;

  @override
  Future<void> delete() async => _apiKey = null;
}

/// Provided at startup, like the store.
final apiKeyStoreProvider = Provider<ApiKeyStore>(
  (ref) => throw UnimplementedError(
    'apiKeyStoreProvider doit être surchargé au démarrage de l\'application.',
  ),
);

/// `null` while the user has not entered a key.
final anthropicApiKeyProvider = AsyncNotifierProvider<AnthropicApiKey, String?>(
  AnthropicApiKey.new,
);

class AnthropicApiKey extends AsyncNotifier<String?> {
  @override
  Future<String?> build() => ref.watch(apiKeyStoreProvider).read();

  Future<void> save(String apiKey) async {
    final trimmed = apiKey.trim();
    await ref.read(apiKeyStoreProvider).write(trimmed);
    state = AsyncData(trimmed);
  }

  Future<void> forget() async {
    await ref.read(apiKeyStoreProvider).delete();
    state = const AsyncData(null);
  }
}

/// Enough to recognize a key without showing it: "sk-ant-…h7Qw".
String maskedApiKey(String apiKey) {
  const shownPrefixLength = 7;
  const shownSuffixLength = 4;
  if (apiKey.length <= shownPrefixLength + shownSuffixLength) return '…';
  return '${apiKey.substring(0, shownPrefixLength)}…'
      '${apiKey.substring(apiKey.length - shownSuffixLength)}';
}
