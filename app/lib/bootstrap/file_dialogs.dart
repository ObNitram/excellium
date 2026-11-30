import 'dart:typed_data';

import 'package:excellium_core/excellium_core.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../features/files/file_dialogs.dart';

/// Les boîtes de fichiers du système : celles de GTK sous Linux, du Finder
/// sous macOS, de l'Explorateur sous Windows ; dans un navigateur, son
/// sélecteur de fichier et un téléchargement.
///
/// C'est le seul fichier qui connaît le paquet `file_selector`.
final class SystemFileDialogs implements FileDialogs {
  const SystemFileDialogs();

  static const _workbooks = XTypeGroup(
    label: 'Classeur Excellium',
    extensions: [workbookFileExtension],
  );

  /// Pour retrouver un classeur enregistré sous un autre nom.
  static const _anyFile = XTypeGroup(label: 'Tous les fichiers');

  @override
  Future<PickedFile?> open() async {
    final file = await openFile(
      // Un navigateur ne filtre plus rien dès qu'un groupe accepte tout.
      acceptedTypeGroups: const [_workbooks, if (!kIsWeb) _anyFile],
    );
    if (file == null) return null;
    return (name: file.name, bytes: await file.readAsBytes());
  }

  @override
  Future<bool> save({required String name, required Uint8List bytes}) async {
    final file = XFile.fromData(
      bytes,
      name: name,
      mimeType: 'application/json',
    );
    if (kIsWeb) {
      // Pas de boîte « Enregistrer » dans un navigateur : le fichier est
      // téléchargé sous son nom.
      await file.saveTo(name);
      return true;
    }
    final location = await getSaveLocation(
      suggestedName: name,
      acceptedTypeGroups: const [_workbooks],
    );
    if (location == null) return false;
    await file.saveTo(location.path);
    return true;
  }
}
