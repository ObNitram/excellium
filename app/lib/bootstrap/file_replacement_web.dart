import 'dart:typed_data';

/// A browser only downloads files.
Future<void> replaceFileContent(String location, Uint8List bytes) =>
    throw UnsupportedError(
      'un navigateur ne peut pas réécrire un fichier du disque',
    );
