import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A text kept between two sessions, out of other applications' reach.
abstract interface class SecretEntry {
  /// Returns `null` when nothing was written.
  Future<String?> read();

  Future<void> write(String secret);

  Future<void> delete();
}

/// The keychain on macOS, the credential manager on Windows, the secret service
/// (GNOME Keyring, KWallet) on Linux. A browser has no such place: the secret
/// is encrypted in its local storage, next to what decrypts it, where every tab
/// of the site reads it.
///
/// This is the only file that knows the `flutter_secure_storage` package.
final class SystemSecret implements SecretEntry {
  const SystemSecret(this.entryName);

  final String entryName;

  static const _storage = FlutterSecureStorage(
    // The keychain reserved to signed applications needs a provisioning
    // profile, which ties a build to the computer that made it. The login
    // keychain does not, and still keeps the secret out of other applications'
    // reach.
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  @override
  Future<String?> read() async {
    final secret = await _storage.read(key: entryName);
    return secret == null || secret.isEmpty ? null : secret;
  }

  @override
  Future<void> write(String secret) =>
      _storage.write(key: entryName, value: secret);

  @override
  Future<void> delete() => _storage.delete(key: entryName);
}
