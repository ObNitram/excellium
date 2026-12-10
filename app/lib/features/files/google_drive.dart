import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A workbook file on Google Drive. [revision] changes whenever its content
/// does, whoever writes it.
typedef DriveFile = ({
  String id,
  String name,
  String revision,
  DateTime modifiedAt,
});

/// The Google Drive of the user, reduced to the files Excellium saved there:
/// Google's `drive.file` permission shows the application nothing else.
///
/// The actual implementation is in `bootstrap/google_drive.dart`; tests
/// replace it with a fake one.
abstract interface class GoogleDrive {
  /// False when the application was built without the identifiers Google asks
  /// for (see « Google Drive » in the README): nothing about Drive is shown
  /// then.
  bool get isConfigured;

  /// The email of the Google account whose Drive can be reached without
  /// asking the user anything; `null` when they have to connect, or to
  /// connect again.
  Future<String?> connectedAccount();

  /// Lets the user choose an account and allow Excellium, in a page of
  /// Google. Returns the email of the account, or `null` if the user gives up
  /// or [cancelConnecting] is called.
  ///
  /// In a browser, to be called during a click: the page of Google is a
  /// window, which the browser blocks otherwise.
  Future<String?> connect();

  void cancelConnecting();

  /// Forgets the account on this device. Excellium stays allowed in the
  /// Google account.
  Future<void> disconnect();

  /// The most recently modified first.
  Future<List<DriveFile>> listFiles();

  /// `null` when the file is no longer there: deleted, in the bin, or out of
  /// reach of the connected account.
  Future<DriveFile?> describe(String fileId);

  /// [file] is never newer than [bytes]: a change made in between is seen as
  /// one made elsewhere. Throws [DriveFileMissing].
  Future<({DriveFile file, Uint8List bytes})> read(String fileId);

  /// At the root of « Mon Drive ».
  Future<DriveFile> create({required String name, required Uint8List bytes});

  /// Throws [DriveFileMissing].
  Future<DriveFile> overwrite({
    required String fileId,
    required Uint8List bytes,
  });
}

/// Thrown by whatever reaches Drive when the user has to connect, or to
/// connect again.
final class DriveConnectionRequired implements Exception {
  const DriveConnectionRequired();

  @override
  String toString() => 'la connexion à Google Drive est à refaire';
}

final class DriveFileMissing implements Exception {
  const DriveFileMissing();

  @override
  String toString() => 'le fichier n\'est plus sur Google Drive';
}

/// Provided at startup, like the store.
final googleDriveProvider = Provider<GoogleDrive>(
  (ref) => throw UnimplementedError(
    'googleDriveProvider doit être surchargé au démarrage de l\'application.',
  ),
);

/// The email of the connected Google account, `null` while the user has to
/// connect.
final driveAccountProvider = AsyncNotifierProvider<DriveAccount, String?>(
  DriveAccount.new,
);

class DriveAccount extends AsyncNotifier<String?> {
  @override
  Future<String?> build() async {
    final drive = ref.watch(googleDriveProvider);
    if (!drive.isConfigured) return null;
    return drive.connectedAccount();
  }

  /// See [GoogleDrive.connect].
  Future<String?> connect() async {
    final account = await ref.read(googleDriveProvider).connect();
    if (account != null && ref.mounted) state = AsyncData(account);
    return account;
  }

  Future<void> disconnect() async {
    await ref.read(googleDriveProvider).disconnect();
    if (ref.mounted) state = const AsyncData(null);
  }

  /// Drive refused a call: the title bar and the menu stop naming the account.
  void connectionWasLost() => state = const AsyncData(null);

  /// Another tab or window connected meanwhile.
  void connectionWasFound(String account) => state = AsyncData(account);
}
