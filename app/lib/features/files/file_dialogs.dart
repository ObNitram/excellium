import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// [location] is the full path of the file on a computer; a browser only gives
/// its name.
typedef PickedFile = ({String name, String location, Uint8List bytes});

/// The actual implementation is in `bootstrap/file_dialogs.dart`; tests replace
/// it with a fake one.
abstract interface class FileDialogs {
  /// Returns `null` if the user gives up.
  Future<PickedFile?> open();

  /// In a browser, starts the download. Returns where the file was written,
  /// like the location of a [PickedFile], or `null` if the user gives up.
  Future<String?> save({required String name, required Uint8List bytes});

  /// Replaces the content of the file at [location], without asking. On a
  /// computer only: a browser cannot write a file of the disk.
  Future<void> overwrite({required String location, required Uint8List bytes});
}

/// Provided at startup, like the store.
final fileDialogsProvider = Provider<FileDialogs>(
  (ref) => throw UnimplementedError(
    'fileDialogsProvider doit être surchargé au démarrage de l\'application.',
  ),
);
