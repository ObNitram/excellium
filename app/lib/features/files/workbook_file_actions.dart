import 'dart:convert';

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/confirm.dart';
import '../../shared/providers.dart';
import 'file_dialogs.dart';

/// Nom proposé pour le fichier d'un classeur.
const workbookFileName = 'classeur.$workbookFileExtension';

/// Enregistre une copie du classeur dans un fichier (dans un navigateur : la
/// télécharge).
///
/// Le classeur reste dans l'application ; le fichier n'est pas mis à jour
/// par les modifications suivantes.
Future<void> saveWorkbookCopy(BuildContext context, WidgetRef ref) async {
  final service = ref.read(workbookServiceProvider);
  final dialogs = ref.read(fileDialogsProvider);
  try {
    final file = encodeWorkbookFile(await service.exportWorkbook());
    await dialogs.save(name: workbookFileName, bytes: utf8.encode(file));
  } on Object catch (error) {
    if (!context.mounted) return;
    await showMessage(
      context,
      title: 'Le fichier n\'a pas pu être enregistré',
      message: 'Détail technique : $error',
    );
  }
}

/// Fait choisir un fichier de classeur et, après confirmation, remplace le
/// classeur par son contenu.
Future<void> openWorkbookFile(BuildContext context, WidgetRef ref) async {
  final service = ref.read(workbookServiceProvider);
  final dialogs = ref.read(fileDialogsProvider);

  final PickedFile? file;
  try {
    file = await dialogs.open();
  } on Object catch (error) {
    if (!context.mounted) return;
    await showMessage(
      context,
      title: 'Le fichier n\'a pas pu être lu',
      message: 'Détail technique : $error',
    );
    return;
  }
  if (file == null || !context.mounted) return;

  final WorkbookContent content;
  try {
    // Un fichier qui n'est pas du texte donne un texte illisible, refusé
    // comme tout ce qui n'est pas un classeur.
    content = decodeWorkbookFile(utf8.decode(file.bytes, allowMalformed: true));
  } on WorkbookFileException catch (error) {
    final reason = switch (error.problem) {
      WorkbookFileProblem.notAWorkbook =>
        '« ${file.name} » n\'est pas un classeur Excellium.',
      WorkbookFileProblem.newerVersion =>
        '« ${file.name} » a été enregistré par une version plus récente '
            'd\'Excellium. Mettez l\'application à jour pour l\'ouvrir.',
      WorkbookFileProblem.damaged =>
        '« ${file.name} » est incomplet ou abîmé : aucune feuille n\'a pu y '
            'être lue.',
    };
    await showMessage(
      context,
      title: 'Ce fichier ne peut pas être ouvert',
      message: '$reason Le classeur n\'a pas été modifié.',
    );
    return;
  }
  if (!context.mounted) return;

  final confirmed = await confirmDelete(
    context,
    title: 'Remplacer le classeur par « ${file.name} » ?',
    message:
        'Tout le contenu actuel du classeur sera remplacé par celui du '
        'fichier. Ctrl+Z annule le remplacement.',
    action: 'Remplacer',
  );
  if (confirmed) await service.replaceWorkbook(content);
}
