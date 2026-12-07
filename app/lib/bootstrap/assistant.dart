import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:excellium_assistant_genkit/excellium_assistant_genkit.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../features/assistant/api_key_store.dart';

/// Along with the other files of `bootstrap/`, this is the only place that
/// knows a concrete engine. To change the model provider or the framework that
/// talks to it, change this function; the rest of the application only sees
/// the [AssistantEngine] interface.
AssistantEngine createAssistantEngine({required DateTime Function() clock}) =>
    GenkitAnthropicAssistantEngine(runsInBrowser: kIsWeb, clock: clock);

/// The keychain on macOS, the credential manager on Windows, the secret service
/// (GNOME Keyring, KWallet) on Linux. A browser has no such place: the key is
/// encrypted in its local storage, next to what decrypts it.
///
/// This is the only file that knows the `flutter_secure_storage` package.
final class SystemApiKeyStore implements ApiKeyStore {
  const SystemApiKeyStore();

  static const _entryName = 'anthropic_api_key';

  static const _storage = FlutterSecureStorage(
    // The keychain reserved to signed applications needs a provisioning
    // profile, which ties a build to the computer that made it. The login
    // keychain does not, and still keeps the key out of other applications'
    // reach.
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  @override
  Future<String?> read() async {
    final apiKey = await _storage.read(key: _entryName);
    return apiKey == null || apiKey.isEmpty ? null : apiKey;
  }

  @override
  Future<void> write(String apiKey) =>
      _storage.write(key: _entryName, value: apiKey);

  @override
  Future<void> delete() => _storage.delete(key: _entryName);
}
