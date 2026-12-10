import 'dart:typed_data';

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/confirm.dart';
import '../workbooks/workbook_actions.dart';
import '../workbooks/workbook_catalog.dart';

/// "Budget" gives "Budget.excellium". The characters that a file system refuses
/// become "-".
String workbookFileNameFor(String workbookName) {
  final safe = workbookName
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '-')
      .trim();
  return '${safe.isEmpty ? 'classeur' : safe}.$workbookFileExtension';
}

/// "budget.excellium" gives "budget": the name of the workbook opened from it.
String workbookNameFromFileName(String fileName) {
  final extension = '.$workbookFileExtension';
  final name = fileName.toLowerCase().endsWith(extension)
      ? fileName.substring(0, fileName.length - extension.length)
      : fileName;
  return name.trim().isEmpty ? newWorkbookName : name.trim();
}

/// The file becomes a workbook of its own, beside the others, and opens in a
/// new tab or window; the workbook of this window does not change. A file that
/// is not a workbook is refused with a message, and no workbook is created.
///
/// [fileLocation] or [driveFile] tells where the file is, on the disk or on
/// Google Drive: it becomes the file of the new workbook.
Future<void> openFileInNewWorkbook(
  BuildContext context,
  WidgetRef ref, {
  required String fileName,
  required Uint8List bytes,
  String? fileLocation,
  WorkbookDriveFile? driveFile,
}) async {
  final WorkbookContent content;
  try {
    content = decodeWorkbookFile(bytes);
  } on WorkbookFileException catch (error) {
    await showMessage(
      context,
      title: 'Ce fichier ne peut pas être ouvert',
      message: unreadableWorkbookFileText(fileName, error.problem),
    );
    return;
  }
  if (!context.mounted) return;

  final name = workbookNameFromFileName(fileName);
  final WorkbookEntry created;
  try {
    created = await whileShowing(
      context,
      'Ouverture de « $name »…',
      () => createWorkbook(
        ref,
        name: name,
        content: content,
        fileLocation: fileLocation,
        driveFile: driveFile,
      ),
    );
  } on Object catch (error) {
    if (!context.mounted) return;
    await showMessage(
      context,
      title: 'Le fichier n\'a pas pu être ouvert',
      message: 'Détail technique : $error',
    );
    return;
  }
  if (!context.mounted) return;
  await showInNewWindow(context, ref, created);
}

String unreadableWorkbookFileText(
  String fileName,
  WorkbookFileProblem problem,
) => switch (problem) {
  WorkbookFileProblem.notAWorkbook =>
    '« $fileName » n\'est pas un classeur Excellium.',
  WorkbookFileProblem.newerVersion =>
    '« $fileName » a été enregistré par une version plus récente '
        'd\'Excellium. Mettez l\'application à jour pour l\'ouvrir.',
  WorkbookFileProblem.damaged =>
    '« $fileName » est incomplet ou abîmé : aucune feuille n\'a pu y être '
        'lue.',
};
