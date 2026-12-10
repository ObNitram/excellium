import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/confirm.dart';
import '../../shared/providers.dart';
import '../workbooks/current_workbook.dart';
import '../workbooks/workbook_catalog.dart';
import 'drive_file_actions.dart';
import 'file_dialogs.dart';
import 'new_workbook_from_file.dart';

/// In a browser, downloads it. The recent documents show the file under the
/// workbook.
///
/// The workbook stays in the application; the file is not updated by later
/// changes. A workbook whose file is on Google Drive keeps it: the copy is
/// only a copy.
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
  if (ref.read(workbookDriveFileProvider) != null) return;
  ref.read(workbookFileProvider.notifier).rememberFileOnDisk(fileLocation);
  if (!context.mounted) return;
  await _showFileInRecentDocuments(context, ref, fileLocation);
}

/// Into the file of the workbook, without asking: on Google Drive, or on the
/// disk of a computer. Without one, asks where, as [saveWorkbookCopy] does.
///
/// A browser cannot rewrite a file of the disk: there, only for a workbook
/// whose file is on Google Drive.
Future<void> saveWorkbook(BuildContext context, WidgetRef ref) async {
  final file = ref.read(workbookFileProvider);
  if (file.driveFile != null) return saveWorkbookToItsDriveFile(context, ref);
  final fileLocation = file.fileLocation;
  if (fileLocation == null) return saveWorkbookCopy(context, ref);
  try {
    await writeWorkbookFile(ref, fileLocation);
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

/// Without a word: the caller tells how it went. The workbook is read when
/// the previous write ends: two writes at once would share the file written
/// beside the target.
Future<void> writeWorkbookFile(WidgetRef ref, String fileLocation) {
  final service = ref.read(workbookServiceProvider);
  final dialogs = ref.read(fileDialogsProvider);
  return ref.read(_fileWritesProvider).afterThePreviousOnes(() async {
    final file = encodeWorkbookFile(await service.exportWorkbook());
    await dialogs.overwrite(location: fileLocation, bytes: file);
  });
}

final _fileWritesProvider = Provider<_FileWrites>((ref) => _FileWrites());

final class _FileWrites {
  Future<void> _last = Future.value();

  Future<void> afterThePreviousOnes(Future<void> Function() write) {
    final next = _last.then((_) => write());
    _last = next.catchError((Object _) {});
    return next;
  }
}

/// Whether « Enregistrer » has a file to write: on Google Drive or, on a
/// computer, on the disk.
bool _hasFileToSaveTo(WidgetRef ref) {
  final file = ref.read(workbookFileProvider);
  return file.driveFile != null || (!kIsWeb && file.fileLocation != null);
}

/// File → Sauvegarde automatique. Turned on, it first writes the workbook to
/// its file; a workbook without one asks where (in a browser, on Google
/// Drive, the only place it can write again), and stays as it was if the user
/// gives up. The setting is kept with the workbook, for its next openings.
Future<void> toggleAutoSave(BuildContext context, WidgetRef ref) async {
  final turnOn = !ref.read(workbookAutoSaveProvider);
  if (turnOn) {
    if (_hasFileToSaveTo(ref)) {
      await saveWorkbook(context, ref);
    } else if (kIsWeb) {
      await saveWorkbookToDrive(context, ref);
    } else {
      await saveWorkbookCopy(context, ref);
    }
    if (!_hasFileToSaveTo(ref)) return;
  }
  ref.read(workbookAutoSaveProvider.notifier).remember(turnOn);
  final workbookId = ref.read(openedWorkbookProvider).id;
  try {
    await ref
        .read(workbookCatalogProvider)
        .update(
          (workbooks) =>
              withWorkbookAutoSave(workbooks, workbookId, autoSave: turnOn),
        );
  } on Object catch (error) {
    if (!context.mounted) return;
    await showMessage(
      context,
      title: turnOn
          ? 'La sauvegarde automatique est activée pour cette fois seulement'
          : 'La sauvegarde automatique est arrêtée pour cette fois seulement',
      message:
          'Le réglage n\'a pas pu être gardé avec le classeur, pour ses '
          'prochaines ouvertures.\n\nDétail technique : $error',
    );
  }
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
  await openFileInNewWorkbook(
    context,
    ref,
    fileName: file.name,
    bytes: file.bytes,
    fileLocation: file.location,
  );
}
