import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/confirm.dart';
import '../../shared/providers.dart';
import '../workbooks/current_workbook.dart';
import '../workbooks/workbook_actions.dart';
import '../workbooks/workbook_catalog.dart';
import 'file_dialogs.dart';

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

/// In a browser, downloads it. The recent documents show the file under the
/// workbook.
///
/// The workbook stays in the application; the file is not updated by later
/// changes.
Future<void> saveWorkbookCopy(BuildContext context, WidgetRef ref) async {
  final service = ref.read(workbookServiceProvider);
  final dialogs = ref.read(fileDialogsProvider);
  final workbookName = ref.read(workbookNameProvider);
  final String? fileLocation;
  try {
    final file = encodeWorkbookFile(await service.exportWorkbook());
    fileLocation = await dialogs.save(
      name: workbookFileNameFor(workbookName),
      bytes: file,
    );
  } on Object catch (error) {
    if (!context.mounted) return;
    await showMessage(
      context,
      title: 'Le fichier n\'a pas pu être enregistré',
      message: 'Détail technique : $error',
    );
    return;
  }
  if (fileLocation == null) return;
  ref.read(workbookFileLocationProvider.notifier).remember(fileLocation);
  if (!context.mounted) return;
  await _showFileInRecentDocuments(context, ref, fileLocation);
}

/// Into the file of the workbook, without asking; without one, asks where, as
/// [saveWorkbookCopy] does. On a computer only.
Future<void> saveWorkbook(BuildContext context, WidgetRef ref) async {
  final fileLocation = ref.read(workbookFileLocationProvider);
  if (fileLocation == null) return saveWorkbookCopy(context, ref);
  final service = ref.read(workbookServiceProvider);
  final dialogs = ref.read(fileDialogsProvider);
  try {
    final file = encodeWorkbookFile(await service.exportWorkbook());
    await dialogs.overwrite(location: fileLocation, bytes: file);
  } on Object catch (error) {
    if (!context.mounted) return;
    await showMessage(
      context,
      title: 'Le classeur n\'a pas pu être enregistré',
      message:
          'Dans « $fileLocation ». Le fichier garde son contenu précédent.\n\n'
          'Détail technique : $error',
    );
    return;
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        width: 520,
        content: Text('Enregistré dans « $fileLocation ».'),
      ),
    );
}

Future<void> _showFileInRecentDocuments(
  BuildContext context,
  WidgetRef ref,
  String fileLocation,
) async {
  final workbookId = ref.read(openedWorkbookProvider).id;
  try {
    await ref
        .read(workbookCatalogProvider)
        .update(
          (workbooks) => withWorkbookFile(workbooks, workbookId, fileLocation),
        );
  } on Object catch (error) {
    if (!context.mounted) return;
    await showMessage(
      context,
      title:
          'Le fichier est enregistré, mais n\'apparaîtra pas dans les '
          'documents récents',
      message: 'Détail technique : $error',
    );
  }
}

/// The picked file becomes a workbook of its own, beside the others, and opens
/// in a new tab or window; the workbook of this window does not change.
Future<void> openWorkbookFile(BuildContext context, WidgetRef ref) async {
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
    content = decodeWorkbookFile(file.bytes);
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
      message: reason,
    );
    return;
  }
  if (!context.mounted) return;

  final name = workbookNameFromFileName(file.name);
  final fileLocation = file.location;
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
