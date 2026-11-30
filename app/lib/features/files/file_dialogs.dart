import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef PickedFile = ({String name, Uint8List bytes});

/// The actual implementation is in `bootstrap/file_dialogs.dart`; tests replace
/// it with a fake one.
abstract interface class FileDialogs {
  /// Returns `null` if the user gives up.
  Future<PickedFile?> open();

  /// In a browser, starts the download. Returns `false` if the user gives up.
  Future<bool> save({required String name, required Uint8List bytes});
}

/// Provided at startup, like the store.
final fileDialogsProvider = Provider<FileDialogs>(
  (ref) => throw UnimplementedError(
    'fileDialogsProvider doit être surchargé au démarrage de l\'application.',
  ),
);
