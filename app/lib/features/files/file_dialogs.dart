import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Un fichier choisi par l'utilisateur : son nom et son contenu.
typedef PickedFile = ({String name, Uint8List bytes});

/// Les boîtes « Ouvrir » et « Enregistrer » du système, vues à travers leur
/// interface.
///
/// L'implémentation réelle est dans `bootstrap/file_dialogs.dart` ; les tests
/// la remplacent par une fausse.
abstract interface class FileDialogs {
  /// Fait choisir un classeur. `null` si l'utilisateur renonce.
  Future<PickedFile?> open();

  /// Fait choisir où enregistrer [bytes], sous le nom proposé [name] ; dans
  /// un navigateur, lance le téléchargement. Faux si l'utilisateur renonce.
  Future<bool> save({required String name, required Uint8List bytes});
}

/// Fourni au démarrage, comme le stockage.
final fileDialogsProvider = Provider<FileDialogs>(
  (ref) => throw UnimplementedError(
    'fileDialogsProvider doit être surchargé au démarrage de l\'application.',
  ),
);
